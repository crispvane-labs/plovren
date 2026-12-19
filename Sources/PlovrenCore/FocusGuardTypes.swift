import Foundation

/// User-selectable appearance mode supporting system Auto, Light, and Dark modes.
public enum AppAppearanceMode: String, Codable, CaseIterable, Sendable {
    case auto
    case light
    case dark

    public var displayName: String {
        switch self {
        case .auto:
            return "Auto mode"
        case .light:
            return "Light mode"
        case .dark:
            return "Dark mode"
        }
    }

    public func nextCycledMode() -> AppAppearanceMode {
        switch self {
        case .auto:
            return .light
        case .light:
            return .dark
        case .dark:
            return .auto
        }
    }
}

/// Operating mode for Plovren's focus-steal defense.
public enum ProtectionMode: String, Codable, CaseIterable, Sendable {
    case v2MinimizeAndLock
    case v1DeferredBanner

    public var displayName: String {
        switch self {
        case .v2MinimizeAndLock:
            return "V2: Minimize App + Keyboard Block (Default)"
        case .v1DeferredBanner:
            return "V1: Focus Lock + Top-Right Banner"
        }
    }
}

/// Zero-PII metadata describing a focused UI element (never contains text or window titles).
public struct FocusedElementDescriptor: Equatable, Sendable {
    public let appBundleID: String
    public let role: String
    public let subrole: String?
    public let isEditableAttribute: Bool
    public let hasSelectedTextRange: Bool

    public init(
        appBundleID: String,
        role: String,
        subrole: String? = nil,
        isEditableAttribute: Bool = false,
        hasSelectedTextRange: Bool = false
    ) {
        self.appBundleID = appBundleID
        self.role = role
        self.subrole = subrole
        self.isEditableAttribute = isEditableAttribute
        self.hasSelectedTextRange = hasSelectedTextRange
    }
}

/// Live shield status for Feature 1 active-textbox detection.
public enum GuardStatus: Equatable, Sendable {
    case permissionRequired
    case idle(frontmostBundleID: String?)
    case textboxActive(appBundleID: String, role: String)

    public var menuBarTitle: String {
        switch self {
        case .permissionRequired:
            return "Permission Needed"
        case .idle:
            return "Idle"
        case .textboxActive:
            return "Textbox Active"
        }
    }

    public var menuBarSymbolName: String {
        switch self {
        case .permissionRequired:
            return "exclamationmark.shield"
        case .idle:
            return "shield"
        case .textboxActive:
            return "shield.lefthalf.filled"
        }
    }

    public var isTextboxActive: Bool {
        if case .textboxActive = self {
            return true
        }
        return false
    }
}

/// Validation result for user-customisable lock duration input.
public enum LockDurationValidationResult: Equatable, Sendable {
    case valid(Int)
    case empty
    case notANumber
    case outOfRange(min: Int, max: Int)

    public var errorMessage: String? {
        switch self {
        case .valid:
            return nil
        case .empty:
            return "Enter a duration between \(PlovrenConfiguration.minLockDurationSeconds) and \(PlovrenConfiguration.maxLockDurationSeconds) seconds."
        case .notANumber:
            return "Lock duration must be a whole number of seconds."
        case let .outOfRange(min, max):
            return "Lock duration must be between \(min) and \(max) seconds."
        }
    }
}

/// Persistent user configuration for Plovren (zero PII).
public struct PlovrenConfiguration: Equatable, Codable, Sendable {
    public static let defaultLockDurationSeconds = 30
    public static let minLockDurationSeconds = 1
    public static let maxLockDurationSeconds = 120
    public static let defaultIntentionalSwitchWindowMs = 500

    public var lockDurationSeconds: Int
    public var intentionalSwitchWindowMs: Int
    public var defaultMode: ProtectionMode

    public init(
        lockDurationSeconds: Int = PlovrenConfiguration.defaultLockDurationSeconds,
        intentionalSwitchWindowMs: Int = PlovrenConfiguration.defaultIntentionalSwitchWindowMs,
        defaultMode: ProtectionMode = .v2MinimizeAndLock
    ) {
        self.lockDurationSeconds = min(
            max(lockDurationSeconds, Self.minLockDurationSeconds),
            Self.maxLockDurationSeconds
        )
        self.intentionalSwitchWindowMs = max(0, intentionalSwitchWindowMs)
        self.defaultMode = defaultMode
    }

    public static func validateLockDurationInput(_ raw: String) -> LockDurationValidationResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .empty
        }
        guard let parsed = Int(trimmed) else {
            return .notANumber
        }
        guard parsed >= minLockDurationSeconds && parsed <= maxLockDurationSeconds else {
            return .outOfRange(min: minLockDurationSeconds, max: maxLockDurationSeconds)
        }
        return .valid(parsed)
    }
}
