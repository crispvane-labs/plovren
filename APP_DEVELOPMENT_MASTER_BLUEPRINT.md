# Plovren — App Development Master Blueprint

**Project Name:** Plovren (macOS Anti-Typejacking Focus-Guard & Accidental Authorisation Blocker)  
**Target Platform (Primary):** macOS (Apple Silicon `arm64`-first, Direct Notarized via Developer ID CA G2)  
**Architecture Baseline:** Zero-PII, Local-First, Offline-Capable  
**Public Web Pages Domain:** `https://crispvanelabs.com/plovren` (Privacy Policy, Support, Documentation)  
**Master Lifecycle Reference:** Antigravity Omni-Platform App & Browser Extension Development Blueprint (6-Phase / 18-Step Lifecycle, Baseline December 2026)  
**Migrated Design History:** Integrated from Anti-Typejacking Focus-Guard Version 1, Version 2, `/grill-me` Interview Decisions, and Full Implementation Plan (18–19 December 2026)


> **Implementation status note (`v0.1.0`, independent audit):** This blueprint records the original design. Three points differ in the shipped `v0.1.0` code: (1) the Forensic Audit Log, Ed25519 export, and Boolean search (Feature 6, `AuditStore.swift`) were removed in `v0.1.0-rc2` and are **not** part of `v0.1.0`; Plovren writes no log file. (2) The keyboard gate runs its event tap on a dedicated thread with a monotonic deadline enforced inside the tap, adds a global Anti-DoS lock budget, and identifies apps by process ID. (3) Intentional-switch signals come from `NSEvent` global monitors plus an Accessibility hit-test of mouse clicks, not from a passive event tap. See `PRIVACY.md`, `SECURITY.md`, and `docs/USER_GUIDE_V0_1.md` for the current behaviour.

---

## 1. Threat Model, Core Purpose & Product Evolution

### Threat Being Defeated (Covert AI-Timed Typejacking & Focus Stealing)
Attackers (or poorly behaved background software) can exploit timing-based **focus stealing**, **typejacking**, and **UI redressing**: detecting when a user clicks into an active text input and is highly likely to start typing, then immediately triggering a pop-up or confirmation dialog so in-flight keystrokes (`Return`, `Space`, `Y`, or typed text) inadvertently authorise an unintended system command—both causing operational/security damage and creating false "user approved command" legal cover to scapegoat the human operator in corporate, government, military, policing, intelligence, and banking environments.

### Evolution & Locked Product Modes
- **Version 1 (Optional / Per-App Policy Mode — Focus Lock + Top-Right Banner):**
  - When an active textbox has focus, block background focus stealing by restoring focus to **App Y** and routing **App X**'s pending alert to a non-activating top-right visual notification banner. Best for routine productivity / minimal interruption.
- **Version 2 + 30s Keyboard Block (Default Mode — Minimize App Y + Keyboard Gate + Countdown):**
  - Combines a **human-factors circuit breaker** (programmatically minimising App Y with zero data loss so typing muscle memory stops immediately and genuinely urgent alerts from App X remain visible) with an **instant global keyboard input block** (`30s` default, user-customisable) so in-flight keystrokes (~200–350 ms human reaction window) cannot land on App X, backed by a tamper-evident **Zero-PII Forensic Audit Log** (anti-scapegoat proof).
- **Hybrid Policy Engine (Recommended Default Architecture):**
  - Global default set to **V2 (Minimize App Y + 30s Keyboard Block)**, with optional **V1 mode** or per-app overrides (`V2`, `V1`, `Allowlisted`).

### Multi-Layer Defense Vision (Future Expansion Context)
1. **Primary Deliverable (This Project):** Direct Notarized macOS App (**Plovren**).
2. **Future Companion Layers (Out of Scope for v1.0 MVP):** Browser Extension (Manifest V3 intercepting `focusout`/`blur`/`dialog.showModal()`/`.focus()` hijacks on `<input>`, `<textarea>`, `contenteditable`), AI/IDE integration, and OS-level hardening proposals.

