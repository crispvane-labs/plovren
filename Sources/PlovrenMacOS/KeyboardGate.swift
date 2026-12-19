import AppKit
@preconcurrency import ApplicationServices
import Foundation
import os
import PlovrenCore

private struct UncheckedMachPort: @unchecked Sendable {
    let port: CFMachPort
}

private struct UncheckedRunLoop: @unchecked Sendable {
    let runLoop: CFRunLoop
}

/// Thread-safe state shared with the C `CGEventTapCallBack`, which runs on the dedicated tap thread.
/// Strictly zero-PII: holds only the lock phase, a monotonic deadline, and an integer counter.
private final class TapSharedState: Sendable {
    private let session = OSAllocatedUnfairLock(initialState: KeyboardLockSession())
    private let portBox = OSAllocatedUnfairLock<UncheckedMachPort?>(initialState: nil)

    func withSession<T: Sendable>(_ body: @Sendable (inout KeyboardLockSession) -> T) -> T {
        session.withLock { body(&$0) }
    }

    func setPort(_ port: CFMachPort?) {
        let wrapped = port.map(UncheckedMachPort.init)
        portBox.withLock { $0 = wrapped }
    }

    func currentPort() -> CFMachPort? {
        portBox.withLock { $0 }?.port
    }
}

/// Owns one event tap and the background thread that services it.
private final class TapThreadContext: @unchecked Sendable {
    let state: TapSharedState
    let port: CFMachPort
    let source: CFRunLoopSource
    let ready = DispatchSemaphore(value: 0)
    private let runLoopBox = OSAllocatedUnfairLock<UncheckedRunLoop?>(initialState: nil)

    init(state: TapSharedState, port: CFMachPort, source: CFRunLoopSource) {
        self.state = state
        self.port = port
        self.source = source
    }

    func setRunLoop(_ runLoop: CFRunLoop) {
        let wrapped = UncheckedRunLoop(runLoop: runLoop)
        runLoopBox.withLock { $0 = wrapped }
    }

    func currentRunLoop() -> CFRunLoop? {
        runLoopBox.withLock { $0 }?.runLoop
    }
}

/// Why the keyboard gate released itself without a user request.
public enum KeyboardGateForcedReleaseReason: String, Sendable {
    case systemWillSleep
    case systemDidWake
    case sessionResignedActive
    case systemWillPowerOff
    case applicationWillTerminate
}

/// Global macOS keyboard input gate powered by `CGEventTap`.
/// - Drops `keyDown` and `keyUp` (including auto-repeat) while locked without ever reading typed characters.
/// - Always passes through VoiceOver (`Cmd+F5`, `Ctrl+Option+...`), Force Quit (`Cmd+Option+Esc`),
///   Lock Screen (`Ctrl+Cmd+Q`), and system media/brightness keys.
/// - The tap is serviced on its **own thread**, so a busy or blocked main thread (for example a slow
///   Accessibility call into an unresponsive app) can neither let keystrokes leak through a timed-out
///   tap nor keep the keyboard locked.
/// - Every lock carries a hard monotonic deadline that is enforced inside the tap callback itself, so
///   the keyboard unlocks on time even if no timer ever fires.
/// - Releases immediately on sleep, wake, fast-user-switch, power-off, and termination.
@MainActor
public final class KeyboardGate {
    private let sharedState = TapSharedState()
    private var context: TapThreadContext?
    private var drainTimer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    /// Invoked (on the main actor) after a fail-safe release so the owner can reset its UI state.
    public var onForcedRelease: (@MainActor (KeyboardGateForcedReleaseReason) -> Void)?

