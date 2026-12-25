import Foundation
import WebKit
import XCTest
@testable import Call
@testable import Document
@testable import Recorder

/// Tries to break guest calls. Everything is made up: a home of its own, a made-up call server and key, and a page that never joins anything.
/// What would go out through `URLSession.shared` is stopped by `Net`, so nothing leaves this Mac. No Keychain, camera, mic, sound or window.
///
/// A test whose name starts with `testGap` shows something small that is still wrong. Its checks say what should happen, inside `XCTExpectFailure`:
/// once the app is fixed it fails with "expected failure but none recorded", and the wrapper can go.
@MainActor final class CallSafetyTests: XCTestCase {
    /// Stops and counts every request of `URLSession.shared`, which is what the app's own hooks use.
    private final class Net: URLProtocol, @unchecked Sendable {
        private static let lock = NSLock()
        nonisolated(unsafe) private static var list: [String] = []
        static var asked: [String] { lock.withLock { list } }
        static func clear() { lock.withLock { list = [] } }
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.lock.withLock { Self.list.append(request.url?.absoluteString ?? "") }
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }
        override func stopLoading() {}
    }

    private final class Seen {
        var asked: [URLRequest] = [], pages: [CallPage] = [], secretReads = 0, problems: [String] = []
        var paths: [String] { asked.map { $0.url?.lastPathComponent ?? "" } }
    }

    private static let secret = "MADEUPSECRET-zebra-4417-not-a-real-key", server = "wss://calls.example.com"
    private var home: URL!, root: URL!, suite = "", settings: UserDefaults!, store: AddOnStore!
    private var wasStore: AddOnStore!, wasRoot: URL!, wasOn: (() -> Bool)!, saved: [String: Any?] = [:]
    private let keys = ["project", "projectBeforeRoom", "recordingsFolder"]

    override func setUp() async throws {
        // Never the settings of the app that is installed.
        XCTAssertFalse((Bundle.main.bundleIdentifier ?? "").hasPrefix("local.recorder"))
        home = FileManager.default.temporaryDirectory.appendingPathComponent("call-safety-" + UUID().uuidString).resolvingSymlinksInPath()
        root = home.appendingPathComponent("Recordings/Recorder")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for key in keys { saved[key] = UserDefaults.standard.object(forKey: key); UserDefaults.standard.removeObject(forKey: key) }
        // A file in the made-up home, so nothing is left in Library/Preferences.
        suite = home.appendingPathComponent("settings").path
        settings = UserDefaults(suiteName: suite)
        (wasStore, wasRoot, wasOn) = (AddOnStore.shared, AddOns.root, AddOnStore.callIsOn)
        AddOns.root = home.appendingPathComponent("add-ons")
        store = AddOnStore(fetch: { _, _, _ in XCTFail("nothing is downloaded") }, settings: settings)
        AddOnStore.shared = store
        AddOnStore.callIsOn = { false }
        URLProtocol.registerClass(Net.self)
        Net.clear()
    }

    override func tearDown() async throws {
        URLProtocol.unregisterClass(Net.self)
        (AddOnStore.shared, AddOns.root, AddOnStore.callIsOn) = (wasStore, wasRoot, wasOn)
        for key in keys { UserDefaults.standard.set(saved[key] ?? nil, forKey: key) }
        settings.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: home)
    }

    // MARK: Made-up things

    private func turn(_ on: Bool) { settings.set(on, forKey: AddOnStore.callsKey) }

    /// `html`: what the page is. The app's messages to it end up in `window.told`.
    private func page(_ html: String = "<!doctype html><script>window.told=[];window.opencam={receive:m=>window.told.push(m),now:()=>performance.now()}</script>") throws -> CallPage {
        let folder = home.appendingPathComponent("page-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(html.utf8).write(to: folder.appendingPathComponent("index.html"))
        return try XCTUnwrap(CallPage(files: folder))
    }

    /// `network`: the app's own way of asking is left in place, and `Net` stops it. Otherwise what is asked is only kept.
    private func made(network: Bool = false) -> (RoomsModel, CallModel, Seen) {
        let call = CallModel(), seen = Seen(), rooms = RoomsModel(call: call, library: TakeLibrary(root: root))
        call.place = { CallPlace(server: Self.server, key: "made-up-key") }
        // Never the Keychain.
        call.secret = { seen.secretReads += 1; return Self.secret }
        call.hasSecret = { seen.secretReads += 1; return true }
        call.makePage = { [weak self] _ in
            guard let page = try? self?.page() else { return nil }
            seen.pages.append(page)
            return page
        }
        call.dropAfter = 0.2
        call.onProblem = { seen.problems.append($0) }
        rooms.onProblem = { seen.problems.append($0) }
        rooms.openMail = { _ in true }
        if !network {
            call.ask = { request in await MainActor.run { seen.asked.append(request) } }
            rooms.read = { request in await MainActor.run { seen.asked.append(request) }; return nil }
        }
        AddOnStore.callIsOn = { call.isOn }
        return (rooms, call, seen)
    }

    private func soon(_ what: () -> Bool) async throws { for _ in 0..<150 where !what() { try await Task.sleep(for: .milliseconds(20)) } }
    private func rest(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    private func knock(_ one: CallRoom.Invite, visit: String = "v1") -> CallKnock {
        CallKnock(id: one.guest, name: "Sam", proof: GuestEmail.proof(one.email, guest: one.guest), visit: visit)
    }

    /// Into a room whose call has joined.
    private func joined(_ rooms: RoomsModel, _ seen: Seen, _ id: String) -> CallPage {
        rooms.enter(id)
        let page = seen.pages.last!
        page.onMessage?(.ready(version: ToApp.version))
        page.onMessage?(.state(.init(room: .connected)))
        return page
    }

    /// Every file and link under a folder, with what is in it.
    private func tree(_ folder: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        for case let name as String in FileManager.default.enumerator(atPath: folder.path) ?? .init() {
            let url = folder.appendingPathComponent(name)
            if (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType != .typeDirectory { out[name] = (try? Data(contentsOf: url)) ?? Data("link".utf8) }
        }
        return out
    }

    private func piece(_ guest: String, _ take: String = "REC_1", part: Int = 0, segment: Int = 0, seq: Int = 0, final: Bool = false, data: Data = Data("x".utf8)) -> Piece {
        Piece(kind: .full, guest: guest, take: take, part: part, segment: segment, seq: seq, final: final, data: data)
    }

    // MARK: 1. Remove can be stalled

    /// Two guests, one is removed, and their page goes on saying it has something left.
    func testARemovedGuestWhoSaysTheyStillHaveSomethingIsTakenOut() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana")
        let sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
        let page = joined(rooms, seen, id), all = CallState(room: .connected, guests: [.init(id: sam.guest, name: "Sam"), .init(id: lee.guest, name: "Lee")])
        for one in [sam, lee] { call.admit(one.guest) }
        call.dropStalled = 1
        page.onMessage?(.state(all))
        page.onMessage?(.upload(guest: sam.guest, chunks: 1, bytes: 1, sent: 0))
        call.remove(sam.guest)
        // Fifteen times as long as the wait, with the same answer all the time and not one piece.
        for _ in 0..<15 {
            page.onMessage?(.upload(guest: sam.guest, chunks: 1, bytes: 1, sent: 0))
            page.onMessage?(.state(all))
            try await rest(0.2)
        }
        XCTAssertEqual(call.here[sam.guest] ?? 0, 0, "they sent nothing")
        XCTAssertEqual(call.guests.map(\.id), [lee.guest], "OpenCam shows them as gone")
        XCTAssertTrue(call.state.guests.contains { $0.id == sam.guest }, "and they are in the room")
        XCTAssertTrue(seen.paths.contains("RemoveParticipant"), "asked: \(seen.paths)")
        // The control: the same guest, saying nothing is left.
        page.onMessage?(.upload(guest: sam.guest, chunks: 0, bytes: 0, sent: 1))
        try await soon { seen.paths.contains("RemoveParticipant") }
        XCTAssertEqual(seen.paths.filter { $0 == "UpdateParticipant" }.count, 3, "two let in, one cut off")
        rooms.leave(); call.leave(); await call.settled()
    }

    /// The same answer keeps a call from ending. `patience` is 20 seconds, so this waits longer than that.
    func testAGuestWhoSaysTheyStillHaveSomethingCantKeepTheCallEnding() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        let page = joined(rooms, seen, id), all = CallState(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])
        call.admit(sam.guest)
        call.dropStalled = 5
        page.onMessage?(.state(all))
        page.onMessage?(.upload(guest: sam.guest, chunks: 1, bytes: 1, sent: 0))
        rooms.leave()
        for _ in 0..<23 {
            page.onMessage?(.upload(guest: sam.guest, chunks: 1, bytes: 1, sent: 0))
            page.onMessage?(.state(all))
            try await rest(1)
        }
        store.remove(.calls)
        XCTAssertFalse(store.isHere(.calls), "the call is over, so guest calls can be turned off")
        XCTAssertEqual(call.phase, .off)
        XCTAssertTrue(seen.paths.contains("DeleteRoom"), "the room is never closed: \(seen.paths)")
        // The way out there is: leaving for good, as entering another room or quitting does.
        call.leave(); await call.settled()
        XCTAssertEqual(call.phase, .off)
        XCTAssertEqual(seen.paths, ["UpdateParticipant", "DeleteRoom"])
    }

    // MARK: 2. Past the door

    private enum Past: String, CaseIterable { case neverLetIn, inviteEnded, notOnTheList, removedInAnEarlierVisit, cameByTheRoomsLink }

    /// The guest is in `state.guests` at once and was never in `state.waiting`.
    func testAGuestWhoNeverWaitedIsTakenOut() async throws {
        turn(true)
        for (n, past) in Past.allCases.enumerated() {
            let (rooms, call, seen) = made(), id = try rooms.create("Room \(past.rawValue)"), sam = try rooms.add(email: "sam\(n)@example.com", name: "Sam", to: id)
            var who = sam.guest
            switch past {
            case .neverLetIn: break
            case .inviteEnded: rooms.end(sam.guest, in: id)
            case .notOnTheList: who = CallNames.newGuest()
            // Somebody with the room's one link, in the call without a click on Let in.
            case .cameByTheRoomsLink: who = CallNames.newVisitor()
            case .removedInAnEarlierVisit:
                let first = joined(rooms, seen, id)
                first.onMessage?(.state(.init(room: .connected, waiting: [knock(sam)])))
                rooms.letIn(sam.guest, visit: call.state.waiting.first { $0.id == sam.guest }?.visit ?? "")
                first.onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
                call.remove(sam.guest)
                try await soon { seen.paths.contains("RemoveParticipant") }
                XCTAssertTrue(seen.paths.contains("RemoveParticipant"), "taken out the first time")
                rooms.leave(); call.leave(); await call.settled()
            }
            seen.asked = []
            seen.problems = []
            let page = joined(rooms, seen, id)
            page.onMessage?(.state(.init(room: .connected, guests: [.init(id: who, name: "Robin")])))
            // And their recording goes to disk.
            let movie = Package.url("Room \(past.rawValue)", in: root).appendingPathComponent("media/REC_1.mov")
            call.takeStarted("REC_1", movie: movie)
            call.partStarted("REC_1", at: 0)
            page.onMessage?(.piece(piece(who)))
            try await rest(0.6)
            await call.settled()
            let written = GuestStore.root(for: movie).appendingPathComponent("REC_1/\(who)/full/0/0/0.part")
            print("PAST THE DOOR \(past.rawValue): in guests \(call.guests.map(\.id) == [who]), shown on the card \(call.shown == who), asked about \(rooms.waiting.map(\.id)), "
                + "asked the server \(seen.paths), said \(seen.problems), log \(rooms.find(id)?.room.events?.map(\.kind) ?? []), piece on disk \(FileManager.default.fileExists(atPath: written.path))")
            XCTAssertEqual(call.guests.map(\.id), [], past.rawValue)
            XCTAssertTrue(seen.paths.contains("RemoveParticipant"), past.rawValue)
            XCTAssertFalse(FileManager.default.fileExists(atPath: written.path), past.rawValue)
            rooms.leave(); call.leave(); await call.settled()
        }
    }

    /// The controls: somebody taken out in this visit goes again, and a wrong email or an ended link that does wait is sent away.
    func testTheDoorWorksForWhoeverWaitsAndForWhoeverWasRemovedInThisVisit() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
        let page = joined(rooms, seen, id)
        // What the server is asked to do with people in the room. The rest is their permissions.
        var out: [String] { seen.paths.filter { $0 == "RemoveParticipant" } }
        call.admit(sam.guest)
        page.onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
        call.remove(sam.guest)
        try await soon { out.count == 1 }
        page.onMessage?(.state(.init(room: .connected)))
        page.onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
        try await soon { out.count >= 2 }
        XCTAssertGreaterThanOrEqual(out.count, 2)
        let lee3 = { seen.asked.contains { $0.url?.lastPathComponent == "RemoveParticipant" && String(decoding: $0.httpBody ?? Data(), as: UTF8.self).contains(lee.guest) } }
        XCTAssertFalse(lee3(), "the control")
        rooms.end(lee.guest, in: id)
        page.onMessage?(.state(.init(room: .connected, waiting: [knock(lee)])))
        XCTAssertTrue(rooms.waiting.isEmpty)
        try await soon { lee3() }
        XCTAssertTrue(lee3(), "an ended link is sent away")
        rooms.letIn(lee.guest, visit: call.state.waiting.first { $0.id == lee.guest }?.visit ?? "")
        try await rest(0.3)
        // What each change of permissions says, by guest.
        let said = seen.asked.filter { $0.url?.lastPathComponent == "UpdateParticipant" }.compactMap { try? JSONSerialization.jsonObject(with: $0.httpBody ?? Data()) as? [String: Any] }
        for one in said { print("PERMISSIONS", one["identity"] as? String == lee.guest ? "lee" : "sam", one["permission"] ?? "none") }
        let lees = said.filter { $0["identity"] as? String == lee.guest }
        XCTAssertFalse(lees.contains { ($0["permission"] as? [String: Any])?["canSubscribe"] as? Bool != false }, "an ended link is never let in")
        rooms.leave(); call.leave(); await call.settled()
    }

    // MARK: A. Defaults

    func testCallsAreOffOnANewMacAndOnForWhoeverHadOpenCam() throws {
        for used in [false, true] {
            for setUp in [false, true] {
                settings.removePersistentDomain(forName: suite)
                let mac = home.appendingPathComponent("mac-\(used)-\(setUp)"), signs = FirstOpen.signs(home: mac, app: "made.up")
                try FileManager.default.createDirectory(at: used ? mac.appendingPathComponent("Recordings/Recorder") : mac, withIntermediateDirectories: true)
                if setUp { settings.set(Self.server, forKey: "call.server"); settings.set("made-up-key", forKey: "call.key") }
                XCTAssertEqual(FirstOpen.decide(settings, signs), !used)
                XCTAssertEqual(store.isHere(.calls), used, "used \(used), set up \(setUp)")
                // Opened again: the same answer, though the folders are there now.
                try FileManager.default.createDirectory(at: mac.appendingPathComponent("Library/Application Support/Free the Cam"), withIntermediateDirectories: true)
                FirstOpen.decide(settings, signs)
                XCTAssertEqual(AddOnStore(settings: settings).isHere(.calls), used)
            }
        }
    }

    // MARK: B. Off

    /// Rooms saved from before with people invited, one of them closed, and calls off. Everything the Studio can do is done.
    /// Then the same with calls on, so it is known that this would have seen it.
    func testWithCallsOffNothingIsMadeLoadedReadOrSent() async throws {
        for on in [false, true] {
            turn(true)
            let (before, first, _) = made(), a = try before.create("A \(on)"), b = try before.create("B \(on)"), c = try before.create("C \(on)")
            let sam = try before.add(email: "sam@example.com", name: "Sam", to: a)
            _ = try before.add(email: "lee@example.com", name: "Lee", to: b)
            _ = try before.add(email: "kim@example.com", name: "Kim", to: c)
            first.ask = { _ in }
            before.close(c)
            try await rest(0.7)
            turn(on)
            Net.clear()
            // Opened again.
            let (rooms, call, seen) = made(network: true)
            rooms.reload()
            XCTAssertEqual(rooms.all.filter { [a, b, c].contains($0.id) }.count, 3)
            rooms.watch(true)
            try await rest(0.3)
            await rooms.look()
            let link = rooms.link(sam.guest, in: a)
            rooms.mail(sam.guest, in: a)
            rooms.enter(a)
            for page in seen.pages { page.onMessage?(.ready(version: ToApp.version)) }
            call.admit(sam.guest); call.drop(sam.guest); call.remove(sam.guest)
            call.devicesChanged(); call.hush(); call.react("👍"); call.share(CGSize(width: 100, height: 100), crop: nil)
            XCTAssertEqual(call.say("hello", to: nil), false)
            call.takeStarted("REC_1", movie: root.appendingPathComponent("REC_1.mov"))
            call.partStarted("REC_1", at: 0)
            call.takeFinished("REC_1", length: 1, thrown: true)
            rooms.letIn(sam.guest, visit: call.state.waiting.first { $0.id == sam.guest }?.visit ?? ""); rooms.deny(sam.guest)
            rooms.close(b)
            rooms.leave()
            call.closeForGood(b)
            rooms.delete(a)
            call.leave()
            await call.settled()
            try await rest(1)
            rooms.watch(false)
            if on {
                XCTAssertNotNil(link)
                XCTAssertEqual(seen.pages.count, 1)
                XCTAssertGreaterThan(seen.secretReads, 0)
                for path in ["ListRooms", "UpdateParticipant", "DeleteRoom"] { XCTAssertTrue(Net.asked.contains { $0.hasSuffix(path) }, "the control should see \(path): \(Net.asked)") }
            } else {
                XCTAssertNil(link)
                XCTAssertEqual(seen.pages.count, 0)
                XCTAssertEqual(seen.secretReads, 0)
                XCTAssertEqual(Net.asked, [])
                XCTAssertFalse(call.isOn)
            }
        }
    }

    // MARK: C. Turning it off

    func testItCantBeTurnedOffDuringACallNorWhileARecordingComesIn() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), page = joined(rooms, seen, id)
        store.remove(.calls)
        XCTAssertTrue(store.isHere(.calls))
        XCTAssertNotNil(store.problems[.calls])
        call.admit(sam.guest)
        page.onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
        page.onMessage?(.upload(guest: sam.guest, chunks: 1, bytes: 9, sent: 0))
        rooms.leave()
        XCTAssertEqual(call.phase, .ending)
        store.remove(.calls)
        XCTAssertTrue(store.isHere(.calls), "the rest is still coming in")
        page.onMessage?(.upload(guest: sam.guest, chunks: 0, bytes: 0, sent: 1))
        page.onMessage?(.state(.init(room: .connected)))
        XCTAssertEqual(call.phase, .off)
        await call.settled()
        store.remove(.calls)
        XCTAssertFalse(store.isHere(.calls))
        // After it, nothing starts.
        rooms.enter(id)
        XCTAssertFalse(call.isOn)
        XCTAssertEqual(seen.pages.count, 1)
        rooms.leave()
    }

    /// The call is over for the switch before the page is closed and the server was told.
    func testGapItCanBeTurnedOffWhileThePageIsOpenAndARequestIsStillToGo() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), page = joined(rooms, seen, id)
        rooms.leave()
        XCTAssertEqual(call.phase, .off)
        store.remove(.calls)
        let off = !store.isHere(.calls), web = page.view.subviews.first as? WKWebView, open = web?.uiDelegate != nil
        XCTAssertEqual(seen.paths, [])
        await call.settled()
        XCTExpectFailure("Gap, small: off is allowed for about a second too early") {
            XCTAssertFalse(off && open, "off, with the call's page still open")
            XCTAssertFalse(off && !seen.paths.isEmpty, "off, and then asked \(seen.paths)")
        }
    }

    /// Turned off while the lobby is asking who is at the doors.
    func testGapTheLobbyFinishesItsRoundAfterItIsTurnedOff() async throws {
        turn(true)
        let (rooms, _, seen) = made(), id = try rooms.create("Dana")
        _ = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        var after: [String] = []
        rooms.read = { [store] request in
            await MainActor.run {
                if store?.isHere(.calls) == false { after.append(request.url?.lastPathComponent ?? "") }
                store?.remove(.calls)
            }
            return Data(#"{"rooms":[{"name":"\#(id)"}]}"#.utf8)
        }
        await rooms.look()
        XCTAssertFalse(store.isHere(.calls))
        XCTExpectFailure("Gap, small: the round goes on") { XCTAssertEqual(after, []) }
        after = []
        await rooms.look()
        XCTAssertEqual(after, [], "the next round doesn't start")
        XCTAssertEqual(seen.pages.count, 0)
    }

    // MARK: D. What comes in

    private static let badNames = ["../x", "guest-../../x", "/etc/x", "~/x", "guest-~", "guest-a/b", "guest-a\u{0}b", "..", ".", "", "guest-", "GUEST-a", "guest-" + String(repeating: "a", count: 41),
                                   "guest-é", "guest-a.b", "guest-a b", "guest-a\nb", "host", "guest-a%2f..", "guest-a\\..\\b"]
    private static let badTakes = ["../REC_1", "/etc/REC_1", "~/REC_1", "~", "REC_1/..", "REC_1\u{0}", "..", ".", "", String(repeating: "R", count: 121), "REC 1", "RÉC", "REC_1\n", "a/b"]

    private func wire(_ guest: String, _ take: String, _ change: [String: Any] = [:]) -> [String: Any] {
        ["type": "full", "guest": guest, "take": take, "part": 0, "segment": 0, "seq": 0, "final": false, "mime": "video/mp4", "at": 1, "key": "\(take)/0/0/0", "data": "eA=="].merging(change) { $1 }
    }

    func testBadNamesAndNumbersAreRefusedAtTheBridgeAndAgainOnDisk() async throws {
        XCTAssertNotNil(ToApp.read(wire("guest-a", "REC_1")), "the control")
        for name in Self.badNames { XCTAssertNil(ToApp.read(wire(name, "REC_1")), name.debugDescription) }
        for take in Self.badTakes { XCTAssertNil(ToApp.read(wire("guest-a", take)), take.debugDescription) }
        let numbers: [Any] = [-1, 1.5, 1e300, Double(Int.max), "0", "../1", NSNull(), 10_000_001]
        for key in ["part", "segment", "seq"] { for n in numbers { XCTAssertNil(ToApp.read(wire("guest-a", "REC_1", [key: n, "key": "REC_1/0/0/0"])), "\(key) \(n)") } }
        XCTAssertNil(ToApp.read(wire("guest-a", "REC_1", ["key": "REC_2/0/0/0"])), "a key that says another take")
        XCTAssertNil(ToApp.read(wire("guest-a", "REC_1", ["data": "not base64!"])))
        XCTAssertNil(ToApp.read(wire("guest-a", "REC_1", ["at": Double.infinity])))
        XCTAssertNil(ToApp.read(wire("guest-a", "REC_1", ["mime": "text/html"])))

        let guests = home.appendingPathComponent("made/guests"), disk = GuestStore(root: guests)
        try FileManager.default.createDirectory(at: guests, withIntermediateDirectories: true)
        let before = tree(home)
        var saved: [String] = []
        for name in Self.badNames { if (try? await disk.save(piece(name))) != nil { saved.append(name) } }
        for take in Self.badTakes { if (try? await disk.save(piece("guest-a", take))) != nil { saved.append(take) } }
        for n in [-1, Int.min] {
            if (try? await disk.save(piece("guest-a", part: n))) != nil { saved.append("part \(n)") }
            if (try? await disk.save(piece("guest-a", segment: n))) != nil { saved.append("segment \(n)") }
            if (try? await disk.save(piece("guest-a", seq: n))) != nil { saved.append("seq \(n)") }
        }
        if (try? await disk.save(piece("guest-a", data: Data(count: Piece.most + 1)))) != nil { saved.append("too big") }
        XCTAssertEqual(saved, [])
        XCTAssertEqual(tree(home), before)
    }

    /// The largest names and numbers that pass, as they would come through the call.
    func testTheLargestThatPassStayInTheGuestsFolder() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), page = joined(rooms, seen, id), project = Package.url("Dana", in: root)
        let movie = project.appendingPathComponent("media/REC_1.mov"), long = "guest-" + String(repeating: "z", count: 40), take = String(repeating: "R", count: 119) + "."
        try Data("the host's own".utf8).write(to: movie)
        for name in ["REC_1", take, "...", ".hidden"] { call.takeStarted(name, movie: movie) }
        call.admit(long)
        page.onMessage?(.state(.init(room: .connected, guests: [.init(id: long, name: "Z")])))
        let before = tree(home)
        for name in ["REC_1", take, "...", ".hidden"] {
            let body = wire(long, name, ["part": 100_000, "segment": 10_000, "seq": 10_000_000, "key": "\(name)/100000/10000/10000000"])
            page.onMessage?(try XCTUnwrap(ToApp.read(body), name))
        }
        try await soon { self.tree(self.home).count == before.count + 4 }
        await call.settled()
        let after = tree(home), new = Set(after.keys).subtracting(before.keys)
        XCTAssertEqual(new.count, 4)
        XCTAssertTrue(new.allSatisfy { $0.hasPrefix("Recordings/Recorder/Dana.\(Package.ext)/guests/") }, "\(new)")
        for (name, data) in before { XCTAssertEqual(after[name], data, name) }
        rooms.leave(); call.leave(); await call.settled()
    }

    func testRepeatedAndOutOfOrderPiecesNeverReplaceAnything() async throws {
        let disk = GuestStore(root: home.appendingPathComponent("made/guests")), id = GuestStore.SegmentID(kind: .full, take: "REC_1", guest: "guest-a", part: 0, segment: 0)
        for (n, text) in [(2, "C"), (0, "A"), (0, "changed"), (1, "B"), (2, "changed")] { try await disk.save(piece("guest-a", seq: n, data: Data(text.utf8))) }
        try await disk.save(piece("guest-a", seq: 3, final: true, data: Data()))
        let out = try await disk.join(id)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(out), encoding: .utf8), "ABC")
        // An end that comes later and says less, and pieces after the end.
        try await disk.save(piece("guest-a", seq: 1, final: true, data: Data()))
        try await disk.save(piece("guest-a", seq: 9, data: Data("late".utf8)))
        let again = try await disk.join(id)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(again), encoding: .utf8), "ABC")
    }

    /// Links that are in the project already, as in one somebody else made.
    func testGapLinksInTheProjectAreFollowed() async throws {
        let fm = FileManager.default
        var out: [String] = []
        for (n, place) in ["guests", "guests/REC_1", "guests/REC_1/guest-a", "guests/REC_1/guest-a/full", "guests/REC_1/guest-a/full/0/0"].enumerated() {
            let project = home.appendingPathComponent("linked-\(n)"), away = home.appendingPathComponent("away-\(n)"), link = project.appendingPathComponent(place)
            try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createDirectory(at: away, withIntermediateDirectories: true)
            try fm.createSymbolicLink(at: link, withDestinationURL: away)
            try? await GuestStore(root: project.appendingPathComponent("guests")).save(piece("guest-a"))
            if !tree(away).isEmpty { out.append(place) }
        }
        // A link where a file goes never changes what it leads to.
        let project = home.appendingPathComponent("linked-file"), dir = project.appendingPathComponent("guests/REC_1/guest-a"), mine = home.appendingPathComponent("mine.mov")
        try fm.createDirectory(at: dir.appendingPathComponent("full/0/0"), withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: mine)
        try fm.createSymbolicLink(at: dir.appendingPathComponent("full/0/0/0.part"), withDestinationURL: mine)
        try fm.createSymbolicLink(at: dir.appendingPathComponent("full/0/0/1.part"), withDestinationURL: home.appendingPathComponent("not-there"))
        try fm.createSymbolicLink(at: dir.appendingPathComponent("guest.json"), withDestinationURL: mine)
        let disk = GuestStore(root: project.appendingPathComponent("guests"))
        try? await disk.save(piece("guest-a"))
        try? await disk.save(piece("guest-a", seq: 1))
        XCTAssertEqual(try String(contentsOf: mine, encoding: .utf8), "mine")
        XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent("not-there").path))
        _ = try? await disk.change(take: "REC_1", guest: "guest-a") { $0.name = "Sam" }
        let kept = (try? String(contentsOf: mine, encoding: .utf8)) == "mine"
        print("LINKS followed: \(out), a file behind a guest.json link kept: \(kept)")
        XCTExpectFailure("Gap, small: folders that are links are followed") {
            XCTAssertEqual(out, [])
            XCTAssertTrue(kept, "guest.json was written through a link")
        }
    }

    func testUnknownTakesAreLeftAlone() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), page = joined(rooms, seen, id), before = tree(home)
        page.onMessage?(.piece(piece("guest-a", "REC_nobody_made")))
        page.onMessage?(.guestRecording(.init(guest: "guest-a", take: "REC_nobody_made", part: 0, segment: 0, at: 1, error: 1, mime: "video/mp4", width: 1, height: 1)))
        try await rest(0.3)
        await call.settled()
        XCTAssertEqual(tree(home), before)
        rooms.leave(); call.leave(); await call.settled()
    }

    /// Somebody who only waits. The call server and the page should stop them before this. OpenCam doesn't look again.
    func testAPieceFromSomebodyWhoOnlyWaitsIsNotSaved() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), page = joined(rooms, seen, id)
        let movie = Package.url("Dana", in: root).appendingPathComponent("media/REC_1.mov")
        call.takeStarted("REC_1", movie: movie)
        page.onMessage?(.state(.init(room: .connected, waiting: [knock(sam)])))
        page.onMessage?(.piece(piece(sam.guest)))
        try await rest(0.3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: GuestStore.root(for: movie).path))
        rooms.leave(); call.leave(); await call.settled()
    }

    /// Names that differ only in capitals are one folder on a Mac's usual disk. Then the second one's piece is not kept, and they are told it was.
    func testGapTwoGuestsWhoDifferOnlyInCapitalsShareAFolder() async throws {
        let guests = home.appendingPathComponent("made/guests"), disk = GuestStore(root: guests)
        let one = try await disk.save(piece("guest-abcdefgh", data: Data("one".utf8))), two = try await disk.save(piece("guest-ABCDEFGH", data: Data("two".utf8)))
        XCTAssertEqual(one, .new)
        XCTAssertEqual(try String(contentsOf: guests.appendingPathComponent("REC_1/guest-abcdefgh/full/0/0/0.part"), encoding: .utf8), "one", "the first is never replaced")
        XCTExpectFailure("Gap, very unlikely: OpenCam makes these names at random") { XCTAssertEqual(two, .new) }
    }

    /// A guest who is in sends far more than they may, for parts nobody recorded, in a take that is over.
    func testThereIsALimitOnWhatAGuestCanWrite() async throws {
        turn(true)
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), page = joined(rooms, seen, id)
        let movie = Package.url("Dana", in: root).appendingPathComponent("media/REC_1.mov"), mega = Data(count: 1 << 20)
        call.limits = .init(most: 8 << 20, free: 0, measure: { _ in nil })
        call.admit(sam.guest)
        page.onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
        call.takeStarted("REC_1", movie: movie)
        call.partStarted("REC_1", at: 0)
        call.takeFinished("REC_1", length: 1, thrown: false)
        for n in 0..<64 { page.onMessage?(.piece(piece(sam.guest, part: 90_000 + n % 8, segment: 9_000, seq: 1_000_000 + n, data: mega))) }
        try await rest(1.5)
        await call.settled()
        let bytes = tree(GuestStore.root(for: movie)).values.reduce(0) { $0 + $1.count }
        print("DISK: 64 MB sent, \(bytes >> 20) MB written, with a limit of 8 MB")
        XCTAssertGreaterThan(bytes, 4 << 20, "the control: what is under the limit is kept")
        XCTAssertLessThanOrEqual(bytes, 8 << 20)
        rooms.leave(); call.leave(); await call.settled()
    }

    /// What the page is, and what it can ask the app for.
    func testThePageStaysOnItsOwnFilesAndOnlyCheckedMessagesPass() async throws {
        try Data("outside".utf8).write(to: home.appendingPathComponent("outside.txt"))
        let page = try page(), web = try XCTUnwrap(page.view.subviews.first as? WKWebView)
        defer { page.close() }
        var got: [ToApp] = []
        page.onMessage = { got.append($0) }
        var ready = false
        for _ in 0..<200 where !ready {
            ready = (try? await web.callAsyncJavaScript("return !!window.opencam", arguments: [:], in: nil, contentWorld: .page)) as? Bool == true
            if !ready { try await rest(0.05) }
        }
        XCTAssertTrue(ready)
        let read = try await web.callAsyncJavaScript("""
            const out = [];
            for (const path of paths) { try { const r = await fetch(path); out.push(path + ' ' + r.status + ' ' + (await r.text()).slice(0, 20)); } catch { } }
            return out;
            """, arguments: ["paths": ["../outside.txt", "/../outside.txt", "/%2e%2e/outside.txt", "/..%2foutside.txt", "/%2e%2e%2foutside.txt", "opencam-call://localhost//..//outside.txt", "opencam-call://other/index.html", "file://\(home.path)/outside.txt"]],
            in: nil, contentWorld: .page) as? [String]
        XCTAssertFalse((read ?? []).contains { $0.contains("outside") && $0.hasSuffix("outside") }, "\(read ?? [])")
        XCTAssertEqual((read ?? []).filter { $0.contains(" 200 ") }, [], "\(read ?? [])")
        // Another site or file never takes the page's place.
        _ = try? await web.callAsyncJavaScript("location.href = to", arguments: ["to": "file:///etc/hosts"], in: nil, contentWorld: .page)
        _ = try? await web.callAsyncJavaScript("location.href = to", arguments: ["to": "http://127.0.0.1:9/"], in: nil, contentWorld: .page)
        try await rest(0.3)
        XCTAssertEqual(web.url?.absoluteString, "opencam-call://localhost/index.html")
        // Things that aren't messages, and one that is.
        _ = try await web.callAsyncJavaScript("""
            const h = webkit.messageHandlers.opencam;
            for (const m of [null, 1, 'x', [], {}, {type: 'run', command: 'ls'}, {type: 'connect'}, {type: 'full', guest: '../x', take: 'REC_1'}, {type: 'state', room: 'root'}, {type: 'log', message: 'x'.repeat(100000)}]) h.postMessage(m);
            return 1;
            """, arguments: [:], in: nil, contentWorld: .page)
        try await soon { !got.isEmpty }
        try await rest(0.2)
        XCTAssertEqual(got, [.log(String(repeating: "x", count: 500))])
    }

    // MARK: E. The secret

    /// What the app writes to its log while `body` runs. `NSLog` also goes to stderr.
    private func logged(_ body: () async throws -> Void) async throws -> String {
        let file = home.appendingPathComponent("stderr-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let was = dup(2), to = open(file.path, O_WRONLY | O_APPEND)
        dup2(to, 2)
        defer { fflush(stderr); dup2(was, 2); close(was); close(to) }
        try await body()
        fflush(stderr)
        let text = try String(contentsOf: file, encoding: .utf8)
        try FileManager.default.removeItem(at: file)
        return text
    }

    private func marks() -> [Data] {
        let s = Data(Self.secret.utf8), hex = s.map { String(format: "%02x", $0) }.joined()
        // A pass starts with its header, which is always the same.
        let jwt = Base64URL.encode(Data(#"{"alg":"HS256""#.utf8)).prefix(16)
        return [s, Data(s.base64EncodedString().prefix(40).utf8), Data(hex.utf8), Data(jwt.utf8)]
    }

    private func found(in data: Data) -> Bool { marks().contains { data.range(of: $0) != nil } }

    func testTheSecretAndThePassesAreInNoFileSettingOrLog() async throws {
        turn(true)
        XCTAssertTrue(found(in: Data(CallToken.host(key: "k", secret: Self.secret, room: "r", name: "").utf8)), "the control: a pass is recognized")
        let (rooms, call, seen) = made(), id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        var said: [String] = []
        rooms.onShow = { said.append($0) }
        let log = try await logged {
            let first = rooms.link(sam.guest, in: id)
            XCTAssertTrue(first.map { self.found(in: Data($0.utf8)) } ?? false, "a long link has the guest's pass, which is what it is for")
            XCTAssertFalse(first?.contains(Self.secret) ?? true)
            rooms.enter(id)
            let page = seen.pages.last!, web = try XCTUnwrap(page.view.subviews.first as? WKWebView)
            // The page is there before it is told anything.
            for _ in 0..<200 { if (try? await web.callAsyncJavaScript("return !!window.opencam", arguments: [:], in: nil, contentWorld: .page)) as? Bool == true { break }; try await self.rest(0.05) }
            page.onMessage?(.ready(version: ToApp.version))
            page.onMessage?(.log("a mark in the log"))
            page.onMessage?(.state(.init(room: .connected, waiting: [self.knock(sam)])))
            rooms.letIn(sam.guest, visit: call.state.waiting.first { $0.id == sam.guest }?.visit ?? "")
            page.onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam", visit: "v1")])))
            page.onMessage?(.chat(guest: sam.guest, text: "hello", only: false))
            let movie = Package.url("Dana", in: self.root).appendingPathComponent("media/REC_1.mov")
            call.takeStarted("REC_1", movie: movie)
            call.partStarted("REC_1", at: 0)
            page.onMessage?(.guestRecording(.init(guest: sam.guest, take: "REC_1", part: 0, segment: 0, at: 1, error: 1, mime: "video/mp4", width: 1280, height: 720)))
            page.onMessage?(.piece(self.piece(sam.guest)))
            page.onMessage?(.piece(self.piece(sam.guest, seq: 1, final: true, data: Data())))
            call.takeFinished("REC_1", length: 1, thrown: false)
            page.onMessage?(.error(code: "connect", message: "no answer", guest: nil))
            call.remove(sam.guest)
            try await self.rest(0.5)
            await call.settled()
            await rooms.look()
            rooms.close(id)
            call.leave()
            await call.settled()
            // With a page of their own, and a secret that is gone.
            call.place = { CallPlace(server: Self.server, key: "made-up-key", site: "https://guests.example.com") }
            _ = call.link(for: sam, in: id)
            call.secret = { nil }
            _ = call.link(for: sam, in: id)
            try await self.rest(0.3)
        }
        XCTAssertTrue(log.contains("a mark in the log"), "the control: the log is read")
        XCTAssertFalse(found(in: Data(log.utf8)), "in the log")
        let files = tree(home)
        XCTAssertTrue(files.keys.contains { $0.hasSuffix("room.json") } && files.keys.contains { $0.hasSuffix("guest.json") })
        for (name, data) in files { XCTAssertFalse(found(in: data), name) }
        for text in seen.problems + said { XCTAssertFalse(found(in: Data(text.utf8)), text) }
        XCTAssertGreaterThan(seen.problems.count, 1)
        for d in [settings!, UserDefaults.standard] { XCTAssertFalse(found(in: Data("\(d.dictionaryRepresentation())".utf8)), "in the settings") }
        // The call server gets a pass that lasts a minute, and only over https. Never the secret.
        XCTAssertGreaterThan(seen.asked.count, 2)
        for request in seen.asked {
            XCTAssertEqual(request.url?.scheme, "https")
            let sent = Data("\(request.url!) \(request.allHTTPHeaderFields ?? [:]) \(String(decoding: request.httpBody ?? Data(), as: UTF8.self))".utf8)
            XCTAssertNil(sent.range(of: Data(Self.secret.utf8)))
        }
        print("SECRET: \(files.count) files, \(seen.problems.count) messages, \(seen.asked.count) requests, \(log.count) letters of log looked through")
    }

    /// The page isn't there to be told, as when it stopped in the middle of joining. What it was told goes in the log, and that is your own pass.
    func testThePassIsNotLoggedWhenThePageCantBeTold() async throws {
        turn(true)
        let call = made().1, dead = try page("<!doctype html>")
        let log = try await logged {
            call.open(dead)
            try await self.rest(0.5)
            dead.onMessage?(.ready(version: ToApp.version))
            try await self.rest(0.7)
        }
        XCTAssertTrue(log.contains("could not tell the page"), "the control")
        XCTAssertFalse(log.contains(Self.secret), "never the secret itself")
        let pass = log.range(of: #"eyJ[\w-]+\.[\w-]+\.[\w-]+"#, options: .regularExpression).map { String(log[$0]) }
        let whose = pass.flatMap(CallToken.read), works = pass.map { CallToken.isSigned($0, secret: Self.secret) } ?? false
        print("PASS IN THE LOG: \(whose.map { "\($0.identity), \(Int($0.expires.timeIntervalSinceNow / 60)) minutes left, signed \(works)" } ?? "none")")
        XCTAssertNil(pass)
        call.leave(); await call.settled()
    }
}