---

## 2. Key Feature Specification (Core Trigger & Protection Flow)

### Verbatim Core Requirement
> *App trigger requirement: text cursor blinking in textbox or textbox selected. Other apps steal focus, app immediately block keyboard input for 30 seconds (user customisable on amount of seconds), menu bar display countdown of X seconds, at the same time auto minimise app window that contains textbox.*

### Detailed Functional Specification

1. **Precondition — Active Text Input Detection (`App Y`):**
   - Continuously monitor (locally, without ever reading or storing keystroke values or textbox text) whether the focused UI element in the active frontmost app (`App Y`) is an editable text control (`AXTextField`, `AXTextArea`, `AXComboBox`, `AXSearchField`, or editable `AXWebArea` with `AXSelectedTextRange` / `AXEditable` / blinking text cursor or selected textbox).
2. **Intentional-Switch Suppression Filter (False-Positive Prevention):**
   - Suppress the protection trigger if a user-initiated app-switch signal occurred within the preceding **~500 ms**: mouse-down outside App Y, `Cmd+Tab`, or `Cmd+Space`.
3. **Trigger Event — Unexpected Focus Steal (`App X`):**
   - Trigger when another application (`App X`) or modal window unexpectedly activates/steals focus while the active-textbox precondition is true and no recent intentional-switch signal is present.
4. **Immediate Simultaneous Protection Actions (V2 Default):**
   - **Global Keyboard Input Block (`30s` default, user-customisable):** Engage `CGEventTap` immediately to drop `keyDown`, `keyUp`, and `keyRepeat` events for `X` seconds (default `30` seconds; user-customisable in Settings, e.g., `1–120` seconds). Never read `keyboardGetUnicodeString`; increment only an integer `blockedKeyCount`.
   - **Live Menu Bar Countdown (`X` seconds):** Immediately display a live countdown (`30s`, `29s`, …) in the macOS menu bar (`NSStatusItem` / `MenuBarExtra`) showing the remaining lock duration, with quick mouse-only access to unlock or open the dashboard.
   - **Auto-Minimise Originating Textbox Window (`App Y`):** Simultaneously and programmatically minimise the originating App Y window via `kAXMinimizedAttribute = kCFBooleanTrue` (never synthetic mouse cursor clicks). **Full-Screen Fallback:** If App Y is in macOS Full-Screen mode (`AXFullScreen == true`) or cannot be minimised, automatically fall back to `NSRunningApplication.hide()` while still engaging the `X`-second keyboard block.
   - **Non-Activating Top-Right Countdown HUD:** Display a floating, non-activating `NSPanel` (`.nonactivatingPanel`, `.floating`, `.canJoinAllSpaces`) anchored to the top-right corner showing the live countdown, `"Minimized <App Y> after unexpected focus steal by <App X>"`, and an explicit **mouse-click "Unlock Keyboard Now"** button (`>= 44x44 pt`).
5. **Emergency, Accessibility & Anti-DoS Safeguards:**
   - **Always-Pass Emergency & Accessibility Shortcuts:** During a keyboard block, always pass through VoiceOver toggle (`Cmd+F5`), VoiceOver cursor keys (`Ctrl+Option+...`), Force Quit (`Cmd+Option+Esc`), Lock Screen (`Ctrl+Cmd+Q`), and system media/brightness keys.
   - **Anti-DoS Circuit Breaker:** Track unexpected focus steals per `sourceBundleID` over a rolling **120-second** sliding window. If the same `App X` triggers **`>= 3` times in 2 minutes**, automatically quarantine `App X` (downgrade to silent V1 deferral and log `action = .antiDoSQuarantined`) so malicious pop-up spam cannot permanently lock the user's keyboard.
   - **Fail-Safe Tap Release:** Automatically re-enable on `tapDisabledByTimeout` when locked, and guarantee immediate `CGEventTap` teardown on timer expiry, mouse-click unlock, system sleep/wake, or app termination (`deinit`) so the keyboard can never remain stuck locked.
