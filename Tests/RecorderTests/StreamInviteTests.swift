import AppKit
import SwiftUI
import XCTest
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder

/// The card before a stream, with a made-up camera, monitors and call server. Nothing is on the screen, nothing goes out,
/// and neither the clipboard nor the mail app is touched.
@MainActor
final class StreamInviteTests: XCTestCase {
    private enum Answer { case says(Int, String), fails(URLError.Code) }
    private var posts: [URLRequest] = [], answers: [Answer] = [], holds = false, held: CheckedContinuation<Void, Never>?
    private var dir: URL!, model: AppModel!, engine: PretendEngine!, page: CallPage!
    private var was: [(String, Any?)] = []
    private var copied: [String] = [], mails: [URL] = [], shares: [CGDirectDisplayID] = []
    private let keys = ["recordingsFolder", "project", "projectBeforeRoom", "frame", "screenFill", AfterStop.key, "afterTake", StudioSettings.fullKey, "presentMonitors", "presentWay", "presentView", "faceShape"]
    private var invite: StreamInvite { model.invite }
    private var present: PresentModel { model.present }
    private let one = Monitor(id: 91, name: "Built-in Retina Display", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Studio Display", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1600), room: CGRect(x: 1920, y: 0, width: 2560, height: 1575))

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
        (copied, mails, shares) = ([], [], [])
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
        model.rooms.replies = { "" }
        model.rooms.copyText = { [unowned self] in copied.append($0) }
        model.rooms.openMail = { [unowned self] in mails.append($0); return true }

        monitors([one, two])
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] id in
            await Task.yield()
            shares.append(id)
            model.scene.screen.onChange?([one, two].first { $0.id == id }!.frame.size, nil)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            shares.append(id)
            capture.onChange?([one, two].first { $0.id == id }!.frame.size, nil)
        }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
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
        present.menu.present = nil
        SnippetModel.shared.pose(.idle)
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        for key in ["presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay"] { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine, page) = (nil, nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<600 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what) \(model.problem ?? "")")
    }

    private func nothingStarted(_ line: UInt = #line) {
        XCTAssertEqual(engine.started, 0, line: line)
        XCTAssertNil(model.rooms.here, line: line)
        XCTAssertFalse(model.call.isOn, line: line)
        XCTAssertEqual(present.phase, .off, line: line)
        XCTAssertEqual(model.room, .home, line: line)
    }

    func testTheCardStartsNothingAndCancelLeavesItAsItWas() {
        invite.open()
        XCTAssertTrue(invite.isOpen)
        XCTAssertTrue(invite.link?.hasPrefix("https://guests.example.com") == true, invite.link ?? "no link")
        XCTAssertTrue(invite.link?.hasSuffix("#stream") == true, invite.link ?? "no link")
        nothingStarted()
        XCTAssertTrue(copied.isEmpty && mails.isEmpty)
        XCTAssertTrue(invite.canStart)
        invite.cancel()
        XCTAssertFalse(invite.isOpen)
        nothingStarted()
        XCTAssertNil(model.problem)
        XCTAssertFalse(present.choosing)
    }

    func testStartStreamingIsTheStreamsStartAndCopiesTheLink() async throws {
        invite.open()
        let link = try XCTUnwrap(invite.link)
        present.ticked = [one.id]
        invite.start()
        XCTAssertFalse(invite.isOpen)
        try await wait("presenting") { present.isOn }
        XCTAssertTrue(model.isTaking)
        XCTAssertNotNil(model.rooms.here)
        XCTAssertEqual(copied, [link], "Neither copied nor mailed, so it is copied then")
        XCTAssertEqual(present.door, .copied)
        XCTAssertEqual(shares, [one.id])
    }

    func testAfterCopyLinkStartingLeavesTheClipboardAlone() async throws {
        invite.open()
        invite.copy()
        XCTAssertTrue(invite.copied && invite.taken)
        XCTAssertEqual(copied.count, 1)
        invite.start()
        try await wait("presenting") { present.isOn }
        XCTAssertEqual(copied.count, 1)
        XCTAssertNil(present.door, "Nothing was copied, so it doesn't say so")
    }

    func testAfterEmailStartingLeavesTheClipboardAlone() async throws {
        invite.open()
        invite.address = "Sam@example.com, kim@example.com  lee@example.com,sam@example.com"
        answers = [.says(200, #"{"sent":3}"#)]
        try await email()
        XCTAssertEqual(try to(posts[0]), ["sam@example.com", "kim@example.com", "lee@example.com"])
        XCTAssertTrue(mails.isEmpty, "Your site sent it")
        XCTAssertTrue(invite.sent && invite.taken)
        XCTAssertEqual(invite.address, "", "Another person can be typed")
        XCTAssertEqual(invite.mailButton, "Sent")
        XCTAssertNil(invite.said)
        invite.start()
        try await wait("presenting") { present.isOn }
        XCTAssertTrue(copied.isEmpty)
        XCTAssertNil(present.door)
    }

    func testABadAddressIsSaidAndNothingIsMailed() {
        invite.open()
        invite.address = "sam@example.com, kim@"
        invite.email()
        XCTAssertTrue(mails.isEmpty)
        XCTAssertEqual(invite.said, "\"kim@\" isn't an email address.")
        XCTAssertFalse(invite.taken)
        invite.address = "sam@example.com"
        XCTAssertNil(invite.said, "Gone when you type")
        invite.address = "  , "
        invite.email()
        XCTAssertTrue(mails.isEmpty)
    }

    /// Clicks Email it and waits for the answer.
    private func email() async throws {
        invite.email()
        try await wait("answered") { !invite.sending }
    }

    private func to(_ request: URLRequest) throws -> [String]? {
        (try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])?["to"] as? [String]
    }

    func testWhileItIsSentTheButtonSaysSoAndNothingElseStarts() async throws {
        holds = true
        invite.open()
        invite.address = "sam@example.com"
        invite.email()
        XCTAssertEqual(invite.mailButton, "Sending…")
        XCTAssertFalse(invite.canStart)
        invite.email()
        _ = invite.key(36, command: false, typing: true)
        try await wait("asked") { held != nil }
        XCTAssertEqual(posts.count, 1, "Once, whatever is pressed")
        XCTAssertFalse(invite.isOpen && present.phase != .off)
        held?.resume()
        held = nil
        try await wait("answered") { !invite.sending }
        XCTAssertTrue(invite.sent && invite.canStart)
        // Return in the emptied line doesn't go live.
        _ = invite.key(36, command: false, typing: true)
        nothingStarted()
        XCTAssertTrue(invite.isOpen)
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
            XCTAssertTrue(invite.mailed && invite.taken)
            invite.address = ""
        }
    }

    func testAfterATimeoutTheMailAppTakesASecondClick() async throws {
        answers = [.fails(.timedOut)]
        invite.open()
        invite.address = "sam@example.com"
        try await email()
        XCTAssertTrue(mails.isEmpty, "Never by itself: it may have gone")
        XCTAssertEqual(invite.said, "It may have been sent. Open mail sends it yourself.")
        XCTAssertEqual(invite.mailButton, "Open mail")
        XCTAssertEqual(invite.address, "sam@example.com")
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
        XCTAssertTrue(mails.isEmpty && invite.taken)
    }

    func testMoreThanTenAndALateAnswer() async throws {
        invite.open()
        invite.address = (1...11).map { "p\($0)@example.com" }.joined(separator: " ")
        invite.email()
        XCTAssertEqual(invite.said, "Ten addresses at a time.")
        XCTAssertTrue(posts.isEmpty && mails.isEmpty)
        // Cancel while it is on its way: no mail app opens for it afterwards.
        holds = true
        answers = [.says(503, #"{"problem":"setup"}"#)]
        invite.address = "sam@example.com"
        invite.email()
        try await wait("asked") { held != nil }
        invite.cancel()
        held?.resume()
        held = nil
        try await Task.sleep(for: .milliseconds(100))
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
        XCTAssertFalse(invite.taken)
    }

    func testMissingSetupIsSaidAndThereIsNoLink() {
        model.call.hasSecret = { false }
        model.call.place = { CallPlace(server: "", key: "") }
        invite.open()
        XCTAssertTrue(invite.isOpen)
        XCTAssertNotNil(invite.missing)
        XCTAssertNil(invite.link)
        XCTAssertFalse(invite.canStart)
        invite.start()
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
        XCTAssertFalse(invite.canStart)
        XCTAssertNil(model.problem, "Said in the card, not behind it")
        SnippetModel.shared.pose(.idle)
        invite.refresh()
        XCTAssertNil(invite.blocked)
        XCTAssertTrue(invite.canStart)
    }

    func testMacOSPermissionIsSaidBeforeStarting() {
        present.isAllowed = { false }
        invite.open()
        XCTAssertTrue(invite.needsScreen)
        XCTAssertFalse(invite.canStart)
        invite.start()
        XCTAssertTrue(invite.isOpen)
        nothingStarted()
    }

    func testTheMonitorsAreTickedAsLastTime() {
        UserDefaults.standard.set([Int(two.id)], forKey: "presentMonitors")
        invite.open()
        XCTAssertEqual(present.choices, [one, two])
        XCTAssertEqual(present.ticked, [two.id])
        present.tick(two)
        XCTAssertFalse(invite.canStart, "None ticked")
    }

    func testAWholeMonitorAddedOnHomeIsTicked() {
        UserDefaults.standard.set([Int(one.id)], forKey: "presentMonitors")
        invite.shared = { [two] in two.id }
        invite.open()
        XCTAssertEqual(present.ticked, [two.id])
        invite.cancel()
        // One that isn't there: the last ticks.
        invite.shared = { 7 }
        invite.open()
        XCTAssertEqual(present.ticked, [one.id])
    }

    func testOneMonitorNeedsNoTick() async throws {
        monitors([one])
        invite.open()
        XCTAssertEqual(invite.chosen, [one])
        XCTAssertTrue(invite.canStart)
        invite.start()
        try await wait("presenting") { present.isOn }
        XCTAssertEqual(shares, [one.id])
    }

    func testAMonitorUnpluggedWhileTheCardIsOpen() {
        invite.open()
        present.ticked = [two.id]
        monitors([one])
        present.screensChanged()
        XCTAssertEqual(invite.chosen, [one])
    }

    private func monitors(_ all: [Monitor]) { present.there = { all } }

    func testReturnStartsAndEscCancelsAndNoKeyGoesToRecording() async throws {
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
        XCTAssertEqual(posts.count, 1, "Return in the field mails, and doesn't go live")
        XCTAssertTrue(invite.isOpen)
        XCTAssertTrue(invite.key(53, command: false, typing: false))
        XCTAssertFalse(invite.isOpen)
        nothingStarted()
    }

    func testReturnStarts() async throws {
        invite.open()
        XCTAssertTrue(invite.key(36, command: false, typing: false))
        XCTAssertFalse(invite.isOpen)
        try await wait("presenting") { present.isOn }
    }

    // MARK: Pictures, when START_SHOTS names a folder

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["START_SHOTS"] else { throw XCTSkip("no START_SHOTS") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let large = CGSize(width: 1100, height: 720), small = Fit.smallest
        model.pretend((DeviceInfo(id: "camera", name: "Desk Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Desk Mic")))
        func shot(_ name: String, _ size: CGSize) async throws { try await StartShots.save(StartShots.window(model, size), size, name, out) }
        monitors([one])
        invite.open()
        try await shot("invite-one", large)
        invite.cancel()
        monitors([one, two])
        UserDefaults.standard.set([Int(one.id), Int(two.id)], forKey: "presentMonitors")
        invite.open()
        invite.address = "sam@example.com, kim@"
        invite.email()
        try await shot("invite-two", large)
        try await shot("invite-two-small", small)
        invite.cancel()
        model.call.hasSecret = { false }
        model.call.place = { CallPlace(server: "", key: "") }
        invite.open()
        try await shot("invite-missing", large)
    }
}
