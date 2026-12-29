import AppKit
import Capture

/// An app on the list of what stays off a shared screen.
struct HiddenApp: Equatable, Identifiable {
    var id: String
    var name: String
}

/// An app that is running.
struct OpenApp: Equatable {
    var pid: pid_t
    var id: String
    var name: String
    /// It has a place in the Dock.
    var regular = true
}

/// A window on a screen.
struct OpenWindow: Equatable, Identifiable {
    var id: CGWindowID
    var pid: pid_t
    var app: String
    var title: String
}

/// What macOS says, for tests to put their own in place of. As it is here, nothing is there and nothing is watched.
struct HideSystem {
    enum Answer { case list, anyway, cancel }

    var apps: () -> [OpenApp] = { [] }
    /// The windows on the screens, front to back.
    var windows: () -> [OpenWindow] = { [] }
    /// Every window there is, also one that is minimized. nil: macOS didn't say.
    var there: () -> Set<CGWindowID>? = { nil }
    /// Says each time an app opens or quits, until what it returns is let go.
    var watch: (@escaping () -> Void) -> AnyObject? = { _ in nil }
    var installed: (String) -> Bool = { _ in false }
    /// Asks for an app. nil: none was picked.
    var choose: () -> HiddenApp? = { nil }
    /// macOS lets OpenCam record the screen, and so see the windows' titles.
    var allowed: () -> Bool = { false }
    /// Asked when a whole monitor was picked and macOS doesn't let OpenCam hide anything yet.
    var question: () -> Answer = { .cancel }
    var openList: () -> Void = {}
    /// A closed window is looked for by itself.
    var ticks = false
}

/// Where the list is kept.
protocol HideStore {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: HideStore {}

private final class Forgotten: HideStore {
    private var kept: [String: Any] = [:]
    func object(forKey key: String) -> Any? { kept[key] }
    func set(_ value: Any?, forKey key: String) { kept[key] = value }
}

/// The apps and windows that stay off a shared screen. Apps are saved, windows are only kept while they are open.
/// It fills `HideBoard`, which every picture of a monitor goes by, and says there when an app opens.
@MainActor
final class HiddenFromScreen: ObservableObject {
    /// In tests it keeps nothing and watches nothing.
    static let shared = NSClassFromString("XCTestCase") == nil ? HiddenFromScreen(store: UserDefaults.standard, board: .shared, system: .mac)
        : HiddenFromScreen(store: Forgotten(), board: HideBoard(), system: HideSystem())
    static let key = "hiddenFromScreen"
    private static let version = 1

    /// On the list from the start. Only ids that were looked up: an installed app, Homebrew's cask, or the maker's own pages.
    nonisolated static let passwordManagers: [HiddenApp] = [
        .init(id: "com.apple.Passwords", name: "Passwords"),
        .init(id: "com.apple.keychainaccess", name: "Keychain Access"),
        .init(id: "com.1password.1password", name: "1Password"),
        .init(id: "com.agilebits.onepassword7", name: "1Password 7"),
        .init(id: "com.bitwarden.desktop", name: "Bitwarden"),
        .init(id: "com.lastpass.lastpassmacdesktop", name: "LastPass"),
        .init(id: "com.lastpass.LastPass", name: "LastPass"),
        .init(id: "org.keepassxc.keepassxc", name: "KeePassXC"),
        .init(id: "com.hicknhacksoftware.MacPass", name: "MacPass"),
        .init(id: "in.sinew.Enpass-Desktop", name: "Enpass"),
        .init(id: "com.keepersecurity.passwordmanager", name: "Keeper"),
        .init(id: "com.nordsec.nordpass", name: "NordPass"),
        .init(id: "me.proton.pass.electron", name: "Proton Pass"),
    ]

    @Published private(set) var apps: [HiddenApp] = []
    /// The hidden windows.
    @Published private(set) var windows: [OpenWindow] = []
    @Published private(set) var running: [OpenApp] = []
    /// The windows on the screens, as of the last look.
    @Published private(set) var seen: [OpenWindow] = []
    /// Share Anyway was said. Until OpenCam quits.
    private(set) var sharingAnyway = false

    private let store: HideStore, board: HideBoard, system: HideSystem, own: pid_t
    /// Every password manager that was ever put on the list, so one that was taken off stays off.
    private var added: Set<String> = []
    private var watching: AnyObject?
    /// What macOS said is installed. The menu is made often, so it is asked once until the next look.
    private var found: [String: Bool] = [:]
    private var timer: Timer?

