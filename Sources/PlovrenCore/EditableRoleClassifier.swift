import Foundation

/// Deterministic classifier determining whether a focused Accessibility element
/// represents an active editable textbox (cursor blinking or textbox selected).
public enum EditableRoleClassifier {
    /// macOS Accessibility roles that directly represent editable text inputs.
    public static let directTextInputRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField"
    ]

    /// Container roles (such as browser/Electron editors) that are editable only
    /// when `AXEditable` is true or a valid `AXSelectedTextRange` is exposed.
    public static let conditionalEditableRoles: Set<String> = [
        "AXWebArea",
        "AXGroup"
    ]

    /// Subroles that explicitly identify text-entry fields.
    public static let editableSubroles: Set<String> = [
        "AXSearchField",
        "AXSecureTextField"
    ]

    /// Returns `true` when the focused element is an active text input.
    public static func isEditableTextInput(_ descriptor: FocusedElementDescriptor) -> Bool {
        let role = descriptor.role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !role.isEmpty else {
            return false
        }

        if directTextInputRoles.contains(role) {
            return true
        }

        if let subrole = descriptor.subrole, editableSubroles.contains(subrole) {
            return true
        }

        if conditionalEditableRoles.contains(role) {
            return descriptor.isEditableAttribute || descriptor.hasSelectedTextRange
        }

        return false
    }
}