6. **Zero-PII Forensic Audit Log & Tockslip/Sheafmark Boolean Search:**
   - Append-only local JSONL / SQLite store with **SHA-256 hash chaining** (`prevHash` + canonical JSON payload → `entryHash`) providing tamper-evident anti-scapegoat proof.
   - **Strict Zero-PII Schema:** `id`, `timestampUTC`, `sourceBundleID`, `targetBundleID`, `mode`, `action`, `blockedKeyCount`, `lockDurationMs`, `earlyUnlocked`, `prevHash`, `entryHash` (**never** raw keystrokes, clipboard data, or window titles).
   - Local **Ed25519-signed JSON and CSV** forensic report export.
   - **Boolean & Operator Search Engine (Tockslip / Sheafmark benchmark):** Supports `AND`, `OR`, `NOT`, parentheses `(...)`, implicit `AND`, exact phrases `"..."`, unary exclusion `-term`, prefix/wildcard `com.apple.*`, and field qualifiers `source:`, `target:`, `action:`, `mode:`, `after:YYYY-MM-DD`, `before:YYYY-MM-DD`, `blocked:>N` / `blocked:>=N`.

---

## 3. Architecture & State Machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> TextInputActive : AX focused element is editable text
    TextInputActive --> Idle : User-initiated switch (Cmd+Tab, Cmd+Space, outside click <=500ms)
    TextInputActive --> FocusStealDetected : Unexpected App X activation / modal window

    FocusStealDetected --> AntiDoSQuarantine : App X triggers >= 3 in 2 min
    FocusStealDetected --> V1DeferredBanner : App X policy == V1
    FocusStealDetected --> V2MinimizeAndLock : Default / App X policy == V2

    V2MinimizeAndLock --> KeyboardLockedXs : Minimize App Y (or hide if Full-Screen) + Engage CGEventTap + Menu Bar Countdown + HUD
    KeyboardLockedXs --> Idle : X seconds elapsed OR Mouse-click "Unlock Now"
    V1DeferredBanner --> Idle : Focus restored to App Y + Top-right banner shown
    AntiDoSQuarantine --> Idle : App X auto-downgraded to silent V1 + Audit logged
```

---

## 4. Platform Distribution, OS Security Boundaries & Locked Decisions

### Locked `/grill-me` Architecture Decisions
1. **Distribution Channel:** **Direct Notarized macOS App (Developer ID CA G2)** — mandatory because OS-wide `AXUIElement` inspection, cross-app window minimisation, and global `CGEventTap` keyboard blocking are incompatible with the Mac App Store App Sandbox (Apple Guideline `2.4.5`). Signed with **Developer ID Application (G2 CA)** (mandatory before **1 February 2027**) + Hardened Runtime + `xcrun notarytool` + `stapler`.
2. **OS Security Boundary Disclosure (Secure Event Input):** System-level SIP/TCC/Keychain (`SecurityAgent`) prompts run under macOS Secure Event Input and cannot be intercepted by user-space apps. Plovren's UI, `Privacy & Security` help page, and public docs on `https://crispvanelabs.com/plovren` must state this boundary clearly so there are zero misleading security claims (Australian Consumer Law / Apple accuracy compliance).
3. **UI Form Factor:** **Hybrid Menu-Bar Daemon + Full Main Dashboard Window** (always-on menu bar shield + countdown status item paired with a full dashboard window for Live Shield, Forensic Audit Log Boolean search, App Policies, V1/V2 toggle, and Settings).
4. **Naming Decision Log:** Final selected project/app name is **Plovren** (superseding earlier pre-selection working candidates `Keyveil`, `Typeward`, and `Focuslatch`).

---

## 5. Master Blueprint Compliance Matrix (Baseline: December 2026)

