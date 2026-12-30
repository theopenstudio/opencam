import AppKit
import Combine
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import XCTest

/// A guest is in the room: a recording starts by itself, and while nothing is recorded, the pill, the menu bar and the Studio say so.
/// And presenter mode on and off with a guest is one take.
/// A made-up camera, monitors and call server. Nothing is on the screen, and nothing goes out.
@MainActor
final class NotRecordingTests: XCTestCase {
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
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("not-recording-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        // On for the tests about it.
        model.notRecording.starts = { false }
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

        // Never the real mouse: it can be over a made-up monitor.
        present.mouse = { CGPoint(x: 960, y: 540) }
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

    private var not: NotRecording { model.notRecording }
    private var pill: PresentPill { present.windows.pillNow }

    /// Who is in the call now. `visits`: a name that came again.
    private func arrive(_ names: [String], visits: [String: String] = [:]) async throws {
        let all = names.map { CallGuest(id: "guest-\($0.lowercased())", name: $0, visit: visits[$0] ?? "1") }
        for one in all { model.call.admit(one.id, visit: one.visit) }
        page.onMessage?(.state(.init(room: .connected, guests: all)))
        try await Task.sleep(for: .milliseconds(80))
    }

    private func room() async throws {
        XCTAssertTrue(model.openStream())
        try await wait("live") { self.model.call.isLive }
        page.onMessage?(.state(.init(room: .connected)))
        try await Task.sleep(for: .milliseconds(80))
    }

    private func on() async throws {
        present.start(on: [one])
        try await wait("presenting") { self.present.isOn }
    }

    private func said(_ words: String) -> PresentModel.Door { .guest(.not(words)) }

    // MARK: What it says

    func testAloneThePillSaysPresentingAndWithAGuestNotRecording() async throws {
        try await room()
        try await on()
        XCTAssertFalse(not.isOn)
        XCTAssertFalse(pill.unrecorded)
        XCTAssertEqual(present.mark.title, "Presenting")
        try await arrive(["Ana"])
        XCTAssertTrue(not.isOn)
        XCTAssertTrue(pill.unrecorded)
        XCTAssertFalse(pill.taking)
        XCTAssertEqual(present.mark.title, "Not recording")
        XCTAssertEqual(present.mark.tint, .systemOrange)
        present.record()
        XCTAssertTrue(model.isTaking)
        XCTAssertFalse(not.isOn)
        XCTAssertFalse(pill.unrecorded)
        XCTAssertEqual(present.mark.tint, .systemRed)
        model.stop()
        try await wait("saved") { !self.model.hasTake }
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(present.isOn)
        XCTAssertTrue(pill.unrecorded, "The guest is still there and the take is over")
        try await arrive([])
        XCTAssertFalse(pill.unrecorded)
        XCTAssertEqual(present.mark.title, "Presenting")
    }

    func testTheNoticeStaysUntilRecordAndIsNotSaidAgainForWhoWasThere() async throws {
        try await room()
        try await on()
        present.noticeFor = 0.1
        try await arrive(["Ana"])
        try await wait("the link's line is over") { self.present.door == self.said("Ana is here. You're not recording.") }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(present.door, said("Ana is here. You're not recording."), "It stays")
        XCTAssertNotNil(present.windows.dropped)
        try await arrive(["Ana", "Ben"])
        XCTAssertEqual(present.door, said("Ana and Ben are here. You're not recording."))
        not.record()
        XCTAssertTrue(model.isTaking)
        XCTAssertEqual(engine.started, 1)
        XCTAssertNil(not.notice)
        try await arrive(["Ana", "Ben", "Cleo"])
        model.stop()
        try await wait("saved") { !self.model.hasTake }
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertNil(not.notice, "They were all in the take")
        XCTAssertTrue(not.isOn, "The words stay")
        try await arrive(["Ana", "Ben", "Cleo", "Dan"])
        XCTAssertEqual(not.notice, .not("Dan is here. You're not recording."))
    }

    func testClosedItIsGoneForThatVisitAndTheLastGuestTakesItAlong() async throws {
        try await room()
        try await arrive(["Ana"])
        XCTAssertNotNil(not.notice)
        not.close()
        XCTAssertNil(not.notice)
        XCTAssertTrue(not.isOn)
        // The line dropped for a moment: the same visit.
        try await arrive([])
        try await arrive(["Ana"])
        XCTAssertNil(not.notice)
        // They left and came again.
        try await arrive([])
        try await arrive(["Ana"], visits: ["Ana": "2"])
        XCTAssertNotNil(not.notice)
        try await arrive([])
        XCTAssertNil(not.notice)
        XCTAssertFalse(not.isOn)
    }

    func testTheDoorGoesFirstAndAMessageWaits() async throws {
        try await room()
        try await on()
        present.noticeFor = 30
        try await arrive(["Ana"])
        let words = said("Ana is here. You're not recording.")
        present.say(.message(from: "guest-ana", name: "Ana", text: "Hi"))
        XCTAssertEqual(present.door, words)
        present.linkCopied()
        XCTAssertEqual(present.door, .copied)
        let knock = CallKnock(id: "guest-ben", name: "Ben", proof: "", visit: "1")
        present.knocks = { [knock] }
        XCTAssertEqual(present.door, .knock(knock, more: 0, letting: false))
        present.knocks = { [] }
        present.say(.message(from: "guest-ana", name: "Ana", text: "Hi"))
        not.close()
        XCTAssertEqual(present.door, .message(from: "guest-ana", name: "Ana", text: "Hi"))
    }

    func testInTheStudioWithoutPresenterModeRecordStartsATake() async throws {
        try await room()
        try await arrive(["Ana"])
        XCTAssertEqual(not.notice, .not("Ana is here. You're not recording."))
        not.record()
        XCTAssertTrue(model.isTaking)
        XCTAssertFalse(present.isOn)
        XCTAssertNil(not.notice)
        XCTAssertFalse(not.isOn)
        model.togglePause()
        XCTAssertFalse(not.isOn, "A paused take is a take")
    }

    func testAStartThatFailsBringsTheNoticeBack() async throws {
        engine.turnOff()
        engine.slow = true
        try await room()
        try await arrive(["Ana"])
        model.recordNew()
        XCTAssertTrue(model.warming)
        XCTAssertNil(not.notice, "It is starting")
        XCTAssertTrue(not.isOn, "And isn't recording yet")
        // Record again is the same, impatient press.
        model.recordNew()
        XCTAssertTrue(model.warming)
        // The camera doesn't come.
        model.stopWarming()
        XCTAssertFalse(model.warming)
        XCTAssertEqual(not.notice, .not("Ana is here. You're not recording."))
        engine.slow = false
    }

    // MARK: One take

    /// Presenter mode on and off, three times, with a guest in the room and a take running.
    func testOnAndOffWithAGuestIsOneTake() async throws {
        try await room()
        let here = try XCTUnwrap(rooms.here)
        try await arrive(["Ana"])
        var states: [EngineState] = [], phases: [CallModel.Phase] = [], watching: Set<AnyCancellable> = []
        model.record()
        model.$state.sink { states.append($0) }.store(in: &watching)
        model.call.$phase.sink { phases.append($0) }.store(in: &watching)
        let files = try XCTUnwrap(engine.currentFiles)
        func check(_ when: String) {
            XCTAssertEqual(model.state, .recording, when)
            XCTAssertEqual(engine.started, 1, when)
            XCTAssertEqual(engine.currentFiles, files, when)
            XCTAssertEqual(rooms.here, here, when)
            XCTAssertTrue(model.call.isLive, when)
            XCTAssertEqual(model.call.guests.map(\.id), ["guest-ana"], when)
            let parts = model.call.parts(of: files.baseName)
            XCTAssertEqual(parts.map(\.start), [0], "Ana is told once to record, \(when)")
            XCTAssertNil(parts.first?.end, "And never to stop, \(when)")
        }
        for turn in 1...3 {
            engine.currentTime = Double(turn * 2)
            try await on()
            try await Task.sleep(for: .milliseconds(100))
            check("on \(turn)")
            XCTAssertFalse(pill.unrecorded)
            engine.currentTime = Double(turn * 2 + 1)
            present.toggle()
            XCTAssertFalse(present.isOn)
            // At once, before anything else has run: the Studio is there with the take.
            XCTAssertTrue(model.recording, "The Studio is on screen")
            check("off \(turn)")
            try await Task.sleep(for: .milliseconds(100))
            check("after off \(turn)")
            XCTAssertNil(model.problem)
            XCTAssertNil(not.notice)
        }
        XCTAssertEqual(states, [.recording], "It never left recording")
        XCTAssertEqual(Set(phases), [.on], "And the call never ended")
        model.stop()
        try await wait("saved") { !self.model.hasTake }
        XCTAssertEqual(engine.started, 1)
    }

    /// Off with nothing recorded: the Studio goes on saying it.
    func testOffWithNothingRecordedTheStudioSaysNotRecording() async throws {
        try await room()
        try await on()
        try await arrive(["Ana"])
        present.back()
        XCTAssertFalse(present.isOn)
        XCTAssertTrue(not.isOn)
        XCTAssertEqual(not.notice, .not("Ana is here. You're not recording."))
        XCTAssertNotNil(rooms.here)
        XCTAssertTrue(model.call.isLive)
    }

    // MARK: By itself

    private func saved() async throws {
        try await wait("saved") { !self.model.hasTake && !self.model.isTaking }
        try await Task.sleep(for: .milliseconds(80))
    }

    func testTheSettingIsOnUntilItIsTurnedOff() {
        let d = UserDefaults.standard, had = d.object(forKey: NotRecording.startsKey)
        defer { d.set(had, forKey: NotRecording.startsKey) }
        let fresh = NotRecording(model)
        d.removeObject(forKey: NotRecording.startsKey)
        XCTAssertTrue(fresh.starts())
        d.set(false, forKey: NotRecording.startsKey)
        XCTAssertFalse(fresh.starts())
    }

    func testInTheStudioTheFirstGuestStartsATake() async throws {
        not.starts = { true }
        try await room()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(engine.started, 0, "Nobody is in the room")
        try await arrive(["Ana"])
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.started, 1)
        XCTAssertEqual(not.notice, .started("Ana is here. Recording."))
        XCTAssertFalse(not.isOn)
        XCTAssertFalse(present.isOn)
        let files = try XCTUnwrap(engine.currentFiles)
        XCTAssertEqual(model.call.parts(of: files.baseName).map(\.start), [0], "Ana is told that it records")
        try await arrive(["Ana", "Ben"])
        XCTAssertEqual(engine.currentFiles, files, "The take goes on")
        XCTAssertEqual(not.notice, .started("Ana is here. Recording."), "One notice")
        not.close()
        XCTAssertNil(not.notice)
        XCTAssertTrue(model.isTaking)
    }

