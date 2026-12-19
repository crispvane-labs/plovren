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
    case antiDoSGlobalCooldown
    case allowlistedIgnored

    public var displayName: String {
        switch self {
        case .v2MinimizeAndLock:
            return "V2: Minimised App Y + Keyboard Block"
        case .v1DeferredBanner:
            return "V1: Focus Restored + Top-Right Banner"
        case .antiDoSQuarantined:
            return "Anti-DoS Quarantined (Silent V1 Deferral)"
        case .antiDoSGlobalCooldown:
            return "Anti-DoS Global Cooldown (Silent V1 Deferral)"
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
            return "Bundle ID must contain a dot and only unaccented letters, numbers, dots, hyphens, or underscores (at most \(PolicyEngine.maxBundleIDLength) characters)."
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

    /// Longest bundle identifier accepted from user input or shown in the UI.
    public static let maxBundleIDLength = 155

    /// Placeholder shown for processes that expose no (or an unprintable) bundle identifier.
    public static let unidentifiedBundleID = "unidentified.app"

    /// ASCII-only allow-list. `CharacterSet.alphanumerics` also matches non-Latin look-alike letters,
    /// which would let a visually identical identifier be stored as a different rule.
    private static func isAllowedBundleIDScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A:
            return true
        case 0x2D, 0x2E, 0x5F:
            return true
        default:
            return false
        }
    }

    public static func validateBundleID(_ raw: String) -> BundleIDValidationResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .empty
        }
        guard trimmed.unicodeScalars.count <= maxBundleIDLength else {
            return .invalidFormat
        }
        guard trimmed.contains("."), !trimmed.hasPrefix("."), !trimmed.hasSuffix(".") else {
            return .invalidFormat
        }
        guard trimmed.unicodeScalars.allSatisfy(isAllowedBundleIDScalar) else {
            return .invalidFormat
        }
        return .valid(trimmed)
    }

    /// Returns a bundle identifier that is safe to render in the HUD, banner, menu bar, and dashboard.
    ///
    /// A bundle identifier is chosen by the app that declares it, so a hostile app could otherwise inject
    /// arbitrary instructions, look-alike characters, or very long text into Plovren's own security UI.
    /// Every character outside `[A-Za-z0-9._-]` becomes `?` and the result is truncated. Use this for
    /// display only; policy lookups always use the exact identifier.
    public static func displaySafeBundleID(_ raw: String, maxLength: Int = 96) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return unidentifiedBundleID
        }
        let limit = max(8, maxLength)
        var output = String.UnicodeScalarView()
        var truncated = false
        for scalar in trimmed.unicodeScalars {
            if output.count >= limit {
                truncated = true
                break
            }
            output.append(isAllowedBundleIDScalar(scalar) ? scalar : "?")
        }
        return truncated ? String(output) + "..." : String(output)
    }

    /// Drops persisted per-app rules whose key is not a well-formed bundle identifier.
    public static func sanitizedOverrides(_ loaded: [String: AppPolicyOverride]) -> [String: AppPolicyOverride] {
        var result: [String: AppPolicyOverride] = [:]
        for (key, value) in loaded {
            if case let .valid(clean) = validateBundleID(key) {
                result[clean] = value
            }
        }
        return result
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

        let wantsKeyboardLock: Bool
        if let override = perAppOverrides[source] {
            switch override {
            case .v2MinimizeAndLock:
                wantsKeyboardLock = true
            case .v1DeferredBanner:
                wantsKeyboardLock = false
            case .allowlisted:
                return .allowlistedIgnored
            }
        } else {
            switch defaultMode {
            case .v2MinimizeAndLock:
                wantsKeyboardLock = true
            case .v1DeferredBanner:
                wantsKeyboardLock = false
            }
        }

        guard wantsKeyboardLock else {
            return .v1DeferredBanner
        }

        // Global lock budget: rotating bundle identifiers must not keep the keyboard locked indefinitely.
        guard dosGuard.requestGlobalLock(at: effectiveTime) else {
            return .antiDoSGlobalCooldown
        }
        return .v2MinimizeAndLock
    }
}
