import CryptoKit
import Foundation
import XCTest
@testable import Call

/// What your guest page's site seals for you, and the room's rules about who comes in. The fixed examples are the ones
/// the site's tests make (`Web/test/unit/seal.test.ts`).
final class DoorSealTests: XCTestCase {
    private let room = "oc-0123456789abcdef", identity = "guest-AQIDBAUGBwgJ", other = "guest-BQIDBAUGBwgJ", sam = "sam@example.com"
    private let fixed = "AAECAwQFBgcICQoL7c3NSXN9C5geznoFr7zqF_NXk9laMQGcjFNcJCcUiYnnKabZOL7H"

    func testTheKeyAndWhatTheSiteSealsAreTheSameOnBothSides() throws {
        XCTAssertEqual(DoorSeal.key("secret").withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }, "df5e2e9989a6beda356448682726c40468160cdcd2d3d36adb7ce8956641a1a3")
        let nonce = try AES.GCM.Nonce(data: Data((0..<12).map { UInt8($0) }))
        XCTAssertEqual(DoorSeal.seal(#"{"e":"sam@example.com"}"#, about: DoorSeal.about(room: room, identity: identity), secret: "secret", nonce: nonce), fixed)
        XCTAssertEqual(DoorMail(sealed: fixed, room: room, identity: identity, secret: "secret"), DoorMail(email: sam))
    }

    func testItOpensOnlyForThatPersonInThatRoomWholeWithTheSecret() {
        XCTAssertNil(DoorMail(sealed: fixed, room: room, identity: other, secret: "secret"), "Replayed by somebody else")
        XCTAssertNil(DoorMail(sealed: fixed, room: "oc-fedcba9876543210", identity: identity, secret: "secret"), "At another room")
        XCTAssertNil(DoorMail(sealed: fixed, room: room, identity: identity, secret: "another"))
        for i in fixed.indices {
            var changed = fixed
            changed.replaceSubrange(i...i, with: fixed[i] == "A" ? "B" : "A")
            XCTAssertNil(DoorMail(sealed: changed, room: room, identity: identity, secret: "secret"), changed)
        }
        for bad in [String(fixed.dropLast()), fixed + "A", "", String(repeating: "A", count: 701)] { XCTAssertNil(DoorMail(sealed: bad, room: room, identity: identity, secret: "secret"), bad) }
    }

    private func open(_ text: String) -> DoorMail? {
        DoorSeal.seal(text, about: DoorSeal.about(room: room, identity: identity), secret: "secret").flatMap { DoorMail(sealed: $0, room: room, identity: identity, secret: "secret") }
    }

    func testOnlyAWholeWordIsRead() {
        XCTAssertEqual(open(#"{"e":"Sam@Example.com","i":"code-1","t":2}"#), DoorMail(email: sam, invite: "code-1", turn: 2))
        for said in ["", "{", "{}", #"{"e":"sam"}"#, #"{"e":5}"#, #"{"e":"sam@example.com","i":"code-1"}"#, #"{"e":"sam@example.com","t":0}"#, #"{"e":"sam@example.com","i":"code-1","t":-1}"#, #"{"e":"sam@example.com","i":"\#(String(repeating: "c", count: 41))","t":0}"#] {
            XCTAssertNil(open(said), said)
        }
    }

    // MARK: The room's rules

    private func made() -> CallRoom {
        var r = CallRoom(id: room)
        r.replaceLink(with: .init())
        r.ask(sam, name: "Sam")
        return r
    }

    private func mail(_ invite: String? = "code-1", turn: Int = 0) -> DoorMail { DoorMail(email: sam, invite: invite, turn: invite.map { _ in turn }) }

    func testWhoComesInWithoutAClick() {
        var r = made()
        XCTAssertTrue(r.comesIn(identity, mail: mail()))
        XCTAssertFalse(r.comesIn(identity, mail: mail(nil)), "A typed address")
        XCTAssertFalse(r.comesIn(identity, mail: nil))
        XCTAssertFalse(r.comesIn(identity, mail: mail(turn: 1)), "A code of another time round")
        XCTAssertFalse(r.comesIn(identity, mail: DoorMail(email: "kim@example.com", invite: "code-1", turn: 0)), "Never asked")
        XCTAssertFalse(r.comesIn("guest-1", mail: mail()), "Not a name the site or the Mac gives")
        r.letIn(.init(identity: identity, name: "Sam", number: nil, email: sam, link: r.link?.id), invite: "code-1")
        XCTAssertTrue(r.comesIn(identity, mail: nil), "The same browser")
        XCTAssertTrue(r.comesIn(identity, mail: mail()), "And their own invite again")
        XCTAssertFalse(r.comesIn(other, mail: mail()), "A second browser with the code")
        XCTAssertTrue(r.comesIn(other, mail: mail("code-2")), "Another mail to the same person, not yet opened")

        var closed = r
        closed.state = .closed
        XCTAssertFalse(closed.comesIn(identity, mail: mail()))
        XCTAssertFalse(closed.comesIn(identity, mail: nil))

        var renewed = r
        renewed.replaceLink(with: .init())
        XCTAssertFalse(renewed.comesIn(identity, mail: nil), "A new link")
        XCTAssertFalse(renewed.comesIn(identity, mail: mail()))
        XCTAssertFalse(renewed.comesIn(other, mail: mail("code-2")))

        var expired = r
        expired.link?.until = Date(timeIntervalSince1970: 1)
        XCTAssertFalse(expired.comesIn(identity, mail: nil))

        var refused = r
        refused.refuse(identity)
        XCTAssertFalse(refused.comesIn(identity, mail: nil))
        XCTAssertFalse(refused.comesIn(identity, mail: mail()))
        XCTAssertFalse(refused.comesIn(other, mail: mail("code-2")), "The codes they were sent are done")

        var off = r
        let gone = off.takeOff(off.members[0])
        XCTAssertEqual(gone, [identity])
        XCTAssertTrue(off.members.isEmpty)
        for one in [nil, mail(), mail("code-2"), mail("code-2", turn: 1)] { XCTAssertFalse(off.comesIn(identity, mail: one), "\(String(describing: one))") }
        XCTAssertEqual(off.ask(sam), 1)
        XCTAssertFalse(off.comesIn(identity, mail: mail()), "The code from before")
        XCTAssertTrue(off.comesIn(identity, mail: mail("code-3", turn: 1)), "The new one")
    }

    // MARK: The file

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("door-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    /// What an OpenCam from before reads of a room, and writes back.
    private struct Before: Codable {
        struct Guest: Codable { var identity: String, name: String, number: Int?, joined: Date }
        var schema: String, id: String, made: Date, state: String, link: CallRoom.Link?, oldLinks: [String]?, invites: [CallRoom.Invite], guests: [Guest]?, chat: [CallRoom.Said]
    }

    func testAFileFromBeforeOpensAsItWasAndNothingNewIsAdded() throws {
        let folder = try folder(), file = folder.appendingPathComponent(CallRoom.fileName)
        let old = #"{"chat":[],"guests":[{"identity":"guest-AQIDBAUGBwgJ","joined":"2026-12-01T10:05:00Z","name":"Sam"}],"id":"oc-0123456789abcdef","invites":[],"link":{"id":"AQIDBAUG","made":"2026-12-01T10:00:00Z","until":"2030-01-01T00:00:00Z"},"made":"2026-12-01T10:00:00Z","schema":"freethecam.room/1","state":"active"}"#
        try Data(old.utf8).write(to: file)
        let room = try XCTUnwrap(CallRoom.read(in: folder))
        XCTAssertNil(room.people)
        XCTAssertNil(room.refused)
        XCTAssertEqual(room.members.map(\.label), ["Sam"], "Who was let in is on the list")
        XCTAssertFalse(room.comesIn(identity, mail: nil), "Let in before this was kept: they are asked about once more")
        try room.write(in: folder)
        let written = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        for word in ["\"people\"", "\"refused\"", "\"email\""] { XCTAssertFalse(written.contains(word), word) }
    }

    func testAnOlderOpenCamReadsTheNewFileAndWhatItDropsOnlyMakesThemWait() throws {
        let folder = try folder(), file = folder.appendingPathComponent(CallRoom.fileName)
        var room = made()
        room.letIn(.init(identity: identity, name: "Sam", number: nil, email: sam, link: room.link?.id), invite: "code-1")
        room.refuse(other)
        try room.write(in: folder)
        XCTAssertEqual(try CallRoom.read(in: folder), room)
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        (decoder.dateDecodingStrategy, encoder.dateEncodingStrategy) = (.iso8601, .iso8601)
        let before = try decoder.decode(Before.self, from: Data(contentsOf: file))
        XCTAssertEqual(before.guests?.map(\.name), ["Sam"])
        try encoder.encode(before).write(to: file)
        let back = try XCTUnwrap(CallRoom.read(in: folder))
        XCTAssertFalse(back.comesIn(identity, mail: nil))
        XCTAssertFalse(back.comesIn(identity, mail: mail()))
        XCTAssertFalse(back.comesIn(other, mail: mail("code-2")))
    }
}
