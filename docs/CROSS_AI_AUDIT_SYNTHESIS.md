# Plovren v0.1.0 — 4-Way Cross-AI Adversarial Audit Synthesis

**Date:** 19 December 2026  
**Participants:** Antigravity (Baseline & Reconciler), Claude Code, GitHub Copilot, Grok Build  
**SLSA Binary Provenance Policy:** All externally compiled `.dmg` / `.app` binaries in the returned ZIPs were quarantined and deleted immediately upon unpack. Only source diffs, tests, and audit reports were reviewed, reconciled, and deterministically compiled locally on the trusted macOS build host.

---

## 1. High-Impact Consensus Findings Fixed

All three external auditors independently converged on and validated the following critical security, reliability, and compliance improvements, all integrated in `v0.1.0-rc5`:

1. **In-Textbox Click Preserves Protection (Critical Threat-Model Fix — Claude `H-06`, Copilot `M-1`, Grok `C-1`):**
   - *Issue:* Global mouse-down monitoring previously opened the 500 ms intentional-switch suppression window even when the user clicked *into* the active textbox of `App Y`—the exact moment timing-based typejacking targets.
   - *Integrated Fix:* Added `IntentionalSwitchClassifier` + `AXUIElementCopyElementAtPosition` role-only hit-testing (never reading window titles or values) so clicking inside `App Y`'s editable textbox never suppresses protection, while clicking outside `App Y` (or pressing `Cmd+Tab`, `Cmd+Space`, `Cmd+Q`, `Cmd+H`, or releasing `Cmd` after `Cmd+Tab`) suppresses false triggers cleanly.
2. **Dedicated Event-Tap Thread, Hard Monotonic Deadline & `0.5 s` AX IPC Timeout (Claude `H-01`/`H-02`):**
   - *Issue:* Servicing `CGEventTap` on the main run loop behind default-timeout Accessibility calls risked `tapDisabledByTimeout` if `App X` or `App Y` hung, and `.default` run-loop timers paused while menus were open.
   - *Integrated Fix:* `KeyboardGate` now services the `CGEventTap` on a dedicated `.userInteractive` thread backed by pure `KeyboardLockSession` monotonic nanosecond deadlines (`1–120 s` hard cap) + a held-key auto-repeat drain phase on unlock, all UI timers run in `.common` modes, and every `AXUIElement` IPC request is bounded to `0.5 s` (`AXUIElementSetMessagingTimeout`).
3. **Fail-Closed Tap Setup & Synchronous Multi-Event Fail-Safe Release (Claude `H-08`/`M-01`/`M-03`/`M-04`, Copilot `H-1`, Grok `H-3`):**
   - *Integrated Fix:* `KeyboardGate` invalidates any tap whose run-loop source or service thread fails to start; if macOS denies the event tap (e.g., Input Monitoring missing), Plovren never falsely claims `"Keyboard Blocked"`—instead falling back to V1 focus restore with an explicit monochrome warning. Active blocks force-release synchronously on sleep, wake, fast user switching, power-off, app termination, and Accessibility permission revocation.
4. **Eliminated Textbox Precondition Race & V1 Self-Restore Loop (Claude `H-03`/`H-04`/`H-05`/`M-05`, Grok `C-2`):**
   - *Integrated Fix:* Synchronous `MainActor.assumeIsolated` workspace activation handling, 750 ms monotonic textbox grace snapshot in `ActiveTextboxTracker`, PID-first identity matching (preventing bundle-ID spoofing), unbundled CLI thief detection (`unidentified.app`), and single-use `expectProgrammaticActivation` registration for V1 focus restores.
5. **Hardware HID Event Origin Filter (Grok `M-1`):**
   - *Integrated Fix:* `IntentionalSwitchObserver` checks `CGEventField.eventSourceStateID == hidSystemState` so synthetic/injected software events cannot spoof an intentional user switch.
6. **Hardened Anti-DoS Breaker: Per-Source + Global Lock Budget + Bounded Memory (Claude `H-07`, Copilot `M-2`, Grok `H-1`/`H-2`):**
   - *Integrated Fix:* Retains out-of-order/clock-stepped timestamps safely, prunes expired sources, caps tracked sources at `256`, and enforces a global lock budget (at most 4 keyboard locks per 2-minute window across rotating bundle IDs before entering `antiDoSGlobalCooldown` silent V1 deferral).
7. **Untrusted String Sanitization & Type-Checked `AXUIElement` Downcasts (Claude `M-06`/`L-02`, Copilot `M-3`):**
   - *Integrated Fix:* Verified `CFGetTypeID(value) == AXUIElementGetTypeID()` before casting; added ASCII-only bundle-ID validation, `sanitizedOverrides` on `UserDefaults` load, `displaySafeBundleID`, and `sanitizedRoleToken`.
8. **Strict Pure Monochrome `#000000`/`#FFFFFF` Palette, WCAG 2.2 AA VoiceOver & Dock Reopen Fix (Claude `M-09`/`L-04`, Copilot `L-1`, Grok `M-4`):**
   - *Integrated Fix:* Centralized explicit sRGB `#000000`/`#FFFFFF` `PlovrenTheme` (eliminating all red/orange/green accents, grey `Divider()`, grey placeholders, system `Picker` chrome, grey title bars, and opacity-dimmed greys), added high-priority `NSAccessibility` VoiceOver announcements on lock/unlock, extracted testable `PlovrenMainMenuBuilder`, and fixed `applicationShouldHandleReopen` so clicking the Dock icon restores the hidden Dashboard even when the Help window is open.
9. **Build Path-Leak Elimination, Standalone `audit_project.py` & Synced Zero-Storage Docs (Claude `M-07`/`M-08`/`L-01`, Copilot `M-4`/`L-2`, Grok `L-1`/`L-2`):**
   - *Integrated Fix:* Excluded `Resources` from SwiftPM codegen (`Package.swift`) so SwiftPM never embeds a build-machine path into the compiled Mach-O binary (enforced by `strings -a` gate in `scripts/build_app.sh`), upgraded `scripts/audit_project.py` to work both inside and outside Git work trees with forbidden-API and binary-string scanning, added `scripts/build_dmg.sh`, and aligned all docs/SBOM with the zero-storage `v0.1.0` product.
