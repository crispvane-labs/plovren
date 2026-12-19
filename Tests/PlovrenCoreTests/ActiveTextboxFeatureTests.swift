import XCTest
@testable import PlovrenCore

final class ActiveTextboxFeatureTests: XCTestCase {
    func testDirectEditableRolesAreDetected() {
        let directRoles = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
        for role in directRoles {
            let descriptor = FocusedElementDescriptor(
                appBundleID: "com.apple.Notes",
                role: role
            )
            XCTAssertTrue(
                EditableRoleClassifier.isEditableTextInput(descriptor),
                "Expected \(role) to be classified as an editable text input."
            )
        }
    }

    func testConditionalWebAreaRequiresEditableOrSelectedRange() {
        let nonEditableWeb = FocusedElementDescriptor(
            appBundleID: "com.apple.Safari",
            role: "AXWebArea",
            isEditableAttribute: false,
            hasSelectedTextRange: false
        )
        XCTAssertFalse(EditableRoleClassifier.isEditableTextInput(nonEditableWeb))

        let editableWeb = FocusedElementDescriptor(
            appBundleID: "com.apple.Safari",
            role: "AXWebArea",
            isEditableAttribute: true,
            hasSelectedTextRange: false
        )
        XCTAssertTrue(EditableRoleClassifier.isEditableTextInput(editableWeb))

        let cursorInWebGroup = FocusedElementDescriptor(
            appBundleID: "com.google.Chrome",
            role: "AXGroup",
            isEditableAttribute: false,
            hasSelectedTextRange: true
        )
        XCTAssertTrue(EditableRoleClassifier.isEditableTextInput(cursorInWebGroup))
    }

    func testNonEditableControlsAreIgnored() {
        let nonEditableRoles = ["AXButton", "AXStaticText", "AXWindow", "AXMenuBar", ""]
        for role in nonEditableRoles {
            let descriptor = FocusedElementDescriptor(
                appBundleID: "com.apple.finder",
                role: role
            )
            XCTAssertFalse(
                EditableRoleClassifier.isEditableTextInput(descriptor),
                "Expected \(role) NOT to be classified as an editable text input."
            )
        }
    }

    func testSecureTextFieldSubroleIsDetected() {
        let descriptor = FocusedElementDescriptor(
            appBundleID: "com.example.App",
            role: "AXUnknown",
            subrole: "AXSecureTextField"
        )
        XCTAssertTrue(EditableRoleClassifier.isEditableTextInput(descriptor))
    }

    func testTrackerHandlesPermissionDeniedAndRecovery() {
        var tracker = ActiveTextboxTracker(hasAccessibilityPermission: false)
        XCTAssertEqual(tracker.status, .permissionRequired)

        let textElement = FocusedElementDescriptor(
            appBundleID: "com.apple.TextEdit",
            role: "AXTextArea"
        )

        // Even with a text element supplied, missing permission keeps status permissionRequired.
        let deniedStatus = tracker.evaluate(
            hasAccessibilityPermission: false,
            frontmostBundleID: "com.apple.TextEdit",
            focusedElement: textElement
        )
        XCTAssertEqual(deniedStatus, .permissionRequired)
        XCTAssertNil(tracker.lastKnownTextboxBundleID)

        // Once permission is granted, active textbox transitions immediately.
        let activeStatus = tracker.evaluate(
            hasAccessibilityPermission: true,
            frontmostBundleID: "com.apple.TextEdit",
            focusedElement: textElement
        )
        XCTAssertEqual(activeStatus, .textboxActive(appBundleID: "com.apple.TextEdit", role: "AXTextArea"))
        XCTAssertTrue(activeStatus.isTextboxActive)
        XCTAssertEqual(tracker.lastKnownTextboxBundleID, "com.apple.TextEdit")

        // Moving focus to a non-text element transitions cleanly back to idle.
        let idleStatus = tracker.evaluate(
            hasAccessibilityPermission: true,
            frontmostBundleID: "com.apple.finder",
            focusedElement: FocusedElementDescriptor(appBundleID: "com.apple.finder", role: "AXWindow")
        )
        XCTAssertEqual(idleStatus, .idle(frontmostBundleID: "com.apple.finder"))
        XCTAssertFalse(idleStatus.isTextboxActive)
    }

    func testLockDurationValidationAndDefault() {
        let defaultConfig = PlovrenConfiguration()
        XCTAssertEqual(defaultConfig.lockDurationSeconds, 30)
        XCTAssertEqual(defaultConfig.defaultMode, .v2MinimizeAndLock)

        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput("30"), .valid(30))
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput(" 1 "), .valid(1))
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput("120"), .valid(120))
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput(""), .empty)
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput("   "), .empty)
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput("abc"), .notANumber)
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput("0"), .outOfRange(min: 1, max: 120))
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput("-5"), .outOfRange(min: 1, max: 120))
        XCTAssertEqual(PlovrenConfiguration.validateLockDurationInput("121"), .outOfRange(min: 1, max: 120))
    }

    func testConfigurationClampsOutOfRangeValues() {
        XCTAssertEqual(PlovrenConfiguration(lockDurationSeconds: 0).lockDurationSeconds, 1)
        XCTAssertEqual(PlovrenConfiguration(lockDurationSeconds: 999).lockDurationSeconds, 120)
    }

    func testAppearanceModeIncludesAutoAndCyclesCleanly() {
        XCTAssertEqual(AppAppearanceMode.allCases, [.auto, .light, .dark])
        XCTAssertEqual(AppAppearanceMode.auto.displayName, "Auto mode")
        XCTAssertEqual(AppAppearanceMode.auto.nextCycledMode(), .light)
        XCTAssertEqual(AppAppearanceMode.light.nextCycledMode(), .dark)
        XCTAssertEqual(AppAppearanceMode.dark.nextCycledMode(), .auto)
    }
}
