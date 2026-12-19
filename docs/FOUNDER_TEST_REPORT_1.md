# Plovren v0.1.0-rc1 — Founder Test Report #1 (Stage 1 Clean-Account Pre-Flight)

**Date:** 19 December 2026  
**Build Under Test:** `Plovren v0.1.0-rc1` (Release `arm64`, Direct Notarized target)  
**Reference Checklist:** `docs/CLEAN_ACCOUNT_PREFLIGHT_CHECKLIST.md`

---

## 1. Automated Pre-Flight Verification (Completed)

| Check | Result | Details |
| :--- | :--- | :--- |
| Automated Unit Tests (`swift test`) | **PASS** | `23/23` tests passed (`ActiveTextboxFeatureTests`: 7, `FocusStealFeatureTests`: 5, `KeyboardGateFeatureTests`: 3, `PolicyAndDoSFeatureTests`: 4, `AuditAndSearchFeatureTests`: 4) |
| Zero-PII & Secret RC Audit (`scripts/audit_project.py`) | **PASS** | `0` PII, local-path, secret, or missing-file findings across repo and full `git log -p` |
| Binary Architecture (`lipo -info`) | **PASS** | Native Apple Silicon `arm64` (`Non-fat file`) |
| Privacy Manifest (`PrivacyInfo.xcprivacy`) | **PASS** | Bundled in `Plovren.app/Contents/Resources/PrivacyInfo.xcprivacy` (`NSPrivacyTracking = false`, `UserDefaults CA92.1` declared) |
| Feature 1–5 Dev-Account Manual Verification | **PASS** | All 5 core features verified pass on native macOS Apple Silicon |

---

## 2. Stage 1 Clean macOS User Account Manual Verification ($0)

Complete these checks on a **brand-new standard macOS user account** (System Settings → Users & Groups → Add User) using the Release `dist/Plovren.app`:

| # | Verification Area | Status | Notes / Findings |
| :--- | :--- | :--- | :--- |
| 1 | First launch on clean account (no crash, shows **Permission Needed**) | `[ ] Pending` | |
| 2 | Accessibility & Input Monitoring onboarding + revoke/recover cleanly | `[ ] Pending` | |
| 3 | V2 Default: 5s test -> App Y minimises (0 text loss), Menu Bar `Locked 30s`, HUD appears, keys blocked, mouse **Unlock Keyboard Now** works | `[ ] Pending` | |
| 4 | Full-Screen Fallback (`Hid App (Full-Screen Fallback)`) + keyboard lock | `[ ] Pending` | |
| 5 | Intentional Switch Suppression (`Cmd+Tab`, `Cmd+Space`, direct click) | `[ ] Pending` | |
| 6 | Emergency & Accessibility pass-through (`Cmd+Option+Esc`, `Cmd+F5`) + Quit mid-lock restores keyboard | `[ ] Pending` | |
| 7 | Anti-DoS Quarantine (3 steals in 2 min) + V1 Banner + Allowlist + Release Quarantine | `[ ] Pending` | |
| 8 | Forensic Audit Log: `Chain Verified`, Boolean search (`source:com.apple.* AND blocked:>0`), parse error handling, Ed25519 signed JSON/CSV export offline | `[ ] Pending` | |
| 9 | Menu bar (`Plovren → About Plovren`, `Settings → Switch Light/Dark modes`, `Help` alphabetised), monochrome 4-rounded-corner buttons, & "Invisible Window" Dock/Menu reopen | `[ ] Pending` | |
| 10 | `Console.app` clean (zero unexpected crash/hang logs) | `[ ] Pending` | |

---

## 3. Defects & Follow-Up Actions
- *(Record any issues observed during the clean-account pass here; if zero defects are found, mark Stage 1 Complete and proceed to Phase 3 Cross-AI Audit / Stage 2 Developer ID G2 Notarized Beta.)*