    init(store: HideStore, board: HideBoard, system: HideSystem, defaults: [HiddenApp] = HiddenFromScreen.passwordManagers, own: pid_t = ProcessInfo.processInfo.processIdentifier) {
        (self.store, self.board, self.system, self.own) = (store, board, system, own)
        read(defaults)
        running = system.apps()
        tell()
        watching = system.watch { [weak self] in self?.appsChanged() }
    }

    // MARK: Saving

    /// A list that is broken, or saved by a newer version, is never read as an empty one: what can be read stays, and the
    /// password managers all come back. It is left as it is on disk until the person changes something.
    private func read(_ defaults: [HiddenApp]) {
        let raw = store.object(forKey: Self.key)
        let saved = raw as? [String: Any], list = saved?["apps"] as? [Any], before = saved?["added"] as? [String]
        let read = (list ?? []).compactMap { one -> HiddenApp? in
            guard let one = one as? [String: Any], let id = one["id"] as? String, !id.isEmpty else { return nil }
            return .init(id: id, name: one["name"] as? String ?? id)
        }
        let whole = saved?["version"] as? Int == Self.version && list?.count == read.count && before != nil
        added = whole ? Set(before ?? []) : []
        apps = read
        let new = defaults.filter { !added.contains($0.id) }
        apps += new.filter { one in !read.contains { $0.id == one.id } }
        added.formUnion(new.map(\.id))
        if raw == nil || whole && !new.isEmpty { save() }
    }

    private func save() {
        store.set(["version": Self.version, "apps": apps.map { ["id": $0.id, "name": $0.name] }, "added": added.sorted()] as [String: Any], forKey: Self.key)
    }

    private func tell() { board.list = HideList(apps: Set(apps.map(\.id)), windows: Set(windows.map(\.id))) }

    // MARK: Changing the list

    func hide(app: HiddenApp) {
        guard !board.list.hides(app: app.id) else { return }
        apps.append(app)
        tell()
        save()
    }

    /// Off the list, with every id it has there.
    func show(app: HiddenApp) {
        apps.removeAll { $0.name == app.name || $0.id == app.id }
        tell()
        save()
    }

    /// Choose Another App.
    func add() { if let one = system.choose() { hide(app: one) } }

    func hide(window: OpenWindow) {
        guard !windows.contains(where: { $0.id == window.id }) else { return }
        windows.append(window)
        tell()
        tick()
    }

    func show(window: CGWindowID) {
        windows.removeAll { $0.id == window }
        tell()
        tick()
    }

    /// A closed window leaves the list, as macOS uses its number again.
    func prune() {
        guard !windows.isEmpty, let there = system.there() else { return }
        let left = windows.filter { there.contains($0.id) }
        guard left != windows else { return }
        windows = left
        tell()
        tick()
    }

