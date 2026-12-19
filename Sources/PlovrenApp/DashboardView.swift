import PlovrenCore
import PlovrenMacOS
import SwiftUI

enum HelpDocumentTopic: String, Identifiable {
    case featuresAndUsage = "Features and Usage guide"
    case insertSearchOperator = "Insert Search Operator"
    case legalAndLicenses = "Legal & Licenses"
    case privacyAndSecurity = "Privacy & Security"
    case reportAConcern = "Report a Concern"
    case searchOperatorReference = "Search Operator & Command Reference"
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
            5. Zero-PII SHA-256 Hash-Chained Forensic Audit Log: Searchable with Boolean & field operators and exportable as Ed25519-signed JSON or CSV.
            """
        case .insertSearchOperator:
            return """
            Use the quick operator buttons in the Forensic Audit Log search bar or type any operator directly:
            • Boolean: AND, OR, NOT, (...)
            • Exact phrase: "v2MinimizeAndLock"
            • Exclusion: -source:com.apple.Safari
            • Wildcard: source:com.apple.*
            • Fields: source:, target:, action:, mode:, after:YYYY-MM-DD, before:YYYY-MM-DD, blocked:>0
            """
        case .legalAndLicenses:
            return """
            Plovren is developed by CrispVane Labs. All brand names, icons, and trademarks are reserved.

            Public documentation, privacy policy, and support pages are hosted at:
            https://crispvanelabs.com/plovren
            """
        case .privacyAndSecurity:
            return """
            Zero-PII & Local-First Guarantee:
            • Plovren runs 100% locally and offline. No user accounts, cloud telemetry, or network calls are required.
            • Plovren inspects only Accessibility role metadata (e.g., AXTextField) and frontmost app bundle identifiers. It never reads, logs, stores, or transmits typed characters, textbox contents, or window titles.
            • Forensic audit logs are SHA-256 hash-chained locally and can be exported with Ed25519 signatures.

            macOS Security Boundary:
            • System-level macOS Secure Event Input prompts (SIP, TCC, Keychain / SecurityAgent) cannot be intercepted by user-space applications.
            """
        case .reportAConcern:
            return """
            To report a security vulnerability or functional concern, please visit the Plovren support and security portal at:
            https://crispvanelabs.com/plovren/support
            """
        case .searchOperatorReference:
            return """
            Tockslip / Sheafmark-Aligned Forensic Audit Search Reference:
            • AND / OR / NOT / (...) — Combine expressions (implicit AND between space-separated terms)
            • "exact phrase" — Match exact substring
            • -term — Exclude matching entries (e.g. -mode:v1)
            • prefix* — Wildcard matching (e.g. source:com.apple.*)
            • source:<bundleID> — Focus-stealing App X
            • target:<bundleID> — Protected textbox App Y
            • action:<name> — v2MinimizeAndLock, v1DeferredBanner, antiDoSQuarantined
            • mode:v2 | mode:v1 — Operating mode
            • after:YYYY-MM-DD / before:YYYY-MM-DD — UTC date range
            • blocked:>N, blocked:>=N, blocked:<N, blocked:<=N, blocked:N — Blocked keystroke count
            """
        case .thirdPartyNotices:
            return """
            Plovren v0.1.0 uses only native Apple macOS system frameworks (SwiftUI, AppKit, Foundation, ApplicationServices, CryptoKit) with zero third-party runtime dependencies and zero third-party AI data sharing.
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
    @Published var isDarkMode: Bool {
        didSet {
            UserDefaults.standard.set(isDarkMode, forKey: "plovren.isDarkMode")
            applyAppearance()
        }
    }

    @Published var configuration: PlovrenConfiguration {
        didSet {
            UserDefaults.standard.set(configuration.lockDurationSeconds, forKey: "plovren.lockDurationSeconds")
        }
    }

    @Published var activeHelpTopic: HelpDocumentTopic?

    init() {
        let savedDark = UserDefaults.standard.object(forKey: "plovren.isDarkMode") as? Bool
        self.isDarkMode = savedDark ?? false

        let savedDuration = UserDefaults.standard.object(forKey: "plovren.lockDurationSeconds") as? Int
        self.configuration = PlovrenConfiguration(
            lockDurationSeconds: savedDuration ?? PlovrenConfiguration.defaultLockDurationSeconds
        )
        applyAppearance()
    }

