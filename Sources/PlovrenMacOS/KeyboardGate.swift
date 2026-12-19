import AppKit
@preconcurrency import ApplicationServices
import Foundation
import os
import PlovrenCore

private struct UncheckedMachPort: @unchecked Sendable {
    let port: CFMachPort
}

/// Thread-safe shared state accessed inside the C `CGEventTapCallBack`.
/// Strictly zero-PII: tracks only boolean lock state and an integer blocked-keystroke counter.
private final class TapSharedState: Sendable {
    struct State: Sendable {
        var isLocked: Bool = false
        var blockedKeyCount: Int = 0
    }

    let lock = OSAllocatedUnfairLock(initialState: State())
    var tapPort: CFMachPort? {
        get { portLock.withLock { $0 }?.port }
        set {
            let wrapped = newValue.map(UncheckedMachPort.init)
            portLock.withLock { $0 = wrapped }
        }
    }
    private let portLock = OSAllocatedUnfairLock<UncheckedMachPort?>(initialState: nil)

    func setLocked(_ locked: Bool) {
        lock.withLock { state in
            state.isLocked = locked
            if locked {
                state.blockedKeyCount = 0
            }
        }
    }

    func isLocked() -> Bool {
        lock.withLock { $0.isLocked }
    }

    func incrementBlockedCount() -> Int {
        lock.withLock { state in
            state.blockedKeyCount += 1
            return state.blockedKeyCount
        }
    }

    func currentBlockedCount() -> Int {
        lock.withLock { $0.blockedKeyCount }
    }
}

/// Global macOS keyboard input gate powered by `CGEventTap`.
/// - Drops `keyDown`, `keyUp`, and `keyRepeat` while locked without ever reading typed characters.
/// - Always passes through VoiceOver (`Cmd+F5`, `Ctrl+Option+...`), Force Quit (`Cmd+Option+Esc`),
///   Lock Screen (`Ctrl+Cmd+Q`), and system media/brightness keys.
/// - Guarantees fail-safe teardown on unlock, sleep, or app termination so the keyboard can never stay stuck.
@MainActor
public final class KeyboardGate {
    private let sharedState = TapSharedState()
    private var runLoopSource: CFRunLoopSource?
    private var sleepObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?

    public init() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.disengage()
            }
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.disengage()
            }
        }
    }

    isolated deinit {
        disengage()
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
    }

    /// Engages the global keyboard event tap. Returns `true` if the tap is active.
    @discardableResult
    public func engage() -> Bool {
        sharedState.setLocked(true)

        if let existingPort = sharedState.tapPort {
            CGEvent.tapEnable(tap: existingPort, enable: true)
            return true
        }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)

        let refcon = Unmanaged.passUnretained(sharedState).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let state = Unmanaged<TapSharedState>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if state.isLocked(), let port = state.tapPort {
                    CGEvent.tapEnable(tap: port, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            guard state.isLocked() else {
                return Unmanaged.passUnretained(event)
            }

            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags
            let meta = KeyboardEventMeta(
                keyCode: keyCode,
                hasCommand: flags.contains(.maskCommand),
                hasOption: flags.contains(.maskAlternate),
                hasControl: flags.contains(.maskControl),
                isSystemDefined: false
            )

            switch KeyboardGatePolicy.evaluate(meta) {
            case .passThrough:
                return Unmanaged.passUnretained(event)
            case .block:
                if type == .keyDown {
                    _ = state.incrementBlockedCount()
                }
                return nil
            }
        }

        guard let tapPort = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) else {
            sharedState.setLocked(false)
            return false
        }

        sharedState.tapPort = tapPort
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tapPort, 0)
        runLoopSource = source
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tapPort, enable: true)
        return true
    }

    /// Immediately releases the keyboard event tap and returns the final blocked keystroke count.
    @discardableResult
    public func disengage() -> Int {
        let count = sharedState.currentBlockedCount()
        sharedState.setLocked(false)

        if let tapPort = sharedState.tapPort {
            CGEvent.tapEnable(tap: tapPort, enable: false)
            CFMachPortInvalidate(tapPort)
            sharedState.tapPort = nil
        }

        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }

        return count
    }

    public func currentBlockedKeyCount() -> Int {
        sharedState.currentBlockedCount()
    }
}
