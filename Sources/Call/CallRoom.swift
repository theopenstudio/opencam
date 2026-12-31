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

    /// The room's own link: one for everybody, and you let each of them in.
    package struct Link: Codable, Equatable {
        /// 8 letters, new for each link.
        package var id: String
        package var made: Date
        /// It works until then.
        package var until: Date
        /// Somebody came with this link's long form, which has no site and makes everybody the same one at the door. What OpenCam
        /// answers there can be read by whoever else has the link, so nobody who comes by this link comes in without a click.
        package var shared: Bool?

        package init(id: String = CallNames.newLink(), made: Date = Date()) {
            self.id = id
            // Whole seconds, as the file and the link have them, so the link stays the same.
            self.made = Date(timeIntervalSince1970: made.timeIntervalSince1970.rounded(.down))
            until = self.made.addingTimeInterval(Double(CallToken.inviteDays) * 86_400)
        }

        package func works(_ now: Date = Date()) -> Bool { until > now }
    }

    /// Somebody you let in who came by the room's link.
    package struct Guest: Codable, Equatable {
        /// Who they are in the call: `guest-` and 12 letters.
        package var identity: String
        /// What they called themselves. Empty: nothing.
        package var name: String
        /// Without a name they are Guest 1, Guest 2 and so on.
        package var number: Int?
        /// When you first let them in.
        package var joined: Date
        /// The email they gave or were invited at, when you let them in.
        package var email: String?
        /// The room's link they were let in under. Only while it is still the room's link do they come back without a click.
        /// Missing in a room from before 1.132, and after an OpenCam from before wrote the file: then they wait, as before.
        package var link: String?

        package init(identity: String, name: String, number: Int?, joined: Date = Date(), email: String? = nil, link: String? = nil) {
            (self.identity, self.name, self.number, self.email, self.link) = (identity, name, number, email, link)
            self.joined = Date(timeIntervalSince1970: joined.timeIntervalSince1970.rounded(.down))
        }

        package var label: String { !name.isEmpty ? name : number.map { "Guest \($0)" } ?? "Your guest" }
    }

    /// Somebody on the room's list by their email: invited by mail, or let in after giving it.
    package struct Person: Codable, Equatable {
        package var email: String
        /// Empty: not known.
        package var name: String
        /// When an invite was last sent to them.
        package var invited: Date?
        /// Which time round they are on the list, in the code of every invite. A code of an earlier time lets nobody in.
        package var turn: Int
        /// You took them off.
        package var off: Date?
        /// Which browser opened which invite first, by the invite's id. Only that one comes in with it.
        package var opened: [String: String]?

        package init(email: String, name: String = "", invited: Date? = nil, turn: Int = 0) {
            (self.email, self.name, self.invited, self.turn) = (email, name, invited, turn)
        }
    }

    /// One row of who may come in.
    package struct Member: Equatable, Identifiable {
        /// The email, or who they are in the call where there is none.
        package var id: String
        package var email: String?
        package var name: String
        /// Every name in the call they have had: a new browser is a new one.
        package var identities: [String]
        package var invited: Date?
        package var joined: Date?

        package var label: String { !name.isEmpty ? name : email ?? "Your guest" }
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

    /// One thing that happened in the room. The list only grows: nothing in it is changed or taken out.
    package struct Event: Codable, Equatable {
        package enum Kind: String, CaseIterable {
            /// You.
            case entered, exited, closed
            /// Somebody at the door.
            case asked, letIn = "let_in", turnedAway = "turned_away"
            /// Somebody in the call. `reconnected` with nobody named is your own connection.
            case joined, left, removed, reconnected, weak
            /// The take.
            case record, pause, resume, stop
            case screenOn = "screen_on", screenOff = "screen_off"
            /// A guest's own recording of a take: all of it is here, or some of it wasn't when the call was over.
            case arrived, missing
        }

        /// Why somebody was turned away, or what became of a take.
        package enum Why: String { case email, link, you, thrown }

        package var at: Date
        /// Text, so a kind from a newer OpenCam is kept as it is.
        package var kind: String
        /// The guest, as in `invites` or `guests`. nil: you.
        package var who: String?
        /// What they called themselves then.
        package var name: String?
        package var take: String?
        package var why: String?

        package init(_ kind: Kind, at: Date = Date(), who: String? = nil, name: String? = nil, take: String? = nil, why: Why? = nil) {
            // Whole seconds, as the file has them.
            self.at = Date(timeIntervalSince1970: at.timeIntervalSince1970.rounded(.down))
            (self.kind, self.who, self.take, self.why) = (kind.rawValue, who, take, why?.rawValue)
            self.name = name?.isEmpty == false ? name : nil
        }
    }

    package var schema = schemaName
    /// The call server's name for it.
    package var id: String
    package var made: Date
    package var state = State.active
    /// The one OpenCam makes for Stream. It doesn't count toward the open rooms. Missing in every other one.
    package var stream: Bool?
    /// The automatically chosen project name. Renaming leaves the room as a named room.
    package var studioName: String?
    package var closed: Date?
    /// When you were in it last.
    package var last: Date?
    /// Links for one email each, from before a room had its own. They work until they end.
    package var invites: [Invite] = []
    /// Client rooms have their own schema so older hosts cannot reopen them without hours.
    package static let clientSchema = "freethecam.client-room/1"
    package var hours: ClientHours?
    /// nil until it is copied the first time.
    package var link: Link?
    /// The ids of links that New Link replaced. Whoever still comes with one is told.
    package var oldLinks: [String]?
    /// Everybody you let in by the room's link.
    package var guests: [Guest]?
    /// The people with an email.
    package var people: [Person]?
    /// Who you turned away or took out. They are asked about again until you let them in.
    package var refused: [String]?
    package var chat: [Said] = []
    /// What happened, oldest first. Missing in a room from before it was kept.
    package private(set) var events: [Event]?

    package mutating func add(_ event: Event) { events = (events ?? []) + [event] }

    package init(id: String = CallNames.newRoom(), made: Date = Date()) {
        self.id = id
        self.made = Date(timeIntervalSince1970: made.timeIntervalSince1970.rounded(.down))
    }

    package func invite(_ guest: String) -> Invite? { invites.first { $0.guest == guest } }
    package func guest(_ identity: String) -> Guest? { guests?.first { $0.identity == identity } }

    /// A new link in place of the one there is. The invites mailed with the old one let nobody in by themselves any more.
    package mutating func replaceLink(with new: Link) {
        if let old = link {
            oldLinks = (oldLinks ?? []) + [old.id]
            for i in (people ?? []).indices { people?[i].turn += 1; people?[i].opened = nil }
        }
        link = new
        if let hours { link?.until = min(new.until, Date(timeIntervalSince1970: Double(hours.expires))) }
    }

    // MARK: Who may come in

    /// You let them in, or their invite did. The first time stays written down. `invite`: the id of the invite they opened.
    package mutating func letIn(_ one: Guest, invite: String? = nil) {
        var all = guests ?? []
        if let i = all.firstIndex(where: { $0.identity == one.identity }) {
            (all[i].name, all[i].number) = (one.name, one.number ?? all[i].number)
            all[i].email = one.email ?? all[i].email
            all[i].link = one.link ?? all[i].link
        } else { all.append(one) }
        guests = all
        refused?.removeAll { $0 == one.identity }
        if refused?.isEmpty == true { refused = nil }
        guard let email = one.email else { return }
        onList(email, name: one.name) { p in
            p.off = nil
            if let invite, p.opened?[invite] == nil { p.opened = (p.opened ?? [:]).merging([invite: one.identity]) { old, _ in old } }
        }
    }

    package func person(_ email: String) -> Person? { people?.first { $0.email == email } }

    /// Changes their row, made when there is none. A name that is known stays.
    private mutating func onList(_ email: String, name: String = "", _ edit: (inout Person) -> Void) {
        var all = people ?? []
        let i = all.firstIndex { $0.email == email } ?? { all.append(Person(email: email)); return all.count - 1 }()
        if all[i].name.isEmpty { all[i].name = name }
        edit(&all[i])
        people = all
    }

    /// Puts somebody on the list by email, to be invited. The turn their invite says.
    @discardableResult package mutating func ask(_ email: String, name: String = "") -> Int {
        onList(email, name: name) { $0.off = nil }
        return person(email)?.turn ?? 0
    }

    /// An invite went to them, or your mail app has it.
    package mutating func invited(_ emails: [String], at date: Date = Date()) {
        let date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        for email in emails { onList(email) { $0.invited = date } }
    }

    /// Whether whoever waits at the link's door comes in without a click. Asked only while you are in the room.
    /// `mail` is what the site sealed for this visit: it is read by the caller, who has the secret.
    package func comesIn(_ identity: String, mail: DoorMail?, now: Date = Date()) -> Bool {
        guard state == .active, let link, link.works(now), link.shared != true, CallNames.isVisitor(identity) else { return false }
        // The first browser that opens an invite is that person. One sent after you turned somebody away is a new yes.
        if let mail, let invite = mail.invite, let one = person(mail.email), one.off == nil, one.turn == mail.turn {
            if let owner = one.opened?[invite] { if owner == identity && refused?.contains(identity) != true { return true } }
            else { return true }
        }
        // Somebody you let in before, in the same browser, by the same link.
        return guest(identity)?.link == link.id && refused?.contains(identity) != true
    }

    /// Somebody came with the long form of the room's link.
    package mutating func cameByLongLink() { link?.shared = true }

    /// The address an invite proves is theirs. A typed one could be anybody's.
    package func proven(_ mail: DoorMail?, by identity: String) -> String? {
        guard let mail, let invite = mail.invite, let one = person(mail.email), one.off == nil, one.turn == mail.turn,
              one.opened?[invite] == nil || one.opened?[invite] == identity else { return nil }
        return mail.email
    }

    /// Turned away or taken out: they wait until you let them in, and the codes they were sent let nobody in.
    /// `email`: one you can be sure is theirs, from when you let them in or from an invite they opened.
    package mutating func refuse(_ identity: String, email: String? = nil) {
        var all = [identity]
        if let email = email ?? guest(identity)?.email {
            // The same person in another browser waits too.
            all += (guests ?? []).filter { $0.email == email }.map(\.identity) + (person(email)?.opened.map { $0.values.sorted() } ?? [])
            if person(email) != nil { onList(email) { $0.turn += 1 } }
        }
        for one in all where refused?.contains(one) != true { refused = (refused ?? []) + [one] }
    }

    /// Off the list: nothing they have lets them in any more. Their names in the call, to take out of it.
    package mutating func takeOff(_ member: Member, at date: Date = Date()) -> [String] {
        var ids = Set(member.identities)
        if let email = member.email {
            ids.formUnion(person(email)?.opened.map { Array($0.values) } ?? [])
            ids.formUnion((guests ?? []).filter { $0.email == email }.map(\.identity))
            ids.formUnion(invites.filter { $0.email == email }.map(\.guest))
            let date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
            if person(email) != nil { onList(email) { ($0.off, $0.turn, $0.opened, $0.invited) = (date, $0.turn + 1, nil, nil) } }
        }
        guests?.removeAll { ids.contains($0.identity) }
        for i in invites.indices where ids.contains(invites[i].guest) && invites[i].ended == nil { invites[i].ended = date }
        return ids.sorted()
    }

    /// Who may come in: everybody invited by email, let in by the link, or with a link of their own, one row for one person.
    package var members: [Member] {
        var all: [Member] = []
        func add(_ identity: String?, email: String?, name: String, invited: Date? = nil, joined: Date? = nil) {
            let id = email ?? identity ?? ""
            let i = all.firstIndex { $0.id == id } ?? { all.append(Member(id: id, email: email, name: "", identities: [])); return all.count - 1 }()
            if !name.isEmpty { all[i].name = name }
            if let identity, !all[i].identities.contains(identity) { all[i].identities.append(identity) }
            all[i].invited = [all[i].invited, invited].compactMap { $0 }.max()
            all[i].joined = [all[i].joined, joined].compactMap { $0 }.min()
        }
        for one in people ?? [] where one.off == nil { add(nil, email: one.email, name: one.name, invited: one.invited) }
        for one in invites where one.ended == nil { add(one.guest, email: one.email, name: one.name, invited: one.sent, joined: one.joined) }
        for one in guests ?? [] { add(one.identity, email: one.email, name: one.label, joined: one.joined) }
        return all
    }

    /// Whether this guest may ask to come in: a link that still works, and the email it was sent to.
    package func knows(_ guest: String, proof: String, now: Date = Date()) -> Bool {
        guard hours == nil, state == .active, let one = invite(guest), one.works(now) else { return false }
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
        let client = room.schema == clientSchema && room.hours?.valid == true && room.link != nil && room.studioName == nil && room.invites.isEmpty
        guard client || (room.schema == schemaName && room.hours == nil), CallNames.isRoom(room.id) else { throw CocoaError(.fileReadCorruptFile) }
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
