import AppKit
import Combine
import PlovrenCore
import PlovrenMacOS
import SwiftUI

private struct DashboardRootContainer: View {
    @ObservedObject var monitor: AccessibilityTextMonitor
    @ObservedObject var appState: PlovrenAppState

    var body: some View {
        DashboardView(monitor: monitor, appState: appState)
            .preferredColorScheme(appState.preferredSwiftUIColorScheme)
    }
}

@MainActor
final class PlovrenAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = AccessibilityTextMonitor()
    private let appState = PlovrenAppState()
    private let hudController = LockoutHUDController()
    private let v1BannerController = V1BannerController()
    private let helpWindowController = HelpDocumentWindowController()

    private var mainWindow: NSWindow?

    /// The dashboard window, if it has been created (used by regression tests).
    var dashboardWindowIfLoaded: NSWindow? { mainWindow }

    /// The Help window, if it has been created (used by regression tests).
    var helpWindowIfLoaded: NSWindow? { helpWindowController.windowIfLoaded }
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?

    // Appearance menu items (top menu bar + status bar menu) kept in sync
    private var topAutoModeItem: NSMenuItem?
    private var topLightModeItem: NSMenuItem?
    private var topDarkModeItem: NSMenuItem?

    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        applyBundleAppIcon()
        buildMainMenu()
        setupStatusBarItem()
        createAndShowMainDashboardWindow()

        monitor.lockDurationSeconds = appState.configuration.lockDurationSeconds
        hudController.bind(to: monitor, appState: appState)
        v1BannerController.bind(to: monitor, appState: appState)
        monitor.startMonitoring()

        bindLiveState()
        syncAppearanceAcrossWindowsAndMenus()
    }

    /// Ensures closing the main window via red X / Cmd+W cleanly reopens from the Dock ("Invisible Window" check),
    /// even when the dedicated Help window is currently visible (`hasVisibleWindows == true`).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !(mainWindow?.isVisible ?? false) {
            openDashboard(nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // stopMonitoring() force-releases the keyboard event tap synchronously.
        monitor.stopMonitoring()
    }

    // MARK: - App Icon

    private func applyBundleAppIcon() {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
    }

    // MARK: - Single-Instance Main Dashboard Window

    private func createAndShowMainDashboardWindow() {
        if mainWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 640),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Plovren"
            window.minSize = NSSize(width: 540, height: 480)
            window.isReleasedWhenClosed = false
            window.appearance = appState.nsAppearance
            PlovrenTheme.applyMonochromeChrome(to: window)
            window.contentView = NSHostingView(
                rootView: DashboardRootContainer(monitor: monitor, appState: appState)
            )
            window.center()
            mainWindow = window
        }

        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Deterministic Alphabetical Native AppKit Menu Bar
    // Order: Plovren | Edit | File | Help | Settings | View | Window

    private func buildMainMenu() {
        let built = PlovrenMainMenuBuilder.build(target: self, appearanceMenuDelegate: self)
        topAutoModeItem = built.autoModeItem
        topLightModeItem = built.lightModeItem
        topDarkModeItem = built.darkModeItem

        NSApp.mainMenu = built.mainMenu
        NSApp.helpMenu = built.helpMenu
        NSApp.windowsMenu = built.windowMenu
    }

    // MARK: - Right-Side macOS Menu Bar Status Item

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu(title: "Plovren Status")
        menu.delegate = self
        item.menu = menu
        statusItem = item
        statusMenu = menu
        updateStatusBarButtonAppearance()
        rebuildStatusMenuItems()
    }

    private func updateStatusBarButtonAppearance() {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        let labelText: String

        if let countdownLabel = monitor.keyboardLockState.menuBarCountdownLabel {
            symbolName = "lock.shield.fill"
            labelText = " \(countdownLabel)"
        } else {
            symbolName = monitor.status.menuBarSymbolName
            labelText = " \(monitor.status.menuBarTitle)"
        }

        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Plovren") {
            img.isTemplate = true
            button.image = img
            button.imagePosition = .imageLeading
        }
        button.title = labelText
    }

    private func rebuildStatusMenuItems() {
        guard let menu = statusMenu else { return }
        menu.removeAllItems()

        if let countdownLabel = monitor.keyboardLockState.menuBarCountdownLabel {
            let statusHeader = NSMenuItem(title: "Plovren: \(countdownLabel)", action: nil, keyEquivalent: "")
            statusHeader.isEnabled = false
            menu.addItem(statusHeader)

            let unlockItem = NSMenuItem(title: "Unlock Keyboard Now", action: #selector(unlockKeyboard(_:)), keyEquivalent: "")
            unlockItem.target = self
            menu.addItem(unlockItem)
            menu.addItem(.separator())
        } else {
            let statusHeader = NSMenuItem(title: "Plovren: \(monitor.status.menuBarTitle)", action: nil, keyEquivalent: "")
            statusHeader.isEnabled = false
            menu.addItem(statusHeader)
        }

        if case let .textboxActive(appBundleID, role) = monitor.status {
            let safeBundleID = PolicyEngine.displaySafeBundleID(appBundleID)
            let safeRole = EditableRoleClassifier.sanitizedRoleToken(role)
            let detailItem = NSMenuItem(title: "\(safeBundleID) (\(safeRole))", action: nil, keyEquivalent: "")
            detailItem.isEnabled = false
            menu.addItem(detailItem)
        }

        let armedLabel = monitor.isProtectionArmed ? "Pause Protection" : "Arm Protection"
        let toggleArmedItem = NSMenuItem(title: armedLabel, action: #selector(toggleProtectionArmed(_:)), keyEquivalent: "")
        toggleArmedItem.target = self
        toggleArmedItem.state = monitor.isProtectionArmed ? .on : .off
        menu.addItem(toggleArmedItem)

        let openDashItem = NSMenuItem(title: "Open Plovren Dashboard", action: #selector(openDashboard(_:)), keyEquivalent: "")
        openDashItem.target = self
        menu.addItem(openDashItem)

        if !monitor.hasAccessibilityPermission {
            let openAccessItem = NSMenuItem(title: "Open Accessibility Settings", action: #selector(openAccessibilitySettings(_:)), keyEquivalent: "")
            openAccessItem.target = self
            menu.addItem(openAccessItem)
        }

        let appearanceParent = NSMenuItem(title: "Switch Light/Dark modes", action: nil, keyEquivalent: "")
        let appearanceSub = NSMenu(title: "Switch Light/Dark modes")

        let autoItem = NSMenuItem(title: "Auto mode", action: #selector(selectAutoMode(_:)), keyEquivalent: "")
        autoItem.target = self
        autoItem.state = (appState.appearanceMode == .auto) ? .on : .off

        let lightItem = NSMenuItem(title: "Light mode", action: #selector(selectLightMode(_:)), keyEquivalent: "")
        lightItem.target = self
        lightItem.state = (appState.appearanceMode == .light) ? .on : .off

        let darkItem = NSMenuItem(title: "Dark mode", action: #selector(selectDarkMode(_:)), keyEquivalent: "")
        darkItem.target = self
        darkItem.state = (appState.appearanceMode == .dark) ? .on : .off

        appearanceSub.addItem(autoItem)
        appearanceSub.addItem(lightItem)
        appearanceSub.addItem(darkItem)
        appearanceParent.submenu = appearanceSub
        menu.addItem(appearanceParent)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Plovren", action: #selector(quitApp(_:)), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === statusMenu {
            rebuildStatusMenuItems()
        } else {
            updateTopAppearanceCheckmarks()
        }
    }

    // MARK: - Live State Subscriptions

    private func bindLiveState() {
        monitor.$status
            .combineLatest(monitor.$keyboardLockState, monitor.$isProtectionArmed, monitor.$hasAccessibilityPermission)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _, _, _ in
                self?.updateStatusBarButtonAppearance()
            }
            .store(in: &cancellables)

        appState.$appearanceMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncAppearanceAcrossWindowsAndMenus()
            }
            .store(in: &cancellables)
    }

    private func syncAppearanceAcrossWindowsAndMenus() {
        appState.applyAppearance()
        mainWindow?.appearance = appState.nsAppearance
        helpWindowController.updateAppearance(appState.nsAppearance)
        updateTopAppearanceCheckmarks()
    }

    private func updateTopAppearanceCheckmarks() {
        topAutoModeItem?.state = (appState.appearanceMode == .auto) ? .on : .off
        topLightModeItem?.state = (appState.appearanceMode == .light) ? .on : .off
        topDarkModeItem?.state = (appState.appearanceMode == .dark) ? .on : .off
    }

    // MARK: - Menu Bar Actions

    @objc func openDashboard(_ sender: Any?) {
        createAndShowMainDashboardWindow()
    }

    @objc func refreshShieldStatus(_ sender: Any?) {
        monitor.refreshPermissionAndState()
    }

    @objc func unlockKeyboard(_ sender: Any?) {
        monitor.unlockKeyboardNow()
    }

    @objc func toggleProtectionArmed(_ sender: Any?) {
        monitor.isProtectionArmed.toggle()
    }

    @objc func openAccessibilitySettings(_ sender: Any?) {
        monitor.openAccessibilitySettings()
    }

    @objc func selectAutoMode(_ sender: Any?) {
        appState.appearanceMode = .auto
    }

    @objc func selectLightMode(_ sender: Any?) {
        appState.appearanceMode = .light
    }

    @objc func selectDarkMode(_ sender: Any?) {
        appState.appearanceMode = .dark
    }

    /// Configures the dedicated Help window for `topic` without showing it. Help never touches the
    /// dashboard window.
    @discardableResult
    func prepareHelpWindow(_ topic: HelpDocumentTopic) -> NSWindow {
        helpWindowController.prepareWindow(topic: topic, appState: appState)
    }

    @objc func showAboutPlovren(_ sender: Any?) {
        helpWindowController.show(topic: .aboutPlovren, appState: appState)
    }

    @objc func showFeaturesAndUsage(_ sender: Any?) {
        helpWindowController.show(topic: .featuresAndUsage, appState: appState)
    }

    @objc func showLegalAndLicenses(_ sender: Any?) {
        helpWindowController.show(topic: .legalAndLicenses, appState: appState)
    }

    @objc func showPrivacyAndSecurity(_ sender: Any?) {
        helpWindowController.show(topic: .privacyAndSecurity, appState: appState)
    }

    @objc func showReportAConcern(_ sender: Any?) {
        helpWindowController.show(topic: .reportAConcern, appState: appState)
    }

    @objc func showThirdPartyNotices(_ sender: Any?) {
        helpWindowController.show(topic: .thirdPartyNotices, appState: appState)
    }

    @objc func quitApp(_ sender: Any?) {
        monitor.unlockKeyboardNow()
        NSApp.terminate(nil)
    }
}

@main
@MainActor
enum PlovrenEntryPoint {
    private static let sharedDelegate = PlovrenAppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = sharedDelegate
        app.run()
    }
}
