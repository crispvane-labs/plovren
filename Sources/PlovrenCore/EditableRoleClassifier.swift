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

    /// Fallback token used when an app reports an implausible Accessibility role or subrole.
    public static let unknownRoleToken = "AXUnknown"

    /// Accessibility role and subrole strings are supplied by the inspected app and are shown in
    /// Plovren's UI. Anything that is not a short ASCII alphanumeric token is replaced, so an app
    /// cannot inject arbitrary text into the dashboard or menu bar through its role name.
    public static func sanitizedRoleToken(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= 64 else {
            return unknownRoleToken
        }
        let isPlain = trimmed.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A:
                return true
            default:
                return false
            }
        }
        return isPlain ? trimmed : unknownRoleToken
    }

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