| Compliance Area | Requirement & Implementation |
| :--- | :--- |
| **Zero-PII Local-First** | Zero accounts, zero cloud telemetry, zero keystroke logging. `CGEventTap` inspects only event type and modifier flags for emergency pass-through, incrementing `blockedKeyCount` without ever reading keystroke characters. |
| **Australian Law** | Privacy Act 1988 (zero PII collected; deterministic local rule engine with transparent disclosure for 10 Dec 2026 APP 1.7–1.9 ADM awareness), Australian Consumer Law (explicit Secure Event Input boundary disclosures), Copyright Act. |
| **International Law** | GDPR / UK GDPR (zero personal data processing), EU CRA Art. 14 (`SECURITY.md` vulnerability intake + 24h/72h patch readiness), EAA / WCAG 2.2 AA (VoiceOver pass-through during keyboard lock, `>= 24x24 px` / `>= 44x44 pt` HUD targets, high-contrast Light/Dark modes). |
| **Apple 2026–2027 Baseline** | Swift 6.2+, Apple Silicon-first (`arm64`), Xcode 26/27 SDK readiness, Developer ID **G2 CA** (pre-1 Feb 2027), Hardened Runtime, `PrivacyInfo.xcprivacy`, Liquid Glass adaptation (verifying Reduce Transparency / Increase Contrast), "Invisible Window" Dock + menu reopen compliance. |
| **Button Contrast & Shape** | All buttons have **four rounded corners** with monochrome high-contrast styling: **Light Mode** `#000000` background / `#FFFFFF` text; **Dark Mode** `#FFFFFF` background / `#000000` text. |
| **Standardized Menu Bar** | `Plovren` → `About Plovren` (not in `Help`), `Quit Plovren`. Alphabetized top-level row alongside `Help`: `Edit`, `File`, `Help`, `Settings`, `View`, `Window`. Single `Settings` menu with `Switch Light/Dark modes`. `Help` menu with `Search Help` fixed at top, followed alphabetically by `Features and Usage guide`, `Insert Search Operator`, `Legal & Licenses`, `Privacy & Security`, `Report a Concern`, `Search Operator & Command Reference`, `Third Party Notices & Consent`. |
| **Public Pages & Attribution** | All public documentation, Privacy Policy, and Support pages hosted exclusively on `https://crispvanelabs.com/plovren`. Zero references to abandoned personal blogs. |
| **Release & Git Governance** | Neutral local Git identity (`Plovren Contributors <contributors@users.noreply.github.com>`), strict zero-PII `.gitignore`, pre-commit PII/secret hook, CycloneDX SBOM, `TRADEMARK_NOTICE.md`, Private GitHub Enterprise (`crispvane-labs`) only when explicitly prompted (`[Touch ID required]`). |

---

## 6. Modular Swift 6 Codebase Plan

### 1. Core Engine Package (`Sources/PlovrenCore/`)
Platform-independent Swift 6 library containing all deterministic security, policy, search, and audit logic for fast, deterministic `swift test` / `XCTest` coverage:
- **`FocusStateMachine.swift`:** Deterministic state machine (`Idle`, `TextInputActive`, `KeyboardLocked`, `Quarantined`), `IntentionalSwitchFilter` (`<= 500 ms` suppression for outside mouse-down, `Cmd+Tab`, `Cmd+Space`), and configurable `lockDurationSeconds` (default `30`, range `1...120`).
- **`DoSGuard.swift`:** Rolling 120-second sliding-window tracker keyed by `sourceBundleID`; `>= 3` unexpected focus steals in 120s triggers Anti-DoS Quarantine (`action = .antiDoSQuarantined`, auto-downgraded to silent V1).
- **`PolicyEngine.swift`:** Global default mode (`v2MinimizeAndLock` vs `v1DeferredBanner`), customisable countdown duration (`30s` default), per-app overrides (`V2`, `V1`, `Allowlisted`), and opt-in launcher allowlist (e.g., Spotlight/Raycast/Alfred).
- **`AuditStore.swift`:** Append-only local JSONL / SQLite store with SHA-256 hash chaining (`prevHash` → `entryHash`), strict zero-PII schema, chain-integrity verifier, and local Ed25519-signed JSON/CSV export.
- **`AuditSearchEngine.swift`:** Tockslip / Sheafmark-aligned tokenizer, recursive-descent AST parser, and evaluator (`AND`, `OR`, `NOT`, `(...)`, `"..."`, `-term`, `prefix*`, `source:`, `target:`, `action:`, `mode:`, `after:`, `before:`, `blocked:>N`).

