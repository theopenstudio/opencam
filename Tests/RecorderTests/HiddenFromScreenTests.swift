import AppKit
import Capture
import CoreGraphics
@testable import Recorder
import SwiftUI
import XCTest

/// The hidden list, its menu and its words, with made-up apps and windows. Nothing real is watched, asked or changed.
@MainActor
final class HiddenFromScreenTests: XCTestCase {
    /// What the made-up Mac has open.
    private final class Mac {
        var apps = [OpenApp(pid: 10, id: "com.apple.mail", name: "Mail"), OpenApp(pid: 11, id: "com.apple.Notes", name: "Notes"),
                    OpenApp(pid: 12, id: "com.1password.1password.helper", name: "1Password Helper", regular: false), OpenApp(pid: 99, id: "com.theopencam.test", name: "OpenCam")]
        var windows = [OpenWindow(id: 1, pid: 10, app: "Mail", title: "Inbox"), OpenWindow(id: 2, pid: 11, app: "Notes", title: "Bank"),
                       OpenWindow(id: 3, pid: 99, app: "OpenCam", title: "OpenCam")]
        var there: Set<CGWindowID> = [1, 2, 3]
        /// When a test says where they are. Else they lie apart.
        var placed: [PlacedWindow]?
        var changed: () -> Void = {}
        var chosen: HiddenApp?
        var answer = HideSystem.Answer.cancel
        var asked = 0, lists = 0

        var system: HideSystem {
            var system = HideSystem()
            system.apps = { self.apps }
            system.windows = { self.windows }
            system.there = {
                self.placed ?? self.windows.filter { self.there.contains($0.id) }.map {
                    PlacedWindow(id: $0.id, pid: $0.pid, frame: CGRect(x: Int($0.id) * 1000, y: 0, width: 800, height: 600), title: $0.title)
                }
            }
            system.watch = { self.changed = $0; return NSObject() }
            system.installed = { $0 == "com.apple.Passwords" }
            system.choose = { self.chosen }
            system.allowed = { true }
            system.question = { self.asked += 1; return self.answer }
            system.openList = { self.lists += 1 }
            return system
        }
    }

    private var suite = "", store = UserDefaults.standard
    private let mac = Mac()
    private var board = HideBoard()

    override func setUp() {
        suite = "hidden-" + UUID().uuidString
        store = UserDefaults(suiteName: suite)!
    }

    override func tearDown() { store.removePersistentDomain(forName: suite) }

    private func model(_ defaults: [HiddenApp] = [.init(id: "com.apple.Passwords", name: "Passwords"), .init(id: "com.1password.1password", name: "1Password")]) -> HiddenFromScreen {
        board = HideBoard()
        return HiddenFromScreen(store: store, board: board, system: mac.system, defaults: defaults, own: 99)
    }

    private let notes = HiddenApp(id: "com.apple.Notes", name: "Notes")

