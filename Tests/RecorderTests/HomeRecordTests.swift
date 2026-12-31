import AppKit
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder

/// Home with the camera on, and a take that is recorded right there. A made-up camera, drawn in memory: nothing is on the screen.
@MainActor
final class HomeRecordTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!, window: NSWindow?
    private var was: [(String, Any?)] = []
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentMonitors", "presentView", "faceShape"]
    private let size = CGSize(width: 1280, height: 800)

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        d.set(AfterStop.stay.rawValue, forKey: AfterStop.key)
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-record-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        engine.movies = []
        for n in 1...3 { engine.movies.append(try await DrawnTakes.make(dir, n, title: "x", wide: true, seconds: 2)) }
        engine.turnOn()
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(200))
        model.putBack()
        model.closeEditor()
        window?.contentView = nil
        window?.close()
        for (key, value) in was { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<600 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what) \(model.problem ?? "")")
    }

    private func settle() async throws {
        window?.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(450))
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    private func open() async throws {
        let host = NSHostingView(rootView: MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        self.window = window
        try await settle()
    }

    private var holder: PreviewHost? { model.preview.superview as? PreviewHost }

    /// The take runs, and everything says Home.
    private func filming(_ step: String, line: UInt = #line) {
        XCTAssertTrue(model.filmsAtHome, step, line: line)
        XCTAssertTrue(model.previewAtHome, step, line: line)
        XCTAssertEqual(model.room, .record, step, line: line)
        XCTAssertEqual(model.sidebarRoom, .home, step, line: line)
    }

    private func backHome(_ step: String, line: UInt = #line) {
        XCTAssertFalse(model.filmsAtHome, step, line: line)
        XCTAssertEqual(model.room, .home, step, line: line)
        XCTAssertEqual(model.sidebarRoom, .home, step, line: line)
        XCTAssertTrue(model.cameraOn, step, line: line)
    }

    private func start() async throws {
        model.room = .home
        model.recordFromHome()
        try await wait("the take") { self.model.isTaking }
    }

    private func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) -> Bool {
        model.act(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                   characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }

    // MARK: The camera

    func testWhenHomeWakesTheCamera() {
        func wakes(onHome: Bool = true, resting: Bool = false, allowed: Bool = true, screen: Bool = false,
                   chosen: String? = "a", there: [String] = ["a"], on: Bool = false, declined: Bool = false) -> Bool {
            AppModel.shouldWakeAtHome(onHome: onHome, resting: resting, allowed: allowed, screenRecording: screen, chosen: chosen, there: there, on: on, declined: declined)
        }
        XCTAssertTrue(wakes())
        XCTAssertFalse(wakes(onHome: false))
        XCTAssertFalse(wakes(resting: true), "Hidden, a take open, or away for two minutes")
        XCTAssertFalse(wakes(allowed: false))
        XCTAssertFalse(wakes(screen: true))
        XCTAssertFalse(wakes(chosen: nil))
        XCTAssertFalse(wakes(chosen: "b"), "Chosen, but not plugged in")
        XCTAssertFalse(wakes(on: true))
        XCTAssertFalse(wakes(declined: true))
    }

    func testTheCameraComesOnWithHomeAndStaysOffOnceTurnedOff() async throws {
        model.wakesAtHome = true
        engine.turnOff()
        model.restCamera(asked: true)
        model.go(.record)
        XCTAssertFalse(model.cameraOn)
        // Set directly: the sidebar only offers Home with something in the person's folders.
        model.room = .home
        try await wait("on at Home") { self.model.cameraOn }
        // A page that doesn't film turns it off, and Home turns it on again.
        model.go(.cutting)
        XCTAssertFalse(model.cameraOn)
        model.room = .home
        try await wait("on again") { self.model.cameraOn }
        // Turned off on Home: it stays off, however Home is come back to.
        model.declinePreview()
        XCTAssertFalse(model.cameraOn)
        model.wakeAtHome()
        model.go(.cutting)
        model.room = .home
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(model.cameraOn, "Declined stays declined")
        // Chosen again, it is wanted again.
        model.choosePreviewCamera("camera")
        XCTAssertTrue(model.cameraOn)
        model.go(.cutting)
        model.room = .home
        try await wait("wanted again") { self.model.cameraOn }
    }

    func testClosingTheTakeOverHomeWakesIt() async throws {
        model.wakesAtHome = true
        model.room = .home
        let edit = EditorModel(await TakeLibrary.item(engine.movies[0]))
        model.use(edit)
        XCTAssertFalse(model.cameraOn, "A take is open")
        model.wakeAtHome()
        XCTAssertFalse(model.cameraOn)
        model.closeEditor()
        try await wait("on") { self.model.cameraOn }
    }

    // MARK: Recording

    func testRecordStaysOnHomeWithTheSameView() async throws {
        model.room = .home
        model.library.reload()
        try await wait("the takes") { self.model.library.takes.count == 3 }
        try await open()
        let before = try XCTUnwrap(holder)
        XCTAssertTrue(before.home)
        let small = model.preview.bounds.height
        model.recordFromHome()
        try await wait("the take") { self.model.isTaking }
        filming("recording")
        try await settle()
        XCTAssertTrue(holder === before, "The picture never moved to another view")
        XCTAssertGreaterThan(model.preview.bounds.height, small + 50, "It grew into the room that was freed")
        model.stop()
        try await wait("saved for review") { !self.model.hasTake && self.model.finishTake != nil }
        let saved = try XCTUnwrap(model.finishTake)
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.movie.path))
        XCTAssertNil(model.edit)
        model.completeTake(saved)
        XCTAssertNil(model.finishTake)
        XCTAssertEqual(model.savedTake?.movie, saved.movie)
        backHome("after Stop")
        model.savedTake = nil  // its line takes room of its own
        try await settle()
        XCTAssertTrue(holder === before)
        XCTAssertEqual(model.preview.bounds.height, small, accuracy: 2)
    }

    func testStopOpensTheTakeWhenSettingsSaysSo() async throws {
        UserDefaults.standard.set(AfterStop.open.rawValue, forKey: AfterStop.key)
        model.afterStop = .open
        try await start()
        filming("recording")
        model.stop()
        try await wait("the editor") { self.model.edit != nil }
        XCTAssertEqual(model.room, .cutting)
        XCTAssertFalse(model.filmsAtHome)
    }

    func testCancelIsBackOnHomeWithPutItBack() async throws {
        try await start()
        let movie = try XCTUnwrap(model.liveMovie)
        XCTAssertTrue(key("\u{7f}", 51, .command))
        XCTAssertEqual(model.ending?.why, .cancel, "It asks, and goes on")
        filming("asking")
        model.endAnyway()
        try await wait("cancelled") { !self.model.hasTake }
        backHome("after Cancel")
        XCTAssertNotNil(model.trashed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: movie.path))
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path))
    }

    func testRestartStaysInPlace() async throws {
        try await start()
        XCTAssertTrue(key("r", 15, .command))
        XCTAssertEqual(engine.started, 1, "It asks, and goes on")
        model.endAnyway()
        try await wait("the next try") { self.engine.started == 2 && self.model.isTaking }
        filming("restarted")
    }

    func testKeysWorkAsInRecord() async throws {
        try await start()
        XCTAssertTrue(key(" ", 49))
        XCTAssertEqual(model.state, .paused)
        XCTAssertTrue(model.pausedHere)
        filming("paused")
        XCTAssertTrue(key("\r", 36))
        XCTAssertEqual(model.state, .recording)
        XCTAssertTrue(key("m", 46))
        XCTAssertTrue(model.muted)
        XCTAssertTrue(key(".", 47, .command))
        try await wait("stopped") { !self.model.hasTake }
        backHome("after Cmd .")
    }

    func testOpenInRecordLeavesTheTakeRunning() async throws {
        model.room = .home
        try await open()
        try await start()
        model.go(.home)
        filming("Home is where you are")
        XCTAssertNil(model.flash)
        // The button, and the sidebar's Record.
        model.go(.record)
        XCTAssertFalse(model.filmsAtHome)
        XCTAssertFalse(model.previewAtHome)
        XCTAssertEqual(model.sidebarRoom, .record)
        XCTAssertTrue(model.isTaking)
        XCTAssertEqual(engine.started, 1)
        try await settle()
        XCTAssertEqual(holder?.home, false, "Record has the picture")
    }

    func testTheFullPictureAndTheScriptAreRecords() async throws {
        try await start()
        XCTAssertTrue(key("t", 17))
        XCTAssertFalse(model.filmsAtHome)
        XCTAssertTrue(model.isTaking)
    }

    func testPresentDuringItIsTheSameTake() async throws {
        let present = model.present
        let monitor = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
        present.there = { [monitor] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] _ in model.scene.screen.onChange?(monitor.frame.size, nil) }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
        defer { present.menu.present = nil }
        try await start()
        present.press()
        try await wait("presenting") { present.isOn }
        filming("presenting")
        XCTAssertEqual(engine.started, 1)
        model.stop()
        try await wait("stopped") { !self.model.hasTake && present.phase == .off }
        backHome("after a presented take")
    }

    func testATakeThatEndsByItselfAsksInRecord() async throws {
        try await start()
        engine.end("The camera was unplugged.")
        try await wait("ended") { !self.model.hasTake }
        XCTAssertFalse(model.filmsAtHome)
        XCTAssertEqual(model.room, .record)
        XCTAssertTrue(model.canRecoverTake)
        // From Home, Record asks about it there.
        model.go(.home)
        model.recordFromHome()
        XCTAssertEqual(engine.started, 1)
    }

    func testATakeThatCantStartSaysWhyOnHome() {
        model.room = .home
        engine.movies = []
        model.recordFromHome()
        XCTAssertFalse(model.filmsAtHome)
        XCTAssertEqual(model.room, .home)
        XCTAssertNotNil(model.problem)
    }

    // MARK: Which takes

    private let now = ISO8601DateFormatter().date(from: "2026-12-28T15:00:00Z")!

    private func take(_ name: String, hoursAgo: Double, edited: Double? = nil, partOf: String? = nil) -> TakeItem {
        var t = TakeItem(name: name, movie: URL(fileURLWithPath: "/tmp/\(name).mov"), wav: nil, project: nil, title: name, date: now - hoursAgo * 3600,
                         length: 75, bytes: 0, width: 1280, height: 720, marks: [], cuts: 0, stars: 0, partOf: partOf)
        t.editedAt = edited.map { now - $0 * 3600 }
        return t
    }

    func testTheLastEditedTakesComeFirst() {
        let all = [take("new", hoursAgo: 1), take("old edit", hoursAgo: 100, edited: 2), take("older edit", hoursAgo: 90, edited: 50),
                   take("last edit", hoursAgo: 80, edited: 1), take("part", hoursAgo: 1, edited: 0, partOf: "a")]
        let picked = HomeTakes.pick(all, now: now)
        XCTAssertEqual(picked.title, "Last edited")
        XCTAssertEqual(picked.row.map(\.name), ["last edit", "old edit"], "Two, the last edit first")
        XCTAssertEqual(picked.takes.map(\.name), ["last edit", "old edit", "new", "older edit"], "The cards are filled with the newest")
        XCTAssertEqual(picked.row.map(HomeTakes.verb), ["Open", "Open"])
        XCTAssertTrue(picked.edited)
        XCTAssertEqual(HomeTakes.pick([take("new", hoursAgo: 1), take("only", hoursAgo: 40, edited: 3)], now: now).row.map(\.name), ["only"])
        XCTAssertFalse(HomeTakes.hidesLine(picture: true, edited: true, needsYou: 0, toReview: 0, uncutToday: 2))
        let none = HomeTakes.pick([take("a", hoursAgo: 1), take("b", hoursAgo: 2)], now: now)
        XCTAssertEqual(none.row, none.takes)
        XCTAssertFalse(none.edited)
    }

    func testOnlyATakeSomebodyEditedCountsAsEdited() async throws {
        let movie = engine.movies[0]
        let fresh = await TakeLibrary.item(movie)
        XCTAssertNil(fresh.editedAt)
        // What a new take gets by itself, such as the default sound, is not an edit.
        var edit = try Edit.load(for: movie)
        edit.timeline = Timeline(marks: [], splits: [], removed: [])
        try edit.save(for: movie)
        let settled = await TakeLibrary.item(movie)
        XCTAssertNil(settled.editedAt)
        edit.step("Cut")
        try edit.save(for: movie)
        let edited = await TakeLibrary.item(movie)
        XCTAssertEqual(try XCTUnwrap(edited.editedAt).timeIntervalSinceNow, 0, accuracy: 60)
    }

    // MARK: Pictures, when RECORDER_SHOTS names a folder

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        Look.shared.pick(.dusk)
        // An edited take or two, for the row.
        for movie in engine.movies.prefix(2) {
            var edit = try Edit.load(for: movie)
            edit.title = movie == engine.movies[0] ? "Why I weigh my water" : "A morning without a phone"
            edit.step("Cut")
            try edit.save(for: movie)
        }
        let takes = engine.movies
        engine.movies = [try await DrawnTakes.make(dir, 4, title: "live", wide: true, seconds: 2)]
        model.library.reload()
        try await wait("the takes") { self.model.library.takes.count >= takes.count && self.model.library.pictures.count >= takes.count }
        model.room = .home
        model.meter.update(peak: -14, rms: -24)
        let sizes = [("large", CGSize(width: 1440, height: 900)), ("small", Fit.smallest)]
        for (name, size) in sizes {
            try await StartShots.save(StartShots.window(model, size).environment(\.colorScheme, .dark), size, "home-on-\(name)", out)
        }
        model.recordFromHome()
        try await wait("the take") { self.model.isTaking }
        for (name, size) in sizes {
            try await StartShots.save(StartShots.window(model, size).environment(\.colorScheme, .dark), size, "home-recording-\(name)", out)
        }
        model.togglePause()
        model.toggleMute()
        try await StartShots.save(StartShots.window(model, Fit.smallest).environment(\.colorScheme, .dark), Fit.smallest, "home-paused-muted-small", out)
    }
}
