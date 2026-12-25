import AppKit
import Call
import SwiftUI

/// The Studio's lobby, in the Side panel: the open rooms and the closed ones. Your camera and mic are only previews here.
struct LobbyView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    @ObservedObject var call: CallModel
    @AppStorage("closedRoomsShown") private var history = false
    @State private var renaming: RoomsModel.Listed?
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                YouCard(model: model, call: call)
                Text("Only you see and hear this. Nothing is sent or recorded until you enter a room.")
                    .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    KitLabel("Active")
                    CountPill(rooms.active.count)
                    Spacer(minLength: 0)
                }
                if rooms.form == .room { RoomForm(model: model, rooms: rooms, id: nil) }
                if rooms.active.isEmpty, rooms.form != .room {
                    Text("Make a room for each guest or show. It keeps the same links and everything you record in it, until you close it.")
                        .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(rooms.active) { room($0) }
                if call.phase == .ending {
                    Label(call.status, systemImage: "arrow.down.circle").font(.kit(.small)).foregroundStyle(.quiet).monospacedDigit()
                }
                if !rooms.closed.isEmpty {
                    Button { history.toggle() } label: {
                        HStack(spacing: 8) {
                            KitLabel("Closed")
                            CountPill(rooms.closed.count)
                            Image(systemName: history ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.quiet)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).focusable(false).howTo("Rooms", "Rooms you closed, with everything in them.").accessibilityLabel(history ? "Hide closed rooms" : "Show closed rooms")
                    if history { ForEach(rooms.closed) { room($0) } }
                }
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 14)
        }
        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
        .alert("Rename the room", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Save") { if let one = renaming { model.attempt { try rooms.rename(one.id, to: name) } } }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: One room

    private func room(_ one: RoomsModel.Listed) -> some View {
        let on = rooms.picked == one.id, open = one.room.state == .active, people = rooms.others[one.id]
        return VStack(alignment: .leading, spacing: 8) {
            Button { rooms.picked = one.id } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: open ? "door.left.hand.open" : "door.left.hand.closed").font(.system(size: 13, weight: .medium)).frame(width: 18)
                        Text(one.name).font(.kit(.title)).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    if let people, people.inside + people.waiting.count > 0 { RoomPeople(inside: people.inside, waiting: people.waiting).padding(.leading, 26) }
                    Text(about(one)).font(.kit(.small)).foregroundStyle(.quiet).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.trailing, 40)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).accessibilityAddTraits(on ? .isSelected : [])
            if on, open {
                InviteRows(rooms: rooms, one: one)
                if rooms.form == .invite(one.id) { RoomForm(model: model, rooms: rooms, id: one.id) }
                Flow(spacing: 6, line: 6) {
                    Button { model.enterRoom(one.id) } label: { ShortLabel(name: "Enter room", icon: "arrow.right.circle", words: true) }
                        .buttonStyle(.pillMain).howTo("Rooms", "Your camera and mic go live, and whoever waits can be let in.")
                    if rooms.form != .invite(one.id) {
                        Button { rooms.form = .invite(one.id) } label: { ShortLabel(name: "Invite", icon: "envelope", words: true) }
                            .buttonStyle(.pill).howTo("Invite with a link", "Makes a link for one person.")
                    }
                }
                .controlSize(.small).focusable(false)
            } else if on {
                Flow(spacing: 6, line: 6) {
                    Button { model.openRoomTakes(one) } label: { ShortLabel(name: "Open in Cutting room", icon: "scissors", words: true) }.howTo("Rooms", "Every take recorded in it.")
                    Button { model.revealProject(one.name) } label: { ShortLabel(name: "Show in Finder", icon: "folder", words: true) }.howTo("Rooms", "The room's folder: its takes, each person's files and the chat.")
                }
                .buttonStyle(.pill).controlSize(.small).focusable(false)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.card, on: on)
        .overlay(alignment: .topTrailing) {
            PillMenu(arrow: false) { menu(one) } face: { Image(systemName: "ellipsis") }
                .focusable(false).fixedSize().padding(6).howTo("Rooms", "Rename, copy a link, close or delete.").accessibilityLabel("More for \(one.name)")
        }
        .contextMenu { menu(one) }
        .accessibilityElement(children: .contain).accessibilityLabel(one.name)
    }

    /// What is in it, in one line.
    private func about(_ one: RoomsModel.Listed) -> String {
        let takes = model.library.shown(in: one.name).count
        var out = [takes == 0 ? "No recordings yet" : takes == 1 ? "1 recording" : "\(takes) recordings"]
        if let closed = one.room.closed { out.append("closed \(closed.formatted(date: .abbreviated, time: .omitted))") } else if let last = one.room.last { out.append("last used \(last.formatted(date: .abbreviated, time: .omitted))") }
        return out.joined(separator: ", ")
    }

    @ViewBuilder private func menu(_ one: RoomsModel.Listed) -> some View {
        if one.room.state == .active {
            CopyLinks(rooms: rooms, one: one)
            Button("Rename Room...") { name = one.name; renaming = one }
        }
        Button("Open in Cutting Room") { model.openRoomTakes(one) }
        Button("Session Log...") { rooms.logOf = one.id }
        Button("Show in Finder") { model.revealProject(one.name) }
        Divider()
        if one.room.state == .active { Button("Close Room...") { model.askClose(one) } }
        Button("Delete Room...", role: .destructive) { model.askDelete(one) }
    }
}

