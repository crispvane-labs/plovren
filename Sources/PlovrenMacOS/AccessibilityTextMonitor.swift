import AppKit
@preconcurrency import ApplicationServices
import Foundation
import PlovrenCore

/// macOS Accessibility monitor for Feature 1: detects whether the active frontmost
/// application currently has a focused/selected editable textbox without ever
/// reading or logging text values or window titles.
@MainActor
public final class AccessibilityTextMonitor: ObservableObject {
    @Published public private(set) var status: GuardStatus = .permissionRequired
    @Published public private(set) var hasAccessibilityPermission: Bool = false

    private var tracker = ActiveTextboxTracker(hasAccessibilityPermission: false)
    private var workspaceObserver: NSObjectProtocol?
    private var pollTimer: Timer?
    private var axObserver: AXObserver?
    private var observedPID: pid_t?

    public init() {}

    isolated deinit {
        pollTimer?.invalidate()
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        if let axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .defaultMode
            )
        }
    }

    public func startMonitoring() {
        refreshPermissionAndState()

        if workspaceObserver == nil {
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.attachObserverToFrontmostApp()
                    self?.refreshPermissionAndState()
                }
            }
        }

        attachObserverToFrontmostApp()

        if pollTimer == nil {
            pollTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshPermissionAndState()
                }
            }
        }
    }

    public func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
        detachAXObserver()
    }

    /// Prompts macOS to show the Accessibility permission dialog for Plovren.
    public func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshPermissionAndState()
    }

    /// Opens macOS System Settings directly to Privacy & Security -> Accessibility.
    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func refreshPermissionAndState() {
        let trusted = AXIsProcessTrusted()
        hasAccessibilityPermission = trusted

        guard trusted else {
            detachAXObserver()
            status = tracker.evaluate(
                hasAccessibilityPermission: false,
                frontmostBundleID: nil,
                focusedElement: nil
            )
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier ?? "unknown.app"

        if let pid = frontApp?.processIdentifier, pid != observedPID {
            attachObserverToFrontmostApp()
        }

        let descriptor = readFocusedElementDescriptor(frontmostBundleID: bundleID)
        status = tracker.evaluate(
            hasAccessibilityPermission: true,
            frontmostBundleID: bundleID,
            focusedElement: descriptor
        )
    }

    private func attachObserverToFrontmostApp() {
        guard AXIsProcessTrusted(),
              let frontApp = NSWorkspace.shared.frontmostApplication else {
            return
        }

        let pid = frontApp.processIdentifier
        if observedPID == pid, axObserver != nil {
            return
        }

        detachAXObserver()

        var observerRef: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let monitor = Unmanaged<AccessibilityTextMonitor>.fromOpaque(refcon).takeUnretainedValue()
            Task { @MainActor in
                monitor.refreshPermissionAndState()
            }
        }

        let result = AXObserverCreate(pid, callback, &observerRef)
        guard result == .success, let observer = observerRef else {
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        _ = AXObserverAddNotification(
            observer,
            appElement,
            kAXFocusedUIElementChangedNotification as CFString,
            selfPointer
        )

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )

        axObserver = observer
        observedPID = pid
    }

    private func detachAXObserver() {
        if let axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(axObserver),
                .defaultMode
            )
        }
        axObserver = nil
        observedPID = nil
    }

    /// Reads ONLY role, subrole, AXEditable, and presence of AXSelectedTextRange.
    /// Strictly never reads kAXValueAttribute, kAXTitleAttribute, or any user text.
    private func readFocusedElementDescriptor(frontmostBundleID: String) -> FocusedElementDescriptor? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard status == .success, let focusedRef else {
            return nil
        }

        let element = focusedRef as! AXUIElement

        var roleRef: CFTypeRef?
        let roleStatus = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        guard roleStatus == .success, let role = roleRef as? String else {
            return nil
        }

        var subroleRef: CFTypeRef?
        let subrole: String?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success {
            subrole = subroleRef as? String
        } else {
            subrole = nil
        }

        var editableRef: CFTypeRef?
        let isEditable: Bool
        if AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editableRef) == .success,
           let flag = editableRef as? Bool {
            isEditable = flag
        } else {
            isEditable = false
        }

        var selectedRangeRef: CFTypeRef?
        let hasSelectedRange = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeRef
        ) == .success && selectedRangeRef != nil

        return FocusedElementDescriptor(
            appBundleID: frontmostBundleID,
            role: role,
            subrole: subrole,
            isEditableAttribute: isEditable,
            hasSelectedTextRange: hasSelectedRange
        )
    }
}
