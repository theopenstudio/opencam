import CryptoKit
import Foundation

/// LiveKit access tokens, which OpenCam makes itself: a JWT signed with HS256 by the call server's API secret.
/// The claims are the ones in `Web/README.md`, Tokens. The secret never goes in a token, a link or a log.
package enum CallToken {
    /// The host page's: it joins as `host`, and lasts the length of a long recording day.
    package static func host(key: String, secret: String, room: String, name: String, now: Date = Date(), lasts: TimeInterval = 6 * 3600, metadata: String? = nil) -> String {
        let at = Int(now.timeIntervalSince1970)
        return sign(Claims(iss: key, sub: CallNames.host, name: name.isEmpty ? nil : name, nbf: at - 10, exp: at + Int(lasts),
                           video: .init(room: room), metadata: metadata), secret: secret)
    }

    /// A guest's, for a long link: they set their own name, and can share video without system audio.
    /// It lasts two weeks, so a guest can come back later to send what is left.
    package static func guest(key: String, secret: String, room: String, identity: String, now: Date = Date(), expires: Date? = nil) -> String {
        let at = Int(now.timeIntervalSince1970), until = expires.map { Int($0.timeIntervalSince1970) } ?? at + guestDays * 86_400
        return sign(Claims(iss: key, sub: identity, nbf: at - 10, exp: until,
                           video: .init(room: room, canUpdateOwnMetadata: true, canPublishSources: ["camera", "microphone", "screen_share"])), secret: secret)
    }

    /// For an invite to a room: until you let them in, they can only show their camera, and see and hear nothing. OpenCam gives the rest (`CallServer.admit`).
    /// Made again from the invite's own dates, so the link stays the same.
    package static func waiting(key: String, secret: String, room: String, identity: String, from: Date, until: Date) -> String {
        sign(Claims(iss: key, sub: identity, nbf: Int(from.timeIntervalSince1970) - 10, exp: Int(until.timeIntervalSince1970),
                    video: .init(room: room, canSubscribe: false, canPublishData: false, canUpdateOwnMetadata: true, canPublishSources: ["camera"])), secret: secret)
    }

    /// Into a link's waiting room, and nothing more: they see nobody, nobody sees them, and they send nothing but their name and a small picture.
    package static func door(key: String, secret: String, door: String, identity: String, now: Date = Date(), until: Date) -> String {
        sign(Claims(iss: key, sub: identity, nbf: Int(now.timeIntervalSince1970) - 10, exp: Int(until.timeIntervalSince1970),
                    video: .init(room: door, canPublish: false, canSubscribe: false, canPublishData: false, canUpdateOwnMetadata: true, hidden: true),
                    roomConfig: .init()), secret: secret)
    }

    /// Let in: into the call, once, in the next two minutes, under the name you saw.
    package static func letIn(key: String, secret: String, room: String, identity: String, name: String, now: Date = Date(), until: Date? = nil) -> String {
        let at = Int(now.timeIntervalSince1970)
        return sign(Claims(iss: key, sub: identity, name: name, nbf: at - 10, exp: min(at + Int(letInLasts), until.map { Int($0.timeIntervalSince1970) } ?? Int.max),
                           video: .init(room: room, canUpdateOwnMetadata: true, canPublishSources: ["camera", "microphone", "screen_share"])), secret: secret)
    }

    package static let letInLasts: TimeInterval = 120
    /// How long a door pass works, when the link doesn't end sooner.
    package static let doorLasts: TimeInterval = 3600

    /// OpenCam's own, for one ask of the call server: close this room, or take somebody out of it. It can't join, and lasts a minute.
    package static func admin(key: String, secret: String, room: String, now: Date = Date()) -> String {
        let at = Int(now.timeIntervalSince1970)
        return sign(Claims(iss: key, sub: CallNames.host, nbf: at - 10, exp: at + 60,
                           video: .init(room: room, roomJoin: false, canPublish: false, canSubscribe: false, canPublishData: false, roomAdmin: true, roomCreate: true, roomList: true)), secret: secret)
    }

    package static let guestDays = 14
    /// How long a room's invites work. Closing the room ends them sooner.
    package static let inviteDays = 365

    struct Claims: Codable, Equatable {
        var iss: String
        var sub: String
        var name: String?
        var nbf: Int
        var exp: Int
        var video: Video
        var roomConfig: RoomConfig?
        var metadata: String?
    }

    /// The waiting room, as the call server makes it when the first one comes.
    struct RoomConfig: Codable, Equatable {
        var maxParticipants = 12, emptyTimeout = 60, departureTimeout = 20
    }

    struct Video: Codable, Equatable {
        var room: String
        var roomJoin = true
        var canPublish = true
        var canSubscribe = true
        var canPublishData = true
        var canUpdateOwnMetadata: Bool?
        var canPublishSources: [String]?
        var hidden: Bool?
        var roomAdmin: Bool?, roomCreate: Bool?, roomList: Bool?
    }

    static func sign(_ claims: some Encodable, secret: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let header = Base64URL.encode(Data(#"{"alg":"HS256","typ":"JWT"}"#.utf8))
        let body = Base64URL.encode((try? encoder.encode(claims)) ?? Data())
        let data = header + "." + body
        return data + "." + Base64URL.encode(Data(HMAC<SHA256>.authenticationCode(for: Data(data.utf8), using: SymmetricKey(data: Data(secret.utf8)))))
    }

    /// What a token says about itself, for tests and for showing. Not a check: the call server does that.
    package struct Said: Equatable {
        package var identity: String, room: String, name: String?
        package var expires: Date
    }

    package static func read(_ token: String) -> Said? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let data = Base64URL.decode(String(parts[1])), let c = try? JSONDecoder().decode(Claims.self, from: data) else { return nil }
        return .init(identity: c.sub, room: c.video.room, name: c.name, expires: Date(timeIntervalSince1970: TimeInterval(c.exp)))
    }

    /// Whether `token` was signed with `secret`.
    package static func isSigned(_ token: String, secret: String) -> Bool {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let mac = Base64URL.decode(String(parts[2])) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: Data("\(parts[0]).\(parts[1])".utf8), using: SymmetricKey(data: Data(secret.utf8)))
    }
}
