import AppKit
import Call
import SwiftUI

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
        Button("Invite by Email...") { model.copyLink(one.id, mail: true) }
        if one.room.link != nil { Button("New Link...") { model.askNewLink(one) } }
        let old = one.room.invites.filter { $0.works() }
        if !old.isEmpty {
            Menu("Personal Links") { ForEach(old) { i in Button("End \(i.label)'s Link") { rooms.end(i.guest, in: one.id) } } }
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
            // Typed by them, so it is what they say and no more.
            if let says = rooms.says(one.id) { Text("Says they are \(says)").font(.kit(.small)).foregroundStyle(.quiet).lineLimit(2).truncationMode(.middle) }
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

/// The room you are in, in the Take bar: its name and that it is active, then the two ways out, with words.
/// The name's menu has the other rooms and the link.
struct RoomPill: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    /// Off where there is no room for words. The two ways out keep theirs, and the name goes.
    var words = true

    var body: some View {
        if let now = rooms.now {
            HStack(spacing: 6) {
                name(now)
                Button { model.askLeave() } label: { Text("Leave") }
                    .howTo("Leave a room", "Leave. It asks whether the room stays active or is closed.")
                Button { model.askClose(now) } label: { Text("Close room") }
                    .howTo("Leave a room", "Close room. Its link stops and nobody can come in. Everything recorded stays.")
            }
            .buttonStyle(.pill).fixedSize().focusable(false).disabled(model.leaving != nil || model.state == .finishing).tourStop(.room)
        }
    }

    private func name(_ now: RoomsModel.Listed) -> some View {
        let others = rooms.active.filter { $0.id != now.id }, waiting = rooms.waitingElsewhere
        return PillMenu {
            if !others.isEmpty {
                Section("Go to") {
                    ForEach(others) { one in
                        let n = rooms.others[one.id]?.waiting.count ?? 0
                        Button(n > 0 ? "\(one.name) (\(n) waiting)" : one.name) { model.openRoom(one.id) }
                    }
                }
            }
            LinkItems(model: model, rooms: rooms, one: now)
            Divider()
            Button("Session Log...") { rooms.logOf = now.id }
            Button("Delete Room...", role: .destructive) { model.askDelete(now) }
        } face: {
            Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
            if words {
                Text(now.name.count > 24 ? now.name.prefix(23) + "\u{2026}" : now.name)
                Text("Active").foregroundStyle(.quiet)
            }
            if waiting > 0 { CountPill(waiting) }
        }
        .howTo("Rooms", waiting > 0 ? "You are in \(now.name). \(waiting) waiting in another room." : "You are in \(now.name), an active room. Takes are saved in it.")
        .accessibilityLabel("Room: \(now.name), active")
    }
}
