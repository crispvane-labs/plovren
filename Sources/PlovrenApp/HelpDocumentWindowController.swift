import AppKit
import PlovrenCore
import SwiftUI

/// Dedicated single-instance window controller for Help & About topics.
/// Clicking any nested item under `Help` opens ONLY this Help window—never spawning
/// a new duplicate main Plovren dashboard window.
@MainActor
final class HelpDocumentWindowController {
    private var window: NSWindow?

    /// The Help window, if it has been created.
    var windowIfLoaded: NSWindow? { window }

    /// Creates (once) and configures the single Help window for `topic` without bringing it on screen.
    @discardableResult
    func prepareWindow(topic: HelpDocumentTopic, appState: PlovrenAppState) -> NSWindow {
        let helpWindow: NSWindow
        if let existing = window {
            helpWindow = existing
        } else {
            helpWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: true
            )
            helpWindow.isReleasedWhenClosed = false
            helpWindow.minSize = NSSize(width: 420, height: 280)
            PlovrenTheme.applyMonochromeChrome(to: helpWindow)
            helpWindow.center()
            window = helpWindow
        }

        helpWindow.title = topic.rawValue
        helpWindow.appearance = appState.nsAppearance

        let rootView = HelpDocumentWindowView(
            topic: topic,
            appState: appState,
            onClose: { [weak helpWindow] in
                helpWindow?.close()
            }
        )
        helpWindow.contentView = NSHostingView(rootView: rootView)
        return helpWindow
    }

    /// Opens ONLY the dedicated Help window. It never creates or reveals the main dashboard window.
    func show(topic: HelpDocumentTopic, appState: PlovrenAppState) {
        let helpWindow = prepareWindow(topic: topic, appState: appState)
        helpWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func updateAppearance(_ appearance: NSAppearance?) {
        window?.appearance = appearance
    }
}

private struct HelpDocumentWindowView: View {
    let topic: HelpDocumentTopic
    @ObservedObject var appState: PlovrenAppState
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = appState.isEffectiveDark(colorScheme: colorScheme)
        let bgColor = PlovrenTheme.background(isDark: isDark)
        let fgColor = PlovrenTheme.foreground(isDark: isDark)

        VStack(alignment: .leading, spacing: 14) {
            Text(topic.rawValue)
                .font(.title2.bold())
                .foregroundStyle(fgColor)
                .accessibilityAddTraits(.isHeader)

            ScrollView {
                Text(topic.bodyText)
                    .font(.body)
                    .foregroundStyle(fgColor)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Spacer()
                Button("Close") {
                    onClose()
                }
                .buttonStyle(PlovrenButtonStyle())
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(bgColor.ignoresSafeArea())
        .preferredColorScheme(appState.preferredSwiftUIColorScheme)
    }
}
