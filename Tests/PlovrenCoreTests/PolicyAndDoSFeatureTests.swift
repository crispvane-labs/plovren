import XCTest
@testable import PlovrenCore

final class PolicyAndDoSFeatureTests: XCTestCase {
    func testAntiDoSQuarantinesOnThirdTriggerWithinTwoMinutes() {
        var guardEngine = DoSGuard(threshold: 3, windowSeconds: 120)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertFalse(guardEngine.recordTrigger(sourceBundleID: "com.spam.Popup", at: t0))
        XCTAssertFalse(guardEngine.recordTrigger(sourceBundleID: "com.spam.Popup", at: t0.addingTimeInterval(30)))
        XCTAssertTrue(guardEngine.recordTrigger(sourceBundleID: "com.spam.Popup", at: t0.addingTimeInterval(60)))
        XCTAssertTrue(guardEngine.isQuarantined("com.spam.Popup"))

        // Releasing quarantine resets state cleanly
        guardEngine.releaseQuarantine(for: "com.spam.Popup")
        XCTAssertFalse(guardEngine.isQuarantined("com.spam.Popup"))
        XCTAssertFalse(guardEngine.recordTrigger(sourceBundleID: "com.spam.Popup", at: t0.addingTimeInterval(90)))
    }

    func testAntiDoSDoesNotTripWhenTriggersAreOutsideWindowOrDifferentApps() {
        var guardEngine = DoSGuard(threshold: 3, windowSeconds: 120)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertFalse(guardEngine.recordTrigger(sourceBundleID: "com.app.One", at: t0))
        XCTAssertFalse(guardEngine.recordTrigger(sourceBundleID: "com.app.Two", at: t0.addingTimeInterval(10)))
        XCTAssertFalse(guardEngine.recordTrigger(sourceBundleID: "com.app.One", at: t0.addingTimeInterval(20)))
        // 3rd trigger for com.app.One is 130s after t0 (> 120s window), so t0 expired
        XCTAssertFalse(guardEngine.recordTrigger(sourceBundleID: "com.app.One", at: t0.addingTimeInterval(130)))
        XCTAssertFalse(guardEngine.isQuarantined("com.app.One"))
    }

    func testPolicyEnginePrecedenceAllowlistQuarantinePerAppAndGlobalDefault() {
        var engine = PolicyEngine(defaultMode: .v2MinimizeAndLock)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let makeEvent: (String, TimeInterval) -> FocusStealEvent = { source, offset in
            FocusStealEvent(
                timestampUTC: t0.addingTimeInterval(offset),
                sourceAppBundleID: source,
                targetAppBundleID: "com.apple.Notes",
                targetAppPID: 500,
                targetRole: "AXTextArea"
            )
        }

        // Allowlisted app is ignored and does not trigger quarantine
        engine.setOverride(.allowlisted, for: "com.raycast.macos")
        XCTAssertEqual(engine.resolveAction(for: makeEvent("com.raycast.macos", 0)), .allowlistedIgnored)
        XCTAssertEqual(engine.resolveAction(for: makeEvent("com.raycast.macos", 5)), .allowlistedIgnored)
        XCTAssertEqual(engine.resolveAction(for: makeEvent("com.raycast.macos", 10)), .allowlistedIgnored)
        XCTAssertFalse(engine.dosGuard.isQuarantined("com.raycast.macos"))

        // Per-app V1 override supersedes global V2 default
        engine.setOverride(.v1DeferredBanner, for: "com.apple.Mail")
        XCTAssertEqual(engine.resolveAction(for: makeEvent("com.apple.Mail", 0)), .v1DeferredBanner)

        // Default V2 applies to unknown apps, then 3rd rapid steal trips Anti-DoS Quarantine
        XCTAssertEqual(engine.resolveAction(for: makeEvent("com.rogue.Alert", 0)), .v2MinimizeAndLock)
        XCTAssertEqual(engine.resolveAction(for: makeEvent("com.rogue.Alert", 15)), .v2MinimizeAndLock)
        XCTAssertEqual(engine.resolveAction(for: makeEvent("com.rogue.Alert", 30)), .antiDoSQuarantined)
    }

    func testBundleIDValidation() {
        XCTAssertEqual(PolicyEngine.validateBundleID("com.apple.calculator"), .valid("com.apple.calculator"))
        XCTAssertEqual(PolicyEngine.validateBundleID("  org.example.App_1-beta  "), .valid("org.example.App_1-beta"))
        XCTAssertEqual(PolicyEngine.validateBundleID(""), .empty)
        XCTAssertEqual(PolicyEngine.validateBundleID("   "), .empty)
        XCTAssertEqual(PolicyEngine.validateBundleID("notabundleid"), .invalidFormat)
        XCTAssertEqual(PolicyEngine.validateBundleID(".leading.dot"), .invalidFormat)
        XCTAssertEqual(PolicyEngine.validateBundleID("bad bundle id.app"), .invalidFormat)
    }
}
