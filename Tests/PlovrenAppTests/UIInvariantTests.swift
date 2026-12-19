import AppKit
import XCTest
@testable import PlovrenApp
@testable import PlovrenCore

/// Regression tests for the mandatory UI and macOS menu bar invariants.
@MainActor
final class UIInvariantTests: XCTestCase {
    override func tearDown() async throws {
        // Leave no settings behind in the test host's preferences domain.
        for key in ["plovren.appearanceMode", "plovren.lockDurationSeconds", "plovren.perAppOverrides"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        try await super.tearDown()
    }

    private func built(target: AnyObject? = nil) -> PlovrenMainMenu {
        PlovrenMainMenuBuilder.build(target: target, appearanceMenuDelegate: nil)
    }

    private func titles(_ menu: NSMenu?) -> [String] {
        (menu?.items ?? []).filter { !$0.isSeparatorItem }.map(\.title)
    }

    // MARK: - Menu bar

    func testMenuBarHeadersAreAlphabeticalAfterPlovren() {
        let headers = built().mainMenu.items.map(\.title)
        XCTAssertEqual(headers, ["Plovren", "Edit", "File", "Help", "Settings", "View", "Window"])
        XCTAssertEqual(Array(headers.dropFirst()), headers.dropFirst().sorted())
        XCTAssertTrue(built().mainMenu.items.allSatisfy { $0.submenu != nil })
    }

    func testSettingsContainsOnlyTheAppearanceSubmenuInOrder() throws {
        let settings = try XCTUnwrap(built().mainMenu.item(withTitle: "Settings")?.submenu)
        XCTAssertEqual(titles(settings), ["Switch Light/Dark modes"])
        let submenu = try XCTUnwrap(settings.items.first?.submenu)
        XCTAssertEqual(titles(submenu), ["Auto mode", "Light mode", "Dark mode"])
    }

    func testAppearanceItemsAreWiredToTheirOwnActions() {
        let menu = built()
        XCTAssertEqual(menu.autoModeItem.action, #selector(PlovrenAppDelegate.selectAutoMode(_:)))
        XCTAssertEqual(menu.lightModeItem.action, #selector(PlovrenAppDelegate.selectLightMode(_:)))
        XCTAssertEqual(menu.darkModeItem.action, #selector(PlovrenAppDelegate.selectDarkMode(_:)))
    }

    func testHelpItemsAreAlphabeticalAndNeverOpenTheDashboard() throws {
        let menu = built()
        let helpTitles = titles(menu.helpMenu)
        XCTAssertEqual(helpTitles, [
            "Features and Usage guide", "Legal & Licenses", "Privacy & Security",
            "Report a Concern", "Third Party Notices & Consent"
        ])
        XCTAssertEqual(helpTitles, helpTitles.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
        XCTAssertFalse(helpTitles.contains { $0.contains("About") }, "About belongs to the application menu")

        let actions = try menu.helpMenu.items.map { try XCTUnwrap($0.action) }
        XCTAssertEqual(Set(actions).count, actions.count, "Each Help item has its own dedicated action")
        XCTAssertFalse(actions.contains(#selector(PlovrenAppDelegate.openDashboard(_:))))
        XCTAssertTrue(menu.mainMenu.item(withTitle: "Help")?.submenu === menu.helpMenu)
    }

    func testAboutLivesInTheApplicationMenu() throws {
        let appMenu = try XCTUnwrap(built().mainMenu.items.first?.submenu)
        XCTAssertEqual(appMenu.items.first?.title, "About Plovren")
        XCTAssertEqual(appMenu.items.first?.action, #selector(PlovrenAppDelegate.showAboutPlovren(_:)))
        XCTAssertEqual(titles(appMenu).last, "Quit Plovren")
    }

    func testEveryTargetedMenuActionIsImplementedByTheDelegate() {
        let delegate = PlovrenAppDelegate()
        let menu = built(target: delegate)

        func check(_ items: [NSMenuItem]) {
            for item in items {
                if let submenu = item.submenu {
                    check(submenu.items)
                }
                if item.target === delegate, let action = item.action {
                    XCTAssertTrue(delegate.responds(to: action), "\(item.title) -> \(action)")
                }
            }
        }
        check(menu.mainMenu.items)
        XCTAssertTrue(menu.helpMenu.items.allSatisfy { $0.target === delegate })
    }

    // MARK: - Help window isolation

    func testHelpTopicsReuseOneDedicatedWindow() {
        let controller = HelpDocumentWindowController()
        let appState = PlovrenAppState()
        XCTAssertNil(controller.windowIfLoaded)

        let first = controller.prepareWindow(topic: .featuresAndUsage, appState: appState)
        XCTAssertEqual(first.title, "Features and Usage guide")
        let second = controller.prepareWindow(topic: .privacyAndSecurity, appState: appState)
        XCTAssertTrue(first === second, "All Help topics share a single Help window")
        XCTAssertEqual(second.title, "Privacy & Security")
        XCTAssertFalse(second.isVisible, "Preparing the window does not bring it on screen")
    }

    func testPreparingHelpNeverCreatesTheDashboardWindow() {
        let delegate = PlovrenAppDelegate()
        XCTAssertNil(delegate.dashboardWindowIfLoaded)
        XCTAssertNil(delegate.helpWindowIfLoaded)

        for topic in [HelpDocumentTopic.featuresAndUsage, .legalAndLicenses, .privacyAndSecurity,
                      .reportAConcern, .thirdPartyNotices, .aboutPlovren] {
            let helpWindow = delegate.prepareHelpWindow(topic)
            XCTAssertTrue(helpWindow === delegate.helpWindowIfLoaded)
            XCTAssertEqual(helpWindow.title, topic.rawValue)
        }
        XCTAssertNil(delegate.dashboardWindowIfLoaded, "Help must never spawn a main Plovren window")
    }

    func testDockReopenRestoresDashboardEvenWhenHelpWindowIsVisible() {
        let delegate = PlovrenAppDelegate()
        _ = delegate.prepareHelpWindow(.aboutPlovren)
        XCTAssertNil(delegate.dashboardWindowIfLoaded)

        // Simulates clicking the Dock icon while Help is visible (`hasVisibleWindows: true`)
        let handled = delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: true)
        XCTAssertTrue(handled)
        XCTAssertNotNil(delegate.dashboardWindowIfLoaded)
        XCTAssertEqual(delegate.dashboardWindowIfLoaded?.isVisible, true)
        delegate.dashboardWindowIfLoaded?.orderOut(nil)
    }

    // MARK: - Pure monochrome palette

    func testPaletteIsPureBlackAndWhite() {
        XCTAssertEqual(PlovrenTheme.backgroundComponents(isDark: false), .pureWhite)
        XCTAssertEqual(PlovrenTheme.foregroundComponents(isDark: false), .pureBlack)
        XCTAssertEqual(PlovrenTheme.backgroundComponents(isDark: true), .pureBlack)
        XCTAssertEqual(PlovrenTheme.foregroundComponents(isDark: true), .pureWhite)

        XCTAssertEqual(PlovrenTheme.Components.pureBlack, .init(red: 0, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual(PlovrenTheme.Components.pureWhite, .init(red: 1, green: 1, blue: 1, alpha: 1))
    }

    private func resolved(_ color: NSColor, appearance name: NSAppearance.Name) throws -> [CGFloat] {
        let appearance = try XCTUnwrap(NSAppearance(named: name))
        var components: [CGFloat] = []
        appearance.performAsCurrentDrawingAppearance {
            if let srgb = color.usingColorSpace(.sRGB) {
                components = [srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent]
            }
        }
        return components
    }

    func testWindowBackgroundResolvesToPureColoursInBothAppearances() throws {
        let background = PlovrenTheme.dynamicWindowBackground
        XCTAssertEqual(try resolved(background, appearance: .aqua), [1, 1, 1, 1])
        XCTAssertEqual(try resolved(background, appearance: .darkAqua), [0, 0, 0, 1])
    }

    func testWindowChromeHidesTheGreySystemTitleBar() {
        let window = HelpDocumentWindowController().prepareWindow(topic: .aboutPlovren, appState: PlovrenAppState())
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertFalse(window.title.isEmpty, "The title stays available to assistive technologies")
    }

    // MARK: - Buttons

    func testButtonShowsTickPrefixWheneverClickedOrActive() {
        XCTAssertEqual(PlovrenButtonStyle.tickPrefix, "✓ ")
        XCTAssertFalse(PlovrenButtonStyle.showsTick(isActive: false, isPressed: false))
        XCTAssertTrue(PlovrenButtonStyle.showsTick(isActive: true, isPressed: false))
        XCTAssertTrue(PlovrenButtonStyle.showsTick(isActive: false, isPressed: true))
        XCTAssertTrue(PlovrenButtonStyle.showsTick(isActive: true, isPressed: true))
    }

    func testButtonStatesAreMonochromeShapesNotOpacity() {
        XCTAssertGreaterThan(PlovrenButtonStyle.cornerRadius, 0)
        XCTAssertTrue(PlovrenButtonStyle.isSolidFill(isEnabled: true, isPressed: false))
        XCTAssertFalse(PlovrenButtonStyle.isSolidFill(isEnabled: true, isPressed: true))
        XCTAssertFalse(PlovrenButtonStyle.isSolidFill(isEnabled: false, isPressed: false))
    }

    // MARK: - Appearance modes

    func testAppearanceModesMapToExplicitAppearances() {
        let appState = PlovrenAppState()
        let original = appState.appearanceMode
        defer { appState.appearanceMode = original }

        appState.appearanceMode = .light
        XCTAssertEqual(appState.nsAppearance?.name, .aqua)
        XCTAssertFalse(appState.isEffectiveDark(colorScheme: .dark))

        appState.appearanceMode = .dark
        XCTAssertEqual(appState.nsAppearance?.name, .darkAqua)
        XCTAssertTrue(appState.isEffectiveDark(colorScheme: .light))

        appState.appearanceMode = .auto
        XCTAssertNil(appState.nsAppearance)
        XCTAssertTrue(appState.isEffectiveDark(colorScheme: .dark))
        XCTAssertFalse(appState.isEffectiveDark(colorScheme: .light))
    }
}
