# Plovren Privacy Policy & Zero-PII Architecture Disclosure

**Effective Date:** 19 December 2026  
**Publisher:** CrispVane Labs  
**Canonical Public URL:** `https://crispvanelabs.com/plovren/privacy`

## 1. Zero-PII & Local-First Design

Plovren operates **100% locally and offline** on your Mac:

- **No User Accounts:** Plovren does not require sign-up, login, or cloud sync.
- **No Telemetry or Analytics:** Plovren makes zero outbound network calls and collects zero crash, usage, or behavioural telemetry.
- **Zero Keystroke Content Capture:** While a keyboard block is active (and for up to 10 seconds afterwards, to stop a still-held key from repeating), Plovren's `CGEventTap` inspects only the event type, the hardware virtual key code, the auto-repeat flag, and the modifier flags. They are compared in memory against the emergency/accessibility shortcuts and then discarded; the only thing kept is an integer `blockedKeyCount`. No event tap is installed at any other time. Plovren never calls `keyboardGetUnicodeString` and never reads, buffers, logs, or transmits typed characters, key codes, passwords, clipboard contents, or window titles.
- **Shortcut and Click Signals:** To tell a deliberate app switch from a focus steal, Plovren notes the time (only) of `Cmd+Tab`, `Cmd+Space`, `Cmd+Q`, `Cmd+H`, and mouse clicks. For a mouse click it asks macOS for the Accessibility role of the element under the pointer; it never reads that element's text.
- **Minimal Accessibility Metadata Only:** Plovren checks only Accessibility role/subrole/editable attributes (`AXTextField`, `AXTextArea`, `AXComboBox`, `AXSearchField`, editable `AXWebArea`), frontmost application bundle identifiers, and process IDs.

## 2. Data Stored On Your Mac

Plovren `v0.1.0` writes **no log and no history file**. The only data it stores is its settings in macOS user defaults (`com.crispvanelabs.plovren`): appearance mode, keyboard block duration, whether protection is armed, the default protection mode, and the per-app rules (bundle identifiers) you add yourself. The most recent intercepted focus steal shown in the dashboard is held in memory only and is gone when Plovren quits.

## 3. Australian Privacy Act 1988 (APP 1.7–1.9 ADM Disclosure) & International Compliance

- **Automated Decision-Making (APP 1.7–1.9):** Plovren does not collect personal information and does not use cloud AI or probabilistic profiling. All protection actions (auto-minimise, keyboard lock, V1 deferral, and Anti-DoS quarantine) are deterministic, user-configurable local rules executed exclusively on your device.
- **GDPR / UK GDPR / CCPA:** Because Plovren processes zero personal data off-device and stores zero PII, no personal data is sold, shared, or transferred to third parties.

## 4. macOS Security Boundary Disclosure (Australian Consumer Law Accuracy)

macOS Secure Event Input prompts (including System Integrity Protection, TCC permission dialogs, and Keychain / `SecurityAgent` password dialogs) are protected by macOS and cannot be intercepted by user-space applications.
