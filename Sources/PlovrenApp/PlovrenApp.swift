import AppKit
import PlovrenCore
import PlovrenMacOS
import SwiftUI

final class PlovrenAppDelegate: NSObject, NSApplicationDelegate {
    var onReopenMainWindow: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    /// Ensures closing the main window via red X / Cmd+W cleanly reopens from the Dock ("Invisible Window" check).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            onReopenMainWindow?()
        }
        return true
    }
}

@main
struct PlovrenMainApp: App {
    @NSApplicationDelegateAdaptor(PlovrenAppDelegate.self) private var appDelegate
    @StateObject private var monitor = AccessibilityTextMonitor()
    @StateObject private var appState = PlovrenAppState()
    @State private var hudController = LockoutHUDController()
    @State private var v1BannerController = V1BannerController()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("Plovren", id: "main-dashboard") {
            DashboardView(monitor: monitor, appState: appState)
                .preferredColorScheme(appState.isDarkMode ? .dark : .light)
                .onAppear {
                    appState.applyAppearance()
                    monitor.lockDurationSeconds = appState.configuration.lockDurationSeconds
                    hudController.bind(to: monitor, appState: appState)
                    v1BannerController.bind(to: monitor, appState: appState)
                    appDelegate.onReopenMainWindow = {
                        openWindow(id: "main-dashboard")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
        }
        .commands {
            // macOS About placement: under the Plovren app menu (not under Help)
            CommandGroup(replacing: .appInfo) {
                Button("About Plovren") {
                    openMainDashboardAndShow(.aboutPlovren)
                }
            }

            // Single Settings menu on the same menu bar row as Help, with Switch Light/Dark modes nested under Settings
            CommandMenu("Settings") {
                Button("Switch Light/Dark modes") {
                    appState.toggleAppearance()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            }

            // Standardised Help menu (macOS pins Search Help at top; items below sorted alphabetically; no About)
            CommandGroup(replacing: .help) {
                Button("Features and Usage guide") {
                    openMainDashboardAndShow(.featuresAndUsage)
                }
                Button("Insert Search Operator") {
                    openMainDashboardAndShow(.insertSearchOperator)
                }
                Button("Legal & Licenses") {
                    openMainDashboardAndShow(.legalAndLicenses)
                }
                Button("Privacy & Security") {
                    openMainDashboardAndShow(.privacyAndSecurity)
                }
                Button("Report a Concern") {
                    openMainDashboardAndShow(.reportAConcern)
                }
                Button("Search Operator & Command Reference") {
                    openMainDashboardAndShow(.searchOperatorReference)
                }
                Button("Third Party Notices & Consent") {
                    openMainDashboardAndShow(.thirdPartyNotices)
                }
            }
        }

        MenuBarExtra {
            VStack(alignment: .leading, spacing: 8) {
                if let countdownLabel = monitor.keyboardLockState.menuBarCountdownLabel {
                    Text("Plovren: \(countdownLabel)")
                        .font(.headline)
                    Button("Unlock Keyboard Now") {
                        monitor.unlockKeyboardNow()
                    }
                    Divider()
                } else {
                    Text("Plovren: \(monitor.status.menuBarTitle)")
                        .font(.headline)
                }

                if case let .textboxActive(appBundleID, role) = monitor.status {
                    Text("\(appBundleID) (\(role))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text("Auto-Minimise & Block: \(monitor.isProtectionArmed ? "Armed" : "Paused")")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                Button(monitor.isProtectionArmed ? "Pause Protection" : "Arm Protection") {
                    monitor.isProtectionArmed.toggle()
                }

                Button("Open Plovren Dashboard") {
                    openWindow(id: "main-dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                }

                if !monitor.hasAccessibilityPermission {
                    Button("Open Accessibility Settings") {
                        monitor.openAccessibilitySettings()
                    }
                }

                Button("Switch Light/Dark modes") {
                    appState.toggleAppearance()
                }

                Divider()

                Button("Quit Plovren") {
                    monitor.unlockKeyboardNow()
                    NSApp.terminate(nil)
                }
            }
            .padding(8)
        } label: {
            HStack(spacing: 4) {
                if let countdownLabel = monitor.keyboardLockState.menuBarCountdownLabel {
                    Image(systemName: "lock.shield.fill")
                    Text(countdownLabel)
                } else {
                    Image(systemName: monitor.status.menuBarSymbolName)
                    Text(monitor.status.menuBarTitle)
                }
            }
        }
        .menuBarExtraStyle(.menu)
    }

    private func openMainDashboardAndShow(_ topic: HelpDocumentTopic) {
        openWindow(id: "main-dashboard")
        NSApp.activate(ignoringOtherApps: true)
        appState.activeHelpTopic = topic
    }
}
