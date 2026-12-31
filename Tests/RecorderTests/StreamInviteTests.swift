import AppKit
import SwiftUI
import XCTest
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder

/// The card that opens a room, and the ways out of one, with a made-up camera and call server. Nothing is on the screen,
/// nothing goes out, and neither the clipboard nor the mail app is touched.
@MainActor
final class StreamInviteTests: XCTestCase {
    private enum Answer { case says(Int, String), fails(URLError.Code) }
    private var posts: [URLRequest] = [], answers: [Answer] = [], holds = false, held: CheckedContinuation<Void, Never>?
    private var dir: URL!, model: AppModel!, engine: PretendEngine!, page: CallPage!
    private var was: [(String, Any?)] = []
    private var copied: [String] = [], mails: [URL] = [], me = "me@example.com"
    /// The questions asked, and what is answered to them.
    private var asked: [(title: String, text: String, answers: [String])] = [], answer = 0, yes = true
    private let keys = ["recordingsFolder", "project", "projectBeforeRoom", "frame", "screenFill", AfterStop.key, "afterTake", StudioSettings.fullKey, "call.replies", StudioPanel.tabKey, StudioPanel.hiddenKey, "faceShape"]
    private var invite: StreamInvite { model.invite }
    private var rooms: RoomsModel { model.rooms }
    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("invite-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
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
        model.rooms.read = { _ in nil }
        (copied, mails, me, asked, answer, yes) = ([], [], "me@example.com", [], 0, true)
        (posts, answers, holds, held) = ([], [], false, nil)
        // A pretend site. It says what the test put in `answers`, and that all went when there is nothing.
        model.rooms.post = { [unowned self] request in
            posts.append(request)
            if holds { await withCheckedContinuation { held = $0 } }
            let answer = answers.isEmpty ? Answer.says(200, #"{"sent":1}"#) : answers.removeFirst()
            switch answer {
            case let .says(status, json): return (Data(json.utf8), status)
            case let .fails(code): throw URLError(code)
            }
        }
        model.rooms.replies = { [unowned self] in me }
        model.rooms.doorEvery = 3600
        model.rooms.copyText = { [unowned self] in copied.append($0) }
        model.rooms.openMail = { [unowned self] in mails.append($0); return true }

        model.present.isAllowed = { true }
        model.choose = { [unowned self] title, text, answers, then in asked.append((title, text, answers)); then(answer) }
        model.confirm = { [unowned self] title, text, _, confirm, go in asked.append((title, text, [confirm])); if yes { go() } }
        model.room = .home
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        held?.resume()
        held = nil
        model.rooms.leave()
        model.rooms.watch(false)
        model.call.leave()
        await model.call.settled()
        model.closeEditor()
        SnippetModel.shared.pose(.idle)
        UserDefaults.standard.removeObject(forKey: "call.replies")
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine, page) = (nil, nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<600 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what) \(model.problem ?? "")")
    }

    private func nothingStarted(_ line: UInt = #line) {
        XCTAssertEqual(engine.started, 0, line: line)
        XCTAssertNil(rooms.here, line: line)
        XCTAssertFalse(model.call.isOn, line: line)
        XCTAssertEqual(model.present.phase, .off, line: line)
        XCTAssertEqual(model.room, .home, line: line)
    }

    func testTheCardStartsNothingAndCancelMakesNoRoom() {
        invite.open()
        XCTAssertTrue(invite.isOpen)
        XCTAssertEqual(invite.name, "Studio")
        XCTAssertTrue(invite.link?.hasPrefix("https://guests.example.com/j/") == true, invite.link ?? "no link")
        XCTAssertFalse(invite.link?.contains("#") == true, "Not marked as a stream")
        XCTAssertTrue(invite.canOpen)
        nothingStarted()
        XCTAssertTrue(copied.isEmpty && mails.isEmpty)
        invite.cancel()
        XCTAssertFalse(invite.isOpen)
        rooms.reload()
        XCTAssertTrue(rooms.all.isEmpty)
        XCTAssertNil(model.problem)
    }

