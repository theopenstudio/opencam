import AppKit
import AVFoundation
import Call
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// What opens from the pill: people, the invite, the lines that take keys, and screens going in and out of the take.
/// A made-up camera, made-up monitors and a made-up stream. Nothing is on the screen and nothing goes out.
@MainActor
final class PresentPanelTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = [], refuses: Set<CGDirectDisplayID> = [], captures: [CGDirectDisplayID: ScreenCapture] = [:]
    /// The next monitor to be added waits here until it is let through.
    private var holds = false, held: CheckedContinuation<Void, Never>?
    private var mouse = CGPoint.zero, clock = 100.0
    private var stream: String?, knocking: [CallKnock] = [], inCall: [CallGuest] = [], cards: [String] = [], removed: [String] = []
    private var opened = 0, copies = 0, mails: [[String]] = [], mailWorks = true
    private var present: PresentModel { model.present }
    private var scene: SceneModel { model.scene }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), room: CGRect(x: 1920, y: 0, width: 2560, height: 1415))
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", "faceShape", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "presentGuestPlace", "presentChatPlace"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        (monitors, refuses, captures, holds, held, mouse, clock) = ([one, two], [], [:], false, nil, CGPoint(x: 100, y: 100), 100)
        (stream, knocking, inCall, cards, removed, opened, copies, mails, mailWorks) = (nil, [], [], [], [], 0, 0, [], true)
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
            if holds { await withCheckedContinuation { held = $0 } }
            try arrive(id, capture)
        }
        present.unshare = { [unowned self] in scene.screen.onChange?(nil, nil) }
        present.isStreaming = { [unowned self] in stream != nil }
        present.inStream = { [unowned self] in stream != nil }
        present.streamName = { [unowned self] in stream ?? "" }
        present.knocks = { [unowned self] in knocking }
        present.people = { [unowned self] in inCall }
        present.cards = { [unowned self] in cards }
        present.removePerson = { [unowned self] in removed.append($0) }
        present.openStream = { [unowned self] _ in
            opened += 1
            stream = "room-1"
            return true
        }
        present.openStreamQuietly = { [unowned self] in present.openStream(false) }
        present.copyStreamLink = { [unowned self] in copies += 1 }
        present.mailLink = { [unowned self] in
            guard mailWorks else { return false }
            mails.append($0)
            return true
        }
        present.shareAgain = {}
        // No guest page of your own, unless a test says one.
        present.siteMail = { _ in nil }
    }

    private func arrive(_ id: CGDirectDisplayID, _ capture: ScreenCapture) throws {
        if refuses.contains(id) {
            capture.onChange?(nil, nil)
            throw RecorderError("No.")
        }
        captures[id] = capture
        capture.onChange?(monitors.first { $0.id == id }?.frame.size ?? CGSize(width: 800, height: 600), nil)
    }

    override func tearDown() async throws {
        held?.resume()
        held = nil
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
    private func settle() async throws { try await Task.sleep(for: .milliseconds(60)) }

    private func presenting(_ chosen: [Monitor]? = nil, stream name: String? = nil) async throws {
        stream = name
        model.record()
        engine.currentTime = 1
        present.start(on: chosen ?? [monitors[0]])
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
    }

    private func knock(_ name: String) -> CallKnock { CallKnock(id: "visitor-\(name)", name: name, proof: "", visit: "1") }

    // MARK: Invite

    func testCopyLinkIsSaidOnTheButtonAndByThePill() async throws {
        try await presenting(stream: "room-1")
        present.setOpen(.all)
        present.noticeFor = 0.2
        present.copyFromControls()
        XCTAssertEqual(copies, 1)
        XCTAssertTrue(present.controlsState.copied)
        XCTAssertEqual(present.door, .copied)
        XCTAssertEqual(present.pillOpen, .all, "It stays open")
        try await wait("back to Copy link") { !self.present.controlsState.copied }
        XCTAssertNil(present.door)
    }

    func testCopyLinkPresentingAloneOpensTheStream() async throws {
        try await presenting()
        present.setOpen(.all)
        XCTAssertFalse(present.controlsState.streaming, "It says Let someone join")
        present.copyFromControls()
        XCTAssertEqual(opened, 1)
        XCTAssertTrue(present.controlsState.streaming)
        present.openStream = { _ in false }
        stream = nil
        present.copyFromControls()
        XCTAssertFalse(present.controlsState.copied)
        if case .cant? = present.door {} else { XCTFail("Why is said by the pill") }
    }

    func testPeopleAreNamedAndKeepTheirPicture() async throws {
        try await presenting(stream: "room-1")
        let face = NSImage(size: CGSize(width: 4, height: 4))
        present.knockPictures = { ["guest-a": face] }
        knocking = [CallKnock(id: "guest-a", name: "Sam", proof: "", visit: "1")]
        present.windows.sync()
        XCTAssertEqual(present.door, .knock(knocking[0], more: 0, letting: false), "Who waits is only in the notice")
        (knocking, inCall) = ([], [CallGuest(id: "guest-a", name: "Sam", camera: true, mic: true), CallGuest(id: "guest-b", name: "", camera: false, mic: true)])
        present.knockPictures = { [:] }
        XCTAssertEqual(present.controlsState.people.map(\.name), ["Sam", "Your guest"])
        XCTAssertEqual(present.controlsState.people.first?.picture, face)
        present.removePerson("guest-a")
        XCTAssertEqual(removed, ["guest-a"])
    }

    func testTheShapeIsOfferedWhileFacesFloat() async throws {
        try await presenting(stream: "room-1")
        XCTAssertEqual(present.controlsState.faces, .circle)
        present.faceShape = .wide
        XCTAssertEqual(present.controlsState.faces, .wide)
        present.setView(.screen)
        XCTAssertNil(present.controlsState.faces)
    }

    func testWhatIsOpenSaysHowItIs() async throws {
        try await presenting(stream: "room-1")
        XCTAssertEqual(present.controlsState.view, .over)
        XCTAssertEqual(present.controlsState.size, .medium)
        XCTAssertTrue(present.controlsState.faceShown)
        XCTAssertNil(present.controlsState.way, "One monitor has one way")
        present.showFace(false)
        XCTAssertFalse(present.controlsState.faceShown)
        XCTAssertNil(present.controlsState.size)
        model.toggleMute()
        XCTAssertTrue(present.controlsState.muted)
    }

    // MARK: Email

    func testAddresses() {
        let some = StreamInvite.addresses(" Sam@Example.com, dana@example.com  sam@example.com;lee@example.org ")
        XCTAssertEqual(some.good, ["sam@example.com", "dana@example.com", "lee@example.org"])
        XCTAssertNil(some.bad)
        XCTAssertEqual(StreamInvite.addresses("sam@example.com nobody").bad, "nobody")
        XCTAssertEqual(StreamInvite.addresses("sam@example.com nobody").good, [])
        XCTAssertEqual(StreamInvite.addresses("  ,  ").good, [])
    }

    func testEmail() async throws {
        try await presenting(stream: "room-1")
        present.openMailField()
        XCTAssertTrue(present.controlsState.mailOpen)
        present.mailText = "sam@example"
        present.sendMail()
        XCTAssertEqual(present.controlsState.mailNote, "\"sam@example\" isn't an email address.")
        XCTAssertEqual(mails, [])
        present.mailText = "sam@example.com, dana@example.com"
        present.sendMail()
        XCTAssertEqual(mails, [["sam@example.com", "dana@example.com"]])
        XCTAssertFalse(present.controlsState.mailOpen)
        XCTAssertTrue(present.controlsState.mailed)
        XCTAssertEqual(opened, 0)
        present.openMailField()
        mailWorks = false
        present.mailText = "sam@example.com"
        present.sendMail()
        XCTAssertNotNil(present.controlsState.mailNote)
        XCTAssertTrue(present.controlsState.mailOpen)
    }

    func testEmailThroughYourSite() async throws {
        try await presenting(stream: "room-1")
        var asked: [[String]] = [], outcome = InviteMail.Outcome.answered(sent: 1, failed: [], unsure: [])
        present.siteMail = { people in
            asked.append(people)
            return { outcome }
        }
        present.setOpen(.all)
        present.openMailField()
        present.mailText = "sam@example.com"
        present.sendMail()
        XCTAssertTrue(present.controlsState.sending)
        present.sendMail()
        try await wait("sent") { !self.present.mailSending }
        XCTAssertEqual(asked, [["sam@example.com"]], "Once")
        XCTAssertTrue(present.controlsState.sent && present.controlsState.mailOpen)
        XCTAssertEqual(present.mailText, "")
        XCTAssertNil(present.controlsState.mailNote)
        XCTAssertEqual(mails, [])
        // It may have gone: the mail app only with a second click.
        outcome = .unclear
        present.mailText = "kim@example.com"
        present.sendMail()
        try await wait("answered") { !self.present.mailSending }
        XCTAssertTrue(present.controlsState.unsure)
        XCTAssertEqual(present.controlsState.mailNote, "It may have been sent. Open mail sends it yourself.")
        XCTAssertEqual(mails, [])
        present.sendMail()
        XCTAssertEqual(mails, [["kim@example.com"]])
        XCTAssertEqual(asked.count, 2)
        // It can't: your mail app, and why.
        outcome = .notSent(.setup)
        present.openMailField()
        present.mailText = "lee@example.com"
        present.sendMail()
        try await wait("answered") { !self.present.mailSending }
        XCTAssertEqual(mails.last, ["lee@example.com"])
        XCTAssertTrue(present.controlsState.mailed)
        XCTAssertEqual(present.controlsState.mailNote, "Your site isn't set up to send mail yet, so your mail app has it ready.")
    }

    func testEmailPresentingAloneOpensTheStreamAndSaysNothingWasCopied() async throws {
        try await presenting()
        present.setOpen(.all)
        present.openMailField()
        present.mailText = "sam@example.com"
        present.sendMail()
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(mails, [["sam@example.com"]])
        XCTAssertNil(present.door)
    }

    private func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                       characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    func testTheEmailLineTakesKeysOnlyWhileTypedInAndNoneReachTheTake() async throws {
        try await presenting(stream: "room-1")
        present.setOpen(.all)
        present.openMailField()
        let panel = present.windows.makeDrop()
        let view = try XCTUnwrap(present.windows.dropView), field = ChatField("Email addresses")
        view.addSubview(field)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(view.performKeyEquivalent(with: try key(".", 47, .command, in: panel)))
        view.takeKeys(field)
        XCTAssertTrue(panel.takesKeys)
        for (characters, code) in [(" ", UInt16(49)), ("m", 46), ("\r", 36)] { XCTAssertFalse(model.handleKey(try key(characters, code, [], in: panel)), characters) }
        XCTAssertTrue(view.performKeyEquivalent(with: try key(".", 47, .command, in: panel)), "Stop is Command and full stop")
        XCTAssertFalse(view.performKeyEquivalent(with: try key("p", 35, [.control, .option], in: panel)))
        XCTAssertEqual(model.state, .recording)
        // Esc.
        let typing = PanelMail.Typing(present)
        XCTAssertTrue(typing.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertFalse(panel.takesKeys)
        // Return makes the mail, the line goes and the keys with it.
        view.takeKeys(field)
        let typed = NSTextView()
        typed.string = "sam@example.com"
        XCTAssertTrue(typing.control(field, textView: typed, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(mails, [["sam@example.com"]])
        XCTAssertFalse(panel.takesKeys)
        // A click elsewhere and closing give them back too.
        view.takeKeys(field)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
        XCTAssertFalse(panel.takesKeys)
        present.openMailField()
        view.takeKeys(field)
        present.clickedAway()
        XCTAssertEqual(present.pillOpen, .none)
        XCTAssertFalse(panel.takesKeys)
        XCTAssertFalse(present.mailOpen)
    }

    // MARK: Screens in the middle of a take

    private var shown: [CardSource] { scene.scene.shownCards }
    private var names: [Bool] { present.controlsState.screens.map(\.on) }

    private func add(_ monitor: Monitor) async throws {
        present.turn(monitor, on: true)
        try await wait("added") { self.present.adding == nil }
    }

    func testAScreenGoesInAndOutAndTheTakeGoesOn() async throws {
        try await presenting(stream: "room-1")
        let movie = engine.currentFiles?.movie
        XCTAssertEqual(names, [true, false])
        XCTAssertEqual(present.controlsState.screens.map(\.fixed), [true, false], "The last one stays")
        present.turn(one, on: false)
        XCTAssertEqual(present.monitors, [one])
        present.setWay(.side)
        engine.currentTime = 3
        try await add(two)
        XCTAssertEqual(present.monitors, [one, two])
        XCTAssertEqual(scene.sources, [.me, .screen(0), .screen(1)])
        XCTAssertEqual(scene.arrangement, .monitors, "Several use the way that was picked")
        XCTAssertEqual(Set(shown), [.me, .screen(0), .screen(1)])
        XCTAssertEqual(present.windows.wanted.rims.count, 2)
        XCTAssertTrue(present.isWatchingMouse)
        XCTAssertEqual(UserDefaults.standard.array(forKey: "presentMonitors") as? [Int], [91, 92])
        // The first one goes.
        engine.currentTime = 4
        present.turn(one, on: false)
        try await settle()
        XCTAssertEqual(present.monitors, [two])
        XCTAssertNil(model.problem, "Switched off is not lost")
        XCTAssertNil(scene.screenSize)
        XCTAssertEqual(shown, [.me, .screen(1)])
        XCTAssertTrue(two.frame.contains(present.circle))
        XCTAssertFalse(present.isWatchingMouse)
        // And comes back, with a number of its own, so its first file is not written over.
        engine.currentTime = 5
        try await add(one)
        XCTAssertEqual(present.monitors, [two, one])
        XCTAssertEqual(scene.sources, [.me, .screen(1), .screen(2)])
        XCTAssertEqual(Set(shown), [.me, .screen(1), .screen(2)])
        XCTAssertEqual(model.state, .recording)
        XCTAssertEqual(engine.currentFiles?.movie, movie)
        XCTAssertEqual(engine.started, 1)
        XCTAssertEqual(scene.file.scene(at: 2.5).mainScreen, .screen(0))
        XCTAssertFalse(scene.file.scene(at: 4.5).shows(.screen(0)))
    }

    func testAHiddenFaceStaysHiddenWhenAScreenComes() async throws {
        try await presenting()
        present.showFace(false)
        try await add(two)
        XCTAssertFalse(present.showsFace)
        XCTAssertEqual(present.monitors, [one, two])
    }

    func testOneThatCantBeRecordedIsSaidNearYourFace() async throws {
        try await presenting(stream: "room-1")
        refuses = [92]
        try await add(two)
        XCTAssertEqual(present.door, .cant("OpenCam could not record Wall: No. Your take goes on without it."))
        XCTAssertEqual(present.monitors, [one])
        XCTAssertTrue(scene.monitors.isEmpty)
        XCTAssertEqual(scene.sources, [.me, .screen(0)])
        XCTAssertEqual(model.state, .recording)
        refuses = []
        try await add(two)
        XCTAssertEqual(present.monitors, [one, two])
        XCTAssertEqual(scene.sources, [.me, .screen(0), .screen(2)])
    }

    func testTwoQuickClicksAddOne() async throws {
        try await presenting()
        holds = true
        present.turn(two, on: true)
        present.turn(two, on: true)
        try await wait("waiting") { self.held != nil }
        XCTAssertEqual(present.controlsState.screens.map(\.adding), [false, true])
        XCTAssertEqual(present.controlsState.screens.map(\.fixed), [true, true])
        present.turn(one, on: false)
        present.move(to: two)
        XCTAssertEqual(present.monitors, [one])
        holds = false
        held?.resume()
        held = nil
        try await wait("added") { self.present.adding == nil }
        XCTAssertEqual(present.monitors, [one, two])
        XCTAssertEqual(scene.monitors.count, 1)
    }

    private func held(then: () async throws -> Void) async throws {
        holds = true
        present.turn(two, on: true)
        try await wait("waiting") { self.held != nil }
        try await then()
        holds = false
        held?.resume()
        held = nil
        try await settle()
    }

    func testUnpluggedWhileItIsAdded() async throws {
        try await presenting()
        try await held {
            monitors = [one]
            present.screensChanged()
        }
        XCTAssertNil(present.adding)
        XCTAssertEqual(present.monitors, [one])
        XCTAssertTrue(scene.monitors.isEmpty)
        XCTAssertEqual(model.state, .recording)
        if case .cant? = present.door {} else { XCTFail("It is said") }
    }

    func testStoppedWhileItIsAdded() async throws {
        try await presenting()
        try await held {
            present.stop()
            try await wait("saved") { !self.present.isOn && !self.model.hasTake }
        }
        XCTAssertNil(present.adding)
        XCTAssertTrue(scene.monitors.isEmpty)
        XCTAssertFalse(scene.hasScreen)
        XCTAssertNil(model.problem)
    }

    func testBackWhileItIsAdded() async throws {
        try await presenting()
        try await held { present.back() }
        XCTAssertTrue(scene.monitors.isEmpty)
        XCTAssertFalse(scene.hasScreen)
        XCTAssertEqual(model.state, .recording)
        try await presenting()
        try await add(two)
        XCTAssertEqual(present.monitors, [one, two])
    }

    func testTheMenuHasTheScreens() async throws {
        try await presenting()
        func screens() throws -> NSMenu {
            let menu = NSMenu()
            present.fill(menu, with: present.menu)
            XCTAssertTrue(menu.items.contains { $0.title == "Monitor" } == (present.monitors.count == 1), "Going over to another one stays")
            return try XCTUnwrap(menu.items.first { $0.title == "Screens" }?.submenu)
        }
        var list = try screens()
        XCTAssertEqual(list.items.map(\.title), ["Desk", "Wall"])
        XCTAssertEqual(list.items.map(\.state), [.on, .off])
        XCTAssertEqual(list.items.map(\.isEnabled), [false, true])
        try await add(two)
        list = try screens()
        XCTAssertEqual(list.items.map(\.state), [.on, .on])
        XCTAssertEqual(list.items.map(\.isEnabled), [true, true])
    }

    // MARK: The editor, with a number that has no file

    func testAGapInTheNumbersSavesAndShowsRight() async throws {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 640, height: 360), screen: nil, seconds: 6, codec: .h264)
        let size = CGSize(width: 640, height: 400), picture = SizedTakes.buffer(SizedTakes.screen(size))
        // `screen` was there, a second one that was never recorded, and one added again as the third.
        for url in [SceneFile.screenURL(for: movie), SceneFile.monitorURL(for: movie, 2)] {
            try await LayerRenderTests.movie(url, size: size, codec: .h264, seconds: 6, fps: 10) { _ in picture }
        }
        XCTAssertEqual(SceneFile.monitorURLs(for: movie), [[], [SceneFile.monitorURL(for: movie, 2)]])
        let has: [CardSource] = [.me, .screen(0), .screen(2)], first = SceneLayout().arranged(.round, has: has, main: .screen(0), .wide)
        try SceneFile(frame: .wide, changes: [.init(at: 0, scene: first), .init(at: 3, scene: first.turned(to: .screen(2)))]).save(for: movie)
        let e = EditorModel(await TakeLibrary.item(movie))
        defer { e.close() }
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready && e.player.isMuted)
        XCTAssertEqual(e.layout(at: 0)?.media.screenSources, [.screen(0), .screen(2)])
        XCTAssertTrue(e.hasMonitors)
        XCTAssertEqual(e.monitorsToShow(at: 4), [.screen(0), .screen(2)])
        e.seek(4)
        XCTAssertEqual(e.cardStage?.places.map(\.source), [.screen(2), .me])
        XCTAssertEqual(e.itemRows.filter(\.screen).map(\.name), ["Screen 1", "Screen 3"])
    }
}
