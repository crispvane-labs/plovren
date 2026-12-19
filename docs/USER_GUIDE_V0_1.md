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
- **Anti-DoS Circuit Breaker:** Any app triggering `>= 3` unexpected focus steals within `2` minutes is automatically quarantined into silent V1 deferral so pop-up spam cannot lock your keyboard. You can release quarantine at any time in the Dashboard. In addition, Plovren grants at most four keyboard blocks in any `2`-minute window across all apps; further focus steals in that window are handled as V1 (focus restored + banner) for `2` minutes.
- **Intentional Switches:** `Cmd+Tab`, `Cmd+Space`, `Cmd+Q`, `Cmd+H`, and mouse clicks outside the text field you are typing in count as deliberate for `500 ms`. Clicking into a text field of the app you are typing in does not.
- **Unlocking Early:** Use the mouse (or VoiceOver) on **Unlock Keyboard Now** in the top-right panel, the Dashboard, or the menu bar item. The block also ends by itself when the timer reaches zero, when the Mac sleeps or wakes, on fast user switching, and when Plovren quits. VoiceOver announces when the keyboard is blocked and unblocked.
- **If the Keyboard Block Cannot Start:** If macOS does not let Plovren install its keyboard block (for example, Input Monitoring access is missing), Plovren restores focus to your app and shows a warning instead of claiming the keyboard is blocked.
- **Always-Available Emergency & Accessibility Shortcuts:** During a keyboard block, macOS VoiceOver (`Cmd+F5`, `Ctrl+Option+…`), Force Quit (`Cmd+Option+Esc`), Lock Screen (`Ctrl+Cmd+Q`), and media/brightness keys always pass through.

---

## 4. What Plovren Stores

Plovren `v0.1.0` keeps no log or history file. It stores only its settings (appearance mode, block duration, armed state, default mode, and your per-app rules) in macOS user defaults. The **Last Intercepted Focus Steal** panel is held in memory and is cleared when Plovren quits. Plovren never records typed text or window titles.

---

## 5. Known Limits

- System-level macOS **Secure Event Input** prompts (SIP, TCC permission alerts, Keychain / `SecurityAgent` password dialogs) are protected by macOS and cannot be intercepted by user-space applications.
- Plovren blocks keyboard input only. It does not block mouse clicks.
- **Allowlisted (Trusted)** rules match an app by its bundle identifier, which another app can imitate. Allowlist only apps you trust.
- Launching an app from Spotlight, Mission Control, or a trackpad gesture more than `500 ms` after the last recognised shortcut or click can look like a focus steal and start a keyboard block. Use **Unlock Keyboard Now**, or add the launcher's target app as a V1 or Allowlisted rule.