    func testDefaultStudioReusesItsProjectAndShowsTheRightLink() throws {
        let old = try rooms.create("Room 5")
        let oldLink = try XCTUnwrap(rooms.roomLink(old))
        invite.open()
        XCTAssertEqual(invite.name, "Studio")
        invite.copy()
        let first = try XCTUnwrap(invite.written), link = try XCTUnwrap(invite.link)
        invite.cancel()
        XCTAssertTrue(rooms.live.isEmpty)
        invite.open()
        XCTAssertEqual(invite.link, link)
        invite.name = "Interview"
        XCTAssertNotEqual(invite.link, link)
        invite.name = "Studio"
        invite.openRoom()
        XCTAssertEqual(rooms.here, first)
        XCTAssertEqual(rooms.live.map(\.id), [first])
        rooms.close(first)
        invite.open()
        let renewed = try XCTUnwrap(invite.link)
        XCTAssertNotEqual(renewed, link)
        XCTAssertEqual(rooms.find(first)?.room.state, .closed)
        invite.copy()
        XCTAssertEqual(copied.last, renewed)
        XCTAssertEqual(invite.written, first)
        XCTAssertEqual(rooms.roomLink(old), oldLink)
        XCTAssertEqual(rooms.all.count, 2)
    }

    func testOpenRoomMakesItAndGoesIn() throws {
        invite.open()
        let link = try XCTUnwrap(invite.link)
        invite.name = "Dana Levi"
        invite.openRoom()
        XCTAssertFalse(invite.isOpen)
        XCTAssertEqual(rooms.now?.name, "Dana Levi")
        XCTAssertEqual(rooms.roomLink(try XCTUnwrap(rooms.here)), link, "The link the card showed")
        XCTAssertEqual(model.room, .podcast)
        XCTAssertFalse(model.isTaking, "Nothing records before a click")
        XCTAssertEqual(model.present.phase, .off)
        XCTAssertTrue(copied.isEmpty)
    }

    func testCopyLinkMakesTheRoomAndItStays() throws {
        invite.open()
        let link = try XCTUnwrap(invite.link)
        invite.copy()
        XCTAssertEqual(copied, [link])
        XCTAssertTrue(invite.copied)
        XCTAssertEqual(rooms.all.map(\.name), ["Studio"])
        nothingStarted()
        // Renamed after: the same room, the same link.
        invite.name = "Weekly show"
        invite.openRoom()
        XCTAssertEqual(rooms.all.map(\.name), ["Weekly show"])
        XCTAssertEqual(rooms.now?.name, "Weekly show")
        XCTAssertEqual(rooms.roomLink(try XCTUnwrap(rooms.here)), link)
    }

    /// Clicks Email it and waits for the answer.
    private func email() async throws {
        invite.email()
        try await wait("answered") { !invite.sending }
    }

