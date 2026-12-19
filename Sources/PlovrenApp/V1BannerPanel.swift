import AppKit
import Combine
import PlovrenCore
import PlovrenMacOS
import SwiftUI

/// Non-activating top-right notification banner for V1 Focus-Lock and Anti-DoS Quarantine alerts.
/// Never steals focus from App Y; auto-dismisses after 6 seconds or via mouse click.
@MainActor
final class V1BannerController {
    private var panel: NSPanel?
    private var dismissTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    func bind(to monitor: AccessibilityTextMonitor, appState: PlovrenAppState) {
        guard cancellables.isEmpty else { return }

        monitor.$activeV1BannerMessage
            .combineLatest(appState.$isDarkMode)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak monitor] message, isDarkMode in
                guard let self, let monitor else { return }
                if let message {
                    self.show(
                        message: message,
                        isDarkMode: isDarkMode,
                        onDismiss: { monitor.dismissV1Banner() }
                    )
                } else {
                    self.hide()
                }
            }
            .store(in: &cancellables)
    }

    private func show(message: String, isDarkMode: Bool, onDismiss: @escaping @MainActor () -> Void) {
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
        panel.appearance = NSAppearance(named: isDarkMode ? .darkAqua : .aqua)
        panel.contentView = NSHostingView(
            rootView: V1BannerContentView(
                message: message,
                isDarkMode: isDarkMode,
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

        dismissTimer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: false) { _ in
            Task { @MainActor in
                onDismiss()
            }
        }
    }

    private func hide() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        panel?.orderOut(nil)
    }
}

private struct V1BannerContentView: View {
    let message: String
    let isDarkMode: Bool
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shield.checkered")
                    .font(.system(size: 20, weight: .semibold))
                Text("Plovren Focus Guard")
                    .font(.headline.bold())
                Spacer()
            }

            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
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
                .fill(isDarkMode ? Color(nsColor: .windowBackgroundColor) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.45), lineWidth: 1)
        )
        .preferredColorScheme(isDarkMode ? .dark : .light)
    }
}