    func toggleAppearance() {
        isDarkMode.toggle()
    }

    func applyAppearance() {
        NSApp?.appearance = NSAppearance(named: isDarkMode ? .darkAqua : .aqua)
    }
}

struct DashboardView: View {
    @ObservedObject var monitor: AccessibilityTextMonitor
    @ObservedObject var appState: PlovrenAppState

    @State private var durationInput: String = ""
    @State private var durationValidationError: String?
    @State private var durationSavedNotice: String?
    @State private var policyBundleInput: String = ""
    @State private var selectedPolicyOverride: AppPolicyOverride = .allowlisted
    @State private var policyValidationError: String?
    @State private var auditSearchQuery: String = ""
    @State private var auditExportNotice: String?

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
                forensicAuditCard
                lockDurationCard
                securityBoundaryCard
            }
            .padding(22)
        }
        .frame(minWidth: 520, minHeight: 460)
        .onAppear {
            durationInput = String(appState.configuration.lockDurationSeconds)
            monitor.lockDurationSeconds = appState.configuration.lockDurationSeconds
            monitor.startMonitoring()
        }
        .sheet(item: $appState.activeHelpTopic) { topic in
            VStack(alignment: .leading, spacing: 14) {
                Text(topic.rawValue)
                    .font(.title2.bold())
                ScrollView {
                    Text(topic.bodyText)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer()
                    Button("Close") {
                        appState.activeHelpTopic = nil
                    }
                    .buttonStyle(PlovrenButtonStyle())
                }
            }
            .padding(22)
            .frame(minWidth: 440, minHeight: 280)
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: monitor.status.menuBarSymbolName)
                .font(.system(size: 30, weight: .semibold))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Plovren")
                    .font(.title.bold())
                Text("Anti-Typejacking Focus-Guard • Feature 5: Forensic Audit Log & Boolean Search")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(appState.isDarkMode ? "Switch to Light Mode" : "Switch to Dark Mode") {
                appState.toggleAppearance()
            }
            .buttonStyle(PlovrenButtonStyle())
            .accessibilityLabel("Switch Light and Dark modes")
        }
    }

    private var liveStatusCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Live Shield Status")
                        .font(.headline)
                    Spacer()
                    Text(monitor.status.menuBarTitle)
                        .font(.subheadline.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(statusBadgeColor.opacity(0.18))
                        )
                        .foregroundStyle(statusBadgeColor)
                        .accessibilityLabel("Current shield status: \(monitor.status.menuBarTitle)")
                }

                Divider()

                switch monitor.status {
                case .permissionRequired:
                    Text("Accessibility permission is required before Plovren can detect active textboxes in other macOS apps.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                case let .idle(frontmostBundleID):
                    Text("No editable textbox is currently focused.")
                        .font(.callout)
                    if let frontmostBundleID {
                        Text("Frontmost app: \(frontmostBundleID)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                case let .textboxActive(appBundleID, role):
                    Text("Active editable textbox detected — ready to arm focus-steal protection.")
                        .font(.callout.bold())
                    Text("App bundle ID: \(appBundleID)  •  AX Role: \(role)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Button("Refresh Status Now") {
                        monitor.refreshPermissionAndState()
                    }
                    .buttonStyle(PlovrenButtonStyle())
                }
                .padding(.top, 4)
            }
            .padding(6)
        }
    }

    private var permissionRecoveryCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Label("Accessibility Permission Required", systemImage: "lock.shield")
                    .font(.headline)
                Text("Grant Plovren Accessibility access in System Settings → Privacy & Security → Accessibility so it can detect when your cursor is blinking in a textbox. Plovren never reads or logs typed text.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("Prompt for Accessibility Access") {
                        monitor.requestAccessibilityPermission()
                    }
                    .buttonStyle(PlovrenButtonStyle())

                    Button("Open Accessibility Settings") {
                        monitor.openAccessibilitySettings()
                    }
                    .buttonStyle(PlovrenButtonStyle())
                }
            }
            .padding(6)
        }
    }

    private var autoMinimiseProtectionCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Focus-Steal Auto-Minimise (Feature 2)")
                        .font(.headline)
                    Spacer()
                    Text(monitor.isProtectionArmed ? "Armed" : "Paused")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill((monitor.isProtectionArmed ? Color.green : Color.secondary).opacity(0.18))
                        )
                        .foregroundStyle(monitor.isProtectionArmed ? .green : .secondary)
                }

                Text("When another app unexpectedly steals focus while a textbox is active (without a user click, Cmd+Tab, or Cmd+Space within 500 ms), Plovren immediately minimises the originating app window—or hides it if Full-Screen.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Button(monitor.isProtectionArmed ? "Pause Protection" : "Arm Protection") {
                        monitor.isProtectionArmed.toggle()
                    }
                    .buttonStyle(PlovrenButtonStyle())

                    if let countdown = monitor.simulationCountdown {
                        Button("Cancel Test (\(countdown)s)") {
                            monitor.cancelSimulatedFocusSteal()
                        }
                        .buttonStyle(PlovrenButtonStyle())
                    } else {
                        Button("Simulate Focus-Steal Test (5s)") {
                            monitor.scheduleSimulatedFocusSteal(delaySeconds: 5)
                        }
                        .buttonStyle(PlovrenButtonStyle())
                        .disabled(!monitor.hasAccessibilityPermission)
                    }
                }

                if let countdown = monitor.simulationCountdown {
                    Text("Switch to Notes or TextEdit and click inside a textbox now — Calculator will steal focus in \(countdown)s...")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }

                if case let .locked(remaining, total, blockedCount, sourceApp, targetApp, _) = monitor.keyboardLockState {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Keyboard Input Blocked: \(remaining)s remaining (of \(total)s)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.orange)
                        Text("Blocked keystrokes: \(blockedCount) • \(targetApp) protected from \(sourceApp)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
                            Spacer()
                            Button("Clear") {
                                monitor.clearLastFocusStealOutcome()
                            }
                            .buttonStyle(PlovrenButtonStyle())
                        }
                        Text("Policy Result: \(outcome.resolvedAction.displayName)")
                            .font(.callout.bold())
                        if outcome.resolvedAction == .v2MinimizeAndLock {
                            Text("Window Action: \(outcome.minimizeAction.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("Focus-stealing app (App X): \(outcome.event.sourceAppBundleID)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Protected textbox app (App Y): \(outcome.event.targetAppBundleID) (\(outcome.event.targetRole))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(6)
        }
    }

    private var appPoliciesCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Protection Mode, Per-App Policies & Anti-DoS (Feature 4)")
                    .font(.headline)

                Picker("Global Default Mode", selection: $monitor.defaultMode) {
                    ForEach(ProtectionMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.menu)

                Divider()

                Text("Per-App Override (V2 / V1 / Allowlist)")
                    .font(.subheadline.bold())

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
                        addAppPolicyRule()
                    }
                    .buttonStyle(PlovrenButtonStyle())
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
                        .foregroundStyle(.orange)

                    ForEach(monitor.quarantinedBundleIDs, id: \.self) { bundleID in
                        HStack {
                            Text(bundleID)
                                .font(.caption.bold())
                            Spacer()
                            Button("Release Quarantine") {
                                monitor.releaseQuarantine(for: bundleID)
                            }
                            .buttonStyle(PlovrenButtonStyle())
                        }
                    }
                }
            }
            .padding(6)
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

    private var forensicAuditCard: some View {
        let searchResult: (records: [AuditRecord], error: String?) = {
            do {
                let matched = try AuditSearchEngine.filter(
                    records: monitor.auditRecords,
                    query: auditSearchQuery
                )
                return (matched, nil)
            } catch let err as AuditSearchParseError {
                return ([], err.message)
            } catch {
                return ([], "Unable to evaluate search query.")
            }
        }()

        return GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Forensic Audit Log & Boolean Search (Feature 5)")
                        .font(.headline)
                    Spacer()
                    Text(monitor.auditChainVerification.summaryText)
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill((monitor.auditChainVerification.isValid ? Color.green : Color.red).opacity(0.18))
                        )
                        .foregroundStyle(monitor.auditChainVerification.isValid ? .green : .red)
                }

                HStack(spacing: 8) {
                    TextField("Search e.g. source:com.apple.* AND blocked:>0", text: $auditSearchQuery)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search forensic audit log with Boolean operators")

                    if !auditSearchQuery.isEmpty {
                        Button("Clear") {
                            auditSearchQuery = ""
                        }
                        .buttonStyle(PlovrenButtonStyle())
                    }
                }

                HStack(spacing: 6) {
                    ForEach(["AND", "OR", "NOT", "source:", "target:", "blocked:>0"], id: \.self) { token in
                        Button(token) {
                            appendSearchOperator(token)
                        }
                        .buttonStyle(PlovrenButtonStyle())
                    }
                }

                if let parseError = searchResult.error {
                    Text(parseError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack(spacing: 8) {
                    Button("Verify Hash Chain") {
                        monitor.refreshAuditState()
                    }
                    .buttonStyle(PlovrenButtonStyle())

                    Button("Export Signed JSON") {
                        exportSignedAudit(format: "json", records: searchResult.records)
                    }
                    .buttonStyle(PlovrenButtonStyle())

                    Button("Export Signed CSV") {
                        exportSignedAudit(format: "csv", records: searchResult.records)
                    }
                    .buttonStyle(PlovrenButtonStyle())
                }

                if let notice = auditExportNotice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                if searchResult.records.isEmpty {
                    Text(auditSearchQuery.isEmpty ? "No forensic audit events recorded yet. Trigger a focus steal to record a SHA-256 hash-chained entry." : "No audit records match your search query.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(searchResult.records.prefix(15)) { record in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(record.timestampUTC) • \(record.action) (\(record.mode.uppercased()))")
                                    .font(.caption.bold())
                                Text("App X: \(record.sourceBundleID) → App Y: \(record.targetBundleID) • Blocked keys: \(record.blockedKeyCount) • Lock: \(record.lockDurationMs) ms")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("SHA-256: \(String(record.entryHash.prefix(16)))…")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Divider()
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    private func appendSearchOperator(_ token: String) {
        let trimmed = auditSearchQuery.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            auditSearchQuery = token
        } else {
            auditSearchQuery = "\(trimmed) \(token)"
        }
    }

    private func exportSignedAudit(format: String, records: [AuditRecord]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "plovren-signed-audit.\(format)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else {
            return
        }

        do {
            let signedExport = (format == "csv")
                ? try monitor.exportSignedAuditCSV(filteredRecords: records)
                : try monitor.exportSignedAuditJSON(filteredRecords: records)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(signedExport)
            try data.write(to: destination, options: .atomic)
            auditExportNotice = "Exported Ed25519-signed \(format.uppercased()) envelope (\(signedExport.recordCount) records, signature verified: \(signedExport.verifySignature()))."
        } catch {
            auditExportNotice = "Export failed: \(error.localizedDescription)"
        }
    }

    private var lockDurationCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Keyboard Block Duration (Seconds)")
                    .font(.headline)
                Text("Default is 30 seconds (valid range: 1–120 seconds). This setting will govern the countdown timer and keyboard block.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    TextField("30", text: $durationInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                        .accessibilityLabel("Keyboard block duration in seconds")

                    Button("Save Duration") {
                        saveDuration()
                    }
                    .buttonStyle(PlovrenButtonStyle())

                    Button("Reset to 30s") {
                        durationInput = "30"
                        saveDuration()
                    }
                    .buttonStyle(PlovrenButtonStyle())
                }

                if let error = durationValidationError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let saved = durationSavedNotice {
                    Text(saved)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(6)
        }
    }

    private var securityBoundaryCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                Text("Zero-PII & macOS Security Boundary")
                    .font(.headline)
                Text("Plovren runs 100% locally with zero network dependency, zero telemetry, and zero keystroke content capture. Note: macOS Secure Event Input prompts (SIP/TCC/Keychain SecurityAgent) cannot be intercepted by user-space apps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }

    private var statusBadgeColor: Color {
        switch monitor.status {
        case .permissionRequired:
            return .orange
        case .idle:
            return .secondary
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
