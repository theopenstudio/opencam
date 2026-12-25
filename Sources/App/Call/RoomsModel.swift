import AppKit
import Call
import Combine
import Document
import Foundation

/// The Studio's rooms: up to five open ones, each with the same links, its own project and everything recorded in it, and the closed ones.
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
    /// The one that is selected in the lobby.
    @Published var picked: String?
    /// The room you are in. nil: the lobby.
    @Published private(set) var here: String?
    /// The rooms you aren't in, as the call server says.
    @Published private(set) var others: [String: People] = [:]
    /// How whoever waits in this room looks now.
    @Published private(set) var faces: [String: NSImage] = [:]
    /// What is being filled in, in the Side panel.
    enum Form: Equatable { case room, invite(String) }
    @Published var form: Form?
    /// Pressed Let in, and not inside yet: the guest, and which visit of theirs.
    @Published private(set) var letting: [String: String] = [:]

    /// Let in during this visit: they come back by themselves after a dropped connection.
    private var admitted: Set<String> = []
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
        call.enter(room.id, chat: room.chat.map { ChatLine(from: $0.from, to: $0.to, name: $0.name, text: $0.text, only: $0.only) })
    }

    // MARK: The list

    var active: [Listed] { all.filter { $0.room.state == .active }.sorted { ($0.room.last ?? $0.room.made) > ($1.room.last ?? $1.room.made) } }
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
        if picked.flatMap(find)?.room.state == .deleted || picked.flatMap(find) == nil { picked = nil }
        if picked == nil { picked = active.first?.id }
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

    /// A new room, with a project of its own. `name` empty: Room 1, 2 and so on.
    @discardableResult func create(_ name: String = "") throws -> String {
        guard !isFull else { throw TakeLibrary.Problem("Five rooms are open. Close one first. Closing keeps everything in it.") }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines), base = typed.isEmpty ? "Room" : typed
        // A guest you met before gets a room with a number, never the old one's folder.
        var made: String?, first: Error?
        for n in 1...99 {
            do { made = try library.addProject(typed.isEmpty ? "\(base) \(n)" : n == 1 ? base : "\(base) \(n)", open: false); break } catch { if first == nil { first = error } }
        }
        guard let made else { throw first ?? TakeLibrary.Problem("The room could not be made.") }
        let room = CallRoom()
        try room.write(in: Package.url(made, in: library.root))
        all.append(.init(room: room, name: made))
        picked = room.id
        return room.id
    }

    func rename(_ id: String, to name: String) throws {
        guard let old = find(id), name.trimmingCharacters(in: .whitespacesAndNewlines) != old.name else { return }
        // Guests' files are being written in the folder.
        guard here != id, call.room != id else { throw TakeLibrary.Problem("Leave the room first. Then you can rename it.") }
        try library.renameProject(old.name, to: name)
        reload()
    }

    // MARK: Invites

    /// Puts somebody on the room's list. The same person keeps the link they have.
    func add(email: String, name: String, to id: String) throws -> CallRoom.Invite {
        guard let clean = GuestEmail.clean(email) else { throw TakeLibrary.Problem("Type your guest's whole email address.") }
        if let known = find(id)?.room.invites.last(where: { $0.email == clean && $0.works() }) { return known }
        let one = CallRoom.Invite(email: clean, name: name)
        try change(id) { $0.invites.append(one) }
        return one
    }

    /// Their own link. It is always the same one. nil: it couldn't be made, and why was said.
    func link(_ guest: String, in id: String) -> String? {
        guard let room = find(id)?.room, let one = room.invite(guest) else { return nil }
        return call.link(for: one, in: room.id)
    }

    /// A mail to them with their link, in your mail app. You send it.
    func mail(_ guest: String, in id: String) {
        guard let one = find(id)?.room.invite(guest), let link = link(guest, in: id),
              let url = CallModel.mail(link, to: one.email, host: call.devices().name) else { return }
        if !openMail(url) { onProblem("No mail app opened. Copy the link instead, and paste it in a message.") }
    }

    func copy(_ guest: String, in id: String) {
        guard let one = find(id)?.room.invite(guest), let link = link(guest, in: id) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        onShow("Link for \(one.label) copied")
    }

    /// Their link stops working. If they are here, they go.
    func end(_ guest: String, in id: String) {
        attempt { try change(id) { r in if let i = r.invites.firstIndex(where: { $0.guest == guest }) { r.invites[i].ended = Date() } } }
        admitted.remove(guest)
        if let room = find(id)?.room, let one = (id == here ? call.state.waiting : others[id]?.waiting ?? []).first(where: { $0.id == guest }) { turnedAway(one, room) }
        if id == here {
            if call.state.waiting.contains(where: { $0.id == guest }) { call.drop(guest) } else if call.guests.contains(where: { $0.id == guest }) { call.remove(guest) }
        }
    }

    // MARK: In and out

    /// Goes into a room: your camera and mic are live, and its takes go in its project.
    func enter(_ id: String) {
        guard here != id, let room = find(id), room.room.state == .active else { return }
        if UserDefaults.standard.object(forKey: Self.beforeKey) == nil { UserDefaults.standard.set(library.current ?? "", forKey: Self.beforeKey) }
        visit()
        library.current = room.name
        attempt { try change(id) { $0.last = Date() } }
        (here, picked) = (id, id)
        others[id] = nil
        note(.entered, in: id)
        openCall(room.room)
        screenChanged()
    }

    private func visit() {
        (admitted, denied, out, letting, faces) = ([], [:], [], [:], [:])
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
        others[id] = nil
        if here == id { go(open: false) } else if was.room.state == .active { call.closeForGood(id) }
        if state == .deleted, picked == id { picked = active.first?.id }
        library.reload()
    }

    // MARK: The door

    /// Who may come in with the email they typed, and isn't in yet.
    var waiting: [CallKnock] {
        guard let room = now?.room else { return [] }
        return call.state.waiting.filter { room.knows($0.id, proof: $0.proof) && denied[$0.id] != $0.visit && !out.contains($0.id) }
    }

    /// The people at the door changed. A wrong email, or an ended link, never gets as far as you.
    private func knocked(_ all: [CallKnock]) {
        guard let room = now?.room else { return }
        // Gone, or here again as a new visit: asked about again.
        letting = letting.filter { one in all.contains { $0.id == one.key && $0.visit == one.value } }
        faces = faces.filter { one in all.contains { $0.id == one.key } }
        for one in all where !one.proof.isEmpty {
            if !room.knows(one.id, proof: one.proof) {
                turnedAway(one, room)
                call.drop(one.id)
            } else if admitted.contains(one.id) {
                if letting[one.id] == nil { letIn(one.id) }
            } else if !out.contains(one.id) { hasAsked(one, in: room.id) }
        }
        denied = denied.filter { one in all.contains { $0.id == one.key && $0.visit == one.value } }
        forget(all, in: room.id)
        objectWillChange.send()
    }

    func letIn(_ guest: String) {
        guard let id = here, let room = now?.room, let one = call.state.waiting.first(where: { $0.id == guest }), room.knows(guest, proof: one.proof) else { return }
        if admitted.insert(guest).inserted { note(.letIn, who: guest, name: one.name) }
        letting[guest] = one.visit
        call.admit(guest)
        attempt {
            try change(id) { r in
                guard let i = r.invites.firstIndex(where: { $0.guest == guest }) else { return }
                if r.invites[i].joined == nil { r.invites[i].joined = Date() }
                if r.invites[i].name.isEmpty { r.invites[i].name = one.name }
            }
        }
        // The call server didn't answer: the button is there again.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if self?.letting[guest] == one.visit { self?.letting[guest] = nil }
        }
    }

    /// Not now. Their link still works, so they can ask again.
    func deny(_ guest: String) {
        let one = call.state.waiting.first { $0.id == guest }
        admitted.remove(guest)
        denied[guest] = one?.visit
        note(.turnedAway, who: guest, name: one?.name, why: .you)
        call.drop(guest)
    }

    // MARK: The other rooms

    /// Asks every few seconds who is at the other rooms, while the Studio is open.
    func watch(_ on: Bool) {
        guard on else { polling?.cancel(); polling = nil; others = [:]; return }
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
        let rooms = active.filter { $0.id != here && $0.id != call.room && !$0.room.invites.isEmpty }
        // Somebody can open the link of a closed one. It isn't open to be asked about, so they are told.
        let shut = all.filter { $0.room.state != .active && $0.id != here && $0.id != call.room && $0.room.invites.contains { $0.until > Date() } }
        let place = call.place()
        guard call.isAdded(), !rooms.isEmpty || !shut.isEmpty, !place.server.isEmpty, !place.key.isEmpty, let secret = call.secret() else { if !others.isEmpty { others = [:] }; return }
        guard let ask = CallServer.rooms((rooms + shut).map(\.id), server: place.server, key: place.key, secret: secret), let data = await read(ask), let open = CallServer.readRooms(data) else { return }
        for one in shut where open.contains(one.id) { call.closeForGood(one.id) }
        var new: [String: People] = [:]
        for one in rooms where open.contains(one.id) {
            guard let ask = CallServer.people(in: one.id, server: place.server, key: place.key, secret: secret), let data = await read(ask), let people = CallServer.readPeople(data) else { continue }
            for knock in people.waiting where one.room.knows(knock.id, proof: knock.proof) { hasAsked(knock, in: one.id) }
            forget(people.waiting, in: one.id)
            new[one.id] = People(inside: people.inside.count, waiting: people.waiting.filter { one.room.knows($0.id, proof: $0.proof) })
        }
        if let here { new[here] = nil }
        if new != others { others = new }
    }

    // MARK: The chat

    private func said(_ line: ChatLine) {
        guard let id = here else { return }
        attempt { try change(id) { $0.chat.append(CallRoom.Said(at: Date(), from: line.from, to: line.to, name: line.name, text: line.text, only: line.only)) } }
    }

    // MARK: The session log

    /// Writes down one thing that happened. In the room you are in, or the one whose call is still ending.
    private func note(_ kind: CallRoom.Event.Kind, who: String? = nil, name: String? = nil, take: String? = nil, why: CallRoom.Event.Why? = nil, in id: String? = nil) {
        guard let id = id ?? here ?? call.room else { return }
        let known = who.map { find(id)?.room.invite($0)?.name ?? "" }
        attempt { try change(id) { $0.add(.init(kind, who: who, name: name?.isEmpty == false ? name : known, take: take, why: why)) } }
    }

    private func mark(_ one: CallKnock, _ id: String) -> String { "\(id)/\(one.id)/\(one.visit)" }

    /// Once for each time they come. A page that doesn't say which time it is counts again once it was gone.
    private func hasAsked(_ one: CallKnock, in id: String) {
        guard asked.insert(mark(one, id)).inserted else { return }
        // Their page comes to the door again by itself when you go in and out. They asked once.
        if let last = find(id)?.room.events?.last(where: { $0.who == one.id }), last.kind == CallRoom.Event.Kind.asked.rawValue, -last.at.timeIntervalSinceNow < 600 { return }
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
        admitted.remove(guest)
        out.insert(guest)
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
        var on = new.room == .connected ? new.guests.filter { !call.removed.contains($0.id) } : []
        // A page can keep the pass it had once it was let in, and come back with it past the door. An ended link ends that too.
        for one in on where find(id)?.room.invite(one.id)?.ended != nil { call.remove(one.id) }
        on.removeAll { call.removed.contains($0.id) }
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
