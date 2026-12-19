import AppKit
import PlovrenCore
import SwiftUI

/// Dedicated single-instance window controller for Help & About topics.
/// Clicking any nested item under `Help` opens ONLY this Help window—never spawning
/// a new duplicate main Plovren dashboard window.
@MainActor
final class HelpDocumentWindowController {
    private var window: NSWindow?

    func show(topic: HelpDocumentTopic, appState: PlovrenAppState) {
        if window == nil {
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            newWindow.isReleasedWhenClosed = false
            newWindow.minSize = NSSize(width: 420, height: 280)
            newWindow.center()
            window = newWindow
        }

        guard let window else { return }
        window.title = topic.rawValue
        window.appearance = appState.nsAppearance

        let rootView = HelpDocumentWindowView(
            topic: topic,
            appState: appState,
            onClose: { [weak window] in
                window?.close()
            }
        )
        window.contentView = NSHostingView(rootView: rootView)
        window.makeKeyAndOrderFront(nil)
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
        let bgColor = isDark ? Color.black : Color.white
        let fgColor = isDark ? Color.white : Color.black

        VStack(alignment: .leading, spacing: 14) {
            Text(topic.rawValue)
                .font(.title2.bold())
                .foregroundStyle(fgColor)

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
