import AppKit
import CoreGraphics
import Foundation
import PlovrenCore

/// Passively observes user-initiated app-switch signals (mouse clicks, Cmd+Tab, Cmd+Space, Cmd+Q, Cmd+H)
/// without ever reading, logging, or storing typed characters.
///
/// Only the event type, the Command modifier, and a comparison of the virtual key code against four
/// fixed shortcut keys are inspected. Nothing is retained except the time and kind of the last signal.
@MainActor
public final class IntentionalSwitchObserver {
    private enum ObservedEvent: Sendable {
        case mouseDown
        case keyDown(keyCode: UInt16, isCommandDown: Bool)
        case flagsChanged(isCommandDown: Bool)
    }

    private static let keyCodeTab: UInt16 = 48
    private static let keyCodeSpace: UInt16 = 49
    private static let keyCodeQ: UInt16 = 12
    private static let keyCodeH: UInt16 = 4

    private var globalMonitor: Any?
    private var switcherSession = AppSwitcherSessionTracker()
    private let classifyMouseDown: @MainActor () -> IntentionalSwitchSignal?
    private let onSignal: @MainActor (IntentionalSwitchSignal, Date) -> Void

    /// - Parameters:
    ///   - classifyMouseDown: decides whether a mouse-down is an intentional switch signal
    ///     (returns `nil` for a click into the active textbox itself).
    ///   - onSignal: receives the kind and time of each intentional signal.
    public init(
        classifyMouseDown: @escaping @MainActor () -> IntentionalSwitchSignal? = { .mouseClick },
        onSignal: @escaping @MainActor (IntentionalSwitchSignal, Date) -> Void
    ) {
        self.classifyMouseDown = classifyMouseDown
        self.onSignal = onSignal
    }

    isolated deinit {
        stop()
    }

    public func start() {
        guard globalMonitor == nil else { return }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .flagsChanged]
        ) { [weak self] event in
            // Reject synthetic/injected events so software cannot spoof an intentional user switch.
            guard Self.isHardwareOriginated(event) else { return }

            let isCommandDown = event.modifierFlags
                .intersection(.deviceIndependentFlagsMask)
                .contains(.command)

            let observed: ObservedEvent
            switch event.type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                observed = .mouseDown
            case .keyDown:
                observed = .keyDown(keyCode: event.keyCode, isCommandDown: isCommandDown)
            case .flagsChanged:
                observed = .flagsChanged(isCommandDown: isCommandDown)
            default:
                return
            }

            // Global monitors are delivered on the main thread; handle synchronously so the signal is
            // always recorded before the app-activation notification that follows it.
            MainActor.assumeIsolated {
                self?.handle(observed)
            }
        }
    }

    public func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        switcherSession = AppSwitcherSessionTracker()
    }

    /// Returns `true` only when a `CGEventSourceStateID` raw value matches physical HID hardware.
    public static func isHardwareEventSourceStateID(_ rawStateID: Int64) -> Bool {
        rawStateID == Int64(CGEventSourceStateID.hidSystemState.rawValue)
    }

    private static func isHardwareOriginated(_ event: NSEvent) -> Bool {
        guard let cgEvent = event.cgEvent else {
            return true
        }
        let state = cgEvent.getIntegerValueField(.eventSourceStateID)
        return isHardwareEventSourceStateID(state)
    }

    private func handle(_ observed: ObservedEvent) {
        switch observed {
        case .mouseDown:
            if let signal = classifyMouseDown() {
                onSignal(signal, Date())
            }

        case let .keyDown(keyCode, isCommandDown):
            guard isCommandDown else { return }
            switch keyCode {
            case Self.keyCodeTab:
                switcherSession.commandTabPressed()
                onSignal(.cmdTab, Date())
            case Self.keyCodeSpace:
                onSignal(.cmdSpace, Date())
            case Self.keyCodeQ:
                onSignal(.cmdQuit, Date())
            case Self.keyCodeH:
                onSignal(.cmdHide, Date())
            default:
                break
            }

        case let .flagsChanged(isCommandDown):
            // macOS activates the chosen app when Command is released, which can be long after the
            // Cmd+Tab key-down if the switcher was kept open.
            if switcherSession.modifierFlagsChanged(isCommandDown: isCommandDown) {
                onSignal(.cmdTab, Date())
            }
        }
    }
}
