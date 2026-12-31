import AVFoundation
import SwiftUI
import XCTest
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder

/// One Studio: alone or with people it is one place, with the active rooms under its row. A made-up camera and call, drawn in memory.
@MainActor
final class StudioOneTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentMonitors", "studioLast", Sidebar.roomsShutKey]
    private var rooms: RoomsModel { model.rooms }

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("studio-one-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        engine.movies = []
        for n in 1...4 { engine.movies.append(try await DrawnTakes.make(dir, n, title: "x", wide: true, seconds: 2)) }
        // A page of its own, so nothing is ever asked of a server.
        let folder = dir.appendingPathComponent("page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let page = try XCTUnwrap(CallPage(files: folder))
        model.call.makePage = { _ in page }
        let call = model.call
        call.isAdded = { true }
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.hasSecret = { true }
        call.ask = { _ in }
        call.limits.measure = { _ in nil }
        rooms.read = { _ in nil }
        rooms.copyText = { _ in }
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        rooms.leave()
        rooms.watch(false)
        model.call.leave()
        await model.call.settled()
        model.closeEditor()
        for (key, value) in was { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        try? FileManager.default.removeItem(at: dir)
    }

    /// What waits for the next turn of the main queue.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }

    func testAloneItIsTheStudioAndNothingWatches() async throws {
        model.go(.podcast)
        XCTAssertEqual(model.room, .record)
        XCTAssertFalse(model.inPodcast)
        XCTAssertFalse(model.inLobby)
        try await settle()
        XCTAssertFalse(rooms.isWatching, "No room, so nothing runs")
        engine.turnOn()
        model.record()
        XCTAssertTrue(model.isTaking, model.problem ?? "")
    }

    func testOtherRoomsAreWatchedOnlyWhileOneHasALink() async throws {
        let id = try rooms.create("Show")
        try await settle()
        XCTAssertFalse(rooms.isWatching, "A room nobody has a link to")
        XCTAssertNotNil(rooms.roomLink(id))
        try await settle()
        XCTAssertTrue(rooms.isWatching, "On any page")
        model.go(.cutting)
        try await settle()
        XCTAssertTrue(rooms.isWatching)
        rooms.close(id)
        try await settle()
        XCTAssertFalse(rooms.isWatching)
    }

    func testIntoARoomAndOutYouStayInTheStudio() async throws {
        let id = try rooms.create("Show")
        XCTAssertTrue(model.openRoom(id), model.problem ?? "")
        XCTAssertEqual(model.room, .podcast)
        XCTAssertEqual(rooms.here, id)
        rooms.leave()
        try await settle()
        XCTAssertEqual(model.room, .record)
        XCTAssertFalse(model.inPodcast)
    }

    func testATakeThatStoppedEarlyInARoomIsCarriedOnThere() throws {
        let id = try rooms.create("Show")
        XCTAssertTrue(model.openRoom(id), model.problem ?? "")
        model.showInterruptedTake(dir.appendingPathComponent("Not there.mov"))
        XCTAssertEqual(model.room, .podcast)
        XCTAssertTrue(model.inPodcast)
        XCTAssertTrue(model.canRecoverTake)
    }

    func testOnlyLiveRoomsAddRows() throws {
        func height(_ small: Bool) -> Double {
            NSHostingController(rootView: Sidebar(model: model, library: model.library, footage: model.footageRoom, jobs: model.jobs, content: model.content, tight: small).fixedSize(horizontal: false, vertical: true))
                .sizeThatFits(in: NSSize(width: Sidebar.width(small: small), height: 2000)).height
        }
        XCTAssertEqual(rooms.active.count, 0)
        let none = height(false), narrow = height(true)
        let show = try rooms.create("Show")
        _ = try rooms.create("Another")
        _ = try rooms.create()
        XCTAssertEqual(height(false), none, accuracy: 1)
        model.enterRoom(show)
        XCTAssertGreaterThan(height(false), none + 20)
        XCTAssertEqual(rooms.live.map(\.id), [show])
        XCTAssertEqual(height(true), narrow, accuracy: 1, "Narrow, the rooms are the count under the mouse")
    }

    // MARK: Pictures, when START_SHOTS names a folder

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["START_SHOTS"] else { throw XCTSkip("no START_SHOTS") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let sizes = [("large", CGSize(width: 1500, height: 920)), ("small", Fit.smallest)]
        func shoot(_ name: String) async throws {
            for (what, size) in sizes { try await StartShots.save(StartShots.window(model, size), size, "\(name)-\(what)", out) }
        }
        engine.turnOn()
        model.go(.record)
        try await shoot("alone")
        let ids = try ["Show with Sam", "Weekly call", "A room with a much longer name than fits"].map { try rooms.create($0) }
        try await shoot("alone-rooms")
        model.record()
        try await shoot("take")
        model.scene.ask = { $0.onChange?(CGSize(width: 1600, height: 1000), nil) }
        model.scene.addScreen()
        model.scene.addScreen()
        try await shoot("take-screens")
        model.stop()
        for _ in 0..<300 where model.state != .idle || model.hasTake || model.edit == nil { try await Task.sleep(for: .milliseconds(20)) }
        model.closeEditor()
        model.scene.removeScreens()
        model.go(.record)
        XCTAssertTrue(model.openRoom(ids[0]), model.problem ?? "")
        try await shoot("room")
        model.record()
        try await shoot("room-take")
    }
}
