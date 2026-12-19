import AppKit
import PlovrenCore
import PlovrenMacOS
import SwiftUI

enum HelpDocumentTopic: String, Identifiable {
    case featuresAndUsage = "Features and Usage guide"
    case legalAndLicenses = "Legal & Licenses"
    case privacyAndSecurity = "Privacy & Security"
    case reportAConcern = "Report a Concern"
    case thirdPartyNotices = "Third Party Notices & Consent"
    case aboutPlovren = "About Plovren"

    var id: String { rawValue }

    var bodyText: String {
        switch self {
        case .featuresAndUsage:
            return """
            Plovren defeats covert focus-stealing ("typejacking") attacks on macOS:
            1. Active-Textbox Monitor: Detects editable text controls without reading or storing typed text.
            2. Unexpected Focus-Steal Auto-Minimise: Programmatically minimises App Y (or hides it if Full-Screen) when App X unexpectedly steals focus, while suppressing intentional switches (Cmd+Tab, Cmd+Space, outside click <= 500 ms).
            3. Configurable 30-Second Keyboard Block & Countdown HUD: Blocks keyboard input via CGEventTap, counts down in the Menu Bar and top-right HUD, and passes through VoiceOver, Force Quit, and Lock Screen shortcuts.
            4. Anti-DoS Circuit Breaker & Per-App Policies: Auto-quarantines repeat focus-stealers (>= 3 in 2 minutes) and supports V2, V1, and Allowlist overrides.
            """
        case .legalAndLicenses:
            return """
            Plovren is developed by CrispVane Labs. All brand names, icons, and trademarks are reserved.

            Public documentation, privacy policy, and support pages are hosted at:
            https://crispvanelabs.com/plovren
            """
        case .privacyAndSecurity:
            return """
            Zero-PII & macOS Security Boundary

            • Plovren runs 100% locally with zero network dependency, zero telemetry, and zero keystroke content capture.
            • Plovren requires no user accounts or cloud sync and inspects only Accessibility role metadata (e.g., AXTextField) and frontmost app bundle identifiers. It never reads, logs, stores, or transmits typed characters, textbox contents, or window titles.
            • macOS Security Boundary: System-level macOS Secure Event Input prompts (SIP, TCC, Keychain / SecurityAgent) cannot be intercepted by user-space applications.
            """
        case .reportAConcern:
            return """
            To report a security vulnerability or functional concern, please visit the Plovren support and security portal at:
            https://crispvanelabs.com/plovren/support
            """
        case .thirdPartyNotices:
            return """
            Plovren v0.1.0 uses only native Apple macOS system frameworks (SwiftUI, AppKit, Foundation, ApplicationServices) with zero third-party runtime dependencies and zero third-party AI data sharing.
            """
        case .aboutPlovren:
            return """
            Plovren v0.1.0 (macOS Apple Silicon)
            Anti-Typejacking Focus-Guard & Accidental Authorisation Blocker

            Built by CrispVane Labs — Local-First, Zero-PII Cybersecurity Utility.
            https://crispvanelabs.com/plovren
            """
        }
    }
}

@MainActor
final class PlovrenAppState: ObservableObject {
    @Published var appearanceMode: AppAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: "plovren.appearanceMode")
            applyAppearance()
        }
    }

    @Published var configuration: PlovrenConfiguration {
        didSet {
            UserDefaults.standard.set(configuration.lockDurationSeconds, forKey: "plovren.lockDurationSeconds")
        }
    }

    init() {
        if let savedRaw = UserDefaults.standard.string(forKey: "plovren.appearanceMode"),
           let parsed = AppAppearanceMode(rawValue: savedRaw) {
            self.appearanceMode = parsed
        } else {
            self.appearanceMode = .auto
        }

        let savedDuration = UserDefaults.standard.object(forKey: "plovren.lockDurationSeconds") as? Int
        self.configuration = PlovrenConfiguration(
            lockDurationSeconds: savedDuration ?? PlovrenConfiguration.defaultLockDurationSeconds
        )
        applyAppearance()
    }

    var preferredSwiftUIColorScheme: ColorScheme? {
        switch appearanceMode {
        case .auto:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch appearanceMode {
        case .auto:
            return nil
        case .light:
            return NSAppearance(named: .aqua)
        case .dark:
            return NSAppearance(named: .darkAqua)
        }
    }

    func isEffectiveDark(colorScheme: ColorScheme) -> Bool {
        switch appearanceMode {
        case .auto:
            return colorScheme == .dark
        case .light:
            return false
        case .dark:
            return true
        }
    }

    func cycleAppearanceMode() {
        appearanceMode = appearanceMode.nextCycledMode()
    }

    func applyAppearance() {
        NSApp?.appearance = nsAppearance
    }
}

