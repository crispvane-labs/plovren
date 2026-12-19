import AppKit
@preconcurrency import ApplicationServices
import Foundation
import PlovrenCore

/// macOS Accessibility monitor for Plovren:
/// - Detects active editable textboxes without reading text or window titles.
/// - Detects unexpected focus steals (suppressing intentional user switches <= 500ms).
/// - Executes PolicyEngine (V2 auto-minimise + configurable keyboard block, V1 focus restore + banner,
///   Allowlist, and Anti-DoS 3-in-2-min auto-quarantine plus a global lock budget).
///
/// Fail-safe rules implemented here:
/// - Every Accessibility request is bounded by a short messaging timeout.
/// - All timers run in the common run-loop modes, so menu tracking or a modal panel cannot pause them.
/// - The keyboard block is released the moment Accessibility permission is revoked, on sleep, wake,
///   fast user switching, power-off, and termination.
@MainActor
public final class AccessibilityTextMonitor: ObservableObject {
    @Published public private(set) var status: GuardStatus = .permissionRequired
    @Published public private(set) var hasAccessibilityPermission: Bool = false
    @Published public var isProtectionArmed: Bool {
        didSet {
            UserDefaults.standard.set(isProtectionArmed, forKey: "plovren.isProtectionArmed")
        }
    }
    @Published public private(set) var lastFocusStealOutcome: FocusStealOutcome?
    @Published public private(set) var simulationCountdown: Int?
    @Published public private(set) var keyboardLockState: KeyboardLockState = .unlocked
    @Published public private(set) var keyboardGateError: String?
    @Published public var lockDurationSeconds: Int = PlovrenConfiguration.defaultLockDurationSeconds
    @Published public var defaultMode: ProtectionMode {
        didSet {
            policyEngine.defaultMode = defaultMode
            UserDefaults.standard.set(defaultMode.rawValue, forKey: "plovren.defaultMode")
        }
    }
    @Published public private(set) var perAppOverrides: [String: AppPolicyOverride] = [:]
    @Published public private(set) var quarantinedBundleIDs: [String] = []
    @Published public private(set) var activeV1BannerMessage: String?

    private var tracker = ActiveTextboxTracker(hasAccessibilityPermission: false)
    private var focusStealDetector = FocusStealDetector()
    private var policyEngine = PolicyEngine()
    private let keyboardGate = KeyboardGate()
    private var intentionalSwitchObserver: IntentionalSwitchObserver?
    private var workspaceObserver: NSObjectProtocol?
    private var pollTimer: Timer?
    private var simulationTimer: Timer?
    private var lockCountdownTimer: Timer?
    private var axObserver: AXObserver?
    private var observedAppElement: AXUIElement?
    private var observedPID: pid_t?

    /// Upper bound for one Accessibility request (the system default is several seconds).
    public static let accessibilityMessagingTimeoutSeconds: Float = 0.5

    /// Longest source identifier kept for policy and Anti-DoS bookkeeping.
    private static let maxPolicyKeyLength = 512

    public init() {
        let savedArmed = UserDefaults.standard.object(forKey: "plovren.isProtectionArmed") as? Bool
        self.isProtectionArmed = savedArmed ?? true

        let savedModeRaw = UserDefaults.standard.string(forKey: "plovren.defaultMode")
        let mode = savedModeRaw.flatMap(ProtectionMode.init(rawValue:)) ?? .v2MinimizeAndLock
        self.defaultMode = mode

        var loadedOverrides: [String: AppPolicyOverride] = [:]
        if let data = UserDefaults.standard.data(forKey: "plovren.perAppOverrides"),
           let decoded = try? JSONDecoder().decode([String: AppPolicyOverride].self, from: data) {
            // Persisted preferences are writable by any process of the same user: re-validate them.
            loadedOverrides = PolicyEngine.sanitizedOverrides(decoded)
        }
        self.perAppOverrides = loadedOverrides
        self.policyEngine = PolicyEngine(defaultMode: mode, perAppOverrides: loadedOverrides)

        // Setting the timeout on the system-wide element applies it to every Accessibility request
        // this process makes, so an unresponsive app can never block the main thread for seconds.
        AXUIElementSetMessagingTimeout(
            AXUIElementCreateSystemWide(),
            Self.accessibilityMessagingTimeoutSeconds
        )

        keyboardGate.onForcedRelease = { [weak self] _ in
            self?.resetLockStateAfterGateRelease(announcement: "Plovren released the keyboard block.")
        }
    }

