# Plovren — Complete Zero-PII Architecture & Development Conversation History

**Dates:** 18–19 December 2026  
**Project:** Plovren (`com.crispvanelabs.plovren` — macOS Apple Silicon `arm64`, Swift 6, Direct Notarized Target)  
**Baseline Release Candidate:** `v0.1.0-rc4`  
**Privacy Hygiene:** Scrubbed 100% of personal identifiers, local OS user paths, and authentication nonces.

---

## Part 1 — Originating Threat Model & Concept Evolution (18–19 December 2026)

### 1.1 Version 1 Concept — Anti-Typejacking Focus Lock
- **Problem Identified:** Covert timing-based "typejacking" / focus-stealing / UI redressing attacks where background malware or poorly behaved software detects when a user has clicked into an active text field (high probability of active typing) and triggers a pop-up or confirmation dialog so in-flight keystrokes (`Return`, `Space`, `Y`) inadvertently approve an unintended command—causing system errors or creating false "user approved command" cover.
- **Version 1 Countermeasure:** While an editable text input has focus, prevent background windows/pop-ups from stealing active focus and route pending alerts to a non-activating top-right visual notification banner.

### 1.2 Version 2 Concept — Human-Factors Circuit Breaker + Instant Keyboard Block
- **Enhancement for High-Assurance Environments:** When an active textbox (`App Y`) has a blinking text cursor or is selected and another application (`App X`) unexpectedly steals focus:
  1. **Immediately block keyboard input globally** for **30 seconds** (default; user-customisable `1–120` seconds) via `CGEventTap` so in-flight keystrokes (~200–350 ms human reaction window) cannot land on `App X`.
  2. **Display a live `X`-second countdown** in the macOS menu bar and a non-activating floating top-right Countdown HUD with an explicit mouse-click **"Unlock Keyboard Now"** button.
  3. **Simultaneously auto-minimise `App Y`** programmatically (`kAXMinimizedAttribute = true`, falling back to `NSRunningApplication.hide()` when `App Y` is in macOS Full-Screen mode) so draft text is preserved with zero data loss, typing muscle memory breaks immediately, and genuinely urgent alerts from `App X` remain visible.

### 1.3 `/grill-me` Architecture Decisions Locked
1. **Distribution Channel:** Direct Notarized macOS App (Developer ID CA G2 + Hardened Runtime + `notarytool` + `stapler`) because system-wide `AXUIElement` inspection, cross-app window minimisation, and global `CGEventTap` keyboard blocking exceed Mac App Store App Sandbox limits (Guideline `2.4.5`).
2. **OS Security Boundary Transparency:** Explicitly disclose that system-level macOS Secure Event Input prompts (SIP, TCC, Keychain / `SecurityAgent`) cannot be intercepted by user-space apps.
3. **Intentional-Switch Suppression Filter:** Suppress false-positive triggers when a user-initiated switch signal (`Cmd+Tab`, `Cmd+Space`, or outside mouse click) occurred within `<= 500 ms`.
4. **Emergency, Accessibility & Anti-DoS Safeguards:**
   - Always pass through VoiceOver (`Cmd+F5`, `Ctrl+Option+…`), Force Quit (`Cmd+Option+Esc`), Lock Screen (`Ctrl+Cmd+Q`), and media/brightness keys during a keyboard lock.
   - Guarantee fail-safe `CGEventTap` release on timer expiry, mouse-click unlock, system sleep, or app termination.
   - Enforce an **Anti-DoS Circuit Breaker**: if the same `sourceBundleID` triggers `>= 3` unexpected focus steals within `120` seconds, automatically quarantine `App X` into silent V1 deferral so pop-up spam cannot lock the user's keyboard.
5. **Final Brand Name:** **Plovren** (published under **CrispVane Labs**, public web pages routed to `https://crispvanelabs.com/plovren`).

---

## Part 2 — Iterative macOS Swift 6 Development & Verification Log (19 December 2026)

### 2.1 One-Feature-at-a-Time Build & Verification Milestones
- **Workspace & Blueprint Baseline:** Initialized zero-PII local Git (`Plovren Contributors <contributors@users.noreply.github.com>`), `.gitignore`, `.githooks/pre-commit` path/secret guardrail, and `APP_DEVELOPMENT_MASTER_BLUEPRINT.md`.
- **Feature 1 (`v0.1.0-feature-1`, Verified Pass):** `PlovrenCore` (`FocusGuardTypes`, `EditableRoleClassifier`, `ActiveTextboxTracker`) + `PlovrenMacOS` (`AccessibilityTextMonitor` reading only AX role/subrole/editable/selected-range presence—never text content or window titles) + runnable macOS menu-bar & dashboard shell + customisable lock duration (`1–120s`, default `30s`) with input validation.
- **Feature 2 (`v0.1.0-feature-2`, Verified Pass):** `FocusStealDetector` (`<= 500 ms` intentional-switch suppression), `IntentionalSwitchObserver`, `WindowMinimizer` (`kAXMinimizedAttribute = true` with Full-Screen `NSRunningApplication.hide()` fallback), and 5-second simulated focus-steal test harness (activating macOS Calculator).
- **Feature 3 (`v0.1.0-feature-3`, Verified Pass):** `KeyboardGatePolicy`, thread-safe `KeyboardGate` (`CGEventTap` with `OSAllocatedUnfairLock` and fail-safe teardown), live menu bar countdown (`Locked 30s` → `0s`), and non-activating top-right `LockoutHUDPanel` (`.nonactivatingPanel`) with mouse-only **Unlock Keyboard Now**.
- **Feature 4 (`v0.1.0-feature-4`, Verified Pass):** `DoSGuard` (rolling 120-second sliding window, `>= 3` steals auto-quarantine), `PolicyEngine` (global V2/V1 default + per-app V2, V1, and Allowlist overrides + bundle ID validation), and non-activating `V1BannerPanel`.
- *(Note: An experimental Feature 5 local audit log & Boolean search module was prototyped and subsequently removed by product decision in `v0.1.0-rc2` to keep Plovren ultra-lean and zero-storage.)*

