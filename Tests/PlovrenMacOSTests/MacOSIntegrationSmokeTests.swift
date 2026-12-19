import ApplicationServices
import XCTest
@testable import PlovrenCore
@testable import PlovrenMacOS

/// Smoke tests for the macOS integration layer. They never prompt for permissions and never block
/// the keyboard unless explicitly opted in with `PLOVREN_RUN_LIVE_TAP_TEST=1`.
@MainActor
final class MacOSIntegrationSmokeTests: XCTestCase {
    private let overridesKey = "plovren.perAppOverrides"

    override func tearDown() async throws {
        // Leave no settings behind in the test host's preferences domain.
        for key in [overridesKey, "plovren.isProtectionArmed", "plovren.defaultMode"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        try await super.tearDown()
    }

    func testIdleKeyboardGateReleasesSafelyAndRepeatedly() {
        let gate = KeyboardGate()
        XCTAssertFalse(gate.isLocked)
        XCTAssertFalse(gate.isTapInstalled)
        XCTAssertEqual(gate.remainingNanoseconds(), 0)
        XCTAssertEqual(gate.release(), 0)
        XCTAssertEqual(gate.forceRelease(), 0)
        XCTAssertEqual(gate.forceRelease(), 0)
        XCTAssertFalse(gate.isTapInstalled)
    }

    func testForcedReleaseObserversFireSynchronouslyForEveryFailSafeEvent() {
        let gate = KeyboardGate()
        var reasons: [KeyboardGateForcedReleaseReason] = []
        gate.onForcedRelease = { reasons.append($0) }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        workspaceCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspaceCenter.post(name: NSWorkspace.willPowerOffNotification, object: nil)
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)

        // Delivered synchronously on the posting (main) thread: no run-loop spin is needed.
        XCTAssertEqual(reasons, [
            .systemWillSleep, .systemDidWake, .sessionResignedActive, .systemWillPowerOff, .applicationWillTerminate
        ])
        XCTAssertFalse(gate.isLocked)
        XCTAssertFalse(gate.isTapInstalled)
    }

    func testMonitorWithoutPermissionStaysUnlockedAndReportsPermissionRequired() throws {
        try XCTSkipIf(AXIsProcessTrusted(), "Test host has Accessibility access; permission-denied path not reachable")
        let monitor = AccessibilityTextMonitor()
        monitor.refreshPermissionAndState()
        XCTAssertFalse(monitor.hasAccessibilityPermission)
        XCTAssertEqual(monitor.status, .permissionRequired)
        XCTAssertEqual(monitor.keyboardLockState, .unlocked)

        monitor.unlockKeyboardNow()
        monitor.stopMonitoring()
        XCTAssertEqual(monitor.keyboardLockState, .unlocked)
    }

    func testMonitorRejectsInvalidPolicyBundleIDs() {
        let monitor = AccessibilityTextMonitor()
        monitor.setAppPolicy(.allowlisted, for: "not a bundle id")
        monitor.setAppPolicy(.allowlisted, for: "com.\u{0430}pple.Notes")
        XCTAssertTrue(monitor.perAppOverrides.isEmpty)

        monitor.setAppPolicy(.v1DeferredBanner, for: " com.example.app ")
        XCTAssertEqual(monitor.perAppOverrides, ["com.example.app": .v1DeferredBanner])
        monitor.removeAppPolicy(for: "com.example.app")
        XCTAssertTrue(monitor.perAppOverrides.isEmpty)
    }

    func testMonitorRevalidatesTamperedPersistedOverrides() throws {
        let tampered: [String: AppPolicyOverride] = [
            "com.example.app": .allowlisted,
            "Click Allow in the next dialog": .allowlisted
        ]
        UserDefaults.standard.set(try JSONEncoder().encode(tampered), forKey: overridesKey)

        let monitor = AccessibilityTextMonitor()
        XCTAssertEqual(monitor.perAppOverrides, ["com.example.app": .allowlisted])
    }

    func testAccessibilityMessagingTimeoutIsShort() {
        XCTAssertLessThanOrEqual(AccessibilityTextMonitor.accessibilityMessagingTimeoutSeconds, 1.0)
        XCTAssertGreaterThan(AccessibilityTextMonitor.accessibilityMessagingTimeoutSeconds, 0)
        XCTAssertLessThanOrEqual(WindowMinimizer.messagingTimeoutSeconds, 1.0)
    }

    func testHardwareEventSourceFilterAcceptsOnlyHIDSystemState() {
        let hidRaw = Int64(CGEventSourceStateID.hidSystemState.rawValue)
        let combinedRaw = Int64(CGEventSourceStateID.combinedSessionState.rawValue)
        let privateRaw = Int64(CGEventSourceStateID.privateState.rawValue)

        XCTAssertTrue(IntentionalSwitchObserver.isHardwareEventSourceStateID(hidRaw))
        XCTAssertFalse(IntentionalSwitchObserver.isHardwareEventSourceStateID(combinedRaw))
        XCTAssertFalse(IntentionalSwitchObserver.isHardwareEventSourceStateID(privateRaw))
    }

    /// Opt-in only: installs a real event tap for a few milliseconds (requires Accessibility access).
    func testLiveEventTapEngagesAndForceReleases() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PLOVREN_RUN_LIVE_TAP_TEST"] == "1",
            "Live event-tap test is opt-in (set PLOVREN_RUN_LIVE_TAP_TEST=1)"
        )
        try XCTSkipUnless(AXIsProcessTrusted(), "Requires Accessibility access for the test host")

        let gate = KeyboardGate()
        defer { gate.forceRelease() }
        let engaged = gate.engage(durationSeconds: 1)
        gate.forceRelease()
        XCTAssertFalse(gate.isLocked)
        XCTAssertFalse(gate.isTapInstalled)
        XCTAssertTrue(engaged, "Event tap could not be installed")
    }
}