    func testPasswordManagersAreOnTheListFromTheStart() {
        let hidden = model()
        XCTAssertEqual(board.list.apps, ["com.apple.Passwords", "com.1password.1password"])
        XCTAssertEqual(hidden.apps.count, 2)
        let ids = HiddenFromScreen.passwordManagers.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testSavedAndReadBack() {
        model().hide(app: notes)
        let again = model()
        XCTAssertEqual(again.apps.map(\.name), ["Passwords", "1Password", "Notes"])
        XCTAssertTrue(board.list.hides(app: "com.apple.notes"))
    }

    func testADefaultTakenOffStaysOffAndANewOneComesIn() {
        let first = model()
        first.show(app: .init(id: "com.apple.Passwords", name: "Passwords"))
        XCTAssertEqual(model().apps.map(\.name), ["1Password"])
        // An update knows one more.
        let next = model([.init(id: "com.apple.Passwords", name: "Passwords"), .init(id: "com.bitwarden.desktop", name: "Bitwarden")])
        XCTAssertEqual(next.apps.map(\.name), ["1Password", "Bitwarden"])
        XCTAssertEqual(model([.init(id: "com.bitwarden.desktop", name: "Bitwarden")]).apps.map(\.name), ["1Password", "Bitwarden"])
    }

    func testAListTakenEmptyStaysEmpty() {
        let hidden = model()
        for app in hidden.apps { hidden.show(app: app) }
        XCTAssertEqual(model().apps, [])
    }

    func testABrokenOrNewerListNeverShowsEverything() {
        for raw: Any in ["not a list", Data([1, 2, 3]), ["version": 2, "rules": ["x"]], ["version": 1, "apps": "oops", "added": [String]()],
                         ["version": 2, "apps": [[String: String]](), "added": ["com.apple.Passwords", "com.1password.1password"]]] {
            store.set(raw, forKey: HiddenFromScreen.key)
            XCTAssertEqual(model().apps.map(\.name), ["Passwords", "1Password"], "\(raw)")
        }
        // What can be read stays, and nothing is written over what a newer version saved.
        let newer: [String: Any] = ["version": 2, "apps": [["id": "com.apple.Notes", "name": "Notes"], ["kind": "?"]], "added": [String]()]
        store.set(newer, forKey: HiddenFromScreen.key)
        XCTAssertEqual(model().apps.map(\.name), ["Notes", "Passwords", "1Password"])
        XCTAssertEqual((store.object(forKey: HiddenFromScreen.key) as? [String: Any])?["version"] as? Int, 2)
    }

    func testWindowsAreNotSaved() {
        let hidden = model()
        hidden.hide(window: mac.windows[1])
        XCTAssertEqual(board.list.windows, [2])
        XCTAssertEqual(model().windows, [])
        XCTAssertTrue(board.list.windows.isEmpty)
    }

    func testAClosedWindowLeaves() {
        let hidden = model()
        hidden.hide(window: mac.windows[1])
        hidden.prune()
        XCTAssertEqual(hidden.windows.map(\.id), [2])
        mac.there = [1, 3]
        hidden.prune()
        XCTAssertEqual(hidden.windows, [])
        XCTAssertTrue(board.list.windows.isEmpty)
    }

    // MARK: What goes with a hidden window

    private func at(_ id: CGWindowID, _ x: Double, _ width: Double = 800, title: String = "A", normal: Bool = true, on: Bool = true) -> PlacedWindow {
        .init(id: id, pid: 11, frame: CGRect(x: x, y: 0, width: width, height: 600), title: title, normal: normal, on: on)
    }

    /// Hides window 2, with window 4 of the same app lying over it.
    private func hideTwo() -> HiddenFromScreen {
        mac.placed = [at(2, 0), at(4, 100)]
        let hidden = model()
        hidden.hide(window: mac.windows[1])
        return hidden
    }

    func testAnotherTabStaysHidden() {
        let hidden = hideTwo()
        XCTAssertEqual(board.list.windows, [2])
        XCTAssertEqual(board.list.beside, [11: [4]], "Another window that was there already shows, also when it lies over it")
        // Command T: a new window in the same place, and the one before is off the screen.
        mac.placed = [at(2, 0, on: false), at(5, 0), at(4, 100)]
        board.look?()
        XCTAssertEqual(board.list.windows, [2, 5])
        XCTAssertEqual(hidden.said(HideScreen()), "2 hidden", "1Password and one window, not two")
        // Moved and made smaller, and then a third tab.
        mac.placed = [at(2, 0, on: false), at(5, 2000, 500), at(4, 100)]
        board.look?()
        mac.placed = [at(2, 0, on: false), at(5, 2000, 500, on: false), at(6, 2000, 500), at(4, 100)]
        board.look?()
        XCTAssertEqual(board.list.windows, [2, 5, 6])
        XCTAssertEqual(board.list.beside, [11: [4]])
        // The first tab is closed: the window is still there, and still hidden.
        mac.placed = [at(6, 2000, 500, title: "Third"), at(5, 2000, 500, on: false), at(4, 100)]
        board.look?()
        XCTAssertEqual(board.list.windows, [5, 6])
        XCTAssertEqual(hidden.windows.map(\.title), ["Third"])
        // Shown again, with every tab.
        hidden.show(window: 6)
        XCTAssertTrue(board.list.windows.isEmpty)
        XCTAssertTrue(board.list.beside.isEmpty)
    }

    /// Closed before the tab behind it was ever seen.
    func testTheTabBehindAClosedOneStaysHidden() {
        let hidden = hideTwo()
        board.look?()
        mac.placed = [at(7, 0, title: "Behind"), at(4, 100)]
        board.look?()
        XCTAssertEqual(board.list.windows, [7])
        XCTAssertEqual(hidden.windows.map(\.title), ["Behind"])
        mac.placed = [at(4, 100)]
        board.look?()
        XCTAssertTrue(board.list.windows.isEmpty)
    }

    func testSheetsAndMenusOfAHiddenWindowStayHidden() {
        let hidden = hideTwo()
        // A sheet on it, a menu that sticks out of it, and a menu and a window elsewhere.
        mac.placed = [at(2, 0), at(4, 100), at(5, 200, 400, title: ""), at(6, 700, 300, title: "", normal: false), at(7, 3000, 200, title: "", normal: false), at(8, 3000)]
        board.look?()
        XCTAssertEqual(board.list.windows, [2, 5, 6])
        XCTAssertEqual(board.list.beside, [11: [4, 7, 8]])
        XCTAssertEqual(hidden.said(HideScreen()), "2 hidden")
    }

    func testANewWindowOverAHiddenOneShowsOnceItIsMovedAway() {
        let hidden = hideTwo()
        mac.windows.append(.init(id: 5, pid: 11, app: "Notes", title: "New"))
        mac.placed = [at(2, 0), at(4, 100), at(5, 50)]
        hidden.look()
        XCTAssertEqual(board.list.windows, [2, 5])
        XCTAssertEqual(hidden.said(HideScreen()), "3 hidden")
        guard case let .menu(_, windows) = hidden.items(HideScreen())[1] else { return XCTFail() }
        XCTAssertEqual(titles(windows), ["Bank · Notes (on)", "New · Notes (on)", "Inbox · Mail"])
        mac.placed = [at(2, 0), at(4, 100), at(5, 2000)]
        board.look?()
        XCTAssertEqual(board.list.windows, [2])
        // Or by hand, right where it is.
        mac.placed = [at(2, 0), at(4, 100), at(9, 50)]
        board.look?()
        XCTAssertEqual(board.list.windows, [2, 9])
        hidden.show(window: 9)
        board.look?()
        XCTAssertEqual(board.list.windows, [2])
    }

    func testTwoHiddenWindowsKeepTheirOwnTabs() {
        mac.placed = [at(2, 0), at(4, 3000, 500)]
        let hidden = model()
        hidden.hide(window: mac.windows[1])
        hidden.hide(window: .init(id: 4, pid: 11, app: "Notes", title: "Other"))
        mac.placed = [at(2, 0, on: false), at(5, 0), at(4, 3000, 500, on: false), at(6, 3000, 500)]
        board.look?()
        XCTAssertEqual(board.list.windows, [2, 4, 5, 6])
        hidden.show(window: 2)
        XCTAssertEqual(board.list.windows, [4, 6])
        board.look?()
        XCTAssertEqual(board.list.windows, [4, 6])
    }

    func testCountIsOfWhatIsOpen() {
        let hidden = model()
        // 1Password's helper is running, Passwords is not.
        XCTAssertEqual(hidden.count, 1)
        hidden.hide(app: notes)
        XCTAssertEqual(hidden.count, 2)
        hidden.hide(window: mac.windows[0])
        XCTAssertEqual(hidden.count, 3)
        // A window of a hidden app isn't one thing more.
        hidden.hide(window: mac.windows[1])
        XCTAssertEqual(hidden.count, 3)
        mac.apps.removeAll { $0.pid == 11 }
        mac.there = [1, 3]
        mac.changed()
        XCTAssertEqual(hidden.count, 2)
    }

    func testAnAppThatOpensIsSaidToTheCaptures() {
        let hidden = model()
        var news: [HideBoard.News] = []
        let token = board.watch { news.append($0) }
        mac.apps.append(.init(pid: 20, id: "com.apple.Passwords", name: "Passwords", regular: false))
        mac.apps.append(.init(pid: 21, id: "com.apple.Safari", name: "Safari"))
        mac.changed()
        XCTAssertEqual(news, [.opened(20)])
        withExtendedLifetime((token, hidden)) {}
    }

    func testWhatCanBePicked() {
        let hidden = model()
        hidden.look()
        XCTAssertEqual(hidden.openApps.map(\.name), ["Mail", "Notes"])
        XCTAssertEqual(hidden.openWindows.map(\.id), [1, 2])
        hidden.hide(app: notes)
        XCTAssertEqual(hidden.openWindows.map(\.id), [1])
        XCTAssertEqual(hidden.hiddenApps.map(\.name), ["1Password", "Notes", "Passwords"])
        XCTAssertEqual(hidden.awayApps, [])
    }

    func testOnlyRealWindowsAreListed() {
        func window(_ id: Int, layer: Int = 0, title: String? = "A") -> [String: Any] {
            var w: [String: Any] = [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: 5, kCGWindowOwnerName as String: "App", kCGWindowLayer as String: layer]
            w[kCGWindowName as String] = title
            return w
        }
        XCTAssertEqual(HideSystem.windows([window(1), window(2, layer: 25), window(3, title: nil), window(4, title: "")]).map(\.id), [1])
    }

    private func titles(_ items: [HideItem]) -> [String] {
        items.map {
            switch $0 {
            case let .action(title, on, _): on ? "\(title) (on)" : title
            case let .menu(title, inside): "\(title) [\(titles(inside).joined(separator: ", "))]"
            case let .note(words): words
            case .line: "-"
            }
        }
    }

    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { item in
            if item.isSeparatorItem { return "-" }
            if let inside = item.submenu { return "\(item.title) [\(titles(inside).joined(separator: ", "))]" }
            return item.state == .on ? "\(item.title) (on)" : item.title
        }
    }