    isolated deinit {
        pollTimer?.invalidate()
        simulationTimer?.invalidate()
        lockCountdownTimer?.invalidate()
        keyboardGate.forceRelease()
        intentionalSwitchObserver?.stop()
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        detachAXObserver()
    }

    /// Creates a timer in the common run-loop modes. Default-mode timers stop firing while a menu is
    /// being tracked or a modal panel is open, which would freeze the lock countdown and permission poll.
    private func makeCommonModeTimer(
        interval: TimeInterval,
        repeats: Bool,
        action: @escaping @MainActor () -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats) { _ in
            MainActor.assumeIsolated {
                action()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    public func startMonitoring() {
        refreshPermissionAndState()

        if intentionalSwitchObserver == nil {
            let observer = IntentionalSwitchObserver(
                classifyMouseDown: { [weak self] in
                    guard let self else { return .mouseClick }
                    return self.classifyMouseDown()
                },
                onSignal: { [weak self] signal, timestamp in
                    self?.focusStealDetector.recordIntentionalSwitch(signal: signal, at: timestamp)
                }
            )
            observer.start()
            intentionalSwitchObserver = observer
        }

        if workspaceObserver == nil {
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let activatedApp = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let activatedBundleID = activatedApp?.bundleIdentifier ?? ""
                let activatedPID = activatedApp?.processIdentifier
                // Delivered on the main queue: handle synchronously. Every extra asynchronous hop widens
                // the window in which in-flight keystrokes can reach the focus-stealing app.
                MainActor.assumeIsolated {
                    self?.handleApplicationActivated(bundleID: activatedBundleID, pid: activatedPID)
                }
            }
        }

        attachObserverToFrontmostApp()

        if pollTimer == nil {
            pollTimer = makeCommonModeTimer(interval: 0.35, repeats: true) { [weak self] in
                self?.refreshPermissionAndState()
            }
        }
    }

    public func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
        simulationTimer?.invalidate()
        simulationTimer = nil
        simulationCountdown = nil
        keyboardGate.forceRelease()
        resetLockStateAfterGateRelease(announcement: nil)
        intentionalSwitchObserver?.stop()
        intentionalSwitchObserver = nil
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
        detachAXObserver()
    }

    public func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshPermissionAndState()
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func clearLastFocusStealOutcome() {
        lastFocusStealOutcome = nil
    }

    public func dismissV1Banner() {
        activeV1BannerMessage = nil
    }

    public func setAppPolicy(_ override: AppPolicyOverride, for bundleID: String) {
        guard case let .valid(clean) = PolicyEngine.validateBundleID(bundleID) else {
            return
        }
        policyEngine.setOverride(override, for: clean)
        syncPolicyState()
    }

    public func removeAppPolicy(for bundleID: String) {
        policyEngine.removeOverride(for: bundleID)
        syncPolicyState()
    }

    public func releaseQuarantine(for bundleID: String) {
        policyEngine.dosGuard.releaseQuarantine(for: bundleID)
        syncPolicyState()
    }

    private func syncPolicyState() {
        perAppOverrides = policyEngine.perAppOverrides
        quarantinedBundleIDs = policyEngine.dosGuard.quarantinedBundleIDs.sorted()
        if let encoded = try? JSONEncoder().encode(policyEngine.perAppOverrides) {
            UserDefaults.standard.set(encoded, forKey: "plovren.perAppOverrides")
        }
    }

