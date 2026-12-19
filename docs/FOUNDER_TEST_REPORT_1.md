# Plovren v0.1.0-rc5 — Founder Test Report #1 (Stage 1 Clean-Account Pre-Flight)

**Date:** 19 December 2026  
**Build Under Test:** `Plovren v0.1.0-rc5` (Release `arm64`, Direct Notarized target — Post 4-Way Cross-AI Audit Hardening)  
**Reference Checklist:** `docs/CLEAN_ACCOUNT_PREFLIGHT_CHECKLIST.md`

---

## 1. Automated Pre-Flight Verification (Completed)

| Check | Result | Details |
| :--- | :--- | :--- |
| Automated Test Suite (`swift test`) | **PASS** | `87` tests (`86` passed, `0` failed, `1` opt-in live-tap test skipped by design) across `PlovrenCoreTests`, `PlovrenMacOSTests`, and `PlovrenAppTests` |
| Zero-PII & Forbidden-API RC Audit (`scripts/audit_project.py`) | **PASS** | `0` PII, local-path, secret, email, or forbidden-API findings across working tree, binary scan, and Git history |
| Binary Architecture & Path-Leak Check | **PASS** | Native Apple Silicon `arm64` (`Non-fat file`); `0` embedded build-machine paths |
| Privacy Manifest (`PrivacyInfo.xcprivacy`) | **PASS** | Bundled in `Plovren.app/Contents/Resources/PrivacyInfo.xcprivacy` (`NSPrivacyTracking = false`, `UserDefaults CA92.1` declared) |
| 4-Way Cross-AI Adversarial Audit Reconciliation | **PASS** | Reconciled findings across Antigravity, Claude Code, GitHub Copilot, and Grok Build (`docs/CROSS_AI_AUDIT_SYNTHESIS.md`) |

---

## 2. Stage 1 Clean macOS User Account Manual Verification ($0)

Complete these checks on a **brand-new standard macOS user account** (System Settings → Users & Groups → Add User) using the installed `/Applications/Plovren.app`:

| # | Verification Area | Status | Notes / Findings |
| :--- | :--- | :--- | :--- |
| 1 | First launch on clean account (no crash, shows **Permission Needed**) | `[ ] Pending` | |
| 2 | Accessibility & Input Monitoring onboarding + revoke mid-lock releases keyboard immediately | `[ ] Pending` | |
| 3 | V2 Default: click inside Notes/TextEdit textbox -> 5s test -> App Y minimises (0 text loss), Menu Bar `Locked 30s`, HUD appears, keys blocked, mouse **Unlock Keyboard Now** works (including while menu is open) | `[ ] Pending` | |
| 4 | Held-key drain: hold a key across unlock boundary -> auto-repeats dropped, next fresh press works | `[ ] Pending` | |
| 5 | Full-Screen Fallback (`Hid App (Full-Screen Fallback)`) + keyboard lock | `[ ] Pending` | |
| 6 | Intentional Switch Suppression (`Cmd+Tab`, `Cmd+Space`, outside click) vs in-textbox click | `[ ] Pending` | |
| 7 | Emergency & VoiceOver pass-through (`Cmd+Option+Esc`, `Cmd+F5` + VoiceOver lock/unlock announcements) + Sleep/Wake & Quit mid-lock restore keyboard | `[ ] Pending` | |
| 8 | Anti-DoS Quarantine (3 steals in 2 min per app + 5th global lock cooldown) + V1 Banner + Allowlist + Release Quarantine | `[ ] Pending` | |
| 9 | Menu bar (`Plovren | Edit | File | Help | Settings | View | Window`), `Settings → Switch Light/Dark modes → Auto / Light / Dark`, pure `#000000`/`#FFFFFF` monochrome contrast, `"✓ "` button tick prefix, Help window isolation, & Dock reopen even when Help is open | `[ ] Pending` | |
| 10 | `Console.app` clean (zero unexpected crash/hang logs) | `[ ] Pending` | |
