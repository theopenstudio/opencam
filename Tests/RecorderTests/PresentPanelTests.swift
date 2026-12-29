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

/// The panel on your monitor while you stream, and screens going in and out of the take.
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
    private var wanted: CGRect? { present.windows.wanted.panel }
    private func items(_ named: String) -> [String] {
        let menu = NSMenu()
        present.fill(menu, with: present.menu)
        return menu.items.map(\.title).filter { $0.contains(named) }
    }
    private var buttons: CGRect { PanelPlaces.buttons(PanelPlaces.height(present.panelState), in: present.monitor!.room, right: present.panelRight) }

    // MARK: When it shows

    func testItComesUpInAStreamAndHidingIsForThatStreamOnly() async throws {
        try await presenting(stream: "room-1")
        XCTAssertTrue(present.panelUp)
        XCTAssertEqual(wanted, CGRect(x: 1920 - 272, y: 70, width: 272, height: 985), "At the right, as high as the monitor's room")
        XCTAssertNil(present.windows.wanted.pill)
        XCTAssertEqual(items("Panel"), ["Hide Panel"])
        present.showPanel(false)
        XCTAssertNil(wanted)
        let pill = try XCTUnwrap(present.windows.wanted.pill)
        XCTAssertEqual(pill.maxX, 1920 - 8)
        XCTAssertEqual(pill.maxY, 70 + 985 - 8)
        XCTAssertEqual(items("Panel"), ["Show Panel"])
        // The same stream, presented again.
        present.back()
        try await settle()
        try await presenting(stream: "room-1")
        XCTAssertFalse(present.panelUp)
        XCTAssertNotNil(present.windows.wanted.pill)
        stream = "room-2"
        XCTAssertTrue(present.panelUp, "A new stream starts over")
        XCTAssertNil(present.windows.wanted.pill)
    }

    func testPresentingAloneItIsAskedForAndAStreamBringsIt() async throws {
        try await presenting()
        XCTAssertFalse(present.panelUp)
        XCTAssertNil(wanted)
        XCTAssertNil(present.windows.wanted.pill)
        present.showPanel(true)
        XCTAssertNotNil(wanted)
        XCTAssertEqual(present.panelState.people, [])
        present.showPanel(false)
        XCTAssertNotNil(present.windows.wanted.pill)
        stream = "room-1"
        present.windows.sync()
        XCTAssertTrue(present.panelUp, "What was picked alone says nothing about the stream")
        present.back()
        XCTAssertNil(wanted)
        XCTAssertNil(present.windows.wanted.pill)
        try await settle()
        try await presenting()
        XCTAssertNil(present.windows.wanted.pill, "Nor is it remembered for the next time alone")
    }

    // MARK: The side, on monitors of any size

    private let sizes = [CGSize(width: 1280, height: 720), CGSize(width: 1512, height: 982), CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1440), CGSize(width: 3840, height: 2160), CGSize(width: 1440, height: 2560)]

    func testTheSideWithFacesInEveryCorner() {
        let state = PanelState(people: [.init(id: "a", name: "Sam")], faces: .circle, screens: [.init(monitor: one, on: true)])
        let height = PanelPlaces.height(state)
        for size in sizes {
            let room = CGRect(x: 100, y: 40, width: size.width, height: size.height - 65)
            let d = SnippetPlaces.face(on: CGRect(origin: .zero, size: size))
            func face(_ right: Bool, _ top: Bool) -> CGRect { CGRect(x: right ? room.maxX - d - 20 : room.minX + 20, y: top ? room.maxY - d - 20 : room.minY + 20, width: d, height: d) }
            func side(_ faces: [CGRect]) -> Bool { PanelPlaces.right(height: height, faces: faces, in: room) }
            XCTAssertTrue(side([]), "\(size)")
            XCTAssertFalse(side([face(true, true)]), "\(size)")
            XCTAssertTrue(side([face(false, true)]), "\(size)")
            XCTAssertTrue(side([face(true, true), face(false, true)]), "Both covered: the right. \(size)")
            // At the bottom it lies over the empty part, where the monitor is high enough.
            let low = face(true, false)
            XCTAssertEqual(side([low]), !low.intersects(PanelPlaces.buttons(height, in: room, right: true)), "\(size)")
            if size.height >= 1080 { XCTAssertTrue(side([low]), "\(size)") }
            for right in [true, false] {
                let glass = PanelPlaces.glass(in: room, right: right), column = PanelPlaces.buttons(height, in: room, right: right)
                XCTAssertTrue(room.contains(glass) && glass.contains(column), "\(size)")
                XCTAssertEqual(right ? glass.maxX : glass.minX, right ? room.maxX : room.minX)
                XCTAssertEqual(PanelPlaces.beside(room, right: right).intersection(column).width, 0)
                XCTAssertTrue(room.contains(PanelPlaces.pill(in: room, right: right)))
            }
            // A crowd scrolls, and the list stops above the bottom.
            let crowd = PanelState(waiting: (0..<30).map { .init(knock: CallKnock(id: "\($0)", name: "Sam", proof: "", visit: "1")) })
            XCTAssertLessThanOrEqual(PanelPlaces.buttons(PanelPlaces.height(crowd), in: room, right: true).height, room.height - PanelPlaces.bottom)
            XCTAssertGreaterThan(room.height - PanelPlaces.bottom, PanelPlaces.head + 100, "Stop is always there")
        }
    }

    func testItChangesSidesAfterADragAndNeverDuringOneAndTheFacesStay() async throws {
        try await presenting(stream: "room-1")
        XCTAssertTrue(present.panelRight)
        let high = CGRect(x: 1700, y: 830, width: 200, height: 200)
        present.faceMoved(to: high)
        XCTAssertTrue(present.panelRight, "Not while it is being dragged")
        present.dragEnded()
        XCTAssertFalse(present.panelRight)
        XCTAssertEqual(present.circle, high, "The face stays")
        XCTAssertEqual(wanted?.minX, 0)
        present.faceMoved(to: CGRect(x: 800, y: 500, width: 200, height: 200))
        present.dragEnded()
        XCTAssertTrue(present.panelRight)
        // A guest's face counts too, and is left where it is.
        inCall = [CallGuest(id: "guest-a", name: "Sam", camera: true, mic: true)]
        cards = ["guest-a"]
        present.guestsChanged()
        let at = present.row.rect
        present.guestMoved(to: CGRect(x: 1920 - at.width, y: 1055 - at.height, width: at.width, height: at.height))
        let put = present.row
        present.dragEnded()
        XCTAssertFalse(present.panelRight)
        XCTAssertEqual(present.row, put)
    }

    // MARK: The door

    func testAKnockIsInThePanelOrOnACardNeverBoth() async throws {
        try await presenting(stream: "room-1")
        knocking = [knock("Sam"), knock("Dana")]
        present.windows.sync()
        XCTAssertNil(present.door)
        XCTAssertEqual(present.panelState.waiting.map(\.knock.name), ["Sam", "Dana"])
        present.showPanel(false)
        XCTAssertEqual(present.door, .knock(knocking[0], more: 1, letting: false))
        present.showPanel(true)
        XCTAssertNil(present.windows.wanted.door)
        // Copied from the panel is said on its button. From the menu, on the card too.
        knocking = []
        present.noticeFor = 0.2
        present.copyFromPanel()
        XCTAssertEqual(copies, 1)
        XCTAssertTrue(present.panelState.copied)
        XCTAssertNil(present.door)
        try await wait("back to Copy link") { !self.present.panelState.copied }
        XCTAssertNil(present.door)
        present.invite()
        XCTAssertEqual(present.door, .copied)
    }

    func testCopyLinkPresentingAloneOpensTheStream() async throws {
        try await presenting()
        present.showPanel(true)
        present.copyFromPanel()
        XCTAssertEqual(opened, 1)
        XCTAssertTrue(present.panelUp)
        XCTAssertNil(present.door)
        present.openStream = { _ in false }
        stream = nil
        present.showPanel(true)
        present.copyFromPanel()
        XCTAssertFalse(present.panelState.copied)
        if case .cant? = present.door {} else { XCTFail("Why is said on a card, panel or not") }
    }

    func testPeopleAreNamedAndKeepTheirPicture() async throws {
        try await presenting(stream: "room-1")
        let face = NSImage(size: CGSize(width: 4, height: 4))
        present.knockPictures = { ["guest-a": face] }
        knocking = [CallKnock(id: "guest-a", name: "Sam", proof: "", visit: "1")]
        present.windows.sync()
        XCTAssertEqual(present.panelState.waiting.first?.picture, face)
        (knocking, inCall) = ([], [CallGuest(id: "guest-a", name: "Sam", camera: true, mic: true), CallGuest(id: "guest-b", name: "", camera: false, mic: true)])
        present.knockPictures = { [:] }
        XCTAssertEqual(present.panelState.people.map(\.name), ["Sam", "Your guest"])
        XCTAssertEqual(present.panelState.people.first?.picture, face)
        present.removePerson("guest-a")
        XCTAssertEqual(removed, ["guest-a"])
    }

    func testTheShapeIsOfferedWhileFacesFloat() async throws {
        try await presenting(stream: "room-1")
        XCTAssertEqual(present.panelState.faces, .circle)
        present.faceShape = .wide
        XCTAssertEqual(present.panelState.faces, .wide)
        present.setView(.screen)
        XCTAssertNil(present.panelState.faces)
    }

    func testTheChatAndTheCardStayOffThePanel() async throws {
        try await presenting(stream: "room-1")
        for right in [true, false] {
            if !right {
                present.faceMoved(to: CGRect(x: 1700, y: 830, width: 200, height: 200))
                present.dragEnded()
            }
            present.chatStart = nil
            XCTAssertEqual(present.panelRight, right)
            XCTAssertFalse(present.chatRect.intersects(buttons))
            XCTAssertEqual(present.besidePanel.intersection(buttons).width, 0)
        }
    }

    // MARK: Email

    func testAddresses() {
        let some = PanelPlaces.addresses(" Sam@Example.com, dana@example.com  sam@example.com;lee@example.org ")
        XCTAssertEqual(some.good, ["sam@example.com", "dana@example.com", "lee@example.org"])
        XCTAssertNil(some.bad)
        XCTAssertEqual(PanelPlaces.addresses("sam@example.com nobody").bad, "nobody")
        XCTAssertEqual(PanelPlaces.addresses("sam@example.com nobody").good, [])
        XCTAssertEqual(PanelPlaces.addresses("  ,  ").good, [])
    }

    func testEmail() async throws {
        try await presenting(stream: "room-1")
        present.openMailField()
        XCTAssertTrue(present.panelState.mailOpen)
        present.mailText = "sam@example"
        present.sendMail()
        XCTAssertEqual(present.panelState.mailNote, "\"sam@example\" isn't an email address.")
        XCTAssertEqual(mails, [])
        present.mailText = "sam@example.com, dana@example.com"
        present.sendMail()
        XCTAssertEqual(mails, [["sam@example.com", "dana@example.com"]])
        XCTAssertFalse(present.panelState.mailOpen)
        XCTAssertTrue(present.panelState.mailed)
        XCTAssertEqual(opened, 0)
        present.openMailField()
        mailWorks = false
        present.mailText = "sam@example.com"
        present.sendMail()
        XCTAssertNotNil(present.panelState.mailNote)
        XCTAssertTrue(present.panelState.mailOpen)
    }

    func testEmailPresentingAloneOpensTheStreamAndSaysNothingWasCopied() async throws {
        try await presenting()
        present.showPanel(true)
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
        present.openMailField()
        let panel = present.windows.makePanel()
        let view = try XCTUnwrap(present.windows.panelView), field = ChatField("Email addresses")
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
        // A click elsewhere, Hide and Back give them back too.
        view.takeKeys(field)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
        XCTAssertFalse(panel.takesKeys)
        present.openMailField()
        view.takeKeys(field)
        present.showPanel(false)
        XCTAssertFalse(panel.takesKeys)
        XCTAssertFalse(present.mailOpen)
    }

    // MARK: Screens in the middle of a take

    private var shown: [CardSource] { scene.scene.shownCards }
    private var names: [Bool] { present.panelState.screens.map(\.on) }

    private func add(_ monitor: Monitor) async throws {
        present.turn(monitor, on: true)
        try await wait("added") { self.present.adding == nil }
    }

    func testAScreenGoesInAndOutAndTheTakeGoesOn() async throws {
        try await presenting(stream: "room-1")
        let movie = engine.currentFiles?.movie
        XCTAssertEqual(names, [true, false])
        XCTAssertEqual(present.panelState.screens.map(\.fixed), [true, false], "The last one stays")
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
        XCTAssertEqual(present.panelState.screens.map(\.adding), [false, true])
        XCTAssertEqual(present.panelState.screens.map(\.fixed), [true, true])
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

    // MARK: Pictures, when PANEL_SHOTS names a folder. Drawn in memory.

    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    private func picture(_ view: some View, _ size: CGSize) async throws -> NSImage {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size)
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
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private enum Page { case white, dark, busy }

    private func page(_ kind: Page, _ size: CGSize) {
        (kind == .dark ? NSColor(white: 0.09, alpha: 1) : .white).setFill()
        CGRect(origin: .zero, size: size).fill()
        if kind == .busy {
            for i in 0..<400 {
                NSColor(hue: CGFloat(i % 17) / 17, saturation: 0.8, brightness: 0.95, alpha: 1).setFill()
                CGRect(x: CGFloat((i * 97) % Int(size.width)), y: CGFloat((i * 61) % Int(size.height)), width: 150, height: 70).fill()
            }
        }
        let line: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: kind == .dark ? NSColor(white: 0.8, alpha: 1) : .black]
        for i in 0..<Int(size.height / 34) {
            (String(repeating: "A page of words under the panel, as any app has them. ", count: 5) as NSString).draw(at: CGPoint(x: 40, y: size.height - 40 - CGFloat(i) * 34), withAttributes: line)
        }
    }

    /// The black part over the page without the blur, which is the hardest case for reading.
    private func shot(_ state: PanelState, _ monitor: CGSize, _ kind: Page, hidden: Bool = false, faces: [(CGRect, String)] = []) async throws -> NSImage {
        let clock = ClockModel()
        clock.time = 134
        let room = CGRect(x: 0, y: 0, width: monitor.width, height: monitor.height - 25)
        let buttons = PanelPlaces.buttons(PanelPlaces.height(state), in: room, right: state.right)
        let pill = PanelPlaces.pill(in: room, right: state.right)
        let content = hidden
            ? try await picture(PresentPill(waiting: state.waiting.count, paused: state.paused, right: state.right, clock: clock), pill.size)
            : try await picture(PresentPanel(state: state, clock: clock, scrolls: PanelPlaces.height(state) > buttons.height), buttons.size)
        let shade = PanelGlass.mask(right: state.right, strength: 0.86)
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(monitor.width), pixelsHigh: Int(monitor.height), bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        page(kind, monitor)
        if hidden { content.draw(in: pill) } else {
            shade.draw(in: PanelPlaces.glass(in: room, right: state.right))
            content.draw(in: buttons)
        }
        for (at, name) in faces {
            NSColor(red: 0.15, green: 0.19, blue: 0.24, alpha: 1).setFill()
            NSBezierPath(ovalIn: at).fill()
            (name as NSString).draw(at: CGPoint(x: at.midX - 14, y: at.midY - 8), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.white])
            NSColor.white.withAlphaComponent(0.7).setStroke()
            let ring = NSBezierPath(ovalIn: at.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 2
            ring.stroke()
        }
        let image = NSImage(size: monitor)
        image.addRepresentation(rep)
        return image
    }

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["PANEL_SHOTS"] else { throw XCTSkip("no PANEL_SHOTS") }
        let folder = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func save(_ image: NSImage, _ name: String, crop: CGRect? = nil) throws {
            var cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            if let crop { cg = try XCTUnwrap(cg.cropping(to: crop)) }
            try XCTUnwrap(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
        }
        let big = CGSize(width: 1440, height: 900), small = CGSize(width: 1280, height: 720)
        let screens: [PanelState.Screen] = [.init(monitor: one, on: true, fixed: true), .init(monitor: two)]
        let alone = PanelState(faces: .circle, screens: screens)
        var full = alone
        full.people = [.init(id: "a", name: "Sam"), .init(id: "b", name: "Alexandra Longname-Example")]
        full.waiting = [.init(knock: knock("Dana"))]
        var mail = full
        (mail.mailOpen, mail.copied, mail.faces) = (true, true, .wide)
        mail.mailNote = "\"sam@example\" isn't an email address."
        let me = (CGRect(x: 1440 - 190, y: 30, width: 170, height: 170), "You"), sam = (CGRect(x: 1440 - 370, y: 30, width: 170, height: 170), "Sam")
        let right = CGRect(x: 1440 - 420, y: 0, width: 420, height: 900)
        for (name, kind) in [("white", Page.white), ("dark", .dark), ("busy", .busy)] {
            let image = try await shot(full, big, kind, faces: [me, sam])
            try save(image, "panel-\(name)")
            try save(image, "panel-\(name)-close", crop: right)
        }
        try save(try await shot(alone, big, .white, faces: [me]), "panel-alone", crop: right)
        try save(try await shot(mail, big, .white, faces: [me]), "panel-email", crop: right)
        var left = full
        (left.right, left.paused) = (false, true)
        try save(try await shot(left, big, .white), "panel-left", crop: CGRect(x: 0, y: 0, width: 420, height: 900))
        var waiting = full
        waiting.waiting = [.init(knock: knock("Dana")), .init(knock: knock("Lee"), letting: true)]
        try save(try await shot(waiting, big, .white, hidden: true), "panel-pill", crop: CGRect(x: 1440 - 420, y: 0, width: 420, height: 160))
        var crowd = mail
        crowd.waiting = [.init(knock: knock("Dana")), .init(knock: knock("Lee")), .init(knock: knock("Kim"))]
        try save(try await shot(crowd, small, .white), "panel-small")
    }
}