    func testTheSameItemsForSwiftUIAndAppKit() {
        let hidden = model()
        hidden.hide(window: mac.windows[0])
        let menu = NSMenu()
        hidden.add(HideScreen(), to: menu)
        let want = ["Hide an App [1Password (on), Passwords (on), Mail, Notes, -, Choose Another App...]",
                    "Hide a Window [Inbox · Mail (on), Bank · Notes]", "-", "Hidden Apps Settings..."]
        XCTAssertEqual(titles(hidden.items(HideScreen())), want)
        XCTAssertEqual(titles(menu), want)
        let present = NSMenu()
        hidden.addSubmenu(to: present)
        XCTAssertEqual(present.items.map(\.title), ["Hide from Screen"])
        XCTAssertEqual(present.items[0].submenu.map(titles), want)
    }

    func testALongListAndALongTitleStayUsable() {
        mac.apps = (0..<30).map { OpenApp(pid: 100 + $0, id: "com.example.app\($0)", name: "App \($0)") }
        mac.windows = [OpenWindow(id: 1, pid: 100, app: "App 0", title: String(repeating: "long ", count: 30))]
        let hidden = model([])
        hidden.look()
        guard case let .menu(_, apps) = hidden.items(HideScreen())[0], case let .menu(_, windows) = hidden.items(HideScreen())[1],
              case let .menu(more, rest) = apps[HiddenFromScreen.most] else { return XCTFail() }
        XCTAssertEqual(more, "More")
        XCTAssertEqual(rest.count, HiddenFromScreen.most + 1)
        guard case let .action(title, _, _) = windows[0] else { return XCTFail() }
        XCTAssertTrue(title.hasSuffix("... · App 0"))
        XCTAssertLessThanOrEqual(title.count, HiddenFromScreen.longest + " · App 0".count)
    }