/// How many are in a room, and who waits.
struct RoomPeople: View {
    let inside: Int
    let waiting: [CallKnock]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if inside > 0 { Text(inside == 1 ? "1 in the room" : "\(inside) in the room").foregroundStyle(.quiet) }
            if !waiting.isEmpty { Text("\(waiting.map { $0.name.isEmpty ? "Your guest" : $0.name }.formatted(.list(type: .and))) \(waiting.count == 1 ? "is" : "are") waiting").foregroundStyle(Kit.amber) }
        }
        .font(.kit(.small)).fixedSize(horizontal: false, vertical: true)
    }
}

/// Copy a link: one item, or one for each person.
struct CopyLinks: View {
    let rooms: RoomsModel
    let one: RoomsModel.Listed

    var body: some View {
        let open = one.room.invites.filter { $0.works() }
        if open.count > 1 {
            Menu("Copy Link") { ForEach(open) { i in Button("For \(i.label)") { rooms.copy(i.guest, in: one.id) } } }
        } else {
            Button(open.first.map { "Copy Link for \($0.label)" } ?? "Copy Link") { if let i = open.first { rooms.copy(i.guest, in: one.id) } }.disabled(open.isEmpty)
        }
    }
}

/// An address, or a name. An address too long for one line breaks after its @ or a dot, not in the middle of a word.
struct EmailText: View {
    let text: String
    init(_ text: String) { self.text = text }

    static func breaks(_ text: String) -> String {
        text.contains("@") ? text.replacingOccurrences(of: "@", with: "@\u{200B}").replacingOccurrences(of: ".", with: "\u{200B}.") : text
    }

    var body: some View { Text(Self.breaks(text)).lineLimit(4).fixedSize(horizontal: false, vertical: true).accessibilityLabel(text) }
}

/// Everyone who was invited, and what became of it.
struct InviteRows: View {
    @ObservedObject var rooms: RoomsModel
    let one: RoomsModel.Listed
    /// Who is in the call has a card already.
    var without: Set<String> = []