    private func body(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    func testAnEmailedInviteMakesTheRoomAndGoesThroughYourSite() async throws {
        invite.open()
        invite.address = "Sam@example.com, kim@example.com  lee@example.com,sam@example.com"
        answers = [.says(200, #"{"sent":3}"#)]
        try await email()
        XCTAssertEqual(try body(posts[0])["to"] as? [String], ["sam@example.com", "kim@example.com", "lee@example.com"])
        XCTAssertEqual(try body(posts[0])["reply"] as? String, "me@example.com")
        XCTAssertEqual(try body(posts[0])["n"] as? [Int], [0, 0, 0])
        XCTAssertTrue(mails.isEmpty, "Your site sent it")
        XCTAssertTrue(invite.sent)
        XCTAssertEqual(invite.address, "", "Another person can be typed")
        XCTAssertEqual(invite.mailButton, "Sent")
        let room = try XCTUnwrap(rooms.find(XCTUnwrap(invite.written))?.room)
        XCTAssertEqual(room.members.map(\.label), ["sam@example.com", "kim@example.com", "lee@example.com"])
        XCTAssertNotNil(room.person("sam@example.com")?.invited)
        nothingStarted()
    }

    func testYourOwnEmailIsAskedForWhenThereIsNone() async throws {
        me = ""
        invite.open()
        XCTAssertTrue(invite.asksEmail)
        invite.copy()
        XCTAssertEqual(copied.count, 1, "Copying doesn't need it")
        invite.address = "sam@example.com"
        invite.email()
        XCTAssertEqual(invite.said, "Type your own email too: an invite needs it.")
        XCTAssertTrue(posts.isEmpty && mails.isEmpty)
        me = "me@example.com"
        try await email()
        XCTAssertEqual(posts.count, 1)
        invite.cancel()
        invite.open()
        XCTAssertFalse(invite.asksEmail, "Once")
    }

    func testABadAddressIsSaidAndElevenAreTooMany() {
        invite.open()
        invite.address = "sam@example.com, kim@"
        invite.email()
        XCTAssertEqual(invite.said, "\"kim@\" isn't an email address.")
        invite.address = "sam@example.com"
        XCTAssertNil(invite.said, "Gone when you type")
        invite.address = "  , "
        invite.email()
        invite.address = (1...11).map { "p\($0)@example.com" }.joined(separator: " ")
        invite.email()
        XCTAssertEqual(invite.said, "Ten addresses at a time.")
        XCTAssertTrue(posts.isEmpty && mails.isEmpty)
    }

    func testWhileItIsSentNothingElseStartsAndALateAnswerIsForNobody() async throws {
        holds = true
        invite.open()
        invite.address = "sam@example.com"
        answers = [.says(503, #"{"problem":"setup"}"#)]
        invite.email()
        XCTAssertEqual(invite.mailButton, "Sending…")
        XCTAssertFalse(invite.canOpen)
        invite.email()
        _ = invite.key(36, command: false, typing: true)
        try await wait("asked") { held != nil }
        XCTAssertEqual(posts.count, 1, "Once, whatever is pressed")
        nothingStarted()
        invite.cancel()
        held?.resume()
        held = nil
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(mails.isEmpty, "No mail app opens after Cancel")
    }

    func testWhenTheSiteCantYourMailAppHasIt() async throws {
        let cases: [(Answer, String)] = [
            (.says(503, #"{"problem":"setup"}"#), "Your site isn't set up to send mail yet, so your mail app has it ready."),
            (.says(404, "<html>"), "Your site isn't set up to send mail yet, so your mail app has it ready."),
            (.fails(.cannotConnectToHost), "Your site couldn't be reached, so your mail app has it ready."),
            (.says(401, #"{"problem":"refused"}"#), "Your site didn't take the invite, so your mail app has it ready."),
        ]
        invite.open()
        for (answer, said) in cases {
            answers = [answer]
            invite.address = "sam@example.com"
            let before = mails.count
            try await email()
            XCTAssertEqual(mails.count, before + 1)
            XCTAssertEqual(invite.said, said)
            XCTAssertTrue(invite.mailed)
            invite.address = ""
        }
        XCTAssertEqual(rooms.all.count, 1)
    }

    func testAfterATimeoutTheMailAppTakesASecondClick() async throws {
        answers = [.fails(.timedOut)]
        invite.open()
        invite.address = "sam@example.com"
        try await email()
        XCTAssertTrue(mails.isEmpty, "Never by itself: it may have gone")
        XCTAssertEqual(invite.said, "It may have been sent. Open mail sends it yourself.")
        XCTAssertEqual(invite.mailButton, "Open mail")
        _ = invite.key(36, command: false, typing: true)
        XCTAssertTrue(mails.isEmpty, "Return doesn't either")
        invite.email()
        XCTAssertEqual(mails.count, 1)
        XCTAssertEqual(posts.count, 1, "Not sent from the site again")
        XCTAssertNil(invite.said)
    }

    func testWhoDidNotGetItStaysInTheLine() async throws {
        answers = [.says(200, #"{"sent":1,"failed":["kim@example.com"]}"#)]
        invite.open()
        invite.address = "sam@example.com, kim@example.com"
        try await email()
        XCTAssertEqual(invite.address, "kim@example.com")
        XCTAssertEqual(invite.said, "Sent, but not to kim@example.com. Try again.")
        XCTAssertTrue(mails.isEmpty)
    }

    func testNoMailAppIsSaidInTheCard() async throws {
        model.rooms.openMail = { _ in false }
        answers = [.fails(.cannotFindHost)]
        invite.open()
        invite.address = "sam@example.com"
        try await email()
        XCTAssertNotNil(invite.said)
        XCTAssertNil(model.problem)
    }

    func testMissingSetupIsSaidAndThereIsNoLink() {
        model.call.hasSecret = { false }
        model.call.place = { CallPlace(server: "", key: "") }
        invite.open()
        XCTAssertTrue(invite.isOpen)
        XCTAssertNotNil(invite.missing)
        XCTAssertNil(invite.link)
        XCTAssertFalse(invite.canOpen)
        invite.openRoom()
        XCTAssertTrue(invite.isOpen, "It doesn't close without a word")
        nothingStarted()
        // Set up in Settings meanwhile: the card catches up.
        model.call.hasSecret = { true }
        model.call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        invite.refresh()
        XCTAssertNil(invite.missing)
        XCTAssertNotNil(invite.link)
    }

    func testWhatIsInTheWayIsSaidInTheCard() {
        SnippetModel.shared.pose(.recording)
        invite.open()
        XCTAssertTrue(invite.blocked?.contains("recording your screen") == true)
        XCTAssertFalse(invite.canOpen)
        XCTAssertNil(model.problem, "Said in the card, not behind it")
        SnippetModel.shared.pose(.idle)
        invite.refresh()
        XCTAssertNil(invite.blocked)
        XCTAssertTrue(invite.canOpen)
    }

    func testWithFiveOpenItSaysSoUntilOneIsClosed() throws {
        rooms.reload()
        for _ in 0..<CallRoom.most { try rooms.create() }
        invite.open()
        XCTAssertTrue(invite.full)
        XCTAssertNil(invite.link)
        XCTAssertFalse(invite.canOpen)
        model.askClose(try XCTUnwrap(rooms.active.first))
        XCTAssertEqual(asked.last?.answers, ["Close Room"])
        invite.refresh()
        XCTAssertFalse(invite.full)
        XCTAssertNotNil(invite.link)
        XCTAssertTrue(invite.isOpen)
    }

    func testARoomFromBeforeIsGoneIntoOrOpenedAgain() throws {
        rooms.reload()
        let active = try rooms.create("Weekly show"), closed = try rooms.create("Dana Levi")
        let old = try XCTUnwrap(rooms.roomLink(closed))
        rooms.close(closed)
        invite.open()
        invite.go(to: active)
        XCTAssertFalse(invite.isOpen)
        XCTAssertEqual(rooms.here, active)
        rooms.leave()
        invite.open()
        invite.reopen(closed)
        XCTAssertEqual(rooms.here, closed)
        XCTAssertEqual(rooms.now?.room.state, .active)
        XCTAssertEqual(rooms.now?.name, "Dana Levi", "The same name")
        XCTAssertNotEqual(rooms.roomLink(closed), old, "A new link")
    }

    func testInviteByEmailForARoomThereIs() async throws {
        rooms.reload()
        let id = try rooms.create("Weekly show")
        model.copyLink(id, mail: true)
        XCTAssertTrue(invite.isOpen)
        XCTAssertEqual(invite.of, id)
        XCTAssertEqual(invite.name, "Weekly show")
        XCTAssertEqual(invite.link, rooms.roomLink(id))
        invite.address = "sam@example.com"
        try await email()
        XCTAssertEqual(rooms.find(id)?.room.members.map(\.label), ["sam@example.com"])
        XCTAssertEqual(rooms.all.count, 1)
        nothingStarted()
        invite.openRoom()
        XCTAssertEqual(rooms.here, id)
        invite.open(room: "oc-0000000000000000")
        XCTAssertFalse(invite.isOpen, "A room that isn't there")
    }

    func testReturnMailsInTheEmailFieldAndOpensTheRoomElsewhere() async throws {
        invite.open()
        XCTAssertTrue(invite.key(15, command: false, typing: false), "R")
        XCTAssertTrue(invite.key(49, command: false, typing: false), "Space")
        XCTAssertFalse(invite.key(15, command: false, typing: true), "Typing goes to the field")
        XCTAssertFalse(invite.key(48, command: false, typing: false), "Tab")
        XCTAssertFalse(invite.key(15, command: true, typing: false), "The menus")
        nothingStarted()
        invite.address = "sam@example.com"
        XCTAssertTrue(invite.key(36, command: false, typing: true))
        try await wait("sent") { invite.sent }
        XCTAssertEqual(posts.count, 1)
        // Return in the emptied line goes nowhere.
        _ = invite.key(36, command: false, typing: true)
        nothingStarted()
        XCTAssertTrue(invite.isOpen)
        XCTAssertTrue(invite.key(53, command: false, typing: false))
        XCTAssertFalse(invite.isOpen)
        nothingStarted()
        // In the name's field, an address that waits below is not mailed by it.
        invite.open()
        invite.address = "kim@example.com"
        invite.elsewhere = true
        _ = invite.key(36, command: false, typing: true)
        XCTAssertNotNil(rooms.here)
        XCTAssertEqual(posts.count, 1)
    }

    // MARK: The ways out of a room

    private func inRoom(_ name: String = "Weekly show") throws -> String {
        rooms.reload()
        let id = try rooms.create(name)
        XCTAssertTrue(model.openRoom(id))
        asked = []
        return id
    }

    func testLeaveAsksOnceAndStayKeepsYouIn() throws {
        let id = try inRoom()
        answer = 2
        model.askLeave()
        XCTAssertEqual(rooms.here, id)
        XCTAssertEqual(asked.map(\.title), ["Leave Weekly show?"])
        XCTAssertEqual(asked.first?.answers, ["Leave, keep it active", "Leave and close it", "Stay"])
        XCTAssertFalse(asked[0].text.contains("recording is stopped"))
        answer = 0
        model.askLeave()
        XCTAssertNil(rooms.here)
        XCTAssertEqual(rooms.find(id)?.room.state, .active)
        XCTAssertEqual(model.room, .record, "Back in the Studio, alone")
        XCTAssertEqual(asked.count, 2)
    }

    func testLeaveAndCloseIt() throws {
        let id = try inRoom()
        answer = 1
        model.askLeave()
        XCTAssertNil(rooms.here)
        XCTAssertEqual(rooms.find(id)?.room.state, .closed)
        XCTAssertEqual(model.room, .record)
        XCTAssertEqual(asked.count, 1, "One question, never two")
    }

    func testCloseRoomSaysWhatItDoes() throws {
        let id = try inRoom()
        yes = false
        model.askClose(try XCTUnwrap(rooms.now))
        XCTAssertEqual(rooms.here, id)
        XCTAssertTrue(asked[0].text.hasPrefix("Its link stops, nobody can come in, and everything recorded stays"))
        yes = true
        model.askClose(try XCTUnwrap(rooms.now))
        XCTAssertNil(rooms.here)
        XCTAssertEqual(rooms.find(id)?.room.state, .closed)
        XCTAssertEqual(model.room, .record)
        XCTAssertEqual(asked.count, 2)
    }

    func testGoingToAnotherPageOrRoomAsksTheSame() throws {
        let id = try inRoom(), other = try rooms.create("Dana Levi")
        answer = 2
        model.go(.cutting)
        XCTAssertEqual(rooms.here, id)
        XCTAssertEqual(model.room, .podcast)
        XCTAssertEqual(asked.map(\.title), ["Leave Weekly show?"])
        answer = 0
        XCTAssertTrue(model.openRoom(other))
        XCTAssertEqual(rooms.here, other)
        XCTAssertEqual(rooms.find(id)?.room.state, .active)
        answer = 1
        model.go(.cutting)
        XCTAssertNil(rooms.here)
        XCTAssertEqual(model.room, .cutting)
        XCTAssertEqual(rooms.find(other)?.room.state, .closed)
        XCTAssertEqual(asked.count, 3)
    }

    func testLeavingWithATakeStopsAndSavesItFirst() async throws {
        let id = try inRoom()
        model.record()
        XCTAssertTrue(model.isTaking)
        let movie = try XCTUnwrap(engine.currentFiles?.movie)
        // Keep Recording: you go out, and the room and the recording go on.
        model.askLeave()
        XCTAssertEqual(asked.last?.answers, ["Keep Recording", "Stop and Save, Then Leave", "Stay"])
        XCTAssertTrue(model.isTaking)
        XCTAssertEqual(rooms.here, id)
        XCTAssertEqual(model.looking, model.outside)
        model.backToTake()
        asked = []
        answer = 1
        model.askLeave()
        try await wait("left") { self.rooms.here == nil && !self.model.hasTake }
        XCTAssertEqual(rooms.find(id)?.room.state, .active)
        XCTAssertNotNil(Take.load(for: movie), "The take is there")
        XCTAssertEqual(asked.count, 1)
    }

    // MARK: Pictures, when START_SHOTS names a folder

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["START_SHOTS"] else { throw XCTSkip("no START_SHOTS") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let large = CGSize(width: 1100, height: 760), small = Fit.smallest
        model.pretend((DeviceInfo(id: "camera", name: "Desk Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Desk Mic")))
        func shot(_ name: String, _ size: CGSize) async throws { try await StartShots.save(StartShots.window(model, size), size, name, out) }
        invite.open()
        try await shot("card-new", large)
        try await shot("card-new-small", small)
        invite.cancel()

        rooms.reload()
        let weekly = try rooms.create("Weekly show")
        _ = try rooms.create("A very long name for a room with two guests and more")
        let old = try rooms.create("Dana Levi")
        rooms.close(old)
        me = ""
        UserDefaults.standard.removeObject(forKey: "call.replies")
        invite.open()
        invite.address = "sam@example.com, kim@"
        invite.email()
        try await shot("card-rooms-and-email", large)
        try await shot("card-rooms-and-email-small", small)
        invite.cancel()
        me = "me@example.com"
        invite.open(room: weekly)
        try await shot("card-invite-by-email", large)
        invite.cancel()
        for n in 1...3 { try rooms.create("Show \(n)") }
        invite.open()
        try await shot("card-full", large)
        try await shot("card-full-small", small)
        invite.cancel()
        model.call.hasSecret = { false }
        model.call.place = { CallPlace(server: "", key: "") }
        invite.open()
        try await shot("card-missing", large)
        invite.cancel()

        // Settings, Calls.
        model.call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        UserDefaults.standard.set("me@example.com", forKey: "call.replies")
        try await StartShots.save(CallSettingsView(model: model, hasSecret: { true }).settingsPanel().padding(20).background(Color(red: 0.05, green: 0.2, blue: 0.35)), nil, "settings-calls", out)

        // The question on the way out, as macOS draws it, without showing it.
        // The one while a recording runs is in TakeEndingTests.
        for name in ["leave"] {
            let text = "Keep it active and its link goes on working. Close it and the link stops, nobody can come in, and everything recorded stays."
            let alert = AppModel.question("Leave Weekly show?", text, ["Leave, keep it active", "Leave and close it", "Stay"])
            // Light, as the picture has no background of its own.
            alert.window.appearance = NSAppearance(named: .aqua)
            alert.layout()
            let view = try XCTUnwrap(alert.window.contentView)
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
    }
}