    func testOneWindowOrAppShowsWhatWasPicked() {
        let hidden = model()
        hidden.hide(app: notes)
        let shared = HideScreen(whole: false, picked: "com.apple.Notes")
        XCTAssertEqual(titles(hidden.items(shared)), ["You picked Notes, so it shows, also while it is on your hidden list.",
                                                       "Hiding works when you share a whole monitor.", "-", "Hidden Apps Settings..."])
        XCTAssertNil(hidden.said(shared))
        XCTAssertNil(hidden.note(picked: "com.apple.mail"))
        XCTAssertEqual(hidden.note(window: 2), "You picked Notes, so it shows, also while it is on your hidden list.")
        XCTAssertNil(hidden.note(window: 1))
        hidden.hide(window: mac.windows[0])
        XCTAssertEqual(hidden.note(window: 1), "You picked a window you had hidden, so it shows.")
    }

    func testNothingIsCalledHiddenUnlessItIs() {
        let hidden = model()
        XCTAssertEqual(hidden.said(HideScreen()), "1 hidden")
        XCTAssertEqual(hidden.said(HideScreen(hidesNow: false)), "Nothing is hidden")
        for app in hidden.apps { hidden.show(app: app) }
        XCTAssertNil(hidden.said(HideScreen(hidesNow: false)))
        XCTAssertNil(hidden.said(HideScreen()))
    }

