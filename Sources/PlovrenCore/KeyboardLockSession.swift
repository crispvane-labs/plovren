import Foundation

/// Kind of keyboard event presented to the keyboard gate (zero PII: no characters).
public enum KeyboardEventKind: Equatable, Sendable {
    case keyDown
    case keyUp
}

/// Deterministic, monotonic-clock keyboard lock state machine evaluated inside the event-tap callback.
///
/// Fail-safe properties (all enforced here so they hold even if the app's main thread is busy or hung):
/// - A lock always carries a hard monotonic deadline; once it has passed, events are never blocked again.
/// - A single lock can never exceed `PlovrenConfiguration.maxLockDurationSeconds`, and re-locks while already
///   locked can never extend one continuous lock beyond `maxContinuousLockNanoseconds`.
/// - After a lock ends, only auto-repeat key-downs of a key that is still physically held are suppressed
///   (so a key held through the lock cannot leak into the focus-stealing app); the first fresh key press
///   ends that drain phase immediately.
///
/// The session stores only integers and a phase. It never stores key codes or characters.
public struct KeyboardLockSession: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case locked(deadlineNs: UInt64)
        case draining(untilNs: UInt64)
    }

    /// Longest time one uninterrupted lock may last, even when re-triggered while locked.
    public static let maxContinuousLockNanoseconds: UInt64 =
        UInt64(PlovrenConfiguration.maxLockDurationSeconds) * MonotonicClock.nanosecondsPerSecond

    /// How long auto-repeat key-downs of a still-held key stay suppressed after a lock ends.
    public static let drainNanoseconds: UInt64 = 10 * MonotonicClock.nanosecondsPerSecond

    public private(set) var phase: Phase = .idle
    public private(set) var blockedKeyCount: Int = 0
    private var continuousLockStartNs: UInt64 = 0

    public init() {}

    /// Clamps a requested duration into the supported `1...120` second range.
    public static func clampedDurationSeconds(_ requested: Int) -> Int {
        min(
            max(requested, PlovrenConfiguration.minLockDurationSeconds),
            PlovrenConfiguration.maxLockDurationSeconds
        )
    }

    /// Starts (or re-triggers) a lock. Returns the effective deadline.
    @discardableResult
    public mutating func beginLock(nowNs: UInt64, durationSeconds: Int) -> UInt64 {
        advance(nowNs: nowNs)
        let durationNs = UInt64(Self.clampedDurationSeconds(durationSeconds)) * MonotonicClock.nanosecondsPerSecond

        if case .locked = phase {
            // Re-trigger during an active lock: keep the counter, never exceed the continuous cap.
            let hardCap = continuousLockStartNs &+ Self.maxContinuousLockNanoseconds
            let deadline = min(nowNs &+ durationNs, hardCap)
            phase = .locked(deadlineNs: deadline)
            return deadline
        }

        continuousLockStartNs = nowNs
        blockedKeyCount = 0
        let deadline = nowNs &+ durationNs
        phase = .locked(deadlineNs: deadline)
        return deadline
    }

    /// Ends a lock on user request or expiry. With `drainHeldKeys`, auto-repeat of a held key stays suppressed.
    public mutating func endLock(nowNs: UInt64, drainHeldKeys: Bool) {
        advance(nowNs: nowNs)
        switch phase {
        case .idle:
            return
        case .locked:
            phase = drainHeldKeys ? .draining(untilNs: nowNs &+ Self.drainNanoseconds) : .idle
        case .draining:
            if !drainHeldKeys {
                phase = .idle
            }
        }
    }

    /// Unconditional fail-safe release (sleep, wake, session switch, termination, permission revocation).
    public mutating func forceRelease() {
        phase = .idle
    }

    /// Applies time-based transitions (locked -> draining -> idle).
    public mutating func advance(nowNs: UInt64) {
        if case let .locked(deadlineNs) = phase, nowNs >= deadlineNs {
            phase = .draining(untilNs: deadlineNs &+ Self.drainNanoseconds)
        }
        if case let .draining(untilNs) = phase, nowNs >= untilNs {
            phase = .idle
        }
    }

    public func isLocked(nowNs: UInt64) -> Bool {
        if case let .locked(deadlineNs) = phase {
            return nowNs < deadlineNs
        }
        return false
    }

    public func remainingNanoseconds(nowNs: UInt64) -> UInt64 {
        if case let .locked(deadlineNs) = phase, nowNs < deadlineNs {
            return deadlineNs - nowNs
        }
        return 0
    }

    /// `true` while an event tap is still required (locked, or draining a held key).
    public func needsEventTap(nowNs: UInt64) -> Bool {
        var copy = self
        copy.advance(nowNs: nowNs)
        return copy.phase != .idle
    }

    /// Decides whether one keyboard event is dropped. Called on the event-tap thread.
    public mutating func decide(
        event: KeyboardEventMeta,
        kind: KeyboardEventKind,
        isAutorepeat: Bool,
        nowNs: UInt64
    ) -> KeyboardGateDecision? {
        advance(nowNs: nowNs)

        switch phase {
        case .idle:
            return nil

        case .locked:
            let decision = KeyboardGatePolicy.evaluate(event)
            if decision == .block, kind == .keyDown, blockedKeyCount < Int.max {
                blockedKeyCount += 1
            }
            return decision

        case .draining:
            if case .passThrough = KeyboardGatePolicy.evaluate(event) {
                return nil
            }
            switch kind {
            case .keyUp:
                return nil
            case .keyDown:
                if isAutorepeat {
                    return .block
                }
                // First fresh key press after the lock: the user is typing deliberately again.
                phase = .idle
                return nil
            }
        }
    }
}
