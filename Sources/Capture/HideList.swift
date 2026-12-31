import CoreGraphics
import Foundation

/// What must not be in a picture of a whole monitor: apps by their bundle id, and single windows.
package struct HideList: Equatable, Sendable {
    package var apps: Set<String>
    package var windows: Set<CGWindowID>
    /// For each app with a hidden window: its windows that were looked at and may show. Any other one that comes, like another tab or a sheet
    /// of the hidden window, holds the picture until it was looked at too.
    package var beside: [pid_t: Set<CGWindowID>]
    package init(apps: Set<String> = [], windows: Set<CGWindowID> = [], beside: [pid_t: Set<CGWindowID>] = [:]) { (self.apps, self.windows, self.beside) = (apps, windows, beside) }

    package var isEmpty: Bool { apps.isEmpty && windows.isEmpty }

    /// An app's helpers have its id with something after it, like the window an app shows from the menu bar.
    package func hides(app id: String?) -> Bool {
        guard let id = id?.lowercased(), !id.isEmpty else { return false }
        return apps.contains { let one = $0.lowercased(); return id == one || id.hasPrefix(one + ".") }
    }

    /// `own`: OpenCam's process, when its windows stay out too. `kept`: those of its windows that show anyway.
    /// `ink`: the pen's windows, which are in the picture whatever the list says. Only `me` can have one, as macOS uses a number again.
    package func plan(apps running: [HidePlan.App], windows open: [HidePlan.Window], own: pid_t? = nil, kept: Set<CGWindowID> = [],
                      ink: Set<CGWindowID> = [], me: pid_t = ProcessInfo.processInfo.processIdentifier) -> HidePlan {
        let out = Set(running.filter { $0.pid == own || hides(app: $0.id) }.map(\.pid))
        // macOS turns an exception around: a window of an app that is left out would show. So a hidden window of a hidden app is never one.
        let odd = open.filter { one in
            let pen = one.pid == me && ink.contains(one.id)
            guard out.contains(one.pid) else { return !pen && windows.contains(one.id) }
            return pen || one.pid == own && kept.contains(one.id) && !windows.contains(one.id)
        }
        return HidePlan(apps: out, exceptions: Set(odd.map(\.id)))
    }
}

/// What macOS is told: `SCContentFilter(display:excludingApplications:exceptingWindows:)`.
package struct HidePlan: Equatable, Sendable {
    package struct App: Equatable, Sendable {
        package var pid: pid_t, id: String
        package init(pid: pid_t, id: String) { (self.pid, self.id) = (pid, id) }
    }
    package struct Window: Equatable, Sendable {
        package var id: CGWindowID, pid: pid_t
        package init(id: CGWindowID, pid: pid_t) { (self.id, self.pid) = (id, pid) }
    }
    package var apps: Set<pid_t>
    package var exceptions: Set<CGWindowID>
}

/// The one list every picture of a monitor goes by: Record, the Studio, Present, Stream and quick recordings. Call from the main thread,
/// but for `hides(app:)`. The app fills it and says when an app opens. Each capture watches it.
package final class HideBoard: @unchecked Sendable {
    package static let shared = HideBoard()
    package init() {}

    private let lock = NSLock()
    private var kept = HideList()
    package var list: HideList {
        get { lock.withLock { kept } }
        set {
            let old = lock.withLock { let old = kept; kept = newValue; return old }
            if newValue != old { tell(.list(moreApps: !newValue.apps.isSubset(of: old.apps))) }
        }
    }
    /// Safe from any thread.
    package func hides(app id: String?) -> Bool { list.hides(app: id) }

    private var pointers: Set<CGWindowID> = []
    package var pointerWindows: Set<CGWindowID> {
        get { lock.withLock { pointers } }
        set {
            let old = lock.withLock { let old = pointers; pointers = newValue; return old }
            if newValue != old { tell(.ink) }
        }
    }
    private var drawn: Set<CGWindowID> = []
    /// The pen's windows, which are in every picture of a monitor. Not part of `list`, which is filled anew by what is hidden.
    package var ink: Set<CGWindowID> {
        get { lock.withLock { drawn.union(pointers) } }
        set {
            let old = lock.withLock { let old = drawn; drawn = newValue; return old }
            if newValue != old { tell(.ink) }
        }
    }

    /// Looks at the windows of the apps with a hidden one, and puts what it finds in the list. Asked when one came that nobody looked at.
    package var look: (() -> Void)?
    private var looking = false
    /// Every capture asks, and what is found makes them ask again, so never one inside another.
    func lookAgain() {
        guard !looking else { return }
        looking = true
        defer { looking = false }
        look?()
    }
    /// Whether macOS knows a process as an app, so that it can have a window. nil: every one may be.
    package var isApp: ((pid_t) -> Bool)?

    package enum News: Equatable, Sendable {
        /// The list is another one. `moreApps`: with an app that was not on it.
        case list(moreApps: Bool)
        /// An app on the list was opened, and macOS may not know yet that it is left out.
        case opened(pid_t)
        /// The pen has other windows.
        case ink
    }

    /// Said for every app that opens, also one without a Dock icon.
    package func opened(_ pid: pid_t, app id: String?) { if list.hides(app: id) { tell(.opened(pid)) } }

    private var watchers: [UUID: (News) -> Void] = [:]
    /// Until the token is let go.
    package func watch(_ body: @escaping (News) -> Void) -> Token {
        let id = UUID()
        lock.withLock { watchers[id] = body }
        // The last one to let go may be on any thread.
        return Token { [weak self] in self?.forget(id) }
    }
    private func forget(_ id: UUID) {
        let gone = lock.withLock { watchers.removeValue(forKey: id) }
        withExtendedLifetime(gone) {}
    }
    private func tell(_ news: News) { for one in lock.withLock({ Array(watchers.values) }) { one(news) } }

    package final class Token {
        private let end: () -> Void
        init(_ end: @escaping () -> Void) { self.end = end }
        deinit { end() }
    }
}
