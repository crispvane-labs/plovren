import AppKit
import Combine
import PlovrenCore
import PlovrenMacOS
import SwiftUI

/// Non-activating top-right notification banner for V1 Focus-Lock and Anti-DoS Quarantine alerts.
/// Enforces pure monochrome window/text contrast (Light = white bg + black text; Dark = black bg + white text).
@MainActor
final class V1BannerController {
    private var panel: NSPanel?
    private var dismissTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    /// Long enough to read the message; it is also kept in the dashboard afterwards.
    static let autoDismissSeconds: TimeInterval = 10

    func bind(to monitor: AccessibilityTextMonitor, appState: PlovrenAppState) {
        guard cancellables.isEmpty else { return }

        monitor.$activeV1BannerMessage
            .combineLatest(appState.$appearanceMode.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak monitor] message, _ in
                guard let self, let monitor else { return }
                if let message {
                    self.show(
                        message: message,
                        appState: appState,
                        onDismiss: { monitor.dismissV1Banner() }
                    )
                } else {
                    self.hide()
                }
            }
            .store(in: &cancellables)
    }

    private func show(message: String, appState: PlovrenAppState, onDismiss: @escaping @MainActor () -> Void) {
        dismissTimer?.invalidate()

        if panel == nil {
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 350, height: 130),
                styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            newPanel.titleVisibility = .hidden
            newPanel.titlebarAppearsTransparent = true
            newPanel.isFloatingPanel = true
            newPanel.level = .statusBar
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = true
            newPanel.hidesOnDeactivate = false
            panel = newPanel
        }

        guard let panel else { return }
        panel.appearance = appState.nsAppearance
        panel.contentView = NSHostingView(
            rootView: V1BannerContentView(
                message: message,
                appState: appState,
                onDismiss: onDismiss
            )
        )

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(
                NSPoint(
                    x: frame.maxX - panel.frame.width - 16,
                    y: frame.maxY - panel.frame.height - 16
                )
            )
        }

        panel.orderFrontRegardless()

        // Common run-loop modes: the banner must still dismiss while a menu is being tracked.
        // The same information stays available under "Last Intercepted Focus Steal" in the dashboard.
        let timer = Timer(timeInterval: Self.autoDismissSeconds, repeats: false) { _ in
            MainActor.assumeIsolated {
                onDismiss()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        dismissTimer = timer
    }

    private func hide() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        panel?.orderOut(nil)
    }
}

private struct V1BannerContentView: View {
    let message: String
    @ObservedObject var appState: PlovrenAppState
    let onDismiss: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = appState.isEffectiveDark(colorScheme: colorScheme)
        let bgColor = PlovrenTheme.background(isDark: isDark)
        let fgColor = PlovrenTheme.foreground(isDark: isDark)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shield.checkered")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(fgColor)
                    .accessibilityHidden(true)
                Text("Plovren Focus Guard")
                    .font(.headline.bold())
                    .foregroundStyle(fgColor)
                Spacer()
            }

            Text(message)
                .font(.caption)
                .foregroundStyle(fgColor)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Dismiss") {
                    onDismiss()
                }
                .buttonStyle(PlovrenButtonStyle())
            }
        }
        .padding(14)
        .frame(width: 350)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(bgColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(fgColor, lineWidth: 1.5)
        )
        .preferredColorScheme(appState.preferredSwiftUIColorScheme)
    }
}