### 2. macOS System Integration (`Sources/PlovrenMacOS/`)
AppKit & CoreGraphics integration layer (Hardened Runtime + guided Accessibility & Input Monitoring onboarding):
- **`AccessibilityTextMonitor.swift`:** Observes `NSWorkspace.didActivateApplicationNotification` and `AXObserver` (`kAXFocusedUIElementChangedNotification`, `kAXWindowCreatedNotification`) to detect editable text controls (`AXTextField`, `AXTextArea`, `AXComboBox`, `AXSearchField`, editable `AXWebArea`).
- **`WindowMinimizer.swift`:** Programmatically sets `kAXMinimizedAttribute = kCFBooleanTrue` on App Y's focused window; detects Full-Screen (`AXFullScreen == true`) or unminimizable windows and falls back to `NSRunningApplication.hide()`.
- **`KeyboardGate.swift`:** Installs `CGEventTap` (`.cgSessionEventTap`, `.headInsertEventTap`, `.defaultTap`). Passively timestamps outside clicks and `Cmd+Tab`/`Cmd+Space` when idle; drops `keyDown`/`keyUp`/`keyRepeat` and increments `blockedKeyCount` when locked; always passes through `Cmd+F5`, `Ctrl+Option+...`, `Cmd+Option+Esc`, `Ctrl+Cmd+Q`, and media/brightness keys; guarantees fail-safe release on timeout, unlock, sleep/wake, or termination.

### 3. Hybrid Menu-Bar + Dashboard UI (`Sources/PlovrenUI/`)
SwiftUI + AppKit Hybrid with Liquid Glass support and monochrome 4-rounded-corner buttons:
- **`MenuBarController.swift`:** Persistent menu-bar status item showing live state (`Armed`, live countdown `30s`→`1s`, `Paused`), mouse-only **"Unlock Keyboard Now"** during active lock, and quick toggle to open the Main Dashboard Window.
- **`LockoutHUDPanel.swift`:** Non-activating floating top-right `NSPanel` (`.nonactivatingPanel`, `.floating`, `.canJoinAllSpaces`) displaying shield icon, `"Keyboard Blocked (Xs)"` live countdown ring, App Y / App X summary, high-contrast 4-rounded-corner **"Unlock Keyboard Now"** button (`>= 44x44 pt`, VoiceOver-accessible), and secondary **"Trust <App X>"** action (disabled until unlocked).
- **`MainMenuBuilder.swift`:** Standardised macOS menu bar (`Plovren → About Plovren`, alphabetised `Edit`, `File`, `Help`, `Settings`, `View`, `Window`, `Settings → Switch Light/Dark modes`, `Help → Search Help` + alphabetised items) and "Invisible Window" Dock/menu reopen handling.
- **`DashboardView.swift`:** Four views — **Live Shield**, **Forensic Audit Log** (Boolean search bar, operator helper popover, hash-chain verification badge, signed JSON/CSV export), **App Policies** (V2 / V1 / Allowlist + Quarantined apps), and **Settings** (customisable lock duration `1–120s` defaulting to `30s`, V2/V1 default mode, Light/Dark mode).

