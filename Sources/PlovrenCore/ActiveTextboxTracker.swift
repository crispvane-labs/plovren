import Foundation

/// Zero-PII record of the most recent moment an editable textbox was focused.
public struct TextboxSnapshot: Equatable, Sendable {
    public let appBundleID: String
    public let role: String
    public let pid: Int32?
    public let lastSeenNs: UInt64

    public init(appBundleID: String, role: String, pid: Int32?, lastSeenNs: UInt64) {
        self.appBundleID = appBundleID
        self.role = role
        self.pid = pid
        self.lastSeenNs = lastSeenNs
    }
}

/// Pure state tracker for Feature 1 active-textbox detection.
/// Never accepts or stores keystroke content or window titles.
public struct ActiveTextboxTracker: Sendable {
    /// How long a textbox counts as "just active" after focus moved away from it.
    ///
    /// When App X takes focus, the periodic poll or an Accessibility notification can observe App X as
    /// frontmost *before* the app-activation notification is handled. Without this grace period that
    /// ordering would erase the "textbox was active" precondition and the focus steal would go undetected.
    public static let defaultRecentGraceMs = 750

    public private(set) var status: GuardStatus
    public private(set) var lastKnownTextboxBundleID: String?
    public private(set) var lastTextboxSnapshot: TextboxSnapshot?
    /// Most recent snapshot that belonged to a *different* process than `lastTextboxSnapshot`.
    /// Needed when App X itself focuses a text field before the activation is handled.
    public private(set) var previousTextboxSnapshot: TextboxSnapshot?

    public init(hasAccessibilityPermission: Bool = false) {
        self.status = hasAccessibilityPermission ? .idle(frontmostBundleID: nil) : .permissionRequired
        self.lastKnownTextboxBundleID = nil
        self.lastTextboxSnapshot = nil
        self.previousTextboxSnapshot = nil
    }

    /// Evaluates the latest permission and focused-element snapshot and returns the updated status.
    @discardableResult
    public mutating func evaluate(
        hasAccessibilityPermission: Bool,
        frontmostBundleID: String?,
        focusedElement: FocusedElementDescriptor?,
        frontmostPID: Int32? = nil,
        nowNs: UInt64 = MonotonicClock.nowNanoseconds()
    ) -> GuardStatus {
        guard hasAccessibilityPermission else {
            status = .permissionRequired
            lastKnownTextboxBundleID = nil
            lastTextboxSnapshot = nil
            previousTextboxSnapshot = nil
            return status
        }

        if let element = focusedElement,
           !element.appBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           EditableRoleClassifier.isEditableTextInput(element) {
            status = .textboxActive(appBundleID: element.appBundleID, role: element.role)
            lastKnownTextboxBundleID = element.appBundleID
            if let last = lastTextboxSnapshot, last.pid != frontmostPID {
                previousTextboxSnapshot = last
            }
            lastTextboxSnapshot = TextboxSnapshot(
                appBundleID: element.appBundleID,
                role: element.role,
                pid: frontmostPID,
                lastSeenNs: nowNs
            )
            return status
        }

        status = .idle(frontmostBundleID: frontmostBundleID)
        return status
    }

    /// Returns the textbox that is active now, or was active within `graceMs`, for focus-steal evaluation.
    ///
    /// - Parameter excludingPID: the process that just became frontmost. A textbox owned by that process
    ///   can never be the victim of its own activation, so the previous process's textbox is used instead.
    public func recentTextbox(
        nowNs: UInt64 = MonotonicClock.nowNanoseconds(),
        graceMs: Int = ActiveTextboxTracker.defaultRecentGraceMs,
        excludingPID: Int32? = nil
    ) -> TextboxSnapshot? {
        let graceNs = UInt64(max(0, graceMs)) * MonotonicClock.nanosecondsPerMillisecond

        func isUsable(_ snapshot: TextboxSnapshot, isCurrent: Bool) -> Bool {
            if let excludingPID, let pid = snapshot.pid, pid == excludingPID {
                return false
            }
            if isCurrent, case .textboxActive = status {
                return true
            }
            guard nowNs >= snapshot.lastSeenNs else {
                return false
            }
            return (nowNs - snapshot.lastSeenNs) <= graceNs
        }

        if let last = lastTextboxSnapshot, isUsable(last, isCurrent: true) {
            return last
        }
        if let previous = previousTextboxSnapshot, isUsable(previous, isCurrent: false) {
            return previous
        }
        return nil
    }

    /// Forgets recent textboxes after an app activation was evaluated, so one activation is acted on once
    /// and an intentional switch cannot be re-interpreted as a steal a moment later.
    public mutating func clearRecentTextbox() {
        lastTextboxSnapshot = nil
        previousTextboxSnapshot = nil
    }
}
