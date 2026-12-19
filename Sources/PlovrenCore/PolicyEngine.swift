import Foundation

/// Per-application policy override for unexpected focus-steal handling.
public enum AppPolicyOverride: String, Codable, CaseIterable, Sendable {
    case v2MinimizeAndLock
    case v1DeferredBanner
    case allowlisted

    public var displayName: String {
        switch self {
        case .v2MinimizeAndLock:
            return "V2: Minimize + Keyboard Block"
        case .v1DeferredBanner:
            return "V1: Restore Focus + Banner"
        case .allowlisted:
            return "Allowlisted (Trusted)"
        }
    }
}

/// Effective action resolved by `PolicyEngine` for a detected focus-steal event.
public enum ResolvedProtectionAction: String, Equatable, Sendable {
    case v2MinimizeAndLock
    case v1DeferredBanner
    case antiDoSQuarantined
    case allowlistedIgnored

    public var displayName: String {
        switch self {
        case .v2MinimizeAndLock:
            return "V2: Minimised App Y + Keyboard Block"
        case .v1DeferredBanner:
            return "V1: Focus Restored + Top-Right Banner"
        case .antiDoSQuarantined:
            return "Anti-DoS Quarantined (Silent V1 Deferral)"
        case .allowlistedIgnored:
            return "Allowlisted App (Ignored)"
        }
    }
}

/// Validation result for user-entered macOS bundle IDs.
public enum BundleIDValidationResult: Equatable, Sendable {
    case valid(String)
    case empty
    case invalidFormat

    public var errorMessage: String? {
        switch self {
        case .valid:
            return nil
        case .empty:
            return "Enter a macOS app bundle identifier (for example, com.apple.calculator)."
        case .invalidFormat:
            return "Bundle ID must contain a dot and only letters, numbers, dots, hyphens, or underscores."
        }
    }
}

/// Manages global default protection mode, per-app overrides, and Anti-DoS quarantine resolution.
public struct PolicyEngine: Sendable {
    public var defaultMode: ProtectionMode
    public var perAppOverrides: [String: AppPolicyOverride]
    public var dosGuard: DoSGuard

    public init(
        defaultMode: ProtectionMode = .v2MinimizeAndLock,
        perAppOverrides: [String: AppPolicyOverride] = [:],
        dosGuard: DoSGuard = DoSGuard()
    ) {
        self.defaultMode = defaultMode
        self.perAppOverrides = perAppOverrides
        self.dosGuard = dosGuard
    }

    public static func validateBundleID(_ raw: String) -> BundleIDValidationResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .empty
        }
        guard trimmed.contains("."), !trimmed.hasPrefix("."), !trimmed.hasSuffix(".") else {
            return .invalidFormat
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return .invalidFormat
        }
        return .valid(trimmed)
    }

    public mutating func setOverride(_ override: AppPolicyOverride, for bundleID: String) {
        let key = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        perAppOverrides[key] = override
    }

    public mutating func removeOverride(for bundleID: String) {
        let key = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        perAppOverrides.removeValue(forKey: key)
    }

    /// Resolves the protection action for an unexpected focus steal, updating the Anti-DoS window.
    public mutating func resolveAction(
        for event: FocusStealEvent,
        at timestamp: Date? = nil
    ) -> ResolvedProtectionAction {
        let effectiveTime = timestamp ?? event.timestampUTC
        let source = event.sourceAppBundleID

        if perAppOverrides[source] == .allowlisted {
            return .allowlistedIgnored
        }

        let trippedQuarantine = dosGuard.recordTrigger(sourceBundleID: source, at: effectiveTime)
        if trippedQuarantine {
            return .antiDoSQuarantined
        }

        if let override = perAppOverrides[source] {
            switch override {
            case .v2MinimizeAndLock:
                return .v2MinimizeAndLock
            case .v1DeferredBanner:
                return .v1DeferredBanner
            case .allowlisted:
                return .allowlistedIgnored
            }
        }

        switch defaultMode {
        case .v2MinimizeAndLock:
            return .v2MinimizeAndLock
        case .v1DeferredBanner:
            return .v1DeferredBanner
        }
    }
}
