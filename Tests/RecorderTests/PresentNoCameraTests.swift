import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Recorder
@testable import Editing
@testable import Render
import XCTest

/// Presenter mode with no camera, and with one that takes its time. Made-up camera and monitors, nothing on the screen.
@MainActor
final class PresentNoCameraTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = [], shared: [CGDirectDisplayID] = []
    /// What the engine and the window were like when the window went.
    private var hidden: [(state: EngineState, phase: PresentModel.Phase, starting: Bool)] = []
    private var present: PresentModel { model.present }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1600), room: CGRect(x: 1920, y: 0, width: 2560, height: 1575))
    private static let kept = ["presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = ["recordingsFolder", "project", "frame", "screenFill", "ownCard", AfterStop.key, "afterTake", "presentView", "faceShape"].map { ($0, d.object(forKey: $0)) }
        for (key, _) in was { d.removeObject(forKey: key) }
        for key in Self.kept { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nocamera-\(UUID().uuidString)")
        engine = PretendEngine()
        engine.videoDevices = []
        engine.selectedVideoID = nil
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        monitors = [one]
        (shared, hidden) = ([], [])
        present.there = { [unowned self] in monitors }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] id in
            await Task.yield()
            shared.append(id)
            model.scene.screen.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            capture.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
        present.windows.willHide = { [unowned self] in hidden.append((engine.state, present.phase, present.windows.pillNow.starting)) }
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.putBack()
        model.closeEditor()
        present.menu.present = nil
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        for key in Self.kept { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    private func presenting() async throws {
        present.press()
        try await wait("presenting") { self.present.isOn }
    }

    private var shown: [CardSource] { model.scene.scene.shownCards }
    private func titles(_ menu: NSMenu) -> [String] { menu.items.map(\.title) }

    func testItComesOnWithTheScreenAlone() async throws {
        try await presenting()
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.without, CGSize(width: 1920, height: 1080), "The screen's own size")
        XCTAssertEqual(shown, [.screen(0)])
        XCTAssertTrue(model.scene.file.changes.allSatisfy { !$0.scene.shows(.me) }, "Never in the take's layout")
        XCTAssertFalse(present.showsFace)
        XCTAssertNil(present.windows.wanted.face)
        XCTAssertNotNil(present.windows.wanted.pill)
        XCTAssertEqual(present.door, .cant("No camera is connected, so only your screen and your voice are recorded."))
        XCTAssertNil(model.problem)
    }

    func testThereIsNoFaceToShow() async throws {
        try await presenting()
        present.showFace(true)
        XCTAssertEqual(shown, [.screen(0)])
        for view in PresentView.allCases {
            present.setView(view)
            XCTAssertEqual(shown, [.screen(0)], "\(view)")
        }
        XCTAssertTrue(present.controlsState.noFace)
        XCTAssertNil(present.controlsState.size)
        XCTAssertNil(present.controlsState.faces)
        let menu = NSMenu(), face = NSMenu()
        present.fill(menu, with: present.menu)
        present.fillFace(face, with: present.menu)
        for gone in ["Show My Face", "Hide My Face", "Face Size", "Face Shape", "View"] {
            XCTAssertFalse(titles(menu).contains(gone) || titles(face).contains(gone), gone)
        }
        // A number key can't bring a black card either.
        model.scene.quick(1)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(shown, [.screen(0)])
    }

    func testOffKeepsTheMonitorAndOnAgainWorks() async throws {
        try await presenting()
        let files = engine.currentFiles
        present.back()
        XCTAssertEqual(present.phase, .off)
        XCTAssertFalse(present.isAway)
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertNotNil(model.scene.screenSize, "Or the rest of the take is black")
        XCTAssertEqual(shown, [.screen(0)])
        try await presenting()
        XCTAssertEqual(shown, [.screen(0)])
        XCTAssertEqual(engine.started, 1)
        present.back()
        XCTAssertNotNil(model.scene.screenSize)
        // Once the take ends, it is given back.
        model.stop()
        try await wait("given back") { self.model.scene.screenSize == nil }
        XCTAssertNil(engine.without)
    }

    func testOtherMonitorsGoWhenItIsTurnedOff() async throws {
        monitors = [one, two]
        present.start(on: [one, two])
        try await wait("presenting") { self.present.isOn }
        XCTAssertFalse(shown.contains(.me))
        for way in MonitorWay.allCases {
            present.setWay(way)
            XCTAssertFalse(shown.contains(.me), "\(way)")
        }
        present.back()
        XCTAssertTrue(model.scene.monitorSizes.isEmpty)
        XCTAssertEqual(shown, [.screen(0)])
    }

    func testAnotherMonitorAddedShowsToo() async throws {
        UserDefaults.standard.set("side", forKey: "presentWay")
        try await presenting()
        monitors = [one, two]
        present.turn(two, on: true)
        try await wait("added") { self.present.monitors.count == 2 }
        XCTAssertEqual(shown.filter(\.isScreen).count, 2)
        XCTAssertFalse(shown.contains(.me))
    }

    func testTheBlackPictureGoesWithTheTake() async throws {
        try await presenting()
        present.stop()
        try await wait("stopped") { !self.model.hasTake && self.model.state == .idle }
        XCTAssertNil(engine.without)
        XCTAssertNil(model.scene.screenSize)
        XCTAssertFalse(present.isAway)
    }

    func testATakeThatDoesNotStartLeavesNothingBehind() async throws {
        engine.movies = []
        present.press()
        try await wait("given up") { self.present.phase == .off && self.shared == [91] }
        XCTAssertEqual(hidden.count, 1)
        XCTAssertFalse(present.isAway)
        XCTAssertNil(present.windows.wanted.pill)
        XCTAssertTrue(present.windows.wanted.rims.isEmpty)
        XCTAssertNil(engine.without)
        XCTAssertNil(model.scene.screenSize)
        XCTAssertNotNil(model.problem)
    }

    func testRecordAloneStillSaysThereIsNoCamera() {
        model.record()
        XCTAssertFalse(model.isTaking)
        XCTAssertEqual(model.problem, "No camera connected")
        XCTAssertNil(engine.without)
    }

    func testTheWindowGoesBeforeASlowCamera() async throws {
        engine.videoDevices = [DeviceInfo(id: "camera", name: "Camera")]
        engine.selectedVideoID = "camera"
        engine.turnOff()
        engine.slow = true
        present.press()
        try await wait("hidden") { !self.hidden.isEmpty }
        XCTAssertEqual(hidden.first?.state, .idle)
        XCTAssertEqual(hidden.first?.phase, .starting)
        XCTAssertEqual(hidden.first?.starting, true)
        XCTAssertTrue(present.isAway)
        XCTAssertTrue(present.keepsOpen, "Or the app could quit with no window")
        XCTAssertNotNil(present.windows.wanted.pill)
        XCTAssertEqual(present.windows.wanted.rims.count, 1)
        XCTAssertNil(present.windows.wanted.face)
        XCTAssertNil(engine.without, "There is a camera")
        engine.slow = false
        try await wait("presenting") { self.present.isOn }
        XCTAssertFalse(present.windows.pillNow.starting)
        XCTAssertNotNil(present.windows.wanted.face)
        XCTAssertTrue(model.scene.scene.shows(.me))
        XCTAssertEqual(hidden.count, 1)
    }

    func testTheWindowComesBackWhenTheCameraNeverDoes() async throws {
        engine.videoDevices = [DeviceInfo(id: "camera", name: "Camera")]
        engine.selectedVideoID = "camera"
        engine.movies = []
        engine.turnOff()
        engine.slow = true
        present.press()
        try await wait("hidden") { !self.hidden.isEmpty }
        engine.slow = false
        try await wait("back") { self.present.phase == .off }
        XCTAssertFalse(present.isAway)
        XCTAssertNil(present.windows.wanted.pill)
        XCTAssertNil(model.scene.screenSize)
        XCTAssertNotNil(model.problem)
    }

    /// The engine's black picture: only with no camera, at the size asked for.
    func testTheEnginesBlackPicture() {
        let size = CGSize(width: 2561, height: 1441)
        XCTAssertNil(CaptureEngine.standInFormat(isOn: true, ownCard: false, camera: nil, without: nil))
        XCTAssertNil(CaptureEngine.standInFormat(isOn: true, ownCard: false, camera: "c", without: size), "A real camera wins")
        XCTAssertNil(CaptureEngine.standInFormat(isOn: false, ownCard: false, camera: nil, without: size))
        XCTAssertEqual(CaptureEngine.standInFormat(isOn: true, ownCard: false, camera: nil, without: size)?.size, "2560x1440")
        XCTAssertEqual(CaptureEngine.standInFormat(isOn: true, ownCard: true, camera: nil, without: nil), StandIn.format)
        let card = UserDefaults.standard.object(forKey: "ownCard")
        let engine = CaptureEngine()
        engine.goWithoutCamera(size)
        engine.goWithoutCamera(nil)
        XCTAssertFalse(engine.ownCard)
        XCTAssertEqual(UserDefaults.standard.object(forKey: "ownCard") as? Bool, card as? Bool)
    }

    /// And it is a whole video of that size.
    func testAStandInOfTheScreensSize() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let queue = DispatchQueue(label: "test"), clock = CMClockGetHostTimeClock(), begin = clock.time
        var sent = 0
        var stand: StandIn? = StandIn(StandIn.format(for: CGSize(width: 2560, height: 1440)), on: queue, time: { clock.time }) { take.appendVideo($0) }
        XCTAssertEqual(stand?.format.size, "2560x1440")
        let sound = DispatchSource.makeTimerSource(queue: queue)
        sound.schedule(deadline: .now(), repeating: 0.02)
        sound.setEventHandler {
            while sent + 512 <= Int((clock.time - begin).seconds * 48000) {
                take.appendAudio([Float](repeating: 0.01, count: 512), channels: 1, pts: begin + CMTime(value: CMTimeValue(sent), timescale: 48000))
                sent += 512
            }
        }
        sound.resume()
        try await Task.sleep(for: .seconds(1))
        take.pause(at: clock.time)
        queue.sync { sound.cancel() }
        stand = nil
        await withCheckedContinuation { done in take.finish { _ in done.resume() } }
        let media = try await EditMedia.open(movie: files.movie, wav: files.wav)
        XCTAssertEqual(media.size, CGSize(width: 2560, height: 1440))
    }
}