    // MARK: - Keyboard lock lifecycle

    /// Immediately releases the keyboard block and clears the countdown state (user request or expiry).
    public func unlockKeyboardNow() {
        let wasLocked = keyboardLockState.isLocked
        lockCountdownTimer?.invalidate()
        lockCountdownTimer = nil
        keyboardGate.release()
        keyboardLockState = .unlocked
        if wasLocked {
            announce("Keyboard unlocked.")
        }
    }

    /// Clears the UI lock state after the gate released itself (sleep, wake, session switch,
    /// termination) or after Accessibility permission was revoked.
    private func resetLockStateAfterGateRelease(announcement: String?) {
        let wasLocked = keyboardLockState.isLocked
        lockCountdownTimer?.invalidate()
        lockCountdownTimer = nil
        keyboardLockState = .unlocked
        if wasLocked, let announcement {
            announce(announcement)
        }
    }

    /// Posts a VoiceOver announcement (WCAG 2.2 SC 4.1.3 Status Messages). The keyboard lock is otherwise
    /// only conveyed visually, which would leave a screen-reader user with an unexplained dead keyboard.
    private func announce(_ message: String) {
        guard let application = NSApp else {
            return
        }
        NSAccessibility.post(
            element: application,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    private func beginKeyboardLockCountdown(event: FocusStealEvent, minimizeAction: WindowMinimizeAction) {
        let totalSeconds = KeyboardLockSession.clampedDurationSeconds(lockDurationSeconds)
        let sourceLabel = PolicyEngine.displaySafeBundleID(event.sourceAppBundleID)
        let targetLabel = PolicyEngine.displaySafeBundleID(event.targetAppBundleID)

        keyboardGateError = nil
        keyboardLockState = .locked(
            remainingSeconds: currentRemainingSeconds(fallback: totalSeconds),
            totalSeconds: totalSeconds,
            blockedKeyCount: keyboardGate.currentBlockedKeyCount(),
            sourceAppBundleID: sourceLabel,
            targetAppBundleID: targetLabel,
            minimizeAction: minimizeAction
        )

        lockCountdownTimer?.invalidate()
        lockCountdownTimer = makeCommonModeTimer(interval: 0.25, repeats: true) { [weak self] in
            self?.tickKeyboardLockCountdown()
        }

        announce(
            "Plovren blocked the keyboard for \(totalSeconds) seconds after an unexpected focus change. " +
            "Use the mouse or VoiceOver to activate Unlock Keyboard Now in the Plovren panel or menu bar item."
        )
    }

    /// The gate's monotonic deadline is the single source of truth for the remaining time.
    private func currentRemainingSeconds(fallback: Int) -> Int {
        let remainingNs = keyboardGate.remainingNanoseconds()
        guard remainingNs > 0 else {
            return fallback
        }
        let seconds = Int((remainingNs + MonotonicClock.nanosecondsPerSecond - 1) / MonotonicClock.nanosecondsPerSecond)
        return max(1, seconds)
    }

    private func tickKeyboardLockCountdown() {
        guard case let .locked(_, total, _, sourceApp, targetApp, minimizeAction) = keyboardLockState,
              keyboardGate.isLocked else {
            // Deadline reached (enforced by the gate itself) or state out of sync: unlock the UI too.
            unlockKeyboardNow()
            return
        }

        keyboardLockState = .locked(
            remainingSeconds: currentRemainingSeconds(fallback: 1),
            totalSeconds: total,
            blockedKeyCount: keyboardGate.currentBlockedKeyCount(),
            sourceAppBundleID: sourceApp,
            targetAppBundleID: targetApp,
            minimizeAction: minimizeAction
        )
    }

    // MARK: - Simulated focus-steal test harness

    public func scheduleSimulatedFocusSteal(delaySeconds: Int = 5) {
        simulationTimer?.invalidate()
        simulationCountdown = max(1, delaySeconds)

        simulationTimer = makeCommonModeTimer(interval: 1.0, repeats: true) { [weak self] in
            self?.tickSimulatedFocusSteal()
        }
    }

    private func tickSimulatedFocusSteal() {
        guard let current = simulationCountdown else {
            simulationTimer?.invalidate()
            simulationTimer = nil
            return
        }
        let next = current - 1
        if next <= 0 {
            simulationTimer?.invalidate()
            simulationTimer = nil
            simulationCountdown = nil
            triggerSimulatedExternalFocusSteal()
        } else {
            simulationCountdown = next
        }
    }

    public func cancelSimulatedFocusSteal() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        simulationCountdown = nil
    }

    // MARK: - Permission & focused-element state

    public func refreshPermissionAndState() {
        let trusted = AXIsProcessTrusted()
        hasAccessibilityPermission = trusted

        guard trusted else {
            // Permission revoked: an event tap owned by an untrusted process must not stay installed.
            if keyboardGate.isTapInstalled || keyboardLockState.isLocked {
                keyboardGate.forceRelease()
                resetLockStateAfterGateRelease(
                    announcement: "Plovren released the keyboard block because Accessibility access was removed."
                )
            }
            detachAXObserver()
            status = tracker.evaluate(
                hasAccessibilityPermission: false,
                frontmostBundleID: nil,
                focusedElement: nil
            )
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = PolicyEngine.displaySafeBundleID(frontApp?.bundleIdentifier ?? "")
        let pid = frontApp?.processIdentifier

        if let pid, pid != observedPID {
            attachObserverToFrontmostApp()
        }

        let descriptor = readFocusedElementDescriptor(frontmostBundleID: bundleID)
        let newStatus = tracker.evaluate(
            hasAccessibilityPermission: true,
            frontmostBundleID: bundleID,
            focusedElement: descriptor,
            frontmostPID: pid
        )
        if newStatus != status {
            status = newStatus
        }
    }

    private func handleApplicationActivated(bundleID: String, pid: pid_t?) {
        defer {
            // One activation is evaluated exactly once; then the state is rebuilt for the new frontmost app.
            tracker.clearRecentTextbox()
            attachObserverToFrontmostApp()
            refreshPermissionAndState()
        }

        let nowNs = MonotonicClock.nowNanoseconds()

        // Plovren's own V1 focus restore must not be mistaken for App Y stealing focus back.
        if focusStealDetector.consumeExpectedProgrammaticActivation(pid: pid, nowNs: nowNs) {
            return
        }

        guard isProtectionArmed, hasAccessibilityPermission,
              let textbox = tracker.recentTextbox(nowNs: nowNs, excludingPID: pid) else {
            return
        }

        let selfBundleID = Bundle.main.bundleIdentifier ?? "com.crispvanelabs.plovren"
        let sourceKey = String(bundleID.prefix(Self.maxPolicyKeyLength))

        guard let stealEvent = focusStealDetector.evaluateAppActivation(
            isProtectionArmed: true,
            previousStatus: .textboxActive(appBundleID: textbox.appBundleID, role: textbox.role),
            previousPID: textbox.pid,
            newAppBundleID: sourceKey,
            newAppPID: pid,
            selfBundleID: selfBundleID,
            selfPID: ProcessInfo.processInfo.processIdentifier,
            now: Date()
        ) else {
            return
        }

        let resolvedAction = policyEngine.resolveAction(for: stealEvent)
        syncPolicyState()

        let sourceLabel = PolicyEngine.displaySafeBundleID(stealEvent.sourceAppBundleID)
        let targetLabel = PolicyEngine.displaySafeBundleID(stealEvent.targetAppBundleID)

        switch resolvedAction {
        case .allowlistedIgnored:
            break

        case .v2MinimizeAndLock:
            // Block the keyboard first: it is the time-critical action.
            if keyboardGate.engage(durationSeconds: lockDurationSeconds) {
                let minimizeAction = WindowMinimizer.minimizeOrHide(pid: stealEvent.targetAppPID)
                lastFocusStealOutcome = FocusStealOutcome(
                    event: stealEvent,
                    minimizeAction: minimizeAction,
                    resolvedAction: .v2MinimizeAndLock
                )
                beginKeyboardLockCountdown(event: stealEvent, minimizeAction: minimizeAction)
            } else {
                // The event tap could not be installed. Never claim the keyboard is blocked when it
                // is not: fall back to restoring focus and say so explicitly.
                keyboardGateError = "Keyboard block unavailable: macOS did not allow Plovren to install its keyboard event tap. Confirm Plovren has Accessibility and Input Monitoring access in System Settings. Focus was restored instead."
                restoreFocusToApp(pid: stealEvent.targetAppPID)
                lastFocusStealOutcome = FocusStealOutcome(
                    event: stealEvent,
                    minimizeAction: .failedNoAccessibleWindow,
                    resolvedAction: .v1DeferredBanner
                )
                activeV1BannerMessage = "Keyboard block unavailable (check Input Monitoring access). Restored focus to \(targetLabel) after \(sourceLabel) tried to steal focus."
            }

        case .v1DeferredBanner:
            restoreFocusToApp(pid: stealEvent.targetAppPID)
            lastFocusStealOutcome = FocusStealOutcome(
                event: stealEvent,
                minimizeAction: .minimizedWindow,
                resolvedAction: .v1DeferredBanner
            )
            activeV1BannerMessage = "V1 Focus Lock: Restored focus to \(targetLabel) after \(sourceLabel) tried to steal focus."

        case .antiDoSQuarantined:
            restoreFocusToApp(pid: stealEvent.targetAppPID)
            lastFocusStealOutcome = FocusStealOutcome(
                event: stealEvent,
                minimizeAction: .minimizedWindow,
                resolvedAction: .antiDoSQuarantined
            )
            activeV1BannerMessage = "Anti-DoS Quarantine: \(sourceLabel) triggered 3+ focus steals in 2 minutes and was downgraded to silent V1 deferral."

        case .antiDoSGlobalCooldown:
            restoreFocusToApp(pid: stealEvent.targetAppPID)
            lastFocusStealOutcome = FocusStealOutcome(
                event: stealEvent,
                minimizeAction: .minimizedWindow,
                resolvedAction: .antiDoSGlobalCooldown
            )
            activeV1BannerMessage = "Anti-DoS Global Cooldown: too many keyboard blocks were requested within 2 minutes, so focus steals are handled as silent V1 deferral until the cooldown ends."
        }
    }

    private func restoreFocusToApp(pid: pid_t) {
        if let app = NSRunningApplication(processIdentifier: pid) {
            focusStealDetector.expectProgrammaticActivation(pid: pid)
            app.activate(options: [])
        }
    }

    private func triggerSimulatedExternalFocusSteal() {
        let calculatorURL = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: calculatorURL, configuration: config) { _, _ in }
    }

    // MARK: - Accessibility observer

    private func attachObserverToFrontmostApp() {
        guard AXIsProcessTrusted(),
              let frontApp = NSWorkspace.shared.frontmostApplication else {
            return
        }

        let pid = frontApp.processIdentifier
        if observedPID == pid, axObserver != nil {
            return
        }

        detachAXObserver()

        var observerRef: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let monitor = Unmanaged<AccessibilityTextMonitor>.fromOpaque(refcon).takeUnretainedValue()
            // The observer's run-loop source is attached to the main run loop only.
            MainActor.assumeIsolated {
                monitor.refreshPermissionAndState()
            }
        }

        let result = AXObserverCreate(pid, callback, &observerRef)
        guard result == .success, let observer = observerRef else {
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, Self.accessibilityMessagingTimeoutSeconds)
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        _ = AXObserverAddNotification(
            observer,
            appElement,
            kAXFocusedUIElementChangedNotification as CFString,
            selfPointer
        )

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .commonModes
        )