### 4. Compliance, Provenance & Packaging (`docs/`, `scripts/`)
- `PRIVACY.md`, `SECURITY.md` (EU CRA Art. 14), `TRADEMARK_NOTICE.md`, `THIRD_PARTY_NOTICES.md`, `PrivacyInfo.xcprivacy`.
- `scripts/audit_project.py` (zero-PII, zero local-path, secret scan, CycloneDX SBOM) and `scripts/notarize_macos.sh` (Developer ID G2 `codesign --options runtime --timestamp`, `xcrun notarytool submit --wait`, `stapler staple`).

---

## 7. Build Cadence & Verification Plan

### One-Feature-at-a-Time Build Cycle
Build strictly **one feature at a time**: implement feature → run automated unit/UI tests → stop and present a numbered manual verification checklist (setup/happy path, edge/failure cases, previous feature smoke check) → wait for user pass/fail → save clean local Git checkpoint.

### Automated Unit Test Suite (`PlovrenCoreTests`)
1. **State Machine & Timing:** Active textbox + unexpected App X triggers `V2MinimizeAndLock` with configurable `X`-second timer (`30s` default); `Cmd+Tab`, `Cmd+Space`, and outside mouse click within `500 ms` do not false-trigger.
2. **Full-Screen Fallback:** Unminimizable / Full-Screen App Y falls back to `hide()` while still engaging the `X`-second keyboard lock.
3. **Anti-DoS Circuit Breaker:** `>= 3` rapid focus steals from the same `sourceBundleID` within `120s` auto-quarantine App X and stop re-locking the keyboard.
4. **Emergency & Accessibility Pass-Through:** `Cmd+F5`, `Ctrl+Option+...`, `Cmd+Option+Esc`, and `Ctrl+Cmd+Q` always pass through while `Return`, `Space`, `Y`, and alphanumeric keys are dropped and counted.
5. **Hash-Chain Audit & Zero-PII:** Tampered log lines fail SHA-256 chain verification; serialized audit records contain zero keystroke characters or window titles.
6. **Tockslip / Sheafmark Boolean Search:** `AND`, `OR`, `NOT`, `(...)`, `"..."`, `-exclude`, `*` wildcards, and `source:`/`target:`/`action:`/`mode:`/`after:`/`before:`/`blocked:>N` queries return exact matches.

### Native macOS Manual Verification & 3-Stage Shoestring Test Plan
1. **Live Typejacking Simulation:** Type in Notes/TextEdit (App Y), trigger a simulated focus-stealing modal (App X) → confirm App Y minimises immediately with zero text loss, menu bar counts down `30s`→`0s`, top-right HUD appears, and `Return`/`Space` keystrokes are blocked.
2. **Early Unlock & Fail-Safe:** Click **"Unlock Keyboard Now"** (HUD or menu bar) to confirm instant unlock; force-quit Plovren mid-lock to confirm macOS immediately restores keyboard input.
3. **Full-Screen, Accessibility & Menu Bar:** Verify Full-Screen `hide()` fallback, VoiceOver (`Cmd+F5` + HUD focus), Light/Dark monochrome rounded buttons, "Invisible Window" Dock/menu reopen, and standardised menu bar layout.
4. **3-Stage macOS Shoestring Test Plan:**
   - **Pre-Flight Check ($0):** Release build tested on a brand-new clean macOS user account + XCTest suite + minimal entitlements + `spctl -a -vv` notarisation check.
   - **Beta Wave ($0):** Volunteer Mac tester wave verifying Accessibility/Input Monitoring onboarding and real-world focus-steal edge cases.
   - **Independent Paid Audit (~$100–$200):** 5 Mac testers under private NDA delivering recorded UX walkthroughs and structured bug reports.
5. **Phase 3 Source-Only Cross-AI Audit:** Export distinct zero-PII source-only audit ZIPs for Claude Code and Grok Build, reconcile unified diffs locally in Antigravity, and deterministically rebuild and sign on the trusted macOS host.
