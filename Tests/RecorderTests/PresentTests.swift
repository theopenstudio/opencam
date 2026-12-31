import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest

/// Present, with a made-up camera and made-up monitors. Nothing is on the screen and nothing of the screen is recorded.
@MainActor
final class PresentTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = [], shared: [CGDirectDisplayID] = [], refuses: String?, onShare: (() -> Void)?
    private var present: PresentModel { model.present }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1600), room: CGRect(x: 1920, y: 0, width: 2560, height: 1575))

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentView", "faceShape"].map { ($0, d.object(forKey: $0)) }
        for (key, _) in was { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("present-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        for key in ["presentFacePlace", "presentFaceSize", "presentMonitors", "presentPillPlace"] { d.removeObject(forKey: key) }
        monitors = [one]
        (shared, refuses, onShare) = ([], nil, nil)
        present.there = { [unowned self] in monitors }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] id in
            onShare?()
            await Task.yield()
            if let refuses {
                model.scene.screen.onChange?(nil, nil)
                throw RecorderError(refuses)
            }
            shared.append(id)
            let size = monitors.first { $0.id == id }!.frame.size
            model.scene.screen.onChange?(size, nil)
        }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.putBack()
        model.closeEditor()
        SnippetModel.shared.pose(.idle)
        SnippetModel.shared.show(nil)
        present.menu.present = nil
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        for key in ["presentFacePlace", "presentFaceSize", "presentMonitors", "presentPillPlace"] { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }

    /// A take that is presented on the first monitor.
    private func presenting() async throws {
        model.record()
        XCTAssertEqual(model.state, .recording)
        engine.currentTime = 1
        present.press()
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
    }

    private var box: SceneLayout.Box? { model.scene.scene.card(.me)?.box }

    // MARK: Starting

    func testInATakeItIsTheSameTake() async throws {
        model.record()
        let files = engine.currentFiles
        XCTAssertNotNil(files)
        engine.currentTime = 1
        present.press()
        XCTAssertEqual(present.phase, .starting)
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(shared, [91])
        XCTAssertEqual(engine.started, 1, "The take is never started again")
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(model.scene.arrangement, .round)
        XCTAssertEqual(model.scene.scene.label(), "Round me in the corner")
        XCTAssertTrue(model.scene.file.scene(at: 0.5).isJustMe, "Before it, only you")
        XCTAssertEqual(model.scene.file.scene(at: 1.1).arrangement, .round)
        XCTAssertNotNil(model.scene.file.scene(at: 1.1).card(.me)?.box)
        XCTAssertNil(model.problem)
        present.back()
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(engine.started, 1)
    }

    func testADeskGoesOnBeingRecordedWhileYouPresentAndIsBackAfter() async throws {
        model.scene.film(.desk)?.film(SizedTakes.buffer(DrawnDesk.desk()), at: nil)
        try await wait("the desk") { self.model.scene.filmSize != nil }
        let desk = try XCTUnwrap(model.scene.filmed).source, before = model.scene.scene
        XCTAssertTrue(before.shows(desk))
        defer { model.scene.film(nil); UserDefaults.standard.removeObject(forKey: "filmed.desk") }
        try await presenting()
        XCTAssertFalse(model.scene.scene.shows(desk), "The monitor is what shows")
        XCTAssertTrue(model.scene.scene.shows(.screen(0)))
        XCTAssertNotNil(model.scene.size(of: desk), "It films on")
        present.back()
        try await wait("back") { self.model.scene.scene.shows(desk) }
        XCTAssertEqual(model.scene.scene.look, before.look)
        XCTAssertNotNil(model.scene.filmSize)
    }

    func testWithNoTakeRecordStartsOneTheNormalWay() async throws {
        engine.turnOff()
        present.press()
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(engine.started, 0, "Presenter mode records nothing by itself")
        XCTAssertEqual(model.state, .idle)
        present.record()
        try await wait("recording") { self.model.isTaking }
        XCTAssertEqual(engine.started, 1)
        XCTAssertEqual(model.room, .record)
        XCTAssertEqual(model.scene.file.changes.first?.scene.arrangement, .round, "The monitor is in it from the start")
    }

    func testATakeThatCantStartIsSaidAtThePillAndItStaysOn() async throws {
        engine.movies = []
        present.press()
        try await wait("presenting") { self.present.isOn }
        present.record()
        try await wait("said") { self.present.door != nil && self.present.busy == nil }
        guard case let .cant(why)? = present.door else { return XCTFail("\(String(describing: present.door))") }
        XCTAssertFalse(why.isEmpty)
        XCTAssertNil(model.problem, "Not left where nobody sees it")
        XCTAssertFalse(model.isTaking)
        XCTAssertTrue(present.isOn)
        XCTAssertNotNil(model.scene.screenSize)
        present.back()
        XCTAssertNil(model.scene.screenSize)
        XCTAssertTrue(model.scene.scene.isJustMe)
        XCTAssertNil(present.menu.present)
    }

    func testStoppedWhileItStartsStaysStopped() async throws {
        model.record()
        onShare = { [unowned self] in model.stop() }
        present.press()
        try await wait("off") { self.present.phase == .off && !self.model.hasTake }
        XCTAssertEqual(engine.started, 1)
        XCTAssertNil(model.scene.screenSize)
    }

    func testAPausedTakeStaysPaused() async throws {
        model.record()
        model.togglePause()
        present.press()
        try await wait("presenting") { self.present.isOn }
        XCTAssertTrue(present.isPaused)
        XCTAssertEqual(model.state, .paused)
    }

    // MARK: Which monitor

    func testOneMonitorAsksNothing() {
        present.press()
        XCTAssertFalse(present.choosing)
        XCTAssertEqual(present.phase, .starting)
    }

    func testMoreThanOneAsksWhich() async throws {
        monitors = [two, one]
        model.record()
        present.press()
        XCTAssertTrue(present.choosing)
        XCTAssertEqual(present.choices.map(\.name), ["Wall", "Desk"])
        XCTAssertEqual(present.phase, .off)
        XCTAssertEqual(shared, [])
        present.start(on: one)
        XCTAssertFalse(present.choosing)
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(shared, [91])
        XCTAssertEqual(present.monitor, one)
    }

    func testTheRealMonitorsHaveNamesAndNoneTwice() {
        let all = Monitor.all(first: nil)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertFalse(all.contains { $0.name.isEmpty || $0.frame.isEmpty })
    }

    func testAnotherMonitorInTheMiddleOfIt() async throws {
        monitors = [one, two]
        model.record()
        present.start(on: one)
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
        present.move(to: two)
        try await wait("moved") { self.present.monitor == self.two }
        XCTAssertEqual(shared, [91, 92])
        XCTAssertTrue(two.frame.contains(present.circle))
        XCTAssertEqual(model.scene.arrangement, .round)
        XCTAssertEqual(engine.started, 1)
        XCTAssertEqual(model.state, .recording)
        // And one that can't be recorded: back, with the take still going.
        refuses = "No."
        present.move(to: one)
        try await wait("back") { !self.present.isOn }
        XCTAssertEqual(model.state, .recording)
        XCTAssertTrue(model.problem?.contains("Your take goes on") == true, model.problem ?? "")
        XCTAssertNil(model.scene.screenSize)
    }

    // MARK: What is in the way

    func testNoPermissionIsSaidBeforeAnythingHappens() async throws {
        model.record()
        present.isAllowed = { false }
        present.press()
        XCTAssertEqual(present.phase, .off)
        XCTAssertEqual(shared, [])
        XCTAssertTrue(model.problem?.contains("Turn it on") == true)
        guard case .permission? = SnippetModel.shared.card else { return XCTFail("The help with the switch is there") }
        XCTAssertNotNil(SnippetModel.shared.waiting, "It doesn't open the picker of a quick recording after it")
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.started, 1)
    }

    func testNotDuringAQuickRecording() {
        SnippetModel.shared.pose(.recording)
        present.press()
        XCTAssertEqual(present.phase, .off)
        XCTAssertEqual(shared, [])
        XCTAssertTrue(model.problem?.contains("recording your screen") == true)
        XCTAssertEqual(engine.started, 0)
    }

    func testNotInTheStudiosLobby() {
        model.room = .podcast
        defer { model.room = .record }
        XCTAssertTrue(model.inLobby)
        present.press()
        XCTAssertEqual(present.phase, .off)
        XCTAssertEqual(shared, [])
        XCTAssertEqual(model.problem, "Enter a room first, then turn on presenter mode.")
        XCTAssertEqual(engine.started, 0)
    }

    func testAMonitorThatCantBeRecordedLeavesTheTake() async throws {
        model.record()
        refuses = "It is busy."
        present.press()
        try await wait("given up") { self.present.phase == .off }
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(model.problem, "OpenCam could not record that monitor: It is busy.")
        XCTAssertTrue(model.scene.scene.isJustMe)
        // The next screen that is added isn't laid out for presenting.
        model.scene.screen.onChange?(CGSize(width: 800, height: 600), nil)
        XCTAssertNotEqual(model.scene.arrangement, .round)
    }

    // MARK: Your face

    func testDraggingItMovesItInTheVideo() async throws {
        try await presenting()
        let before = try XCTUnwrap(box)
        engine.currentTime = 2.5
        present.faceMoved(to: CGRect(x: 100, y: 780, width: 200, height: 200))
        let after = try XCTUnwrap(box)
        XCTAssertNotEqual(before, after)
        // The monitor and the video have the same shape, so it's at the same place.
        // As far to the left as leaves room for the pill under its middle.
        XCTAssertEqual(after.x, (8 + PillPlaces.size(chat: true, hidden: true).width / 2) / 1920, accuracy: 0.001)
        XCTAssertEqual(after.y, 200 / 1080, accuracy: 0.001)
        XCTAssertEqual(after.width, 200 / 1920, accuracy: 0.001)
        XCTAssertEqual(model.scene.file.scene(at: 2.6).card(.me)?.box, after)
        XCTAssertEqual(model.scene.file.scene(at: 2.2).card(.me)?.box, before)
        try model.scene.file.save(for: engine.currentFiles!.movie)
        XCTAssertEqual(SceneFile.load(for: engine.currentFiles!.movie)?.scene(at: 2.6).card(.me)?.box, after, "The editor gets it")
        // Dragged to another monitor it stays at the edge of this one, with room for the pill under its middle.
        present.faceMoved(to: CGRect(x: 2500, y: 780, width: 200, height: 200))
        XCTAssertEqual(present.circle.midX, 1920 - 8 - PillPlaces.size(chat: true, hidden: true).width / 2, accuracy: 0.01)
        // With the pill in a corner of its own, all the way.
        present.putPill(.init(x: 0, y: 1))
        present.faceMoved(to: CGRect(x: 2500, y: 780, width: 200, height: 200))
        XCTAssertEqual(present.circle.maxX, 1920)
    }

    func testThePlaceIsRightWithBarsAroundTheMonitor() {
        let monitor = CGRect(x: 0, y: 0, width: 1600, height: 1000), frame = CGSize(width: 1920, height: 1080)
        let layout = SceneLayout().arranged(.round, has: [.me, .screen(0)], .native)
        let b = PresentPlaces.box(CGRect(x: 0, y: 0, width: 200, height: 200), on: monitor, in: layout, frame: frame)
        // 1080 high is 1728 wide, with 96 at each side.
        XCTAssertEqual(b.x * 1920, 96 + 108, accuracy: 0.01)
        XCTAssertEqual(b.y * 1080, 1080 - 108, accuracy: 0.01)
        XCTAssertEqual(b.width * 1920, 216, accuracy: 0.01)
        // With Fill the sides reach the edge, and the bottom is cut off.
        var filled = layout
        filled.fill = true
        let f = PresentPlaces.box(CGRect(x: 0, y: 0, width: 200, height: 200), on: monitor, in: filled, frame: frame)
        XCTAssertEqual(f.x * 1920, 120, accuracy: 0.01)
        // In a vertical video it stays big enough to see.
        XCTAssertGreaterThanOrEqual(PresentPlaces.box(CGRect(x: 0, y: 0, width: 100, height: 100), on: monitor, in: layout, frame: CGSize(width: 1080, height: 1920)).width, 0.3)
    }

    func testItsSize() async throws {
        try await presenting()
        XCTAssertEqual(present.faceSize, .medium)
        let middle = present.circle
        XCTAssertLessThan(middle.midY, one.frame.midY, "At the bottom")
        XCTAssertTrue(one.room.contains(middle), "Not over the Dock")
        present.faceSize = .large
        XCTAssertGreaterThan(present.circle.width, middle.width)
        XCTAssertTrue(one.frame.contains(present.circle))
        XCTAssertEqual(box?.width ?? 0, present.circle.width / 1920, accuracy: 0.001)
        present.faceSize = .small
        XCTAssertLessThan(present.circle.width, middle.width)
    }

    func testHidingItIsALayout() async throws {
        try await presenting()
        let at = box
        engine.currentTime = 3
        present.showFace(false)
        XCTAssertFalse(present.showsFace)
        XCTAssertEqual(model.scene.scene.shownCards, [.screen(0)])
        engine.currentTime = 4
        present.showFace(true)
        XCTAssertTrue(present.showsFace)
        XCTAssertEqual(box, at, "Back where it was")
        XCTAssertEqual(model.scene.file.scene(at: 3.5).shownCards, [.screen(0)])
        XCTAssertEqual(model.state, .recording)
    }

    func testAnotherLayoutWithTheKeysAndBack() async throws {
        try await presenting()
        let at = box
        XCTAssertTrue(model.scene.quick(1))
        XCTAssertTrue(model.scene.scene.isJustMe)
        XCTAssertTrue(present.isOn)
        present.faceMoved(to: CGRect(x: 100, y: 780, width: 200, height: 200))
        XCTAssertTrue(model.scene.scene.isJustMe, "Dragging doesn't change the layout that was picked")
        let round = try XCTUnwrap(model.scene.choices.firstIndex { $0.scene.arrangement == .round })
        model.scene.quick(round + 1)
        try await wait("placed") { self.box != nil }
        XCTAssertNotEqual(box, at, "Where your face is on the monitor now")
    }

    // MARK: Pause, stop and back

    func testPauseAndTheKeys() async throws {
        try await presenting()
        let menu = present.menu
        XCTAssertTrue(menu.present === present)
        menu.pressPause()
        XCTAssertEqual(model.state, .paused)
        XCTAssertTrue(present.isPaused)
        menu.pressPause()
        XCTAssertEqual(model.state, .recording)
        menu.recordKey()
        XCTAssertEqual(model.state, .recording, "It asks by the pill first")
        XCTAssertEqual(present.door, model.ending.map(PresentModel.Door.ending))
        menu.recordKey()
        try await wait("saved") { !self.model.hasTake && !self.present.isOn }
        XCTAssertEqual(SnippetModel.shared.phase, .idle, "It isn't a quick recording")
    }

    func testStopEndsTheTakeAndOpensIt() async throws {
        try await presenting()
        let movie = try XCTUnwrap(engine.currentFiles?.movie)
        present.stop()
        try await wait("off") { !self.present.isOn }
        XCTAssertNil(model.scene.screenSize)
        XCTAssertNil(present.menu.present)
        try await wait("open") { self.model.edit != nil }
        XCTAssertEqual(model.edit?.take.movie.standardizedFileURL, movie.standardizedFileURL)
        XCTAssertNil(model.problem)
        let saved = try XCTUnwrap(SceneFile.load(for: movie))
        XCTAssertEqual(saved.scene(at: 2).arrangement, .round)
        XCTAssertEqual(saved.changes.last?.scene.arrangement, .round, "Closing it adds nothing")
    }

    func testATakeThatEndsByItselfBringsTheWindowBack() async throws {
        try await presenting()
        engine.end("The camera was unplugged.")
        try await wait("off") { !self.present.isOn && !self.model.hasTake }
        XCTAssertNil(model.scene.screenSize)
    }

    func testBackKeepsRecordingWithTheOldLayout() async throws {
        model.record()
        let before = model.scene.scene, files = engine.currentFiles
        engine.currentTime = 1
        present.press()
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
        XCTAssertTrue(present.keepsOpen, "Without a window it must not quit")
        present.back()
        XCTAssertFalse(present.isOn)
        XCTAssertNil(present.menu.present)
        XCTAssertEqual(model.scene.scene, before)
        XCTAssertNil(model.scene.screenSize)
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(model.room, .record)
        XCTAssertNil(model.problem)
        XCTAssertEqual(model.scene.file.scene(at: 1.5).arrangement, .round)
        XCTAssertTrue(model.scene.file.scene(at: 2.1).isJustMe)
        // And again.
        present.press()
        try await wait("presenting again") { self.present.isOn }
        XCTAssertEqual(engine.started, 1)
    }

    func testTheMonitorIsUnplugged() async throws {
        try await presenting()
        monitors = []
        present.screensChanged()
        XCTAssertFalse(present.isOn)
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(model.problem, "Desk was unplugged. Your take goes on with just you.")
        XCTAssertTrue(model.scene.scene.isJustMe)
    }

    func testTheRecordingOfTheMonitorFails() async throws {
        try await presenting()
        model.scene.screen.onChange?(nil, nil)
        try await wait("back") { !self.present.isOn }
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(model.problem, "macOS stopped sharing your monitor. Your take goes on with just you.")
    }

    func testTheMonitorGetsAnotherSize() async throws {
        try await presenting()
        monitors = [Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1280, height: 720), room: CGRect(x: 0, y: 0, width: 1280, height: 700))]
        present.screensChanged()
        XCTAssertTrue(present.isOn)
        XCTAssertTrue(monitors[0].frame.contains(present.circle))
    }

    // MARK: The menu bar

    func testAClickOnTheMenuBarGoesBackOnlyWhilePresenting() async throws {
        let menu = present.menu
        menu.press(right: false)
        XCTAssertEqual(present.phase, .off)
        try await presenting()
        menu.press(right: true)
        XCTAssertTrue(present.isOn, "A right-click only opens the menu")
        menu.press(right: false)
        XCTAssertFalse(present.isOn)
        XCTAssertEqual(model.state, .recording)
    }

    func testTheMenuIsAboutTheTakeWhilePresenting() async throws {
        func titles() -> [String] {
            let menu = NSMenu()
            present.menu.menuNeedsUpdate(menu)
            return menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        }
        XCTAssertEqual(titles().first, "Record Area...")
        try await presenting()
        XCTAssertEqual(titles(), ["Pause", "Marker", "Stop and Save", "Cancel Recording...", "Turn Mic Off", "Draw on the Screen", "Camera: Camera", "Face Size", "Face Shape", "Hide My Face", "View", "Hide from Screen", "Let Someone Join", "Move the Pill", "Show Controls", "Back to Studio"])
        XCTAssertEqual(present.menu.dock().items.filter { !$0.isSeparatorItem }.map(\.title), titles())
        monitors = [one, two]
        model.togglePause()
        model.toggleMute()
        present.showFace(false)
        XCTAssertEqual(titles(), ["Continue", "Marker", "Stop and Save", "Cancel Recording...", "Turn Mic On", "Draw on the Screen", "Camera: Camera", "Face Size", "Show My Face", "View", "Screens", "Monitor", "Hide from Screen", "Let Someone Join", "Move the Pill", "Show Controls", "Back to Studio"])
        present.back()
        XCTAssertEqual(titles().first, "Record Area...")
    }

    func testCancelThrowsTheTakeInTheTrashWithAWayBack() async throws {
        let movie = try XCTUnwrap(engine.movies.first), menu = NSMenu()
        try await presenting()
        present.menu.menuNeedsUpdate(menu)
        let item = try XCTUnwrap(menu.items.first { $0.title == "Cancel Recording..." })
        _ = NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
        try await wait("asked") { self.model.ending?.why == .cancel }
        XCTAssertEqual(model.state, .recording, "It goes on while it asks")
        model.endAnyway()
        try await wait("cancelled") { !self.model.hasTake && self.present.phase == .off }
        let thrown = try XCTUnwrap(model.trashed)
        XCTAssertTrue(thrown.message.hasPrefix("Recording cancelled."), thrown.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: movie.path))
        XCTAssertNil(model.edit, "Nothing opens")
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path), "Put it back does")
    }

    // MARK: The windows

    func testTheRimTakesNoClicksAndIsNeverRecorded() throws {
        let rim = PresentWindows.makeRim(), face = present.windows.makeFace(AVSampleBufferDisplayLayer())
        XCTAssertTrue(rim.ignoresMouseEvents)
        XCTAssertNil(rim.contentView?.hitTest(CGPoint(x: 1, y: 1)))
        for w in [rim, face] {
            XCTAssertEqual(w.sharingType, .none)
            XCTAssertFalse(w.canBecomeKey)
            XCTAssertFalse(w.canBecomeMain)
            XCTAssertFalse(w.canHide, "It stays when the main window is hidden")
            XCTAssertTrue(w.styleMask.contains(.nonactivatingPanel))
            XCTAssertTrue(w.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
            XCTAssertFalse(w.isVisible)
        }
        XCTAssertGreaterThan(face.level.rawValue, rim.level.rawValue)
        (rim.contentView as? PresentRim)?.stop()
    }

    func testReduceMotionKeepsTheRimStill() {
        let still = PresentRim(still: true), moving = PresentRim(still: false)
        still.start()
        XCTAssertFalse(still.isMoving)
        XCTAssertFalse(moving.isMoving, "Nothing runs before it is shown")
        moving.start()
        XCTAssertTrue(moving.isMoving)
        moving.stop()
        XCTAssertFalse(moving.isMoving)
    }
}
