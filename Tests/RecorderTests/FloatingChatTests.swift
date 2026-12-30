import AppKit
import Call
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest

/// Where the floating chat is, on made-up monitors.
final class ChatPlacesTests: XCTestCase {
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), room: CGRect(x: 1920, y: 0, width: 2560, height: 1415))
    private let tiny = Monitor(id: 93, name: "Tiny", frame: CGRect(x: 0, y: 0, width: 300, height: 260), room: CGRect(x: 0, y: 0, width: 300, height: 235))

    func testItIsNeverOffAScreen() throws {
        for monitors in [[one], [one, two], [two], [tiny]] {
            for form in [ChatForm.open, .small, .away] {
                for x in [-1.0, 0, 0.3, 1, 4] {
                    for y in [-2.0, 0, 0.5, 1, 3] {
                        for id in [UInt32(91), 92, 7] {
                            for peeking in [false, true] {
                                let r = try XCTUnwrap(ChatPlaces.rect(.init(width: 5000, height: 4000, x: x, y: y, monitor: id, form: form), peeking: peeking, in: monitors))
                                XCTAssertTrue(monitors.contains { $0.room.contains(r) }, "\(r) \(form) at \(x),\(y) on \(monitors.map(\.name))")
                            }
                        }
                    }
                }
            }
        }
        XCTAssertNil(ChatPlaces.rect(.init(), in: []))
    }

    func testDroppedItIsOnTheMonitorUnderItsMiddle() throws {
        let at = CGRect(x: 2600, y: 300, width: 320, height: 380)
        let place = ChatPlaces.dropped(.init(), at: at, in: [one, two])
        XCTAssertEqual(place.monitor, 92)
        let back = try XCTUnwrap(ChatPlaces.rect(place, in: [one, two]))
        XCTAssertEqual(back.minX, at.minX, accuracy: 0.01)
        XCTAssertEqual(back.minY, at.minY, accuracy: 0.01)
        // Past every edge: the nearest monitor, all of it there.
        let far = ChatPlaces.dropped(.init(), at: at.offsetBy(dx: 9000, dy: -4000), in: [one, two])
        XCTAssertEqual(far.monitor, 92)
        XCTAssertTrue(two.room.contains(try XCTUnwrap(ChatPlaces.rect(far, in: [one, two]))))
    }

    func testAnEdgeIsPulledAndTheOtherSideStays() {
        let r = CGRect(x: 400, y: 300, width: 320, height: 380)
        XCTAssertEqual(ChatPlaces.resized(r, 1, 0, by: CGSize(width: 80, height: 50), in: one.room), CGRect(x: 400, y: 300, width: 400, height: 380))
        XCTAssertEqual(ChatPlaces.resized(r, -1, -1, by: CGSize(width: -50, height: -60), in: one.room), CGRect(x: 350, y: 240, width: 370, height: 440))
        XCTAssertEqual(ChatPlaces.resized(r, 0, 1, by: CGSize(width: 80, height: 5000), in: one.room).maxY, one.room.maxY - PillPlaces.margin)
        for (x, y) in [(1, 1), (-1, -1), (1, -1), (-1, 1)] {
            let small = ChatPlaces.resized(r, x, y, by: CGSize(width: -3000 * x, height: -3000 * y), in: one.room)
            XCTAssertEqual(small.size, ChatPlaces.least)
            XCTAssertEqual(x > 0 ? small.minX : small.maxX, x > 0 ? r.minX : r.maxX)
            XCTAssertEqual(y > 0 ? small.minY : small.maxY, y > 0 ? r.minY : r.maxY)
        }
    }

    func testItsEdgesAndCorners() {
        let r = CGRect(x: 0, y: 0, width: 320, height: 380)
        func edge(_ x: Double, _ y: Double) -> [Int]? { ChatPlaces.edge(CGPoint(x: x, y: y), of: r).map { [$0.x, $0.y] } }
        XCTAssertNil(edge(160, 190))
        XCTAssertNil(edge(-30, 190))
        XCTAssertEqual(edge(1, 190), [-1, 0])
        XCTAssertEqual(edge(319, 190), [1, 0])
        XCTAssertEqual(edge(160, 379), [0, 1])
        XCTAssertEqual(edge(160, 1), [0, -1])
        XCTAssertEqual(edge(3, 10), [-1, -1])
        XCTAssertEqual(edge(310, 378), [1, 1])
    }

    func testTheSameMonitorsAreTheSameSet() {
        XCTAssertEqual(ChatPlaces.set([one, two]), ChatPlaces.set([two, one]))
        XCTAssertNotEqual(ChatPlaces.set([one, two]), ChatPlaces.set([one]))
    }
}

