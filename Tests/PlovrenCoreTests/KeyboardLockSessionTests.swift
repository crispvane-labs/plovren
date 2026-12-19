import XCTest
@testable import PlovrenCore

/// Regression tests for the fail-safe keyboard lock state machine that runs inside the event tap.
final class KeyboardLockSessionTests: XCTestCase {
    private let second = MonotonicClock.nanosecondsPerSecond
    private let start: UInt64 = 1_000 * MonotonicClock.nanosecondsPerSecond

    private func plainKey(_ keyCode: UInt16 = 0) -> KeyboardEventMeta {
        KeyboardEventMeta(keyCode: keyCode, hasCommand: false, hasOption: false, hasControl: false, isSystemDefined: false)
    }

    private var forceQuitKey: KeyboardEventMeta {
        KeyboardEventMeta(
            keyCode: KeyboardGatePolicy.keyCodeEscape,
            hasCommand: true,
            hasOption: true,
            hasControl: false,
            isSystemDefined: false
        )
    }

    func testIdleSessionNeverBlocks() {
        var session = KeyboardLockSession()
        XCTAssertNil(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: false, nowNs: start))
        XCTAssertFalse(session.isLocked(nowNs: start))
        XCTAssertFalse(session.needsEventTap(nowNs: start))
        XCTAssertEqual(session.remainingNanoseconds(nowNs: start), 0)
    }

    func testLockBlocksKeyDownAndKeyUpAndCountsOnlyKeyDowns() {
        var session = KeyboardLockSession()
        session.beginLock(nowNs: start, durationSeconds: 30)

        XCTAssertEqual(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: false, nowNs: start + 1), .block)
        XCTAssertEqual(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: true, nowNs: start + 2), .block)
        XCTAssertEqual(session.decide(event: plainKey(), kind: .keyUp, isAutorepeat: false, nowNs: start + 3), .block)
        XCTAssertEqual(session.blockedKeyCount, 2)
        XCTAssertTrue(session.isLocked(nowNs: start + 3))
    }

    /// The deadline is enforced by the decision itself: no timer, run loop, or main thread is involved.
    func testLockExpiresOnMonotonicDeadlineWithoutAnyTimer() {
        var session = KeyboardLockSession()
        let deadline = session.beginLock(nowNs: start, durationSeconds: 30)
        XCTAssertEqual(deadline, start + 30 * second)

        XCTAssertEqual(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: false, nowNs: deadline - 1), .block)
        XCTAssertFalse(session.isLocked(nowNs: deadline))
        XCTAssertEqual(session.remainingNanoseconds(nowNs: deadline), 0)
        XCTAssertNil(
            session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: false, nowNs: deadline),
            "A fresh key press at the deadline must pass"
        )
        XCTAssertFalse(session.needsEventTap(nowNs: deadline + 1))
    }

    func testDurationIsClampedToSupportedRange() {
        XCTAssertEqual(KeyboardLockSession.clampedDurationSeconds(0), 1)
        XCTAssertEqual(KeyboardLockSession.clampedDurationSeconds(-50), 1)
        XCTAssertEqual(KeyboardLockSession.clampedDurationSeconds(30), 30)
        XCTAssertEqual(KeyboardLockSession.clampedDurationSeconds(Int.max), 120)

        var session = KeyboardLockSession()
        XCTAssertEqual(session.beginLock(nowNs: start, durationSeconds: 86_400), start + 120 * second)
    }

    /// Re-triggering during a lock must never keep the keyboard locked beyond the continuous cap.
    func testRelockCannotExtendBeyondContinuousCap() {
        var session = KeyboardLockSession()
        session.beginLock(nowNs: start, durationSeconds: 120)
        XCTAssertEqual(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: false, nowNs: start + second), .block)

        var latestDeadline: UInt64 = 0
        for step in 1...200 {
            latestDeadline = session.beginLock(nowNs: start + UInt64(step) * second / 2, durationSeconds: 120)
        }
        XCTAssertEqual(latestDeadline, start + KeyboardLockSession.maxContinuousLockNanoseconds)
        XCTAssertEqual(session.blockedKeyCount, 1, "Re-lock keeps the blocked-key counter")
        XCTAssertFalse(session.isLocked(nowNs: start + 120 * second))
    }

    func testEmergencyShortcutsPassWhileLockedAndAreNotCounted() {
        var session = KeyboardLockSession()
        session.beginLock(nowNs: start, durationSeconds: 30)
        let decision = session.decide(event: forceQuitKey, kind: .keyDown, isAutorepeat: false, nowNs: start + 1)
        XCTAssertEqual(decision, .passThrough(.forceQuit))
        XCTAssertEqual(session.blockedKeyCount, 0)
    }

    /// A key held down through the lock must not start typing into the focus-stealing app on unlock.
    func testHeldKeyAutorepeatIsDrainedAfterUnlock() {
        var session = KeyboardLockSession()
        session.beginLock(nowNs: start, durationSeconds: 30)
        let unlockAt = start + 5 * second
        session.endLock(nowNs: unlockAt, drainHeldKeys: true)

        XCTAssertFalse(session.isLocked(nowNs: unlockAt))
        XCTAssertTrue(session.needsEventTap(nowNs: unlockAt))
        XCTAssertEqual(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: true, nowNs: unlockAt + 1), .block)
        XCTAssertNil(session.decide(event: plainKey(), kind: .keyUp, isAutorepeat: false, nowNs: unlockAt + 2))
        XCTAssertNil(session.decide(event: forceQuitKey, kind: .keyDown, isAutorepeat: true, nowNs: unlockAt + 3))

        // The first deliberate key press ends the drain phase for good.
        XCTAssertNil(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: false, nowNs: unlockAt + 4))
        XCTAssertNil(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: true, nowNs: unlockAt + 5))
        XCTAssertFalse(session.needsEventTap(nowNs: unlockAt + 5))
    }

    func testDrainPhaseEndsOnItsOwn() {
        var session = KeyboardLockSession()
        session.beginLock(nowNs: start, durationSeconds: 1)
        let expiry = start + second
        XCTAssertTrue(session.needsEventTap(nowNs: expiry + 1))
        let drainEnd = expiry + KeyboardLockSession.drainNanoseconds
        XCTAssertFalse(session.needsEventTap(nowNs: drainEnd))
        XCTAssertNil(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: true, nowNs: drainEnd))
    }

    func testForceReleaseUnblocksImmediatelyAndIsIdempotent() {
        var session = KeyboardLockSession()
        session.beginLock(nowNs: start, durationSeconds: 120)
        session.forceRelease()
        session.forceRelease()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertNil(session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: true, nowNs: start + 1))
        XCTAssertFalse(session.needsEventTap(nowNs: start + 1))
    }

    func testNewLockAfterReleaseResetsCounter() {
        var session = KeyboardLockSession()
        session.beginLock(nowNs: start, durationSeconds: 5)
        _ = session.decide(event: plainKey(), kind: .keyDown, isAutorepeat: false, nowNs: start + 1)
        session.forceRelease()
        session.beginLock(nowNs: start + 10 * second, durationSeconds: 5)
        XCTAssertEqual(session.blockedKeyCount, 0)
    }

    func testMonotonicClockNeverGoesBackwards() {
        let first = MonotonicClock.nowNanoseconds()
        let second = MonotonicClock.nowNanoseconds()
        XCTAssertGreaterThan(first, 0)
        XCTAssertGreaterThanOrEqual(second, first)
    }
}
