import Foundation

/// Kinds of user-initiated app-switch signals that suppress false-positive focus-steal triggers.
public enum IntentionalSwitchSignal: String, Equatable, Sendable {
    case mouseClick
    case cmdTab
    case cmdSpace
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
    public var intentionalSwitchWindowMs: Int
    public private(set) var lastIntentionalSwitchTime: Date?
    public private(set) var lastIntentionalSignal: IntentionalSwitchSignal?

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

    /// Evaluates an application activation transition. Returns a `FocusStealEvent` only when:
    /// 1. Protection is armed,
    /// 2. The previous state had an active editable textbox in App Y (with a valid PID),
    /// 3. Another app (App X, distinct from App Y and from Plovren itself) took focus, and
    /// 4. No intentional user switch signal occurred within the suppression window.
    public func evaluateAppActivation(
        isProtectionArmed: Bool,
        previousStatus: GuardStatus,
        previousPID: Int32?,
        newAppBundleID: String,
        selfBundleID: String = "com.crispvanelabs.plovren",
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

        let normalizedSource = newAppBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedSource.isEmpty else {
            return nil
        }

        // Ignore self-activation or duplicate activation of the same app
        if normalizedSource == targetBundleID || normalizedSource == selfBundleID {
            return nil
        }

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
