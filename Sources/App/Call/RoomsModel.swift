import AppKit
import Call
import Combine
import Document
import Foundation

/// The Studio's rooms: up to five open ones, each with one link for everybody, its own project and everything recorded in it, and the closed ones.
/// A room is a file in its project (`CallRoom`), so the list is what is on disk. The call itself is `CallModel`'s: this says which room it is in,
/// who may come in, and who waits at the doors of the other rooms.
@MainActor
final class RoomsModel: ObservableObject {
    struct Listed: Identifiable, Equatable {
        var id: String { room.id }
        var room: CallRoom
        /// The project's name is the room's.
        var name: String
    }

    /// Who is at a room's door, and who is in it.
    struct People: Equatable {
        var inside = 0
        var waiting: [CallKnock] = []
    }

    @Published private(set) var all: [Listed] = []
    /// The room you are in. nil: the lobby.
    @Published private(set) var here: String?
    /// The rooms you aren't in, as the call server says.
    @Published private(set) var others: [String: People] = [:]
    /// How many are inside each of those rooms, as the call server last said. A room it gave no answer about isn't in it.
    @Published private(set) var heads: [String: Int] = [:]
    /// How whoever waits in this room looks now.
    @Published private(set) var faces: [String: NSImage] = [:]
    /// What is being filled in, in the Side panel.
    /// `calls`: a link was asked for in that room, and guest calls are off or not set up.
    enum Form: Equatable { case calls(String) }
    @Published var form: Form?
    /// Pressed Let in, and not inside yet: the guest, and which visit of theirs.
    @Published private(set) var letting: [String: String] = [:]

    /// Who waits at the door of this room's link now, without whoever you said no to.
    @Published private(set) var door: [DoorGuest] = []
    /// What the site sealed about each visit at the door, opened: an email, and the invite they opened.
    private var mails: [String: DoorMail] = [:]
    /// The most that are shown. The call server lets in no more than this at one door either.
    static let mostWaiting = 12
    private var doorTask: Task<Void, Never>?
    /// Seconds between two looks at the door.
    var doorEvery = 2.0
    /// Goes up when you go in or out, so an answer from before is thrown away.
    private var turn = 0
    /// How often in a row the call server didn't say who is at the door.
    private var unanswered = 0
    /// Whoever came by the link and you said no to: that holds until you leave the room.
    private var turned: Set<String> = []
    /// The visits at the door that are over: they are in the call.
    private var spent: Set<String> = []
    /// Guest 1, Guest 2: whoever gave no name, for as long as you are in the room.
    private var numbers: [String: Int] = [:]
    /// Visits that were there without a name the last time. A page says its name a moment after it came.
    private var nameless: Set<String> = []
    /// The picture of each that the page was asked to draw last.
    private var sent: [String: String] = [:]
    /// What was asked of the server about a visit at a door, and when. It is asked again if they are still there.
    private var told: [String: (guest: String, at: Date)] = [:]
    private func at(_ door: String, _ visit: String) -> String { door + "/" + visit }
    /// How many asked by each room's link since you were last there. Anybody can have the link, so the log stops counting.
    private var asking: [String: Int] = [:]
    static let mostAsks = 20

    /// The visits you said no to, and who you took out.
    private var denied: [String: String] = [:], out: Set<String> = []
    /// For the session log: who is in the call, who has been in it since you came, whose connection is weak, and who is known to have asked.
    private var inside: Set<String> = [], seen: Set<String> = [], weak: Set<String> = [], asked: Set<String> = [], refused: Set<String> = []
    /// Your own connection dropped.
    private var dropped = false
    /// Who was in the call when your connection dropped. They get a moment to show up again before the log says they left.
    private var held: Set<String> = []
    private var holding: Task<Void, Never>?
    var holdFor = 10.0
    /// The take that is being recorded, and whether it runs now.
    private var take: String?, rolling = false
    private var screenOn = false
    /// Whether you share a screen now.
    var sharesScreen: () -> Bool = { false }
    /// The room whose session log is open.
    @Published var logOf: String?
    /// Where new takes went before this room.
    private static let beforeKey = "projectBeforeRoom"
    private var polling: Task<Void, Never>?
    private var watching: Set<AnyCancellable> = []

