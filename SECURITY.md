# Plovren Security Policy (EU CRA Art. 14 Ready)

**Publisher:** CrispVane Labs  
**Support & Vulnerability Intake Portal:** `https://crispvanelabs.com/plovren/support`

## Supported Versions

| Version | Supported | Distribution Channel |
| :--- | :--- | :--- |
| `0.1.x` | Yes | Direct Notarized macOS (`arm64`, Developer ID CA G2) |

## Reporting a Vulnerability

If you discover a security vulnerability in Plovren (including focus-steal bypasses, keyboard-gate lockout bugs, Anti-DoS bypasses, or privilege/IPC concerns):

1. Report it privately via GitHub Private Vulnerability Reporting on the Plovren repository or via `https://crispvanelabs.com/plovren/support`.
2. Do not publicly disclose unpatched vulnerabilities before coordinated remediation.

## Response & Patch SLA (EU Cyber Resilience Act Art. 14 Alignment)

- **Initial Acknowledgement:** Within **24 hours** for actively exploited or Critical/High vulnerabilities.
- **Triage & Remediation Target:** Emergency security patch and advisory within **72 hours** for Critical/High issues.
- **Software Bill of Materials (SBOM):** Maintained in `sbom.cdx.json` (CycloneDX 1.5).

## Known macOS OS-Level Boundaries

- Plovren requires user-granted **Accessibility** and **Input Monitoring** permissions.
- Plovren cannot intercept macOS **Secure Event Input** prompts (`SecurityAgent`, TCC, SIP-protected system dialogs).
- Plovren is designed to release its `CGEventTap` on timer expiry, explicit mouse-click unlock, system sleep, wake, fast user switching, power-off, application termination, and removal of its Accessibility permission. Every keyboard block also carries a hard monotonic-clock deadline that is enforced inside the event tap itself (on a dedicated thread), so the block ends on time even if Plovren's main thread is busy. A single uninterrupted block can never exceed 120 seconds.
- If Plovren is force-killed or crashes, macOS removes its event tap together with the process, which restores keyboard input.
- If macOS does not allow the event tap to be installed (for example, Input Monitoring access is missing), Plovren does **not** report the keyboard as blocked; it restores focus to the protected app and shows a warning instead.
- Bundle identifiers are declared by each app and can be imitated. Plovren identifies the protected app and itself by process ID, but **Allowlisted (Trusted)** rules match by bundle identifier, so allowlist only apps you trust and keep the list short.
- A global Anti-DoS budget grants at most four keyboard blocks in any two-minute window, whatever apps trigger them; further focus steals in that window are handled by restoring focus (V1) for two minutes.
- Mouse-only attacks (clickjacking), keystrokes typed into macOS Secure Event Input fields, and app switches Plovren cannot observe as intentional (for example, launching an app from Spotlight more than 500 ms after `Cmd+Space`) are outside what `v0.1.0` can distinguish; the latter can cause a keyboard block that you can end with **Unlock Keyboard Now**.
