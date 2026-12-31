import CryptoKit
import Foundation
import XCTest
@testable import Recorder
@testable import Call
@testable import Document

/// One link for each room, and nobody comes in by it without a click. No network: the call server is made up.
@MainActor final class RoomLinkTests: XCTestCase {
    /// A made-up call server: who is at which door, and everything it was asked to do.
    @MainActor private final class Server {
        var doors: [String: [[String: Any]]] = [:], rooms: [String] = []
        var silent = false
        /// Holds an answer back until it is let go.
        var hold: (() async -> Void)?
        var did: [(what: String, body: [String: Any])] = []

        func answer(_ request: URLRequest) async -> Data? {
            let what = request.url?.lastPathComponent ?? "", body = Self.body(request)
            var answer: [String: Any] = [:]
            if what == "ListRooms" { let names = body["names"] as? [String] ?? []; answer = ["rooms": (rooms + doors.keys).filter(names.contains).map { ["name": $0] }] }
            if what == "ListParticipants" { answer = ["participants": doors[body["room"] as? String ?? ""] ?? []] }
            let quiet = silent
            await hold?()
            return quiet ? nil : try? JSONSerialization.data(withJSONObject: answer)
        }

        static func body(_ request: URLRequest) -> [String: Any] {
            (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        }

        /// What guests at a door were told.
        var told: [[String: String]] {
            did.compactMap { one in (one.body["metadata"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: String] } }
        }
        func gone(_ guest: String) -> Int { did.filter { $0.what == "RemoveParticipant" && $0.body["identity"] as? String == guest }.count }
        var closed: [String] { did.filter { $0.what == "DeleteRoom" }.compactMap { $0.body["room"] as? String } }
    }

    private var root: URL!, saved: [String: Any?] = [:]
    private let keys = ["project", "projectBeforeRoom", "recordingsFolder"]
    private var copied: [String] = [], shown: [String] = [], problems: [String] = []

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("links-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for key in keys { saved[key] = UserDefaults.standard.object(forKey: key); UserDefaults.standard.removeObject(forKey: key) }
        (copied, shown, problems) = ([], [], [])
    }

    override func tearDown() async throws {
        for key in keys { UserDefaults.standard.set(saved[key] ?? nil, forKey: key) }
        try? FileManager.default.removeItem(at: root)
    }

    private func made(site: String = "https://guests.example.com") throws -> (RoomsModel, CallModel, Server, () -> CallPage) {
        let call = CallModel(), server = Server(), folder = root.appendingPathComponent(".page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        var page: CallPage?
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: site) }
        (call.secret, call.hasSecret, call.isAdded) = ({ "secret" }, { true }, { true })
        call.devices = { (nil, nil, "Ariel") }
        call.ask = { request in await MainActor.run { server.did.append((request.url?.lastPathComponent ?? "", Server.body(request))) } }
        call.limits.measure = { _ in nil }
        call.makePage = { _ in page = CallPage(files: folder); return page }
        let rooms = RoomsModel(call: call, library: TakeLibrary(root: root))
        rooms.read = { await server.answer($0) }
        rooms.copyText = { [weak self] in self?.copied.append($0) }
        rooms.replies = { "me@example.com" }
        rooms.openMail = { _ in true }
        rooms.onShow = { [weak self] in self?.shown.append($0) }
        rooms.onProblem = { [weak self] in self?.problems.append($0) }
        call.onProblem = rooms.onProblem
        // Each test looks when it wants to.
        rooms.doorEvery = 3600
        return (rooms, call, server, { page! })
    }

    func testANewRoomNeedsNoName() throws {
        let (rooms, _, _, _) = try made(), one = try rooms.create()
        XCTAssertEqual(rooms.find(one)?.name, "Studio")
        rooms.copyLink(in: one)
        XCTAssertEqual(copied.count, 1)
        try rooms.rename(one, to: "Dana Levi")
        XCTAssertEqual(rooms.find(one)?.name, "Dana Levi")
        for _ in 2...CallRoom.most { try rooms.create() }
        XCTAssertThrowsError(try rooms.create())
        XCTAssertEqual(rooms.active.count, CallRoom.most)
        XCTAssertEqual(problems, [])
    }

