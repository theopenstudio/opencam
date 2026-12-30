import AppKit
import AVFoundation
import Call
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest

/// The floating chat while you present, and what the pill has of it. A made-up camera, made-up monitors and a made-up stream.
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
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "presentGuestPlace", "presentGuestPlaces", FloatingChat.placesKey, FloatingChat.lastKey]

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
        model.floating.there = { [unowned self] in monitors }
        model.floating.isOn = { [unowned self] in stream != nil }
        model.floating.say = { [unowned self] text, to in
            guard canSend else { return false }
            sent.append(to.map { "\($0): \(text)" } ?? text)
            return true
        }
        model.floating.minimize()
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

    func testAMessageIsSaidByThePillAndTheSmallChatStaysSmall() async throws {
        try await presenting()
        present.noticeFor = 0.3
        XCTAssertFalse(present.chatUp)
        XCTAssertEqual(items(), ["Show Chat", "Hide Chat"])
        try await write("Hello")
        XCTAssertFalse(present.chatUp, "It doesn't open by itself")
        XCTAssertEqual(present.door, .message(from: "guest-a", name: "Sam", text: "Hello"))
        XCTAssertNotNil(present.windows.wanted.drop)
        XCTAssertEqual(model.floating.new, 1)
        XCTAssertEqual(present.chatNew, 0, "The small chat counts, so the pill doesn't too")
        try await wait("gone") { self.present.door == nil }
        XCTAssertNil(present.windows.wanted.drop)
        XCTAssertEqual(model.floating.new, 1, "The count stays")
    }

    func testHiddenTheCountIsOnThePill() async throws {
        try await presenting()
        model.floating.hide()
        try await write("one")
        try await write("two")
        XCTAssertEqual(present.chatNew, 2)
        XCTAssertEqual(items(), ["Show Chat (2 new)"])
        present.showChat(true)
        XCTAssertEqual(present.chatNew, 0)
        XCTAssertEqual(chat.unread, 0)
    }

    func testOpeningTheChatReadsItAndTakesTheNoticeAway() async throws {
        try await presenting()
        try await write("one")
        present.showChat(true)
        XCTAssertNil(present.door)
        XCTAssertEqual(chat.unread, 0)
        XCTAssertTrue(present.chatUp)
        XCTAssertEqual(present.pillOpen, .none, "Nothing hangs on the pill")
        XCTAssertNil(present.windows.wanted.drop)
        XCTAssertEqual(items(), ["Minimize Chat", "Hide Chat"])
        XCTAssertEqual(model.floating.rect?.size, ChatPlaces.start)
        try await write("two")
        XCTAssertNil(present.door, "It is in front of you")
        XCTAssertEqual(chat.unread, 0)
        present.showChat(false)
        XCTAssertEqual(model.floating.form, .small)
        XCTAssertEqual(model.floating.rect?.size, ChatPlaces.ball)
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
        XCTAssertNil(model.floating.rect)
        XCTAssertNil(present.windows.wanted.drop)
        XCTAssertEqual(present.windows.wanted.pill?.width, PillPlaces.size(chat: false).width, "No chat button")
    }

    func testItStaysThroughAClickElsewhereAndBesideTheControls() async throws {
        try await presenting()
        present.showChat(true)
        let at = model.floating.rect
        present.clickedAway()
        present.toggleControls()
        XCTAssertEqual(present.pillOpen, .all)
        XCTAssertTrue(present.chatUp, "Both can be open")
        for view in PresentView.allCases { present.setView(view) }
        XCTAssertTrue(present.chatUp)
        XCTAssertEqual(model.floating.rect, at)
    }

    /// The same one, in the same place, open, before, while and after.
    func testItGoesAlongBetweenTheStudioAndPresenterMode() async throws {
        model.floating.open()
        let at = model.floating.rect
        XCTAssertEqual(model.floating.level, .floating)
        try await presenting()
        XCTAssertEqual(model.floating.level, PresentWindows.chatLevel)
        XCTAssertTrue(present.chatUp)
        XCTAssertEqual(model.floating.rect, at)
        try await write("are you there?")
        XCTAssertEqual(chat.unread, 0)
        present.back()
        XCTAssertEqual(model.floating.level, .floating)
        XCTAssertEqual(model.floating.form, .open)
        XCTAssertEqual(model.floating.rect, at)
        XCTAssertTrue(chat.isShown)
    }

    func testItIsOverTheFacesAndUnderThePill() {
        let levels = [PresentWindows.faceLevel, PresentWindows.chatLevel, PresentWindows.dropLevel, PresentWindows.pillLevel].map(\.rawValue)
        XCTAssertEqual(levels, levels.sorted())
        XCTAssertEqual(Set(levels).count, 4)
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
