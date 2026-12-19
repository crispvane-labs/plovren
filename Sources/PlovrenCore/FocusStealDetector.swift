import Foundation

/// Kinds of user-initiated app-switch signals that suppress false-positive focus-steal triggers.
public enum IntentionalSwitchSignal: String, Equatable, Sendable {
    case mouseClick
    case cmdTab
    case cmdSpace
    case cmdQuit
    case cmdHide
}

/// Classifies a mouse-down by the Accessibility role of the element under the pointer (zero PII).
///
/// A click that lands *inside an editable text input* is the moment the threat model describes
/// ("the user clicks into a text field and is about to type"), so it must not open the
/// intentional-switch suppression window. Any other click (another app, the Dock, a link or button)
/// is treated as a deliberate, possibly app-switching, user action.
public enum IntentionalSwitchClassifier {
    /// - Parameters:
    ///   - hitElement: role metadata of the element under the pointer, or `nil` when the hit-test was
    ///     skipped or failed (then the click keeps its original "intentional" meaning).
    ///   - hitBelongsToActiveTextboxApp: whether that element is owned by the app whose textbox is
    ///     active. Clicking a text field in a *different* app is a deliberate switch to that app.
    public static func signalForMouseDown(
        hitElement: FocusedElementDescriptor?,
        hitBelongsToActiveTextboxApp: Bool
    ) -> IntentionalSwitchSignal? {
        guard let hitElement, hitBelongsToActiveTextboxApp else {
            return .mouseClick
        }
        return EditableRoleClassifier.isEditableTextInput(hitElement) ? nil : .mouseClick
    }
}

/// Tracks a Cmd+Tab app-switcher session so the switch is recognised when Command is *released*
/// (when macOS actually activates the chosen app), however long the switcher stayed open.
public struct AppSwitcherSessionTracker: Equatable, Sendable {
    public private(set) var isSwitcherOpen = false

    public init() {}

    public mutating func commandTabPressed() {
        isSwitcherOpen = true
    }

    /// Returns `true` exactly once, when Command is released after at least one Cmd+Tab.
    public mutating func modifierFlagsChanged(isCommandDown: Bool) -> Bool {
        guard isSwitcherOpen, !isCommandDown else {
            return false
        }
        isSwitcherOpen = false
        return true
    }
}

/// Zero-PII record of an unexpected focus steal while an editable textbox was active.
public struct FocusStealEvent: Equatable, Sendable {
    public let timestampUTC: Date
    public let sourceAppBundleID: String
    public let targetAppBundleID: String
    public let targetAppPID: Int32
    public let targetRole: String

    public init(
        timestampUTC: Date,
        sourceAppBundleID: String,
        targetAppBundleID: String,
        targetAppPID: Int32,
        targetRole: String
    ) {
        self.timestampUTC = timestampUTC
        self.sourceAppBundleID = sourceAppBundleID
        self.targetAppBundleID = targetAppBundleID
        self.targetAppPID = targetAppPID
        self.targetRole = targetRole
    }
}

/// Result of attempting to programmatically minimise App Y (or hide it if Full-Screen).
public enum WindowMinimizeAction: String, Equatable, Sendable {
    case minimizedWindow
    case hidFullScreenFallback
    case failedNoAccessibleWindow

    public var displayName: String {
        switch self {
        case .minimizedWindow:
            return "Minimised App Window"
        case .hidFullScreenFallback:
            return "Hid App (Full-Screen Fallback)"
        case .failedNoAccessibleWindow:
            return "Unable to Minimise Window"
        }
    }
}

/// Complete zero-PII outcome for a handled focus-steal event.
public struct FocusStealOutcome: Equatable, Sendable {
    public let event: FocusStealEvent
    public let minimizeAction: WindowMinimizeAction
    public let resolvedAction: ResolvedProtectionAction

    public init(
        event: FocusStealEvent,
        minimizeAction: WindowMinimizeAction,
        resolvedAction: ResolvedProtectionAction = .v2MinimizeAndLock
    ) {
        self.event = event
        self.minimizeAction = minimizeAction
        self.resolvedAction = resolvedAction
    }
}

/// Deterministic detector that evaluates frontmost-app changes against active-textbox state
/// and a configurable intentional-switch suppression window (default 500 ms).
public struct FocusStealDetector: Sendable {
    /// How long an activation that Plovren itself requested (V1 focus restore) stays expected.
    public static let programmaticActivationWindowNs: UInt64 = 1_500 * MonotonicClock.nanosecondsPerMillisecond

    public var intentionalSwitchWindowMs: Int
    public private(set) var lastIntentionalSwitchTime: Date?
    public private(set) var lastIntentionalSignal: IntentionalSwitchSignal?
    private var expectedActivationPID: Int32?
    private var expectedActivationDeadlineNs: UInt64 = 0