    /// In a room with a link, in its call.
    private func inside(_ site: String = "https://guests.example.com") async throws -> (RoomsModel, CallModel, Server, () -> CallPage, String, String) {
        let (rooms, call, server, page) = try made(site: site), id = try rooms.create("Show")
        rooms.copyLink(in: id)
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connected)))
        await rooms.lookAtDoor()
        return (rooms, call, server, page, id, CallNames.door(id, try XCTUnwrap(rooms.find(id)?.room.link?.id)))
    }

    private func leave(_ rooms: RoomsModel, _ call: CallModel) async { rooms.leave(); call.leave(); await call.settled() }

    private func at(_ guest: String, _ visit: String, _ name: String = "", face: String? = nil, keep: String? = nil, mail: String? = nil) -> [String: Any] {
        var with: [String: String] = [:]
        with["face"] = face
        with["keep"] = keep
        with["mail"] = mail
        return ["identity": guest, "sid": visit, "name": name, "attributes": with]
    }

    private func soon(_ what: () -> Bool) async throws { for _ in 0..<150 where !what() { try await Task.sleep(for: .milliseconds(20)) } }

    private func claims(_ token: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(Base64URL.decode(String(token.split(separator: ".")[1])))) as? [String: Any])
    }

    private let a = "guest-AQIDBAUGBwgJ", b = "guest-BQIDBAUGBwgJ"

    // MARK: The rules both sides build to

    func testClientDoorOutsideHoursCannotBeOpenedByAnAlreadyWaitingBrowser() async throws {
        let (rooms, call, server, page) = try made()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = calendar.component(.weekday, from: Date())
        let hours = ClientHours(weekday: (day + 2) % 7 + 1, start: 0, end: 1440, zone: "UTC", expires: Int(Date().timeIntervalSince1970) + 604800)
        let id = try rooms.saveHours(hours, name: "Example", editing: nil)
        let door = CallNames.door(id, try XCTUnwrap(rooms.find(id)?.room.link?.id))
        server.doors[door] = [at(a, "PA_old", "Sam")]
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connected)))
        await rooms.lookAtDoor()
        XCTAssertTrue(rooms.waiting.isEmpty)
        rooms.letIn(a, visit: "PA_old")
        await call.settled()
        XCTAssertTrue(server.told.isEmpty)
        XCTAssertThrowsError(try rooms.saveHours(hours, name: "Example", editing: id))
        await leave(rooms, call)
    }

    func testTheFixedExamples() throws {
        let code = RoomLink.Code(room: "oc-0123456789abcdef", link: "AQIDBAUG", expires: 1_893_456_000, host: "Ariel"), text = "AwEjRWeJq83vAQIDBAUGcNvYgAVBcmllbLdluriHaIVNRUUXug"
        XCTAssertEqual(try code.code(secret: "secret"), text)
        XCTAssertEqual(RoomLink.Code(code: text, secret: "secret"), code)
        XCTAssertNil(RoomLink.Code(code: text, secret: "other"))
        XCTAssertNil(InviteCode(code: text, secret: "secret"), "A room's link is no personal link")
        let personal = try InviteCode(room: code.room, guest: "guest-AQIDBAUG", expires: 1_893_456_000, host: "Ariel").code(secret: "secret")
        XCTAssertNil(RoomLink.Code(code: personal, secret: "secret"), "And the other way round")
        for i in text.indices { var other = text; other.replaceSubrange(i...i, with: text[i] == "A" ? "B" : "A"); XCTAssertNil(RoomLink.Code(code: other, secret: "secret")) }

        let keep = "guest-AQIDBAUGBwgJ.4tJ_NoTu1DPqwfL4t9hDSg"
        XCTAssertEqual(RoomLink.keep(a, room: code.room, secret: "secret"), keep)
        XCTAssertEqual(RoomLink.guest(keep: keep, room: code.room, secret: "secret"), a)
        XCTAssertNil(RoomLink.guest(keep: keep, room: "oc-0123456789abcdee", secret: "secret"), "Only for its own room")
        for bad in ["", ".", a, a + ".", b + ".4tJ_NoTu1DPqwfL4t9hDSg", keep + ".x", "guest-door.4tJ_NoTu1DPqwfL4t9hDSg", String(repeating: "a", count: 5000)] {
            XCTAssertNil(RoomLink.guest(keep: bad, room: code.room, secret: "secret"), bad.prefix(40).description)
        }
    }

    func testTheDoorAndCallPasses() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000), door = "oc-0123456789abcdef-AQIDBAUG"
        let atDoor = try claims(CallToken.door(key: "k", secret: "s", door: door, identity: a, now: now, until: now + 3600))
        XCTAssertEqual(atDoor["iss"] as? String, "k")
        XCTAssertEqual(atDoor["sub"] as? String, a)
        XCTAssertEqual(atDoor["nbf"] as? Int, 1_799_999_990)
        XCTAssertEqual(atDoor["exp"] as? Int, 1_800_003_600)
        XCTAssertEqual(atDoor["video"] as? NSDictionary, ["room": door, "roomJoin": true, "hidden": true, "canPublish": false, "canSubscribe": false, "canPublishData": false, "canUpdateOwnMetadata": true])
        XCTAssertEqual(atDoor["roomConfig"] as? NSDictionary, ["maxParticipants": 12, "emptyTimeout": 60, "departureTimeout": 20])
        let into = try claims(CallToken.letIn(key: "k", secret: "s", room: "oc-0123456789abcdef", identity: a, name: "Guest 2", now: now))
        XCTAssertEqual(into["name"] as? String, "Guest 2")
        XCTAssertEqual(into["exp"] as? Int, 1_800_000_120)
        XCTAssertEqual(into["video"] as? NSDictionary, ["room": "oc-0123456789abcdef", "roomJoin": true, "canPublish": true, "canSubscribe": true, "canPublishData": true, "canUpdateOwnMetadata": true, "canPublishSources": ["camera", "microphone", "screen_share"]])
        XCTAssertNil(into["roomConfig"])
        // The passes from before have nothing new in them.
        let old = try claims(CallToken.host(key: "k", secret: "s", room: "oc-0123456789abcdef", name: "Ariel"))
        XCTAssertNil(old["roomConfig"])
        XCTAssertNil((old["video"] as? [String: Any])?["hidden"])
    }

    func testNamesOfDoorsAndGuests() {
        for _ in 0..<50 {
            XCTAssertTrue(CallNames.isVisitor(CallNames.newVisitor()))
            XCTAssertTrue(CallNames.isDoor(CallNames.door(CallNames.newRoom(), CallNames.newLink())))
        }
        for bad in ["guest-door", "guest-AQIDBAUG", "guest-AQIDBAUGBwg/", "host", "guest-AQIDBAUGBwgJA"] { XCTAssertFalse(CallNames.isVisitor(bad), bad) }
        for bad in ["oc-0123456789abcdef", "oc-0123456789abcdef-AQIDBAU", "oc-0123456789abcdef-AQIDBAU/", "oc-0123456789abcdefAAQIDBAUG"] { XCTAssertFalse(CallNames.isDoor(bad), bad) }
    }

    func testHostileNames() {
        XCTAssertEqual(CallNames.clean("  Sam  "), "Sam")
        XCTAssertEqual(CallNames.clean("Sam\nLee\r\n\tOnline"), "Sam Lee Online")
        XCTAssertEqual(CallNames.clean("Sam\u{202E}gnp.exe\u{2066}\u{200F}\u{061C}"), "Samgnp.exe")
        XCTAssertEqual(CallNames.clean("a\u{2028}b\u{2029}c\u{0}d\u{1B}e"), "a b c d e")
        for blank in ["", "  \n", "\u{200B}\u{200E}\u{FEFF}", "\u{200D}\u{200D}", "\u{0301}\u{0301}", "\u{3164}"] { XCTAssertEqual(CallNames.clean(blank), "", blank.debugDescription) }
        XCTAssertEqual(CallNames.clean(String(repeating: "x", count: 5000)).unicodeScalars.count, 40)
        XCTAssertLessThanOrEqual(CallNames.clean("Z" + String(repeating: "\u{0316}", count: 900)).unicodeScalars.count, 4)
        for fine in ["José Ñandú", "דנה לוי", "محمد", "👩‍💻 Dana", "O'Brien-Smith", "../../etc"] { XCTAssertEqual(CallNames.clean(fine), fine) }
    }

    func testWhatADoorSaysIsChecked() throws {
        func read(_ people: [[String: Any]]) throws -> [DoorGuest]? { CallServer.readDoor(try JSONSerialization.data(withJSONObject: ["participants": people])) }
        XCTAssertEqual(try read([at(a, "PA_1", "S\u{202E}am", face: "aGk=", keep: "k")]), [DoorGuest(id: a, visit: "PA_1", name: "Sam", face: "aGk=", keep: "k")])
        XCTAssertEqual(try read([at("host", "PA_1"), at("guest-AQIDBAUG", "PA_2"), at(a, ""), ["identity": a]]), [], "Only guests of a link, with a visit")
        for face in [String(repeating: "A", count: 16_401), "data:image/jpeg;base64,aGk=", "a b", "\"});alert(1)", ""] { XCTAssertNil(try read([at(a, "PA_1", face: face)])?.first?.face) }
        XCTAssertEqual(CallServer.readDoor(Data("{}".utf8)), [])
        XCTAssertNil(CallServer.readDoor(Data("no".utf8)))
    }

    // MARK: The link

    func testTheLinkIsMadeOnceAndCopied() throws {
        let (rooms, _, _, _) = try made(), id = try rooms.create("Show")
        XCTAssertNil(rooms.find(id)?.room.link)
        rooms.copyLink(in: id)
        rooms.copyLink(in: id)
        rooms.reload()
        rooms.copyLink(in: id)
        XCTAssertEqual(Set(copied).count, 1, "Always the same, also read from disk")
        XCTAssertEqual(shown, ["Link copied", "Link copied", "Link copied"])
        let link = try XCTUnwrap(rooms.find(id)?.room.link), code = try XCTUnwrap(copied.first?.components(separatedBy: "/j/").last)
        XCTAssertEqual(RoomLink.Code(code: code, secret: "secret"), .init(room: id, link: link.id, expires: UInt32(link.until.timeIntervalSince1970), host: "Ariel"))
        var opened: [URL] = []
        rooms.openMail = { opened.append($0); return true }
        XCTAssertTrue(rooms.mailLink(in: id, to: ["sam@example.com"]))
        XCTAssertTrue(try XCTUnwrap(opened.first?.absoluteString).hasPrefix("mailto:sam"))
        XCTAssertTrue(try XCTUnwrap(URLComponents(url: opened[0], resolvingAgainstBaseURL: false)?.queryItems?.last?.value).contains(copied[0]))
        rooms.close(id)
        copied = []
        rooms.copyLink(in: id)
        XCTAssertEqual(copied, [], "A closed room has no link")
    }

    /// The stream's room from before is an ordinary room now: its link says nothing about streams, and it is one of the five.
    func testAStreamsRoomFromBeforeIsAnOrdinaryRoom() throws {
        let rooms = try made().0
        var old = CallRoom()
        old.stream = true
        let id = try rooms.create("Stream", draft: old)
        rooms.reload()
        let link = try XCTUnwrap(rooms.roomLink(id))
        XCTAssertFalse(link.contains("#"), link)
        XCTAssertEqual(rooms.find(id)?.room.stream, true, "Kept in the file as it was")
        for n in 2...CallRoom.most { try rooms.create("Show \(n)") }
        XCTAssertTrue(rooms.isFull, "It counts like any other")
        var mails: [URL] = []
        rooms.openMail = { mails.append($0); return true }
        XCTAssertTrue(rooms.mailLink(in: id, to: ["sam@example.com"]))
        let items = try XCTUnwrap(URLComponents(url: mails[0], resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "subject" }?.value, "The link to my room")
        XCTAssertTrue(try XCTUnwrap(items.first { $0.name == "body" }?.value).hasPrefix("Here is the link to my room:\n\n\(link)\n"))
    }

    /// An invite by email needs your own address, so they can answer. Copying the link doesn't.
    func testAnInviteNeedsYourOwnEmail() throws {
        let (rooms, _, _, _) = try made(), id = try rooms.create("Show")
        rooms.replies = { "" }
        var mails: [URL] = []
        rooms.openMail = { mails.append($0); return true }
        XCTAssertTrue(rooms.copyLink(in: id))
        XCTAssertNil(rooms.siteMail(in: id, to: ["sam@example.com"]))
        XCTAssertFalse(rooms.mailLink(in: id, to: ["sam@example.com"]))
        XCTAssertEqual(problems, [RoomsModel.needsEmail])
        XCTAssertTrue(mails.isEmpty)
        XCTAssertNil(rooms.find(id)?.room.people, "Nobody was put on the list")
    }

    func testTheLongLinkCarriesNothingAboutStreams() throws {
        let (rooms, _, _, _) = try made(site: ""), id = try rooms.create("Show")
        XCTAssertFalse(try XCTUnwrap(rooms.roomLink(id)).contains("w="))
    }

    func testTheLongLink() throws {
        let (rooms, _, _, _) = try made(site: ""), id = try rooms.create("Show")
        rooms.copyLink(in: id)
        rooms.copyLink(in: id)
        XCTAssertEqual(copied.count, 2)
        XCTAssertEqual(copied[0], copied[1])
        let parts = copied[0].components(separatedBy: "#"), link = try XCTUnwrap(rooms.find(id)?.room.link)
        XCTAssertEqual(parts[0], CallLink.publicPage)
        let pairs = parts[1].split(separator: "&").map { $0.split(separator: "=").map(String.init) }
        XCTAssertEqual(pairs.map { $0[0] }, ["v", "u", "t", "h", "r"])
        XCTAssertEqual([pairs[0][1], pairs[3][1], pairs[4][1]], ["3", "Ariel", id])
        let pass = try claims(pairs[2][1])
        XCTAssertEqual(pass["sub"] as? String, "guest-door")
        XCTAssertEqual(pass["exp"] as? Int, Int(link.until.timeIntervalSince1970))
        XCTAssertEqual((pass["video"] as? [String: Any])?["room"] as? String, CallNames.door(id, link.id))
    }

    func testWithCallsOffTheLinkLeadsToTurningThemOn() throws {
        let (rooms, call, _, _) = try made(), id = try rooms.create("Show")
        call.isAdded = { false }
        rooms.copyLink(in: id)
        XCTAssertEqual(rooms.form, .calls(id))
        XCTAssertEqual(copied, [])
        call.isAdded = { true }
        rooms.copyLink(in: id)
        XCTAssertNil(rooms.form)
        XCTAssertEqual(copied.count, 1)
        call.secret = { nil }
        rooms.copyLink(in: id)
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(try XCTUnwrap(problems.last).contains("keychain"))
    }

    // MARK: Files

    func testFilesFromBeforeKeepEverything() throws {
        let folder = root.appendingPathComponent("Old.ftc")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = CallRoom.Invite(email: "sam@example.com", name: "Sam")
        var room = CallRoom()
        room.invites = [old]
        room.add(.init(.asked, who: old.guest, name: "Sam"))
        try room.write(in: folder)
        let file = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.first { $0.lastPathComponent == "room.json" })
        let before = try Data(contentsOf: file)
        for word in ["\"link\"", "oldLinks", "\"guests\""] { XCTAssertFalse(String(decoding: before, as: UTF8.self).contains(word), "Nothing new is written until there is something") }
        let read = try XCTUnwrap(CallRoom.read(in: folder))
        XCTAssertEqual(read, room)
        try read.write(in: folder)
        XCTAssertEqual(try Data(contentsOf: file), before)
        var new = read
        new.replaceLink(with: .init())
        new.replaceLink(with: .init())
        new.letIn(.init(identity: a, name: "", number: 2))
        try new.write(in: folder)
        XCTAssertEqual(try CallRoom.read(in: folder), new)
        XCTAssertEqual(new.oldLinks?.count, 1)
        XCTAssertEqual(new.guest(a)?.label, "Guest 2")
        XCTAssertEqual(new.invites, [old])
    }

    /// A personal link waits in the call room, as before, and is in the same list.
    func testPersonalLinksWorkAsBefore() async throws {
        let (rooms, call, server, page, id, door) = try await inside(), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        XCTAssertNotNil(rooms.link(sam.guest, in: id))
        server.doors[door] = [at(a, "PA_1", "Lee")]
        await rooms.lookAtDoor()
        page().onMessage?(.state(.init(room: .connected, waiting: [CallKnock(id: sam.guest, name: "Sam", proof: GuestEmail.proof("sam@example.com", guest: sam.guest), visit: "PA_2")])))
        XCTAssertEqual(rooms.waiting.map(\.name), ["Sam", "Lee"])
        rooms.letIn(sam.guest, visit: "PA_2")
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", visit: "PA_2")])))
        XCTAssertEqual(call.guests.map(\.id), [sam.guest])
        XCTAssertEqual(rooms.waiting.map(\.name), ["Lee"])
        await leave(rooms, call)
    }

    // MARK: Letting in

    func testAPassLetsInOneVisitOnly() async throws {
        // Their page can also show up as waiting before it says hello.
        for first in ["guests", "waiting"] {
            let (rooms, call, server, page, id, door) = try await inside()
            server.doors[door] = [at(a, "PA_1", "Sam")]
            await rooms.lookAtDoor()
            XCTAssertEqual(rooms.waiting.map(\.name), ["Sam"])
            XCTAssertTrue(server.did.isEmpty, "Nothing is sent before a click")
            page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_0")])))
            XCTAssertTrue(call.guests.isEmpty, "And nobody is in the call by coming there")
            try await soon { server.gone(self.a) == 1 }
            page().onMessage?(.state(.init(room: .connected)))
            rooms.letIn(a, visit: "PA_1")
            XCTAssertEqual(rooms.letting, [a: "PA_1"])
            try await soon { !server.told.isEmpty }
            let word = try XCTUnwrap(server.told.first), pass = try claims(XCTUnwrap(word["pass"]))
            XCTAssertEqual(word["visit"], "PA_1")
            XCTAssertEqual(pass["sub"] as? String, a)
            XCTAssertEqual((pass["video"] as? [String: Any])?["room"] as? String, id)
            server.did = []

            let sam = CallGuest(id: a, name: "Changed", visit: "PA_5")
            if first == "waiting" {
                page().onMessage?(.state(.init(room: .connected, waiting: [CallKnock(id: a, name: "Sam", proof: "", visit: "PA_5")])))
                XCTAssertTrue(rooms.waiting.isEmpty, "Let in already, so not asked about")
            }
            page().onMessage?(.state(.init(room: .connected, guests: [sam])))
            XCTAssertEqual(call.letIn, [a: "PA_5"])
            XCTAssertEqual(call.guests.map(\.name), ["Sam"], "They stay who you let in")
            await rooms.lookAtDoor()
            XCTAssertTrue(rooms.waiting.isEmpty, "An answer that is a moment behind doesn't show them again")
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertTrue(server.did.isEmpty, "Never quieted or dropped")

            // The same pass once more, from another browser.
            page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_6")])))
            XCTAssertTrue(call.guests.isEmpty)
            XCTAssertTrue(call.letIn.isEmpty)
            try await soon { server.gone(self.a) == 1 }
            XCTAssertEqual(server.did.map(\.what), ["UpdateParticipant", "RemoveParticipant"])
            XCTAssertEqual(rooms.find(id)?.room.guests?.map(\.name), ["Sam"])
            await leave(rooms, call)
        }
    }

    func testAPassIsForTwoMinutes() async throws {
        let (rooms, call, server, page, _, door) = try await inside()
        call.passLasts = -1
        server.doors[door] = [at(a, "PA_1", "Sam")]
        await rooms.lookAtDoor()
        rooms.letIn(a, visit: "PA_1")
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_5")])))
        XCTAssertTrue(call.guests.isEmpty)
        // Nobody else fits what one of them was let in for.
        call.passLasts = 120
        rooms.letIn(a, visit: "PA_1")
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: b, name: "Sam", visit: "PA_7")], waiting: [CallKnock(id: "guest-door", name: "", proof: "", visit: "PA_8")])))
        XCTAssertTrue(call.guests.isEmpty)
        try await soon { server.gone("guest-door") == 1 && server.gone(self.b) == 1 }
        XCTAssertEqual(server.gone("guest-door"), 1)
        XCTAssertEqual(server.gone(b), 1)
        XCTAssertTrue(rooms.waiting.allSatisfy { $0.id == a })
        await leave(rooms, call)
    }

    func testAClickOnAnOlderVisitDoesNothing() async throws {
        let (rooms, call, server, _, id, door) = try await inside()
        server.doors[door] = [at(a, "PA_1", "Sam")]
        await rooms.lookAtDoor()
        server.doors[door] = [at(a, "PA_2", "Sam")]
        await rooms.lookAtDoor()
        rooms.letIn(a, visit: "PA_1")
        rooms.letIn("guest-door", visit: "PA_1")
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(server.told.isEmpty)
        XCTAssertTrue(rooms.letting.isEmpty)
        XCTAssertNil(rooms.find(id)?.room.guests)
        await leave(rooms, call)
    }

    /// Dropped out and at the door again, while the call still lists the visit that is over.
    func testComingBackNeedsAClickAndThenWorks() async throws {
        let (rooms, call, server, page, _, door) = try await inside()
        server.doors[door] = [at(a, "PA_1", "Sam")]
        await rooms.lookAtDoor()
        rooms.letIn(a, visit: "PA_1")
        let old = CallGuest(id: a, name: "Sam", visit: "PA_2"), new = CallGuest(id: a, name: "Sam", visit: "PA_4")
        page().onMessage?(.state(.init(room: .connected, guests: [old])))
        server.doors[door] = [at(a, "PA_3", "Sam")]
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.map(\.visit), ["PA_3"])
        XCTAssertTrue(rooms.isBack(a))
        rooms.letIn(a, visit: "PA_3")
        page().onMessage?(.state(.init(room: .connected, guests: [old])))
        XCTAssertEqual(call.letIn, [a: "PA_2"], "The old visit doesn't use up the new pass")
        page().onMessage?(.state(.init(room: .connected, guests: [new])))
        XCTAssertEqual(call.letIn, [a: "PA_4"])
        XCTAssertEqual(call.guests.map(\.id), [a])
        await leave(rooms, call)
    }

    func testAnybodyAtTheDoorGetsAPassOfTheirOwnFirst() async throws {
        let (rooms, call, server, _, id, door) = try await inside("")
        func own() throws -> String { try XCTUnwrap(claims(XCTUnwrap(server.told.last?["door"]))["sub"] as? String) }
        server.doors[door] = [at("guest-door", "PA_1", "Sam", keep: "guest-AQIDBAUGBwgJ.wrong")]
        await rooms.lookAtDoor()
        XCTAssertTrue(rooms.waiting.isEmpty, "Never listed")
        try await soon { server.told.count == 1 }
        XCTAssertEqual(server.did.first?.body["identity"] as? String, "guest-door")
        XCTAssertEqual(server.did.first?.body["room"] as? String, door)
        let first = try own()
        XCTAssertTrue(CallNames.isVisitor(first))
        XCTAssertNotEqual(first, a, "A wrong keep is worth nothing")
        XCTAssertEqual(server.told[0]["visit"], "PA_1")
        XCTAssertEqual(RoomLink.guest(keep: try XCTUnwrap(server.told[0]["keep"]), room: id, secret: "secret"), first)
        let pass = try claims(XCTUnwrap(server.told[0]["door"]))
        XCTAssertEqual((pass["video"] as? [String: Any])?["room"] as? String, door)
        XCTAssertLessThanOrEqual(try XCTUnwrap(pass["exp"] as? Int), Int(Date().timeIntervalSince1970) + 3601)
        await rooms.lookAtDoor()
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(server.told.count, 1, "Told once")
        // The next one, with a keep from another day.
        server.doors[door] = [at("guest-door", "PA_2", keep: RoomLink.keep(a, room: id, secret: "secret"))]
        await rooms.lookAtDoor()
        try await soon { server.told.count == 2 }
        XCTAssertEqual(try own(), a)
        XCTAssertNil(rooms.find(id)?.room.events?.first { $0.kind == "asked" })
        await leave(rooms, call)
    }

    // MARK: Turning away

    func testDenyHoldsUntilYouLeave() async throws {
        let (rooms, call, server, page, id, door) = try await inside()
        server.doors[door] = [at(a, "PA_1", "Sam"), at(b, "PA_2", "Sam")]
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.map(\.id), [a, b], "Two people with the same name are two people")
        rooms.letIn(a, visit: "PA_1")
        rooms.deny(a)
        try await soon { server.gone(self.a) == 1 }
        XCTAssertEqual(server.did.last?.body["room"] as? String, door)
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.map(\.id), [b])
        // The pass they got a moment before.
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_5")])))
        XCTAssertTrue(call.guests.isEmpty)
        // Again, as a new visit.
        try await soon { server.gone(self.a) == 2 }
        server.doors[door] = [at(a, "PA_6", "Sam"), at(b, "PA_2", "Sam")]
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.map(\.id), [b])
        try await soon { server.gone(self.a) == 3 }
        XCTAssertEqual(server.gone(a), 3)
        XCTAssertEqual(rooms.find(id)?.room.events?.filter { $0.kind == "turned_away" }.count, 1)
        await leave(rooms, call)
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connected)))
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.map(\.id), [a, b])
        await leave(rooms, call)
    }

    func testWhoWasTakenOutDoesNotShowUpAgain() async throws {
        let (rooms, call, server, page, _, door) = try await inside()
        server.doors[door] = [at(a, "PA_1", "Sam")]
        await rooms.lookAtDoor()
        rooms.letIn(a, visit: "PA_1")
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_2")])))
        call.remove(a)
        server.doors[door] = [at(a, "PA_3", "Sam")]
        await rooms.lookAtDoor()
        XCTAssertTrue(rooms.waiting.isEmpty)
        try await soon { server.did.contains { $0.what == "RemoveParticipant" && $0.body["room"] as? String == door } }
        XCTAssertTrue(server.did.contains { $0.what == "RemoveParticipant" && $0.body["room"] as? String == door })
        await leave(rooms, call)
    }

    func testNewLinkWhileSomebodyWaits() async throws {
        let (rooms, call, server, page, id, door) = try await inside()
        server.doors[door] = [at(a, "PA_1", "Sam"), at(b, "PA_2", "Lee")]
        await rooms.lookAtDoor()
        rooms.letIn(a, visit: "PA_1")
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_3")])))
        server.did = []
        rooms.newLink(in: id)
        XCTAssertTrue(rooms.waiting.isEmpty)
        XCTAssertEqual(call.guests.map(\.id), [a], "People in the call stay")
        try await soon { server.closed == [door] }
        XCTAssertEqual(server.closed, [door])
        XCTAssertEqual(Set(copied).count, 2)
        XCTAssertEqual(rooms.find(id)?.room.oldLinks, [String(door.suffix(8))])
        // Somebody opens the old one later.
        server.did = []
        await rooms.look()
        try await soon { server.closed == [door] }
        XCTAssertEqual(server.closed, [door])
        await leave(rooms, call)
    }

    func testClosedAndDeletedRoomsTellWhoeverComes() async throws {
        let (rooms, call, server, _) = try made(), closed = try rooms.create("A"), deleted = try rooms.create("B"), open = try rooms.create("C")
        for id in [closed, deleted, open] { rooms.copyLink(in: id) }
        let doors = try [closed, deleted, open].map { CallNames.door($0, try XCTUnwrap(rooms.find($0)?.room.link?.id)) }
        rooms.close(closed)
        rooms.delete(deleted)
        try await soon { Set(doors.prefix(2)).isSubset(of: server.closed) }
        XCTAssertTrue(Set(doors.prefix(2)).isSubset(of: server.closed), "At once")
        try await Task.sleep(for: .milliseconds(700))
        server.did = []
        for door in doors { server.doors[door] = [at(a, "PA_1", "Sam")] }
        rooms.reload()
        await rooms.look()
        try await soon { server.closed.count == 2 }
        XCTAssertEqual(Set(server.closed), Set(doors.prefix(2)))
        XCTAssertEqual(rooms.others[open]?.waiting.map(\.name), ["Sam"], "The open one shows who waits")
        XCTAssertNil(rooms.others[closed])
        await call.settled()
    }

    // MARK: The server is late, or says nothing

    func testLateAndFailedAnswers() async throws {
        let (rooms, call, server, page, id, door) = try await inside()
        server.doors[door] = [at(a, "PA_1", "Sam")]
        await rooms.lookAtDoor()
        server.silent = true
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.count, 1, "One lost answer changes nothing")
        for _ in 0..<2 { await rooms.lookAtDoor() }
        XCTAssertTrue(rooms.waiting.isEmpty, "After some, nobody knows")
        server.silent = false
        // An answer that comes once you are out, or in again.
        for back in [false, true] {
            server.hold = { try? await Task.sleep(for: .milliseconds(150)) }
            let late = Task { await rooms.lookAtDoor() }
            try await Task.sleep(for: .milliseconds(30))
            server.hold = nil
            server.doors[door] = []
            await leave(rooms, call)
            if back {
                rooms.enter(id)
                page().onMessage?(.ready(version: ToApp.version))
                page().onMessage?(.state(.init(room: .connected)))
            }
            await late.value
            XCTAssertTrue(rooms.waiting.isEmpty)
            if !back {
                rooms.enter(id)
                page().onMessage?(.ready(version: ToApp.version))
                page().onMessage?(.state(.init(room: .connected)))
                server.doors[door] = [at(a, "PA_1", "Sam")]
            }
        }
        await leave(rooms, call)
    }

    /// It starts by itself when you go in, and stops when you leave.
    func testTheDoorIsWatchedWhileYouAreInside() async throws {
        let (rooms, call, server, page) = try made(), id = try rooms.create("Show")
        rooms.copyLink(in: id)
        rooms.doorEvery = 0.03
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connected)))
        server.doors[CallNames.door(id, try XCTUnwrap(rooms.find(id)?.room.link?.id))] = [at(a, "PA_1", "Sam")]
        try await soon { rooms.waiting.count == 1 }
        XCTAssertEqual(rooms.waiting.map(\.name), ["Sam"])
        await leave(rooms, call)
        var asked = 0
        rooms.read = { _ in await MainActor.run { asked += 1 }; return nil }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(asked, 0)
    }

    // MARK: Names, crowds and the log

    func testWithoutANameTheyAreNumbered() async throws {
        let (rooms, call, server, page, id, door) = try await inside(), c = "guest-CQIDBAUGBwgJ"
        server.doors[door] = [at(a, "PA_1", "\u{202E}\n"), at(b, "PA_2")]
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.map(\.name), ["Guest 1", "Guest 2"])
        server.doors[door] = [at(b, "PA_2"), at(c, "PA_3")]
        await rooms.lookAtDoor()
        XCTAssertEqual(rooms.waiting.map(\.name), ["Guest 2", "Guest 3"], "Steady while you are here")
        rooms.letIn(b, visit: "PA_2")
        try await soon { !server.told.isEmpty }
        XCTAssertEqual(try claims(XCTUnwrap(server.told[0]["pass"]))["name"] as? String, "Guest 2")
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: b, name: "", visit: "PA_4")])))
        XCTAssertEqual(call.name(of: b), "Guest 2")
        XCTAssertEqual(call.typed(b), "Guest 2", "What their files are called too")
        let room = try XCTUnwrap(rooms.find(id)?.room)
        XCTAssertEqual(room.guest(b), .init(identity: b, name: "", number: 2, joined: try XCTUnwrap(room.guest(b)?.joined), link: room.link?.id), "With the link they were let in by")
        let log = (room.events ?? []).map { SessionLog.words($0, in: room) { $0 } }
        XCTAssertTrue(log.contains("You let Guest 2 in"), "\(log)")
        XCTAssertTrue(log.contains("Guest 2 joined"), "\(log)")
        await leave(rooms, call)
    }

    func testACrowdStaysQuietAndTheLogStaysSmall() async throws {
        let (rooms, call, server, page, id, door) = try await inside()
        server.doors[door] = [at(a, "PA_1", "Sam")]
        await rooms.lookAtDoor()
        rooms.letIn(a, visit: "PA_1")
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_2")])))
        try await soon { server.told.count == 1 }
        server.did = []
        for round in 0..<10 {
            server.doors[door] = (0..<30).map { at(CallNames.newVisitor(), "PA_\(round)_\($0)", "Stranger") }
            await rooms.lookAtDoor()
            XCTAssertEqual(rooms.waiting.count, RoomsModel.mostWaiting)
        }
        XCTAssertEqual(rooms.find(id)?.room.events?.filter { $0.kind == "asked" }.count, RoomsModel.mostAsks)
        XCTAssertEqual(call.guests.map(\.id), [a], "Whoever is in the call isn't touched")
        XCTAssertTrue(server.did.isEmpty)
        XCTAssertTrue(shown.allSatisfy { $0 == "Link copied" }, "Nothing pops up for a knock")
        // From the lobby it stays small too.
        await leave(rooms, call)
        for round in 0..<5 {
            server.doors[door] = (0..<12).map { at(CallNames.newVisitor(), "PB_\(round)_\($0)", "Stranger") }
            await rooms.look()
        }
        XCTAssertEqual(rooms.others[id]?.waiting.count, RoomsModel.mostWaiting)
        XCTAssertEqual(rooms.find(id)?.room.events?.filter { $0.kind == "asked" }.count, RoomsModel.mostAsks)
        XCTAssertEqual(RoomPeople.words(rooms.others[id]?.waiting ?? []), "12 are waiting")
    }

    /// Their picture is drawn by the page, and only what the page drew is opened.
    func testAFaceGoesThroughThePage() async throws {
        let (rooms, call, server, page, _, door) = try await inside()
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        let png = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation))?.representation(using: .png, properties: [:]))
        server.doors[door] = [at(a, "PA_1", "Sam", face: "aGk=")]
        await rooms.lookAtDoor()
        XCTAssertNil(rooms.faces[a], "Never opened here")
        page().onMessage?(.knock(guest: b, picture: png))
        XCTAssertNil(rooms.faces[b], "Nobody asked for this one")
        page().onMessage?(.knock(guest: a, picture: png))
        XCTAssertNotNil(rooms.faces[a])
        page().onMessage?(.state(.init(room: .connected)))
        XCTAssertNotNil(rooms.faces[a], "Stays while they wait")
        server.doors[door] = []
        await rooms.lookAtDoor()
        XCTAssertNil(rooms.faces[a])
        XCTAssertEqual(FromApp.face(guest: a, data: "aGk=").message as NSDictionary, ["type": "face", "guest": a, "data": "aGk="])
        await leave(rooms, call)
    }

    // MARK: Coming in without a click

    private let sam = "sam@example.com"

    /// What your site seals for the host about somebody at the door. `invite`: they opened the invite with this code.
    private func word(_ identity: String, in room: String, _ email: String = "sam@example.com", invite: String? = nil, turn: Int = 0, secret: String = "secret") -> String {
        let code = invite.map { #","i":"\#($0)","t":\#(turn)"# } ?? ""
        return DoorSeal.seal(#"{"e":"\#(email)"\#(code)}"#, about: DoorSeal.about(room: room, identity: identity), secret: secret) ?? ""
    }

    /// Looks at the door with these people at it. Who of them was let in, at this visit, without a click.
    private func look(_ rooms: RoomsModel, _ server: Server, _ id: String, _ people: [[String: Any]]) async -> [String] {
        let door = CallNames.door(id, rooms.find(id)?.room.link?.id ?? "")
        server.doors[door] = people
        await rooms.lookAtDoor()
        return people.compactMap { one in (one["identity"] as? String).flatMap { rooms.letting[$0] == one["sid"] as? String ? $0 : nil } }.sorted()
    }

    /// Out of the room and in again, as another day.
    private func again(_ rooms: RoomsModel, _ call: CallModel, _ id: String, _ page: () -> CallPage) async {
        await leave(rooms, call)
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connected)))
    }

    func testAnEmailedInviteLetsInTheFirstBrowserThatOpensItAndNoOther() async throws {
        let (rooms, call, server, page, id, _) = try await inside()
        XCTAssertTrue(rooms.mailLink(in: id, to: [sam]))
        var who = await look(rooms, server, id, [at(a, "PA_1", "Sam", mail: word(a, in: id, invite: "code-1"))])
        XCTAssertEqual(who, [a])
        XCTAssertEqual(rooms.find(id)?.room.person(sam)?.opened, ["code-1": a], "Kept in the room's file")
        XCTAssertEqual(try CallRoom.read(in: XCTUnwrap(rooms.folder(id)))?.person(sam)?.opened, ["code-1": a])
        // The mail was passed on.
        await again(rooms, call, id, page)
        who = await look(rooms, server, id, [at(b, "PB_1", "Kim", mail: word(b, in: id, invite: "code-1"))])
        XCTAssertEqual(who, [])
        XCTAssertEqual(rooms.waiting.map(\.id), [b])
        XCTAssertEqual(rooms.says(b), sam)
        // The first one comes again, on any day.
        who = await look(rooms, server, id, [at(a, "PA_2", "Sam", mail: word(a, in: id, invite: "code-1"))])
        XCTAssertEqual(who, [a])
        await leave(rooms, call)
    }

    func testTwoBrowsersAtOnceWithOneInvite() async throws {
        let (rooms, call, server, _, id, _) = try await inside()
        XCTAssertTrue(rooms.mailLink(in: id, to: [sam]))
        let who = await look(rooms, server, id, [at(a, "PA_1", "Sam", mail: word(a, in: id, invite: "code-1")), at(b, "PB_1", "Kim", mail: word(b, in: id, invite: "code-1"))])
        XCTAssertEqual(who, [a])
        XCTAssertEqual(rooms.letting, [a: "PA_1"], "The other one waits")
        XCTAssertTrue(rooms.waiting.contains { $0.id == b })
        await leave(rooms, call)
    }

    func testATypedEmailOpensNothing() async throws {
        let (rooms, call, server, _, id, _) = try await inside()
        XCTAssertTrue(rooms.mailLink(in: id, to: [sam]))
        let who = await look(rooms, server, id, [at(a, "PA_1", "Sam", mail: word(a, in: id))])
        XCTAssertEqual(who, [])
        XCTAssertEqual(rooms.says(a), sam, "Said as what they say")
        XCTAssertNil(rooms.find(id)?.room.person(sam)?.opened)
        await leave(rooms, call)
    }

    func testWhatTheSiteDidNotSealForThemIsNothing() async throws {
        let (rooms, call, server, _, id, _) = try await inside()
        XCTAssertTrue(rooms.mailLink(in: id, to: [sam]))
        let whole = word(a, in: id, invite: "code-1")
        var changed = Array(whole)
        changed[20] = changed[20] == "A" ? "B" : "A"
        for mail in [word(b, in: id, invite: "code-1"), word(a, in: "oc-0123456789abcdef", invite: "code-1"), word(a, in: id, invite: "code-1", secret: "guess"), String(changed), String(whole.dropLast()), "", #"{"e":"sam@example.com","i":"code-1","t":0}"#] {
            let who = await look(rooms, server, id, [at(a, "PA_1", "Sam", mail: mail)])
            XCTAssertEqual(who, [], mail)
            XCTAssertNil(rooms.says(a), mail)
        }
        await leave(rooms, call)
    }

    func testWhoYouLetInComesBackInTheSameBrowser() async throws {
        let (rooms, call, server, page, id, _) = try await inside()
        var who = await look(rooms, server, id, [at(a, "PA_1", "Sam")])
        XCTAssertEqual(who, [], "The first time you click")
        rooms.letIn(a, visit: "PA_1")
        XCTAssertEqual(rooms.find(id)?.room.guest(a)?.link, rooms.find(id)?.room.link?.id)
        await leave(rooms, call)
        // While you aren't there, nobody gets anything.
        server.did = []
        who = await look(rooms, server, id, [at(a, "PA_2", "Sam")])
        XCTAssertEqual(who, [])
        XCTAssertTrue(server.told.isEmpty)
        await again(rooms, call, id, page)
        who = await look(rooms, server, id, [at(a, "PA_3", "Sam"), at(b, "PB_1", "Kim")])
        XCTAssertEqual(who, [a], "Only them")
        await leave(rooms, call)
    }

    /// Lets `a` in by hand, so their browser comes by itself from then on.
    private func known() async throws -> (RoomsModel, CallModel, Server, () -> CallPage, String) {
        let (rooms, call, server, page, id, _) = try await inside()
        XCTAssertTrue(rooms.mailLink(in: id, to: [sam]))
        let who = await look(rooms, server, id, [at(a, "PA_1", "Sam", mail: word(a, in: id, invite: "code-1"))])
        XCTAssertEqual(who, [a])
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_2")])))
        return (rooms, call, server, page, id)
    }

    /// They come again with everything they have, and wait like anybody.
    private func waits(_ rooms: RoomsModel, _ server: Server, _ id: String, turn: Int = 0, _ why: String, file: StaticString = #filePath, line: UInt = #line) async {
        for mail in [nil, word(a, in: id, invite: "code-1", turn: turn), word(a, in: id, invite: "code-new", turn: turn)] {
            let who = await look(rooms, server, id, [at(a, "PA_9", "Sam", mail: mail)])
            XCTAssertEqual(who, [], why, file: file, line: line)
        }
    }

    func testTakenOffTheListNothingLetsThemInByItself() async throws {
        let (rooms, call, server, page, id) = try await known()
        await again(rooms, call, id, page)
        _ = await look(rooms, server, id, [])
        rooms.takeOff(try XCTUnwrap(rooms.find(id)?.room.members.first), from: id)
        XCTAssertTrue(rooms.find(id)?.room.members.isEmpty == true)
        await again(rooms, call, id, page)
        await waits(rooms, server, id, "Off the list")
        // Invited again, a new code of theirs works, and the old ones stay dead.
        XCTAssertTrue(rooms.mailLink(in: id, to: [sam]))
        await again(rooms, call, id, page)
        var who = await look(rooms, server, id, [at(a, "PA_5", "Sam", mail: word(a, in: id, invite: "code-1", turn: 0))])
        XCTAssertEqual(who, [], "The code from before")
        who = await look(rooms, server, id, [at(a, "PA_6", "Sam", mail: word(a, in: id, invite: "code-2", turn: 1))])
        XCTAssertEqual(who, [a])
        await leave(rooms, call)
    }

    /// Everybody with the long form of a link is the same one at the door, so whoever has it could read what somebody else is told there.
    func testByTheLongLinkEverybodyWaitsForAClick() async throws {
        let (rooms, call, server, page, id) = try await known()
        await again(rooms, call, id, page)
        let door = CallNames.door(id, try XCTUnwrap(rooms.find(id)?.room.link?.id))
        server.doors[door] = [at("guest-door", "PA_7", "Sam", keep: RoomLink.keep(a, room: id, secret: "secret"))]
        await rooms.lookAtDoor()
        XCTAssertEqual(try CallRoom.read(in: XCTUnwrap(rooms.folder(id)))?.link?.shared, true, "Kept in the room's file")
        // With Sam's name, and with an invite of theirs.
        await waits(rooms, server, id, "What was said at the shared door is worth no entry")
        XCTAssertTrue(rooms.waiting.contains { $0.id == a })
        rooms.letIn(a, visit: "PA_9")
        XCTAssertEqual(rooms.letting[a], "PA_9", "You still can")
        // A new link starts clean.
        rooms.newLink(in: id)
        XCTAssertNil(rooms.find(id)?.room.link?.shared)
        await leave(rooms, call)
    }

    func testATypedEmailChangesNobodysRow() async throws {
        let (rooms, call, server, page, id) = try await known()
        await again(rooms, call, id, page)
        // Sam comes back by the plain link, and types somebody else's address.
        let who = await look(rooms, server, id, [at(a, "PA_3", "Sam", mail: word(a, in: id, "alice@example.com"))])
        XCTAssertEqual(who, [a], "It is still Sam's browser")
        XCTAssertEqual(rooms.find(id)?.room.guest(a)?.email, sam)
        XCTAssertNil(rooms.find(id)?.room.person("alice@example.com"))
        await leave(rooms, call)
    }

    func testRemovedInOneBrowserTheyWaitInTheOther() async throws {
        let (rooms, call, server, page, id) = try await known()
        _ = await look(rooms, server, id, [at(b, "PB_1", "Sam", mail: word(b, in: id, invite: "code-2"))])
        XCTAssertEqual(rooms.find(id)?.room.guest(b)?.email, sam)
        call.remove(a)
        XCTAssertEqual(Set(rooms.find(id)?.room.refused ?? []), [a, b])
        await again(rooms, call, id, page)
        let who = await look(rooms, server, id, [at(b, "PB_2", "Sam")])
        XCTAssertEqual(who, [])
        await leave(rooms, call)
    }

    /// A pass they got a moment ago ends with the list and with the link.
    func testAPassEndsWithTheLinkAndTheList() async throws {
        for newLink in [true, false] {
            let (rooms, call, server, page, id, _) = try await inside()
            XCTAssertTrue(rooms.mailLink(in: id, to: [sam]))
            let who = await look(rooms, server, id, [at(a, "PA_1", "Sam", mail: word(a, in: id, invite: "code-1"))])
            XCTAssertEqual(who, [a])
            if newLink { rooms.newLink(in: id) } else { rooms.takeOff(try XCTUnwrap(rooms.find(id)?.room.members.first { $0.email == sam }), from: id) }
            page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: a, name: "Sam", visit: "PA_2")])))
            XCTAssertTrue(call.guests.isEmpty, newLink ? "A new link" : "Off the list")
            await leave(rooms, call)
        }
    }

    func testDeniedAtTheDoorTheyWaitFromThenOn() async throws {
        let (rooms, call, server, page, id) = try await known()
        await again(rooms, call, id, page)
        // Whoever Sam's mail was passed on to is turned away. That costs Sam nothing.
        _ = await look(rooms, server, id, [at(b, "PB_1", "Kim", mail: word(b, in: id, invite: "code-1"))])
        rooms.deny(b)
        XCTAssertEqual(rooms.find(id)?.room.refused, [b])
        XCTAssertEqual(rooms.find(id)?.room.person(sam)?.turn, 0)
        await again(rooms, call, id, page)
        var who = await look(rooms, server, id, [at(b, "PB_2", "Kim", mail: word(b, in: id, invite: "code-1")), at(a, "PA_3", "Sam")])
        XCTAssertEqual(who, [a])
        // Until you let them in yourself.
        rooms.letIn(b, visit: "PB_2")
        XCTAssertNil(rooms.find(id)?.room.refused)
        await again(rooms, call, id, page)
        who = await look(rooms, server, id, [at(b, "PB_3", "Kim")])
        XCTAssertEqual(who, [b])
        await leave(rooms, call)
    }

    func testRemovedFromTheCallTheyWait() async throws {
        let (rooms, call, server, page, id) = try await known()
        call.remove(a)
        XCTAssertEqual(rooms.find(id)?.room.refused, [a])
        XCTAssertEqual(rooms.find(id)?.room.person(sam)?.turn, 1, "The codes they were sent are done")
        await again(rooms, call, id, page)
        await waits(rooms, server, id, "Taken out")
        await leave(rooms, call)
    }

    func testANewLinkEndsEveryWayInByItself() async throws {
        let (rooms, call, server, page, id) = try await known()
        rooms.newLink(in: id)
        await again(rooms, call, id, page)
        await waits(rooms, server, id, "A new link, with the browser and the invite from before")
        await leave(rooms, call)
    }

    func testAClosedRoomLetsNobodyInAndOpenedAgainTheyWait() async throws {
        let (rooms, call, server, page, id) = try await known()
        await leave(rooms, call)
        rooms.close(id)
        var who = await look(rooms, server, id, [at(a, "PA_3", "Sam", mail: word(a, in: id, invite: "code-1"))])
        XCTAssertEqual(who, [])
        XCTAssertTrue(rooms.reopen(id))
        XCTAssertEqual(rooms.find(id)?.room.members.map(\.label), ["Sam"], "The same people")
        await again(rooms, call, id, page)
        await waits(rooms, server, id, "Opened again")
        who = await look(rooms, server, id, [at(a, "PA_4", "Sam", mail: word(a, in: id, invite: "code-2", turn: try XCTUnwrap(rooms.find(id)?.room.person(sam)?.turn)))])
        XCTAssertEqual(who, [a], "Invited again")
        await leave(rooms, call)
    }
}
