# Plovren

**Plovren** is a local-first, zero-PII macOS cybersecurity utility (Apple Silicon `arm64`, Direct Notarized) built to defeat covert focus-stealing ("typejacking") attacks and prevent accidental authorisation of system changes while typing.

## Core Protection Flow

When your text cursor is blinking inside an active editable textbox (`App Y`) and another application (`App X`) unexpectedly steals focus (without an intentional user switch such as `Cmd+Tab`, `Cmd+Space`, `Cmd+Q`, `Cmd+H`, or a mouse click outside the text field within `500 ms`):

1. **Immediate Global Keyboard Input Block:** Engages a `CGEventTap` for a configurable duration (default **30 seconds**, customisable `1–120` seconds) to drop stray typing and confirmation keystrokes (`Return`, `Space`, `Y`) while always passing through macOS emergency and accessibility shortcuts (`Cmd+F5` VoiceOver, `Ctrl+Option+…`, `Cmd+Option+Esc` Force Quit, `Ctrl+Cmd+Q` Lock Screen, media/brightness keys).
2. **Live Menu Bar Countdown & Top-Right HUD:** Displays a live `Locked Xs` countdown in the macOS menu bar alongside a non-activating floating top-right HUD with a mouse-only **Unlock Keyboard Now** button.
3. **Programmatic Auto-Minimise of App Y:** Simultaneously minimises the originating textbox window (`kAXMinimizedAttribute = true`, falling back to `NSRunningApplication.hide()` if App Y is in macOS Full-Screen mode) with zero data loss.
4. **Anti-DoS Circuit Breaker & Per-App Policies:** Auto-quarantines repeat focus-stealers (`>= 3` triggers within 2 minutes) into silent V1 deferral, grants at most four keyboard blocks per 2 minutes across all apps (so rotating app identities cannot keep the keyboard locked), and supports global or per-app V2, V1, and Allowlist overrides.
5. **High-Contrast Monochrome UI & Auto/Light/Dark Modes:** Supports `Auto mode`, `Light mode` (pure white backgrounds + pure black text), and `Dark mode` (pure black backgrounds + pure white text), with alphabetically sorted macOS menu bar headers.

## Documentation & Support

- **Product & Docs:** `https://crispvanelabs.com/plovren`
- **Privacy Policy:** `https://crispvanelabs.com/plovren/privacy`
- **Support & Security:** `https://crispvanelabs.com/plovren/support`

## Building & Testing Locally (macOS Apple Silicon)

```bash
python3 scripts/audit_project.py
swift test
./scripts/build_app.sh release
./scripts/build_dmg.sh
```

`scripts/build_app.sh` produces an ad-hoc signed `dist/Plovren.app` for local testing. A build for distribution must be signed with a Developer ID and notarized with `scripts/notarize_macos.sh`.

## Security Boundary Notice

System-level macOS Secure Event Input prompts (SIP, TCC, Keychain / `SecurityAgent`) cannot be intercepted by user-space applications. See `PRIVACY.md` and `SECURITY.md` for full details.
