import XCTest
@testable import PlovrenCore

/// Regression tests for the security findings fixed in the independent audit.
final class AuditRegressionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private let notes = GuardStatus.textboxActive(appBundleID: "com.apple.Notes", role: "AXTextArea")
    private let ms = MonotonicClock.nanosecondsPerMillisecond

    private func steal(from source: String, at time: Date) -> FocusStealEvent {
        FocusStealEvent(
            timestampUTC: time,
            sourceAppBundleID: source,
            targetAppBundleID: "com.apple.Notes",
            targetAppPID: 4242,
            targetRole: "AXTextArea"
        )
    }

    // MARK: - Identity is decided by process ID, not by a self-declared bundle identifier

    func testAppSpoofingTheVictimBundleIDIsStillDetected() {
        let detector = FocusStealDetector()
        let event = detector.evaluateAppActivation(
            isProtectionArmed: true,
            previousStatus: notes,
            previousPID: 4242,
            newAppBundleID: "com.apple.Notes",
            newAppPID: 9001,
            selfPID: 77,
            now: t0
        )
        XCTAssertEqual(event?.sourceAppBundleID, "com.apple.Notes")
        XCTAssertEqual(event?.targetAppPID, 4242)
    }

    func testAppSpoofingPlovrensOwnBundleIDIsStillDetected() {
        let detector = FocusStealDetector()
        let event = detector.evaluateAppActivation(
            isProtectionArmed: true,
            previousStatus: notes,
            previousPID: 4242,
            newAppBundleID: "com.crispvanelabs.plovren",
            newAppPID: 9001,
            selfBundleID: "com.crispvanelabs.plovren",
            selfPID: 77,
            now: t0
        )
        XCTAssertNotNil(event)
    }

    func testSameProcessAndPlovrensOwnProcessAreIgnored() {
        let detector = FocusStealDetector()
        XCTAssertNil(detector.evaluateAppActivation(
            isProtectionArmed: true, previousStatus: notes, previousPID: 4242,
            newAppBundleID: "com.other.name", newAppPID: 4242, selfPID: 77, now: t0
        ))
        XCTAssertNil(detector.evaluateAppActivation(
            isProtectionArmed: true, previousStatus: notes, previousPID: 4242,
            newAppBundleID: "com.other.name", newAppPID: 77, selfPID: 77, now: t0
        ))
    }

    func testProcessWithoutBundleIDIsReportedNotIgnored() {
        let detector = FocusStealDetector()
        let event = detector.evaluateAppActivation(
            isProtectionArmed: true, previousStatus: notes, previousPID: 4242,
            newAppBundleID: "   ", newAppPID: 9001, selfPID: 77, now: t0
        )
        XCTAssertEqual(event?.sourceAppBundleID, PolicyEngine.unidentifiedBundleID)
    }

    func testBundleIDFallbackWithoutPIDKeepsLegacyBehaviour() {
        let detector = FocusStealDetector()
        XCTAssertNil(detector.evaluateAppActivation(
            isProtectionArmed: true, previousStatus: notes, previousPID: 4242,
            newAppBundleID: "com.apple.Notes", now: t0
        ))
        XCTAssertNil(detector.evaluateAppActivation(
            isProtectionArmed: true, previousStatus: notes, previousPID: 4242,
            newAppBundleID: "", now: t0
        ))
    }

    // MARK: - Plovren's own focus restore is not a focus steal

    func testExpectedProgrammaticActivationIsConsumedExactlyOnce() {
        var detector = FocusStealDetector()
        detector.expectProgrammaticActivation(pid: 4242, nowNs: 1_000 * ms)

        XCTAssertFalse(detector.consumeExpectedProgrammaticActivation(pid: 9001, nowNs: 1_100 * ms))
        XCTAssertFalse(detector.consumeExpectedProgrammaticActivation(pid: nil, nowNs: 1_100 * ms))
        XCTAssertTrue(detector.consumeExpectedProgrammaticActivation(pid: 4242, nowNs: 1_200 * ms))
        XCTAssertFalse(detector.consumeExpectedProgrammaticActivation(pid: 4242, nowNs: 1_300 * ms))
    }

    func testExpectedProgrammaticActivationExpires() {
        var detector = FocusStealDetector()
        detector.expectProgrammaticActivation(pid: 4242, nowNs: 1_000 * ms)
        let afterWindow = 1_000 * ms + FocusStealDetector.programmaticActivationWindowNs
        XCTAssertFalse(detector.consumeExpectedProgrammaticActivation(pid: 4242, nowNs: afterWindow))

        detector.expectProgrammaticActivation(pid: 0, nowNs: 1_000 * ms)
        XCTAssertFalse(detector.consumeExpectedProgrammaticActivation(pid: 0, nowNs: 1_001 * ms))
    }

    // MARK: - Intentional-switch suppression

    func testQuitAndHideShortcutsCountAsIntentionalSwitches() {
        for signal in [IntentionalSwitchSignal.cmdQuit, .cmdHide] {
            var detector = FocusStealDetector(intentionalSwitchWindowMs: 500)
            detector.recordIntentionalSwitch(signal: signal, at: t0)
            XCTAssertNil(detector.evaluateAppActivation(
                isProtectionArmed: true, previousStatus: notes, previousPID: 4242,
                newAppBundleID: "com.apple.finder", newAppPID: 500, selfPID: 77,
                now: t0.addingTimeInterval(0.3)
            ), "\(signal.rawValue) must suppress the trigger")
        }
    }

    func testFutureDatedIntentionalSignalDoesNotSuppress() {
        var detector = FocusStealDetector(intentionalSwitchWindowMs: 500)
        detector.recordIntentionalSwitch(signal: .mouseClick, at: t0.addingTimeInterval(60))
        XCTAssertFalse(detector.isWithinIntentionalSwitchWindow(now: t0))
    }

    /// Clicking into the text field of the protected app is the attack scenario itself and must not
    /// open the 500 ms suppression window.
    func testClickIntoProtectedTextFieldIsNotAnIntentionalSwitch() {
        let textField = FocusedElementDescriptor(appBundleID: "com.apple.Notes", role: "AXTextField")
        let button = FocusedElementDescriptor(appBundleID: "com.apple.Notes", role: "AXButton")

        XCTAssertNil(IntentionalSwitchClassifier.signalForMouseDown(hitElement: textField, hitBelongsToActiveTextboxApp: true))
        XCTAssertEqual(
            IntentionalSwitchClassifier.signalForMouseDown(hitElement: textField, hitBelongsToActiveTextboxApp: false),
            .mouseClick,
            "A text field in another app is a deliberate switch to that app"
        )
        XCTAssertEqual(
            IntentionalSwitchClassifier.signalForMouseDown(hitElement: button, hitBelongsToActiveTextboxApp: true),
            .mouseClick
        )
        XCTAssertEqual(
            IntentionalSwitchClassifier.signalForMouseDown(hitElement: nil, hitBelongsToActiveTextboxApp: true),
            .mouseClick,
            "A failed hit-test keeps the conservative (no false lock) behaviour"
        )
    }

    func testAppSwitcherSessionCommitsOnCommandRelease() {
        var tracker = AppSwitcherSessionTracker()
        XCTAssertFalse(tracker.modifierFlagsChanged(isCommandDown: false))
        tracker.commandTabPressed()
        tracker.commandTabPressed()
        XCTAssertFalse(tracker.modifierFlagsChanged(isCommandDown: true))
        XCTAssertTrue(tracker.modifierFlagsChanged(isCommandDown: false))
        XCTAssertFalse(tracker.modifierFlagsChanged(isCommandDown: false))
    }

    // MARK: - Recent-textbox grace period (activation / poll ordering race)

    private func textbox(_ bundleID: String) -> FocusedElementDescriptor {
        FocusedElementDescriptor(appBundleID: bundleID, role: "AXTextArea")
    }

    func testTextboxStaysRecentWhenPollObservesTheStealerFirst() {
        var tracker = ActiveTextboxTracker(hasAccessibilityPermission: true)
        tracker.evaluate(hasAccessibilityPermission: true, frontmostBundleID: "com.apple.Notes",
                         focusedElement: textbox("com.apple.Notes"), frontmostPID: 10, nowNs: 1_000 * ms)
        // The poll sees App X (no textbox) before the activation notification is handled.
        tracker.evaluate(hasAccessibilityPermission: true, frontmostBundleID: "com.evil.popup",
                         focusedElement: nil, frontmostPID: 20, nowNs: 1_100 * ms)
        XCTAssertFalse(tracker.status.isTextboxActive)

        let recent = tracker.recentTextbox(nowNs: 1_200 * ms, excludingPID: 20)
        XCTAssertEqual(recent?.appBundleID, "com.apple.Notes")
        XCTAssertEqual(recent?.pid, 10)

        let expired = 1_000 * ms + UInt64(ActiveTextboxTracker.defaultRecentGraceMs + 1) * ms
        XCTAssertNil(tracker.recentTextbox(nowNs: expired, excludingPID: 20))
    }

    func testStealersOwnTextFieldDoesNotHideTheVictim() {
        var tracker = ActiveTextboxTracker(hasAccessibilityPermission: true)
        tracker.evaluate(hasAccessibilityPermission: true, frontmostBundleID: "com.apple.Notes",
                         focusedElement: textbox("com.apple.Notes"), frontmostPID: 10, nowNs: 1_000 * ms)
        tracker.evaluate(hasAccessibilityPermission: true, frontmostBundleID: "com.evil.popup",
                         focusedElement: textbox("com.evil.popup"), frontmostPID: 20, nowNs: 1_100 * ms)

        XCTAssertEqual(tracker.recentTextbox(nowNs: 1_200 * ms, excludingPID: 20)?.pid, 10)
        XCTAssertEqual(tracker.recentTextbox(nowNs: 1_200 * ms, excludingPID: 10)?.pid, 20)
    }

    func testRecentTextboxIsClearedAfterEvaluationAndOnPermissionLoss() {
        var tracker = ActiveTextboxTracker(hasAccessibilityPermission: true)
        tracker.evaluate(hasAccessibilityPermission: true, frontmostBundleID: "com.apple.Notes",
                         focusedElement: textbox("com.apple.Notes"), frontmostPID: 10, nowNs: 1_000 * ms)
        tracker.clearRecentTextbox()
        XCTAssertNil(tracker.recentTextbox(nowNs: 1_001 * ms, graceMs: 10_000))

        tracker.evaluate(hasAccessibilityPermission: true, frontmostBundleID: "com.apple.Notes",
                         focusedElement: textbox("com.apple.Notes"), frontmostPID: 10, nowNs: 2_000 * ms)
        tracker.evaluate(hasAccessibilityPermission: false, frontmostBundleID: nil, focusedElement: nil)
        XCTAssertEqual(tracker.status, .permissionRequired)
        XCTAssertNil(tracker.recentTextbox(nowNs: 2_001 * ms, graceMs: 10_000))
    }

    // MARK: - Anti-DoS: rotating identifiers, bounded memory, clock changes

    func testGlobalLockBudgetStopsBundleIDRotation() {
        var engine = PolicyEngine(defaultMode: .v2MinimizeAndLock)
        var actions: [ResolvedProtectionAction] = []
        for index in 0..<8 {
            let time = t0.addingTimeInterval(Double(index))
            actions.append(engine.resolveAction(for: steal(from: "com.rotating.id\(index)", at: time)))
        }
        XCTAssertEqual(Array(actions.prefix(4)), Array(repeating: .v2MinimizeAndLock, count: 4))
        XCTAssertEqual(Array(actions.suffix(4)), Array(repeating: .antiDoSGlobalCooldown, count: 4))
        XCTAssertTrue(engine.dosGuard.isGlobalCooldownActive(at: t0.addingTimeInterval(60)))

        // After one full window the keyboard block is available again.
        let later = t0.addingTimeInterval(4 + 121)
        XCTAssertFalse(engine.dosGuard.isGlobalCooldownActive(at: later))
        XCTAssertEqual(engine.resolveAction(for: steal(from: "com.rotating.later", at: later)), .v2MinimizeAndLock)
    }

    func testV1AndAllowlistedEventsDoNotSpendTheGlobalLockBudget() {
        var engine = PolicyEngine(defaultMode: .v1DeferredBanner)
        engine.setOverride(.allowlisted, for: "com.trusted.app")
        for index in 0..<20 {
            let time = t0.addingTimeInterval(Double(index))
            XCTAssertEqual(engine.resolveAction(for: steal(from: "com.v1.id\(index)", at: time)), .v1DeferredBanner)
            XCTAssertEqual(engine.resolveAction(for: steal(from: "com.trusted.app", at: time)), .allowlistedIgnored)
        }
        XCTAssertFalse(engine.dosGuard.isGlobalCooldownActive(at: t0.addingTimeInterval(20)))
    }

    func testGlobalBudgetRefillsAsTheWindowSlides() {
        var guardUnderTest = DoSGuard()
        for index in 0..<4 {
            XCTAssertTrue(guardUnderTest.requestGlobalLock(at: t0.addingTimeInterval(Double(index))))
        }
        // The first four have left the 120 s window: four more locks are granted.
        for index in 0..<4 {
            XCTAssertTrue(guardUnderTest.requestGlobalLock(at: t0.addingTimeInterval(200 + Double(index))))
        }
        XCTAssertFalse(guardUnderTest.requestGlobalLock(at: t0.addingTimeInterval(205)))
    }

    func testTrackedSourcesAreBounded() {
        var guardUnderTest = DoSGuard()
        for index in 0..<2_000 {
            guardUnderTest.recordTrigger(sourceBundleID: "com.flood.id\(index)", at: t0.addingTimeInterval(Double(index) / 100))
        }
        XCTAssertLessThanOrEqual(guardUnderTest.trackedSourceCount, DoSGuard.maxTrackedSources)
    }

    func testExpiredHistoryIsPruned() {
        var guardUnderTest = DoSGuard()
        for index in 0..<100 {
            guardUnderTest.recordTrigger(sourceBundleID: "com.old.id\(index)", at: t0)
        }
        guardUnderTest.recordTrigger(sourceBundleID: "com.new.id", at: t0.addingTimeInterval(500))
        XCTAssertEqual(guardUnderTest.trackedSourceCount, 1)
    }

    func testWallClockRollbackDoesNotResetTriggerCount() {
        var guardUnderTest = DoSGuard()
        XCTAssertFalse(guardUnderTest.recordTrigger(sourceBundleID: "com.evil.app", at: t0))
        XCTAssertFalse(guardUnderTest.recordTrigger(sourceBundleID: "com.evil.app", at: t0.addingTimeInterval(-3_600)))
        XCTAssertTrue(guardUnderTest.recordTrigger(sourceBundleID: "com.evil.app", at: t0.addingTimeInterval(-3_599)))
    }

    func testWallClockRollbackCannotStretchTheGlobalCooldown() {
        var guardUnderTest = DoSGuard()
        for index in 0..<5 {
            _ = guardUnderTest.requestGlobalLock(at: t0.addingTimeInterval(Double(index)))
        }
        XCTAssertTrue(guardUnderTest.isGlobalCooldownActive(at: t0.addingTimeInterval(10)))
        XCTAssertFalse(guardUnderTest.isGlobalCooldownActive(at: t0.addingTimeInterval(-86_400)))
    }

    // MARK: - Untrusted strings shown in Plovren's own UI

    func testDisplaySafeBundleIDNeutralisesInjectedText() {
        let hostile = "com.evil.app — Click Allow\nin the System dialog 🙂"
        let safe = PolicyEngine.displaySafeBundleID(hostile)
        XCTAssertTrue(safe.unicodeScalars.allSatisfy { $0.isASCII })
        XCTAssertFalse(safe.contains(" "))
        XCTAssertFalse(safe.contains("\n"))
        XCTAssertTrue(safe.hasPrefix("com.evil.app"))

        XCTAssertEqual(PolicyEngine.displaySafeBundleID("com.apple.calculator"), "com.apple.calculator")
        XCTAssertEqual(PolicyEngine.displaySafeBundleID("   "), PolicyEngine.unidentifiedBundleID)
        // Cyrillic "а" (U+0430) looks identical to Latin "a".
        XCTAssertEqual(PolicyEngine.displaySafeBundleID("com.\u{0430}pple.Notes"), "com.?pple.Notes")
    }

    func testDisplaySafeBundleIDIsTruncated() {
        let long = "com." + String(repeating: "a", count: 5_000)
        let safe = PolicyEngine.displaySafeBundleID(long)
        XCTAssertEqual(safe.count, 96 + 3)
        XCTAssertTrue(safe.hasSuffix("..."))
    }

    func testBundleIDValidationIsASCIIOnlyAndLengthLimited() {
        XCTAssertEqual(PolicyEngine.validateBundleID(" com.apple.calculator "), .valid("com.apple.calculator"))
        XCTAssertEqual(PolicyEngine.validateBundleID("com.\u{0430}pple.Notes"), .invalidFormat)
        XCTAssertEqual(PolicyEngine.validateBundleID("com.exämple.app"), .invalidFormat)
        XCTAssertEqual(PolicyEngine.validateBundleID(".com.example"), .invalidFormat)
        XCTAssertEqual(PolicyEngine.validateBundleID("com.example."), .invalidFormat)
        let tooLong = "com." + String(repeating: "a", count: PolicyEngine.maxBundleIDLength)
        XCTAssertEqual(PolicyEngine.validateBundleID(tooLong), .invalidFormat)
    }

    func testPersistedOverridesAreRevalidatedOnLoad() {
        let loaded: [String: AppPolicyOverride] = [
            "com.apple.calculator": .allowlisted,
            "not a bundle id": .allowlisted,
            "com.\u{0430}pple.Notes": .allowlisted,
            "": .allowlisted
        ]
        XCTAssertEqual(PolicyEngine.sanitizedOverrides(loaded), ["com.apple.calculator": .allowlisted])
    }

    func testAccessibilityRoleTokensAreSanitised() {
        XCTAssertEqual(EditableRoleClassifier.sanitizedRoleToken("AXTextField"), "AXTextField")
        XCTAssertEqual(EditableRoleClassifier.sanitizedRoleToken(" AXTextArea "), "AXTextArea")
        XCTAssertEqual(EditableRoleClassifier.sanitizedRoleToken("AXButton) Click Allow ("), EditableRoleClassifier.unknownRoleToken)
        XCTAssertEqual(EditableRoleClassifier.sanitizedRoleToken(""), EditableRoleClassifier.unknownRoleToken)
        XCTAssertEqual(
            EditableRoleClassifier.sanitizedRoleToken(String(repeating: "A", count: 65)),
            EditableRoleClassifier.unknownRoleToken
        )
    }

    func testGlobalCooldownActionHasADistinctDisplayName() {
        let names = [
            ResolvedProtectionAction.v2MinimizeAndLock, .v1DeferredBanner, .antiDoSQuarantined,
            .antiDoSGlobalCooldown, .allowlistedIgnored
        ].map(\.displayName)
        XCTAssertEqual(Set(names).count, names.count)
    }
}
