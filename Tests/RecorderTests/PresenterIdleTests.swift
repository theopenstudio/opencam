import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest
@testable import Call

/// Presenter mode on its own: on and off with no take, Record on its pill, and what says you are in it.
/// A made-up camera and made-up monitors. Nothing is on the screen and nothing of the screen is recorded.
@MainActor
final class PresenterIdleTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!, movie: URL!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = []
    private var present: PresentModel { model.present }
    private var scene: SceneModel { model.scene }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1600), room: CGRect(x: 1920, y: 0, width: 2560, height: 1575))
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentView", "faceShape", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("idle-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        movie = try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)
        engine.movies = [movie]
        engine.turnOn()
        monitors = [one]
        present.there = { [unowned self] in monitors }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] id in
            await Task.yield()
            scene.screen.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            capture.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.unshare = { [unowned self] in scene.screen.onChange?(nil, nil) }
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        present.back()
        model.putBack()
        model.closeEditor()
        SnippetModel.shared.pose(.idle)
        present.menu.present = nil
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }
    private func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }

    private func on() async throws {
        present.press()
        try await wait("presenting") { self.present.isOn }
    }

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map(\.title) }
    private func bar() -> [String] { let menu = NSMenu(); present.fill(menu, with: present.menu); return titles(menu) }
    private func face() -> [String] { let menu = NSMenu(); present.fillFace(menu, with: present.menu, of: .me); return titles(menu) }

    func testOnAndOffRecordsNothing() async throws {
        let had = model.library.takes.count
        let before = scene.scene
        for _ in 0..<2 {
            try await on()
            XCTAssertEqual(present.phase, .on)
            XCTAssertTrue(present.isAway)
            XCTAssertNotNil(scene.screenSize)
            XCTAssertTrue(scene.presenting)
            try await settle()
            XCTAssertTrue(present.isOn, "It stays on with no take")
            present.toggle()
            XCTAssertEqual(present.phase, .off)
            XCTAssertFalse(present.isAway)
            XCTAssertNil(scene.screenSize)
            XCTAssertFalse(scene.presenting)
            XCTAssertEqual(scene.scene, before, "The layout from before")
        }
        XCTAssertEqual(engine.started, 0)
        XCTAssertFalse(model.hasTake)
        XCTAssertEqual(engine.movies, [movie], "No file was asked for")
        XCTAssertEqual(model.library.takes.count, had)
        XCTAssertNil(model.problem)
    }

    func testRecordOnThePillStartsATakeThatIsInPresenterModeFromTheStart() async throws {
        try await on()
        XCTAssertFalse(present.windows.pillNow.taking)
        XCTAssertNil(present.windows.pillNow.busy)
        present.record()
        XCTAssertTrue(model.isTaking)
        XCTAssertTrue(present.windows.pillNow.taking)
        XCTAssertEqual(engine.started, 1)
        let first = try XCTUnwrap(scene.file.changes.first)
        XCTAssertEqual(first.at, 0)
        XCTAssertEqual(first.scene.arrangement, .round)
        XCTAssertEqual(scene.file.presented(in: 4), [.init(start: 0, end: 4)])
        // Again changes nothing.
        present.record()
        XCTAssertEqual(engine.started, 1)
        XCTAssertNil(model.problem)
    }

    func testTheRecordKeyStartsAndStops() async throws {
        try await on()
        present.menu.pressPause()
        XCTAssertEqual(engine.state, .idle, "Nothing to pause")
        present.menu.recordKey()
        XCTAssertTrue(model.isTaking)
        present.menu.recordKey()
        XCTAssertTrue(model.isTaking, "It asks first, and goes on")
        XCTAssertEqual(model.ending?.why, .recordKey)
        XCTAssertEqual(present.door, model.ending.map(PresentModel.Door.ending), "By the pill")
        present.menu.recordKey()
        XCTAssertFalse(model.isTaking, "The same key again is a yes")
        // Alone, the window comes back and the take opens.
        try await wait("off") { !self.present.isOn && !self.model.hasTake }
        try await wait("opened") { self.model.edit != nil }
        XCTAssertNil(scene.screenSize)
    }

    func testTheCameraComesOnAndStaysOnWhileHidden() async throws {
        model.wakesToPresent = true
        engine.turnOff()
        try await on()
        XCTAssertTrue(engine.isOn)
        XCTAssertEqual(engine.started, 0)
        model.restCamera()
        XCTAssertTrue(engine.isOn, "Your face floats")
        present.back()
        model.restCamera()
        XCTAssertFalse(engine.isOn)
    }

    func testTheMenusFollowTheTake() async throws {
        try await on()
        XCTAssertEqual(bar().first, "Start Recording")
        XCTAssertFalse(bar().contains("Stop and Save") || bar().contains("Pause") || bar().contains("Cancel Recording..."))
        XCTAssertFalse(face().contains("Cancel Recording..."))
        XCTAssertFalse(face().last == "", "No line with nothing under it")
        present.record()
        XCTAssertEqual(Array(bar().filter { !$0.isEmpty }.prefix(4)), ["Pause", "Marker", "Stop and Save", "Cancel Recording..."])
        XCTAssertFalse(bar().contains("Start Recording"))
        XCTAssertEqual(face().last, "Cancel Recording...")
    }

    func testTheMarkInTheMenuBarSaysWhichItIs() async throws {
        try await on()
        XCTAssertEqual(present.mark.title, "Presenting")
        XCTAssertEqual(present.mark.tint, .systemGreen)
        XCTAssertEqual(present.mark.says, "Presenter mode, not recording")
        present.record()
        XCTAssertEqual(present.mark.tint, .systemRed)
        XCTAssertNotEqual(present.mark.title, "Presenting")
        present.togglePause()
        XCTAssertEqual(present.mark.tint, .systemOrange)
    }

    func testWithNoCameraRecordSaysSoAndTheScreenIsRecorded() async throws {
        engine.videoDevices = []
        engine.selectedVideoID = nil
        model.pretend(nil)
        try await on()
        XCTAssertNil(present.door, "Nothing is said before a take")
        XCTAssertNil(engine.without)
        present.record()
        try await wait("recording") { self.model.isTaking }
        XCTAssertEqual(engine.without, one.frame.size)
        XCTAssertEqual(present.door, .cant("No camera is connected, so only your screen and your voice are recorded."))
    }

    /// Record was pressed, so there is a take, with OpenCam's window back. Taking it back in silence lost what was said from then on.
    func testTurnedOffWhileTheTakeStartsTheTakeStillBegins() async throws {
        engine.slow = true
        try await on()
        present.record()
        XCTAssertTrue(model.warming)
        XCTAssertEqual(present.busy, "Starting")
        present.record()
        XCTAssertTrue(model.warming, "A second click takes nothing back")
        present.back()
        XCTAssertFalse(present.isOn)
        XCTAssertTrue(model.warming)
        engine.slow = false
        for _ in 0..<600 where !model.isTaking { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.isTaking)
        XCTAssertEqual(engine.started, 1)
        XCTAssertNil(scene.screenSize)
        XCTAssertNil(model.problem)
    }

    func testASlowCameraStillStartsTheTake() async throws {
        engine.slow = true
        try await on()
        present.record()
        XCTAssertEqual(present.windows.pillNow.busy, "Starting")
        engine.slow = false
        for _ in 0..<600 where !model.isTaking { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.isTaking)
        try await wait("done") { self.present.busy == nil }
        XCTAssertTrue(present.isOn)
    }

    func testAMonitorUnpluggedWithNoTakeTurnsItOffAndSaysWhy() async throws {
        try await on()
        monitors = [two]
        present.screensChanged()
        XCTAssertEqual(present.phase, .off)
        XCTAssertEqual(model.problem, "Desk was unplugged. Presenter mode is off.")
    }

    func testOneOfSeveralUnpluggedWithNoTakeIsSaidAtThePill() async throws {
        monitors = [one, two]
        present.start(on: monitors)
        try await wait("presenting") { self.present.isOn }
        monitors = [one]
        present.screensChanged()
        XCTAssertTrue(present.isOn)
        XCTAssertEqual(present.door, .cant("Wall was unplugged. Presenter mode goes on without it."))
        XCTAssertNil(model.problem)
    }

    /// A room with nobody and no call, which is all that presenter mode looks at.
    private func room() throws {
        model.call.isAdded = { true }
        model.call.hasSecret = { false }
        model.call.place = { CallPlace(server: "", key: "") }
        model.go(.podcast)
        model.enterRoom(try model.rooms.create())
        XCTAssertNotNil(model.rooms.here)
    }

    private func leave() {
        model.choose = { _, _, _, then in then(0) }
        model.leaveRoom()
    }

    func testInARoomItStaysOnAfterTheTakeAndCanRecordAgain() async throws {
        try room()
        engine.movies.append(try await DrawnTakes.make(dir, 2, title: "y", wide: true, seconds: 3))
        try await on()
        XCTAssertEqual(engine.started, 0)
        for (round, words) in [(1, "Saved"), (2, "The recording is in the Trash")] {
            present.record()
            try await wait("recording") { self.model.isTaking }
            if round == 1 { model.stop() } else { model.cancelTake() }
            try await wait("over") { !self.model.hasTake }
            XCTAssertTrue(present.isOn, "The people are still there")
            XCTAssertTrue(present.isAway)
            XCTAssertNotNil(scene.screenSize)
            XCTAssertTrue(scene.presenting)
            XCTAssertNil(model.edit)
            XCTAssertEqual(present.door, .done(words))
            XCTAssertFalse(present.windows.pillNow.taking)
            XCTAssertEqual(present.mark.title, "Presenting")
            XCTAssertEqual(engine.started, round)
        }
        leave()
        try await wait("off") { !self.present.isOn }
        XCTAssertFalse(present.isAway)
        XCTAssertNil(scene.screenSize)
    }

    func testWhileTheTakeIsSavedRecordWaits() async throws {
        try room()
        try await on()
        present.record()
        engine.holds = true
        model.stop()
        XCTAssertEqual(present.busy, "Saving")
        XCTAssertEqual(present.windows.pillNow.busy, "Saving")
        present.record()
        XCTAssertEqual(engine.started, 1)
    }

    func testATakeThatEndsWithAProblemTurnsItOff() async throws {
        try room()
        try await on()
        present.record()
        try await wait("recording") { self.model.isTaking }
        engine.end("The disk is full.")
        try await wait("off") { !self.present.isOn }
        XCTAssertFalse(present.isAway)
        XCTAssertEqual(model.problem, "The take ended early: The disk is full.")
    }

    func testLeavingTheRoomWithNoTakeTurnsItOff() async throws {
        try room()
        try await on()
        leave()
        try await wait("off") { !self.present.isOn }
        XCTAssertFalse(present.isAway)
        XCTAssertNil(scene.screenSize)
        XCTAssertEqual(engine.started, 0)
    }
}