        axObserver = observer
        observedAppElement = appElement
        observedPID = pid
    }

    private func detachAXObserver() {
        if let axObserver {
            if let observedAppElement {
                _ = AXObserverRemoveNotification(
                    axObserver,
                    observedAppElement,
                    kAXFocusedUIElementChangedNotification as CFString
                )
            }
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .commonModes
            )
        }
        axObserver = nil
        observedAppElement = nil
        observedPID = nil
    }

    // MARK: - Zero-PII Accessibility reads

    /// Type-checked conversion: a misbehaving app can return a value of an unexpected type.
    private func asAXElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    /// Reads ONLY role, subrole, AXEditable, and (optionally) the presence of AXSelectedTextRange.
    /// Strictly never reads the element's value, title, description, or any user text.
    private func readDescriptor(
        of element: AXUIElement,
        appBundleID: String,
        includeSelectedRangePresence: Bool
    ) -> FocusedElementDescriptor? {
        var roleRef: CFTypeRef?
        let roleStatus = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        guard roleStatus == .success, let rawRole = roleRef as? String else {
            return nil
        }

        var subroleRef: CFTypeRef?
        let subrole: String?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let rawSubrole = subroleRef as? String {
            subrole = EditableRoleClassifier.sanitizedRoleToken(rawSubrole)
        } else {
            subrole = nil
        }

        var editableRef: CFTypeRef?
        let isEditable: Bool
        if AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editableRef) == .success,
           let flag = editableRef as? Bool {
            isEditable = flag
        } else {
            isEditable = false
        }

        var hasSelectedRange = false
        if includeSelectedRangePresence {
            var selectedRangeRef: CFTypeRef?
            hasSelectedRange = AXUIElementCopyAttributeValue(
                element,
                kAXSelectedTextRangeAttribute as CFString,
                &selectedRangeRef
            ) == .success && selectedRangeRef != nil
        }

        return FocusedElementDescriptor(
            appBundleID: appBundleID,
            role: EditableRoleClassifier.sanitizedRoleToken(rawRole),
            subrole: subrole,
            isEditableAttribute: isEditable,
            hasSelectedTextRange: hasSelectedRange
        )
    }

    private func readFocusedElementDescriptor(frontmostBundleID: String) -> FocusedElementDescriptor? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard status == .success, let element = asAXElement(focusedRef) else {
            return nil
        }

        return readDescriptor(
            of: element,
            appBundleID: frontmostBundleID,
            includeSelectedRangePresence: true
        )
    }

    /// Decides whether a mouse-down opens the intentional-switch suppression window.
    /// A click that lands inside an editable text input of the app whose textbox is active does not:
    /// that is exactly the "user clicked into a text field and is about to type" moment.
    private func classifyMouseDown() -> IntentionalSwitchSignal? {
        guard hasAccessibilityPermission, isProtectionArmed,
              let textbox = tracker.recentTextbox(), let textboxPID = textbox.pid else {
            return .mouseClick
        }
        guard let primaryScreen = NSScreen.screens.first else {
            return .mouseClick
        }

        // Accessibility hit-testing uses a top-left origin on the primary display.
        let cocoaLocation = NSEvent.mouseLocation
        let pointX = Float(cocoaLocation.x)
        let pointY = Float(primaryScreen.frame.maxY - cocoaLocation.y)

        var hitRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(
            AXUIElementCreateSystemWide(),
            pointX,
            pointY,
            &hitRef
        ) == .success, let hitElement = hitRef else {
            return .mouseClick
        }

        var hitPID: pid_t = 0
        guard AXUIElementGetPid(hitElement, &hitPID) == .success else {
            return .mouseClick
        }

        let descriptor = readDescriptor(
            of: hitElement,
            appBundleID: textbox.appBundleID,
            includeSelectedRangePresence: false
        )
        return IntentionalSwitchClassifier.signalForMouseDown(
            hitElement: descriptor,
            hitBelongsToActiveTextboxApp: hitPID == textboxPID
        )
    }
}