    let call: CallModel
    private let library: TakeLibrary
    var onProblem: (String) -> Void = { _ in }
    var onShow: (String) -> Void = { _ in }
    /// Opens a mail with the link. Tests put their own here.
    var openMail: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    /// Asks your guest page's site to mail an invite: what it answers, and its status. Tests put their own here, so none ever goes out.
    var post: (URLRequest) async throws -> (Data, Int) = { request in
        let (data, answer) = try await URLSession.shared.data(for: request)
        return (data, (answer as? HTTPURLResponse)?.statusCode ?? 0)
    }
    /// Where answers to invites go, from Settings, Calls. Empty: nowhere in particular.
    var replies: () -> String = { UserDefaults.standard.string(forKey: "call.replies") ?? "" }
    /// Puts a link on the clipboard. Tests put their own here.
    var copyText: (String) -> Void = {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString($0, forType: .string)
    }
    /// Asks the call server something and reads the answer. Tests put their own here, so none ever goes out.
    var read: (URLRequest) async -> Data? = { request in
        guard let (data, answer) = try? await URLSession.shared.data(for: request), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    init(call: CallModel, library: TakeLibrary) {
        (self.call, self.library) = (call, library)
        // OpenCam stopped inside a room: new takes go where they went before it.
        if let before = UserDefaults.standard.object(forKey: Self.beforeKey) as? String {
            library.current = before.isEmpty ? nil : before
            UserDefaults.standard.removeObject(forKey: Self.beforeKey)
        }
        call.onKnock = { [weak self] in self?.knocked($0) }
        call.onState = { [weak self] in self?.changed($0, $1) }
        call.onArrived = { [weak self] in self?.arrived($0, $1, $2, $3) }
        call.onFace = { [weak self] in self?.faces[$0] = $1 }
        call.onCame = { [weak self] in self?.cameIn($0, $1) }
        call.onRemoved = { [weak self] in self?.takenOut($0) }
        call.chat.onLine = { [weak self] in self?.said($0) }
        library.$projects.removeDuplicates().dropFirst().sink { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }.store(in: &watching)
        // Guest calls were turned on while you are in a room: its call opens.
        NotificationCenter.default.publisher(for: AddOnStore.changed).filter { $0.object as? String == AddOn.ID.calls.rawValue }.sink { [weak self] _ in
            MainActor.assumeIsolated { if let self, let now = self.now, self.call.phase == .off, self.call.isAdded() { self.openCall(now.room) } }
        }.store(in: &watching)
    }

    private func openCall(_ room: CallRoom) {
        call.enter(room.id, metadata: room.link.flatMap { room.hours?.metadata(link: $0.id) }, chat: room.chat.map { ChatLine(at: $0.at, from: $0.from, to: $0.to, name: $0.name, text: $0.text, only: $0.only) })
    }

    // MARK: The list

    var active: [Listed] { all.filter { $0.room.state == .active }.sorted { ($0.room.last ?? $0.room.made) > ($1.room.last ?? $1.room.made) } }
    // Active is the on-disk link state. Only current occupancy belongs in the sidebar.
    func isLive(_ one: Listed) -> Bool { one.id == here || (inside(one) ?? 0) > 0 }
    var live: [Listed] { active.filter(isLive) }
    var studioRoom: Listed? { (active + closed).first { $0.room.studioName == $0.name } }

    var closed: [Listed] { all.filter { $0.room.state == .closed }.sorted { ($0.room.closed ?? .distantPast) > ($1.room.closed ?? .distantPast) } }
    var isFull: Bool { active.count >= CallRoom.most }
    var now: Listed? { here.flatMap(find) }
    /// Everybody who waits in a room you aren't in.
    var waitingElsewhere: Int { others.values.reduce(0) { $0 + $1.waiting.count } }

    func find(_ id: String) -> Listed? { all.first { $0.id == id } }
    func folder(_ id: String) -> URL? { find(id).map { Package.url($0.name, in: library.root) } }

    /// Reads the rooms again. One that can't be read is left alone and said.
    func reload() {
        let root = library.root
        var found: [Listed] = []
        for folder in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] where folder.pathExtension == Package.ext {
            let name = folder.deletingPathExtension().lastPathComponent
            do {
                guard let room = try CallRoom.read(in: folder), !found.contains(where: { $0.id == room.id }) else { continue }
                found.append(.init(room: room, name: name))
            } catch {
                onProblem("The room \(name) could not be read. Nothing in it was changed.")
            }
        }
        if found != all { all = found }
    }

    private func change(_ id: String, _ edit: (inout CallRoom) -> Void) throws {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        var room = all[i].room
        edit(&room)
        guard room != all[i].room else { return }
        try room.write(in: Package.url(all[i].name, in: library.root))
        all[i].room = room
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { onProblem(error.localizedDescription) }
    }

    static let fullWords = "Five rooms are open. Close one first. Closing keeps everything in it."

    var nextName: String {
        if let studioRoom { return studioRoom.name }
        let options = ["Studio", "My Studio", "Recording Studio"] + (2...99).map { "Studio \($0)" }
        return options.first { !FileManager.default.fileExists(atPath: Package.url($0, in: library.root).path) } ?? "Studio"
    }

    /// Only the marked default is reusable. Never adopt a project by name or change a different room's link.
    func openStudioRoom(draft: CallRoom = CallRoom()) throws -> String {
        if let one = studioRoom {
            if one.room.state == .closed {
                guard reopen(one.id, link: draft.link ?? .init()) else { throw TakeLibrary.Problem(isFull ? Self.fullWords : "Studio could not reopen.") }
            }
            return one.id
        }
        var new = draft
        new.studioName = nextName
        return try create(nextName, draft: new)
    }