### 2.2 Phase 3 Compliance, SBOM & CI Baseline (`v0.1.0-rc1`)
- Added `README.md`, `PRIVACY.md` (Australian Privacy Act APP 1.7–1.9 ADM disclosure + Secure Event Input boundary), `SECURITY.md` (EU CRA Art. 14 24h/72h intake), `TRADEMARK_NOTICE.md`, `THIRD_PARTY_NOTICES.md`, `sbom.cdx.json` (CycloneDX 1.5), `PrivacyInfo.xcprivacy`, `docs/USER_GUIDE_V0_1.md`, `docs/CLEAN_ACCOUNT_PREFLIGHT_CHECKLIST.md`, `docs/FOUNDER_TEST_REPORT_1.md`, `scripts/notarize_macos.sh`, `scripts/audit_project.py`, and `.github/workflows/ci.yml`.

### 2.3 Product UI, Contrast & Native AppKit Menu Bar Refinements (`v0.1.0-rc2` → `v0.1.0-rc4`)
1. **Pure Monochrome High-Contrast Theme (`v0.1.0-rc2`):**
   - **Light Mode:** All window/card backgrounds pure white (`#FFFFFF`); all text (including secondary captions) pure black (`#000000`); buttons four rounded corners with `#000000` background and `#FFFFFF` text.
   - **Dark Mode:** All window/card backgrounds pure black (`#000000`); all text pure white (`#FFFFFF`); buttons four rounded corners with `#FFFFFF` background and `#000000` text.
   - **Appearance Modes:** Added `Auto mode` alongside `Light mode` and `Dark mode` under `Settings → Switch Light/Dark modes` (and removed redundant `Cycle Appearance Mode` and header `Appearance` dropdown in `v0.1.0-rc3`).
2. **Active & Clicked Button Tick Prefix (`v0.1.0-rc3`):**
   - Every button displays an additional `✓ ` prefix before its title whenever clicked or active (`PlovrenButtonStyle`).
3. **App Icon, Streamlined `Help` Menu & Isolated Help Window (`v0.1.0-rc2`):**
   - Generated multi-resolution macOS `AppIcon.icns` (`CFBundleIconFile = AppIcon`).
   - Removed Forensic Audit Log & Boolean Search, removed `Insert Search Operator` and `Search Operator & Command Reference` from `Help`, and relocated `Zero-PII & macOS Security Boundary` from the homepage Dashboard into `Help → Privacy & Security`.
   - Routed all `Help` topics and `About Plovren` through `HelpDocumentWindowController` so clicking any `Help` item opens **only** that Help window and never spawns duplicate main Plovren windows.
4. **Deterministic Native AppKit `NSMenu` & `NSStatusItem` Fix (`v0.1.0-rc4`):**
   - Replaced SwiftUI `.commands` and `MenuBarExtra` with a native AppKit `NSMenu` bar and `NSStatusItem` owned directly by `PlovrenAppDelegate` (`sharedDelegate` strongly retained on `PlovrenEntryPoint`).
   - Permanently locks alphabetical top-level menu header ordering (`Plovren | Edit | File | Help | Settings | View | Window`) with native Spotlight `Search` pinned at the top of `Help` (`NSApp.helpMenu`), standard responder Edit/Window shortcuts, and reliable menu item execution even when all windows are closed.
   - **Automated Verification Status at Export (`v0.1.0-rc4`):** `20/20` `XCTest` unit tests passing, `0` compiler warnings, `0` PII/secret/local-path findings in `scripts/audit_project.py`, native Apple Silicon `arm64` Release binary.

---

## Addendum — Independent Security, Concurrency & UX Audit (19 December 2026)

An independent audit of `v0.1.0` hardened the keyboard gate (dedicated event-tap thread, monotonic deadline enforced inside the tap, bounded Accessibility timeouts, release on wake / fast user switching / permission revocation, held-key drain), closed detection bypasses (process-ID identity instead of self-declared bundle identifiers, apps without a bundle identifier, activation/poll ordering race, clicks into the protected text field), added a global Anti-DoS lock budget against bundle-identifier rotation, sanitised untrusted strings shown in the UI, removed every non-monochrome colour and opacity blend from the interface, and corrected documentation that still described the removed audit-log feature. Regression tests cover each fix.
