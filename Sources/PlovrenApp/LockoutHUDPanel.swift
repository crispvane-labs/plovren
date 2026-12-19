import AppKit
import Combine
import PlovrenCore
import PlovrenMacOS
import SwiftUI

/// Non-activating floating top-right Countdown HUD displayed during an active keyboard lock.
/// Enforces pure monochrome window/text contrast (Light = white bg + black text; Dark = black bg + white text).
@MainActor
final class LockoutHUDController {
    private var panel: NSPanel?
    private var lastAppliedAppearanceMode: AppAppearanceMode?
    private var cancellables = Set<AnyCancellable>()

    func bind(to monitor: AccessibilityTextMonitor, appState: PlovrenAppState) {
        guard cancellables.isEmpty else { return }

        monitor.$keyboardLockState
            .map(\.isLocked)
            .removeDuplicates()
            .combineLatest(appState.$appearanceMode.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak monitor] isLocked, _ in
                guard let self, let monitor else { return }
                if isLocked {
                    self.showOrUpdate(
                        monitor: monitor,
                        appState: appState,
                        onUnlock: { monitor.unlockKeyboardNow() }
                    )
                } else {
                    self.hide()
                }
            }
            .store(in: &cancellables)
    }

    func showOrUpdate(
        monitor: AccessibilityTextMonitor,
        appState: PlovrenAppState,
        onUnlock: @escaping () -> Void
    ) {
        let needsCreate = (panel == nil)
        if panel == nil {
            let newPanel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 350, height: 236),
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
            newPanel.isMovableByWindowBackground = true
            panel = newPanel
        }

        guard let panel else { return }
        if needsCreate || lastAppliedAppearanceMode != appState.appearanceMode {
            panel.appearance = appState.nsAppearance
            let hudView = LockoutHUDContentView(
                monitor: monitor,
                appState: appState,
                onUnlock: onUnlock
            )
            panel.contentView = NSHostingView(rootView: hudView)
            lastAppliedAppearanceMode = appState.appearanceMode
        }

        positionTopRight(panel)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func positionTopRight(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visibleFrame = screen.visibleFrame
        let margin: CGFloat = 16
        let originX = visibleFrame.maxX - panel.frame.width - margin
        let originY = visibleFrame.maxY - panel.frame.height - margin
        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
}

private struct LockoutHUDContentView: View {
    @ObservedObject var monitor: AccessibilityTextMonitor
    @ObservedObject var appState: PlovrenAppState
    let onUnlock: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = appState.isEffectiveDark(colorScheme: colorScheme)
        let bgColor = PlovrenTheme.background(isDark: isDark)
        let fgColor = PlovrenTheme.foreground(isDark: isDark)

        Group {
            if case let .locked(remaining, total, blockedCount, sourceApp, targetApp, minimizeAction) = monitor.keyboardLockState {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(fgColor)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Keyboard Blocked (\(remaining)s)")
                                .font(.headline.bold())
                                .foregroundStyle(fgColor)
                                .accessibilityLabel("Keyboard blocked, \(remaining) seconds remaining")
                            Text("Blocked keystrokes: \(blockedCount) • Timer: \(total)s")
                                .font(.caption)
                                .foregroundStyle(fgColor)
                        }
                        Spacer()
                    }

                    Text("\(minimizeAction.displayName) (\(PolicyEngine.displaySafeBundleID(targetApp))) after unexpected focus steal by \(PolicyEngine.displaySafeBundleID(sourceApp)).")
                        .font(.caption)
                        .foregroundStyle(fgColor)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Use the mouse or VoiceOver to activate the button below. The block also ends on its own when the timer reaches zero.")
                        .font(.caption)
                        .foregroundStyle(fgColor)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Button("Unlock Keyboard Now") {
                            onUnlock()
                        }
                        .buttonStyle(PlovrenButtonStyle())
                        .frame(minHeight: 44)
                        .accessibilityLabel("Unlock keyboard now")

                        Spacer()
                    }
                }
                .padding(16)
                .frame(width: 350)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(bgColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(fgColor, lineWidth: 2)
                )
            }
        }
        .preferredColorScheme(appState.preferredSwiftUIColorScheme)
    }
}