    /// Create a separate project even if another room has the same name.
    @discardableResult func create(_ name: String = "", draft: CallRoom = CallRoom()) throws -> String {
        guard !isFull else { throw TakeLibrary.Problem(Self.fullWords) }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines), base = typed.isEmpty ? nextName : typed
        // A guest you met before gets a room with a number, never the old one's folder.
        var made: String?, first: Error?
        for n in 1...99 {
            do { made = try library.addProject(n == 1 ? base : "\(base) \(n)", open: false); break } catch { if first == nil { first = error } }
        }
        guard let made else { throw first ?? TakeLibrary.Problem("The room could not be made.") }
        let room = draft
        try room.write(in: Package.url(made, in: library.root))
        all.append(.init(room: room, name: made))
        return room.id
    }

    func rename(_ id: String, to name: String) throws {
        guard let old = find(id), name.trimmingCharacters(in: .whitespacesAndNewlines) != old.name else { return }
        // Guests' files are being written in the folder.
        guard here != id, call.room != id else { throw TakeLibrary.Problem("Leave the room first. Then you can rename it.") }
        try library.renameProject(old.name, to: name)
        reload()
    }

    // MARK: The room's link

    /// The room's link, in words. It is made the first time, and stays the same until New Link. nil: why was said.
    func roomLink(_ id: String) -> String? {
        guard let room = find(id)?.room, room.state == .active else { return nil }
        if let hours = room.hours, !hours.valid || Double(hours.expires) <= Date().timeIntervalSince1970 {
            onProblem("Set new client hours before copying this link.")
            return nil
        }
        if room.link?.works() != true { attempt { try change(id) { $0.replaceLink(with: .init()) } } }
        guard let link = find(id)?.room.link, link.works() else { return nil }
        return call.link(link, in: id, scheduled: room.hours != nil)
    }

    /// The link a room will have, for showing it before the room is made.
    func link(of draft: CallRoom) -> String? {
        guard call.missing == nil, let link = draft.link else { return nil }
        return call.link(link, in: draft.id, scheduled: draft.hours != nil)
    }

    /// Guest calls are off, or not set up: what to do about it is shown instead.
    private func canCall(_ id: String) -> Bool {
        guard call.missing == nil else { form = .calls(id); return false }
        if case .calls = form { form = nil }
        return true
    }

    @discardableResult func copyLink(in id: String) -> Bool {
        guard canCall(id), let link = roomLink(id) else { return false }
        copyText(link)
        onShow("Link copied")
        return true
    }

    /// A mail with the link, to these people, in your mail app. Each of them gets the room's one link. You send it. false: why was said.
    @discardableResult func mailLink(in id: String, to people: [String]) -> Bool {
        guard myEmail != nil else { onProblem(Self.needsEmail); return false }
        guard canCall(id), let link = roomLink(id), let url = CallModel.mail(link, to: people, host: call.devices().name) else { return false }
        if openMail(url) {
            attempt { try change(id) { r in for one in people { r.ask(one) }; r.invited(people) } }
            return true
        }
        onProblem("No mail app opened. Copy the link instead, and paste it in a message.")
        return false
    }

    /// Sending the invite through your guest page's site. nil: it can't go that way, so your mail app is it.
    /// They are put on the room's list now, as each one's code says which time round they are on it, and calling what
    /// comes back is what sends.
    func siteMail(in id: String, to people: [String]) -> (() async -> InviteMail.Outcome)? {
        guard myEmail != nil, call.missing == nil, let link = roomLink(id), let secret = call.secret(), var room = find(id)?.room else { return nil }
        let turns = people.map { room.ask($0) }
        guard let request = InviteMail.request(link: link, to: people, turns: turns, reply: replies(), place: call.place(), secret: secret) else { return nil }
        attempt { try change(id) { r in for one in people { r.ask(one) } } }
        let post = post
        return { [weak self] in
            let outcome: InviteMail.Outcome
            do {
                let (data, status) = try await post(request)
                outcome = InviteMail.read(data, status: status)
            } catch {
                outcome = InviteMail.read(error)
            }
            // Whoever it went to, or may have gone to, was invited.
            let went: [String] = switch outcome {
            case let .answered(sent, failed, unsure): sent > 0 ? people.filter { !failed.contains($0) } : unsure
            case .unclear: people
            case .notSent: []
            }
            if let self, !went.isEmpty { self.attempt { try self.change(id) { $0.invited(went) } } }
            return outcome
        }
    }

    // MARK: Who may come in

    /// Your own address, which an invite by email needs: answers go there. nil: none yet.
    var myEmail: String? { GuestEmail.clean(replies()) }
    static let needsEmail = "Type your own email in Settings, Calls first: an invite needs it."

    /// Invites people to the room by email, through your site or else your mail app. What to tell you, nil when it went.
    func invite(_ people: [String], to id: String) async -> String? {
        guard canCall(id) else { return call.missing }
        guard myEmail != nil else { return Self.needsEmail }
        let people = Array(people.prefix(InviteMail.most))
        let next: InviteNext
        if let send = siteMail(in: id, to: people) { next = InviteNext(await send(), people: people) } else { return mailLink(in: id, to: people) ? "Your mail app has it ready." : "No mail app opened." }
        guard case let .mailApp(why) = next else { return next.says }
        return mailLink(in: id, to: people) ? why : "No mail app opened."
    }

    /// In the call now, under any name they have.
    func isIn(_ member: CallRoom.Member) -> Bool { call.guests.contains { member.identities.contains($0.id) } }

    /// At the door now: under a name in the call they have had, or with the email the site sealed for this visit.
    func isAtDoor(_ member: CallRoom.Member) -> Bool {
        waiting.contains { one in member.identities.contains(one.id) || member.email != nil && mails[one.visit]?.email == member.email }
    }

    /// People in a room, with you in your own. nil: not known.
    func inside(_ one: Listed) -> Int? {
        RoomWords.inside(here: one.id == here, guests: call.guests.count, calls: here == one.id || call.missing == nil, reachable: isReachable(one.room), heard: heads[one.id])
    }

    /// Somebody has a way in, so the call server is asked who is there.
    private func isReachable(_ room: CallRoom) -> Bool { !room.invites.isEmpty || room.link?.works() == true }

    /// Off the room's list, and out of the call if they are in it. Nothing they have lets them in again.
    func takeOff(_ member: CallRoom.Member, from id: String) {
        var ids: [String] = []
        do { try change(id) { ids = $0.takeOff(member) } } catch { return onProblem(error.localizedDescription) }
        guard here == id || call.room == id else { return }
        for guest in ids {
            if call.guests.contains(where: { $0.id == guest }) { call.remove(guest) } else { call.drop(guest) }
        }
    }

    /// A closed room, open again: a new link, and the same people, takes and name. Everybody has to be let in or invited again.
    @discardableResult func reopen(_ id: String, link: CallRoom.Link = .init()) -> Bool {
        guard find(id)?.room.state == .closed else { return false }
        guard !isFull else { onProblem(Self.fullWords); return false }
        do {
            try change(id) { r in
                (r.state, r.closed, r.last) = (.active, nil, Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)))
                r.replaceLink(with: link)
                // A link of their own from before stays ended. They are on the list by their email.
                for i in r.invites.indices where r.invites[i].ended == nil {
                    r.ask(r.invites[i].email, name: r.invites[i].name)
                    r.invites[i].ended = Date()
                }
            }
        } catch { onProblem(error.localizedDescription); return false }
        return true
    }

    /// A separate project prevents earlier, unrestricted links from addressing a client room.
    func saveHours(_ hours: ClientHours, name: String, editing id: String?) throws -> String {
        guard hours.valid, Double(hours.expires) > Date().timeIntervalSince1970, !call.place().site.isEmpty else {
            throw TakeLibrary.Problem("Choose valid hours, a future expiry and a guest site in Settings, Calls.")
        }
        if let id {
            guard let room = find(id)?.room, room.hours != nil, room.state == .active, here != id, call.room != id else {
                throw TakeLibrary.Problem("Leave this client room before changing hours.")
            }
            try change(id) { $0.hours = hours; $0.replaceLink(with: .init()) }
            if let old = room.link { call.closeDoor(CallNames.door(id, old.id)) }
            return id
        }
        var draft = CallRoom()
        draft.schema = CallRoom.clientSchema
        draft.hours = hours
        draft.replaceLink(with: .init())
        return try create(name, draft: draft)
    }

    /// The old link stops working now, and whoever waits with it is told. People in the call stay.
    func newLink(in id: String) {
        guard let was = find(id)?.room, was.state == .active else { return }
        if was.hours != nil && (here == id || call.room == id) { return onProblem("Leave the client room before replacing its link.") }
        do { try change(id) { $0.replaceLink(with: .init()) } } catch { return onProblem(error.localizedDescription) }
        if let old = was.link { call.closeDoor(CallNames.door(id, old.id)) }
        if id == here { noOneAtTheDoor() }
        others[id]?.waiting.removeAll { CallNames.isVisitor($0.id) }
        guard call.missing == nil, let link = roomLink(id) else { return }
        copyText(link)
        onShow("New link copied")
    }

    private func noOneAtTheDoor() {
        letting = letting.filter { one in !door.contains { $0.id == one.key } }
        for one in door { faces[one.id] = nil }
        (door, sent, told, nameless, unanswered, mails) = ([], [:], [:], [], 0, [:])
    }

    // MARK: Personal links, from before

    /// Puts somebody on the room's list. The same person keeps the link they have.
    func add(email: String, name: String, to id: String) throws -> CallRoom.Invite {
        guard find(id)?.room.hours == nil else { throw TakeLibrary.Problem("Use the client room link.") }
        guard let clean = GuestEmail.clean(email) else { throw TakeLibrary.Problem("Type your guest's whole email address.") }
        if let known = find(id)?.room.invites.last(where: { $0.email == clean && $0.works() }) { return known }
        let one = CallRoom.Invite(email: clean, name: name)
        try change(id) { $0.invites.append(one) }
        return one
    }

    /// Their own link. It is always the same one. nil: it couldn't be made, and why was said.
    func link(_ guest: String, in id: String) -> String? {
        guard let room = find(id)?.room, room.hours == nil, let one = room.invite(guest) else { return nil }
        return call.link(for: one, in: room.id)
    }

    /// A mail to them with their link, in your mail app. You send it.
    func mail(_ guest: String, in id: String) {
        guard let one = find(id)?.room.invite(guest), let link = link(guest, in: id),
              let url = CallModel.mail(link, to: one.email, host: call.devices().name) else { return }
        if !openMail(url) { onProblem("No mail app opened. Copy the link instead, and paste it in a message.") }
    }

    /// Their link stops working. If they are here, they go.
    func end(_ guest: String, in id: String) {
        attempt { try change(id) { r in if let i = r.invites.firstIndex(where: { $0.guest == guest }) { r.invites[i].ended = Date() } } }
        if let room = find(id)?.room, let one = (id == here ? call.state.waiting : others[id]?.waiting ?? []).first(where: { $0.id == guest }) { turnedAway(one, room) }
        if id == here {
            if call.guests.contains(where: { $0.id == guest }) { call.remove(guest) } else { call.drop(guest) }
        }
    }

    // MARK: In and out

    /// Goes into a room: your camera and mic are live, and its takes go in its project.
    /// `keepsProject`: a take is running, and new takes go on going where they did. Leaving then has nothing to put back.
    func enter(_ id: String, keepsProject: Bool = false) {
        guard here != id, let room = find(id), room.room.state == .active else { return }
        if !keepsProject, UserDefaults.standard.object(forKey: Self.beforeKey) == nil { UserDefaults.standard.set(library.current ?? "", forKey: Self.beforeKey) }
        visit()
        if !keepsProject { library.current = room.name }
        attempt { try change(id) { $0.last = Date() } }
        here = id
        (others[id], heads[id]) = (nil, nil)
        asking[id] = nil
        note(.entered, in: id)
        openCall(room.room)
        screenChanged()
        let turn = turn
        doorTask = Task { [weak self] in
            while !Task.isCancelled, let every = self?.doorEvery, self?.turn == turn {
                await self?.lookAtDoor()
                try? await Task.sleep(for: .seconds(every))
            }
        }
    }

    private func visit() {
        turn += 1
        doorTask?.cancel()
        doorTask = nil
        noOneAtTheDoor()
        (turned, spent, numbers) = ([], [], [:])
        (denied, out, letting, faces) = ([:], [], [:], [:])
        (seen, take, rolling, screenOn) = ([], nil, false, false)
    }

    /// Back to the lobby. The room stays, and its links work again when you are back.
    func leave() { go(open: true) }

    private func go(open: Bool) {
        guard let id = here else { return }
        if screenOn { note(.screenOff) }
        attempt { try change(id) { $0.last = Date(); $0.add(.init(.exited)) } }
        here = nil
        visit()
        call.end(open: open)
        if let before = UserDefaults.standard.object(forKey: Self.beforeKey) as? String { library.current = before.isEmpty ? nil : before }
        UserDefaults.standard.removeObject(forKey: Self.beforeKey)
    }

    /// Ends its links. Everything recorded stays, and the room is in the history.
    func close(_ id: String) { finish(id, .closed) }

    /// Takes it off the list. Its takes and files stay in its project.
    func delete(_ id: String) { finish(id, .deleted) }

    private func finish(_ id: String, _ state: CallRoom.State) {
        guard let was = find(id) else { return }
        do { try change(id) { r in r.state = state; if r.closed == nil { r.closed = Date(); r.add(.init(.closed)) } } } catch { return onProblem(error.localizedDescription) }
        (others[id], heads[id]) = (nil, nil)
        for link in links(was.room) { call.closeDoor(CallNames.door(id, link)) }
        if here == id { go(open: false) } else if was.room.state == .active { call.closeForGood(id) }
        library.reload()
    }

    // MARK: The door

    /// Who waits to come in: by the room's link, or with a personal link and the email it is for.
    var waiting: [CallKnock] {
        guard let room = now?.room else { return [] }
        let invited = call.state.waiting.filter { room.knows($0.id, proof: $0.proof) && denied[$0.id] != $0.visit && !out.contains($0.id) }
        return Array((invited + door.map { CallKnock(id: $0.id, name: label($0), proof: "", visit: $0.visit) }).prefix(Self.mostWaiting))
    }

    /// What somebody at the door is called: what they typed, or what they were called before, or Guest and a number.
    private func label(_ one: DoorGuest) -> String {
        if !one.name.isEmpty { return one.name }
        if let known = now?.room.guest(one.id) { return known.label }
        if let name = invitedName(one) { return name }
        return numbers[one.id].map { "Guest \($0)" } ?? "Your guest"
    }

    /// The name their invite has, when they typed none.
    private func invitedName(_ one: DoorGuest) -> String? {
        guard let mail = mails[one.visit], mail.invite != nil, let name = now?.room.person(mail.email)?.name, !name.isEmpty else { return nil }
        return name
    }

    /// The email somebody at the door gave, where you don't know them: anybody can type an address. nil: they are known, or gave none.
    func says(_ guest: String) -> String? {
        guard !wasHere(guest), let one = door.first(where: { $0.id == guest }) else { return nil }
        return mails[one.visit]?.email
    }

    /// An invite nobody opened yet, of this time round: one sent since you said no.
    private func isNewInvite(_ one: DoorGuest) -> Bool {
        guard let mail = mails[one.visit], let invite = mail.invite, let person = now?.room.person(mail.email) else { return false }
        return person.off == nil && person.turn == mail.turn && person.opened?[invite] == nil
    }

    /// Everybody without a name gets a number, and keeps it while you are in the room. One who types a name gives it back.
    private func number(_ people: [DoorGuest]) {
        let known = now?.room.guests ?? []
        for one in people where !one.name.isEmpty && !known.contains(where: { $0.identity == one.id }) { numbers[one.id] = nil }
        for one in people where one.name.isEmpty && numbers[one.id] == nil && !known.contains(where: { $0.identity == one.id }) {
            let taken = Set(numbers.values).union(known.compactMap(\.number))
            numbers[one.id] = (1...).first { !taken.contains($0) }
        }
    }

    /// Asks who waits at the door of the link of the room you are in.
    func lookAtDoor() async {
        guard let id = here, let room = now?.room, let link = room.link, link.works(), room.hours == nil || room.hours?.deadline() != nil, call.phase == .on, call.missing == nil, let secret = call.secret() else {
            if !door.isEmpty { noOneAtTheDoor() }
            return
        }
        let place = call.place(), name = CallNames.door(id, link.id), turn = turn
        guard let ask = CallServer.people(in: name, server: place.server, key: place.key, secret: secret) else { return }
        let data = await read(ask)
        // You left, or made a new link, while it was on its way.
        guard turn == self.turn, here == id, now?.room.link?.id == link.id else { return }
        guard let all = data.flatMap(CallServer.readDoor) else {
            // One lost answer changes nothing. After some, nobody knows who is there, or the empty door is gone.
            unanswered += 1
            if unanswered >= 3, !door.isEmpty { noOneAtTheDoor() }
            return
        }
        unanswered = 0
        spent.formIntersection(all.map(\.visit))
        mails = Dictionary(all.compactMap { one in one.mail.flatMap { DoorMail(sealed: $0, room: room.id, identity: one.id, secret: secret) }.map { (one.visit, $0) } }, uniquingKeysWith: { a, _ in a })
        for one in all where isNewInvite(one) { (turned, out) = (turned.subtracting([one.id]), out.subtracting([one.id])) }
        let people = sort(all, at: name, link, in: room) { turned.contains($0) || out.contains($0) }.filter { !spent.contains($0.visit) }
        letting = letting.filter { one in !CallNames.isVisitor(one.key) || people.contains { $0.id == one.key && $0.visit == one.value } }
        for one in door where !people.contains(where: { $0.id == one.id }) { (faces[one.id], sent[one.id]) = (nil, nil) }
        number(people)
        if people != door { door = people }
        for one in people {
            if let face = one.face, sent[one.id] != face, call.draw(one.id, face) { sent[one.id] = face }
            if !one.name.isEmpty || nameless.contains(one.visit) { hasAsked(CallKnock(id: one.id, name: label(one), proof: "", visit: one.visit), in: id) }
        }
        nameless = Set(people.filter(\.name.isEmpty).map(\.visit))
        forget(waiting, in: id)
        // Who comes in without a click. The room is asked again for each: an invite that one opened is not the next one's.
        for one in people where letting[one.id] != one.visit && now?.room.comesIn(one.id, mail: mails[one.visit]) == true { letInByLink(one.id, one.visit, clicked: false) }
    }

    /// Whoever still has no pass of their own gets one first, and whoever was sent away goes again. The others wait.
    private func sort(_ all: [DoorGuest], at door: String, _ link: CallRoom.Link, in room: CallRoom, _ gone: (String) -> Bool) -> [DoorGuest] {
        func again(_ one: DoorGuest) -> Bool { told[at(door, one.visit)].map { -$0.at.timeIntervalSinceNow > 6 } ?? true }
        told = told.filter { one in !one.key.hasPrefix(door + "/") || all.contains { at(door, $0.visit) == one.key } }
        for one in all where one.id == CallNames.anybody && again(one) {
            guard let secret = call.secret() else { break }
            // Written down first: from here on nobody comes in by this link without a click.
            do { try change(room.id) { $0.cameByLongLink() } } catch { onProblem(error.localizedDescription); break }
            let own = told[at(door, one.visit)]?.guest ?? one.keep.flatMap { RoomLink.guest(keep: $0, room: room.id, secret: secret) } ?? CallNames.newVisitor()
            told[at(door, one.visit)] = (own, Date())
            call.ownPass(own, visit: one.visit, door: door, room: room.id, until: link.until)
        }
        for one in all where CallNames.isVisitor(one.id) && gone(one.id) && again(one) {
            told[at(door, one.visit)] = (one.id, Date())
            call.turnAway(one.id, door: door)
        }
        return all.filter { CallNames.isVisitor($0.id) && !gone($0.id) }
    }

    /// Who you let in at the door is in the call.
    private func cameIn(_ guest: String, _ visit: String) {
        spent.insert(visit)
        letting[guest] = nil
        door.removeAll { $0.id == guest && $0.visit == visit }
        (faces[guest], sent[guest]) = (nil, nil)
    }

    /// The people at the door changed. A wrong email, or an ended link, never gets as far as you.
    private func knocked(_ all: [CallKnock]) {
        guard let room = now?.room else { return }
        // Gone, or here again as a new visit: asked about again.
        letting = letting.filter { one in CallNames.isVisitor(one.key) || all.contains { $0.id == one.key && $0.visit == one.value } }
        faces = faces.filter { one in CallNames.isVisitor(one.key) || all.contains { $0.id == one.key } }
        for one in all where !one.proof.isEmpty && !CallNames.isVisitor(one.id) {
            if !room.knows(one.id, proof: one.proof) {
                turnedAway(one, room)
                call.drop(one.id)
            } else if !out.contains(one.id) { hasAsked(one, in: room.id) }
        }
        denied = denied.filter { one in all.contains { $0.id == one.key && $0.visit == one.value } }
        forget(all + waiting, in: room.id)
        objectWillChange.send()
    }

    /// They were in the room since you came, and are at the door again.
    func isBack(_ guest: String) -> Bool { seen.contains(guest) }

    /// You let them in before, now or another day, and it is the same browser. A name says nothing about that, as anybody can type it.
    func wasHere(_ guest: String) -> Bool { isBack(guest) || now?.room.guest(guest) != nil }

    /// Lets in the one who is asking now. `visit`: which time they came. A click that comes late never lets in a newer one, who has to be asked about again.
    func letIn(_ guest: String, visit: String) {
        guard call.hasSeat(for: guest) else { return onProblem("Six people are in the room. Wait for someone to leave.") }
        if CallNames.isVisitor(guest) { return letInByLink(guest, visit) }
        guard let id = here, let room = now?.room, let one = call.state.waiting.first(where: { $0.id == guest && $0.visit == visit }), room.knows(guest, proof: one.proof) else { return }
        if letting[guest] != visit { note(.letIn, who: guest, name: one.name) }
        letting[guest] = visit
        call.admit(guest, visit: visit)
        attempt {
            try change(id) { r in
                guard let i = r.invites.firstIndex(where: { $0.guest == guest }) else { return }
                if r.invites[i].joined == nil { r.invites[i].joined = Date() }
                if r.invites[i].name.isEmpty { r.invites[i].name = one.name }
            }
        }
        offerAgain(guest, one.visit)
    }

    /// `clicked`: you did. Without a click only an invite says whose address it is, and it is written down before they get a pass.
    private func letInByLink(_ guest: String, _ visit: String, clicked: Bool = true) {
        let hours = now?.room.hours, deadline = hours?.deadline()
        guard hours == nil || deadline != nil, call.hasSeat(for: guest), let id = here, let link = now?.room.link, link.works(), !turned.contains(guest), !out.contains(guest),
              let one = door.first(where: { $0.id == guest && $0.visit == visit }) else { return }
        let name = label(one), mail = mails[visit], invited = invitedName(one)
        do {
            try change(id) { r in
                let known = r.guest(guest)
                // A code of an earlier time round isn't theirs to claim.
                let invite = mail.flatMap { m in r.person(m.email)?.turn == m.turn ? m.invite : nil }
                let email = r.proven(mail, by: guest) ?? known?.email ?? (clicked ? mail?.email : nil)
                r.letIn(.init(identity: guest, name: one.name.isEmpty ? known?.name ?? invited ?? "" : one.name, number: numbers[guest],
                              email: email, link: link.id), invite: email == mail?.email ? invite : nil)
            }
        } catch {
            onProblem(error.localizedDescription)
            guard clicked else { return }
        }
        guard call.pass(guest, visit: visit, name: name, door: CallNames.door(id, link.id), until: deadline) else { return }
        if letting[guest] != visit { note(.letIn, who: guest, name: name) }
        letting[guest] = visit
        offerAgain(guest, visit)
    }

    /// The call server didn't answer: the button is there again.
    private func offerAgain(_ guest: String, _ visit: String) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if self?.letting[guest] == visit { self?.letting[guest] = nil }
        }
    }

    /// Not now. With a personal link they can ask again. By the room's link they don't show up again until you leave the room.
    func deny(_ guest: String) {
        if CallNames.isVisitor(guest) {
            guard let id = here, let link = now?.room.link, let one = door.first(where: { $0.id == guest }) else { return }
            note(.turnedAway, who: guest, name: label(one), why: .you)
            let mail = mails[one.visit]
            attempt {
                try change(id) { r in
                    // Their address is sure only from an invite that is theirs. A typed one could be anybody's.
                    let theirs = mail.flatMap { m in m.invite.flatMap { i in r.person(m.email).flatMap { p in p.opened?[i] == nil || p.opened?[i] == guest ? m.email : nil } } }
                    r.refuse(guest, email: theirs)
                }
            }
            turned.insert(guest)
            told[at(CallNames.door(id, link.id), one.visit)] = (guest, Date())
            door.removeAll { $0.id == guest }
            (letting[guest], faces[guest], sent[guest]) = (nil, nil, nil)
            return call.turnAway(guest, door: CallNames.door(id, link.id))
        }
        let one = call.state.waiting.first { $0.id == guest }
        denied[guest] = one?.visit
        note(.turnedAway, who: guest, name: one?.name, why: .you)
        call.drop(guest)
    }

    // MARK: The other rooms

    var isWatching: Bool { polling != nil }

    /// Asks every few seconds who is at the other rooms, while one of them has a link.
    func watch(_ on: Bool) {
        guard on else { polling?.cancel(); polling = nil; (others, heads) = ([:], [:]); return }
        guard polling == nil else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.look()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func look() async {
        // The room that is still being left has guests who are only sending the rest.
        let rooms = active.filter { $0.id != here && $0.id != call.room && isReachable($0.room) }
        // Somebody can open the link of a closed one. It isn't open to be asked about, so they are told.
        let shut = all.filter { $0.room.state != .active && $0.id != here && $0.id != call.room && $0.room.invites.contains { $0.until > Date() } }
        let ended = all.flatMap { one in endedLinks(one.room).map { CallNames.door(one.id, $0) } }
        let doors = rooms.compactMap { one in one.room.link.flatMap { $0.works() ? CallNames.door(one.id, $0.id) : nil } }
        let place = call.place()
        guard call.isAdded(), !rooms.isEmpty || !shut.isEmpty || !ended.isEmpty, !place.server.isEmpty, !place.key.isEmpty, let secret = call.secret() else { if !others.isEmpty { others = [:] }; if !heads.isEmpty { heads = [:] }; return }
        guard let ask = CallServer.rooms((rooms + shut).map(\.id) + doors + ended, server: place.server, key: place.key, secret: secret), let data = await read(ask), let open = CallServer.readRooms(data) else { if !heads.isEmpty { heads = [:] }; return }
        for one in shut where open.contains(one.id) { call.closeForGood(one.id) }
        for one in ended where open.contains(one) { call.closeDoor(one) }
        var new: [String: People] = [:], count: [String: Int] = [:]
        for one in rooms {
            var here = People(), answered = false
            // The server has no such room: nobody is in it.
            if !open.contains(one.id) { count[one.id] = 0 }
            if open.contains(one.id), let ask = CallServer.people(in: one.id, server: place.server, key: place.key, secret: secret), let data = await read(ask), let people = CallServer.readPeople(data) {
                here = People(inside: people.inside.count, waiting: people.waiting.filter { one.room.knows($0.id, proof: $0.proof) })
                answered = true
                count[one.id] = people.inside.count
            }
            if let link = one.room.link, case let door = CallNames.door(one.id, link.id), open.contains(door),
               let ask = CallServer.people(in: door, server: place.server, key: place.key, secret: secret), let data = await read(ask), let people = CallServer.readDoor(data) {
                // You went in, or made a new link, while it was on its way: what is known now counts.
                guard self.here != one.id, find(one.id)?.room.link?.id == link.id, find(one.id)?.room.state == .active else { continue }
                here.waiting += sort(people, at: door, link, in: one.room) { _ in false }.map { CallKnock(id: $0.id, name: $0.name.isEmpty ? one.room.guest($0.id)?.label ?? "" : $0.name, proof: "", visit: $0.visit) }
                answered = true
            }
            guard answered, self.here != one.id else { continue }
            here.waiting = Array(here.waiting.prefix(Self.mostWaiting))
            for knock in here.waiting { hasAsked(knock, in: one.id) }
            forget(here.waiting, in: one.id)
            new[one.id] = here
        }
        if let here { (new[here], count[here]) = (nil, nil) }
        if new != others { others = new }
        if count != heads { heads = count }
    }

    /// Links that somebody can still open and that nobody answers any more: the replaced ones, and every one of a closed or deleted room.
    private func endedLinks(_ room: CallRoom) -> [String] {
        guard room.state != .active else { return room.oldLinks ?? [] }
        // No link works for longer than this.
        guard (room.closed ?? room.made).addingTimeInterval(Double(CallToken.inviteDays) * 86_400) > Date() else { return [] }
        return links(room)
    }

    private func links(_ room: CallRoom) -> [String] { (room.oldLinks ?? []) + (room.link.map { [$0.id] } ?? []) }

    // MARK: The chat

    private func said(_ line: ChatLine) {
        guard let id = here else { return }
        attempt { try change(id) { $0.chat.append(CallRoom.Said(at: line.at, from: line.from, to: line.to, name: line.name, text: line.text, only: line.only)) } }
    }

    // MARK: The session log

    /// Writes down one thing that happened. In the room you are in, or the one whose call is still ending.
    private func note(_ kind: CallRoom.Event.Kind, who: String? = nil, name: String? = nil, take: String? = nil, why: CallRoom.Event.Why? = nil, in id: String? = nil) {
        guard let id = id ?? here ?? call.room else { return }
        let known = who.map { find(id)?.room.invite($0)?.name ?? find(id)?.room.guest($0)?.label ?? "" }
        attempt { try change(id) { $0.add(.init(kind, who: who, name: name?.isEmpty == false ? name : known, take: take, why: why)) } }
    }

    private func mark(_ one: CallKnock, _ id: String) -> String { "\(id)/\(one.id)/\(one.visit)" }

    /// Once for each time they come. A page that doesn't say which time it is counts again once it was gone.
    private func hasAsked(_ one: CallKnock, in id: String) {
        let byLink = CallNames.isVisitor(one.id)
        guard !byLink || asking[id, default: 0] < Self.mostAsks, asked.insert(mark(one, id)).inserted else { return }
        // Their page comes to the door again by itself when you go in and out. They asked once.
        if let last = find(id)?.room.events?.last(where: { $0.who == one.id }), last.kind == CallRoom.Event.Kind.asked.rawValue, -last.at.timeIntervalSinceNow < 600 { return }
        if byLink { asking[id, default: 0] += 1 }
        note(.asked, who: one.id, name: one.name, in: id)
    }

    private func turnedAway(_ one: CallKnock, _ room: CallRoom) {
        guard refused.insert(mark(one, room.id)).inserted else { return }
        // Only somebody who was invited is written down: anybody else has no link of this room.
        guard let invite = room.invite(one.id) else { return }
        note(.turnedAway, who: one.id, name: one.name, why: invite.works() ? .email : .link, in: room.id)
    }

    private func forget(_ waiting: [CallKnock], in id: String) {
        let still = { (m: String) in !(m.hasPrefix(id + "/") && m.hasSuffix("/")) || waiting.contains { self.mark($0, id) == m } }
        (asked, refused) = (asked.filter(still), refused.filter(still))
    }

    private func takenOut(_ guest: String) {
        out.insert(guest)
        if CallNames.isVisitor(guest), let id = here ?? call.room { attempt { try change(id) { $0.refuse(guest) } } }
        guard inside.remove(guest) != nil else { return }
        weak.remove(guest)
        note(.removed, who: guest, name: call.typed(guest))
    }

    private func changed(_ id: String, _ new: CallState) {
        switch new.room {
        case .reconnecting: dropped = true; return
        // The page started over in the middle of a call.
        case .connecting: if !inside.isEmpty { dropped = true }; return
        case .connected:
            if dropped {
                dropped = false
                note(.reconnected, in: id)
                hold(id)
            }
        case .idle, .disconnected:
            (dropped, held) = (false, [])
            holding?.cancel()
        }
        // Whoever was taken out is on the list until the server let them go.
        let on = new.room == .connected ? new.guests.filter { !call.removed.contains($0.id) } : []
        held.subtract(on.map(\.id))
        for guest in inside.subtracting(on.map(\.id)).subtracting(held).sorted() {
            inside.remove(guest)
            weak.remove(guest)
            note(.left, who: guest, name: call.typed(guest), in: id)
        }
        for one in on {
            if inside.insert(one.id).inserted { note(seen.insert(one.id).inserted ? .joined : .reconnected, who: one.id, name: one.name, in: id) }
            if !one.isWeak { weak.remove(one.id) } else if weak.insert(one.id).inserted { note(.weak, who: one.id, name: one.name, in: id) }
        }
    }

    private func hold(_ id: String) {
        held = inside
        holding?.cancel()
        holding = Task { [weak self, holdFor] in
            try? await Task.sleep(for: .seconds(holdFor))
            guard !Task.isCancelled, let self, !held.isEmpty else { return }
            held = []
            if call.room == id { changed(id, call.state) }
        }
    }

    /// Once for a take and a guest, unless it changed: the rest can come another day.
    private func arrived(_ id: String, _ guest: String, _ take: String, _ whole: Bool) {
        let kind: CallRoom.Event.Kind = whole ? .arrived : .missing, two = [CallRoom.Event.Kind.arrived, .missing].map(\.rawValue)
        guard let room = find(id)?.room, room.events?.last(where: { $0.who == guest && $0.take == take && two.contains($0.kind) })?.kind != kind.rawValue else { return }
        note(kind, who: guest, name: call.typed(guest), take: take, in: id)
    }

    /// Record or Resume.
    func rolls(_ name: String) {
        guard here != nil, !rolling else { return }
        note(take == name ? .resume : .record, take: name)
        (take, rolling) = (name, true)
    }

    func paused() {
        guard rolling else { return }
        rolling = false
        note(.pause, take: take)
    }

    func stopped(thrown: Bool) {
        guard let was = take else { return }
        (take, rolling) = (nil, false)
        note(.stop, take: was, why: thrown ? .thrown : nil)
    }

    /// What you share came or went.
    func screenChanged() {
        guard here != nil, sharesScreen() != screenOn else { return }
        screenOn.toggle()
        note(screenOn ? .screenOn : .screenOff)
    }
}