    func testPauseInTheNoticePausesAndNothingGoesOnByItself() async throws {
        not.starts = { true }
        try await room()
        try await arrive(["Ana"])
        let files = try XCTUnwrap(engine.currentFiles)
        XCTAssertNotNil(not.notice)
        not.pause()
        XCTAssertEqual(model.state, .paused)
        XCTAssertNil(not.notice, "It isn't recording now, so it doesn't say so")
        not.pause()
        XCTAssertEqual(model.state, .paused, "Never the other way")
        try await arrive(["Ana", "Ben"])
        try await arrive([])
        try await arrive(["Ana"], visits: ["Ana": "2"])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(engine.started, 1)
        model.togglePause()
        XCTAssertEqual(model.state, .recording)
        XCTAssertNil(not.notice)
    }

    func testInPresenterModeTheFirstGuestStartsATake() async throws {
        not.starts = { true }
        not.startedFor = 0.3
        try await room()
        try await on()
        XCTAssertEqual(engine.started, 0)
        XCTAssertEqual(present.mark.title, "Presenting")
        try await arrive(["Ana"])
        XCTAssertEqual(engine.started, 1)
        XCTAssertTrue(present.isOn)
        XCTAssertTrue(pill.taking)
        XCTAssertFalse(pill.unrecorded)
        XCTAssertEqual(present.mark.tint, .systemRed)
        try await wait("said at the pill") { self.present.door == .guest(.started("Ana is here. Recording.")) }
        try await wait("it goes by itself") { self.not.notice == nil }
        XCTAssertNotEqual(present.door, .guest(.started("Ana is here. Recording.")))
        XCTAssertTrue(model.isTaking)
    }

