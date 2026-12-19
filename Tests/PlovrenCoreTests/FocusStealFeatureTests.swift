import XCTest
@testable import PlovrenCore

final class FocusStealFeatureTests: XCTestCase {
    func testUnexpectedFocusStealTriggersWhenTextboxActive() {
        let detector = FocusStealDetector(intentionalSwitchWindowMs: 500)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let event = detector.evaluateAppActivation(
            isProtectionArmed: true,
            previousStatus: .textboxActive(appBundleID: "com.apple.Notes", role: "AXTextArea"),
            previousPID: 4242,
            newAppBundleID: "com.apple.calculator",
            now: now
        )

        XCTAssertEqual(
            event,
            FocusStealEvent(
                timestampUTC: now,
                sourceAppBundleID: "com.apple.calculator",
                targetAppBundleID: "com.apple.Notes",
                targetAppPID: 4242,
                targetRole: "AXTextArea"
            )
        )
    }

    func testIntentionalSwitchWithinWindowSuppressesTrigger() {
        var detector = FocusStealDetector(intentionalSwitchWindowMs: 500)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        for signal in [IntentionalSwitchSignal.mouseClick, .cmdTab, .cmdSpace] {
            detector.recordIntentionalSwitch(signal: signal, at: t0)
            let withinWindow = t0.addingTimeInterval(0.35) // 350ms <= 500ms

            let event = detector.evaluateAppActivation(
                isProtectionArmed: true,
                previousStatus: .textboxActive(appBundleID: "com.apple.TextEdit", role: "AXTextArea"),
                previousPID: 1001,
                newAppBundleID: "com.apple.Safari",
                now: withinWindow
            )
            XCTAssertNil(event, "Expected \(signal.rawValue) within 500ms to suppress focus-steal trigger.")
        }
    }

    func testExpiredIntentionalSwitchStillTriggersProtection() {
        var detector = FocusStealDetector(intentionalSwitchWindowMs: 500)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        detector.recordIntentionalSwitch(signal: .mouseClick, at: t0)

        let afterWindow = t0.addingTimeInterval(0.75) // 750ms > 500ms
        let event = detector.evaluateAppActivation(
            isProtectionArmed: true,
            previousStatus: .textboxActive(appBundleID: "com.apple.TextEdit", role: "AXTextArea"),
            previousPID: 1001,
            newAppBundleID: "com.suspicious.Popup",
            now: afterWindow
        )
        XCTAssertNotNil(event)
        XCTAssertEqual(event?.sourceAppBundleID, "com.suspicious.Popup")
    }

    func testIdleOrPausedOrSelfActivationDoesNotTrigger() {
        let detector = FocusStealDetector()
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // Idle state (no textbox active)
        XCTAssertNil(
            detector.evaluateAppActivation(
                isProtectionArmed: true,
                previousStatus: .idle(frontmostBundleID: "com.apple.finder"),
                previousPID: 123,
                newAppBundleID: "com.apple.calculator",
                now: now
            )
        )

        // Paused protection
        XCTAssertNil(
            detector.evaluateAppActivation(
                isProtectionArmed: false,
                previousStatus: .textboxActive(appBundleID: "com.apple.Notes", role: "AXTextArea"),
                previousPID: 123,
                newAppBundleID: "com.apple.calculator",
                now: now
            )
        )

        // Switching to same app
        XCTAssertNil(
            detector.evaluateAppActivation(
                isProtectionArmed: true,
                previousStatus: .textboxActive(appBundleID: "com.apple.Notes", role: "AXTextArea"),
                previousPID: 123,
                newAppBundleID: "com.apple.Notes",
                now: now
            )
        )

        // Switching to Plovren itself
        XCTAssertNil(
            detector.evaluateAppActivation(
                isProtectionArmed: true,
                previousStatus: .textboxActive(appBundleID: "com.apple.Notes", role: "AXTextArea"),
                previousPID: 123,
                newAppBundleID: "com.crispvanelabs.plovren",
                now: now
            )
        )

        // Empty source bundle ID
        XCTAssertNil(
            detector.evaluateAppActivation(
                isProtectionArmed: true,
                previousStatus: .textboxActive(appBundleID: "com.apple.Notes", role: "AXTextArea"),
                previousPID: 123,
                newAppBundleID: "   ",
                now: now
            )
        )
    }

    func testWindowMinimizeActionDisplayNames() {
        XCTAssertEqual(WindowMinimizeAction.minimizedWindow.displayName, "Minimised App Window")
        XCTAssertEqual(WindowMinimizeAction.hidFullScreenFallback.displayName, "Hid App (Full-Screen Fallback)")
        XCTAssertEqual(WindowMinimizeAction.failedNoAccessibleWindow.displayName, "Unable to Minimise Window")
    }
}
