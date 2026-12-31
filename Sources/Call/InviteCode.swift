import CryptoKit
import Foundation

/// What a short guest link carries: `https://<site>/j/<code>`. Which call, which guest, until when, and the host's first name,
/// signed with a key made from the call server's API secret. The site's one function checks it and gives the guest their token.
/// Byte for byte what `Web/src/server/invite.ts` makes; both are tested against the same example.
///
///     0       1   version: 1, or 2 when the link is for one email, or 3 for a room's own link (`RoomLink.Code`)
///     1       8   the room: the 16 hex digits after `oc-`
///     9       6   the guest: what follows `guest-`, as base64url. Version 3: the link's id
///     15      4   when the link stops working: seconds since 1970, big-endian
///     19      1   n: the host's first name, in UTF-8 bytes, at most 40
///     20      n   the host's first name
///     20+n    2   version 2: the email's check (`GuestEmail.check`)
///     then   12   the first 12 bytes of HMAC-SHA256(key(secret), every byte before)
package struct InviteCode: Equatable {
    package var room: String
    package var guest: String
    /// Seconds since 1970.
    package var expires: UInt32
    /// Shown to the guest. Can be empty.
    package var host: String
    /// The check of the email it is for, 4 hex digits. nil: whoever has the link comes in.
    package var check: String?

    package init(room: String, guest: String, expires: UInt32, host: String, check: String? = nil) {
        self.check = check
        self.room = room
        self.guest = guest
        self.expires = expires
        self.host = host
    }

    package static let version: UInt8 = 1, forEmail: UInt8 = 2
    static let macBytes = 12, nameMax = 40, head = 20

    /// The key codes are signed with, so the secret itself only ever signs tokens.
    package static func key(_ secret: String) -> SymmetricKey {
        SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data("opencam invite 1".utf8), using: SymmetricKey(data: Data(secret.utf8)))))
    }

    /// At most 40 bytes of UTF-8, cut between code points as the site's code does.
    package static func nameBytes(_ name: String) -> [UInt8] {
        var out: [UInt8] = []
        for letter in name.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            let next = out + Array(String(letter).utf8)
            if next.count > nameMax { break }
            out = next
        }
        return out
    }

    package enum Problem: Error, Equatable { case room, guest, check }

    package func code(secret: String) throws -> String {
        guard CallNames.isRoom(room) else { throw Problem.room }
        guard CallNames.isShortGuest(guest), let id = Base64URL.decode(String(guest.dropFirst(6))) else { throw Problem.guest }
        let mark = check.map { c in stride(from: 0, to: c.utf8.count, by: 2).compactMap { UInt8(c.dropFirst($0).prefix(2), radix: 16) } }
        guard mark == nil || (mark?.count == 2 && check?.utf8.count == 4) else { throw Problem.check }
        return try Self.seal(mark == nil ? Self.version : Self.forEmail, room: room, id: Array(id), expires: expires, host: host, mark: mark ?? [], secret: secret)
    }

    /// The layout above, for every version. `id`: the 6 bytes at 9.
    static func seal(_ version: UInt8, room: String, id: [UInt8], expires: UInt32, host: String, mark: [UInt8], secret: String) throws -> String {
        guard CallNames.isRoom(room) else { throw Problem.room }
        let name = nameBytes(host)
        var body = [version]
        var hex = Array(room.utf8.dropFirst(3))
        while hex.count >= 2 {
            body.append(UInt8(String(decoding: hex.prefix(2), as: UTF8.self), radix: 16)!)
            hex.removeFirst(2)
        }
        body += id
        body += [UInt8(expires >> 24), UInt8((expires >> 16) & 0xff), UInt8((expires >> 8) & 0xff), UInt8(expires & 0xff)]
        body.append(UInt8(name.count))
        body += name
        body += mark
        let mac = HMAC<SHA256>.authenticationCode(for: Data(body), using: key(secret))
        return Base64URL.encode(body + Array(mac).prefix(macBytes))
    }

    /// What a code says, if it is whole and signed with this secret. Whether it has expired is for the caller.
    package init?(code: String, secret: String) {
        guard let said = Self.open(code, secret: secret), said.version == Self.version || said.version == Self.forEmail else { return nil }
        (room, guest, expires, host) = (said.room, "guest-" + Base64URL.encode(said.id), said.expires, said.host)
        check = said.version == Self.forEmail ? said.mark.map { String(format: "%02x", $0) }.joined() : nil
    }

    struct Said { var version: UInt8, room: String, id: [UInt8], expires: UInt32, host: String, mark: [UInt8] }

    /// A code of any version, whole and signed with this secret.
    static func open(_ code: String, secret: String) -> Said? {
        guard (20...200).contains(code.utf8.count), let bytes = Base64URL.decode(code).map(Array.init), bytes.count >= head + macBytes else { return nil }
        let n = Int(bytes[19]), marked = bytes[0] == forEmail, end = head + n + (marked ? 2 : 0)
        guard marked || bytes[0] == version || bytes[0] == RoomLink.Code.version || bytes[0] == 4, n <= nameMax, bytes.count == end + macBytes else { return nil }
        let body = Array(bytes[0..<end])
        let mac = Array(HMAC<SHA256>.authenticationCode(for: Data(body), using: key(secret))).prefix(macBytes)
        // Every byte is looked at, so how long this takes says nothing about where a forged code goes wrong.
        guard zip(mac, bytes[end...]).reduce(UInt8(0), { $0 | ($1.0 ^ $1.1) }) == 0 else { return nil }
        return Said(version: body[0], room: "oc-" + body[1..<9].map { String(format: "%02x", $0) }.joined(), id: Array(body[9..<15]),
                    expires: body[15..<19].reduce(0) { $0 << 8 | UInt32($1) }, host: String(decoding: body[head..<(head + n)], as: UTF8.self), mark: Array(body[(head + n)...]))
    }
}
