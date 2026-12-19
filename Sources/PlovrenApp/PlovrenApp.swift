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

    /// Ensures closing the main window via red X / Cmd+W cleanly reopens from the Dock ("Invisible Window" check).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !(mainWindow?.isVisible ?? false) && !flag {
            openDashboard(nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.unlockKeyboardNow()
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
        let mainMenu = NSMenu()

        // 0. Plovren (OS-mandatory Application menu)
        let appHeader = NSMenuItem(title: "Plovren", action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: "Plovren")
        let aboutItem = NSMenuItem(title: "About Plovren", action: #selector(showAboutPlovren(_:)), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())

        let hideItem = NSMenuItem(title: "Hide Plovren", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(title: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(showAllItem)
        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Plovren", action: #selector(quitApp(_:)), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appHeader.submenu = appMenu

        // 1. Edit
        let editHeader = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editHeader.submenu = editMenu

        // 2. File
        let fileHeader = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        let fileMenu = NSMenu(title: "File")
        let openDashItem = NSMenuItem(title: "Open Plovren Dashboard", action: #selector(openDashboard(_:)), keyEquivalent: "o")
        openDashItem.target = self
        fileMenu.addItem(openDashItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileHeader.submenu = fileMenu

        // 3. Help (macOS pins native Search at top via NSApp.helpMenu; items sorted alphabetically; no About)
        let helpHeader = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        let helpMenu = NSMenu(title: "Help")
        let helpItems: [(String, Selector)] = [
            ("Features and Usage guide", #selector(showFeaturesAndUsage(_:))),
            ("Legal & Licenses", #selector(showLegalAndLicenses(_:))),
            ("Privacy & Security", #selector(showPrivacyAndSecurity(_:))),
            ("Report a Concern", #selector(showReportAConcern(_:))),
            ("Third Party Notices & Consent", #selector(showThirdPartyNotices(_:)))
        ]
        for (title, selector) in helpItems {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = self
            helpMenu.addItem(item)
        }
        helpHeader.submenu = helpMenu

        // 4. Settings
        let settingsHeader = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        let settingsMenu = NSMenu(title: "Settings")
        let switchModesParent = NSMenuItem(title: "Switch Light/Dark modes", action: nil, keyEquivalent: "")
        let switchModesSubmenu = NSMenu(title: "Switch Light/Dark modes")
        switchModesSubmenu.delegate = self

        let autoItem = NSMenuItem(title: "Auto mode", action: #selector(selectAutoMode(_:)), keyEquivalent: "")
        autoItem.target = self
        let lightItem = NSMenuItem(title: "Light mode", action: #selector(selectLightMode(_:)), keyEquivalent: "")
        lightItem.target = self
        let darkItem = NSMenuItem(title: "Dark mode", action: #selector(selectDarkMode(_:)), keyEquivalent: "")
        darkItem.target = self

        switchModesSubmenu.addItem(autoItem)
        switchModesSubmenu.addItem(lightItem)
        switchModesSubmenu.addItem(darkItem)
        switchModesParent.submenu = switchModesSubmenu
        settingsMenu.addItem(switchModesParent)
        settingsHeader.submenu = settingsMenu

        topAutoModeItem = autoItem
        topLightModeItem = lightItem
        topDarkModeItem = darkItem

        // 5. View
        let viewHeader = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        let viewMenu = NSMenu(title: "View")
        let refreshItem = NSMenuItem(title: "Refresh Shield Status", action: #selector(refreshShieldStatus(_:)), keyEquivalent: "r")
        refreshItem.target = self
        viewMenu.addItem(refreshItem)
        viewMenu.addItem(.separator())
        let fullScreenItem = NSMenuItem(title: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreenItem.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreenItem)
        viewHeader.submenu = viewMenu

        // 6. Window
        let windowHeader = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowHeader.submenu = windowMenu

        // Add Application menu first, then all remaining header menus sorted strictly alphabetically
        mainMenu.addItem(appHeader)
        let alphabeticalHeaders = [editHeader, fileHeader, helpHeader, settingsHeader, viewHeader, windowHeader].sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        for header in alphabeticalHeaders {
            mainMenu.addItem(header)
        }

        NSApp.mainMenu = mainMenu
        NSApp.helpMenu = helpMenu
        NSApp.windowsMenu = windowMenu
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
            let detailItem = NSMenuItem(title: "\(appBundleID) (\(role))", action: nil, keyEquivalent: "")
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

    @objc private func openDashboard(_ sender: Any?) {
        createAndShowMainDashboardWindow()
    }

    @objc private func refreshShieldStatus(_ sender: Any?) {
        monitor.refreshPermissionAndState()
    }

    @objc private func unlockKeyboard(_ sender: Any?) {
        monitor.unlockKeyboardNow()
    }

    @objc private func toggleProtectionArmed(_ sender: Any?) {
        monitor.isProtectionArmed.toggle()
    }

    @objc private func openAccessibilitySettings(_ sender: Any?) {
        monitor.openAccessibilitySettings()
    }

    @objc private func selectAutoMode(_ sender: Any?) {
        appState.appearanceMode = .auto
    }

    @objc private func selectLightMode(_ sender: Any?) {
        appState.appearanceMode = .light
    }

    @objc private func selectDarkMode(_ sender: Any?) {
        appState.appearanceMode = .dark
    }

    @objc private func showAboutPlovren(_ sender: Any?) {
        helpWindowController.show(topic: .aboutPlovren, appState: appState)
    }

    @objc private func showFeaturesAndUsage(_ sender: Any?) {
        helpWindowController.show(topic: .featuresAndUsage, appState: appState)
    }

    @objc private func showLegalAndLicenses(_ sender: Any?) {
        helpWindowController.show(topic: .legalAndLicenses, appState: appState)
    }

    @objc private func showPrivacyAndSecurity(_ sender: Any?) {
        helpWindowController.show(topic: .privacyAndSecurity, appState: appState)
    }

    @objc private func showReportAConcern(_ sender: Any?) {
        helpWindowController.show(topic: .reportAConcern, appState: appState)
    }

    @objc private func showThirdPartyNotices(_ sender: Any?) {
        helpWindowController.show(topic: .thirdPartyNotices, appState: appState)
    }

    @objc private func quitApp(_ sender: Any?) {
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
