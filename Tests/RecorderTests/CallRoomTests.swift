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
        call.makePage = { _ in page = CallPage(files: folder); return page }
        let rooms = RoomsModel(call: call, library: library)
        rooms.read = { _ in nil }
        return (rooms, call, library, { page! }, asked)
    }

    private func knock(_ one: CallRoom.Invite, email: String? = nil, visit: String = "") -> CallKnock {
        CallKnock(id: one.guest, name: "Sam", proof: GuestEmail.proof(email ?? one.email, guest: one.guest), visit: visit)
    }

    func testTheStudioWakesTheCameraYouUse() {
        XCTAssertTrue(AppModel.shouldWake(chosen: "a", there: ["a", "b"], on: false, declined: false))
        XCTAssertFalse(AppModel.shouldWake(chosen: "a", there: ["a"], on: false, declined: true), "You turned it off")
        XCTAssertFalse(AppModel.shouldWake(chosen: "a", there: ["b"], on: false, declined: false), "Never another camera")
        XCTAssertFalse(AppModel.shouldWake(chosen: nil, there: ["b"], on: false, declined: false))
        XCTAssertFalse(AppModel.shouldWake(chosen: "a", there: ["a"], on: true, declined: false))
    }

    private func soon(_ what: () -> Bool) async throws { for _ in 0..<150 where !what() { try await Task.sleep(for: .milliseconds(20)) } }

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
        XCTAssertEqual(rooms.picked, second)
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
        XCTAssertEqual(Set(again.active.map(\.name)), ["Dana 2", "Room 1", "Room 2", "Room 3", "Lee"])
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
        rooms.picked = a
        XCTAssertFalse(call.isOn, "Selecting a room connects nothing")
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
        XCTAssertEqual(asked.paths, [], "Nobody comes in by themselves")
        rooms.letIn(sam.guest)
        try await soon { !asked.paths.isEmpty }
        XCTAssertEqual(asked.paths, ["UpdateParticipant"])
        XCTAssertNotNil(rooms.now?.room.invites.first?.joined)
        XCTAssertEqual(rooms.now?.room.invites.first?.name, "Sam")
        // In, then the connection drops and they are at the door again.
        page().onMessage?(.state(.init(room: .connected, guests: [.init(id: sam.guest, name: "Sam")])))
        XCTAssertTrue(rooms.letting.isEmpty)
        page().onMessage?(.state(.init(room: .connected, waiting: [knock(sam)])))
        try await soon { asked.paths.count == 2 }
        XCTAssertEqual(asked.paths, ["UpdateParticipant", "UpdateParticipant"], "Back in by themselves")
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
        try await soon { !asked.paths.isEmpty }
        XCTAssertEqual(asked.paths, ["RemoveParticipant"])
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
