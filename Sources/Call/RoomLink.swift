import CryptoKit
import Foundation

/// A room's own link: one for everybody, and whoever opens it waits until you let them in.
/// Who waits is in a waiting room of its own on the call server, the door, and never in the call.
/// Byte for byte what `Web/src/server` makes; both are tested against the same examples.
package enum RoomLink {
    /// What a short link carries, `https://<site>/j/<code>`: laid out and signed as `InviteCode`, with 3 in front and the link's id where the guest was.
    package struct Code: Equatable {
        package var room: String
        /// The link's id: 6 random bytes, as 8 letters.
        package var link: String
        /// Seconds since 1970.
        package var expires: UInt32
        /// Shown to the guest. Can be empty.
        package var host: String
        package let scheduled: Bool

        package init(room: String, link: String, expires: UInt32, host: String, scheduled: Bool = false) {
            self.scheduled = scheduled
            (self.room, self.link, self.expires, self.host) = (room, link, expires, host)
        }

        package static let version: UInt8 = 3

        package func code(secret: String) throws -> String {
            guard let id = CallNames.linkBytes(link) else { throw InviteCode.Problem.guest }
            return try InviteCode.seal(scheduled ? 4 : Self.version, room: room, id: id, expires: expires, host: host, mark: [], secret: secret)
        }

        /// nil unless it is whole, for a room, and signed with this secret. Whether it has expired is for the caller.
        package init?(code: String, secret: String) {
            guard let said = InviteCode.open(code, secret: secret), said.version == Self.version || said.version == 4, said.mark.isEmpty else { return nil }
            scheduled = said.version == 4
            (room, link, expires, host) = (said.room, Base64URL.encode(said.id), said.expires, said.host)
        }
    }

    /// `<page>#v=3&u=<server>&t=<door pass>&h=<name>&r=<room>`, for whoever has no guest page of their own.
    package static func long(page: String, server: String, token: String, host: String, room: String) -> String {
        let name = CallLink.shortName(host)
        return CallLink.make(page, [("v", "3"), ("u", server), ("t", token)] + (name.isEmpty ? [] : [("h", name)]) + [("r", room)])
    }

    // MARK: Keep

    /// What lets a browser be the same guest again, after New Link too. It lets nobody in by itself: `CallRoom.comesIn` decides that.
    package static func keep(_ guest: String, room: String, secret: String) -> String {
        guest + "." + Base64URL.encode(Data(mac(guest, room, secret)).prefix(16))
    }

    /// The guest a `keep` is for. nil: it isn't one of this room's.
    package static func guest(keep: String, room: String, secret: String) -> String? {
        let parts = keep.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard keep.utf8.count <= 80, parts.count == 2, CallNames.isVisitor(parts[0]), let said = Base64URL.decode(parts[1]), said.count == 16 else { return nil }
        // Every byte is looked at, so how long it takes says nothing.
        guard zip(mac(parts[0], room, secret).prefix(16), said).reduce(UInt8(0), { $0 | ($1.0 ^ $1.1) }) == 0 else { return nil }
        return parts[0]
    }

    private static func mac(_ guest: String, _ room: String, _ secret: String) -> [UInt8] {
        Array(HMAC<SHA256>.authenticationCode(for: Data("opencam return 1|\(room)|\(guest)".utf8), using: InviteCode.key(secret)))
    }
}

/// Somebody in a room's waiting room, as the call server says.
package struct DoorGuest: Equatable {
    package var id: String
    /// The call server's own name for this time they came.
    package var visit: String
    /// What they typed, cleaned. Empty: nothing yet.
    package var name: String
    /// How they look: a small JPEG as base64, exactly as their page sent it. OpenCam never decodes it itself.
    package var face: String?
    package var keep: String?
    /// What the site sealed about them (`DoorMail`), as their page put it there.
    package var mail: String?

    package init(id: String, visit: String, name: String = "", face: String? = nil, keep: String? = nil, mail: String? = nil) {
        (self.id, self.visit, self.name, self.face, self.keep, self.mail) = (id, visit, name, face, keep, mail)
    }
}

extension CallServer {
    /// 12 KB of picture, as base64.
    static let faceMost = 16_400

    /// The answer to `people` for a waiting room. nil: it wasn't one.
    package static func readDoor(_ data: Data) -> [DoorGuest]? {
        struct Answer: Decodable {
            struct Person: Decodable { var sid: String?, identity: String?, name: String?, attributes: [String: String]? }
            var participants: [Person]?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        return (answer.participants ?? []).compactMap { p in
            guard let id = p.identity, id == CallNames.anybody || CallNames.isVisitor(id), let visit = p.sid, (1...80).contains(visit.utf8.count) else { return nil }
            let face = p.attributes?["face"].flatMap { f in
                (1...faceMost).contains(f.utf8.count) && f.utf8.allSatisfy { ($0 != 45 && $0 != 95 && Base64URL.isLetter($0)) || $0 == 43 || $0 == 47 || $0 == 61 } ? f : nil
            }
            return DoorGuest(id: id, visit: visit, name: CallNames.clean(p.name ?? ""), face: face, keep: p.attributes?["keep"].flatMap { $0.utf8.count <= 80 ? $0 : nil },
                             mail: p.attributes?["mail"].flatMap { $0.utf8.count <= DoorSeal.most ? $0 : nil })
        }
    }

    /// Tells one guest at the door something: their own metadata, which nobody else there sees.
    package static func tell(_ guest: String, _ words: [String: String], door: String, server: String, key: String, secret: String, now: Date = Date()) -> URLRequest? {
        guard let data = try? JSONSerialization.data(withJSONObject: words, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return ask("UpdateParticipant", ["room": door, "identity": guest, "metadata": String(decoding: data, as: UTF8.self)],
                   server: server, token: CallToken.admin(key: key, secret: secret, room: door, now: now))
    }
}
