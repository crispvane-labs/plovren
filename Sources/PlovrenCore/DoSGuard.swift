import Foundation

/// Rolling sliding-window Anti-DoS circuit breaker keyed by `sourceBundleID`.
/// Prevents malicious or buggy pop-up spam from repeatedly locking the user's keyboard:
/// if the same App X triggers `>= threshold` (default 3) unexpected focus steals within
/// `windowSeconds` (default 120s), App X is auto-quarantined and downgraded to silent V1 deferral.
public struct DoSGuard: Sendable {
    public let threshold: Int
    public let windowSeconds: TimeInterval
    private var triggerHistory: [String: [Date]] = [:]
    public private(set) var quarantinedBundleIDs: Set<String> = []

    public init(threshold: Int = 3, windowSeconds: TimeInterval = 120) {
        self.threshold = max(2, threshold)
        self.windowSeconds = max(10, windowSeconds)
    }

    /// Records a focus-steal trigger from `sourceBundleID` at `timestamp`.
    /// Returns `true` if `sourceBundleID` is now quarantined (either already quarantined or newly tripped).
    @discardableResult
    public mutating func recordTrigger(sourceBundleID: String, at timestamp: Date = Date()) -> Bool {
        let key = sourceBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return false }

        if quarantinedBundleIDs.contains(key) {
            return true
        }

        let cutoff = timestamp.addingTimeInterval(-windowSeconds)
        var events = (triggerHistory[key] ?? []).filter { $0 >= cutoff && $0 <= timestamp }
        events.append(timestamp)
        triggerHistory[key] = events

        if events.count >= threshold {
            quarantinedBundleIDs.insert(key)
            return true
        }
        return false
    }

    public func isQuarantined(_ sourceBundleID: String) -> Bool {
        quarantinedBundleIDs.contains(sourceBundleID.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public mutating func releaseQuarantine(for sourceBundleID: String) {
        let key = sourceBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        quarantinedBundleIDs.remove(key)
        triggerHistory.removeValue(forKey: key)
    }

    public mutating func clearAllQuarantines() {
        quarantinedBundleIDs.removeAll()
        triggerHistory.removeAll()
    }
}