    public init(intentionalSwitchWindowMs: Int = PlovrenConfiguration.defaultIntentionalSwitchWindowMs) {
        self.intentionalSwitchWindowMs = max(0, intentionalSwitchWindowMs)
    }

    /// Records ONLY the timestamp and kind of a user-initiated switch signal (zero PII).
    public mutating func recordIntentionalSwitch(signal: IntentionalSwitchSignal, at timestamp: Date = Date()) {
        lastIntentionalSwitchTime = timestamp
        lastIntentionalSignal = signal
    }

    /// Returns `true` if a user-initiated switch signal occurred within `intentionalSwitchWindowMs`.
    public func isWithinIntentionalSwitchWindow(now: Date) -> Bool {
        guard let lastTime = lastIntentionalSwitchTime else {
            return false
        }
        let elapsedMs = now.timeIntervalSince(lastTime) * 1000.0
        return elapsedMs >= 0 && elapsedMs <= Double(intentionalSwitchWindowMs)
    }

    /// Registers an activation that Plovren is about to cause itself (restoring focus to App Y),
    /// so it is not mistaken for App Y "stealing" focus back from App X.
    public mutating func expectProgrammaticActivation(
        pid: Int32,
        nowNs: UInt64 = MonotonicClock.nowNanoseconds()
    ) {
        guard pid > 0 else { return }
        expectedActivationPID = pid
        expectedActivationDeadlineNs = nowNs &+ Self.programmaticActivationWindowNs
    }

    /// Returns `true` (once) if the activation of `pid` was requested by Plovren itself.
    public mutating func consumeExpectedProgrammaticActivation(
        pid: Int32?,
        nowNs: UInt64 = MonotonicClock.nowNanoseconds()
    ) -> Bool {
        guard let expected = expectedActivationPID else {
            return false
        }
        if nowNs >= expectedActivationDeadlineNs {
            expectedActivationPID = nil
            return false
        }
        guard let pid, pid == expected else {
            return false
        }
        expectedActivationPID = nil
        return true
    }

    /// Evaluates an application activation transition. Returns a `FocusStealEvent` only when:
    /// 1. Protection is armed,
    /// 2. The previous state had an active editable textbox in App Y (with a valid PID),
    /// 3. Another process (App X, distinct from App Y and from Plovren itself) took focus, and
    /// 4. No intentional user switch signal occurred within the suppression window.
    ///
    /// Identity is decided by **process ID** whenever `newAppPID` is supplied. A bundle identifier is
    /// declared by the app itself, so a hostile app could otherwise copy App Y's or Plovren's identifier
    /// to be exempted. Bundle-identifier comparison is only the fallback when no PID is available.
    /// Processes without a bundle identifier are reported as `PolicyEngine.unidentifiedBundleID`.
    public func evaluateAppActivation(
        isProtectionArmed: Bool,
        previousStatus: GuardStatus,
        previousPID: Int32?,
        newAppBundleID: String,
        newAppPID: Int32? = nil,
        selfBundleID: String = "com.crispvanelabs.plovren",
        selfPID: Int32? = nil,
        now: Date = Date()
    ) -> FocusStealEvent? {
        guard isProtectionArmed else {
            return nil
        }

        guard case let .textboxActive(targetBundleID, targetRole) = previousStatus,
              let targetPID = previousPID,
              targetPID > 0 else {
            return nil
        }

        let trimmedSource = newAppBundleID.trimmingCharacters(in: .whitespacesAndNewlines)

        if let newAppPID, newAppPID > 0 {
            // Ignore re-activation of App Y itself and activation of Plovren's own process.
            if newAppPID == targetPID {
                return nil
            }
            if let selfPID, newAppPID == selfPID {
                return nil
            }
        } else {
            // No PID available: fall back to the (spoofable) bundle-identifier comparison.
            guard !trimmedSource.isEmpty else {
                return nil
            }
            if trimmedSource == targetBundleID || trimmedSource == selfBundleID {
                return nil
            }
        }

        let normalizedSource = trimmedSource.isEmpty ? PolicyEngine.unidentifiedBundleID : trimmedSource

        // Ignore intentional user-driven app switches (mouse click, Cmd+Tab, Cmd+Space <= 500ms)
        if isWithinIntentionalSwitchWindow(now: now) {
            return nil
        }

        return FocusStealEvent(
            timestampUTC: now,
            sourceAppBundleID: normalizedSource,
            targetAppBundleID: targetBundleID,
            targetAppPID: targetPID,
            targetRole: targetRole
        )
    }
}