struct DashboardView: View {
    @ObservedObject var monitor: AccessibilityTextMonitor
    @ObservedObject var appState: PlovrenAppState
    @Environment(\.colorScheme) private var colorScheme

    @State private var durationInput: String = ""
    @State private var durationValidationError: String?
    @State private var durationSavedNotice: String?
    @State private var policyBundleInput: String = ""
    @State private var selectedPolicyOverride: AppPolicyOverride = .allowlisted
    @State private var policyValidationError: String?
    @State private var activeActionButtonID: String?

    private var isDark: Bool {
        appState.isEffectiveDark(colorScheme: colorScheme)
    }

    private var windowBackground: Color {
        isDark ? .black : .white
    }

    private var primaryText: Color {
        isDark ? .white : .black
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerSection
                liveStatusCard
                if !monitor.hasAccessibilityPermission {
                    permissionRecoveryCard
                }
                autoMinimiseProtectionCard
                appPoliciesCard
                lockDurationCard
            }
            .padding(22)
        }
        .frame(minWidth: 540, minHeight: 480)
        .background(windowBackground.ignoresSafeArea())
        .foregroundStyle(primaryText)
        .onAppear {
            durationInput = String(appState.configuration.lockDurationSeconds)
            monitor.lockDurationSeconds = appState.configuration.lockDurationSeconds
            monitor.startMonitoring()
        }
    }

    private func monochromeCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(windowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(primaryText.opacity(0.25), lineWidth: 1)
        )
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: monitor.status.menuBarSymbolName)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(primaryText)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Plovren")
                    .font(.title.bold())
                    .foregroundStyle(primaryText)
                Text("Anti-Typejacking Focus-Guard • Local-First macOS Cybersecurity")
                    .font(.subheadline)
                    .foregroundStyle(primaryText)
            }

            Spacer()
        }
    }

    private var liveStatusCard: some View {
        monochromeCard {
            HStack {
                Text("Live Shield Status")
                    .font(.headline)
                    .foregroundStyle(primaryText)
                Spacer()
                Text(monitor.status.menuBarTitle)
                    .font(.subheadline.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(statusBadgeColor.opacity(0.22))
                    )
                    .foregroundStyle(primaryText)
                    .overlay(
                        Capsule().strokeBorder(statusBadgeColor, lineWidth: 1)
                    )
                    .accessibilityLabel("Current shield status: \(monitor.status.menuBarTitle)")
            }

            Divider()

            switch monitor.status {
            case .permissionRequired:
                Text("Accessibility permission is required before Plovren can detect active textboxes in other macOS apps.")
                    .font(.callout)
                    .foregroundStyle(primaryText)
            case let .idle(frontmostBundleID):
                Text("No editable textbox is currently focused.")
                    .font(.callout)
                    .foregroundStyle(primaryText)
                if let frontmostBundleID {
                    Text("Frontmost app: \(frontmostBundleID)")
                        .font(.caption)
                        .foregroundStyle(primaryText)
                }
            case let .textboxActive(appBundleID, role):
                Text("Active editable textbox detected — ready to arm focus-steal protection.")
                    .font(.callout.bold())
                    .foregroundStyle(primaryText)
                Text("App bundle ID: \(appBundleID)  •  AX Role: \(role)")
                    .font(.caption)
                    .foregroundStyle(primaryText)
            }

            HStack(spacing: 10) {
                Button("Refresh Status Now") {
                    activeActionButtonID = "refreshStatus"
                    monitor.refreshPermissionAndState()
                }
                .buttonStyle(PlovrenButtonStyle(isActive: activeActionButtonID == "refreshStatus"))
            }
            .padding(.top, 4)
        }
    }

    private var permissionRecoveryCard: some View {
        monochromeCard {
            Label("Accessibility Permission Required", systemImage: "lock.shield")
                .font(.headline)
                .foregroundStyle(primaryText)
            Text("Grant Plovren Accessibility access in System Settings → Privacy & Security → Accessibility so it can detect when your cursor is blinking in a textbox. Plovren never reads or logs typed text.")
                .font(.callout)
                .foregroundStyle(primaryText)
            HStack(spacing: 10) {
                Button("Prompt for Accessibility Access") {
                    activeActionButtonID = "promptAccessibility"
                    monitor.requestAccessibilityPermission()
                }
                .buttonStyle(PlovrenButtonStyle(isActive: activeActionButtonID == "promptAccessibility"))

                Button("Open Accessibility Settings") {
                    activeActionButtonID = "openAccessibility"
                    monitor.openAccessibilitySettings()
                }
                .buttonStyle(PlovrenButtonStyle(isActive: activeActionButtonID == "openAccessibility"))
            }
        }
    }

    private var autoMinimiseProtectionCard: some View {
        monochromeCard {
            HStack {
                Text("Focus-Steal Auto-Minimise & Keyboard Block")
                    .font(.headline)
                    .foregroundStyle(primaryText)
                Spacer()
                Text(monitor.isProtectionArmed ? "Armed" : "Paused")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill((monitor.isProtectionArmed ? Color.green : primaryText).opacity(0.18))
                    )
                    .foregroundStyle(primaryText)
                    .overlay(
                        Capsule().strokeBorder(monitor.isProtectionArmed ? Color.green : primaryText, lineWidth: 1)
                    )
            }

            Text("When another app unexpectedly steals focus while a textbox is active (without a user click, Cmd+Tab, or Cmd+Space within 500 ms), Plovren immediately blocks keyboard input for your configured duration, counts down in the menu bar, and minimises the originating app window—or hides it if Full-Screen.")
                .font(.callout)
                .foregroundStyle(primaryText)

            HStack(spacing: 10) {
                Button(monitor.isProtectionArmed ? "Pause Protection" : "Arm Protection") {
                    activeActionButtonID = "toggleProtection"
                    monitor.isProtectionArmed.toggle()
                }
                .buttonStyle(PlovrenButtonStyle(isActive: monitor.isProtectionArmed))

                if let countdown = monitor.simulationCountdown {
                    Button("Cancel Test (\(countdown)s)") {
                        activeActionButtonID = "cancelTest"
                        monitor.cancelSimulatedFocusSteal()
                    }
                    .buttonStyle(PlovrenButtonStyle(isActive: true))
                } else {
                    Button("Simulate Focus-Steal Test (5s)") {
                        activeActionButtonID = "simulateTest"
                        monitor.scheduleSimulatedFocusSteal(delaySeconds: 5)
                    }
                    .buttonStyle(PlovrenButtonStyle(isActive: activeActionButtonID == "simulateTest"))
                    .disabled(!monitor.hasAccessibilityPermission)
                }
            }

            if let countdown = monitor.simulationCountdown {
                Text("Switch to Notes or TextEdit and click inside a textbox now — Calculator will steal focus in \(countdown)s...")
                    .font(.caption.bold())
                    .foregroundStyle(primaryText)
            }

            if case let .locked(remaining, total, blockedCount, sourceApp, targetApp, _) = monitor.keyboardLockState {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Keyboard Input Blocked: \(remaining)s remaining (of \(total)s)")
                        .font(.subheadline.bold())
                        .foregroundStyle(primaryText)
                    Text("Blocked keystrokes: \(blockedCount) • \(targetApp) protected from \(sourceApp)")
                        .font(.caption)
                        .foregroundStyle(primaryText)
                    Button("Unlock Keyboard Now") {
                        monitor.unlockKeyboardNow()
                    }
                    .buttonStyle(PlovrenButtonStyle())
                }
            }

            if let gateError = monitor.keyboardGateError {
                Text(gateError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if let outcome = monitor.lastFocusStealOutcome {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Last Intercepted Focus Steal")
                            .font(.subheadline.bold())
                            .foregroundStyle(primaryText)
                        Spacer()
                        Button("Clear") {
                            monitor.clearLastFocusStealOutcome()
                        }
                        .buttonStyle(PlovrenButtonStyle())
                    }
                    Text("Policy Result: \(outcome.resolvedAction.displayName)")
                        .font(.callout.bold())
                        .foregroundStyle(primaryText)
                    if outcome.resolvedAction == .v2MinimizeAndLock {
                        Text("Window Action: \(outcome.minimizeAction.displayName)")
                            .font(.caption)
                            .foregroundStyle(primaryText)
                    }
                    Text("Focus-stealing app (App X): \(outcome.event.sourceAppBundleID)")
                        .font(.caption)
                        .foregroundStyle(primaryText)
                    Text("Protected textbox app (App Y): \(outcome.event.targetAppBundleID) (\(outcome.event.targetRole))")
                        .font(.caption)
                        .foregroundStyle(primaryText)
                }
            }
        }
    }

    private var appPoliciesCard: some View {
        monochromeCard {
            Text("Protection Mode, Per-App Policies & Anti-DoS")
                .font(.headline)
                .foregroundStyle(primaryText)

            Picker("Global Default Mode", selection: $monitor.defaultMode) {
                ForEach(ProtectionMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.menu)

            Divider()

            Text("Per-App Override (V2 / V1 / Allowlist)")
                .font(.subheadline.bold())
                .foregroundStyle(primaryText)

            HStack(spacing: 8) {
                TextField("e.g. com.apple.calculator", text: $policyBundleInput)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("App bundle identifier")

                Picker("Policy", selection: $selectedPolicyOverride) {
                    ForEach(AppPolicyOverride.allCases, id: \.self) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .labelsHidden()
                .frame(width: 210)

                Button("Add Rule") {
                    activeActionButtonID = "addRule"
                    addAppPolicyRule()
                }
                .buttonStyle(PlovrenButtonStyle(isActive: activeActionButtonID == "addRule"))
            }

            if let policyError = policyValidationError {
                Text(policyError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if !monitor.perAppOverrides.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(monitor.perAppOverrides.keys.sorted(), id: \.self) { bundleID in
                        if let override = monitor.perAppOverrides[bundleID] {
                            HStack {
                                Text("\(bundleID) — \(override.displayName)")
                                    .font(.caption)
                                    .foregroundStyle(primaryText)
                                Spacer()
                                Button("Remove") {
                                    monitor.removeAppPolicy(for: bundleID)
                                }
                                .buttonStyle(PlovrenButtonStyle())
                            }
                        }
                    }
                }
            }

            if !monitor.quarantinedBundleIDs.isEmpty {
                Divider()
                Text("Anti-DoS Quarantined Apps (3+ Focus Steals in 2 Min)")
                    .font(.subheadline.bold())
                    .foregroundStyle(primaryText)

                ForEach(monitor.quarantinedBundleIDs, id: \.self) { bundleID in
                    HStack {
                        Text(bundleID)
                            .font(.caption.bold())
                            .foregroundStyle(primaryText)
                        Spacer()
                        Button("Release Quarantine") {
                            monitor.releaseQuarantine(for: bundleID)
                        }
                        .buttonStyle(PlovrenButtonStyle())
                    }
                }
            }
        }
    }

    private func addAppPolicyRule() {
        switch PolicyEngine.validateBundleID(policyBundleInput) {
        case let .valid(bundleID):
            monitor.setAppPolicy(selectedPolicyOverride, for: bundleID)
            policyBundleInput = ""
            policyValidationError = nil
        case let invalid:
            policyValidationError = invalid.errorMessage
        }
    }

    private var lockDurationCard: some View {
        monochromeCard {
            Text("Keyboard Block Duration (Seconds)")
                .font(.headline)
                .foregroundStyle(primaryText)
            Text("Default is 30 seconds (valid range: 1–120 seconds). Governs the menu bar countdown timer and keyboard block.")
                .font(.callout)
                .foregroundStyle(primaryText)

            HStack(spacing: 10) {
                TextField("30", text: $durationInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .accessibilityLabel("Keyboard block duration in seconds")

                Button("Save Duration") {
                    activeActionButtonID = "saveDuration"
                    saveDuration()
                }
                .buttonStyle(PlovrenButtonStyle(isActive: activeActionButtonID == "saveDuration"))

                Button("Reset to 30s") {
                    activeActionButtonID = "resetDuration"
                    durationInput = "30"
                    saveDuration()
                }
                .buttonStyle(PlovrenButtonStyle(isActive: activeActionButtonID == "resetDuration"))
            }

            if let error = durationValidationError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let saved = durationSavedNotice {
                Text(saved)
                    .font(.caption)
                    .foregroundStyle(primaryText)
            }
        }
    }

    private var statusBadgeColor: Color {
        switch monitor.status {
        case .permissionRequired:
            return .orange
        case .idle:
            return primaryText
        case .textboxActive:
            return .green
        }
    }

    private func saveDuration() {
        switch PlovrenConfiguration.validateLockDurationInput(durationInput) {
        case let .valid(seconds):
            appState.configuration.lockDurationSeconds = seconds
            monitor.lockDurationSeconds = seconds
            durationInput = String(seconds)
            durationValidationError = nil
            durationSavedNotice = "Saved: keyboard block duration set to \(seconds) seconds."
        case let invalid:
            durationValidationError = invalid.errorMessage
            durationSavedNotice = nil
        }
    }
}
