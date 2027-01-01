import AppKit
import AVFoundation
import Metal
import QuartzCore
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import XCTest

/// Several monitors in one take, with a made-up camera and made-up monitors. Nothing is on the screen and nothing of the screen is recorded.
@MainActor
final class PresentMonitorsTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = [], shared: [CGDirectDisplayID] = [], refuses: Set<CGDirectDisplayID> = []
    private var captures: [CGDirectDisplayID: ScreenCapture] = [:]
    private var mouse = CGPoint.zero, clock = 100.0
    private var present: PresentModel { model.present }
    private var scene: SceneModel { model.scene }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), room: CGRect(x: 1920, y: 0, width: 2560, height: 1415))
    private let three = Monitor(id: 93, name: "Side", frame: CGRect(x: -1280, y: 0, width: 1280, height: 720), room: CGRect(x: -1280, y: 0, width: 1280, height: 700))
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "faceShape"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("monitors-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        monitors = [one, two]
        (shared, refuses, captures, mouse, clock) = ([], [], [:], CGPoint(x: 100, y: 100), 100)
        present.there = { [unowned self] in monitors }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.mouse = { [unowned self] in mouse }
        present.now = { [unowned self] in clock }
        present.share = { [unowned self] id in
            await Task.yield()
            try arrive(id, scene.screen)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            try arrive(id, capture)
        }
        present.unshare = { [unowned self] in scene.screen.onChange?(nil, nil) }
    }

    private func arrive(_ id: CGDirectDisplayID, _ capture: ScreenCapture) throws {
        if refuses.contains(id) {
            capture.onChange?(nil, nil)
            throw RecorderError("No.")
        }
        shared.append(id)
        captures[id] = capture
        capture.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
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

    private func presenting(_ chosen: [Monitor]? = nil) async throws {
        model.record()
        engine.currentTime = 1
        present.start(on: chosen ?? monitors)
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
    }

    /// The mouse goes there and stays.
    private func stay(on m: Monitor) {
        mouse = CGPoint(x: m.frame.midX, y: m.frame.midY)
        present.look()
        clock += 1
        present.look()
    }

    private var main: CardSource? { scene.scene.mainScreen }
    private var box: SceneLayout.Box? { scene.scene.card(.me)?.box }
    private var shown: [CardSource] { scene.scene.shownCards }

    // MARK: Choosing

    func testTicksAndAll() {
        monitors = [one, two, three]
        present.press()
        XCTAssertTrue(present.choosing)
        XCTAssertEqual(present.ticked, [91], "The first one, to begin with")
        XCTAssertFalse(present.allTicked)
        present.tickAll()
        XCTAssertEqual(present.ticked, [91, 92, 93])
        XCTAssertTrue(present.allTicked)
        present.tickAll()
        XCTAssertTrue(present.ticked.isEmpty)
        present.startTicked()
        XCTAssertEqual(present.phase, .off, "Nothing ticked, nothing starts")
    }

    func testTheTicksAndTheWayAreRemembered() async throws {
        monitors = [one, two, three]
        present.press()
        present.tick(three)
        present.setWay(.staggered)
        model.record()
        present.startTicked()
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(present.monitors, [one, three])
        present.back()
        present.press()
        XCTAssertEqual(present.ticked, [91, 93])
        XCTAssertEqual(present.way, .staggered)
    }

    func testTwoMonitorsAreTwoCaptures() async throws {
        try await presenting()
        XCTAssertEqual(Set(shared), [91, 92])
        XCTAssertTrue(captures[91] === scene.screen)
        XCTAssertTrue(captures[92] === scene.monitors[1])
        XCTAssertEqual(scene.sources, [.me, .screen(0), .screen(1)])
        XCTAssertEqual(scene.size(of: .screen(1)), two.frame.size)
        let movie = try XCTUnwrap(engine.currentFiles?.movie)
        XCTAssertEqual(SceneFile.monitorURL(for: movie, 1).lastPathComponent, movie.deletingPathExtension().lastPathComponent + ".monitor2.screen.mov")
        XCTAssertEqual(scene.arrangement, .round, "Follow my mouse, to begin with")
        XCTAssertEqual(shown, [.me, .screen(0)])
        XCTAssertNotNil(box)
        XCTAssertEqual(engine.started, 1)
        XCTAssertTrue(scene.file.scene(at: 0.5).isJustMe)
    }

    func testNewShareTakesFocusAndKeepsThePreviousCapture() async throws {
        try await presenting([one])
        present.focus(.screen(0))
        present.turn(two, on: true)
        try await wait("new share is focused") { self.present.focusedSource == .screen(1) && self.present.monitors.count == 2 }
        XCTAssertEqual(shown.first, .screen(1))
        XCTAssertTrue(shown.contains(.screen(0)))
        XCTAssertTrue(scene.capture(of: .screen(0)) === scene.screen)
        XCTAssertTrue(scene.capture(of: .screen(1)) === captures[92])
        XCTAssertTrue(model.isTaking)
        present.showAllSources()
        XCTAssertNil(present.focusedSource)
        XCTAssertTrue(shown.contains(.screen(0)))
        XCTAssertTrue(shown.contains(.screen(1)))
    }

    func testPinnedScreenStaysOnTheRecordingWhenAnotherScreenIsAdded() async throws {
        try await presenting([one])
        present.pin(.screen(0))
        present.turn(two, on: true)
        try await wait("second capture is ready") { self.present.monitors.count == 2 }
        XCTAssertEqual(present.pinnedSource, .screen(0))
        XCTAssertEqual(shown.filter(\.isScreen), [.screen(0)])
        XCTAssertNotNil(scene.capture(of: .screen(1)))
        stay(on: two)
        XCTAssertEqual(shown.filter(\.isScreen), [.screen(0)])
        present.pin(.screen(0))
        XCTAssertNil(present.pinnedSource)
        XCTAssertEqual(present.focusedSource, .screen(0))
    }

    func testFollowMeUsesClickedShareUntilAnotherClickOrDisplayTransition() async throws {
        try await presenting()
        present.followMe()
        XCTAssertTrue(present.followingMe)
        XCTAssertEqual(present.followedSource, .screen(0))

        // Treat the second capture as a shared window clicked on the first display.
        present.windowForFollowClick = { _ in (123, 456) }
        present.sourceForFollowWindow = { id, _ in id == 123 ? .screen(1) : nil }
        present.followClick()
        XCTAssertEqual(present.followedSource, .screen(1))
        XCTAssertEqual(shown.filter(\.isScreen), [.screen(1)])
        XCTAssertEqual(present.monitor, one)

        present.windowForFollowClick = { _ in (999, 456) }
        mouse = CGPoint(x: 300, y: 300)
        clock += 2
        present.look()
        XCTAssertEqual(present.followedSource, .screen(1))
        present.followClick()
        XCTAssertEqual(present.followedSource, .screen(0))

        mouse = CGPoint(x: two.frame.midX, y: two.frame.midY)
        present.look()
        XCTAssertEqual(present.followedSource, .screen(0))
        clock += 1
        present.look()
        XCTAssertEqual(present.followedSource, .screen(1))
        XCTAssertEqual(present.monitor, two)
    }

    func testActiveSpeakerHoldsThroughNoiseAndSwitchesAfterDwell() {
        let guest = CardSource.guest("guest")
        var speaker = PresenterSpeaker()
        XCTAssertEqual(speaker.pick(from: [(.me, -20), (guest, -37)], at: 0), .me)
        XCTAssertEqual(speaker.pick(from: [(.me, -20), (guest, -17)], at: 0.2), .me)
        XCTAssertEqual(speaker.pick(from: [(.me, -30), (guest, -17)], at: 0.4), .me)
        XCTAssertEqual(speaker.pick(from: [(.me, -30), (guest, -17)], at: 1.1), guest)
        XCTAssertEqual(speaker.pick(from: [(.me, -80), (guest, -80)], at: 1.3), guest)
        XCTAssertEqual(speaker.pick(from: [(.me, -80)], at: 1.5), .me)
    }

    func testSoloPresenterCanFocusTheSecondAngleAndKeepTheScreen() async throws {
        try await presenting([one])
        XCTAssertFalse(scene.podcast)
        scene.secondChanged(CGSize(width: 1920, height: 1080))
        XCTAssertTrue(present.sourceRail.contains { $0.source == .camera2 })
        present.focus(.camera2)
        XCTAssertEqual(present.focusedSource, .camera2)
        XCTAssertEqual(shown.first, .camera2)
        XCTAssertTrue(shown.contains(.screen(0)))
        XCTAssertTrue(scene.capture(of: .screen(0)) === scene.screen)
        present.pin(.camera2)
        XCTAssertEqual(present.pinnedSource, .camera2)
        XCTAssertEqual(shown, [.camera2])
        XCTAssertTrue(scene.capture(of: .screen(0)) === scene.screen)
    }

    func testWithNoTakeAllAreThereFromTheStart() async throws {
        engine.turnOff()
        mouse = CGPoint(x: two.frame.midX, y: two.frame.midY)
        present.start(on: monitors)
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(engine.started, 0, "Turning it on records nothing")
        present.record()
        try await wait("recording") { self.model.isTaking }
        XCTAssertEqual(scene.file.changes.count, 1)
        XCTAssertEqual(scene.file.changes[0].scene.mainScreen, .screen(1), "Where the mouse is")
        XCTAssertEqual(present.monitor, two)
        XCTAssertTrue(two.frame.contains(present.circle))
    }

    // MARK: The mouse

    func testTheVideoGoesOverOnlyAfterTheMouseStayed() async throws {
        try await presenting()
        XCTAssertTrue(present.isWatchingMouse)
        let before = scene.file
        mouse = CGPoint(x: two.frame.midX, y: two.frame.midY)
        present.look()
        clock += 0.5
        present.look()
        XCTAssertEqual(main, .screen(0))
        // Passing through: back before a second, and over again. It counts anew.
        mouse = CGPoint(x: 100, y: 100)
        present.look()
        mouse = CGPoint(x: two.frame.midX, y: two.frame.midY)
        clock += 0.6
        present.look()
        clock += 0.6
        present.look()
        XCTAssertEqual(main, .screen(0))
        XCTAssertEqual(scene.file, before)
        engine.currentTime = 5
        clock += 0.4
        present.look()
        XCTAssertEqual(main, .screen(1))
        XCTAssertEqual(shown, [.me, .screen(1)])
        XCTAssertEqual(scene.file.scene(at: 4.9).mainScreen, .screen(0))
        XCTAssertEqual(scene.file.scene(at: 5.1).mainScreen, .screen(1), "Noted when it switched")
        XCTAssertEqual(present.monitor, two)
    }

    func testAMonitorThatIsNotRecordedChangesNothing() async throws {
        monitors = [one, two, three]
        try await presenting([one, two])
        let before = scene.file
        stay(on: three)
        clock += 5
        present.look()
        XCTAssertEqual(main, .screen(0))
        XCTAssertEqual(scene.file, before)
        XCTAssertEqual(present.monitor, one)
    }

    func testOneMonitorAsksNothingOfTheMouse() async throws {
        try await presenting([one])
        XCTAssertFalse(present.isWatchingMouse)
        XCTAssertEqual(scene.sources, [.me, .screen(0)])
        XCTAssertTrue(scene.monitors.isEmpty)
    }

    func testTheFaceMovesOver() async throws {
        try await presenting()
        present.faceMoved(to: CGRect(x: 200, y: 780, width: 200, height: 200))
        XCTAssertEqual(box?.x ?? 0, 300 / 1920, accuracy: 0.001)
        stay(on: two)
        XCTAssertTrue(two.frame.contains(present.circle))
        XCTAssertEqual((present.circle.midX - two.frame.minX) / two.frame.width, 300 / 1920, accuracy: 0.001, "The same spot")
        XCTAssertEqual(box?.x ?? 0, 300 / 1920, accuracy: 0.001)
        XCTAssertEqual(box?.y ?? 0, 200 / 1080, accuracy: 0.001)
        XCTAssertEqual(present.windows.wanted.face, present.circle)
    }

    func testDraggingTheFaceToAnotherMonitorMakesItTheMainOne() async throws {
        try await presenting()
        mouse = CGPoint(x: two.frame.midX, y: two.frame.midY)
        engine.currentTime = 3
        present.faceMoved(to: CGRect(x: 2500, y: 600, width: 200, height: 200))
        XCTAssertEqual(present.monitor, two)
        XCTAssertEqual(main, .screen(1))
        XCTAssertEqual(present.circle.minX, 2500)
        XCTAssertEqual(box?.x ?? 0, (2600 - 1920) / 2560, accuracy: 0.001)
    }

    // MARK: The three ways

    func testTheThreeWaysCanBeSwitchedWhileRecording() async throws {
        try await presenting()
        engine.currentTime = 3
        present.setWay(.side)
        XCTAssertEqual(scene.arrangement, .monitors)
        XCTAssertEqual(Set(shown), [.me, .screen(0), .screen(1)])
        XCTAssertEqual(main, .screen(0))
        XCTAssertNotNil(box, "Your face is over the main one")
        engine.currentTime = 4
        stay(on: two)
        XCTAssertEqual(main, .screen(1), "Side by side the main one is noted too")
        XCTAssertGreaterThan(box?.x ?? 0, 0.5, "And your face is on it")
        engine.currentTime = 5
        present.setWay(.staggered)
        XCTAssertEqual(scene.arrangement, .staggered)
        XCTAssertEqual(main, .screen(1))
        engine.currentTime = 6
        present.setWay(.follow)
        XCTAssertEqual(scene.arrangement, .round)
        XCTAssertEqual(shown, [.me, .screen(1)])
        XCTAssertEqual(scene.file.scene(at: 2.5).arrangement, .round)
        XCTAssertEqual(scene.file.scene(at: 3.5).arrangement, .monitors)
        XCTAssertEqual(scene.file.scene(at: 4.5).mainScreen, .screen(1))
        XCTAssertEqual(scene.file.scene(at: 5.5).arrangement, .staggered)
        XCTAssertEqual(scene.file.scene(at: 6.5).arrangement, .round)
        XCTAssertEqual(present.way, .follow)
    }

    func testStartingSideBySide() async throws {
        present.setWay(.side)
        try await presenting()
        XCTAssertEqual(scene.arrangement, .monitors)
        XCTAssertEqual(Set(shown), [.me, .screen(0), .screen(1)])
        present.showFace(false)
        XCTAssertFalse(present.showsFace)
        XCTAssertEqual(scene.arrangement, .monitors)
        XCTAssertNil(present.windows.wanted.face)
        XCTAssertEqual(present.windows.wanted.rims.count, 2)
        present.showFace(true)
        XCTAssertTrue(present.showsFace)
    }

    func testALayoutPickedByHandIsNotFought() async throws {
        try await presenting()
        scene.quick(1)
        XCTAssertTrue(scene.scene.isJustMe)
        stay(on: two)
        XCTAssertTrue(scene.scene.isJustMe)
        XCTAssertEqual(present.monitor, two, "The face still goes with the mouse")
        present.setWay(.side)
        XCTAssertEqual(scene.arrangement, .monitors, "Asking for a way lays it out")
        XCTAssertEqual(main, .screen(1))
    }

    // MARK: Windows and menu

    func testARimOnEveryRecordedMonitor() async throws {
        monitors = [one, two, three]
        try await presenting([one, three])
        XCTAssertEqual(present.windows.wanted.rims, [91: one.frame, 93: three.frame])
        present.back()
        XCTAssertTrue(present.windows.wanted.rims.isEmpty)
    }

    func testTheMenu() async throws {
        func titles(_ menu: NSMenu) -> [String] { menu.items.filter { !$0.isSeparatorItem }.map(\.title) }
        let before = NSMenu()
        present.fillStart(before, with: present.menu)
        // Sources come from Share screen. The menu must not offer a shortcut to an unselected display.
        XCTAssertEqual(titles(before), [PresenterModeButton.name])
        let start = try XCTUnwrap(before.items.first)
        XCTAssertNil(start.submenu)
        XCTAssertNotNil(start.action)
        try await presenting()
        let menu = NSMenu()
        present.menu.menuNeedsUpdate(menu)
        XCTAssertTrue(titles(menu).contains("Show"))
        XCTAssertFalse(titles(menu).contains("Monitor"))
        let show = try XCTUnwrap(menu.items.first { $0.title == "Show" }?.submenu)
        XCTAssertEqual(titles(show), ["Follow My Mouse", "Side by Side", "Staggered"])
        XCTAssertEqual(show.items.map(\.state), [.on, .off, .off])
        let after = NSMenu()
        present.fillStart(after, with: present.menu)
        XCTAssertTrue(after.items.isEmpty)
    }

    // MARK: Unplugged

    func testTheSecondIsUnplugged() async throws {
        try await presenting()
        monitors = [one]
        present.screensChanged()
        XCTAssertTrue(present.isOn)
        XCTAssertEqual(present.monitors, [one])
        XCTAssertEqual(model.problem, "Wall was unplugged. Your take goes on without it.")
        XCTAssertEqual(scene.sources, [.me, .screen(0)])
        XCTAssertEqual(shown, [.me, .screen(0)])
        XCTAssertEqual(box?.width ?? 0, present.circle.width / 1920, accuracy: 0.001, "Your face stays where you have it")
        XCTAssertFalse(present.isWatchingMouse)
        XCTAssertEqual(present.windows.wanted.rims.count, 1)
        XCTAssertEqual(model.state, .recording)
        // Back again: not added by itself.
        monitors = [one, two]
        present.screensChanged()
        XCTAssertEqual(present.monitors, [one])
    }

    func testTheFirstIsUnplugged() async throws {
        present.setWay(.side)
        try await presenting()
        monitors = [two]
        engine.currentTime = 3
        present.screensChanged()
        XCTAssertTrue(present.isOn)
        XCTAssertEqual(present.monitor, two)
        XCTAssertNil(scene.screenSize)
        XCTAssertEqual(scene.sources, [.me, .screen(1)])
        XCTAssertEqual(main, .screen(1))
        XCTAssertEqual(shown, [.me, .screen(1)])
        XCTAssertEqual(scene.arrangement, .round, "One left fills the picture")
        XCTAssertEqual(model.problem, "Desk was unplugged. Your take goes on without it.")
        XCTAssertTrue(two.frame.contains(present.circle))
        XCTAssertNotNil(box)
        XCTAssertEqual(scene.file.scene(at: 2.5).mainScreen, .screen(0))
        XCTAssertFalse(scene.file.scene(at: 3.5).shows(.screen(0)))
        // The last one too: as with one.
        monitors = []
        present.screensChanged()
        XCTAssertFalse(present.isOn)
        XCTAssertEqual(model.problem, "Wall was unplugged. Your take goes on with just you.")
        XCTAssertTrue(scene.scene.isJustMe)
        XCTAssertTrue(scene.sources == [.me])
        XCTAssertEqual(model.state, .recording)
    }

    func testTheMainOneIsUnpluggedAndTheMouseSaysWhichIsNext() async throws {
        monitors = [one, two, three]
        try await presenting()
        stay(on: two)
        XCTAssertEqual(main, .screen(1))
        mouse = CGPoint(x: three.frame.midX, y: three.frame.midY)
        monitors = [one, three]
        present.screensChanged()
        XCTAssertEqual(main, .screen(2))
        XCTAssertEqual(present.monitor, three)
        XCTAssertEqual(shown, [.me, .screen(2)])
        XCTAssertTrue(three.frame.contains(present.circle))
        XCTAssertTrue(present.isWatchingMouse)
    }

    func testOneCaptureStopsByItself() async throws {
        try await presenting()
        captures[92]?.onChange?(nil, nil)
        try await wait("dropped") { self.present.monitors == [self.one] }
        XCTAssertEqual(model.problem, "macOS stopped sharing Wall. Your take goes on without it.")
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(scene.sources, [.me, .screen(0)])
    }

    func testAProblemInOneCaptureStopsNothing() async throws {
        try await presenting()
        captures[92]?.onProblem?("The disk is slow.")
        XCTAssertTrue(model.problem?.contains("Monitor 2: The disk is slow.") == true, model.problem ?? "")
        XCTAssertEqual(present.monitors, [one, two])
        XCTAssertEqual(model.state, .recording)
    }

    func testOneThatCantBeRecordedAtTheStartLeavesTheTake() async throws {
        refuses = [92]
        model.record()
        present.start(on: monitors)
        try await wait("given up") { self.present.phase == .off && self.model.problem != nil }
        XCTAssertEqual(model.problem, "OpenCam could not record Wall: No.")
        XCTAssertEqual(model.state, .recording)
        XCTAssertTrue(scene.monitors.isEmpty)
        XCTAssertNil(scene.screenSize)
        XCTAssertTrue(scene.scene.isJustMe)
    }

    // MARK: Stop, pause, back

    func testPauseResumeAndStop() async throws {
        try await presenting()
        let movie = try XCTUnwrap(engine.currentFiles?.movie)
        model.togglePause()
        stay(on: two)
        XCTAssertEqual(main, .screen(1))
        model.togglePause()
        XCTAssertEqual(model.state, .recording)
        present.stop()
        try await wait("saved") { !self.present.isOn && !self.model.hasTake }
        XCTAssertFalse(present.isWatchingMouse)
        XCTAssertFalse(scene.hasScreen)
        XCTAssertTrue(scene.monitors.isEmpty)
        XCTAssertNil(model.problem)
        let saved = try XCTUnwrap(SceneFile.load(for: movie))
        XCTAssertEqual(saved.changes.last?.scene.mainScreen, .screen(1), "Closing it adds nothing")
    }

    func testBackAndPresentAgainInTheSameTakeGivesNewNumbers() async throws {
        try await presenting()
        present.back()
        XCTAssertTrue(scene.scene.isJustMe)
        XCTAssertFalse(scene.hasScreen)
        XCTAssertTrue(scene.monitors.isEmpty)
        present.start(on: monitors)
        try await wait("again") { self.present.isOn }
        XCTAssertEqual(scene.sources, [.me, .screen(0), .screen(2)], "The second file of the first time is not written over")
    }

    func testTheNextTakeStartsItsNumbersAnew() async throws {
        engine.movies.append(try await DrawnTakes.make(dir, 2, title: "x", wide: true, seconds: 3))
        try await presenting()
        present.stop()
        try await wait("saved") { !self.present.isOn && !self.model.hasTake }
        present.start(on: monitors)
        try await wait("presenting again") { self.present.isOn }
        present.record()
        XCTAssertEqual(engine.started, 2)
        XCTAssertEqual(scene.sources, [.me, .screen(0), .screen(1)])
    }

    func testRemoveScreenTakesAll() async throws {
        try await presenting()
        scene.removeMonitors()
        scene.screen.onChange?(nil, nil)
        try await wait("back") { !self.present.isOn }
        XCTAssertFalse(scene.hasScreen)
        XCTAssertEqual(model.state, .recording)
    }

    // MARK: Pictures, when RECORDER_SHOTS names a folder. Drawn in memory.

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let folder = URL(fileURLWithPath: out)
        func save(_ image: CGImage, _ name: String) throws {
            try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
        }
        monitors = [one, two, three]
        let pictures: [CGDirectDisplayID: CGImage] = [91: Self.page(1920, 1080, 0.58, "1"), 92: Self.page(2560, 1440, 0.08, "2"), 93: Self.page(1280, 720, 0.33, "3")]
        present.still = { pictures[$0.id] }
        for count in [2, 3] {
            monitors = Array([one, two, three].prefix(count))
            present.press()
            if count == 3 { present.tickAll() } else { present.tick(two) }
            try await Task.sleep(for: .milliseconds(100))
            try save(try await Self.picture(PresentChoices(present: present).background(Color(hex: 0x2a2d33), in: RoundedRectangle(cornerRadius: 12))), "choices-\(count)")
            UserDefaults.standard.removeObject(forKey: "presentMonitors")
            if count == 2 {
                present.tick(two)
                try save(try await Self.picture(PresentChoices(present: present).background(Color(hex: 0x2a2d33), in: RoundedRectangle(cornerRadius: 12))), "choices-one-ticked")
            }
            present.choosing = false
        }

        monitors = [one, two, three]
        try await presenting()
        let preview = model.preview
        preview.frame = CGRect(x: 0, y: 0, width: 960, height: 540)
        func stand(_ on: CALayer, _ image: CGImage) -> CALayer {
            let new = CALayer()
            new.contents = image
            new.contentsGravity = .resize
            on.addSublayer(new)
            return new
        }
        var stands = [(CALayer, CALayer)]()
        for (id, capture) in captures { stands.append((capture.display, stand(capture.display, pictures[id]!))) }
        func camera(_ l: CALayer) -> CALayer? { l is AVCaptureVideoPreviewLayer ? l : l.sublayers?.lazy.compactMap(camera).first }
        let me = try XCTUnwrap(camera(try XCTUnwrap(preview.layer)))
        stands.append((me, stand(me, Self.person())))
        /// At once, or the picture is taken in the middle of a move.
        func place() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (on, new) in stands { new.frame = on.bounds }
            CATransaction.commit()
        }
        for way in MonitorWay.allCases {
            present.setWay(way)
            stay(on: two)
            try await Task.sleep(for: .milliseconds(100))
            preview.needsLayout = true
            preview.layout()
            place()
            try save(try Self.draw(try XCTUnwrap(preview.layer), scale: 1), "live-\(way.rawValue)")
            stay(on: one)
        }
        monitors = [one, three]
        present.setWay(.staggered)
        present.screensChanged()
        preview.layout()
        place()
        try save(try Self.draw(try XCTUnwrap(preview.layer), scale: 1), "live-after-unplug")
    }

    private static func page(_ w: Int, _ h: Int, _ hue: CGFloat, _ name: String) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(NSColor(hue: hue, saturation: 0.55, brightness: 0.55, alpha: 1).cgColor)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setFillColor(NSColor.white.cgColor)
        c.fill(CGRect(x: w / 10, y: h / 8, width: w * 8 / 10, height: h * 3 / 4))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        (name as NSString).draw(at: CGPoint(x: Double(w) * 0.45, y: Double(h) * 0.3), withAttributes: [.font: NSFont.boldSystemFont(ofSize: Double(h) * 0.4), .foregroundColor: NSColor.darkGray])
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()!
    }

    private static func person() -> CGImage {
        let c = CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        DrawnTakes.person(c, CGSize(width: 1280, height: 720), hue: 0.58, sway: 0)
        return c.makeImage()!
    }

    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    /// In a window that is never shown.
    private static func picture(_ view: some View) async throws -> CGImage {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.cgImage)
    }

    private static func draw(_ root: CALayer, scale: CGFloat) throws -> CGImage {
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice()), w = Int(root.bounds.width * scale), h = Int(root.bounds.height * scale)
        let kind = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        kind.usage = [.renderTarget, .shaderRead]
        kind.storageMode = .shared
        let texture = try XCTUnwrap(gpu.makeTexture(descriptor: kind)), queue = try XCTUnwrap(gpu.makeCommandQueue())
        let top = CALayer()
        top.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        top.position = CGPoint(x: w / 2, y: h / 2)
        root.anchorPoint = .zero
        root.position = .zero
        top.addSublayer(root)
        defer { root.removeFromSuperlayer() }
        let r = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        r.layer = top
        r.bounds = top.bounds
        CATransaction.flush()
        r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        r.addUpdate(top.bounds)
        r.render()
        r.endFrame()
        let end = queue.makeCommandBuffer()
        end?.commit()
        end?.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        bytes = (0..<h).reversed().flatMap { bytes[$0 * w * 4..<($0 + 1) * w * 4] }
        let c = try XCTUnwrap(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        return try XCTUnwrap(c.makeImage())
    }

    // MARK: Real files

    /// A made-up camera and two monitors, written as a take writes them.
    private func recording(_ body: (SceneModel, TakeFiles, _ end: () -> Double) async throws -> Void) async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let clock = CMClockGetHostTimeClock(), camera = DispatchQueue(label: "test.camera")
        let film = Self.picture(640, 360, 90), glass = Self.picture(1280, 720, 140), wall = Self.picture(800, 600, 200)
        let feed = DispatchSource.makeTimerSource(flags: .strict, queue: camera)
        feed.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .nanoseconds(0))
        feed.setEventHandler { if let sb = SelfTest.sample(film, clock.time) { take.appendVideo(sb) } }
        let scene = SceneModel()
        scene.screen.onChange?(CGSize(width: 1280, height: 720), nil)
        _ = try await scene.addMonitor { $0.onChange?(CGSize(width: 800, height: 600), nil) }
        let screens = [(scene.screen, glass), (try XCTUnwrap(scene.monitors[1]), wall)]
        let pictures = screens.enumerated().map { n, one in
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: DispatchQueue(label: "test.monitor.\(n)"))
            t.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .nanoseconds(0))
            t.setEventHandler { one.0.onQueue { one.0.got(one.1) } }
            t.resume()
            return t
        }
        feed.resume()
        try await Task.sleep(for: .milliseconds(300))
        let time: () -> CMTime? = { CMTime(seconds: take.seconds(at: clock.time), preferredTimescale: 48000) }
        scene.begin()
        scene.screen.begin({ SceneFile.screenURL(for: files.movie, $0) }, time: time)
        scene.beginMonitors(files.movie, time: time)
        try await body(scene, files) { take.seconds(at: clock.time) }
        let end = take.seconds(at: clock.time)
        feed.cancel()
        pictures.forEach { $0.cancel() }
        _ = await withCheckedContinuation { go in camera.async { take.finish { go.resume(returning: $0) } } }
        let problems: [String?] = await withCheckedContinuation { go in scene.finish(at: end) { go.resume(returning: [$0, $1, $2]) } }
        XCTAssertEqual(problems, [nil, nil, nil])
        scene.removeMonitors()
    }

    func testBothMonitorsAreFilesAsLongAsTheCameras() async throws {
        var movie: URL!
        try await recording { _, files, _ in
            movie = files.movie
            try await Task.sleep(for: .seconds(2))
        }
        XCTAssertTrue(SceneFile.monitorURL(for: movie, 1).lastPathComponent.hasSuffix(".monitor2.screen.mov"))
        XCTAssertEqual(SceneFile.monitorURLs(for: movie), [[SceneFile.monitorURL(for: movie, 1)]])
        let camera = try await Self.times(movie)
        for (url, size) in [(SceneFile.screenURL(for: movie), CGSize(width: 1280, height: 720)), (SceneFile.monitorURL(for: movie, 1), CGSize(width: 800, height: 600))] {
            let file = try await Self.times(url)
            XCTAssertEqual(file.start, 0, accuracy: 0.001, url.lastPathComponent)
            XCTAssertEqual(file.length, camera.length, accuracy: 0.1, url.lastPathComponent)
            XCTAssertEqual(file.size, size, "Its own size, never scaled")
        }
    }

    func testATakeThatIsNeverFinishedKeepsBothMonitors() async throws {
        try await recording { _, files, elapsed in
            try await Task.sleep(for: .seconds(2.5))
            let at = elapsed()
            // The app is gone now: what is on disk is what there is.
            for url in [SceneFile.screenURL(for: files.movie), SceneFile.monitorURL(for: files.movie, 1)] {
                let copy = dir.appendingPathComponent("abandoned-" + url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                let file = try await Self.times(copy)
                XCTAssertEqual(file.start, 0, accuracy: 0.001, url.lastPathComponent)
                XCTAssertGreaterThan(file.length, at - 1.1, url.lastPathComponent)
            }
        }
    }

    private static func picture(_ w: Int, _ h: Int, _ shade: Int32) -> CVPixelBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CVPixelBufferLockBaseAddress(pb!, [])
        for p in 0..<2 { memset(CVPixelBufferGetBaseAddressOfPlane(pb!, p), p == 0 ? shade : 128, CVPixelBufferGetBytesPerRowOfPlane(pb!, p) * CVPixelBufferGetHeightOfPlane(pb!, p)) }
        CVPixelBufferUnlockBaseAddress(pb!, [])
        return pb!
    }

    private static func times(_ url: URL) async throws -> (start: Double, length: Double, size: CGSize) {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first, url.lastPathComponent)
        let (range, size) = try await track.load(.timeRange, .naturalSize)
        return (range.start.seconds, range.duration.seconds, size)
    }
}
