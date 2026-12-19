import Foundation

/// Zero-PII metadata extracted from a keyboard event (never contains typed characters or strings).
public struct KeyboardEventMeta: Equatable, Sendable {
    public let keyCode: UInt16
    public let hasCommand: Bool
    public let hasOption: Bool
    public let hasControl: Bool
    public let isSystemDefined: Bool

    public init(
        keyCode: UInt16,
        hasCommand: Bool = false,
        hasOption: Bool = false,
        hasControl: Bool = false,
        isSystemDefined: Bool = false
    ) {
        self.keyCode = keyCode
        self.hasCommand = hasCommand
        self.hasOption = hasOption
        self.hasControl = hasControl
        self.isSystemDefined = isSystemDefined
    }
}

/// Reason a keyboard event is allowed to pass through during an active keyboard lock.
public enum PassThroughReason: String, Equatable, Sendable {
    case voiceOverToggle
    case voiceOverNavigation
    case forceQuit
    case lockScreen
    case systemMediaOrBrightness
}

/// Decision returned by `KeyboardGatePolicy` during an active keyboard lock.
public enum KeyboardGateDecision: Equatable, Sendable {
    case block
    case passThrough(PassThroughReason)
}

/// Deterministic pass-through filter ensuring macOS emergency and accessibility shortcuts
/// always function during a keyboard lock while all normal typing/confirmation keys are blocked.
public enum KeyboardGatePolicy {
    /// Virtual key codes on macOS (Carbon HIToolbox kVK_* constants).
    public static let keyCodeF5: UInt16 = 96
    public static let keyCodeEscape: UInt16 = 53
    public static let keyCodeQ: UInt16 = 12

    public static func evaluate(_ event: KeyboardEventMeta) -> KeyboardGateDecision {
        // System media / brightness keys
        if event.isSystemDefined {
            return .passThrough(.systemMediaOrBrightness)
        }

        // VoiceOver toggle: Cmd+F5
        if event.hasCommand && event.keyCode == keyCodeF5 {
            return .passThrough(.voiceOverToggle)
        }

        // VoiceOver cursor navigation: Ctrl+Option+<key>
        if event.hasControl && event.hasOption {
            return .passThrough(.voiceOverNavigation)
        }

        // Force Quit: Cmd+Option+Esc
        if event.hasCommand && event.hasOption && event.keyCode == keyCodeEscape {
            return .passThrough(.forceQuit)
        }

        // Lock Screen: Ctrl+Cmd+Q
        if event.hasControl && event.hasCommand && event.keyCode == keyCodeQ {
            return .passThrough(.lockScreen)
        }

        return .block
    }
}

/// Live keyboard lock state displayed in the menu bar and top-right Countdown HUD.
public enum KeyboardLockState: Equatable, Sendable {
    case unlocked
    case locked(
        remainingSeconds: Int,
        totalSeconds: Int,
        blockedKeyCount: Int,
        sourceAppBundleID: String,
        targetAppBundleID: String,
        minimizeAction: WindowMinimizeAction
    )

    public var isLocked: Bool {
        if case .locked = self {
            return true
        }
        return false
    }

    public var remainingSeconds: Int {
        if case let .locked(remaining, _, _, _, _, _) = self {
            return remaining
        }
        return 0
    }

    public var menuBarCountdownLabel: String? {
        if case let .locked(remaining, _, _, _, _, _) = self {
            return "Locked \(remaining)s"
        }
        return nil
    }
}