    public init() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observe(workspaceCenter, NSWorkspace.willSleepNotification, reason: .systemWillSleep)
        observe(workspaceCenter, NSWorkspace.didWakeNotification, reason: .systemDidWake)
        observe(workspaceCenter, NSWorkspace.sessionDidResignActiveNotification, reason: .sessionResignedActive)
        observe(workspaceCenter, NSWorkspace.willPowerOffNotification, reason: .systemWillPowerOff)
        observe(.default, NSApplication.willTerminateNotification, reason: .applicationWillTerminate)
    }

    isolated deinit {
        forceRelease()
        for (center, token) in observers {
            center.removeObserver(token)
        }
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        reason: KeyboardGateForcedReleaseReason
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            // Delivered on the main queue: release synchronously. An asynchronous hop could run only
            // after the machine has already gone to sleep or the process has exited.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.forceRelease()
                self.onForcedRelease?(reason)
            }
        }
        observers.append((center, token))
    }

    /// `true` while key events are being dropped.
    public var isLocked: Bool {
        let now = MonotonicClock.nowNanoseconds()
        return sharedState.withSession { $0.isLocked(nowNs: now) }
    }

    /// `true` while an event tap is installed (locked, or briefly draining a held key after a lock).
    public var isTapInstalled: Bool {
        context != nil
    }

    /// Nanoseconds until the current lock expires on its own (0 when not locked).
    public func remainingNanoseconds() -> UInt64 {
        let now = MonotonicClock.nowNanoseconds()
        return sharedState.withSession { $0.remainingNanoseconds(nowNs: now) }
    }

    public func currentBlockedKeyCount() -> Int {
        sharedState.withSession { $0.blockedKeyCount }
    }

    /// Engages the global keyboard block for `durationSeconds` (clamped to 1...120).
    /// Returns `true` only if an event tap is installed and being serviced.
    @discardableResult
    public func engage(durationSeconds: Int) -> Bool {
        drainTimer?.invalidate()
        drainTimer = nil

        if context == nil, !installTap() {
            sharedState.withSession { $0.forceRelease() }
            return false
        }

        let now = MonotonicClock.nowNanoseconds()
        sharedState.withSession { _ = $0.beginLock(nowNs: now, durationSeconds: durationSeconds) }
        if let port = context?.port {
            CGEvent.tapEnable(tap: port, enable: true)
        }
        return true
    }

    /// Ends the lock on user request or expiry and returns the final blocked keystroke count.
    /// The tap stays installed for a short drain period that only suppresses auto-repeat of a key
    /// that is still physically held, then removes itself.
    @discardableResult
    public func release() -> Int {
        let count = currentBlockedKeyCount()
        guard context != nil else {
            sharedState.withSession { $0.forceRelease() }
            return count
        }

        let now = MonotonicClock.nowNanoseconds()
        sharedState.withSession { $0.endLock(nowNs: now, drainHeldKeys: true) }
        scheduleDrainTeardown()
        return count
    }

    /// Fail-safe: immediately stops blocking and removes the event tap. Safe to call repeatedly.
    @discardableResult
    public func forceRelease() -> Int {
        let count = currentBlockedKeyCount()
        sharedState.withSession { $0.forceRelease() }
        drainTimer?.invalidate()
        drainTimer = nil
        teardownTap()
        return count
    }

    private func scheduleDrainTeardown() {
        drainTimer?.invalidate()
        let interval = TimeInterval(KeyboardLockSession.drainNanoseconds) / 1_000_000_000 + 0.25
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.finishDrainIfIdle()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        drainTimer = timer
    }

    private func finishDrainIfIdle() {
        drainTimer = nil
        let now = MonotonicClock.nowNanoseconds()
        let stillNeeded = sharedState.withSession { $0.needsEventTap(nowNs: now) }
        if stillNeeded {
            scheduleDrainTeardown()
        } else {
            teardownTap()
        }
    }

    private func installTap() -> Bool {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)

        let refcon = Unmanaged.passUnretained(sharedState).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let state = Unmanaged<TapSharedState>.fromOpaque(userInfo).takeUnretainedValue()
            let now = MonotonicClock.nowNanoseconds()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                let stillNeeded = state.withSession { $0.needsEventTap(nowNs: now) }
                if stillNeeded, let port = state.currentPort() {
                    CGEvent.tapEnable(tap: port, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            let kind: KeyboardEventKind
            switch type {
            case .keyDown:
                kind = .keyDown
            case .keyUp:
                kind = .keyUp
            default:
                return Unmanaged.passUnretained(event)
            }

            // Zero-PII: only the virtual key code, the auto-repeat flag, and modifier flags are read,
            // and only to recognise emergency/accessibility shortcuts. Nothing is stored or logged.
            let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let flags = event.flags
            let meta = KeyboardEventMeta(
                keyCode: keyCode,
                hasCommand: flags.contains(.maskCommand),
                hasOption: flags.contains(.maskAlternate),
                hasControl: flags.contains(.maskControl),
                isSystemDefined: false
            )

            let decision = state.withSession {
                $0.decide(event: meta, kind: kind, isAutorepeat: isAutorepeat, nowNs: now)
            }
            if decision == .block {
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        guard let tapPort = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: refcon
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tapPort, 0) else {
            // Never leave an active tap that nothing services: it would stall every key event.
            CGEvent.tapEnable(tap: tapPort, enable: false)
            CFMachPortInvalidate(tapPort)
            return false
        }

        let newContext = TapThreadContext(state: sharedState, port: tapPort, source: source)
        sharedState.setPort(tapPort)

        let thread = Thread {
            guard let runLoop = CFRunLoopGetCurrent() else {
                newContext.ready.signal()
                return
            }
            newContext.setRunLoop(runLoop)
            CFRunLoopAddSource(runLoop, newContext.source, .commonModes)
            CGEvent.tapEnable(tap: newContext.port, enable: true)
            newContext.ready.signal()
            CFRunLoopRun()
        }
        thread.name = "com.crispvanelabs.plovren.keyboard-gate"
        thread.qualityOfService = .userInteractive
        thread.start()

        let started = newContext.ready.wait(timeout: .now() + .milliseconds(500)) == .success
        guard started, newContext.currentRunLoop() != nil else {
            CGEvent.tapEnable(tap: tapPort, enable: false)
            CFMachPortInvalidate(tapPort)
            if let runLoop = newContext.currentRunLoop() {
                CFRunLoopStop(runLoop)
            }
            sharedState.setPort(nil)
            return false
        }

        context = newContext
        return true
    }

    private func teardownTap() {
        guard let context else {
            return
        }
        self.context = nil
        CGEvent.tapEnable(tap: context.port, enable: false)
        CFMachPortInvalidate(context.port)
        sharedState.setPort(nil)
        if let runLoop = context.currentRunLoop() {
            CFRunLoopRemoveSource(runLoop, context.source, .commonModes)
            CFRunLoopStop(runLoop)
        }
    }
}