    var body: some View {
        let all = one.room.invites.filter { !without.contains($0.guest) }
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(all) { row($0) }
            }
        }
    }

    private func row(_ i: CallRoom.Invite) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: !i.works() ? "envelope.badge.shield.half.filled" : i.joined == nil ? "envelope" : "checkmark.circle").font(.system(size: 11, weight: .medium)).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                EmailText(i.label).font(.kit(.body)).foregroundStyle(.white)
                if !i.name.isEmpty { EmailText(i.email) }
                Text(Self.status(i)).fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if i.works() {
                PillMenu(arrow: false) {
                    Button("Email the Link Again...") { rooms.mail(i.guest, in: one.id) }
                    Button("Copy Link") { rooms.copy(i.guest, in: one.id) }
                    Divider()
                    Button("End Their Link", role: .destructive) { rooms.end(i.guest, in: one.id) }
                } face: { Image(systemName: "ellipsis") }
                    .controlSize(.small).fixedSize().focusable(false).howTo("Invite with a link", "Their link: email it again, copy it or end it.").accessibilityLabel("More for \(i.label)")
            }
        }
        .font(.kit(.small)).foregroundStyle(.quiet)
        .accessibilityElement(children: .contain).accessibilityLabel(i.label)
    }

    static func status(_ i: CallRoom.Invite) -> String {
        if i.ended != nil { return "Link ended" }
        if !i.works() { return "Link ran out" }
        if let joined = i.joined { return "Joined \(joined.formatted(.dateTime.month().day()))" }
        return "Invited \(i.sent.formatted(.dateTime.month().day()))"
    }
}

/// A new room, or one more guest. The link opens in your mail app: you send it.
struct RoomForm: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    @ObservedObject private var addOns = AddOnStore.shared
    /// nil: a new room.
    let id: String?
    @State private var room = ""
    @State private var email = ""
    @State private var name = ""
    @FocusState private var typing: Bool

    private var mails: Bool { !email.trimmingCharacters(in: .whitespaces).isEmpty }
    private var missing: String? { rooms.call.missing }
    private var off: Bool { !rooms.call.isAdded() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if id == nil { TextField("Room name, or your guest's", text: $room).focused($typing).onSubmit { go(copy: false) }.accessibilityLabel("Room name") }
            if off {
                // A room is for recording alone too, so only Invite asks.
                if id != nil {
                    Text("Guest calls are off. Turn them on to invite someone with a link. Nothing is downloaded.").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
            } else if let missing {
                Text(missing).font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
            } else {
                TextField(id == nil ? "Guest's email, now or later" : "Guest's email", text: $email).focused($typing, equals: id != nil).onSubmit { go(copy: false) }.accessibilityLabel("Guest's email")
                TextField("Guest's name", text: $name).onSubmit { go(copy: false) }.accessibilityLabel("Guest's name")
                Text("The link only works with this email. It opens in your mail app, and you send it.").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Flow(spacing: 6, line: 6) {
                if off, id != nil { AddOnOffer(store: addOns, id: .calls) } else if missing != nil, id != nil { CallSettingsButton { Text("Call settings...") } } else {
                    Button { go(copy: false) } label: { Text(id == nil ? mails ? "Create and email link" : "Create room" : "Email link") }.buttonStyle(.pillMain).disabled(id != nil && !mails)
                    if id != nil { Button("Copy link") { go(copy: true) }.disabled(!mails) }
                }
                Button("Cancel") { rooms.form = nil }
            }
            .buttonStyle(.pill).controlSize(.small).focusable(false)
        }
        .textFieldStyle(.kitBox)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.tile)
        .howTo(id == nil ? "Rooms" : "Invite with a link")
        .onAppear { typing = true }
        .onExitCommand { rooms.form = nil }
    }

    private func go(copy: Bool) {
        model.attempt {
            // The address is looked at first, so a slip never leaves a room behind.
            if mails, GuestEmail.clean(email) == nil { throw TakeLibrary.Problem("Type your guest's whole email address.") }
            let guest = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let into = try id ?? rooms.create(room.trimmingCharacters(in: .whitespaces).isEmpty ? guest : room)
            if mails {
                let one = try rooms.add(email: email, name: guest, to: into)
                if copy { rooms.copy(one.guest, in: into) } else { rooms.mail(one.guest, in: into) }
            }
            rooms.form = nil
        }
    }
}

/// Somebody at the door: who they are, how they look, and whether they come in.
struct KnockCard: View {
    @ObservedObject var rooms: RoomsModel
    let knock: CallKnock

