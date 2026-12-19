# Plovren Security Policy (EU CRA Art. 14 Ready)

**Publisher:** CrispVane Labs  
**Support & Vulnerability Intake Portal:** `https://crispvanelabs.com/plovren/support`

## Supported Versions

| Version | Supported | Distribution Channel |
| :--- | :--- | :--- |
| `0.1.x` | Yes | Direct Notarized macOS (`arm64`, Developer ID CA G2) |

## Reporting a Vulnerability

If you discover a security vulnerability in Plovren (including focus-steal bypasses, keyboard-gate lockout bugs, hash-chain verification issues, or privilege/IPC concerns):

1. Report it privately via GitHub Private Vulnerability Reporting on the Plovren repository or via `https://crispvanelabs.com/plovren/support`.
2. Do not publicly disclose unpatched vulnerabilities before coordinated remediation.

## Response & Patch SLA (EU Cyber Resilience Act Art. 14 Alignment)

- **Initial Acknowledgement:** Within **24 hours** for actively exploited or Critical/High vulnerabilities.
- **Triage & Remediation Target:** Emergency security patch and advisory within **72 hours** for Critical/High issues.
- **Software Bill of Materials (SBOM):** Maintained in `sbom.cdx.json` (CycloneDX 1.5).

## Known macOS OS-Level Boundaries

- Plovren requires user-granted **Accessibility** and **Input Monitoring** permissions.
- Plovren cannot intercept macOS **Secure Event Input** prompts (`SecurityAgent`, TCC, SIP-protected system dialogs).
- Plovren guarantees fail-safe `CGEventTap` teardown on timer expiry, explicit mouse-click unlock, system sleep, and application termination.