    private func tick() {
        if windows.isEmpty || !system.ticks {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let new = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.prune() } }
            RunLoop.main.add(new, forMode: .common)
            timer = new
        }
    }

    // MARK: What is open

    private func appsChanged() {
        let old = Set(running.map(\.pid)), now = system.apps()
        // The captures first: an app on the list must not show while the rest is worked out.
        for one in now where !old.contains(one.pid) { board.opened(one.pid, app: one.id) }
        running = now
        prune()
    }

    /// Looks at the windows again. Called as the mouse comes to a menu, so it is fresh when it opens.
    func look() {
        found = [:]
        prune()
        let now = system.windows()
        if now != seen { seen = now }
    }

    private var list: HideList { HideList(apps: Set(apps.map(\.id))) }

    /// The apps that can be hidden: those that are open, and not hidden.
    var openApps: [HiddenApp] {
        let list = list, withWindows = Set(seen.map(\.pid))
        var ids: Set<String> = []
        return running.filter { $0.pid != own && !$0.id.isEmpty && ($0.regular || withWindows.contains($0.pid)) && !list.hides(app: $0.id) && ids.insert($0.id).inserted }
            .map { HiddenApp(id: $0.id, name: $0.name) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The hidden apps that are here, open or installed. One for each name.
    var hiddenApps: [HiddenApp] {
        var names: Set<String> = []
        return apps.filter { isHere($0) }.filter { names.insert($0.name).inserted }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// The rest of the list: password managers this Mac doesn't have.
    var awayApps: [HiddenApp] {
        var names = Set(hiddenApps.map(\.name))
        return apps.filter { names.insert($0.name).inserted }
    }
    private func isHere(_ app: HiddenApp) -> Bool {
        if isOpen(app) { return true }
        if let known = found[app.id] { return known }
        let there = system.installed(app.id)
        found[app.id] = there
        return there
    }
    private func isOpen(_ app: HiddenApp) -> Bool {
        let one = HideList(apps: [app.id])
        return running.contains { one.hides(app: $0.id) }
    }

    /// The windows that can be hidden: with a title, not OpenCam's, not of a hidden app, not hidden already.
    var openWindows: [OpenWindow] {
        let list = list, out = Set(running.filter { list.hides(app: $0.id) }.map(\.pid))
        return seen.filter { one in one.pid != own && !one.title.isEmpty && !out.contains(one.pid) && !windows.contains { $0.id == one.id } }
    }

    /// How many hidden things are open now.
    var count: Int {
        let list = list, out = Set(running.filter { list.hides(app: $0.id) }.map(\.pid))
        return Set(apps.filter { isOpen($0) }.map(\.name)).count + windows.filter { !out.contains($0.pid) }.count
    }

    var allowed: Bool { system.allowed() }
    var listed: Bool { !apps.isEmpty || !windows.isEmpty }

    /// One window or app was picked to share, and it is on the list: it shows all the same, and this says so.
    func note(picked id: String?) -> String? {
        guard let id, list.hides(app: id) else { return nil }
        let name = running.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }?.name ?? apps.first { HideList(apps: [$0.id]).hides(app: id) }?.name ?? "that app"
        return "You picked \(name), so it shows, also while it is on your hidden list."
    }

    /// The same for one window, by its number.
    func note(window: CGWindowID) -> String? {
        guard let pid = system.windows().first(where: { $0.id == window })?.pid else { return nil }
        return note(picked: running.first { $0.pid == pid }?.id)
    }

    // MARK: When macOS doesn't allow it yet

    /// `done(true)` shares the monitor as it is.
    func ask(_ done: @escaping (Bool) -> Void) {
        if sharingAnyway { return done(true) }
        switch system.question() {
        case .list:
            system.openList()
            done(false)
        case .anyway:
            sharingAnyway = true
            done(true)
        case .cancel: done(false)
        }
    }
}

// MARK: macOS

extension HideSystem {
    /// The windows a person would call windows, out of what macOS lists.
    static func windows(_ list: [[String: Any]]) -> [OpenWindow] {
        list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let id = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value, let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let title = w[kCGWindowName as String] as? String, !title.isEmpty else { return nil }
            return .init(id: id, pid: pid, app: w[kCGWindowOwnerName as String] as? String ?? "", title: title)
        }
    }

    @MainActor static var mac: HideSystem {
        var system = HideSystem()
        system.apps = {
            NSWorkspace.shared.runningApplications.map {
                OpenApp(pid: $0.processIdentifier, id: $0.bundleIdentifier ?? "", name: $0.localizedName ?? "", regular: $0.activationPolicy == .regular)
            }
        }
        system.windows = { windows(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []) }
        system.there = {
            (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]).map { Set($0.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }) }
        }
        // Not the launch notice: macOS doesn't send it for apps without a Dock icon.
        system.watch = { changed in
            NSWorkspace.shared.observe(\.runningApplications) { _, _ in
                if Thread.isMainThread { MainActor.assumeIsolated { changed() } } else { DispatchQueue.main.async { changed() } }
            }
        }
        system.installed = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        system.choose = {
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
            panel.prompt = "Hide"
            panel.message = "Pick an app to keep off your shared screen."
            guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return nil }
            let name = FileManager.default.displayName(atPath: url.path)
            return .init(id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
        }
        system.allowed = { CGPreflightScreenCaptureAccess() }
        system.question = {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "OpenCam can't hide apps yet"
            alert.informativeText = "macOS has to allow OpenCam to record the screen first. Until then, apps on your hidden list show."
            for title in ["Open the List", "Share Anyway", "Cancel"] { alert.addButton(withTitle: title) }
            return switch alert.runModal() {
            case .alertFirstButtonReturn: .list
            case .alertSecondButtonReturn: .anyway
            default: .cancel
            }
        }
        system.openList = {
            Task { @MainActor in
                // A switch left over from another build of OpenCam says yes in the list and no in fact.
                await ScreenSwitch.clearOld()
                CGRequestScreenCaptureAccess()
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
            }
        }
        system.ticks = true
        return system
    }
}
