import AppKit

/// The native AppKit main menu plus the items the app delegate keeps in sync.
@MainActor
struct PlovrenMainMenu {
    let mainMenu: NSMenu
    let helpMenu: NSMenu
    let windowMenu: NSMenu
    let autoModeItem: NSMenuItem
    let lightModeItem: NSMenuItem
    let darkModeItem: NSMenuItem
}

/// Builds the deterministic menu bar: `Plovren | Edit | File | Help | Settings | View | Window`.
///
/// Kept free of `NSApp` so the ordering, the Settings submenu, and the Help wiring can be
/// regression-tested without launching the application.
@MainActor
enum PlovrenMainMenuBuilder {
    static let applicationMenuTitle = "Plovren"
    static let appearanceSubmenuTitle = "Switch Light/Dark modes"
    static let appearanceItemTitles = ["Auto mode", "Light mode", "Dark mode"]

    /// Help topics and the dedicated action each one triggers. Every action opens only the Help window.
    static var helpItems: [(title: String, action: Selector)] {
        [
            (HelpDocumentTopic.featuresAndUsage.rawValue, #selector(PlovrenAppDelegate.showFeaturesAndUsage(_:))),
            (HelpDocumentTopic.legalAndLicenses.rawValue, #selector(PlovrenAppDelegate.showLegalAndLicenses(_:))),
            (HelpDocumentTopic.privacyAndSecurity.rawValue, #selector(PlovrenAppDelegate.showPrivacyAndSecurity(_:))),
            (HelpDocumentTopic.reportAConcern.rawValue, #selector(PlovrenAppDelegate.showReportAConcern(_:))),
            (HelpDocumentTopic.thirdPartyNotices.rawValue, #selector(PlovrenAppDelegate.showThirdPartyNotices(_:)))
        ].sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func build(target: AnyObject?, appearanceMenuDelegate: NSMenuDelegate?) -> PlovrenMainMenu {
        let mainMenu = NSMenu()

        // 0. Plovren (OS-mandatory Application menu)
        let appHeader = NSMenuItem(title: applicationMenuTitle, action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: applicationMenuTitle)
        let aboutItem = NSMenuItem(
            title: HelpDocumentTopic.aboutPlovren.rawValue,
            action: #selector(PlovrenAppDelegate.showAboutPlovren(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = target
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())

        appMenu.addItem(NSMenuItem(title: "Hide Plovren", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthersItem = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)
        appMenu.addItem(NSMenuItem(title: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Plovren", action: #selector(PlovrenAppDelegate.quitApp(_:)), keyEquivalent: "q")
        quitItem.target = target
        appMenu.addItem(quitItem)
        appHeader.submenu = appMenu

        // Edit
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

        // File
        let fileHeader = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        let fileMenu = NSMenu(title: "File")
        let openDashItem = NSMenuItem(
            title: "Open Plovren Dashboard",
            action: #selector(PlovrenAppDelegate.openDashboard(_:)),
            keyEquivalent: "o"
        )
        openDashItem.target = target
        fileMenu.addItem(openDashItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileHeader.submenu = fileMenu

        // Help (macOS pins its native Search field at the top; items sorted alphabetically; no About)
        let helpHeader = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        let helpMenu = NSMenu(title: "Help")
        for (title, selector) in helpItems {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = target
            helpMenu.addItem(item)
        }
        helpHeader.submenu = helpMenu

        // Settings -> Switch Light/Dark modes -> Auto mode / Light mode / Dark mode
        let settingsHeader = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        let settingsMenu = NSMenu(title: "Settings")
        let switchModesParent = NSMenuItem(title: appearanceSubmenuTitle, action: nil, keyEquivalent: "")
        let switchModesSubmenu = NSMenu(title: appearanceSubmenuTitle)
        switchModesSubmenu.delegate = appearanceMenuDelegate

        let autoItem = NSMenuItem(title: appearanceItemTitles[0], action: #selector(PlovrenAppDelegate.selectAutoMode(_:)), keyEquivalent: "")
        autoItem.target = target
        let lightItem = NSMenuItem(title: appearanceItemTitles[1], action: #selector(PlovrenAppDelegate.selectLightMode(_:)), keyEquivalent: "")
        lightItem.target = target
        let darkItem = NSMenuItem(title: appearanceItemTitles[2], action: #selector(PlovrenAppDelegate.selectDarkMode(_:)), keyEquivalent: "")
        darkItem.target = target

        switchModesSubmenu.addItem(autoItem)
        switchModesSubmenu.addItem(lightItem)
        switchModesSubmenu.addItem(darkItem)
        switchModesParent.submenu = switchModesSubmenu
        settingsMenu.addItem(switchModesParent)
        settingsHeader.submenu = settingsMenu

        // View
        let viewHeader = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        let viewMenu = NSMenu(title: "View")
        let refreshItem = NSMenuItem(
            title: "Refresh Shield Status",
            action: #selector(PlovrenAppDelegate.refreshShieldStatus(_:)),
            keyEquivalent: "r"
        )
        refreshItem.target = target
        viewMenu.addItem(refreshItem)
        viewMenu.addItem(.separator())
        let fullScreenItem = NSMenuItem(title: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreenItem.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreenItem)
        viewHeader.submenu = viewMenu

        // Window
        let windowHeader = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowHeader.submenu = windowMenu

        // Application menu first, then every remaining header sorted strictly alphabetically.
        mainMenu.addItem(appHeader)
        let alphabeticalHeaders = [editHeader, fileHeader, helpHeader, settingsHeader, viewHeader, windowHeader].sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        for header in alphabeticalHeaders {
            mainMenu.addItem(header)
        }

        return PlovrenMainMenu(
            mainMenu: mainMenu,
            helpMenu: helpMenu,
            windowMenu: windowMenu,
            autoModeItem: autoItem,
            lightModeItem: lightItem,
            darkModeItem: darkItem
        )
    }
}