    private var invite: CallRoom.Invite? { rooms.now?.room.invite(knock.id) }
    private var name: String { knock.name.isEmpty ? invite?.label ?? "Your guest" : knock.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).fill(.black.opacity(0.35))
                    if let face = rooms.faces[knock.id] { Image(nsImage: face).resizable().scaledToFill() } else { Image(systemName: "person.fill").foregroundStyle(.quiet) }
                }
                .frame(width: 88, height: 56).clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.kit(.title)).fixedSize(horizontal: false, vertical: true)
                    if let email = invite?.email { EmailText(email).font(.kit(.small)).foregroundStyle(.quiet) }
                    Text(rooms.isBack(knock.id) ? "Dropped out, and asks to come back in" : "Waiting to come in").font(.kit(.small)).foregroundStyle(Kit.amber)
                }
            }
            HStack(spacing: 6) {
                Button(rooms.letting[knock.id] == knock.visit ? "Letting in" : "Let in") { rooms.letIn(knock.id, visit: knock.visit) }.buttonStyle(.pillMain).disabled(rooms.letting[knock.id] == knock.visit)
                Button("Deny") { rooms.deny(knock.id) }.buttonStyle(.pill)
            }
            .controlSize(.small).focusable(false)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.card, on: true)
        .howTo("Let a guest in")
        .accessibilityElement(children: .contain).accessibilityLabel(rooms.isBack(knock.id) ? "\(name) is back and waiting" : "\(name) is waiting")
    }
}

/// The room you are in, in the Take bar: the other rooms, its links, and the way out.
struct RoomPill: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    var words = true

    var body: some View {
        if let now = rooms.now {
            let others = rooms.active.filter { $0.id != now.id }, waiting = rooms.waitingElsewhere
            PillMenu {
                if !others.isEmpty {
                    Section("Go to") {
                        ForEach(others) { one in
                            let n = rooms.others[one.id]?.waiting.count ?? 0
                            Button(n > 0 ? "\(one.name) (\(n) waiting)" : one.name) { model.leaveRoom(.to(one.id)) }
                        }
                    }
                }
                Button("Invite...") { StudioPanel.show(.people, model); rooms.form = .invite(now.id) }
                CopyLinks(rooms: rooms, one: now)
                Button("Session Log...") { rooms.logOf = now.id }
                Divider()
                Button("Back to Lobby") { model.leaveRoom() }
                Button("Close Room...") { model.askClose(now) }
                Button("Delete Room...", role: .destructive) { model.askDelete(now) }
            } face: {
                Image(systemName: "door.left.hand.open")
                if words { Text(now.name.count > 24 ? now.name.prefix(23) + "\u{2026}" : now.name) }
                if waiting > 0 { CountPill(waiting) }
            }
            .fixedSize().focusable(false).disabled(model.leaving != nil || model.state == .finishing)
            .howTo("Rooms", waiting > 0 ? "You are in \(now.name). \(waiting) waiting in another room." : "You are in \(now.name). Takes are saved in it.")
            .accessibilityLabel("Room: \(now.name)")
        }
    }
}

/// The Control bar in the lobby: into the room that is picked, or a new one.
struct LobbyBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    @Environment(\.fit) private var fit

    private var picked: RoomsModel.Listed? { rooms.picked.flatMap(rooms.find).flatMap { $0.room.state == .active ? $0 : nil } }

    var body: some View {
        HStack(spacing: 8 * fit) {
            if let picked {
                // A name too long for the button is on the list, and marked there.
                ControlButton(picked.name.count > 22 ? "Enter room" : "Enter \(picked.name)", "", "arrow.right.circle.fill", help: "Rooms", tip: "Enter room. Your camera and mic go live there.", tint: .green, filled: true) { model.enterRoom(picked.id) }
                    .frame(maxWidth: 320 * max(fit, 0.8))
            }
            ControlButton("New room", "", "plus", help: "Rooms", tip: "Makes a room. Up to five can be open.", filled: picked == nil) { StudioPanel.show(.people, model); rooms.form = .room }
                .frame(maxWidth: 190 * max(fit, 0.8))
        }
        .frame(maxWidth: .infinity)
        .environment(\.keylessControls, true)
    }
}
