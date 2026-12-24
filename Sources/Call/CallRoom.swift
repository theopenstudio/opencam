import CryptoKit
import Foundation

/// A room in the Studio: the same people, the same links and everything recorded in it, for as long as you keep it open.
/// Saved as `room.json` in a project of its own (docs/FORMAT.md), so its takes, its guests' files and its chat are one folder, and its name is the project's.
package struct CallRoom: Codable, Equatable, Identifiable {
    package static let fileName = "room.json", schemaName = "freethecam.room/1"
    /// Open at the same time.
    package static let most = 5

    package enum State: String, Codable {
        case active
        /// Its links have ended. It stays in the history.
        case closed
        /// Taken off the list. Kept in the file so its links go on saying the room is closed.
        case deleted
    }

    /// One person who may come in, with a link of their own.
    package struct Invite: Codable, Equatable, Identifiable {
        package var id: String { guest }
        /// Who they are in the call: `guest-…`, new for each invite.
        package var guest: String
        package var email: String
        package var name: String
        package var sent: Date
        /// Their link works until then.
        package var until: Date
        /// When they were first let in.
        package var joined: Date?
        /// Their link was ended by you.
        package var ended: Date?

        package init(guest: String = CallNames.newGuest(), email: String, name: String, sent: Date = Date()) {
            self.guest = guest
            self.email = GuestEmail.clean(email) ?? email
            self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            // Whole seconds, as the file and the link have them: the link is made again from this, and stays the same.
            self.sent = Date(timeIntervalSince1970: sent.timeIntervalSince1970.rounded(.down))
            until = self.sent.addingTimeInterval(Double(CallToken.inviteDays) * 86_400)
        }

        package func works(_ now: Date = Date()) -> Bool { ended == nil && until > now }
        /// Their name, or the address when it isn't known.
        package var label: String { name.isEmpty ? email : name }
    }

    package struct Said: Codable, Equatable {
        package var at: Date
        /// nil: you.
        package var from: String?
        package var to: String?
        package var name: String
        package var text: String
        package var only: Bool

        package init(at: Date, from: String?, to: String?, name: String, text: String, only: Bool) {
            (self.at, self.from, self.to, self.name, self.text, self.only) = (at, from, to, name, text, only)
        }
    }

    package var schema = schemaName
    /// The call server's name for it.
    package var id: String
    package var made: Date
    package var state = State.active
    package var closed: Date?
    /// When you were in it last.
    package var last: Date?
    package var invites: [Invite] = []
    package var chat: [Said] = []

    package init(id: String = CallNames.newRoom(), made: Date = Date()) {
        self.id = id
        self.made = Date(timeIntervalSince1970: made.timeIntervalSince1970.rounded(.down))
    }

    package func invite(_ guest: String) -> Invite? { invites.first { $0.guest == guest } }

    /// Whether this guest may ask to come in: a link that still works, and the email it was sent to.
    package func knows(_ guest: String, proof: String, now: Date = Date()) -> Bool {
        guard state == .active, let one = invite(guest), one.works(now) else { return false }
        return GuestEmail.proof(one.email, guest: guest) == proof
    }

    // MARK: On disk

    /// nil: this project has no room. Throws when there is one that can't be read, so it is never replaced by mistake.
    package static func read(in project: URL) throws -> CallRoom? {
        let file = project.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let room = try decoder.decode(CallRoom.self, from: Data(contentsOf: file))
        guard room.schema == schemaName, CallNames.isRoom(room.id) else { throw CocoaError(.fileReadCorruptFile) }
        return room
    }

    package func write(in project: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: project.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

/// The email a link is for. The address itself is never in the link and never goes through the call: the page and OpenCam compare what is made from it.
/// The same as `Web/src/core/email.ts`; both are tested against the same example.
package enum GuestEmail {
    /// Lowercase, without spaces around it. nil: it isn't an address.
    package static func clean(_ text: String) -> String? {
        let email = text.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased()
        guard email.utf8.count <= 254, email.range(of: #"^[^\s@<>,;:"]+@[^\s@<>,;:"]+\.[^\s@<>,;:".]+$"#, options: .regularExpression) != nil else { return nil }
        return email
    }

    /// In the link, so the page can say right away that it is for someone else. Two bytes: it says almost nothing about the address.
    package static func check(_ email: String, guest: String) -> String {
        digest("opencam check 1", email, guest).prefix(2).map { String(format: "%02x", $0) }.joined()
    }

    /// What the guest's page shows OpenCam. It can't be made from the link, only from the address.
    package static func proof(_ email: String, guest: String) -> String { Base64URL.encode(digest("opencam email 1", email, guest)) }

    private static func digest(_ what: String, _ email: String, _ guest: String) -> [UInt8] {
        Array(SHA256.hash(data: Data("\(what)|\(guest)|\(clean(email) ?? email)".utf8)))
    }
}
