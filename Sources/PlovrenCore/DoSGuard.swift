import Foundation

/// Rolling sliding-window Anti-DoS circuit breaker.
///
/// Two independent breakers protect the user from being locked out by pop-up spam:
/// 1. **Per-source quarantine** keyed by `sourceBundleID`: if the same App X triggers `>= threshold`
///    (default 3) unexpected focus steals within `windowSeconds` (default 120s), App X is auto-quarantined
///    and downgraded to silent V1 deferral.
/// 2. **Global lock budget**: bundle identifiers are attacker-controlled, so rotating through many
///    identifiers would defeat a per-source breaker. At most `globalLockThreshold - 1` keyboard locks
///    (default 4) are granted within one window regardless of source; the next lock request trips a global
///    cooldown lasting one full window, during which every source is handled as silent V1 deferral.
public struct DoSGuard: Sendable {
    public static let maxTrackedSources = 256

    public let threshold: Int
    public let windowSeconds: TimeInterval
    public let globalLockThreshold: Int
    private var triggerHistory: [String: [Date]] = [:]
    private var globalLockHistory: [Date] = []
    public private(set) var globalCooldownUntil: Date?
    public private(set) var quarantinedBundleIDs: Set<String> = []

    public init(threshold: Int = 3, windowSeconds: TimeInterval = 120, globalLockThreshold: Int = 5) {
        self.threshold = max(2, threshold)
        self.windowSeconds = max(10, windowSeconds)
        self.globalLockThreshold = max(2, globalLockThreshold)
    }

    /// Number of bundle identifiers currently tracked (bounded by `maxTrackedSources`).
    public var trackedSourceCount: Int {
        triggerHistory.count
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

        pruneExpiredHistory(at: timestamp)

        // Entries stamped in the future (wall clock stepped backwards) are kept, never discarded:
        // a clock change must not reset an attacker's trigger count.
        var events = triggerHistory[key] ?? []
        events.append(timestamp)

        if events.count >= threshold {
            quarantinedBundleIDs.insert(key)
            triggerHistory.removeValue(forKey: key)
            return true
        }

        triggerHistory[key] = events
        evictOldestSourcesIfNeeded()
        return false
    }

    /// Requests one keyboard lock from the global budget. Returns `false` when the global cooldown is
    /// active (or has just been tripped) and the keyboard must not be locked.
    public mutating func requestGlobalLock(at timestamp: Date = Date()) -> Bool {
        if isGlobalCooldownActive(at: timestamp) {
            return false
        }
        globalCooldownUntil = nil

        let cutoff = timestamp.addingTimeInterval(-windowSeconds)
        globalLockHistory.removeAll { $0 < cutoff }
        globalLockHistory.append(timestamp)

        if globalLockHistory.count >= globalLockThreshold {
            globalCooldownUntil = timestamp.addingTimeInterval(windowSeconds)
            globalLockHistory.removeAll()
            return false
        }
        return true
    }

    public func isGlobalCooldownActive(at timestamp: Date = Date()) -> Bool {
        guard let until = globalCooldownUntil else {
            return false
        }
        // A wall clock stepped backwards can never extend the cooldown beyond one window.
        return timestamp < until && until.timeIntervalSince(timestamp) <= windowSeconds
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
        globalLockHistory.removeAll()
        globalCooldownUntil = nil
    }

    private mutating func pruneExpiredHistory(at timestamp: Date) {
        let cutoff = timestamp.addingTimeInterval(-windowSeconds)
        for (key, events) in triggerHistory {
            let live = events.filter { $0 >= cutoff }
            if live.isEmpty {
                triggerHistory.removeValue(forKey: key)
            } else if live.count != events.count {
                triggerHistory[key] = live
            }
        }
    }

    /// Bounds memory when an attacker rotates through unlimited bundle identifiers.
    private mutating func evictOldestSourcesIfNeeded() {
        while triggerHistory.count > Self.maxTrackedSources {
            guard let oldest = triggerHistory.min(by: { lhs, rhs in
                (lhs.value.last ?? .distantPast, lhs.key) < (rhs.value.last ?? .distantPast, rhs.key)
            }) else {
                return
            }
            triggerHistory.removeValue(forKey: oldest.key)
        }
    }
}
