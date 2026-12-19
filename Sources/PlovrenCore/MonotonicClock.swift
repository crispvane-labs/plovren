import Foundation

/// Monotonic time source used for every security-relevant deadline (keyboard lock expiry,
/// active-textbox recency). Unlike `Date`, it cannot be moved backwards or forwards by a
/// wall-clock change, NTP step, or time-zone change, and it keeps advancing across system sleep.
public enum MonotonicClock {
    public static let nanosecondsPerSecond: UInt64 = 1_000_000_000
    public static let nanosecondsPerMillisecond: UInt64 = 1_000_000

    public static func nowNanoseconds() -> UInt64 {
        #if canImport(Darwin)
        return clock_gettime_nsec_np(CLOCK_MONOTONIC)
        #else
        return DispatchTime.now().uptimeNanoseconds
        #endif
    }
}