    func testSomebodyAtTheDoorStartsNothing() async throws {
        not.starts = { true }
        try await room()
        page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: "guest-ana", name: "Ana", visit: "1")])))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(engine.started, 0)
        XCTAssertFalse(not.isOn)
        XCTAssertNil(not.notice)
        try await arrive(["Ana"])
        XCTAssertEqual(engine.started, 1)
    }

    func testStoppedItDoesNotStartAgainInThisVisit() async throws {
        not.starts = { true }
        try await room()
        try await arrive(["Ana"])
        XCTAssertEqual(engine.started, 1)
        model.stop()
        try await saved()
        XCTAssertEqual(engine.started, 1)
        XCTAssertTrue(not.isOn)
        // The line dropped, Ana reloaded, and Ben came.
        try await arrive([])
        try await arrive(["Ana"])
        try await arrive(["Ana"], visits: ["Ana": "2"])
        try await arrive(["Ana", "Ben"], visits: ["Ana": "2"])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(engine.started, 1)
        XCTAssertTrue(not.isOn)
        XCTAssertEqual(not.notice, .not("Ana and Ben are here. You're not recording."))
        not.record()
        XCTAssertEqual(engine.started, 2, "Only you start the next one")
    }

    func testCancelledItDoesNotStartAgainAndTheNextVisitCountsAfresh() async throws {
        not.starts = { true }
        try await room()
        let here = try XCTUnwrap(rooms.here)
        // Stopped by you before anybody came counts too.
        model.record()
        model.cancelTake()
        try await saved()
        try await arrive(["Ana"])
        XCTAssertEqual(engine.started, 1)
        XCTAssertTrue(not.isOn)
        page.onMessage?(.state(.init(room: .connected)))
        rooms.leave()
        XCTAssertNil(rooms.here)
        try await wait("left") { !self.model.call.isLive }
        try await room()
        XCTAssertNotNil(rooms.here)
        _ = here
        try await arrive(["Ana"], visits: ["Ana": "3"])
        XCTAssertEqual(engine.started, 2, "The next time in the room")
    }

    func testARunningTakeGoesOnAndAPausedOneStaysPaused() async throws {
        not.starts = { true }
        try await room()
        model.record()
        let files = try XCTUnwrap(engine.currentFiles)
        model.togglePause()
        XCTAssertEqual(model.state, .paused)
        try await arrive(["Ana"])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertEqual(engine.started, 1)
        XCTAssertNil(not.notice)
    }

    func testACameraThatWarmsUpIsWaitedForAndThenItStarts() async throws {
        not.starts = { true }
        engine.turnOff()
        engine.slow = true
        try await room()
        try await arrive(["Ana"])
        XCTAssertTrue(model.warming)
        XCTAssertTrue(not.isOn, "Not yet")
        engine.slow = false
        try await wait("recording") { self.model.isTaking }
        try await wait("said") { self.not.notice == .started("Ana is here. Recording.") }
        XCTAssertEqual(engine.started, 1)
    }

    func testTakenBackWhileTheCameraWarmsUpItStaysOff() async throws {
        not.starts = { true }
        engine.turnOff()
        engine.slow = true
        try await room()
        try await arrive(["Ana"])
        XCTAssertTrue(model.warming)
        model.record()
        XCTAssertTrue(model.warming, "Pressed again it still starts")
        model.stopWarming()
        engine.slow = false
        try await Task.sleep(for: .milliseconds(200))
        try await arrive(["Ana", "Ben"])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(engine.started, 0)
        XCTAssertTrue(not.isOn)
        XCTAssertEqual(not.notice, .not("Ana and Ben are here. You're not recording."))
    }

    func testEverybodyLeavesWhileTheCameraWarmsUpNothingIsRecorded() async throws {
        not.starts = { true }
        engine.turnOff()
        engine.slow = true
        try await room()
        try await arrive(["Ana"])
        XCTAssertTrue(model.warming)
        try await arrive([])
        try await wait("taken back") { !self.model.warming }
        engine.slow = false
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(engine.started, 0)
        XCTAssertNil(not.notice)
        try await arrive(["Ana"], visits: ["Ana": "2"])
        try await wait("recording") { self.model.isTaking }
    }

    func testPresenterModeTurnedOffWhileItStartsItStillStarts() async throws {
        not.starts = { true }
        engine.turnOff()
        engine.slow = true
        try await room()
        try await on()
        try await arrive(["Ana"])
        XCTAssertTrue(present.startingTake)
        present.toggle()
        XCTAssertFalse(present.isOn)
        engine.slow = false
        try await wait("recording") { self.model.isTaking }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(engine.started, 1)
        XCTAssertEqual(not.notice, .started("Ana is here. Recording."))
    }

    func testWhenItCannotStartTheNoticeSaysWhyInTheStudio() async throws {
        not.starts = { true }
        engine.movies = []
        try await room()
        try await arrive(["Ana"])
        try await wait("why") { self.not.notice != nil }
        guard case let .not(words) = not.notice else { return XCTFail("\(String(describing: not.notice))") }
        XCTAssertTrue(words.hasPrefix("Ana is here. You're not recording. "), words)
        XCTAssertGreaterThan(words.count, 45, "With the reason: \(words)")
        XCTAssertNil(model.problem, "Said once")
        XCTAssertTrue(not.isOn)
        // It isn't tried over and over, and Record is there.
        engine.movies = [try await DrawnTakes.make(dir, 3, title: "z", wide: true, seconds: 3)]
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(engine.started, 0)
        not.record()
        XCTAssertTrue(model.isTaking)
        XCTAssertNil(not.notice)
    }

    func testWhenItCannotStartTheNoticeSaysWhyAtThePill() async throws {
        not.starts = { true }
        engine.movies = []
        try await room()
        try await on()
        try await arrive(["Ana"])
        try await wait("why") { self.not.notice != nil }
        let said = try XCTUnwrap(not.notice)
        guard case .not = said else { return XCTFail("\(said)") }
        XCTAssertGreaterThan(said.words.count, 45, said.words)
        try await wait("at the pill") { self.present.door == .guest(said) }
        XCTAssertTrue(present.isOn)
        XCTAssertTrue(pill.unrecorded)
        XCTAssertNil(model.problem)
    }

    func testTheLastGuestLeavesAndTheTakeGoesOnUntilYouLeave() async throws {
        not.starts = { true }
        try await room()
        try await arrive(["Ana"])
        let files = try XCTUnwrap(engine.currentFiles)
        try await arrive([])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.currentFiles, files)
        XCTAssertNotNil(rooms.here)
    }

    func testWithTheSettingOffNothingStarts() async throws {
        try await room()
        try await arrive(["Ana"])
        not.starts = { true }
        try await arrive(["Ana"])
        XCTAssertEqual(engine.started, 0, "Turned on later, it is for who comes next")
        XCTAssertEqual(not.notice, .not("Ana is here. You're not recording."))
    }

    // MARK: Pictures

    /// For a person to look at. Only when RECORDER_SHOTS names a folder. Drawn in memory, with no window on the screen.
    func testPictures() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let quiet = PresentModel.Door.guest(.not("Ana is here. You're not recording."))
        let why = PresentModel.Door.guest(.not("Ana is here. You're not recording. The disk is almost full. Free some space before recording."))
        let began = PresentModel.Door.guest(.started("Ana is here. Recording."))
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        /// The pill with what is said over it, on a dark page and on a white one.
        func pills(_ name: String, taking: Bool, unrecorded: Bool, doors: [PresentModel.Door?]) async throws {
            func column(_ ground: Color) -> some View {
                VStack(spacing: 18) {
                    ForEach(Array(doors.enumerated()), id: \.offset) { _, door in
                        VStack(spacing: 0) {
                            if let door { PresentDrop(door: door, model: self.present, chat: self.model.call.chat) }
                            PresentPill(taking: taking, unrecorded: unrecorded, chat: true, model: self.present, clock: self.model.clock)
                        }
                    }
                }
                .padding(24).frame(width: 460).background(ground)
            }
            try await StartShots.save(HStack(spacing: 0) { column(Color(white: 0.3)); column(.white) }, nil, name, out)
        }
        let large = CGSize(width: 1440, height: 900)
        func studio(_ name: String, _ size: CGSize) async throws {
            try await StartShots.save(StartShots.window(model, size).environment(\.colorScheme, .dark), size, name, out)
        }
        try await room()
        try await arrive(["Ana"])
        try await pills("1.138.1-1-pill-not-recording", taking: false, unrecorded: true, doors: [nil, quiet, why])
        try await studio("1.138.1-3-studio-not-recording", large)
        try await studio("1.138.1-4-studio-not-recording-smallest", Fit.smallest)
        // Full picture, once its buttons are gone.
        var full = false
        model.full.isFull = { full }
        model.full.toggle = {}
        model.full.enter()
        full = true
        model.full.didEnter()
        model.full.look(Date().addingTimeInterval(FullPicture.rest + 1))
        try await studio("1.138.1-9-full-picture", large)
        model.full.leave()
        full = false
        model.full.didExit()
        not.close()
        try await studio("1.138.1-5-studio-notice-closed", large)
        try await arrive([])
        not.starts = { true }
        try await arrive(["Ana"], visits: ["Ana": "2"])
        XCTAssertTrue(model.isTaking)
        try await pills("1.138.1-2-pill-recording-started", taking: true, unrecorded: false, doors: [began])
        try await studio("1.138.1-6-studio-recording-started", large)
        not.close()
        try await on()
        present.toggle()
        XCTAssertFalse(present.isOn)
        engine.currentTime = 65
        try await studio("1.138.1-7-studio-after-presenter-mode", large)
        try await StartShots.save(CallSettingsView(model: model, hasSecret: { true }).padding(20).background(Color(white: 0.14)), CGSize(width: 560, height: 900), "1.138.1-8-settings-calls", out)
    }
}