/// The floating chat itself. A made-up call and made-up monitors. Nothing is on the screen.
@MainActor
final class FloatingChatTests: XCTestCase {
    private var model: AppModel!, monitors: [Monitor] = [], on = true, sent: [String] = [], canSend = true
    private var was: [(String, Any?)] = []
    private var chat: FloatingChat { model.floating }
    private var lines: ChatModel { model.call.chat }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), room: CGRect(x: 1920, y: 0, width: 2560, height: 1415))
    private let keys = [FloatingChat.placesKey, FloatingChat.lastKey]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        was = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        (monitors, on, sent, canSend) = ([one], true, [], true)
        model = fresh()
    }

    override func tearDown() async throws {
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        model = nil
    }

    /// The app, started again.
    private func fresh() -> AppModel {
        let model = AppModel(engine: PretendEngine())
        model.floating.there = { [unowned self] in monitors }
        model.floating.isOn = { [unowned self] in on }
        model.floating.say = { [unowned self] text, to in
            guard canSend else { return false }
            sent.append(to.map { "\($0): \(text)" } ?? text)
            return true
        }
        model.floating.foldsAfter = 0.05
        model.floating.sync()
        return model
    }

    private func write(_ text: String) { lines.got(text, from: "guest-a", name: "Sam", only: false) }
    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<300 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }
    private func drag(to corner: CGPoint) {
        guard let r = chat.rect else { return XCTFail("Nowhere") }
        chat.move(to: CGRect(origin: corner, size: r.size))
        chat.dropped()
    }

    // MARK: Its three states

    func testOpenSmallAndAway() {
        XCTAssertEqual(chat.form, .open)
        XCTAssertEqual(chat.rect?.size, ChatPlaces.start)
        write("read at once")
        XCTAssertEqual(lines.unread, 0)
        chat.minimize()
        XCTAssertEqual(chat.rect?.size, ChatPlaces.ball)
        write("one")
        write("two")
        XCTAssertEqual(chat.new, 2)
        chat.toggle()
        XCTAssertEqual(chat.form, .open)
        XCTAssertEqual(chat.new, 0)
        XCTAssertEqual(lines.unread, 0)
        chat.hide()
        XCTAssertNil(chat.rect)
        write("three")
        XCTAssertEqual(chat.new, 1)
        chat.toggle()
        XCTAssertEqual(chat.form, .open)
    }

    func testAPeekShowsTheLastLinesAndFoldsBack() async throws {
        chat.minimize()
        write("one")
        chat.hover(true)
        XCTAssertTrue(chat.peeking)
        XCTAssertEqual(chat.form, .small, "It isn't opened")
        XCTAssertEqual(chat.rect?.size, ChatPlaces.peek)
        XCTAssertEqual(chat.new, 0, "You read it")
        write("two")
        XCTAssertEqual(lines.unread, 0, "New ones too, as they come")
        // Out and in again: it stays.
        chat.hover(false)
        chat.hover(true)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(chat.peeking)
        chat.hover(false)
        try await wait("folds") { !self.chat.peeking }
        XCTAssertEqual(chat.rect?.size, ChatPlaces.ball)
        write("three")
        XCTAssertEqual(chat.new, 1)
        // Open, the mouse over it does nothing.
        chat.open()
        chat.hover(true)
        XCTAssertFalse(chat.peeking)
    }

    /// Nothing under the mouse jumps away from it.
    func testThePeekAndTheOpenOneAreWhereTheSmallOneIs() throws {
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 900, y: 500), CGPoint(x: 1900, y: 1070), CGPoint(x: 0, y: 1000)] {
            chat.minimize()
            drag(to: corner)
            let ball = try XCTUnwrap(chat.rect), middle = CGPoint(x: ball.midX, y: ball.midY)
            chat.hover(true)
            XCTAssertTrue(try XCTUnwrap(chat.rect).contains(middle), "peek at \(corner)")
            chat.open()
            XCTAssertTrue(try XCTUnwrap(chat.rect).contains(middle), "open at \(corner)")
        }
    }

    func testDraggedAndClicked() throws {
        let grip = ChatGrip()
        grip.chat = chat
        chat.minimize()
        let at = try XCTUnwrap(chat.rect)
        grip.press(CGPoint(x: at.midX, y: at.midY))
        grip.drag(CGPoint(x: at.midX + 2, y: at.midY + 1))
        grip.release()
        XCTAssertEqual(chat.form, .open, "A click, though the hand shook a little")
        chat.minimize()
        XCTAssertEqual(chat.rect, at)
        grip.press(CGPoint(x: at.midX, y: at.midY))
        grip.drag(CGPoint(x: at.midX + 500, y: at.midY - 100))
        grip.release()
        XCTAssertEqual(chat.form, .small, "Dragging doesn't open it")
        XCTAssertEqual(try XCTUnwrap(chat.rect).minX, at.minX + 500, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(chat.rect).minY, at.minY - 100, accuracy: 0.01)
    }

    func testResizedAndKept() throws {
        chat.open()
        drag(to: CGPoint(x: 600, y: 400))
        let at = try XCTUnwrap(chat.rect)
        chat.resize(at, 1, -1, by: CGSize(width: 120, height: -90))
        chat.dropped()
        let big = try XCTUnwrap(chat.rect)
        XCTAssertEqual(big.width, at.width + 120, accuracy: 0.01)
        XCTAssertEqual(big.height, at.height + 90, accuracy: 0.01)
        XCTAssertEqual(big.maxY, at.maxY, accuracy: 0.01)
        chat.minimize()
        chat.open()
        XCTAssertEqual(chat.rect?.size, big.size)
        chat.minimize()
        chat.resize(try XCTUnwrap(chat.rect), 1, 1, by: CGSize(width: 90, height: 90))
        XCTAssertNil(chat.held, "Small it has no edges")
    }

    // MARK: Remembered

    func testItIsTheSameNextTime() throws {
        chat.open()
        drag(to: CGPoint(x: 1200, y: 500))
        chat.minimize()
        let at = try XCTUnwrap(chat.rect)
        model = fresh()
        XCTAssertEqual(chat.form, .small)
        XCTAssertEqual(chat.rect, at)
        chat.open()
        XCTAssertEqual(try XCTUnwrap(chat.rect).minX, 1200, accuracy: 0.01)
    }

    func testEachSetOfMonitorsHasItsOwnAndOneThatGoesIsNoProblem() throws {
        monitors = [one, two]
        chat.sync()
        drag(to: CGPoint(x: 3000, y: 800))
        let wall = try XCTUnwrap(chat.rect)
        XCTAssertTrue(two.room.contains(wall))
        // The monitor it was on is unplugged, also in the middle of a drag.
        chat.move(to: wall.offsetBy(dx: 50, dy: 0))
        monitors = [one]
        chat.sync()
        XCTAssertTrue(one.room.contains(try XCTUnwrap(chat.rect)))
        XCTAssertEqual(chat.form, .open)
        drag(to: CGPoint(x: 100, y: 200))
        let desk = try XCTUnwrap(chat.rect)
        // Back again, listed the other way round.
        monitors = [two, one]
        chat.sync()
        XCTAssertEqual(chat.rect, wall)
        monitors = [one]
        chat.sync()
        XCTAssertEqual(chat.rect, desk)
        // Small now, small there too.
        chat.minimize()
        monitors = [one, two]
        chat.sync()
        XCTAssertEqual(chat.form, .small)
        // No monitor at all, as when the lid closes, and back.
        monitors = []
        chat.sync()
        XCTAssertNil(chat.rect)
        monitors = [one]
        chat.sync()
        XCTAssertNotNil(chat.rect)
    }

    func testWhatIsSavedWrongStartsAfresh() {
        UserDefaults.standard.set(Data("{".utf8), forKey: FloatingChat.placesKey)
        UserDefaults.standard.set(Data("[]".utf8), forKey: FloatingChat.lastKey)
        model = fresh()
        XCTAssertEqual(chat.place, ChatPlace())
    }

    // MARK: Persistent

    func testItStaysOnEveryPageAndGoesWithTheCall() throws {
        let at = try XCTUnwrap(chat.rect)
        for room in AppRoom.allCases {
            model.room = room
            chat.sync()
            XCTAssertEqual(chat.rect, at, "\(room)")
        }
        write("hello")
        on = false
        chat.sync()
        XCTAssertNil(chat.rect)
        XCTAssertFalse(lines.isShown)
        on = true
        chat.sync()
        XCTAssertEqual(chat.rect, at)
        XCTAssertEqual(chat.form, .open)
        XCTAssertEqual(lines.lines.map(\.text), ["hello"], "The room's own, still there")
    }

    // MARK: Its window

    func testItsWindowIsInNoRecordingAndTakesNothingAway() {
        let panel = chat.make()
        XCTAssertEqual(panel.sharingType, .none)
        XCTAssertFalse(panel.canHide)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
        XCTAssertFalse(panel.isVisible)
    }

    /// The same way as OpenCam's other windows are kept out of a shared monitor: it is only up during a call, and then they all are.
    func testItIsOnlyUpWhenTheAppsWindowsAreKeptOut() async throws {
        chat.isOn = { [unowned self] in model.call.isOn }
        chat.sync()
        XCTAssertFalse(model.call.isOn)
        XCTAssertNil(chat.rect)
        model.shareScreen(true)
        XCTAssertTrue(model.scene.screen.hidesOwnApp)
    }

    // MARK: Keys

    private func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                       characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }
    private func opened() throws -> (SnippetPanel, ChatContent, ChatField) {
        chat.open()
        let panel = chat.make(), view = try XCTUnwrap(chat.content), field = ChatField()
        view.addSubview(field)
        return (panel, view, field)
    }
    private func typing(_ field: ChatField, _ command: Selector, _ typed: NSTextView = NSTextView()) -> Bool {
        ChatSay.Typing(chat).control(field, textView: typed, doCommandBy: command)
    }

    func testItTakesKeysOnlyAfterAClickAndGivesThemBack() throws {
        let (panel, view, field) = try opened()
        XCTAssertFalse(panel.canBecomeKey)
        view.takeKeys(field)
        XCTAssertTrue(panel.canBecomeKey && view.takesKeys)
        XCTAssertTrue(typing(field, #selector(NSResponder.cancelOperation(_:))))
        XCTAssertFalse(panel.takesKeys)
        for away in [{ self.chat.minimize() }, { self.chat.hide() }, { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel) }] {
            chat.open()
            view.takeKeys(field)
            XCTAssertTrue(panel.takesKeys)
            away()
            XCTAssertFalse(panel.takesKeys)
        }
        view.takeKeys(field)
        on = false
        chat.sync()
        XCTAssertFalse(panel.takesKeys, "The call is over")
    }

    func testReturnSendsAndStaysInTheLine() throws {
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

    func testNoShortcutFiresWhileYouWrite() throws {
        let (panel, view, field) = try opened()
        view.takeKeys(field)
        for letter in "abcdefghijklmnopqrstuvwxyz1234567890 \r\u{1b}" { XCTAssertFalse(model.handleKey(try key(String(letter), 0, in: panel)), String(letter)) }
        XCTAssertEqual(model.state, .idle)
        for letter in [".", "r", "s", "z", "p", "\r"] { XCTAssertTrue(view.performKeyEquivalent(with: try key(letter, 0, .command, in: panel)), "Command \(letter) stops here") }
        XCTAssertFalse(view.performKeyEquivalent(with: try key("p", 35, [.control, .option], in: panel)), "The keys for any app go on")
        view.release()
        XCTAssertFalse(view.performKeyEquivalent(with: try key(".", 47, .command, in: panel)))
    }

    func testWhatYouWroteStaysWhenItIsMinimized() throws {
        chat.draft = "half a sen"
        chat.minimize()
        chat.open()
        XCTAssertEqual(chat.draft, "half a sen")
        XCTAssertTrue(chat.send("half a sentence"))
        XCTAssertEqual(chat.draft, "")
    }

    func testForOneGuestOnlyWhileTheyAreThere() {
        chat.to = "guest-a"
        XCTAssertNil(chat.one, "They left, so it is not sent to nobody")
    }

    // MARK: Its menu

    func testItsMenu() async throws {
        func menu() -> NSMenu {
            let menu = NSMenu()
            chat.fill(menu, with: model.present.menu)
            return menu
        }
        XCTAssertEqual(menu().items.filter { !$0.isSeparatorItem }.map(\.title), ["Minimize Chat", "Hide Chat", "Top Left", "Top Right", "Bottom Left", "Bottom Right"])
        let corner = try XCTUnwrap(menu().items.first { $0.title == "Bottom Right" })
        _ = (corner.target as? NSObject)?.perform(corner.action, with: corner)
        try await wait("in its corner") { self.chat.place.x == 1 }
        XCTAssertEqual(try XCTUnwrap(chat.rect).maxX, one.room.maxX - PillPlaces.margin, accuracy: 0.01)
        XCTAssertEqual(menu().items.first { $0.title == "Bottom Right" }?.state, .on)
        chat.minimize()
        XCTAssertEqual(menu().items.first?.title, "Open Chat")
    }
}
