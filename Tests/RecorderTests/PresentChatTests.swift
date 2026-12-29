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

    func testAMessageIsSaidByThePillAndTheChatStaysClosed() async throws {
        try await presenting()
        present.noticeFor = 0.3
        XCTAssertFalse(present.chatUp)
        XCTAssertEqual(items(), ["Show Chat"])
        try await write("Hello")
        XCTAssertFalse(present.chatUp, "It no longer opens by itself")
        XCTAssertEqual(present.door, .message(from: "guest-a", name: "Sam", text: "Hello"))
        XCTAssertNotNil(present.windows.wanted.drop)
        XCTAssertEqual(present.chatNew, 1)
        try await wait("gone") { self.present.door == nil }
        XCTAssertNil(present.windows.wanted.drop)
        XCTAssertEqual(present.chatNew, 1, "The count stays")
    }

    func testOpeningTheChatReadsItAndTakesTheNoticeAway() async throws {
        try await presenting()
        try await write("one")
        try await write("two")
        XCTAssertEqual(items(), ["Show Chat (2 new)"])
        present.showChat(true)
        XCTAssertNil(present.door)
        XCTAssertEqual(chat.unread, 0)
        XCTAssertEqual(present.pillOpen, .chat)
        XCTAssertEqual(items(), ["Hide Chat"])
        XCTAssertEqual(present.windows.wanted.drop?.size, PillPlaces.chat)
        try await write("three")
        XCTAssertNil(present.door, "It is in front of you")
        XCTAssertEqual(present.chatNew, 0)
        present.showChat(false)
        XCTAssertNil(present.windows.wanted.drop)
    }

    func testYourOwnAndWhatWasSaidBeforeAreNotSaid() async throws {
        chat.show([ChatLine(from: "guest-a", to: nil, name: "Sam", text: "last week", only: false)])
        try await presenting()
        XCTAssertNil(present.door)
        XCTAssertTrue(chat.say("mine", as: "You"))
        try await settle()
        XCTAssertNil(present.door)
    }

    func testWithoutACallThereIsNone() async throws {
        stream = nil
        try await presenting()
        try await write("Hello")
        XCTAssertFalse(present.chatUp)
        XCTAssertNil(present.door)
        XCTAssertEqual(items(), [])
        present.showChat(true)
        XCTAssertEqual(present.pillOpen, .none)
        XCTAssertNil(present.windows.wanted.drop)
        XCTAssertEqual(present.windows.wanted.pill?.width, PillPlaces.size(chat: false).width, "No chat button")
    }

    func testTheChatStaysThroughAClickElsewhereAndTheChevronTakesItsPlace() async throws {
        try await presenting()
        present.showChat(true)
        present.clickedAway()
        XCTAssertTrue(present.chatUp)
        present.toggleControls()
        XCTAssertEqual(present.pillOpen, .all)
        present.showChat(true)
        XCTAssertTrue(present.chatUp)
        present.showChat(false)
        XCTAssertEqual(present.pillOpen, .none)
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
        try await write("are you there?")
        XCTAssertEqual(chat.unread, 1, "The Studio's panel is in the hidden window")
        present.back()
        try await settle()
        XCTAssertTrue(chat.isShown)
        XCTAssertEqual(chat.unread, 0)
    }

    func testLeavingPresentTakesItDown() async throws {
        try await presenting()
        present.showChat(true)
        try await write("Hello")
        present.back()
        XCTAssertFalse(chat.isShown)
        XCTAssertEqual(present.pillOpen, .none)
        XCTAssertNil(present.windows.wanted.drop)
        try await write("still here")
        XCTAssertEqual(chat.unread, 1)
    }

    // MARK: Keys

    private func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                       characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    /// The chat open in its window, and a line in it.
    private func opened() throws -> (SnippetPanel, DropContent, ChatField) {
        present.showChat(true)
        let panel = present.windows.makeDrop(), view = try XCTUnwrap(present.windows.dropView), field = ChatField()
        view.addSubview(field)
        return (panel, view, field)
    }

    private func typing(_ field: ChatField, _ command: Selector, _ typed: NSTextView = NSTextView()) -> Bool {
        PresentSay.Typing(present).control(field, textView: typed, doCommandBy: command)
    }

    func testItTakesKeysOnlyAfterAClickAndGivesThemBack() async throws {
        try await presenting()
        let (panel, view, field) = try opened()
        XCTAssertFalse(panel.canBecomeKey)
        view.takeKeys(field)
        XCTAssertTrue(panel.takesKeys && view.takesKeys)
        // Esc.
        XCTAssertTrue(typing(field, #selector(NSResponder.cancelOperation(_:))))
        XCTAssertFalse(panel.takesKeys)
        // Closed, the chevron, and with a click elsewhere.
        view.takeKeys(field)
        present.showChat(false)
        XCTAssertFalse(panel.takesKeys)
        present.showChat(true)
        view.takeKeys(field)
        present.toggleControls()
        XCTAssertFalse(panel.takesKeys)
        present.showChat(true)
        view.takeKeys(field)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
        XCTAssertFalse(panel.takesKeys)
    }

    func testReturnSendsToEveryoneAndStaysInTheBox() async throws {
        try await presenting()
        let (panel, view, field) = try opened(), typed = NSTextView()
        view.takeKeys(field)
        typed.string = "hello all"
        XCTAssertTrue(typing(field, #selector(NSResponder.insertNewline(_:)), typed))
        XCTAssertEqual(sent, ["hello all"])
        XCTAssertEqual(typed.string, "")
        XCTAssertTrue(panel.takesKeys)
        canSend = false
        typed.string = "nobody yet"
        _ = typing(field, #selector(NSResponder.insertNewline(_:)), typed)
        XCTAssertEqual(typed.string, "nobody yet")
    }

    func testNoKeyReachesTheTakeWhileYouWrite() async throws {
        try await presenting()
        let (panel, view, field) = try opened()
        view.takeKeys(field)
        for (characters, code) in [(" ", UInt16(49)), ("m", 46), ("b", 11), ("\r", 36)] { XCTAssertFalse(model.handleKey(try key(characters, code, [], in: panel)), characters) }
        XCTAssertTrue(view.performKeyEquivalent(with: try key(".", 47, .command, in: panel)), "Stop is Command and full stop")
        XCTAssertTrue(view.performKeyEquivalent(with: try key("r", 15, .command, in: panel)))
        XCTAssertFalse(view.performKeyEquivalent(with: try key("p", 35, [.control, .option], in: panel)), "The keys for any app go on")
        XCTAssertEqual(model.state, .recording)
        view.release()
        XCTAssertFalse(view.performKeyEquivalent(with: try key(".", 47, .command, in: panel)))
    }

    // MARK: Links

    private func links(_ text: String) -> [String] {
        let out = ChatLinks.styled(text)
        XCTAssertEqual(String(out.characters), text, "Word for word as it was sent")
        return out.runs.compactMap { run in
            guard run.link != nil else { return nil }
            XCTAssertEqual(run.underlineStyle, .single)
            return run.link?.absoluteString
        }
    }

    func testOnlyWebAddressesAreLinks() {
        XCTAssertEqual(links("see https://example.com/a?b=1 and http://example.org."), ["https://example.com/a?b=1", "http://example.org"])
        XCTAssertEqual(links("**not bold** [label](https://example.com)"), ["https://example.com"])
        XCTAssertEqual(links("mail sam@example.com, mailto:sam@example.com, ftp://example.com/x, file:///etc/hosts, javascript:alert(1)"), [])
        XCTAssertEqual(links("nothing here 👋"), [])
        XCTAssertEqual(links("👋 https://example.com 👋"), ["https://example.com"])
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
