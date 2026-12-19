import AppKit
import Foundation
import PlovrenCore

/// Passively observes user-initiated app-switch signals (mouse clicks, Cmd+Tab, Cmd+Space)
/// without ever reading, logging, or storing typed characters.
@MainActor
public final class IntentionalSwitchObserver {
    private var globalMonitor: Any?
    private let onSignal: @MainActor (IntentionalSwitchSignal, Date) -> Void

    public init(onSignal: @escaping @MainActor (IntentionalSwitchSignal, Date) -> Void) {
        self.onSignal = onSignal
    }

    isolated deinit {
        stop()
    }

    public func start() {
        guard globalMonitor == nil else { return }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]
        ) { [weak self] event in
            let signal: IntentionalSwitchSignal?
            switch event.type {
            case .leftMouseDown, .rightMouseDown:
                signal = .mouseClick
            case .keyDown:
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                // Only inspect Cmd+Tab (48) and Cmd+Space (49); never read characters.
                if flags.contains(.command) && event.keyCode == 48 {
                    signal = .cmdTab
                } else if flags.contains(.command) && event.keyCode == 49 {
                    signal = .cmdSpace
                } else {
                    signal = nil
                }
            default:
                signal = nil
            }

            if let signal {
                let now = Date()
                Task { @MainActor in
                    self?.onSignal(signal, now)
                }
            }
        }
    }

    public func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }
}
