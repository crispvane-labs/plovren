# Plovren v0.1 — macOS Clean-Account Pre-Flight & Shoestring Test Plan Checklist

Follows the 3-stage **Recommended Shoestring Plan for macOS Apps** adapted for Direct Notarized macOS (`Developer ID CA G2`).

---

## Stage 1 — Pre-Flight Check ($0, Brand-New Clean macOS User Account)

### 1. Clean Environment & Binary Integrity
- [ ] Create a **brand-new standard macOS user account** (System Settings → Users & Groups → Add User) and log in.
- [ ] Copy Release `Plovren.app` to `/Applications` (or test folder) and verify `lipo -info` reports native `arm64`.
- [ ] Confirm zero unexpected `Console.app` crash reports or hang logs on first launch.
- [ ] Confirm automated `swift test` passes (`23/23` tests) and `python3 scripts/audit_project.py` reports `0` PII/secret findings.

### 2. First-Run Permission Onboarding & Recovery
- [ ] Launch `Plovren.app` on the clean account before granting Accessibility -> verify status shows **Permission Needed** with no crash.
- [ ] Click **Open Accessibility Settings**, enable **Plovren**, and confirm immediate transition to **Idle** / **Textbox Active**.
- [ ] Revoke Accessibility permission mid-session -> verify clean recovery banner with zero crash; re-enable afterward.

### 3. End-to-End Core Protection & Edge Cases
- [ ] **V2 Default Flow:** Trigger **Simulate Focus-Steal Test (5s)** while typing in Notes/TextEdit -> confirm immediate auto-minimise of App Y (zero text loss), `Locked 30s` live menu bar countdown, top-right non-activating HUD, blocked keystroke count incrementing, and instant mouse-click **Unlock Keyboard Now**.
- [ ] **Full-Screen Fallback:** Repeat with TextEdit in Full-Screen -> confirm `Hid App (Full-Screen Fallback)` + keyboard block.
- [ ] **Intentional Switch Suppression:** Switch via `Cmd+Tab`, `Cmd+Space`, or direct mouse click -> confirm zero false triggers.
- [ ] **Emergency & VoiceOver Pass-Through:** Confirm `Cmd+Option+Esc` and `Cmd+F5` pass through while locked; confirm quitting Plovren mid-lock immediately restores keyboard input.
- [ ] **Anti-DoS & Policies:** Confirm 3 rapid focus steals in 2 min auto-quarantine App X; verify V1 banner, Allowlist, and **Release Quarantine**.
- [ ] **Forensic Audit Log & Search:** Verify green **Chain Verified**, test `source:com.apple.* AND blocked:>0`, test malformed query parse errors, and export Ed25519-signed JSON & CSV offline.
- [ ] **UI, Menu Bar & "Invisible Window" Check:** Close Dashboard (`Cmd+W`), reopen via Dock icon and Menu Bar; verify `Plovren → About Plovren`, `Settings → Switch Light/Dark modes`, `Help → Search` + 7 alphabetised items, and monochrome 4-rounded-corner buttons in Light and Dark modes.

---

## Stage 2 — Volunteer Mac Beta Wave ($0)
- [ ] Sign Release build with **Developer ID Application (G2 CA)** + Hardened Runtime + `notarytool` + `stapler` (`scripts/notarize_macos.sh`), verify `spctl -a -vv`.
- [ ] Distribute notarized beta to a small wave of volunteer Mac users to validate permission onboarding and real-world focus-stealing apps.

## Stage 3 — Independent Paid Audit (~$100–$200)
- [ ] After Stage 2 fixes, engage **5 Mac testers under a private NDA** (e.g., BetaTesting.com) to deliver recorded UX walkthroughs and structured bug reports against the notarized build.
