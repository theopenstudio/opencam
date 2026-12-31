import Foundation
import XCTest
@testable import Recorder
@testable import Call
@testable import Document

/// Rooms: what is on disk, who may come in, and that nothing recorded is ever lost by leaving, closing or deleting one.
@MainActor final class CallRoomTests: XCTestCase {
    private final class Asked { var paths: [String] = [] }

    private var root: URL!, saved: [String: Any?] = [:]
    private let keys = ["project", "projectBeforeRoom", "recordingsFolder"]

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("rooms-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for key in keys { saved[key] = UserDefaults.standard.object(forKey: key); UserDefaults.standard.removeObject(forKey: key) }
    }

    override func tearDown() async throws {
        for key in keys { UserDefaults.standard.set(saved[key] ?? nil, forKey: key) }
        try? FileManager.default.removeItem(at: root)
    }

    /// Rooms with a made-up call server. What it is asked is kept, and never sent.
    private func made(site: String = "https://guests.example.com") throws -> (RoomsModel, CallModel, TakeLibrary, () -> CallPage, Asked) {
        let call = CallModel(), library = TakeLibrary(root: root), asked = Asked(), folder = root.appendingPathComponent(".page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        var page: CallPage?
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: site) }
        (call.secret, call.hasSecret) = ({ "hush" }, { true })
        call.ask = { request in await MainActor.run { asked.paths.append(request.url?.lastPathComponent ?? "") } }
        call.limits.measure = { _ in nil }
        call.makePage = { _ in page = CallPage(files: folder); return page }
        let rooms = RoomsModel(call: call, library: library)
        rooms.read = { _ in nil }
        return (rooms, call, library, { page! }, asked)
    }

    private func knock(_ one: CallRoom.Invite, email: String? = nil, visit: String = "") -> CallKnock {
        CallKnock(id: one.guest, name: "Sam", proof: GuestEmail.proof(email ?? one.email, guest: one.guest), visit: visit)
    }

    func testClientHoursRoundTripAndRotateWithoutAnUnrestrictedFallback() throws {
        let (rooms, call, _, _, _) = try made()
        call.isAdded = { true }
        let hours = ClientHours(weekday: 2, start: 540, end: 600, zone: "America/New_York", expires: Int(Date().timeIntervalSince1970) + 86400)
        let id = try rooms.saveHours(hours, name: "Demo", editing: nil)
        let first = try XCTUnwrap(rooms.roomLink(id))
        XCTAssertTrue(first.contains("/j/B"))
        rooms.reload()
        XCTAssertEqual(rooms.find(id)?.room.hours, hours)
        XCTAssertEqual(rooms.roomLink(id), first)
        XCTAssertThrowsError(try rooms.add(email: "sam@example.com", name: "Sam", to: id))
        _ = try rooms.saveHours(hours, name: "Demo", editing: id)
        XCTAssertNotEqual(rooms.roomLink(id), first)
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "") }
        XCTAssertNil(rooms.roomLink(id))
        rooms.close(id)
        XCTAssertNil(rooms.roomLink(id))
    }

    func testClientTimeAndPointerValidation() throws {
        let hours = ClientHours(weekday: 2, start: 540, end: 600, zone: "America/New_York", expires: 1900000000)
        let code = RoomLink.Code(room: "oc-00112233445566ff", link: "AQIDBAUG", expires: 1827619200, host: "Sam", scheduled: true)
        let signed = try code.code(secret: "demo")
        XCTAssertEqual(try RoomLink.Code(code: signed, secret: "demo")?.code(secret: "demo"), signed)
        XCTAssertEqual(signed, "BAARIjNEVWb_AQIDBAUGbO9BgANTYW3iNEJCXISgndR49Ms")
        let formatter = ISO8601DateFormatter()
        func date(_ time: String) -> Date { formatter.date(from: time)! }
        XCTAssertNil(hours.deadline(date("2027-01-04T13:59:59Z")))
        XCTAssertEqual(hours.deadline(date("2027-01-04T14:59:10Z")), date("2027-01-04T15:00:00Z"))
        XCTAssertNil(hours.deadline(date("2027-01-04T15:00:00Z")))
        XCTAssertNotNil(hours.deadline(date("2027-07-05T13:00:00Z")))
        var point: [String: Any] = ["type": "point", "guest": "guest-demo", "visit": "abc", "share": "screen", "x": 0.5, "y": 0, "click": true]
        XCTAssertEqual(ToApp.read(point), .point(guest: "guest-demo", visit: "abc", share: "screen", x: 0.5, y: 0, click: true))
        XCTAssertEqual(GuestPointers.location(0.25, 0.75, in: CGSize(width: 1600, height: 900)), CGPoint(x: 400, y: 225))
        point["x"] = 1.1
        XCTAssertNil(ToApp.read(point))
    }

    func testTheStudioWakesTheCameraYouUse() {
        XCTAssertTrue(AppModel.shouldWake(chosen: "a", there: ["a", "b"], on: false, declined: false))
        XCTAssertFalse(AppModel.shouldWake(chosen: "a", there: ["a"], on: false, declined: true), "You turned it off")
        XCTAssertFalse(AppModel.shouldWake(chosen: "a", there: ["b"], on: false, declined: false), "Never another camera")
        XCTAssertFalse(AppModel.shouldWake(chosen: nil, there: ["b"], on: false, declined: false))
        XCTAssertFalse(AppModel.shouldWake(chosen: "a", there: ["a"], on: true, declined: false))
    }

    private func soon(_ what: () -> Bool) async throws { for _ in 0..<150 where !what() { try await Task.sleep(for: .milliseconds(20)) } }

    /// Into a room whose call has joined. `letIn`: guests who were let in already.
    private func inside(_ rooms: RoomsModel, _ call: CallModel, _ id: String, _ page: () -> CallPage, letIn: [String] = []) {
        rooms.enter(id)
        letIn.forEach { call.admit($0, visit: "PA_2") }
        page().onMessage?(.ready(version: ToApp.version))
    }

    /// The call server hands whoever is let in a new pass, which can be good for as long as their link was. A changed page can keep it,
    /// and come past the door with it. Two guests: the other one is in, and stays.
    func testAnOldPassNeverGetsAnybodyPastTheDoor() async throws {
        for how in ["never let in", "link ended", "link ended while they were in", "not on the list", "removed in this visit", "removed before", "let in before"] {
            let (rooms, call, _, page, asked) = try made()
            call.dropAfter = 0.1
            let id = try rooms.create("Podcast"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
            let past = CallGuest(id: how == "not on the list" ? CallNames.newGuest() : sam.guest, name: "Sam", visit: "PA_9"), stays = CallGuest(id: lee.guest, name: "Lee", visit: "PA_2")
            func letSamIn() {
                page().onMessage?(.state(.init(room: .connected, guests: [stays], waiting: [knock(sam, visit: "PA_1")])))
                rooms.letIn(sam.guest, visit: "PA_1")
                page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", visit: "PA_1"), stays])))
                XCTAssertEqual(call.guests.map(\.id), [sam.guest, lee.guest], how)
            }
            inside(rooms, call, id, page, letIn: [lee.guest])
            switch how {
            case "link ended": rooms.end(sam.guest, in: id)
            case "link ended while they were in": letSamIn(); rooms.end(sam.guest, in: id)
            case "removed in this visit": letSamIn(); call.remove(sam.guest)
            case "removed before", "let in before":
                letSamIn()
                if how == "removed before" { call.remove(sam.guest) }
                rooms.leave()
                call.leave()
                await call.settled()
                inside(rooms, call, id, page, letIn: [lee.guest])
            default: break
            }
            page().onMessage?(.state(.init(room: .connected, guests: [stays])))
            try await Task.sleep(for: .milliseconds(150))
            asked.paths = []
            page().onMessage?(.state(.init(room: .connected, guests: [past, stays])))
            XCTAssertEqual(call.guests.map(\.id), [lee.guest], how)
            XCTAssertEqual(call.shown, lee.guest, how)
            try await soon { asked.paths.contains("RemoveParticipant") }
            XCTAssertEqual(asked.paths.prefix(2), ["UpdateParticipant", "RemoveParticipant"], how)
            // Sent to the door, they ask like anybody. Only somebody with a working link gets as far as you, and nobody comes in by themselves.
            page().onMessage?(.state(.init(room: .connected, guests: [stays], waiting: [CallKnock(id: past.id, name: "Sam", proof: GuestEmail.proof("sam@example.com", guest: past.id), visit: "PA_10")])))
            XCTAssertEqual(rooms.waiting.map(\.id), ["never let in", "removed before", "let in before"].contains(how) ? [sam.guest] : [], how)
            XCTAssertTrue(rooms.letting.isEmpty, how)
            XCTAssertEqual(call.guests.map(\.id), [lee.guest], how)
            rooms.leave()
            call.leave()
            await call.settled()
        }
    }

    /// Being let in is for one visit. Out and back needs a click again, however they come back, and the other guest isn't touched.
    func testWhoeverComesBackIsAskedAboutAgain() async throws {
        for how in ["left first", "straight back", "never seen to leave", "with the pass they had"] {
            let (rooms, call, _, page, asked) = try made()
            let id = try rooms.create("Podcast"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
            let stays = CallGuest(id: lee.guest, name: "Lee", visit: "PA_2")
            inside(rooms, call, id, page, letIn: [lee.guest])
            page().onMessage?(.state(.init(room: .connected, guests: [stays], waiting: [knock(sam, visit: "PA_1")])))
            XCTAssertFalse(rooms.isBack(sam.guest), how)
            rooms.letIn(sam.guest, visit: "PA_1")
            page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", visit: "PA_1"), stays])))
            XCTAssertEqual(call.guests.map(\.id), [sam.guest, lee.guest], how)
            try await soon { asked.paths.count == 2 }
            asked.paths = []
            if how == "left first" { page().onMessage?(.state(.init(room: .connected, guests: [stays]))) }
            if how == "never seen to leave" || how == "with the pass they had" {
                // The same name, another visit, with full access: out at once.
                page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", visit: "PA_3"), stays])))
                XCTAssertEqual(call.guests.map(\.id), [lee.guest], how)
                try await soon { asked.paths.count == 2 }
                XCTAssertEqual(asked.paths, ["UpdateParticipant", "RemoveParticipant"], how)
            }
            page().onMessage?(.state(.init(room: .connected, guests: [stays], waiting: [knock(sam, visit: "PA_4")])))
            XCTAssertEqual(call.guests.map(\.id), [lee.guest], how)
            XCTAssertEqual(rooms.waiting.map(\.id), [sam.guest], how)
            XCTAssertTrue(rooms.isBack(sam.guest), how)
            XCTAssertTrue(rooms.letting.isEmpty, "\(how): nobody was let in without a click")
            XCTAssertEqual(call.letIn, [lee.guest: "PA_2"], how)
            // One click, and they are in.
            rooms.letIn(sam.guest, visit: "PA_4")
            page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", visit: "PA_4"), stays])))
            XCTAssertEqual(call.guests.map(\.id), [sam.guest, lee.guest], how)
            rooms.leave()
            call.leave()
            await call.settled()
        }
    }

    /// The card can be a moment behind: the click was for who was there.
    func testALateClickLetsInNobodyNewer() async throws {
        let (rooms, call, _, page, asked) = try made()
        let id = try rooms.create("Podcast"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        inside(rooms, call, id, page)
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, visit: "PA_1")])))
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, visit: "PA_2")])))
        rooms.letIn(sam.guest, visit: "PA_1")
        XCTAssertTrue(call.letIn.isEmpty)
        XCTAssertTrue(rooms.letting.isEmpty)
        // Clicked in time, and a newer one is there when the server hears it: held back again, and asked about.
        rooms.letIn(sam.guest, visit: "PA_2")
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, visit: "PA_3")])))
        XCTAssertTrue(call.letIn.isEmpty)
        XCTAssertTrue(rooms.letting.isEmpty)
        XCTAssertEqual(rooms.waiting.map(\.visit), ["PA_3"])
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", visit: "PA_3")])))
        XCTAssertTrue(call.guests.isEmpty)
        try await soon { asked.paths.last == "RemoveParticipant" }
        XCTAssertEqual(asked.paths.last, "RemoveParticipant")
        rooms.leave()
        call.leave()
        await call.settled()
    }

    /// A short drop that is picked up again is the same visit, and so is everybody's when only your connection drops.
    func testTheSameVisitNeedsNoClick() async throws {
        let (rooms, call, _, page, asked) = try made()
        let id = try rooms.create("Podcast"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        inside(rooms, call, id, page)
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, visit: "PA_1")])))
        rooms.letIn(sam.guest, visit: "PA_1")
        let here = CallState(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", visit: "PA_1")])
        page().onMessage?(.state(here))
        try await soon { asked.paths.count == 2 }
        // Theirs, picked up.
        page().onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: sam.guest, name: "Sam", quality: "poor", visit: "PA_1")])))
        page().onMessage?(.state(here))
        XCTAssertEqual(call.guests.map(\.id), [sam.guest])
        // Yours: the list is empty for a moment.
        page().onMessage?(.state(.init(room: .reconnecting)))
        page().onMessage?(.state(.init(room: .connected)))
        page().onMessage?(.state(here))
        XCTAssertEqual(call.guests.map(\.id), [sam.guest])
        // Your page starts over, and is told again who is in.
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connecting)))
        page().onMessage?(.state(here))
        XCTAssertEqual(call.guests.map(\.id), [sam.guest])
        XCTAssertEqual(call.letIn, [sam.guest: "PA_1"])
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(asked.paths, ["UpdateParticipant", "UpdateParticipant"], "Held back at the door, and let in once")
        rooms.leave()
        call.leave()
        await call.settled()
    }

    // MARK: Emails

    func testTheEmailIsComparedTheWayThePageDoes() {
        XCTAssertEqual(GuestEmail.clean("  Sam@Example.COM "), "sam@example.com")
        for odd in ["", "sam", "sam@", "sam@example", "a b@example.com", "sam@example.com, lee@example.com", "<sam@example.com>", String(repeating: "a", count: 250) + "@example.com"] { XCTAssertNil(GuestEmail.clean(odd), odd) }
        // The same as in Web/test/unit/email.test.ts.
        XCTAssertEqual(GuestEmail.check("Sam@example.com", guest: "guest-abcdEFGH"), "e383")
        XCTAssertEqual(GuestEmail.proof("sam@example.com ", guest: "guest-abcdEFGH"), "DfyszwT9oXRCeqkbnF1EmZLcF3FLVqcGHvnyMjt2YPc")
    }

    func testOnlyTheRightEmailWithAWorkingLinkInAnOpenRoomMayAsk() {
        var room = CallRoom()
        let one = CallRoom.Invite(email: "sam@example.com", name: "Sam")
        room.invites = [one]
        let proof = GuestEmail.proof("sam@example.com", guest: one.guest)
        XCTAssertTrue(room.knows(one.guest, proof: proof))
        XCTAssertFalse(room.knows(one.guest, proof: GuestEmail.proof("lee@example.com", guest: one.guest)))
        XCTAssertFalse(room.knows(one.guest, proof: ""))
        XCTAssertFalse(room.knows("guest-somebody", proof: proof))
        XCTAssertFalse(room.knows(one.guest, proof: proof, now: one.until))
        room.invites[0].ended = Date()
        XCTAssertFalse(room.knows(one.guest, proof: proof))
        room.invites[0].ended = nil
        room.state = .closed
        XCTAssertFalse(room.knows(one.guest, proof: proof))
    }

    // MARK: On disk

    func testARoomIsReadBackAndABrokenOneIsLeftAlone() throws {
        var room = CallRoom()
        room.invites = [.init(email: "Sam@Example.com", name: " Sam ")]
        room.chat = [.init(at: Date(timeIntervalSince1970: 1_800_000_000), from: "guest-a", to: nil, name: "Sam", text: "Hi", only: true)]
        XCTAssertNil(try CallRoom.read(in: root))
        try room.write(in: root)
        XCTAssertEqual(try CallRoom.read(in: root), room)
        let file = root.appendingPathComponent(CallRoom.fileName)
        try Data("{".utf8).write(to: file)
        XCTAssertThrowsError(try CallRoom.read(in: root))
        XCTAssertEqual(try Data(contentsOf: file), Data("{".utf8))
    }

    func testARoomIsAProjectAndASixthHasToWait() throws {
        let (rooms, _, library, _, _) = try made()
        let first = try rooms.create("Dana"), second = try rooms.create("Dana")
        XCTAssertEqual([first, second].map { rooms.find($0)?.name }, ["Dana", "Dana 2"], "Never the other one's folder")
        XCTAssertNil(library.current, "Making a room doesn't move where takes go")
        for _ in 0..<3 { try rooms.create() }
        XCTAssertEqual(rooms.active.count, 5)
        XCTAssertThrowsError(try rooms.create("Lee"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Package.url("Lee", in: root).path))
        rooms.close(first)
        XCTAssertNoThrow(try rooms.create("Lee"))
        // As the next start finds them.
        let again = try made().0
        again.reload()
        XCTAssertEqual(Set(again.active.map(\.name)), ["Dana 2", "Studio", "My Studio", "Recording Studio", "Lee"])
        XCTAssertEqual(again.closed.map(\.name), ["Dana"])
    }

    func testClosingAndDeletingKeepEveryFile() async throws {
        let (rooms, _, _, _, asked) = try made()
        let id = try rooms.create("Dana"), take = Package.url("Dana", in: root).appendingPathComponent("media/REC_1.mov")
        try Data([1, 2, 3]).write(to: take)
        rooms.close(id)
        XCTAssertEqual(try CallRoom.read(in: Package.url("Dana", in: root))?.state, .closed)
        try await soon { asked.paths.count == 2 }
        XCTAssertEqual(asked.paths, ["UpdateRoomMetadata", "DeleteRoom"])
        rooms.delete(id)
        XCTAssertTrue(rooms.active.isEmpty && rooms.closed.isEmpty)
        XCTAssertEqual(try Data(contentsOf: take), Data([1, 2, 3]))
        XCTAssertEqual(try CallRoom.read(in: Package.url("Dana", in: root))?.state, .deleted, "So its links go on saying it's closed")
    }

    // MARK: In and out

    func testEnteringPutsTakesInTheRoomAndLeavingPutsThemBack() async throws {
        let (rooms, call, library, _, asked) = try made()
        try library.addProject("Mine")
        let a = try rooms.create("Dana"), b = try rooms.create("Lee")
        XCTAssertFalse(call.isOn, "Making a room connects nothing")
        XCTAssertNil(rooms.here)
        rooms.enter(a)
        XCTAssertEqual(call.room, a)
        XCTAssertEqual(library.current, "Dana")
        rooms.leave()
        XCTAssertEqual(library.current, "Mine")
        XCTAssertNil(rooms.here)
        XCTAssertEqual(rooms.find(a)?.room.state, .active)
        rooms.enter(b)
        XCTAssertEqual(call.room, b)
        rooms.leave()
        XCTAssertEqual(library.current, "Mine")
        XCTAssertFalse(asked.paths.contains("UpdateRoomMetadata"), "Only a closed room is marked closed")
        // OpenCam stopped inside the room.
        rooms.enter(a)
        let next = TakeLibrary(root: root)
        XCTAssertEqual(next.current, "Dana")
        _ = RoomsModel(call: CallModel(), library: next)
        XCTAssertEqual(next.current, "Mine")
        rooms.leave()
    }

    func testWithoutACallServerARoomStillRecords() throws {
        let (rooms, call, library, _, _) = try made()
        call.hasSecret = { false }
        let id = try rooms.create("Solo")
        rooms.enter(id)
        XCTAssertEqual(rooms.here, id)
        XCTAssertEqual(library.current, "Solo")
        XCTAssertFalse(call.isOn)
        rooms.leave()
        XCTAssertNil(rooms.here)
    }

    // MARK: Guest calls off

    /// The store the app would have on a Mac that never had OpenCam, with settings of the test's own.
    private func newMac() -> (AddOnStore, () -> Void) {
        let suite = "new-mac-" + UUID().uuidString, settings = UserDefaults(suiteName: suite)!, was = AddOnStore.shared
        FirstOpen.decide(settings, [])
        AddOnStore.shared = AddOnStore(settings: settings)
        return (AddOnStore.shared, { AddOnStore.shared = was; settings.removePersistentDomain(forName: suite) })
    }

    func testWithCallsOffTheStudioWorksAloneAndNoKeyIsAskedFor() async throws {
        let (_, back) = newMac(); defer { back() }
        let (rooms, call, library, _, asked) = try made()
        var read = 0
        (call.secret, call.hasSecret) = ({ read += 1; return "hush" }, { read += 1; return true })
        call.makePage = { _ in XCTFail("no call"); return nil }
        rooms.read = { _ in XCTFail("nothing goes out"); return nil }
        let id = try rooms.create("Solo"), other = try rooms.create("Dana"), one = try rooms.add(email: "dana@example.com", name: "Dana", to: other)
        rooms.enter(id)
        XCTAssertEqual(rooms.here, id)
        XCTAssertEqual(library.current, "Solo")
        XCTAssertFalse(call.isOn)
        await rooms.look()
        XCTAssertNil(rooms.link(one.guest, in: other))
        rooms.leave()
        rooms.close(other)
        XCTAssertEqual(read, 0)
        XCTAssertEqual(asked.paths, [])
        XCTAssertEqual(call.missing, "Guest calls are off. Turn them on in Settings, Add-ons.")
        XCTAssertEqual(rooms.find(other)?.room.invites.map(\.guest), [one.guest], "who was invited stays")
    }

    /// Invite's button does what `AddOnOffer` does: turns them on. The room you are in gets its call, and the invite form its fields.
    func testTurningThemOnFromInvite() throws {
        let (store, back) = newMac(); defer { back() }
        let (rooms, call, _, _, _) = try made()
        let id = try rooms.create("Dana")
        rooms.enter(id)
        XCTAssertNotNil(call.missing)
        store.add(.clearVoice).cancel()
        XCTAssertFalse(call.isOn, "another add-on changes nothing here")
        store.add(.calls)
        XCTAssertNil(call.missing)
        XCTAssertTrue(call.isOn)
        XCTAssertEqual(call.room, id)
        rooms.leave()
        call.leave()
    }

    // MARK: Invites and the door

    func testTheSamePersonKeepsTheirLinkAndTheMailIsOnlyOpened() throws {
        let (rooms, _, _, _, _) = try made()
        let id = try rooms.create("Dana"), one = try rooms.add(email: "Dana@Example.com", name: "Dana", to: id)
        XCTAssertEqual(try rooms.add(email: " dana@example.com", name: "", to: id).guest, one.guest)
        XCTAssertThrowsError(try rooms.add(email: "dana", name: "", to: id))
        let link = try XCTUnwrap(rooms.link(one.guest, in: id))
        rooms.reload()
        XCTAssertEqual(rooms.link(one.guest, in: id), link, "Also after it was read from disk")
        var opened: [URL] = []
        rooms.openMail = { opened.append($0); return true }
        rooms.mail(one.guest, in: id)
        XCTAssertEqual(opened.count, 1)
        XCTAssertTrue(opened[0].absoluteString.hasPrefix("mailto:dana%40example.com?") || opened[0].absoluteString.hasPrefix("mailto:dana@example.com?"), opened[0].absoluteString)
        rooms.end(one.guest, in: id)
        XCTAssertNotEqual(try rooms.add(email: "dana@example.com", name: "", to: id).guest, one.guest, "An ended link stays ended")
    }

    func testWhoWaitsIsShownAndLetInOnlyByYou() async throws {
        let (rooms, call, _, page, asked) = try made()
        let id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "", to: id)
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connected, waiting: [CallKnock(id: sam.guest, name: "Sam", proof: "")])))
        XCTAssertTrue(rooms.waiting.isEmpty, "Their page hasn't said the email yet")
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam)])))
        XCTAssertEqual(rooms.waiting.map(\.id), [sam.guest])
        try await soon { !asked.paths.isEmpty }
        XCTAssertEqual(asked.paths, ["UpdateParticipant"], "Held back. Nobody comes in by themselves")
        XCTAssertTrue(call.letIn.isEmpty)
        rooms.letIn(sam.guest, visit: call.state.waiting.first { $0.id == sam.guest }?.visit ?? "none")
        try await soon { asked.paths.count == 2 }
        XCTAssertEqual(asked.paths, ["UpdateParticipant", "UpdateParticipant"])
        XCTAssertNotNil(rooms.now?.room.invites.first?.joined)
        XCTAssertEqual(rooms.now?.room.invites.first?.name, "Sam")
        // In, then the connection drops and they are at the door again.
        page().onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
        XCTAssertTrue(rooms.letting.isEmpty)
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, visit: "PA_2")])))
        try await soon { asked.paths.count == 3 }
        XCTAssertEqual(asked.paths, ["UpdateParticipant", "UpdateParticipant", "UpdateParticipant"], "Held back again")
        XCTAssertTrue(call.letIn.isEmpty, "Nobody comes back by themselves")
        XCTAssertTrue(rooms.letting.isEmpty)
        XCTAssertEqual(rooms.waiting.map(\.id), [sam.guest])
        call.leave()
        rooms.leave()
    }

    func testTheWrongEmailIsSentAwayAndDenyAsksNothingOfTheirLink() async throws {
        let (rooms, _, _, page, asked) = try made()
        let id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, email: "else@example.com")])))
        XCTAssertTrue(rooms.waiting.isEmpty)
        try await soon { asked.paths.count == 2 }
        XCTAssertEqual(asked.paths, ["UpdateParticipant", "RemoveParticipant"])
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(lee)])))
        XCTAssertEqual(rooms.waiting.count, 1)
        rooms.deny(lee.guest)
        XCTAssertTrue(rooms.waiting.isEmpty)
        page().onMessage?(.state(.init(room: .connected)))
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(lee)])))
        XCTAssertEqual(rooms.waiting.count, 1, "They can ask again")
        // Back so fast that nothing says they were gone.
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(lee, visit: "PA_1")])))
        rooms.deny(lee.guest)
        XCTAssertTrue(rooms.waiting.isEmpty)
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(lee, visit: "PA_2")])))
        XCTAssertEqual(rooms.waiting.count, 1)
        rooms.leave()
    }

    // MARK: The other rooms

    func testTheLobbySaysWhoWaitsAndWhoIsIn() async throws {
        let (rooms, _, _, _, _) = try made()
        let id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        let proof = GuestEmail.proof("sam@example.com", guest: sam.guest)
        rooms.read = { request in
            switch request.url?.lastPathComponent {
            case "ListRooms": return Data(#"{"rooms":[{"name":"\#(id)"},{"name":"something else"}]}"#.utf8)
            case "ListParticipants": return Data("""
                {"participants":[{"identity":"host","permission":{"can_subscribe":true}},{"identity":"guest-lee","name":"Lee","permission":{"can_subscribe":true}},
                {"identity":"\(sam.guest)","name":"Sam","attributes":{"proof":"\(proof)"},"permission":{"can_publish":true}},{"identity":"guest-odd","name":"Odd","attributes":{"proof":"x"}}]}
                """.utf8)
            default: return nil
            }
        }
        await rooms.look()
        XCTAssertEqual(rooms.others[id]?.inside, 1)
        XCTAssertEqual(rooms.others[id]?.waiting.map(\.name), ["Sam"], "Only who is on the room's list")
        XCTAssertEqual(rooms.waitingElsewhere, 1)
    }

    /// The count of a room you aren't in: nothing while nobody knows, and none only where the server said so.
    func testTheCountOfAnotherRoomIsKnownOrNothing() async throws {
        let (rooms, _, _, _, _) = try made()
        let id = try rooms.create("Dana"), quiet = try rooms.create("Lee")
        _ = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
        let other = try XCTUnwrap(rooms.find(id))
        XCTAssertNil(rooms.inside(other), "Not asked yet")
        XCTAssertEqual(rooms.inside(try XCTUnwrap(rooms.find(quiet))), 0, "Nobody has a way into this one")
        // Nobody is in it, so the server has no such room.
        rooms.read = { _ in Data(#"{"rooms":[]}"#.utf8) }
        await rooms.look()
        XCTAssertEqual(rooms.inside(other), 0)
        // It is there, but who is in it isn't answered.
        rooms.read = { $0.url?.lastPathComponent == "ListRooms" ? Data(#"{"rooms":[{"name":"\#(id)"}]}"#.utf8) : nil }
        await rooms.look()
        XCTAssertNil(rooms.inside(other))
        rooms.read = { request in
            Data((request.url?.lastPathComponent == "ListRooms" ? #"{"rooms":[{"name":"\#(id)"}]}"# : #"{"participants":[{"identity":"guest-lee","permission":{"can_subscribe":true}}]}"#).utf8)
        }
        await rooms.look()
        XCTAssertEqual(rooms.inside(other), 1)
        XCTAssertEqual(rooms.live.map(\.id), [id])
        rooms.read = { _ in nil }
        await rooms.look()
        XCTAssertNil(rooms.inside(other), "No answer, so an old number isn't shown")
        XCTAssertTrue(rooms.live.isEmpty)
    }

    func testWhoIsAtTheDoorOrInIsNotListedAsInvited() throws {
        let (rooms, call, _, page, _) = try made()
        let id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
        _ = try rooms.add(email: "kim@example.com", name: "Kim", to: id)
        inside(rooms, call, id, page, letIn: [sam.guest])
        page().onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam", visit: "PA_2")], waiting: [knock(lee)])))
        XCTAssertEqual(rooms.waiting.map(\.id), [lee.guest])
        let listed = RoomWords.invited(try XCTUnwrap(rooms.now).room.members, isIn: rooms.isIn, atDoor: rooms.isAtDoor)
        XCTAssertEqual(listed.map(\.name), ["Kim"])
        XCTAssertEqual(rooms.inside(try XCTUnwrap(rooms.now)), 2, "You and Sam")
        call.leave()
        rooms.leave()
    }

    func testTheChatStaysInTheRoom() throws {
        let (rooms, call, _, page, _) = try made()
        let id = try rooms.create("Dana")
        rooms.enter(id)
        page().onMessage?(.ready(version: ToApp.version))
        _ = call.chat.say("Hello", as: "Ariel")
        rooms.leave()
        let other = try rooms.create("Lee")
        rooms.enter(other)
        XCTAssertTrue(call.chat.lines.isEmpty)
        rooms.leave()
        rooms.enter(id)
        XCTAssertEqual(call.chat.lines.map(\.text), ["Hello"])
        XCTAssertEqual(call.chat.unread, 0)
        rooms.leave()
    }

    // MARK: The session log

    private func kinds(_ rooms: RoomsModel, _ id: String) -> [String] { rooms.find(id)?.room.events?.map(\.kind) ?? [] }

    func testTheLogHasWhoCameAndWhatWasRecorded() async throws {
        let (rooms, call, library, page, _) = try made()
        let id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
        var shares = true
        rooms.sharesScreen = { shares }
        rooms.enter(id)
        shares = false
        rooms.screenChanged()
        rooms.screenChanged()
        page().onMessage?(.ready(version: ToApp.version))
        let wrong = knock(lee, email: "else@example.com", visit: "PA_1")
        for _ in 0..<3 { page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, visit: "PA_2"), wrong]))) }
        rooms.letIn(sam.guest, visit: call.state.waiting.first { $0.id == sam.guest }?.visit ?? "none")
        for quality in ["good", "poor", "poor", "good"] { page().onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam", quality: quality, visit: "PA_2")]))) }
        rooms.rolls("REC_1"); rooms.rolls("REC_1"); rooms.paused(); rooms.paused(); rooms.rolls("REC_1"); rooms.stopped(thrown: false); rooms.stopped(thrown: false)
        // Their connection drops, and they ask again.
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam, visit: "PA_3")])))
        rooms.letIn(sam.guest, visit: "PA_3")
        page().onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam", visit: "PA_3")])))
        // Yours drops: nobody left.
        page().onMessage?(.state(.init(room: .reconnecting)))
        page().onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam", visit: "PA_3")])))
        call.onArrived(id, sam.guest, "REC_1", false)
        call.onArrived(id, sam.guest, "REC_1", false)
        call.onArrived(id, sam.guest, "REC_1", true)
        rooms.leave()
        call.leave()
        XCTAssertEqual(kinds(rooms, id), ["entered", "screen_on", "screen_off", "asked", "turned_away", "let_in", "joined", "weak", "record", "pause", "resume", "stop", "left", "asked", "let_in", "reconnected", "reconnected", "missing", "arrived", "exited", "left"])
        let folder = Package.url("Dana", in: library.root), saved = try XCTUnwrap(CallRoom.read(in: folder))
        XCTAssertEqual(saved.events, rooms.find(id)?.room.events, "Read back as it was")
        let text = try String(contentsOf: folder.appendingPathComponent(CallRoom.fileName), encoding: .utf8)
        for secret in ["hush", GuestEmail.proof("sam@example.com", guest: sam.guest), "calls.example.com"] { XCTAssertFalse(text.contains(secret)) }
        let lines = SessionLog.days(saved) { $0 == "REC_1" ? "Our talk" : $0 }.flatMap(\.lines)
        XCTAssertEqual(lines.count, 21)
        XCTAssertEqual(lines[4].text, "Sam was turned away: not the email you invited")
        XCTAssertEqual(lines[8].text, "Recording started: Our talk")
        XCTAssertEqual(lines.filter(\.care).count, 2)
        // It only grows.
        rooms.enter(id)
        rooms.close(id)
        XCTAssertEqual(Array(kinds(rooms, id).prefix(21)), saved.events?.map(\.kind))
        XCTAssertEqual(kinds(rooms, id).suffix(3), ["entered", "closed", "exited"])
    }

    func testTheLogDoesNotSayWhatDidNotHappen() async throws {
        let (rooms, call, _, page, _) = try made()
        let id = try rooms.create("Dana"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id), lee = try rooms.add(email: "lee@example.com", name: "Lee", to: id)
        rooms.holdFor = 0.3
        rooms.sharesScreen = { true }
        rooms.enter(id)
        [sam, lee].forEach { call.admit($0.guest) }
        page().onMessage?(.ready(version: ToApp.version))
        let two: [CallGuest] = [.init(id: sam.guest, name: "Sam"), .init(id: lee.guest, name: "Lee")]
        page().onMessage?(.state(.init(room: .connected, guests: two)))
        // The page starts over: nobody is on its list at first, Sam is there again soon, and Lee is not.
        page().onMessage?(.state(.init(room: .connecting)))
        page().onMessage?(.state(.init(room: .connected)))
        page().onMessage?(.state(.init(room: .connected, guests: [two[0]])))
        XCTAssertEqual(kinds(rooms, id), ["entered", "screen_on", "joined", "joined", "reconnected"])
        try await soon { self.kinds(rooms, id).last == "left" }
        XCTAssertEqual(rooms.find(id)?.room.events?.last?.who, lee.guest)
        // Lee is back at the door, twice, and then the link is ended.
        page().onMessage?(.state(.init(room: .connected, guests: [two[0]], waiting: [knock(lee, visit: "PA_1")])))
        page().onMessage?(.state(.init(room: .connected, guests: [two[0]], waiting: [knock(lee, visit: "PA_2")])))
        rooms.end(lee.guest, in: id)
        page().onMessage?(.state(.init(room: .connected, guests: [two[0]], waiting: [knock(lee, visit: "PA_2")])))
        rooms.leave()
        call.leave()
        XCTAssertEqual(kinds(rooms, id), ["entered", "screen_on", "joined", "joined", "reconnected", "left", "asked", "turned_away", "screen_off", "exited", "left"])
        XCTAssertEqual(rooms.find(id)?.room.events?.first { $0.kind == "turned_away" }?.why, "link")
    }

    func testARoomFromBeforeTheLogIsReadAndANewerKindIsKept() throws {
        var room = CallRoom()
        try room.write(in: root)
        XCTAssertFalse(try String(contentsOf: root.appendingPathComponent(CallRoom.fileName), encoding: .utf8).contains("events"))
        XCTAssertNil(try XCTUnwrap(CallRoom.read(in: root)).events)
        room.add(.init(.entered))
        try room.write(in: root)
        let file = root.appendingPathComponent(CallRoom.fileName), text = try String(contentsOf: file, encoding: .utf8)
        try Data(text.replacingOccurrences(of: "\"entered\"", with: "\"danced_away\"").utf8).write(to: file)
        let read = try XCTUnwrap(CallRoom.read(in: root))
        XCTAssertEqual(read.events?.map(\.kind), ["danced_away"])
        XCTAssertEqual(SessionLog.days(read) { $0 }.first?.lines.first?.text, "Danced Away")
        for kind in CallRoom.Event.Kind.allCases { XCTAssertFalse(SessionLog.words(.init(kind), in: room) { $0 }.isEmpty) }
    }

    /// All of it, pieces and their end, and then only some of it when the call is over.
    func testTheLogSaysWhetherAGuestsRecordingIsAllHere() async throws {
        for whole in [true, false] {
            let (rooms, call, library, page, _) = try made()
            let id = try rooms.create(whole ? "Whole" : "Part"), sam = try rooms.add(email: "sam@example.com", name: "Sam", to: id)
            rooms.enter(id)
            call.admit(sam.guest)
            page().onMessage?(.ready(version: ToApp.version))
            page().onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
            let movie = Package.url(whole ? "Whole" : "Part", in: library.root).appendingPathComponent("media/REC_1.mov")
            call.takeStarted("REC_1", movie: movie)
            call.partStarted("REC_1", at: 0)
            page().onMessage?(.guestRecording(.init(guest: sam.guest, take: "REC_1", part: 0, segment: 0, at: 1, error: 1, mime: "video/mp4", width: 1280, height: 720)))
            page().onMessage?(.piece(.init(kind: .full, guest: sam.guest, take: "REC_1", part: 0, segment: 0, seq: 0, final: false, mime: "video/mp4", at: 1, data: Data("not a movie".utf8))))
            call.takeFinished("REC_1", length: 3, thrown: false)
            await call.settled()
            XCTAssertFalse(kinds(rooms, id).contains("arrived"))
            if whole {
                page().onMessage?(.piece(.init(kind: .full, guest: sam.guest, take: "REC_1", part: 0, segment: 0, seq: 1, final: true, at: 1, data: Data())))
                for _ in 0..<150 where !kinds(rooms, id).contains("arrived") { try await Task.sleep(for: .milliseconds(20)); await call.settled() }
            }
            rooms.leave()
            call.leave()
            await call.settled()
            XCTAssertEqual(kinds(rooms, id).filter { ["arrived", "missing"].contains($0) }, [whole ? "arrived" : "missing"])
            XCTAssertEqual(rooms.find(id)?.room.events?.last { $0.take != nil }?.who, sam.guest)
        }
    }

    /// A take whose files were moved or thrown away outside OpenCam isn't listed, and clicking one that still shows breaks nothing.
    func testATakeWithoutItsFilesIsGoneFromTheList() async throws {
        let library = TakeLibrary(root: root)
        try library.addProject("Dana", open: false)
        let movie = Package.url("Dana", in: root).appendingPathComponent("media/REC_20261224_120000.mov")
        try Data([1]).write(to: movie)
        library.reload()
        try await soon { library.takes.count == 1 }
        let take = try XCTUnwrap(library.takes.first)
        try FileManager.default.removeItem(at: movie)
        let model = AppModel.shared
        model.openEditor(take)
        XCTAssertNil(model.edit)
        library.reload()
        try await soon { library.takes.isEmpty }
        XCTAssertTrue(library.takes.isEmpty)
    }
}
