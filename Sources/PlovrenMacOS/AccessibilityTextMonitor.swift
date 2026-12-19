import AppKit
@preconcurrency import ApplicationServices
import Foundation
import PlovrenCore

/// macOS Accessibility monitor for Features 1 & 2:
/// - Feature 1: Detects active editable textboxes without reading text or window titles.
/// - Feature 2: Detects unexpected focus steals (suppressing intentional user switches <= 500ms)
///   and immediately minimises the originating App Y window (or hides it if Full-Screen).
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
    private var lastObservedFrontmostPID: pid_t?
    private var workspaceObserver: NSObjectProtocol?
    private var pollTimer: Timer?
    private var simulationTimer: Timer?
    private var lockCountdownTimer: Timer?
    private var lockExpiresAt: Date?
    private var axObserver: AXObserver?
    private var observedPID: pid_t?

    public init() {
        let savedArmed = UserDefaults.standard.object(forKey: "plovren.isProtectionArmed") as? Bool
        self.isProtectionArmed = savedArmed ?? true

        let savedModeRaw = UserDefaults.standard.string(forKey: "plovren.defaultMode")
        let mode = savedModeRaw.flatMap(ProtectionMode.init(rawValue:)) ?? .v2MinimizeAndLock
        self.defaultMode = mode

        var loadedOverrides: [String: AppPolicyOverride] = [:]
        if let data = UserDefaults.standard.data(forKey: "plovren.perAppOverrides"),
           let decoded = try? JSONDecoder().decode([String: AppPolicyOverride].self, from: data) {
            loadedOverrides = decoded
        }
        self.perAppOverrides = loadedOverrides
        self.policyEngine = PolicyEngine(defaultMode: mode, perAppOverrides: loadedOverrides)
    }

    isolated deinit {
        pollTimer?.invalidate()
        simulationTimer?.invalidate()
        lockCountdownTimer?.invalidate()
        _ = keyboardGate.disengage()
        intentionalSwitchObserver?.stop()
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        if let axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .defaultMode
            )
        }
    }

    public func startMonitoring() {
        refreshPermissionAndState()

        if intentionalSwitchObserver == nil {
            let observer = IntentionalSwitchObserver { [weak self] signal, timestamp in
                self?.focusStealDetector.recordIntentionalSwitch(signal: signal, at: timestamp)
            }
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
                Task { @MainActor in
                    self?.handleApplicationActivated(bundleID: activatedBundleID)
                }
            }
        }

        attachObserverToFrontmostApp()

        if pollTimer == nil {
            pollTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshPermissionAndState()
                }
            }
        }
    }

    public func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
        simulationTimer?.invalidate()
        simulationTimer = nil
        simulationCountdown = nil
        unlockKeyboardNow()
        intentionalSwitchObserver?.stop()
        intentionalSwitchObserver = nil
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
        detachAXObserver()
    }

    /// Prompts macOS to show the Accessibility permission dialog for Plovren.
    public func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshPermissionAndState()
    }

    /// Opens macOS System Settings directly to Privacy & Security -> Accessibility.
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
        policyEngine.setOverride(override, for: bundleID)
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

    /// Immediately releases the keyboard block and clears the countdown state.
    public func unlockKeyboardNow() {
        lockCountdownTimer?.invalidate()
        lockCountdownTimer = nil
        lockExpiresAt = nil
        _ = keyboardGate.disengage()
        keyboardLockState = .unlocked
        keyboardGateError = nil
    }

    /// Starts the global keyboard block for `lockDurationSeconds` alongside window minimisation.
    private func engageKeyboardLock(event: FocusStealEvent, minimizeAction: WindowMinimizeAction) {
        let totalSeconds = min(
            max(lockDurationSeconds, PlovrenConfiguration.minLockDurationSeconds),
            PlovrenConfiguration.maxLockDurationSeconds
        )

        let tapActive = keyboardGate.engage()
        if !tapActive {
            keyboardGateError = "Unable to activate global keyboard block. Confirm Plovren has Accessibility and Input Monitoring access in System Settings."
        } else {
            keyboardGateError = nil
        }

        lockCountdownTimer?.invalidate()
        let expiresAt = Date().addingTimeInterval(TimeInterval(totalSeconds))
        lockExpiresAt = expiresAt

        keyboardLockState = .locked(
            remainingSeconds: totalSeconds,
            totalSeconds: totalSeconds,
            blockedKeyCount: 0,
            sourceAppBundleID: event.sourceAppBundleID,
            targetAppBundleID: event.targetAppBundleID,
            minimizeAction: minimizeAction
        )

        lockCountdownTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickKeyboardLockCountdown()
            }
        }
    }

    private func tickKeyboardLockCountdown() {
        guard let expiresAt = lockExpiresAt,
              case let .locked(_, total, _, sourceApp, targetApp, minimizeAction) = keyboardLockState else {
            unlockKeyboardNow()
            return
        }

        let remainingDouble = expiresAt.timeIntervalSinceNow
        if remainingDouble <= 0 {
            unlockKeyboardNow()
            return
        }

        let remainingSeconds = max(1, Int(ceil(remainingDouble)))
        let blockedCount = keyboardGate.currentBlockedKeyCount()
        keyboardLockState = .locked(
            remainingSeconds: remainingSeconds,
            totalSeconds: total,
            blockedKeyCount: blockedCount,
            sourceAppBundleID: sourceApp,
            targetAppBundleID: targetApp,
            minimizeAction: minimizeAction
        )
    }

    /// Schedules a harmless simulated focus steal by activating macOS Calculator after `delaySeconds`,
    /// allowing the user to switch to Notes/TextEdit and verify auto-minimise end-to-end.
    public func scheduleSimulatedFocusSteal(delaySeconds: Int = 5) {
        simulationTimer?.invalidate()
        simulationCountdown = max(1, delaySeconds)

        simulationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSimulatedFocusSteal()
            }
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

    public func refreshPermissionAndState() {
        let trusted = AXIsProcessTrusted()
        hasAccessibilityPermission = trusted

        guard trusted else {
            detachAXObserver()
            lastObservedFrontmostPID = nil
            status = tracker.evaluate(
                hasAccessibilityPermission: false,
                frontmostBundleID: nil,
                focusedElement: nil
            )
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier ?? "unknown.app"
        let pid = frontApp?.processIdentifier

        if let pid, pid != observedPID {
            attachObserverToFrontmostApp()
        }

        let descriptor = readFocusedElementDescriptor(frontmostBundleID: bundleID)
        status = tracker.evaluate(
            hasAccessibilityPermission: true,
            frontmostBundleID: bundleID,
            focusedElement: descriptor
        )
        lastObservedFrontmostPID = pid
    }

    private func handleApplicationActivated(bundleID: String) {
        let previousStatus = status
        let previousPID = lastObservedFrontmostPID
        let selfBundleID = Bundle.main.bundleIdentifier ?? "com.crispvanelabs.plovren"

        if let stealEvent = focusStealDetector.evaluateAppActivation(
            isProtectionArmed: isProtectionArmed && hasAccessibilityPermission,
            previousStatus: previousStatus,
            previousPID: previousPID,
            newAppBundleID: bundleID,
            selfBundleID: selfBundleID,
            now: Date()
        ) {
            let resolvedAction = policyEngine.resolveAction(for: stealEvent)
            syncPolicyState()

            switch resolvedAction {
            case .allowlistedIgnored:
                break
            case .v2MinimizeAndLock:
                // Engage keyboard gate immediately so zero in-flight keystrokes slip through while minimising App Y
                _ = keyboardGate.engage()
                let minimizeAction = WindowMinimizer.minimizeOrHide(pid: stealEvent.targetAppPID)
                lastFocusStealOutcome = FocusStealOutcome(
                    event: stealEvent,
                    minimizeAction: minimizeAction,
                    resolvedAction: .v2MinimizeAndLock
                )
                engageKeyboardLock(event: stealEvent, minimizeAction: minimizeAction)
            case .v1DeferredBanner:
                restoreFocusToApp(pid: stealEvent.targetAppPID)
                lastFocusStealOutcome = FocusStealOutcome(
                    event: stealEvent,
                    minimizeAction: .minimizedWindow,
                    resolvedAction: .v1DeferredBanner
                )
                activeV1BannerMessage = "V1 Focus Lock: Restored focus to \(stealEvent.targetAppBundleID) after \(stealEvent.sourceAppBundleID) tried to steal focus."
            case .antiDoSQuarantined:
                restoreFocusToApp(pid: stealEvent.targetAppPID)
                lastFocusStealOutcome = FocusStealOutcome(
                    event: stealEvent,
                    minimizeAction: .minimizedWindow,
                    resolvedAction: .antiDoSQuarantined
                )
                activeV1BannerMessage = "Anti-DoS Quarantine: \(stealEvent.sourceAppBundleID) triggered 3+ focus steals in 2 minutes and was downgraded to silent V1 deferral."
            }
        }

        attachObserverToFrontmostApp()
        refreshPermissionAndState()
    }

    private func restoreFocusToApp(pid: pid_t) {
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.activate(options: [])
        }
    }

    private func triggerSimulatedExternalFocusSteal() {
        let calculatorURL = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: calculatorURL, configuration: config) { _, _ in }
    }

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
            Task { @MainActor in
                monitor.refreshPermissionAndState()
            }
        }

        let result = AXObserverCreate(pid, callback, &observerRef)
        guard result == .success, let observer = observerRef else {
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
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
            .defaultMode
        )

        axObserver = observer
        observedPID = pid
    }

    private func detachAXObserver() {
        if let axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .defaultMode
            )
        }
        axObserver = nil
        observedPID = nil
    }

    /// Reads ONLY role, subrole, AXEditable, and presence of AXSelectedTextRange.
    /// Strictly never reads kAXValueAttribute, kAXTitleAttribute, or any user text.
    private func readFocusedElementDescriptor(frontmostBundleID: String) -> FocusedElementDescriptor? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard status == .success, let focusedRef else {
            return nil
        }

        let element = focusedRef as! AXUIElement

        var roleRef: CFTypeRef?
        let roleStatus = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        guard roleStatus == .success, let role = roleRef as? String else {
            return nil
        }

        var subroleRef: CFTypeRef?
        let subrole: String?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success {
            subrole = subroleRef as? String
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

        var selectedRangeRef: CFTypeRef?
        let hasSelectedRange = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeRef
        ) == .success && selectedRangeRef != nil

        return FocusedElementDescriptor(
            appBundleID: frontmostBundleID,
            role: role,
            subrole: subrole,
            isEditableAttribute: isEditable,
            hasSelectedTextRange: hasSelectedRange
        )
    }
}