    func testShareAnywayIsKept() {
        let hidden = model()
        var answers: [Bool] = []
        hidden.ask { answers.append($0) }
        mac.answer = .list
        hidden.ask { answers.append($0) }
        XCTAssertEqual(mac.lists, 1)
        mac.answer = .anyway
        hidden.ask { answers.append($0) }
        mac.answer = .cancel
        hidden.ask { answers.append($0) }
        XCTAssertEqual(answers, [false, false, true, true])
        XCTAssertEqual(mac.asked, 3)
    }

    /// Two monitors ask, the second one while the question is up.
    func testOneQuestionAnswersEveryMonitor() {
        var system = mac.system, answers: [Bool] = [], asked = 0
        var hidden: HiddenFromScreen?
        system.question = {
            asked += 1
            hidden?.ask { answers.append($0) }
            return .cancel
        }
        hidden = HiddenFromScreen(store: store, board: board, system: system, defaults: [], own: 99)
        hidden?.ask { answers.append($0) }
        XCTAssertEqual(answers, [false, false])
        XCTAssertEqual(asked, 1)
    }

    func testChooseAnotherApp() {
        let hidden = model()
        hidden.run(.chooseApp)
        XCTAssertEqual(hidden.apps.count, 2)
        mac.chosen = .init(id: "com.example.bank", name: "Bank")
        hidden.run(.chooseApp)
        hidden.run(.chooseApp)
        XCTAssertEqual(hidden.apps.map(\.name), ["Passwords", "1Password", "Bank"])
    }

    // MARK: Pictures

    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    private func shot(_ view: some View, _ size: CGSize, _ name: String, _ folder: URL) async throws {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// Pictures when RECORDER_SHOTS names a folder. Drawn in memory.
    func testShots() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { return }
        let folder = URL(fileURLWithPath: path)
        let hidden = model()
        hidden.hide(app: notes)
        let ground = LinearGradient(colors: [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom)
        for width in [340.0, 250.0] {
            let lines = VStack(spacing: 10) {
                HideLine(name: "Built-in Retina Display", recording: true, said: "2 hidden", items: hidden.items(HideScreen()), hidden: hidden)
                HideLine(name: "Studio Display", recording: false, said: "2 hidden", items: hidden.items(HideScreen()), hidden: hidden)
                HideLine(name: "Main monitor", recording: false, said: nil, items: hidden.items(HideScreen()), hidden: hidden)
                HideLine(name: "Built-in Retina Display", recording: true, said: "Nothing is hidden", items: hidden.items(HideScreen(hidesNow: false)), hidden: hidden)
                HideLine(name: "Bank of Somewhere, your accounts and cards", recording: true, said: nil, note: hidden.note(picked: notes.id),
                         items: hidden.items(HideScreen(whole: false)), hidden: hidden)
            }
            .padding(14).frame(maxHeight: .infinity).background(ground).foregroundStyle(.white)
            try await shot(lines, CGSize(width: width, height: 290), "hide-lines-\(Int(width))", folder)
        }
        let pills = VStack(alignment: .leading, spacing: 10) {
            ForEach(Array([(true, "2 hidden" as String?, false), (false, "2 hidden", false), (false, nil, false), (true, "Nothing is hidden", false), (true, "2 hidden", true)].enumerated()), id: \.offset) { _, one in
                PillFace {
                    HideIcon(recording: one.0)
                    if !one.2 { Text("Screen") }
                    if let said = one.1 { Text(one.2 ? "2" : said).foregroundStyle(.quiet) }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(ground).foregroundStyle(.white)
        try await shot(pills, CGSize(width: 260, height: 210), "hide-pill", folder)
        for app in HiddenFromScreen.passwordManagers { hidden.hide(app: app) }
        for width in [640.0, 560.0] {
            let settings = Form { HiddenAppsSettings(hidden: hidden, howTo: {}) }.padding(24).frame(width: width).frame(maxHeight: .infinity).background(ground).foregroundStyle(.white).buttonStyle(.pill)
            try await shot(settings, CGSize(width: width, height: 220), "hide-settings-\(Int(width))", folder)
        }
    }
}
