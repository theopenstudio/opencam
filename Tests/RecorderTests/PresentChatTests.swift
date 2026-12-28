import AppKit
import AVFoundation
import Call
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest

/// The chat you see while you present. A made-up camera, made-up monitors and a made-up stream.
/// Nothing is on the screen, nothing of the screen is recorded and nothing goes out.
@MainActor
final class PresentChatTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = [], mouse = CGPoint.zero, clock = 100.0
    private var stream: String?, sent: [String] = [], canSend = true
    private var present: PresentModel { model.present }
    private var chat: ChatModel { model.call.chat }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), room: CGRect(x: 1920, y: 0, width: 2560, height: 1415))
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "presentGuestPlace", "presentChatPlace"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("chat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        (monitors, mouse, clock, stream, sent, canSend) = ([one], CGPoint(x: 100, y: 100), 100, "room-1", [], true)
        present.there = { [unowned self] in monitors }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.mouse = { [unowned self] in mouse }
        present.now = { [unowned self] in clock }
        present.share = { [unowned self] id in
            await Task.yield()
            model.scene.screen.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            capture.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
        present.inStream = { [unowned self] in stream != nil }
        present.streamName = { [unowned self] in stream ?? "" }
        present.say = { [unowned self] in
            guard canSend else { return false }
            sent.append($0)
            return true
        }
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
    private func settle() async throws { try await Task.sleep(for: .milliseconds(60)) }

    private func presenting() async throws {
        model.record()
        engine.currentTime = 1
        present.start(on: monitors)
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
    }

    private func write(_ text: String, from id: String = "guest-a", as name: String = "Sam") async throws {
        chat.got(text, from: id, name: name, only: false)
        try await settle()
    }

    private func items() -> [String] {
        let menu = NSMenu()
        present.fill(menu, with: present.menu)
        return menu.items.map(\.title).filter { $0.contains("Chat") }
    }

    // MARK: When it shows

    func testItComesWithTheFirstMessage() async throws {
        try await presenting()
        XCTAssertFalse(present.chatUp)
        XCTAssertNil(present.windows.wanted.chat)
        XCTAssertEqual(items(), ["Show Chat"])
        try await write("Hello")
        XCTAssertTrue(present.chatUp)
        XCTAssertEqual(present.windows.wanted.chat, present.chatRect)
        XCTAssertEqual(chat.unread, 0, "It is on screen")
        XCTAssertEqual(items(), ["Hide Chat"])
    }

    func testWhatWasSaidBeforeDoesNotBringIt() async throws {
        chat.show([ChatLine(from: "guest-a", to: nil, name: "Sam", text: "last week", only: false)])
        try await presenting()
        XCTAssertFalse(present.chatUp)
    }

    func testWithoutACallThereIsNone() async throws {
        stream = nil
        try await presenting()
        try await write("Hello")
        XCTAssertFalse(present.chatUp)
        XCTAssertEqual(items(), [])
        present.showChat(true)
        XCTAssertNil(present.windows.wanted.chat)
    }

    func testHiddenStaysHiddenAndCounts() async throws {
        try await presenting()
        try await write("one")
        present.showChat(false)
        XCTAssertNil(present.windows.wanted.chat)
        try await write("two")
        try await write("three")
        try await write("four")
        XCTAssertFalse(present.chatUp)
        XCTAssertEqual(chat.unread, 3)
        XCTAssertEqual(items(), ["Show Chat (3 new)"])
        let face = present.windows.makeFace(AVSampleBufferDisplayLayer()).contentView as? SnippetFaceView
        XCTAssertEqual(face?.shownBadge, "3")
        face?.badge = 0
        XCTAssertNil(face?.shownBadge)
        present.showChat(true)
        XCTAssertEqual(chat.unread, 0)
        // A new stream starts over.
        present.showChat(false)
        stream = "room-2"
        XCTAssertTrue(present.chatUp)
    }

    func testShowChatBeforeAnybodyWrote() async throws {
        try await presenting()
        present.showChat(true)
        XCTAssertNotNil(present.windows.wanted.chat)
    }

    // MARK: Who reads

    func testTheStudioAndTheBlockDoNotTurnEachOtherOff() async throws {
        let c = ChatModel()
        c.shows(.studio, true)
        c.shows(.present, true)
        c.shows(.present, false)
        XCTAssertTrue(c.isShown)
        c.shows(.present, true)
        c.shows(.studio, false)
        XCTAssertTrue(c.isShown)
        c.shows(.present, false)
        XCTAssertFalse(c.isShown)
    }

    func testTheHiddenMainWindowReadsNothing() async throws {
        chat.shows(.studio, true)
        try await presenting()
        present.showChat(false)
        try await write("are you there?")
        XCTAssertEqual(chat.unread, 1, "The Studio's panel is in the hidden window")
        present.back()
        try await settle()
        XCTAssertTrue(chat.isShown)
        XCTAssertEqual(chat.unread, 0)
    }

    func testLeavingPresentTakesItDown() async throws {
        try await presenting()
        try await write("Hello")
        present.back()
        XCTAssertFalse(chat.isShown)
        XCTAssertNil(present.windows.wanted.chat)
        try await write("still here")
        XCTAssertEqual(chat.unread, 1)
    }

    // MARK: Keys

    private func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                       characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    func testItTakesKeysOnlyAfterAClickAndGivesThemBack() async throws {
        try await presenting()
        try await write("Hello")
        let panel = present.windows.makeChat()
        let view = try XCTUnwrap(present.windows.chatView)
        XCTAssertFalse(panel.canBecomeKey)
        view.takeKeys()
        XCTAssertTrue(panel.takesKeys && view.takesKeys)
        // Esc.
        XCTAssertTrue(view.control(view.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertFalse(panel.takesKeys)
        view.takeKeys()
        view.close.performClick(nil)
        XCTAssertFalse(panel.takesKeys)
        XCTAssertFalse(present.chatUp)
        // Hidden from the menu, and with a click elsewhere.
        present.showChat(true)
        view.takeKeys()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
        XCTAssertFalse(panel.takesKeys)
        view.takeKeys()
        present.showChat(false)
        XCTAssertFalse(panel.takesKeys)
    }

    func testReturnSendsToEveryoneAndStaysInTheBox() async throws {
        try await presenting()
        let panel = present.windows.makeChat()
        let view = try XCTUnwrap(present.windows.chatView), typed = NSTextView()
        view.takeKeys()
        typed.string = "hello all"
        XCTAssertTrue(view.control(view.field, textView: typed, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(sent, ["hello all"])
        XCTAssertEqual(typed.string, "")
        XCTAssertTrue(panel.takesKeys)
        canSend = false
        typed.string = "nobody yet"
        _ = view.control(view.field, textView: typed, doCommandBy: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(typed.string, "nobody yet")
    }

    func testNoKeyReachesTheTakeWhileYouWrite() async throws {
        try await presenting()
        let panel = present.windows.makeChat()
        let view = try XCTUnwrap(present.windows.chatView)
        view.takeKeys()
        for (characters, code) in [(" ", UInt16(49)), ("m", 46), ("b", 11), ("\r", 36)] { XCTAssertFalse(model.handleKey(try key(characters, code, [], in: panel)), characters) }
        XCTAssertTrue(view.performKeyEquivalent(with: try key(".", 47, .command, in: panel)), "Stop is Command and full stop")
        XCTAssertTrue(view.performKeyEquivalent(with: try key("r", 15, .command, in: panel)))
        XCTAssertFalse(view.performKeyEquivalent(with: try key("p", 35, [.control, .option], in: panel)), "The keys for any app go on")
        XCTAssertEqual(model.state, .recording)
        view.release()
        XCTAssertFalse(view.performKeyEquivalent(with: try key(".", 47, .command, in: panel)))
    }

    // MARK: Place and size

    func testItStartsAwayFromTheFacesAndInside() async throws {
        try await presenting()
        let at = present.chatRect
        XCTAssertTrue(one.room.contains(at))
        XCTAssertFalse(at.intersects(present.circle))
        XCTAssertLessThan(at.midX, one.frame.midX, "Your face is at the right")
        XCTAssertEqual(at.size, ChatPlaces.usual)
    }

    func testPlaceAndSizeAreRememberedAndInside() async throws {
        try await presenting()
        try await write("Hello")
        present.chatMoved(to: CGRect(x: 400, y: 300, width: 500, height: 400))
        XCTAssertEqual(present.chatRect.minY, 300, accuracy: 0.5)
        XCTAssertEqual(present.chatRect.height, 400, accuracy: 0.5)
        present.back()
        try await presenting()
        XCTAssertEqual(present.chatRect.origin.x, 400, accuracy: 0.5)
        XCTAssertEqual(present.chatRect.width, 500, accuracy: 0.5)
        present.chatMoved(to: CGRect(x: -500, y: 3000, width: 5000, height: 20))
        for (got, want) in zip([present.chatRect.minX, present.chatRect.minY, present.chatRect.width, present.chatRect.height], [0.0, 940, 1152, 140] as [CGFloat]) { XCTAssertEqual(got, want, accuracy: 0.5) }
    }

    func testItMovesWithYourFaceToAnotherMonitor() async throws {
        monitors = [one, two]
        try await presenting()
        try await write("Hello")
        present.chatMoved(to: CGRect(x: 192, y: 108, width: 384, height: 270))
        mouse = CGPoint(x: two.frame.midX, y: two.frame.midY)
        present.look()
        clock += 2
        present.look()
        XCTAssertEqual(present.monitor?.id, two.id)
        let at = present.windows.wanted.chat!
        XCTAssertTrue(two.frame.contains(at))
        XCTAssertEqual(at.minX, two.frame.minX + 256, accuracy: 0.5)
        XCTAssertEqual(at.width, 512, accuracy: 0.5)
    }

    func testEveryEdgeAndCornerResizesBetweenItsLimits() {
        let screen = one.frame, at = CGRect(x: 600, y: 300, width: 400, height: 300)
        let size = at.size
        XCTAssertEqual(ChatPlaces.edge(at: CGPoint(x: 200, y: 150), in: size), [])
        XCTAssertEqual(ChatPlaces.edge(at: CGPoint(x: 3, y: 150), in: size), .left)
        XCTAssertEqual(ChatPlaces.edge(at: CGPoint(x: 397, y: 150), in: size), .right)
        XCTAssertEqual(ChatPlaces.edge(at: CGPoint(x: 200, y: 297), in: size), .top)
        XCTAssertEqual(ChatPlaces.edge(at: CGPoint(x: 200, y: 3), in: size), .bottom)
        XCTAssertEqual(ChatPlaces.edge(at: CGPoint(x: 20, y: 290), in: size), [.left, .top])
        XCTAssertEqual(ChatPlaces.edge(at: CGPoint(x: 395, y: 20), in: size), [.right, .bottom])
        for edge: ChatPlaces.Edge in [.left, .right, .top, .bottom, [.left, .top], [.right, .top], [.left, .bottom], [.right, .bottom]] {
            let out = CGSize(width: edge.contains(.left) ? -5000 : 5000, height: edge.contains(.bottom) ? -5000 : 5000)
            let big = ChatPlaces.resized(at, edge, by: out, in: screen)
            let small = ChatPlaces.resized(at, edge, by: CGSize(width: -out.width, height: -out.height), in: screen)
            XCTAssertTrue(screen.contains(big), "\(edge)")
            if edge.contains(.left) || edge.contains(.right) {
                XCTAssertEqual(small.width, 220)
                XCTAssertLessThanOrEqual(big.width, 1152)
                XCTAssertEqual(edge.contains(.left) ? big.maxX : big.minX, edge.contains(.left) ? at.maxX : at.minX, "\(edge): the other side stays")
            } else { XCTAssertEqual(big.width, 400) }
            if edge.contains(.top) || edge.contains(.bottom) {
                XCTAssertEqual(small.height, 140)
                XCTAssertLessThanOrEqual(big.height, 648)
            } else { XCTAssertEqual(big.height, 300) }
        }
    }

    // MARK: Colors and time

    func testColorsDifferAndStay() {
        let c = ChatModel()
        var there = ["a", "b", "c", "d"]
        c.there = { there }
        c.got("hi", from: "c", name: "C", only: false)
        let first = there.map { c.tint($0) }
        XCTAssertEqual(Set(first.map(\.description)).count, 4)
        XCTAssertFalse(first.contains(c.tint(nil)), "Yours is your own")
        // One leaves, others come: nobody gets theirs, and they have it again when they are back.
        there = ["b", "c", "d", "e"]
        c.got("hi", from: "e", name: "E", only: false)
        XCTAssertFalse(first.contains(c.tint("e")))
        there = ["b", "c", "d", "a"]
        c.got("back", from: "a", name: "A", only: false)
        XCTAssertEqual(c.tint("a"), first[0])
        // More than there are colors over a stream: still no two the same among those who are there.
        for i in 0..<20 {
            there = Array(there.suffix(7)) + ["n\(i)"]
            c.got("hi", from: "n\(i)", name: "N", only: false)
            XCTAssertEqual(Set(there.map { c.tint($0).description }).count, there.count, "after \(i)")
        }
        XCTAssertEqual(ChatTint.guests.count, 8)
        c.clear()
        XCTAssertTrue(c.tints.isEmpty)
    }

    func testTheTime() {
        XCTAssertEqual(ChatTint.clock(Date(timeIntervalSince1970: 16 * 3600 + 20 * 60), in: TimeZone(secondsFromGMT: 0)!), "16:20")
        XCTAssertEqual(ChatTint.clock(Date(timeIntervalSince1970: 9 * 3600 + 5 * 60), in: TimeZone(secondsFromGMT: 0)!), "09:05")
    }
}
