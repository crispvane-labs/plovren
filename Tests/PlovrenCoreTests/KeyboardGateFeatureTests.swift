import XCTest
@testable import PlovrenCore

final class KeyboardGateFeatureTests: XCTestCase {
    func testNormalTypingAndConfirmationKeysAreBlocked() {
        // Return (36), Space (49), 'Y' (16), 'A' (0), Cmd+Return
        let blockedEvents: [KeyboardEventMeta] = [
            KeyboardEventMeta(keyCode: 36), // Return
            KeyboardEventMeta(keyCode: 49), // Space
            KeyboardEventMeta(keyCode: 16), // Y
            KeyboardEventMeta(keyCode: 0),  // A
            KeyboardEventMeta(keyCode: 36, hasCommand: true) // Cmd+Return
        ]

        for event in blockedEvents {
            XCTAssertEqual(
                KeyboardGatePolicy.evaluate(event),
                .block,
                "Expected keyCode \(event.keyCode) to be blocked during keyboard lock."
            )
        }
    }

    func testEmergencyAndAccessibilityShortcutsAlwaysPassThrough() {
        // VoiceOver toggle: Cmd+F5
        XCTAssertEqual(
            KeyboardGatePolicy.evaluate(KeyboardEventMeta(keyCode: 96, hasCommand: true)),
            .passThrough(.voiceOverToggle)
        )

        // VoiceOver navigation: Ctrl+Option+RightArrow (124)
        XCTAssertEqual(
            KeyboardGatePolicy.evaluate(KeyboardEventMeta(keyCode: 124, hasOption: true, hasControl: true)),
            .passThrough(.voiceOverNavigation)
        )

        // Force Quit: Cmd+Option+Esc
        XCTAssertEqual(
            KeyboardGatePolicy.evaluate(KeyboardEventMeta(keyCode: 53, hasCommand: true, hasOption: true)),
            .passThrough(.forceQuit)
        )

        // Lock Screen: Ctrl+Cmd+Q
        XCTAssertEqual(
            KeyboardGatePolicy.evaluate(KeyboardEventMeta(keyCode: 12, hasCommand: true, hasControl: true)),
            .passThrough(.lockScreen)
        )

        // System media/brightness
        XCTAssertEqual(
            KeyboardGatePolicy.evaluate(KeyboardEventMeta(keyCode: 0, isSystemDefined: true)),
            .passThrough(.systemMediaOrBrightness)
        )
    }

    func testKeyboardLockStateMenuBarCountdownLabel() {
        XCTAssertNil(KeyboardLockState.unlocked.menuBarCountdownLabel)
        XCTAssertFalse(KeyboardLockState.unlocked.isLocked)
        XCTAssertEqual(KeyboardLockState.unlocked.remainingSeconds, 0)

        let locked = KeyboardLockState.locked(
            remainingSeconds: 29,
            totalSeconds: 30,
            blockedKeyCount: 4,
            sourceAppBundleID: "com.apple.calculator",
            targetAppBundleID: "com.apple.Notes",
            minimizeAction: .minimizedWindow
        )
        XCTAssertTrue(locked.isLocked)
        XCTAssertEqual(locked.remainingSeconds, 29)
        XCTAssertEqual(locked.menuBarCountdownLabel, "Locked 29s")
    }
}
