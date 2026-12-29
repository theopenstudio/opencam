import CryptoKit
import Foundation

/// What your guest page's site tells you about somebody at the door: their email, and the invite they opened. Everybody
/// at a door can see each other's attributes, so the site seals it with a key made from the call server's API secret,
/// which only it and this Mac have. It opens only for the room and the name it was sealed for.
/// The same as `Web/src/server/seal.ts`; both are tested against the same examples. Never logged.
package struct DoorMail: Equatable {
    package var email: String
    /// The invite they opened, and which time round they are on the list. Missing: they only typed the email.
    package var invite: String?
    package var turn: Int?

    package init(email: String, invite: String? = nil, turn: Int? = nil) {
        (self.email, self.invite, self.turn) = (email, invite, turn)
    }

    /// nil: it isn't the site's word about this identity in this room.
    package init?(sealed: String, room: String, identity: String, secret: String) {
        struct Said: Decodable { var e: String, i: String?, t: Int? }
        guard let text = DoorSeal.open(sealed, about: DoorSeal.about(room: room, identity: identity), secret: secret),
              let said = try? JSONDecoder().decode(Said.self, from: text), let email = GuestEmail.clean(said.e),
              (said.i == nil) == (said.t == nil), (said.i?.utf8.count ?? 1) <= 40, (said.t ?? 0) >= 0 else { return nil }
        self.init(email: email, invite: said.i, turn: said.t)
    }
}

/// AES-256-GCM, written as base64url of 12 bytes of nonce, what is sealed, and 16 bytes of tag.
package enum DoorSeal {
    /// Longer than anything sealed here comes to.
    package static let most = 700

    package static func key(_ secret: String) -> SymmetricKey {
        SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data("opencam seal 1".utf8), using: SymmetricKey(data: Data(secret.utf8)))))
    }

    /// What it is about, sealed with it, so it opens nowhere else.
    package static func about(room: String, identity: String) -> String { "opencam door 1|\(room)|\(identity)" }

    package static func open(_ sealed: String, about: String, secret: String) -> Data? {
        guard sealed.utf8.count <= most, let bytes = Base64URL.decode(sealed), let box = try? AES.GCM.SealedBox(combined: bytes) else { return nil }
        return try? AES.GCM.open(box, using: key(secret), authenticating: Data(about.utf8))
    }

    /// The site does this. Here for the tests, which play the site.
    package static func seal(_ text: String, about: String, secret: String, nonce: AES.GCM.Nonce = AES.GCM.Nonce()) -> String? {
        (try? AES.GCM.seal(Data(text.utf8), using: key(secret), nonce: nonce, authenticating: Data(about.utf8)))?.combined.map { Base64URL.encode($0) }
    }
}
