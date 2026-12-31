@testable import Agents
import AppKit
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import XCTest

/// A recording never ends by accident: one test for each line of the table in docs/features/recording/basics.md.
/// A made-up camera, monitor and call server. Nothing is on the screen, nothing is heard and nothing goes out.
@MainActor
final class TakeEndingTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!, page: CallPage!
    private var was: [(String, Any?)] = []
    private var asked: [(title: String, text: String, answers: [String])] = [], picks: Int?
    private let keys = ["recordingsFolder", "project", "projectBeforeRoom", "frame", "screenFill", AfterStop.key, "afterTake", StudioSettings.fullKey, "autoFootage", "askFirst"]
    private var present: PresentModel { model.present }
    private var rooms: RoomsModel { model.rooms }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ending-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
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
        rooms.copyText = { _ in }
        (asked, picks) = ([], nil)
        // A question is only noted, and answered when a test says how. The first answer is the one Return gives.
        model.choose = { [unowned self] title, text, answers, then in asked.append((title, text, answers)); if let picks { then(picks) } }
        model.confirm = { [unowned self] title, text, cancel, yes, go in asked.append((title, text, [cancel, yes])); if picks == 1 { go() } }
        model.quit = { XCTFail("Nothing may quit here") }
        present.mouse = { CGPoint(x: 960, y: 540) }
        present.there = { [unowned self] in [one] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] _ in
            await Task.yield()
            model.scene.screen.onChange?(one.frame.size, nil)
        }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
    }

    override func tearDown() async throws {
        model.clickGrace = 0
        model.window = nil
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        rooms.leave()
        rooms.watch(false)
        model.call.leave()
        await model.call.settled()
        present.back()
        model.putBack()
        model.closeEditor()
        present.menu.present = nil
        SnippetModel.shared.pose(.idle)
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        for key in ["presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay"] { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine, page) = (nil, nil, nil)
    }

    private func wait(_ what: String, _ line: UInt = #line, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)", line: line)
    }

    private func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    private func arrive(_ names: [String]) async throws {
        let all = names.map { CallGuest(id: "guest-\($0.lowercased())", name: $0, visit: "1") }
        for one in all { model.call.admit(one.id, visit: one.visit) }
        page.onMessage?(.state(.init(room: .connected, guests: all)))
        try await Task.sleep(for: .milliseconds(80))
    }

    private func room(_ names: [String] = []) async throws {
        XCTAssertTrue(model.openStream())
        try await wait("live") { self.model.call.isLive }
        try await arrive(names)
        XCTAssertTrue(model.inRoom)
        asked = []
    }

    /// A take that runs. It must still be the same one, recording into the same files.
    private func take() throws -> TakeFiles {
        model.record()
        XCTAssertEqual(model.state, .recording)
        return try XCTUnwrap(engine.currentFiles)
    }

    private func goesOn(_ files: TakeFiles, _ state: EngineState = .recording, _ why: String = "", line: UInt = #line) {
        XCTAssertEqual(model.state, state, why, line: line)
        XCTAssertEqual(engine.currentFiles, files, why, line: line)
        XCTAssertEqual(engine.started, 1, why, line: line)
    }

    private func saved(_ files: TakeFiles, line: UInt = #line) async throws {
        try await wait("saved", line) { !self.model.hasTake && self.model.state == .idle }
        XCTAssertNotNil(Take.load(for: files.movie), "The take is there", line: line)
        XCTAssertNotNil(try Meeting.read(files.movie), "A saved take is a meeting", line: line)
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path), line: line)
    }

    // MARK: The gate

    func testStudioFacesWithoutACapturedMonitor() async throws {
        try await room(["A", "B", "C", "D"])
        let files = try take()
        let scene = model.scene
        var shown: [CardSource] { scene.scene.shownCards }
        XCTAssertTrue(scene.podcast)
        scene.stackFaces()
        XCTAssertTrue(scene.canHide(.guest("guest-b")))
        scene.hide(.guest("guest-b"))
        present.useStudioSources([])
        try await wait("camera only") { self.present.isOn }
        XCTAssertFalse(present.seenGuests.contains("guest-b"))
        present.stackFaces()
        let places = present.row.circles
        XCTAssertEqual(places.count, 4)
        present.showFaces(only: .guest("guest-c"))
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(shown, [.guest("guest-c")])
        XCTAssertEqual(present.seenGuests, ["guest-c"])
        present.showFaces(only: nil)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(Set(shown), Set(scene.roomFaces))
        XCTAssertEqual(present.row.circles, places)
        present.hide(.guest("guest-a"))
        present.showFace(false)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertFalse(shown.contains(.me))
        XCTAssertFalse(shown.contains(.guest("guest-a")))
        XCTAssertFalse(shown.contains(where: \.isScreen))
        XCTAssertNil(present.liveSource)
        present.back()
        goesOn(files)
    }

    func testSessionQuestionAndGuestDeparturePreserveTake() async throws {
        try await room(["Ana"])
        let files = try take()
        try await arrive([])
        goesOn(files)
        model.roll()
        try await arrive(["Ana"])
        try await arrive([])
        goesOn(files, .paused)
        present.isAllowed = { false }
        present.toggle()
        XCTAssertTrue(present.choosing)
        present.useStudioSources([])
        try await wait("camera only") { self.present.isOn }
        XCTAssertNil(present.liveSource)
        XCTAssertTrue(present.recorded.isEmpty)
        XCTAssertEqual(model.scene.screenCount, 0)
        model.end(.session)
        XCTAssertEqual(model.ending?.why, .session)
        model.keepRecording()
        present.back()
        goesOn(files, .paused)
        model.roll()
        goesOn(files)
    }

    func testAddDisplaysDuringTakeAndReuseThem() async throws {
        let files = try take()
        var seen: [CGDirectDisplayID] = []
        await model.scene.addDisplays([91, 92]) { capture, id in
            seen.append(id)
            capture.onChange?(CGSize(width: 1920, height: 1080), nil)
        }
        XCTAssertEqual(seen, [91, 92])
        XCTAssertEqual(model.scene.screenCount, 2)
        let sources = Set(model.scene.shared)
        let captures = try sources.map { ($0, try XCTUnwrap(model.scene.capture(of: $0))) }
        for _ in 0..<3 {
            present.toggle()
            XCTAssertTrue(present.choosing)
            present.useStudioSources(sources)
            try await wait("reuse screens") { self.present.isOn }
            XCTAssertEqual(Set(model.scene.shared), sources)
            XCTAssertNotNil(present.liveSource)
            present.back()
            for (source, capture) in captures {
                XCTAssertTrue(model.scene.capture(of: source) === capture)
                XCTAssertNotNil(model.scene.size(of: source))
            }
        }
        goesOn(files)
        model.end(.session)
        XCTAssertEqual(model.ending?.why, .session)
        model.keepRecording()
        goesOn(files)
    }

    func testSessionFilm() throws {
        guard let folder = ProcessInfo.processInfo.environment["SESSION_FILM"] else { throw XCTSkip("no SESSION_FILM") }
        let files = try take()
        func frame(_ number: Int, _ words: String) throws {
            let backdrop = try XCTUnwrap(ImageRenderer(content: Color(white: 0.24).frame(width: 1280, height: 720)).cgImage)
            let view = VStack(spacing: 12) {
                Text("Floating controls").font(.system(size: 25, weight: .semibold))
                Spacer()
                MiniTransport(app: model)
                if let question = model.ending, question.why != .session {
                    EndCard(question: question, keep: model.keepRecording, yes: model.endAnyway, discard: model.discardSession)
                }
                Spacer()
                Text(words).font(.system(size: 17, weight: .medium)).foregroundStyle(.yellow)
            }
            .padding(24).frame(width: 640, height: 360).foregroundStyle(.white)
            .background(Color(white: 0.12)).environment(\.colorScheme, .dark)
            .environment(\.icyStandIn, backdrop).coordinateSpace(name: Icy.desk)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("frame-\(number).png"))
        }
        try frame(0, "Drag the grip beside the timer. Click Pause to take a break.")
        model.togglePause()
        goesOn(files, .paused)
        try frame(1, "Click Resume to continue the same take.")
        model.togglePause()
        model.toggleMute()
        XCTAssertTrue(model.muted)
        try frame(2, "Click the mic to mute. Click it again to unmute.")
        model.toggleMute()
        model.end(.session)
        XCTAssertEqual(model.ending?.why, .session)
        try frame(3, "End and Save finishes. The trash button asks before discarding.")
        model.discardSession()
        XCTAssertEqual(model.ending?.closeMovie, files.movie)
        try frame(4, "Confirm to move it to Trash, or choose Keep Recording.")
        model.keepRecording()
        goesOn(files)
        try frame(5, "Use the return arrow to go back to Studio.")
    }

    func testEveryReasonHasItsRule() {
        let table: [TakeEnd: (alone: TakeEnd.Rule, room: TakeEnd.Rule)] = [
            .session: (.ask, .ask), .stop: (.now, .ask), .menu: (.now, .ask), .warning: (.now, .ask), .editButton: (.now, .ask),
            .cancel: (.ask, .ask), .restart: (.ask, .ask), .part: (.ask, .ask),
            .recordKey: (.askAgain, .pause), .editKey: (.askAgain, .ask),
            .quit: (.ask, .ask), .agent: (.ask, .ask),
            .answered: (.now, .now), .sleep: (.now, .now), .fullDisk: (.now, .now),
        ]
        XCTAssertEqual(Set(table.keys), Set(TakeEnd.allCases), "A new reason needs its line in the table")
        for (why, rule) in table {
            XCTAssertEqual(why.rule(inRoom: false), rule.alone, why.rawValue)
            XCTAssertEqual(why.rule(inRoom: true), rule.room, why.rawValue)
        }
        // What a person presses never ends a recording in a room by itself.
        for why in TakeEnd.allCases where ![.answered, .sleep, .fullDisk].contains(why) { XCTAssertNotEqual(why.rule(inRoom: true), .now, why.rawValue) }
    }

    /// A new way to end a take can't go past the gate.
    func testOnlyTheGateEndsATake() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/App")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 100)
        var stops: [String] = []
        for file in files {
            for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for name in ["endNow(", "throwAwayNow(", "dropPartNow("] where line.contains(name) { XCTAssertEqual(file.lastPathComponent, "TakeEnding.swift", String(line)) }
                if line.contains("engine.stop()") { stops.append(file.lastPathComponent) }
            }
        }
        XCTAssertEqual(stops.sorted(), ["AppModel.swift", "TakeEnding.swift"], "The gate, and quitting after a yes")
    }

    func testEveryQuestionKeepsRecordingByDefault() {
        for why in TakeEnd.allCases {
            for inRoom in [false, true] where [.ask, .askAgain].contains(why.rule(inRoom: inRoom)) {
                let q = EndQuestion.about(why, inRoom: inRoom, room: "Weekly show", who: "Claude", key: "E")
                XCTAssertTrue(q.title.hasSuffix("?") || why == .agent, q.title)
                XCTAssertFalse((q.title + q.text + q.yes).contains("\u{2014}"))
                XCTAssertEqual(q.again != nil, why.rule(inRoom: inRoom) == .askAgain)
                XCTAssertEqual(q.seconds == nil, why == .quit, "It goes away by itself, except when you quit")
                XCTAssertEqual(q.text.contains("Trash"), why.throwsAway)
            }
        }
    }

    // MARK: By yourself

    func testFloatingSessionAnswersStayWithTheOriginalRecording() async throws {
        let files = try take()
        model.end(.session)
        let answers = SessionAnswers(app: model, question: try XCTUnwrap(model.ending), movie: files.movie)
        answers.answer(.keep)
        XCTAssertNil(model.ending)
        goesOn(files)
        answers.answer(.save)
        goesOn(files)
        model.roll()
        model.end(.session)
        let paused = SessionAnswers(app: model, question: try XCTUnwrap(model.ending), movie: files.movie)
        paused.answer(.keep)
        goesOn(files, .paused)
        model.end(.session)
        let save = SessionAnswers(app: model, question: try XCTUnwrap(model.ending), movie: files.movie)
        save.answer(.save)
        try await saved(files)
        let next = try take()
        model.end(.session)
        save.answer(.save)
        XCTAssertEqual(model.liveMovie, next.movie)
        XCTAssertTrue(model.isTaking)
        model.keepRecording()
    }

    func testHeaderEndCanBeDismissedAndSavesOnlyOnConfirmation() async throws {
        model.clickGrace = 0
        let files = try take()
        model.pressPause()
        goesOn(files, .paused)
        model.askToEndFromHeader()
        XCTAssertEqual(model.ending?.inHeader, true)
        goesOn(files, .paused)
        model.keepRecording()
        XCTAssertNil(model.ending)
        goesOn(files, .paused)
        model.askToEndFromHeader()
        model.endAnyway()
        try await saved(files)
    }

    func testHeaderTrashRequiresSeparateConfirmation() async throws {
        model.clickGrace = 0
        let files = try take()
        model.askToEndFromHeader()
        model.discardFromHeader()
        XCTAssertEqual(model.ending?.why, .cancel)
        XCTAssertEqual(model.ending?.inHeader, false)
        goesOn(files)
        model.keepRecording()
        goesOn(files)
        model.askToEndFromHeader()
        model.discardFromHeader()
        model.endAnyway()
        try await wait("trashed") { self.model.trashed != nil }
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.movie.path))
    }

    func testHeaderRecordFromEditorStartsAnotherTake() async throws {
        let files = try take()
        model.end(.stop)
        try await saved(files)
        let item = await TakeLibrary.item(files.movie)
        model.openEditor(item)
        model.clickGrace = 0
        try await wait("fresh record is available") { !self.model.isSamePress && self.model.canRecordFromHeader }
        model.recordFromHeader()
        try await wait("new recording") { self.model.isTaking }
        XCTAssertEqual(engine.started, 2)
        XCTAssertNotEqual(engine.currentFiles?.movie, files.movie)
        XCTAssertNil(model.edit)
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path))
    }

    func testStopIsOneClickByYourself() async throws {
        let files = try take()
        model.end(.stop)
        XCTAssertNil(model.ending)
        try await saved(files)
    }

    func testCmdPeriodSavesByYourself() async throws {
        let files = try take()
        XCTAssertTrue(model.act(key(".", 47, .command)))
        XCTAssertNil(model.ending)
        try await saved(files)
    }

    func testCancelAsksAndNoAnswerKeepsIt() async throws {
        let files = try take()
        model.end(.cancel)
        XCTAssertEqual(model.ending?.title, "Throw this recording away?")
        XCTAssertEqual(model.ending?.yes, "Throw Away")
        goesOn(files)
        // Return and Esc both keep it.
        for (characters, code) in [("\r", UInt16(36)), ("\u{1b}", 53)] {
            model.end(.cancel)
            XCTAssertNotNil(model.ending)
            XCTAssertTrue(model.handleKey(key(characters, code)))
            XCTAssertNil(model.ending)
            goesOn(files)
        }
        // No answer at all.
        model.endingPace = 0.01
        model.end(.cancel)
        try await wait("gone") { self.model.ending == nil }
        goesOn(files)
        // Yes: the Trash, and a way back.
        model.end(.cancel)
        model.endAnyway()
        try await wait("thrown away") { !self.model.hasTake }
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.movie.path))
        XCTAssertNotNil(model.trashed)
        XCTAssertNil(model.meetings[files.movie])
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path))
    }

    func testRestartAsks() async throws {
        let files = try take()
        XCTAssertTrue(model.act(key("r", 15, .command)))
        XCTAssertEqual(model.ending?.why, .restart)
        goesOn(files)
        model.keepRecording()
        goesOn(files)
    }

    func testAPartForAnOlderTakeAsksToo() {
        XCTAssertEqual(TakeEnd.part.rule(inRoom: false), .ask)
        XCTAssertTrue(EndQuestion.about(.part, inRoom: false).text.contains("The older take stays as it was."))
    }

    func testTheEditKeyAsksAndTheSameKeyIsAYes() async throws {
        let files = try take()
        XCTAssertTrue(model.act(key("e", 14)))
        XCTAssertEqual(model.ending?.why, .editKey)
        XCTAssertEqual(model.ending?.again, "E")
        goesOn(files)
        // Other keys do what they always do, and the question stays.
        XCTAssertTrue(model.act(key("d", 2)))
        XCTAssertNotNil(model.ending)
        goesOn(files)
        XCTAssertTrue(model.act(key("e", 14)))
        try await saved(files)
    }

    func testTheRecordKeyAsksAndTheSameKeyIsAYes() async throws {
        let files = try take()
        model.recordKey()
        XCTAssertEqual(model.ending?.why, .recordKey)
        goesOn(files)
        // Another question takes its place, so this key no longer answers it.
        model.end(.cancel)
        model.recordKey()
        XCTAssertEqual(model.ending?.why, .recordKey)
        goesOn(files)
        model.recordKey()
        try await saved(files)
    }

    func testQuittingAsksAndSavesFirst() async throws {
        var quits = 0
        model.quit = { quits += 1 }
        XCTAssertFalse(model.holdForTake(), "Nothing records, so it quits")
        let files = try take()
        XCTAssertTrue(model.holdForTake())
        XCTAssertEqual(model.ending?.title, "Quit and end this recording?")
        XCTAssertNil(model.ending?.seconds, "It waits for an answer")
        goesOn(files)
        model.keepRecording()
        XCTAssertEqual(quits, 0)
        goesOn(files)
        // A forgotten pause is asked about the same way.
        model.pressPause()
        XCTAssertTrue(model.holdForTake())
        goesOn(files, .paused)
        model.endAnyway()
        XCTAssertEqual(quits, 1)
        XCTAssertFalse(model.holdForTake(), "The yes was given")
        XCTAssertTrue(model.mustFinish, "And the take is saved before it quits")
        var done = false
        model.finishThen { done = true }
        try await wait("finished") { done }
        XCTAssertNotNil(Take.load(for: files.movie))
    }

    func testFloatingControlsFollowTheTakeWithoutHidingStudio() async throws {
        let window = NSWindow(contentRect: CGRect(x: 70, y: 90, width: 700, height: 500),
                              styleMask: [.titled, .miniaturizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        model.window = window
        defer { model.window = nil; window.close() }
        let frame = window.frame, controls = model.floatingControls
        func needed(_ active: Bool = true, minimized: Bool = false) -> Bool {
            controls.needed(active: active, minimized: minimized)
        }
        XCTAssertFalse(needed(false))
        let files = try take()
        XCTAssertFalse(needed())
        XCTAssertTrue(needed(false))
        XCTAssertTrue(needed(minimized: true))
        model.pressPause()
        XCTAssertTrue(needed(false))
        XCTAssertTrue(needed(minimized: true))
        model.go(.cutting)
        XCTAssertTrue(needed())
        model.backToTake()
        XCTAssertFalse(needed())
        present.useStudioSources([])
        XCTAssertFalse(needed(false), "Presenter is starting")
        try await wait("presenting") { self.present.isOn }
        XCTAssertFalse(needed(false, minimized: true))
        present.back()
        XCTAssertTrue(needed(false))
        XCTAssertFalse(model.windowAway)
        XCTAssertEqual(window.frame, frame)
        goesOn(files, .paused)
        var panels: [SnippetPanel] = []
        controls.orderFront = { panels.append($0) }
        defer { controls.orderFront = nil }
        model.go(.cutting)
        controls.sync()
        XCTAssertTrue(controls.showing)
        XCTAssertEqual(panels.count, 1, "Changing pages or switching apps reuses one panel")
        model.end(.session)
        XCTAssertEqual(model.ending?.why, .session)
        XCTAssertEqual(panels.count, 1, "Confirm inside the same panel")
        model.keepRecording()
        model.end(.cancel)
        XCTAssertEqual(panels.count, 2, "Discard stays with the floating controls")
        model.keepRecording()
        model.end(.session)
        for panel in panels {
            XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
            XCTAssertFalse(panel.canBecomeKey)
            XCTAssertFalse(panel.canBecomeMain)
            XCTAssertFalse(panel.hidesOnDeactivate)
            XCTAssertFalse(panel.isVisible)
        }
        model.endAnyway()
        XCTAssertFalse(controls.showing)
        XCTAssertFalse(needed(false, minimized: true))
        try await saved(files)
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(window.frame, frame)
    }

    func testClosingTheWindowHidesItWhileItRecords() async throws {
        // Never shown.
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        model.window = window
        XCTAssertTrue(window.delegate === model.windowKeeper)
        XCTAssertTrue(model.windowKeeper.windowShouldClose(window), "Nothing records")
        let files = try take()
        XCTAssertFalse(model.windowKeeper.windowShouldClose(window))
        XCTAssertTrue(model.windowAway)
        XCTAssertTrue(model.floatingControls.needed(active: true, minimized: false))
        XCTAssertNil(model.ending, "Nothing to ask")
        goesOn(files)
        model.window = nil
        model.showWindow(front: false)
        XCTAssertFalse(model.windowAway)
        goesOn(files)
    }

    func testAnotherPageIsOnlyLookedAt() async throws {
        let files = try take(), home = model.room
        for page in [AppRoom.cutting, .all, .finished] {
            model.go(page)
            XCTAssertEqual(model.looking, page)
            XCTAssertEqual(model.page, page)
            XCTAssertEqual(model.room, home, "The recording's own page is still there")
            goesOn(files)
        }
        XCTAssertTrue(asked.isEmpty)
        // A take isn't opened beside it: that would play over it.
        model.backToTake()
        XCTAssertNil(model.looking)
        goesOn(files)
        // It ends while you look elsewhere: you stay where you look.
        model.go(.cutting)
        model.end(.stop)
        try await saved(files)
        try await wait("there") { self.model.looking == nil }
        XCTAssertEqual(model.room, .cutting)
        XCTAssertNil(model.edit)
    }

    func testAProgramOnlyAsks() async throws {
        let files = try take()
        let request = AgentRequest(from: "Claude", what: .stop, until: Date().addingTimeInterval(60))
        let no = Task { await model.answer(request, mayRecord: true) }
        try await wait("asked") { self.model.ending?.why == .agent }
        XCTAssertEqual(model.ending?.title, "Claude wants to end this recording")
        goesOn(files)
        model.keepRecording()
        let said = await no.value
        XCTAssertTrue(said.message.contains("The person kept the recording going"), said.message)
        goesOn(files)
        let yes = Task { await model.answer(request, mayRecord: true) }
        try await wait("asked") { self.model.ending?.why == .agent }
        model.endAnyway()
        _ = await yes.value
        try await saved(files)
    }

    // MARK: In a room

    func testInARoomTheBigButtonRecordsPausesAndGoesOn() async throws {
        try await room(["Ana"])
        XCTAssertEqual(RollButton.face(model.state).name, "Record")
        model.roll()
        let files = try XCTUnwrap(engine.currentFiles)
        XCTAssertEqual(RollButton.face(model.state).name, "Pause")
        for _ in 0..<3 {
            model.recordKey()
            goesOn(files, .paused)
            XCTAssertEqual(RollButton.face(model.state).name, "Continue")
            model.recordKey()
            goesOn(files)
        }
        for press in [key("r", 15), key(" ", 49)] {
            XCTAssertTrue(model.act(press))
            goesOn(files, .paused)
            XCTAssertTrue(model.act(press))
            goesOn(files)
        }
        XCTAssertNil(model.ending, "None of it asked anything")
    }

    func testInARoomNothingEndsItWithOneClickOrOneKey() async throws {
        try await room(["Ana"])
        let files = try take()
        let tries: [(String, () -> Void)] = [
            ("End", { self.model.end(.stop) }), ("Cmd .", { _ = self.model.act(self.key(".", 47, .command)) }), ("E", { _ = self.model.act(self.key("e", 14)) }),
            ("the menu", { self.model.end(.menu) }), ("the pill", { self.present.stop() }), ("Edit now", { self.model.end(.editButton) }), ("a warning", { self.model.end(.warning) }),
        ]
        for (name, press) in tries {
            // Twice is no yes either.
            press(); press()
            XCTAssertNotNil(model.ending, name)
            goesOn(files, .recording, name)
            model.keepRecording()
        }
        model.end(.stop)
        XCTAssertEqual(model.ending?.title, "End this recording?")
        XCTAssertEqual(model.ending?.yes, "End and Save")
        // It goes on while it asks: a marker, and even a pause.
        model.marker()
        XCTAssertNotNil(model.ending, "A marker is set, and the question stays")
        model.endAnyway()
        try await saved(files)
        XCTAssertTrue(model.inRoom, "You stay in the room")
        XCTAssertTrue(model.call.isLive)
    }

    func testLeavingARoomKeepsRecording() async throws {
        try await room(["Ana"])
        let files = try take(), id = try XCTUnwrap(rooms.here)
        model.askLeave()
        XCTAssertEqual(asked.last?.answers, ["Keep Recording", "Stop and Save, Then Leave", "Stay"])
        goesOn(files)
        picks = 0
        model.askLeave()
        XCTAssertNotNil(model.looking)
        XCTAssertEqual(rooms.here, id)
        XCTAssertTrue(model.call.isLive)
        XCTAssertEqual(model.call.guests.map(\.name), ["Ana"], "Everybody is still there")
        goesOn(files)
        // Paused there, and back in: still paused.
        model.roll()
        model.backToTake()
        goesOn(files, .paused)
        XCTAssertEqual(model.room, .podcast)
        // Out the other way: saved first.
        picks = 1
        model.askLeave()
        try await saved(files)
        try await wait("left") { self.rooms.here == nil }
    }

    func testDiscardCardStaysBesideItsButtonAndInsideWindow() {
        let window = CGSize(width: 640, height: 480), card = CGSize(width: 332, height: 150)
        for x in [0.0, 300, 600] {
            for y in [4.0, 410] {
                let button = CGRect(x: x, y: y, width: 40, height: 32)
                let rect = CGRect(origin: EndPlacement.origin(button: button, card: card, window: window), size: card)
                XCTAssertTrue(CGRect(origin: .zero, size: window).contains(rect))
                XCTAssertEqual(y > 100 ? button.minY - rect.maxY : rect.minY - button.maxY, 8)
                XCTAssertTrue(rect.minX <= button.midX && rect.maxX >= button.midX)
            }
        }
    }

    func testDiscardClosePausedRoomKeepsProjectAndOtherLink() async throws {
        try await room()
        let files = try take(), current = try XCTUnwrap(rooms.now), other = try rooms.create("Other")
        let destination = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { model.backups.cancel(); try? FileManager.default.removeItem(at: destination) }
        model.backups.set(.custom, destination)
        model.backups.automatic = true
        XCTAssertNotNil(model.backups.targets[.custom])
        let link = try XCTUnwrap(rooms.roomLink(other))
        model.roll()
        picks = 2
        model.askClose(current)
        XCTAssertEqual(asked.first?.answers, ["Keep Recording", "Stop, Save and Close Room", "Discard Recording and Close Room"])
        XCTAssertEqual(model.ending?.closeMovie, files.movie)
        model.keepRecording()
        goesOn(files, .paused)
        model.askClose(current)
        model.endAnyway()
        try await wait("closed") { self.rooms.here == nil && self.model.page == self.model.outside }
        XCTAssertEqual(rooms.find(current.id)?.room.state, .closed)
        XCTAssertEqual(rooms.roomLink(other), link)
        XCTAssertNil(model.meetings[files.movie])
        XCTAssertFalse(model.meetings.running(files.movie))
        XCTAssertNil(model.backups.pending)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.movie.path))
        XCTAssertNotNil(model.trashed)
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path))
    }

    func testSoloDiscardCloseRequiresConfirmation() async throws {
        let files = try take()
        model.end(.session)
        XCTAssertEqual(model.ending?.soloSession, true)
        model.discardSession()
        XCTAssertEqual(model.ending?.closeMovie, files.movie)
        model.keepRecording()
        goesOn(files)
        model.end(.session)
        model.discardSession()
        model.endAnyway()
        try await wait("home") { !self.model.hasTake && self.model.page == self.model.outside }
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.movie.path))
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path))
    }

    func testStaleDiscardCannotEndTheNextTake() async throws {
        let files = try take()
        model.end(.session)
        model.discardSession()
        let stale = try XCTUnwrap(model.ending)
        model.end(.stop)
        try await saved(files)
        let next = try take()
        model.ending = stale
        model.endAnyway()
        XCTAssertEqual(model.liveMovie, next.movie)
        XCTAssertTrue(model.isTaking)
        XCTAssertNil(model.closingDiscard)
    }

    func testAnotherRoomClosingAndDeletingAskAndKeepingIsFirst() async throws {
        try await room(["Ana"])
        let files = try take(), id = try XCTUnwrap(rooms.here), other = try rooms.create("Weekly show")
        XCTAssertFalse(model.openRoom(other))
        model.askClose(try XCTUnwrap(rooms.now))
        model.askDelete(try XCTUnwrap(rooms.now))
        XCTAssertEqual(asked.map { $0.answers.first }, ["Keep Recording", "Keep Recording", "Keep Recording"])
        XCTAssertEqual(asked.map { $0.answers[1] }, ["Stop, Save and Go", "Stop, Save and Close Room", "Stop, Save and Delete Room"])
        XCTAssertEqual(rooms.here, id)
        goesOn(files)
        // Yes: saved first, and never two rooms at once.
        picks = 1
        model.openRoom(other)
        try await saved(files)
        try await wait("there") { self.rooms.here == other }
    }

    func testGuestsComingAndGoingAndTheCallDroppingLeaveItAsItIs() async throws {
        try await room(["Ana", "Ben"])
        let files = try take()
        try await arrive(["Ana"])
        goesOn(files)
        try await arrive(["Ana", "Cleo"])
        goesOn(files)
        model.roll()
        for names in [[], ["Ben"], ["Ben", "Ana"], []] as [[String]] {
            try await arrive(names)
            goesOn(files, .paused, "Paused stays paused")
        }
        model.roll()
        for state in [CallState(room: .reconnecting), CallState(room: .disconnected)] {
            page.onMessage?(.state(state))
            try await Task.sleep(for: .milliseconds(80))
            goesOn(files, .recording, "The internet went away")
        }
    }

    func testPresenterModeLeavesItAsItIs() async throws {
        try await room(["Ana"])
        let files = try take()
        for paused in [false, true] {
            if paused { model.roll() }
            present.start(on: [one])
            try await wait("presenting") { self.present.isOn }
            goesOn(files, paused ? .paused : .recording)
            XCTAssertTrue(present.windows.pillNow.room, "The same buttons in the same order")
            XCTAssertEqual(present.windows.pillNow.paused, paused)
            present.back()
            goesOn(files, paused ? .paused : .recording)
        }
    }

    // MARK: What nobody chose

    func testAnUnpluggedDeviceIsSaidAndTheTakeGoesOn() throws {
        let files = try take()
        let words = "The mic was unplugged. The recording goes on without your voice. Plug it in again, and it comes back by itself."
        model.devicesOfTake(words, nil)
        XCTAssertEqual(model.deviceNotice, words)
        goesOn(files)
        model.devicesOfTake(nil, "The mic is back. Still recording.")
        XCTAssertNil(model.deviceNotice)
        goesOn(files)
    }

    func testAClosedLidSavesItAndRemembersIt() async throws {
        let files = try take()
        model.goingToSleep()
        XCTAssertEqual(model.slept?.paused, false)
        XCTAssertEqual(model.slept?.inRoom, false)
        XCTAssertEqual(model.slept?.camera?.id, "camera")
        try await saved(files)
    }

    // MARK: Pressed several times

    /// Record was pressed three times in three seconds once, and that made three takes.
    func testFastPressesMakeOneTakeThatRuns() async throws {
        model.afterStop = .stay
        for inRoom in [false, true] {
            if inRoom { try await room() }
            model.clickGrace = 1
            let before = engine.started
            engine.movies = [try await DrawnTakes.make(dir, inRoom ? 4 : 3, title: "z", wide: true, seconds: 3)]
            // The button. What it does in the same place changes as soon as it records.
            for n in 0..<6 {
                if inRoom { model.roll() } else if n == 0 { model.pressRecord() } else { model.end(.stop); model.pressPause() }
                if n == 2 { try await Task.sleep(for: .milliseconds(150)) }
                XCTAssertEqual(model.state, .recording, "Press \(n), room: \(inRoom)")
                XCTAssertEqual(RollButton.face(model.state).name, "Pause", "It shows at once that it records")
            }
            XCTAssertEqual(engine.started, before + 1)
            XCTAssertNil(model.ending, "It isn't asked about either")
            // A second later the same button works.
            try await Task.sleep(for: .milliseconds(1050))
            model.pressPause()
            XCTAssertEqual(model.state, .paused)
            // A double click on Pause is one Pause.
            model.pressPause()
            XCTAssertEqual(model.state, .paused)
            try await Task.sleep(for: .milliseconds(400))
            model.pressPause()
            XCTAssertEqual(model.state, .recording)
            model.clickGrace = 0
            model.samePressUntil = .distantPast
            model.stop()
            try await wait("saved") { !self.model.hasTake && self.model.state == .idle }
            model.closeEditor()
            model.go(.record)
        }
    }

    func testFastKeysMakeOneTakeThatRuns() async throws {
        model.afterStop = .stay
        for inRoom in [false, true] {
            if inRoom { try await room() }
            for global in [false, true] {
                model.clickGrace = 1
                model.samePressUntil = .distantPast
                engine.movies = [try await DrawnTakes.make(dir, 3 + (inRoom ? 2 : 0) + (global ? 1 : 0), title: "z", wide: true, seconds: 3)]
                let before = engine.started, what = "room: \(inRoom), global: \(global)"
                for _ in 0..<6 { if global { model.recordKey() } else { _ = model.act(key("r", 15)) } }
                // The camera went off after the last take, so it may have to come back first.
                try await wait("recording, \(what)") { self.model.state == .recording }
                XCTAssertEqual(engine.started, before + 1, what)
                XCTAssertNil(model.ending, what)
                model.clickGrace = 0
                model.samePressUntil = .distantPast
                model.stop()
                try await wait("saved") { !self.model.hasTake && self.model.state == .idle }
                model.closeEditor()
                if !inRoom { model.go(.record) }
            }
        }
    }

    func testFastPressesWhileTheCameraWarmsUpStartOnce() async throws {
        engine.turnOff()
        engine.slow = true
        model.clickGrace = 1
        for _ in 0..<5 { model.pressRecord() }
        XCTAssertTrue(model.warming, "It is still starting, not taken back")
        engine.slow = false
        try await wait("recording") { self.model.isTaking }
        for _ in 0..<5 { model.recordKey(); model.end(.stop) }
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.started, 1)
    }

    func testFastPressesOnThePill() async throws {
        present.start(on: [one])
        try await wait("presenting") { self.present.isOn }
        model.clickGrace = 1
        for _ in 0..<5 { present.menu.recordKey() }
        present.stop()
        present.togglePause()
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.started, 1)
        XCTAssertNil(model.ending)
    }

    // MARK: A pause that is forgotten

    func testPausedIsSaidEverywhereAndNothingEndsIt() async throws {
        let files = try take()
        engine.currentTime = 65
        model.pressPause()
        XCTAssertEqual(SnippetMenu.time(65, true), " Paused 1:05")
        XCTAssertEqual(SnippetMenu.time(65, false), " 1:05")
        present.start(on: [one])
        try await wait("presenting") { self.present.isOn }
        XCTAssertTrue(present.mark.title.hasPrefix("Paused "), present.mark.title)
        XCTAssertEqual(present.mark.tint, .systemOrange)
        XCTAssertTrue(present.windows.pillNow.paused)
        present.back()
        // Three hours later. Only sums: the clock of the app is not turned.
        let paused = Date(), later = paused.addingTimeInterval(3 * 3600)
        XCTAssertFalse(AppModel.saves(paused, pausedAt: paused, now: paused.addingTimeInterval(1)))
        XCTAssertTrue(AppModel.saves(paused, pausedAt: paused, now: paused.addingTimeInterval(2)), "The last words before it are on the disk")
        XCTAssertFalse(AppModel.saves(paused.addingTimeInterval(2), pausedAt: paused, now: paused.addingTimeInterval(30)))
        XCTAssertTrue(AppModel.saves(later.addingTimeInterval(-60), pausedAt: paused, now: later), "And again every minute")
        XCTAssertTrue(AppModel.saves(paused, pausedAt: nil, now: paused.addingTimeInterval(5)), "Every 5 seconds while it runs")
        goesOn(files, .paused)
    }

    // MARK: Pictures

    /// For a person to look at. Only when RECORDER_SHOTS names a folder. Drawn in memory, with no window on the screen.
    func testPictures() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let large = CGSize(width: 1440, height: 900)
        model.afterStop = .stay
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        func window(_ name: String, _ size: CGSize? = nil) async throws {
            let size = size ?? large
            try await StartShots.save(StartShots.window(model, size), size, "1.141-" + name, out)
        }
        /// A question as macOS draws it, without showing it.
        func alert(_ name: String) throws {
            let last = try XCTUnwrap(asked.last), alert = AppModel.question(last.title, last.text, last.answers)
            // Light, as the picture has no background of its own.
            alert.window.appearance = NSAppearance(named: .aqua)
            alert.layout()
            let view = try XCTUnwrap(alert.window.contentView), rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("1.141-\(name).png"))
        }
        /// The bar on another page, at three widths.
        func bars() -> some View {
            VStack(alignment: .leading, spacing: 12) { ForEach([1000.0, 640, 420], id: \.self) { RecordingLine(model: self.model).frame(width: $0) } }
        }
        func bars(_ name: String) async throws {
            try await StartShots.save(bars().padding(20).frame(width: 1040, alignment: .leading).background(Color(hex: 0x3b4654)), nil, "1.141-" + name, out)
        }
        // By yourself.
        let files = try take()
        engine.currentTime = 74
        try await window("01-alone-recording")
        model.end(.cancel)
        try await window("02-alone-throw-away-question")
        model.keepRecording()
        model.end(.recordKey)
        try await window("03-alone-record-key-question")
        model.keepRecording()
        model.go(.jobs)
        try await window("04-another-page-while-recording")
        try await bars("05-small-bar-alone")
        model.backToTake()
        model.stop()
        try await saved(files)
        model.closeEditor()
        model.go(.record)
        // In a room.
        try await room(["Ana"])
        try await bars("06-small-bar-room-not-recording")
        try await window("07-room-before-recording")
        engine.currentTime = 0
        model.record()
        try await wait("recording") { self.model.state == .recording }
        engine.currentTime = 754
        try await window("08-room-recording")
        try await window("09-room-recording-smallest", Fit.smallest)
        model.end(.cancel)
        try await window("room-discard", Fit.smallest)
        model.keepRecording()
        model.end(.stop)
        try await window("10-room-end-question")
        model.keepRecording()
        model.go(.cutting)
        try await window("11-cutting-room-while-recording")
        try await window("12-cutting-room-while-recording-smallest", Fit.smallest)
        try await bars("13-small-bar-room-recording")
        model.roll()
        try await bars("14-small-bar-room-paused")
        model.backToTake()
        try await window("15-room-paused")
        try await window("16-room-paused-smallest", Fit.smallest)
        model.askLeave()
        try alert("17-leave-question")
        model.end(.quit)
        try await window("18-quit-question")
        model.keepRecording()
        model.roll()
        model.devicesOfTake("The mic was unplugged. The recording goes on without your voice. Plug it in again, and it comes back by itself.", nil)
        try await window("19-mic-unplugged")
        model.devicesOfTake(nil, nil)
        // On the pill.
        func pill(_ taking: Bool, paused: Bool = false, unrecorded: Bool = false, room: Bool = true, _ door: PresentModel.Door? = nil) -> some View {
            VStack(spacing: 0) {
                if let door { PresentDrop(door: door, model: present) }
                PresentPill(taking: taking, unrecorded: unrecorded, paused: paused, room: room, chat: room, model: present, clock: model.clock)
            }
        }
        func pills(_ name: String, @ViewBuilder _ all: () -> some View) async throws {
            let column = VStack(spacing: 18) { all() }.padding(24).frame(width: 540)
            try await StartShots.save(HStack(spacing: 0) { column.background(Color(white: 0.3)); column.background(.white) }, nil, "1.141-" + name, out)
        }
        model.clock.time = 754
        try await pills("20-pill-in-a-room") { pill(false); pill(false, unrecorded: true); pill(true); pill(true, paused: true) }
        try await pills("21-pill-questions") {
            pill(true, .ending(.about(.stop, inRoom: true, room: "Weekly show", calls: "Ana")))
            pill(true, .ending(.about(.cancel, inRoom: true)))
            pill(true, .done("Marker added"))
        }
        try await pills("22-pill-alone") {
            pill(false, room: false); pill(true, room: false); pill(true, paused: true, room: false)
            pill(true, room: false, .ending(.about(.recordKey, inRoom: false, key: SnippetKey.record.shown)))
        }
    }
}
