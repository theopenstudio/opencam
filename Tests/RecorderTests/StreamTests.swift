import AppKit
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest

/// Presenting with people in it, with a made-up camera, monitors and call server. Nothing is on the screen, and nothing goes out.
@MainActor
final class StreamTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!, page: CallPage!
    private var was: [(String, Any?)] = []
    private var copied: [String] = []
    private let keys = ["recordingsFolder", "project", "projectBeforeRoom", "frame", "screenFill", AfterStop.key, "afterTake", StudioSettings.fullKey]
    private var present: PresentModel { model.present }
    private var rooms: RoomsModel { model.rooms }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1600), room: CGRect(x: 1920, y: 0, width: 2560, height: 1575))

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("stream-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3), try await DrawnTakes.make(dir, 2, title: "y", wide: true, seconds: 3)]
        engine.turnOn()

        let folder = dir.appendingPathComponent("page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        page = try XCTUnwrap(CallPage(files: folder))
        let call = model.call
        call.isAdded = { true }
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.hasSecret = { true }
        call.ask = { _ in }
        call.makePage = { [unowned self] _ in page }
        rooms.read = { _ in nil }
        copied = []
        rooms.copyText = { [unowned self] in copied.append($0) }

        present.there = { [unowned self] in [one, two] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] id in
            await Task.yield()
            model.scene.screen.onChange?([one, two].first { $0.id == id }!.frame.size, nil)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            capture.onChange?([one, two].first { $0.id == id }!.frame.size, nil)
        }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        rooms.leave()
        rooms.watch(false)
        model.call.leave()
        await model.call.settled()
        model.putBack()
        model.closeEditor()
        present.menu.present = nil
        SnippetModel.shared.pose(.idle)
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        for key in ["presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay"] { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine, page) = (nil, nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    /// Leaving keeps the default link. Closing it requires a new one.
    func testFromRecordItOpensARoomOfItsOwn() throws {
        XCTAssertTrue(model.openStream())
        let first = try XCTUnwrap(rooms.now)
        XCTAssertEqual(first.name, "Studio")
        XCTAssertNil(first.room.stream)
        XCTAssertTrue(model.inPodcast)
        XCTAssertFalse(model.inLobby)
        XCTAssertTrue(model.isStreaming)
        XCTAssertEqual(model.library.current, "Studio")
        XCTAssertEqual(copied.count, 1)
        // Again, while in it: only the link.
        XCTAssertTrue(model.openStream())
        model.copyStreamLink()
        XCTAssertEqual(copied, [copied[0], copied[0], copied[0]])
        rooms.leave()
        XCTAssertNil(model.library.current)
        model.room = .record
        XCTAssertTrue(model.openStream())
        XCTAssertEqual(rooms.here, first.id)
        XCTAssertEqual(copied.last, copied.first)
        XCTAssertEqual(rooms.all.count, 1)
    }

    func testPresenterModeWithNoTakeSharesInTheRoomAndEndsWithTheCall() async throws {
        XCTAssertTrue(model.openStream())
        try await wait("live") { self.model.call.isLive }
        present.start(on: [one])
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(engine.started, 0)
        XCTAssertNotNil(present.liveSource, "What guests are sent")
        XCTAssertNotNil(model.scene.screenSize)
        model.call.leave()
        try await wait("off") { !self.present.isOn }
        XCTAssertFalse(present.isAway)
        XCTAssertNil(model.scene.screenSize)
        XCTAssertEqual(engine.started, 0)
    }

    func testInTheMiddleOfATakeItIsTheSameTake() async throws {
        try model.library.addProject("Mine")
        model.record()
        let files = try XCTUnwrap(engine.currentFiles)
        engine.currentTime = 2
        XCTAssertTrue(model.openStream())
        XCTAssertEqual(engine.started, 1)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(model.room, .podcast)
        XCTAssertTrue(model.inPodcast)
        XCTAssertFalse(model.inLobby)
        XCTAssertEqual(rooms.now?.name, "Studio")
        XCTAssertEqual(model.library.current, "Mine", "The take stays where it began")
        // The call joined it, from where it is now.
        XCTAssertEqual(model.call.parts(of: files.baseName).map(\.start), [2])
        let events = rooms.now?.room.events ?? []
        XCTAssertEqual(events.last { $0.kind == "record" }?.take, files.baseName)
        model.stop()
        try await wait("saved") { !self.model.hasTake }
        XCTAssertEqual(Take.load(for: files.movie)?.podcast, true)
        rooms.leave()
        XCTAssertEqual(model.library.current, "Mine")
    }

    func testAPausedTakeStaysPausedAndIsJoinedWithResume() throws {
        model.record()
        let files = try XCTUnwrap(engine.currentFiles)
        model.togglePause()
        XCTAssertTrue(model.openStream())
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.call.parts(of: files.baseName).count, 0)
        engine.currentTime = 4
        model.togglePause()
        XCTAssertEqual(model.call.parts(of: files.baseName).map(\.start), [4])
    }

    func testWithoutCallsNothingChanges() throws {
        model.call.hasSecret = { false }
        model.record()
        let files = engine.currentFiles
        XCTAssertFalse(model.openStream())
        XCTAssertEqual(model.problem, model.streamMissing)
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(model.room, .record)
        XCTAssertFalse(model.inPodcast)
        XCTAssertNil(rooms.here)
        XCTAssertTrue(copied.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: Package.url("Studio", in: dir).path))
    }

    func testNotDuringAQuickRecording() {
        SnippetModel.shared.pose(.recording)
        XCTAssertFalse(model.openStream())
        XCTAssertNil(rooms.here)
        XCTAssertNotNil(model.problem)
    }

    func testWithFiveRoomsOpenItSaysSoAndNothingChanges() throws {
        rooms.reload()
        for _ in 0..<CallRoom.most { try rooms.create() }
        XCTAssertFalse(model.openStream())
        XCTAssertEqual(model.problem, RoomsModel.fullWords)
        XCTAssertNil(rooms.here)
        XCTAssertEqual(rooms.active.count, CallRoom.most)
        XCTAssertTrue(copied.isEmpty)
    }

    func testAGuestKeepsTheMonitorThatShows() async throws {
        let scene = model.scene
        scene.podcast = true
        scene.screen.onChange?(one.frame.size, nil)
        let n = try await scene.addMonitor { $0.onChange?(self.two.frame.size, nil) }
        scene.use(SceneLayout().arranged(.round, has: [.me, .screen(n)], main: .screen(n), .native))
        XCTAssertEqual(scene.scene.mainScreen, .screen(n))
        scene.linkedChanged(["guest-a"])
        XCTAssertTrue(scene.scene.shows(.guest("guest-a")))
        XCTAssertTrue(scene.scene.shows(.screen(n)))
        XCTAssertFalse(scene.scene.shows(.screen(0)))
        // It goes, and no card of it is left.
        scene.screen.onChange?(nil, nil)
        scene.removeMonitor(n)
        XCTAssertFalse(scene.scene.shownCards.contains(where: \.isScreen))
        XCTAssertTrue(scene.scene.shows(.guest("guest-a")))
    }

    func testGuestsSeeTheMonitorYouAreOnAndOnlyThatOneIsWatched() async throws {
        XCTAssertTrue(model.openStream())
        var mouse = CGPoint(x: 10, y: 10), now = 0.0
        present.mouse = { mouse }
        present.now = { now }
        present.start(on: [one, two])
        try await wait("presenting") { self.present.isOn }
        XCTAssertIdentical(model.watched, model.scene.screen)
        mouse = CGPoint(x: 2000, y: 10)
        present.look()
        now = 2
        present.look()
        XCTAssertEqual(present.liveSource, .screen(1))
        model.shareAgain()
        XCTAssertIdentical(model.watched, model.scene.monitors[1])
        present.back()
        XCTAssertNil(model.watched)
    }

    func testPresenterUsesOnlySourcesAddedThroughTheStudioPicker() async throws {
        XCTAssertTrue(model.openStream())
        present.requestPresenter()
        XCTAssertFalse(present.choosing)
        XCTAssertNil(model.watched)

        model.scene.ask = { capture in
            capture.onChange?(CGSize(width: 800, height: 600), nil)
            capture.onPicked?(.init(app: "example.window", title: "Window"))
        }
        model.scene.addScreen()
        present.requestPresenter()
        XCTAssertTrue(present.choosing)
        present.useStudioSources([.screen(0)])
        try await wait("presenting the selected window") { self.present.isOn }
        XCTAssertEqual(present.liveSource, .screen(0))

        await model.scene.addDisplays([two.id]) { capture, _ in
            capture.onChange?(CGSize(width: 1600, height: 900), nil)
        }
        XCTAssertEqual(model.scene.shared, [.screen(0), .screen(1)])
        present.pin(.screen(0))
        model.shareAgain()
        XCTAssertIdentical(model.watched, model.scene.screen)
        present.pin(.me)
        model.shareAgain()
        XCTAssertEqual(present.pinnedSource, .me)
        XCTAssertNil(model.watched)
        present.back()
    }

    func testPinningTheCameraDoesNotLeakTheFirstDisplay() async throws {
        XCTAssertTrue(model.openStream())
        present.start(on: [one, two])
        try await wait("presenting") { self.present.isOn }
        present.pin(.me)
        model.shareAgain()
        XCTAssertEqual(present.pinnedSource, .me)
        XCTAssertNil(model.watched)
        XCTAssertNotNil(model.scene.capture(of: .screen(0)))
        XCTAssertNotNil(model.scene.capture(of: .screen(1)))
        present.pin(.screen(1))
        model.shareAgain()
        XCTAssertIdentical(model.watched, model.scene.monitors[1])
        present.back()
    }

    func testARecordingFromAnotherProjectIsFound() throws {
        XCTAssertTrue(model.openStream())
        try model.library.addProject("Mine", open: false)
        let movie = Package.url("Mine", in: dir).appendingPathComponent("media/REC_20261228_120000.mov")
        try FileManager.default.createDirectory(at: movie.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: movie)
        XCTAssertEqual(model.call.findTake("REC_20261228_120000")?.standardizedFileURL, movie.standardizedFileURL)
        XCTAssertNil(model.call.findTake("REC_20261228_120001"))
        // The room's own comes first.
        let own = Package.url("Studio", in: dir).appendingPathComponent("media/REC_20261228_120000.mov")
        try FileManager.default.createDirectory(at: own.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([2]).write(to: own)
        XCTAssertEqual(model.call.findTake("REC_20261228_120000")?.standardizedFileURL, own.standardizedFileURL)
    }

    /// Present in a room of the Studio is for the people who are there: no other room is opened, and nothing refuses.
    func testPresentingFromAStudioRoomKeepsThatRoomAndItsPeople() async throws {
        model.go(.podcast)
        let id = try rooms.create("Show")
        model.enterRoom(id)
        model.call.admit("guest-a")
        page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: "guest-a", name: "Ana")])))
        XCTAssertNil(present.inTheWay, "In the Studio, during a call")
        XCTAssertTrue(model.openStream())
        XCTAssertEqual(rooms.here, id)
        XCTAssertEqual(rooms.all.count, 1)
        present.start(on: [one])
        try await wait("presenting") { self.present.phase == .on }
        XCTAssertEqual(rooms.here, id)
        XCTAssertEqual(rooms.all.count, 1)
        XCTAssertEqual(model.call.cards, ["guest-a"])
        XCTAssertNil(model.problem)
    }

    private func arrive(_ names: [String]) async throws {
        for name in names { model.call.admit("guest-\(name)") }
        page.onMessage?(.state(.init(room: .connected, guests: names.map { CallGuest(id: "guest-\($0)", name: $0) })))
        try await Task.sleep(for: .milliseconds(80))
    }

    /// The whole way, with every part the real one: Stream, two people, a third in the middle, and Stop.
    func testAWholeStream() async throws {
        present.there = { [unowned self] in [one] }
        present.press(streams: true)
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(engine.started, 0, "Nothing is recorded until Record")
        XCTAssertNil(model.problem)
        XCTAssertNotNil(rooms.here)
        XCTAssertEqual(copied.count, 1)
        XCTAssertEqual(present.door, .copied)
        present.record()
        XCTAssertTrue(model.isTaking)
        XCTAssertEqual(engine.started, 1)
        XCTAssertTrue(model.scene.scene.shows(.screen(0)))
        XCTAssertEqual(present.shownView, .over)
        XCTAssertTrue(model.watched === model.scene.screen, "Whoever joins sees the monitor")
        let view = try XCTUnwrap(model.call.page?.view)
        XCTAssertTrue(view.superview === present.windows.guestView, "The page is in the window that isn't hidden")

        engine.currentTime = 1
        try await arrive(["a", "b"])
        XCTAssertEqual(present.guestIDs, ["guest-a", "guest-b"])
        XCTAssertEqual(present.row.circles.count, 2)
        XCTAssertEqual(present.shownView, .over)
        engine.currentTime = 2
        try await arrive(["a", "b", "c"])
        XCTAssertEqual(present.row.circles.count, 3)
        let cards = model.scene.scene.shownCards
        for card in [CardSource.me, .screen(0), .guest("guest-a"), .guest("guest-b"), .guest("guest-c")] { XCTAssertTrue(cards.contains(card), "\(card)") }
        for view in PresentView.allCases {
            present.setView(view)
            try await Task.sleep(for: .milliseconds(30))
            XCTAssertEqual(present.shownView, view)
        }
        present.setView(.over)
        model.preview.layout()
        XCTAssertTrue(view.superview === present.windows.guestView, "Nobody takes the page while it is presented")

        let files = try XCTUnwrap(engine.currentFiles)
        model.stop()
        try await wait("saved") { !self.model.hasTake }
        XCTAssertTrue(present.isOn, "The people are still there")
        XCTAssertEqual(present.door, .done("Saved"))
        XCTAssertTrue(view.superview === present.windows.guestView)
        present.back()
        try await wait("off") { !self.present.isAway }
        XCTAssertFalse(view.superview === present.windows.guestView)
        let take = try XCTUnwrap(Take.load(for: files.movie))
        XCTAssertEqual(take.podcast, true)
        XCTAssertNotNil(rooms.here, "People are still in the stream after the take")
    }

    /// What a guest writes is on your monitor, and in a file beside the take.
    func testTheChatIsOnTheMonitorAndBesideTheTake() async throws {
        present.there = { [unowned self] in [one] }
        present.press(streams: true)
        try await wait("presenting") { self.present.isOn }
        present.record()
        try await arrive(["a"])
        let movie = try XCTUnwrap(engine.currentFiles?.movie)
        model.floating.minimize()
        XCTAssertFalse(present.chatUp)
        engine.currentTime = 5
        page.onMessage?(.chat(guest: "guest-a", text: "Can you zoom in?", only: false))
        try await wait("said by the pill") { self.present.door == .message(from: "guest-a", name: self.model.call.name(of: "guest-a"), text: "Can you zoom in?") }
        XCTAssertFalse(present.chatUp)
        engine.currentTime = 7
        XCTAssertTrue(model.floating.send("Sure"))
        model.stop()
        try await wait("saved") { !self.model.hasTake }
        let lines = try XCTUnwrap(ChatTrack.load(for: movie)?.lines)
        XCTAssertEqual(lines.map(\.text), ["Can you zoom in?", "Sure"])
        XCTAssertEqual(lines.map(\.t), [5, 7], "The time in the take")
        XCTAssertEqual(lines.map(\.from), ["guest-a", nil])
    }

    /// Somebody is asked in while you already present.
    func testJoiningInTheMiddleKeepsTheTakeAndTheView() async throws {
        present.start(on: [one])
        try await wait("presenting") { self.present.isOn }
        present.record()
        let files = try XCTUnwrap(engine.currentFiles)
        XCTAssertFalse(model.isStreaming)
        engine.currentTime = 3
        present.invite()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(model.isStreaming)
        XCTAssertEqual(present.door, .copied)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(engine.started, 1)
        XCTAssertTrue(present.isOn)
        XCTAssertEqual(present.shownView, .over)
        XCTAssertTrue(model.call.page?.view.superview === present.windows.guestView)
        try await arrive(["a"])
        XCTAssertEqual(present.row.circles.count, 1)
        XCTAssertTrue(model.scene.scene.shows(.guest("guest-a")))
        XCTAssertTrue(model.watched === model.scene.screen)
    }

    func testARoomFileWithoutTheOldStreamMarkGetsNone() throws {
        let project = dir.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try Data(#"{"chat":[],"id":"oc-0123456789abcdef","invites":[],"made":"2026-12-01T10:00:00Z","schema":"freethecam.room/1","state":"active"}"#.utf8)
            .write(to: project.appendingPathComponent(CallRoom.fileName))
        let room = try XCTUnwrap(CallRoom.read(in: project))
        XCTAssertNil(room.stream)
        try room.write(in: project)
        XCTAssertFalse(try String(contentsOf: project.appendingPathComponent(CallRoom.fileName), encoding: .utf8).contains("stream"))
    }
}
