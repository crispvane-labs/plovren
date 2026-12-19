import AppKit
@preconcurrency import ApplicationServices
import Foundation
import PlovrenCore

/// Programmatically minimises the originating App Y window via macOS Accessibility API
/// (`kAXMinimizedAttribute = true`), falling back to `NSRunningApplication.hide()` if
/// App Y is in macOS Full-Screen mode or cannot be minimised.
/// Never synthesises mouse movement or mouse clicks.
@MainActor
public enum WindowMinimizer {
    /// Upper bound for one Accessibility request to App Y.
    public static let messagingTimeoutSeconds: Float = 0.5

    public static func minimizeOrHide(pid: pid_t) -> WindowMinimizeAction {
        guard pid > 0 else {
            return .failedNoAccessibleWindow
        }

        let appElement = AXUIElementCreateApplication(pid)
        // Bound every Accessibility round-trip: an unresponsive App Y must not stall Plovren's main thread
        // (the default timeout is several seconds per call).
        AXUIElementSetMessagingTimeout(appElement, messagingTimeoutSeconds)
        if let targetWindow = resolveTargetWindow(for: appElement) {
            if isWindowFullScreen(targetWindow) {
                return hideApplicationFallback(pid: pid)
            }

            let setResult = AXUIElementSetAttributeValue(
                targetWindow,
                kAXMinimizedAttribute as CFString,
                kCFBooleanTrue
            )
            if setResult == .success {
                return .minimizedWindow
            }
        }

        // Fallback if window is unminimizable or in Full-Screen space
        return hideApplicationFallback(pid: pid)
    }

    private static func resolveTargetWindow(for appElement: AXUIElement) -> AXUIElement? {
        var focusedWindowRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedWindowAttribute as CFString,
            &focusedWindowRef
        ) == .success, let window = asAXElement(focusedWindowRef) {
            return window
        }

        var mainWindowRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            appElement,
            kAXMainWindowAttribute as CFString,
            &mainWindowRef
        ) == .success, let window = asAXElement(mainWindowRef) {
            return window
        }

        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            appElement,
            kAXWindowsAttribute as CFString,
            &windowsRef
        ) == .success, let windows = windowsRef as? [AXUIElement], let first = windows.first {
            return first
        }

        return nil
    }

    /// Type-checked conversion: a misbehaving app can return a value of an unexpected type.
    private static func asAXElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func isWindowFullScreen(_ window: AXUIElement) -> Bool {
        var fullScreenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            window,
            "AXFullScreen" as CFString,
            &fullScreenRef
        ) == .success, let isFullScreen = fullScreenRef as? Bool else {
            return false
        }
        return isFullScreen
    }

    private static func hideApplicationFallback(pid: pid_t) -> WindowMinimizeAction {
        if let runningApp = NSRunningApplication(processIdentifier: pid), runningApp.hide() {
            return .hidFullScreenFallback
        }
        return .failedNoAccessibleWindow
    }
}
