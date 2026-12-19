# Plovren Privacy Policy & Zero-PII Architecture Disclosure

**Effective Date:** 19 December 2026  
**Publisher:** CrispVane Labs  
**Canonical Public URL:** `https://crispvanelabs.com/plovren/privacy`

## 1. Zero-PII & Local-First Design

Plovren operates **100% locally and offline** on your Mac:

- **No User Accounts:** Plovren does not require sign-up, login, or cloud sync.
- **No Telemetry or Analytics:** Plovren makes zero outbound network calls and collects zero crash, usage, or behavioural telemetry.
- **Zero Keystroke Content Capture:** Plovren's `CGEventTap` inspects only event types and modifier flags for emergency/accessibility pass-through and increments an integer `blockedKeyCount`. Plovren never calls `keyboardGetUnicodeString` and never reads, buffers, logs, or transmits typed characters, passwords, clipboard contents, or window titles.
- **Minimal Accessibility Metadata Only:** Plovren checks only Accessibility role/subrole/editable attributes (`AXTextField`, `AXTextArea`, `AXComboBox`, `AXSearchField`, editable `AXWebArea`) and frontmost application bundle identifiers.

## 2. Local Forensic Audit Log

Plovren stores tamper-evident SHA-256 hash-chained audit records strictly on your local Mac (`~/Library/Application Support/Plovren/audit-log.jsonl`). Each record contains only:
- Event UUID and UTC timestamp
- Focus-stealing app bundle ID (`App X`) and protected app bundle ID (`App Y`)
- Protection mode (`v2` / `v1`), policy action, and window action
- Integer blocked keystroke count, lock duration in milliseconds, early-unlock flag, and SHA-256 chain hashes

You remain in full control of this file and any Ed25519-signed JSON or CSV reports you choose to export.

## 3. Australian Privacy Act 1988 (APP 1.7–1.9 ADM Disclosure) & International Compliance

- **Automated Decision-Making (APP 1.7–1.9):** Plovren does not collect personal information and does not use cloud AI or probabilistic profiling. All protection actions (auto-minimise, keyboard lock, V1 deferral, and Anti-DoS quarantine) are deterministic, user-configurable local rules executed exclusively on your device.
- **GDPR / UK GDPR / CCPA:** Because Plovren processes zero personal data off-device and stores zero PII, no personal data is sold, shared, or transferred to third parties.

## 4. macOS Security Boundary Disclosure (Australian Consumer Law Accuracy)

macOS Secure Event Input prompts (including System Integrity Protection, TCC permission dialogs, and Keychain / `SecurityAgent` password dialogs) are protected by macOS and cannot be intercepted by user-space applications.
