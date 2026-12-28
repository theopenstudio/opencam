import CoreGraphics
import Foundation

/// What must not be in a picture of a whole monitor: apps by their bundle id, and single windows.
package struct HideList: Equatable, Sendable {
    package var apps: Set<String>
    package var windows: Set<CGWindowID>
    package init(apps: Set<String> = [], windows: Set<CGWindowID> = []) { (self.apps, self.windows) = (apps, windows) }

    package var isEmpty: Bool { apps.isEmpty && windows.isEmpty }

    /// An app's helpers have its id with something after it, like the window an app shows from the menu bar.
    package func hides(app id: String?) -> Bool {
        guard let id = id?.lowercased(), !id.isEmpty else { return false }
        return apps.contains { let one = $0.lowercased(); return id == one || id.hasPrefix(one + ".") }
    }

    /// `own`: OpenCam's process, when its windows stay out too. `kept`: those of its windows that show anyway.
    package func plan(apps running: [HidePlan.App], windows open: [HidePlan.Window], own: pid_t? = nil, kept: Set<CGWindowID> = []) -> HidePlan {
        let out = Set(running.filter { $0.pid == own || hides(app: $0.id) }.map(\.pid))
        // macOS turns an exception around: a window of an app that is left out would show. So a hidden window of a hidden app is never one.
        let odd = open.filter { out.contains($0.pid) ? $0.pid == own && kept.contains($0.id) && !windows.contains($0.id) : windows.contains($0.id) }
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

/// The one list every picture of a monitor goes by: Record, the Studio, Present, Stream and quick recordings. Call from the main thread.
/// The app fills it and says when an app opens. Each capture watches it.
package final class HideBoard: @unchecked Sendable {
    package static let shared = HideBoard()
    package init() {}

    package var list = HideList() { didSet { if list != oldValue { tell(.list) } } }

    package enum News: Equatable, Sendable {
        /// The list is another one.
        case list
        /// An app on the list was opened, and macOS may not know yet that it is left out.
        case opened(pid_t)
    }

    /// Said for every app that opens, also one without a Dock icon.
    package func opened(_ pid: pid_t, app id: String?) { if list.hides(app: id) { tell(.opened(pid)) } }

    private var watchers: [UUID: (News) -> Void] = [:]
    /// Until the token is let go.
    package func watch(_ body: @escaping (News) -> Void) -> Token {
        let id = UUID()
        watchers[id] = body
        return Token { [weak self] in self?.watchers[id] = nil }
    }
    private func tell(_ news: News) { for one in Array(watchers.values) { one(news) } }

    package final class Token {
        private let end: () -> Void
        init(_ end: @escaping () -> Void) { self.end = end }
        deinit { end() }
    }
}
