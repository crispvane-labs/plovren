import Foundation

/// Pure state tracker for Feature 1 active-textbox detection.
/// Never accepts or stores keystroke content or window titles.
public struct ActiveTextboxTracker: Sendable {
    public private(set) var status: GuardStatus
    public private(set) var lastKnownTextboxBundleID: String?

    public init(hasAccessibilityPermission: Bool = false) {
        self.status = hasAccessibilityPermission ? .idle(frontmostBundleID: nil) : .permissionRequired
        self.lastKnownTextboxBundleID = nil
    }

    /// Evaluates the latest permission and focused-element snapshot and returns the updated status.
    @discardableResult
    public mutating func evaluate(
        hasAccessibilityPermission: Bool,
        frontmostBundleID: String?,
        focusedElement: FocusedElementDescriptor?
    ) -> GuardStatus {
        guard hasAccessibilityPermission else {
            status = .permissionRequired
            lastKnownTextboxBundleID = nil
            return status
        }

        if let element = focusedElement,
           !element.appBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           EditableRoleClassifier.isEditableTextInput(element) {
            status = .textboxActive(appBundleID: element.appBundleID, role: element.role)
            lastKnownTextboxBundleID = element.appBundleID
            return status
        }

        status = .idle(frontmostBundleID: frontmostBundleID)
        return status
    }
}
