import AppKit
import PlovrenCore
import PlovrenMacOS
import SwiftUI

final class PlovrenAppDelegate: NSObject, NSApplicationDelegate {
    var onReopenMainWindow: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        applyBundleAppIcon()
        // Sort top-level menu bar headers alphabetically after SwiftUI builds or refreshes the menu bar.
        NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                Self.sortMenuBarHeadersAlphabetically()
            }
        }
        DispatchQueue.main.async {
            Self.sortMenuBarHeadersAlphabetically()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            Self.sortMenuBarHeadersAlphabetically()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Self.sortMenuBarHeadersAlphabetically()
    }

    /// Ensures closing the main window via red X / Cmd+W cleanly reopens from the Dock ("Invisible Window" check).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            onReopenMainWindow?()
        }
        return true
    }

    @MainActor
    private func applyBundleAppIcon() {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
    }

    /// Sorts all menu bar header buttons alphabetically after the OS-mandatory Application menu (index 0).
    /// Example order: Plovren | Edit | File | Help | Settings | View | Window
    @MainActor
    static func sortMenuBarHeadersAlphabetically() {
        guard let mainMenu = NSApp.mainMenu, mainMenu.items.count > 2 else {
            return
        }
        let appMenuItem = mainMenu.items[0]
        let remaining = Array(mainMenu.items.dropFirst())
        let sorted = remaining.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        let alreadySorted = zip(remaining, sorted).allSatisfy { $0 === $1 }
        guard !alreadySorted else { return }

        mainMenu.removeAllItems()
        mainMenu.addItem(appMenuItem)
        for item in sorted {
            mainMenu.addItem(item)
        }
    }
}

@main
struct PlovrenMainApp: App {
    @NSApplicationDelegateAdaptor(PlovrenAppDelegate.self) private var appDelegate
    @StateObject private var monitor = AccessibilityTextMonitor()
    @StateObject private var appState = PlovrenAppState()
    @State private var hudController = LockoutHUDController()
    @State private var v1BannerController = V1BannerController()
    @State private var helpWindowController = HelpDocumentWindowController()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Plovren", id: "main-dashboard") {
            DashboardView(monitor: monitor, appState: appState)
                .preferredColorScheme(appState.preferredSwiftUIColorScheme)
                .onAppear {
                    appState.applyAppearance()
                    monitor.lockDurationSeconds = appState.configuration.lockDurationSeconds
                    hudController.bind(to: monitor, appState: appState)
                    v1BannerController.bind(to: monitor, appState: appState)
                    appDelegate.onReopenMainWindow = {
                        openWindow(id: "main-dashboard")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    PlovrenAppDelegate.sortMenuBarHeadersAlphabetically()
                }
                .onChange(of: appState.appearanceMode) { _, _ in
                    helpWindowController.updateAppearance(appState.nsAppearance)
                }
        }
        .commands {
            // macOS About placement: under the Plovren app menu (not under Help)
            CommandGroup(replacing: .appInfo) {
                Button("About Plovren") {
                    helpWindowController.show(topic: .aboutPlovren, appState: appState)
                }
            }

            // Single Settings menu with Switch Light/Dark modes including Auto mode
            CommandMenu("Settings") {
                Menu("Switch Light/Dark modes") {
                    Button(appState.appearanceMode == .auto ? "✓ Auto mode" : "Auto mode") {
                        appState.appearanceMode = .auto
                    }
                    Button(appState.appearanceMode == .light ? "✓ Light mode" : "Light mode") {
                        appState.appearanceMode = .light
                    }
                    Button(appState.appearanceMode == .dark ? "✓ Dark mode" : "Dark mode") {
                        appState.appearanceMode = .dark
                    }
                }
            }

            // Standardised Help menu (macOS pins Search at top; items below sorted alphabetically;
            // no About, no Insert Search Operator, no Search Operator & Command Reference;
            // clicking any item opens ONLY its dedicated Help window—never a new main Plovren window)
            CommandGroup(replacing: .help) {
                Button("Features and Usage guide") {
                    helpWindowController.show(topic: .featuresAndUsage, appState: appState)
                }
                Button("Legal & Licenses") {
                    helpWindowController.show(topic: .legalAndLicenses, appState: appState)
                }
                Button("Privacy & Security") {
                    helpWindowController.show(topic: .privacyAndSecurity, appState: appState)
                }
                Button("Report a Concern") {
                    helpWindowController.show(topic: .reportAConcern, appState: appState)
                }
                Button("Third Party Notices & Consent") {
                    helpWindowController.show(topic: .thirdPartyNotices, appState: appState)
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
                }

                Text("Auto-Minimise & Block: \(monitor.isProtectionArmed ? "Armed" : "Paused")")
                    .font(.caption)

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

                Menu("Switch Light/Dark modes") {
                    Button(appState.appearanceMode == .auto ? "✓ Auto mode" : "Auto mode") {
                        appState.appearanceMode = .auto
                    }
                    Button(appState.appearanceMode == .light ? "✓ Light mode" : "Light mode") {
                        appState.appearanceMode = .light
                    }
                    Button(appState.appearanceMode == .dark ? "✓ Dark mode" : "Dark mode") {
                        appState.appearanceMode = .dark
                    }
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
}
