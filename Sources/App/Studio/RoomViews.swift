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
                if rooms.form == .room { RoomForm(model: model, rooms: rooms) }
                if rooms.active.isEmpty, rooms.form != .room {
                    Text("Make a room for each guest or show. It has one link to share, and keeps everything you record in it, until you close it.")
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
                if rooms.form == .calls(one.id) { CallsOffer(rooms: rooms) }
                Flow(spacing: 6, line: 6) {
                    Button { model.enterRoom(one.id) } label: { ShortLabel(name: "Enter room", icon: "arrow.right.circle", words: true) }
                        .buttonStyle(.pillMain).howTo("Rooms", "Your camera and mic go live, and whoever waits can be let in.")
                    Button { model.copyLink(one.id) } label: { ShortLabel(name: "Copy link", icon: "link", words: true) }
                        .buttonStyle(.pill).howTo("Invite with a link", "Copies the room's link. Send it to anyone, and let them in when they come.")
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
            LinkItems(model: model, rooms: rooms, one: one)
            Divider()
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

    /// Their names, or only how many when it is a crowd or somebody gave no name.
    static func words(_ waiting: [CallKnock]) -> String {
        if waiting.count == 1 { return "\(waiting[0].name.isEmpty ? "Your guest" : waiting[0].name) is waiting" }
        guard waiting.count <= 3, !waiting.contains(where: \.name.isEmpty) else { return "\(waiting.count) are waiting" }
        return "\(waiting.map(\.name).formatted(.list(type: .and))) are waiting"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if inside > 0 { Text(inside == 1 ? "1 in the room" : "\(inside) in the room").foregroundStyle(.quiet) }
            if !waiting.isEmpty { Text(Self.words(waiting)).foregroundStyle(Kit.amber) }
        }
        .font(.kit(.small)).fixedSize(horizontal: false, vertical: true)
    }
}

/// The room's link, in a menu: one for everybody. Links from before, for one person each, can only be ended.
struct LinkItems: View {
    let model: AppModel
    let rooms: RoomsModel
    let one: RoomsModel.Listed

    var body: some View {
        Button("Copy Link") { model.copyLink(one.id) }
        Button("Email Link...") { model.copyLink(one.id, mail: true) }
        if one.room.link != nil { Button("New Link...") { model.askNewLink(one) } }
        let old = one.room.invites.filter { $0.works() }
        if !old.isEmpty {
            Menu("Personal Links") { ForEach(old) { i in Button("End \(i.label)'s Link") { rooms.end(i.guest, in: one.id) } } }
        }
    }
}

/// A new room only needs a name, and not even that.
struct RoomForm: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    @State private var room = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Room name", text: $room).focused($typing).onSubmit(go).accessibilityLabel("Room name")
            Flow(spacing: 6, line: 6) {
                Button("Create room", action: go).buttonStyle(.pillMain)
                Button("Cancel") { rooms.form = nil }
            }
            .buttonStyle(.pill).controlSize(.small).focusable(false)
        }
        .textFieldStyle(.kitBox)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.tile)
        .howTo("Rooms")
        .onAppear { typing = true }
        .onExitCommand { rooms.form = nil }
    }

    private func go() {
        model.attempt {
            try rooms.create(room)
            rooms.form = nil
        }
    }
}

/// A link was asked for, and guest calls are off or not set up.
struct CallsOffer: View {
    @ObservedObject var rooms: RoomsModel
    @ObservedObject private var addOns = AddOnStore.shared

    var body: some View {
        let off = !rooms.call.isAdded()
        VStack(alignment: .leading, spacing: 8) {
            if off {
                Text("Guest calls are off. Turn them on to share a link. Nothing is downloaded.").foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(rooms.call.missing ?? "Calls are set up. Copy the link again.").foregroundStyle(rooms.call.missing == nil ? Kit.quiet : Kit.amber).fixedSize(horizontal: false, vertical: true)
            }
            Flow(spacing: 6, line: 6) {
                if off { AddOnOffer(store: addOns, id: .calls) } else if rooms.call.missing != nil { CallSettingsButton { Text("Call settings...") } }
                Button("Cancel") { rooms.form = nil }
            }
            .buttonStyle(.pill).controlSize(.small).focusable(false)
        }
        .font(.kit(.small))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.tile)
        .howTo("Invite with a link")
        .onExitCommand { rooms.form = nil }
    }
}

/// Everybody at the door, in one quiet list: how they look, what they are called, and whether they come in.
struct WaitingList: View {
    @ObservedObject var rooms: RoomsModel

    var body: some View {
        let all = rooms.waiting
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                KitLabel("Waiting (\(all.count))")
                ForEach(all) { row($0) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .plate(Kit.Corner.card, on: true)
            .howTo("Let a guest in")
            .accessibilityElement(children: .contain)
        }
    }

    private func row(_ one: CallKnock) -> some View {
        let name = one.name.isEmpty ? rooms.now?.room.invite(one.id)?.label ?? "Your guest" : one.name, going = rooms.letting[one.id] == one.visit
        let face = ZStack {
            Rectangle().fill(.black.opacity(0.35))
            if let face = rooms.faces[one.id] { Image(nsImage: face).resizable().scaledToFill() } else { Image(systemName: "person.fill").font(.system(size: 11)).foregroundStyle(.quiet) }
        }
        .frame(width: 40, height: 28).clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous)).accessibilityHidden(true)
        let who = VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.kit(.body)).lineLimit(2)
            if rooms.wasHere(one.id) { Text(rooms.isBack(one.id) ? "Dropped out" : "Was here before").font(.kit(.small)).foregroundStyle(Kit.amber) }
        }
        let choice = HStack(spacing: 6) {
            Button(going ? "Letting in" : "Let in") { rooms.letIn(one.id, visit: one.visit) }.buttonStyle(.pillMain).disabled(going).accessibilityLabel("Let \(name) in")
            Button("Deny") { rooms.deny(one.id) }.buttonStyle(.pill).accessibilityLabel("Deny \(name)")
        }
        .controlSize(.small).focusable(false).fixedSize()
        // In a narrow panel the buttons are under the name, so a name is never cut to a few letters.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { face; who.frame(minWidth: 110, idealWidth: 110, maxWidth: .infinity, alignment: .leading); choice }
            HStack(alignment: .top, spacing: 8) { face; VStack(alignment: .leading, spacing: 4) { who; choice }.frame(maxWidth: .infinity, alignment: .leading) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(rooms.isBack(one.id) ? "\(name) is back and waiting" : "\(name) is waiting")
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
                LinkItems(model: model, rooms: rooms, one: now)
                Divider()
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
