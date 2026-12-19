# Plovren v0.1 — Prototype User Guide (macOS Apple Silicon)

**Version:** `0.1.0`  
**Platform:** macOS 15+ (Apple Silicon `arm64`, Direct Notarized)  
**Support & Docs:** `https://crispvanelabs.com/plovren`

---

## 1. What Plovren Does

Plovren protects you from **accidental authorisation while typing** when another app or pop-up unexpectedly steals window focus ("typejacking").

Whenever your text cursor is blinking inside an active textbox (`App Y`) and a different app (`App X`) unexpectedly steals focus:
1. **Immediate Keyboard Block (Default `30s`, customisable `1–120s`):** Blocks typing and confirmation keys (`Return`, `Space`, `Y`) so stray keystrokes cannot trigger unintended actions on `App X`.
2. **Live Menu Bar Countdown & Top-Right HUD:** Displays `Locked Xs` in the macOS menu bar and a non-activating top-right HUD with a mouse-click **Unlock Keyboard Now** button.
3. **Auto-Minimise Originating App Window (`App Y`):** Programmatically minimises `App Y` (or hides it if in Full-Screen mode) with zero text loss.

---

## 2. First-Run Setup

1. Open `Plovren.app`.
2. Grant **Accessibility** access under **System Settings → Privacy & Security → Accessibility** (click **Open Accessibility Settings** inside Plovren).
3. If prompted when keyboard blocking engages, grant **Input Monitoring** access under **System Settings → Privacy & Security → Input Monitoring**.
4. Confirm the Plovren menu bar shield switches from **Permission Needed** to **Idle** (or **Textbox Active** when your cursor is blinking in a textbox).

---

## 3. Core Controls & Modes

- **Arm / Pause Protection:** Toggle active focus-steal defense from the Dashboard or Menu Bar.
- **Keyboard Block Duration (`1–120` seconds):** Defaults to `30` seconds; customise in the Dashboard.
- **Global Default Mode & Per-App Policies:**
  - **V2 (Default):** Auto-minimise `App Y` + `X`-second keyboard block + Countdown HUD.
  - **V1 (Focus Lock):** Restore focus to `App Y` + non-activating top-right notification banner (no keyboard lock).
  - **Allowlisted (Trusted):** Ignore focus steals from trusted utilities (e.g., launchers).
- **Anti-DoS Circuit Breaker:** Any app triggering `>= 3` unexpected focus steals within `2` minutes is automatically quarantined into silent V1 deferral so pop-up spam cannot lock your keyboard. You can release quarantine at any time in the Dashboard.
- **Always-Available Emergency & Accessibility Shortcuts:** During a keyboard block, macOS VoiceOver (`Cmd+F5`, `Ctrl+Option+…`), Force Quit (`Cmd+Option+Esc`), Lock Screen (`Ctrl+Cmd+Q`), and media/brightness keys always pass through.

---

## 4. Forensic Audit Log & Boolean Search

Every intercepted focus steal is appended to a local, zero-PII, SHA-256 hash-chained log (`~/Library/Application Support/Plovren/audit-log.jsonl`). Plovren never records typed text or window titles.

- **Search Operators:** Supports `AND`, `OR`, `NOT`, `(...)`, `"exact phrase"`, `-exclude`, `prefix*`, `source:`, `target:`, `action:`, `mode:`, `after:YYYY-MM-DD`, `before:YYYY-MM-DD`, and `blocked:>N`.
- **Signed Export:** Export filtered or full logs as **Ed25519-signed JSON or CSV** envelopes for tamper-evident anti-scapegoat proof.

---

## 5. Known macOS Security Boundary

System-level macOS **Secure Event Input** prompts (SIP, TCC permission alerts, Keychain / `SecurityAgent` password dialogs) are protected by macOS and cannot be intercepted by user-space applications.
