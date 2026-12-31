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
        if one.room.link != nil && (one.room.hours == nil || rooms.here != one.id) { Button("New Link...") { model.askNewLink(one) } }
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
                HStack(spacing: 8) { KitLabel("At the door"); CountPill(all.count) }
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

/// The room you are in, in the Take bar: its name, and how many people are in it. Its menu has the other rooms, the link,
/// and the ways out, for when the panel is hidden.
struct RoomPill: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel
    @ObservedObject var call: CallModel
    /// Off where there is no room for words. The name goes, and the count stays.
    var words: Bool

    init(model: AppModel, rooms: RoomsModel, words: Bool = true) { (self.model, self.rooms, call, self.words) = (model, rooms, model.call, words) }

    var body: some View {
        if let now = rooms.now {
            name(now).buttonStyle(.pill).fixedSize().focusable(false).disabled(model.leaving != nil || model.state == .finishing)
        }
    }

    private func name(_ now: RoomsModel.Listed) -> some View {
        let others = rooms.active.filter { $0.id != now.id }, waiting = rooms.waitingElsewhere, inside = 1 + call.guests.count
        return PillMenu {
            if !others.isEmpty {
                Section("Go to") {
                    ForEach(others) { one in
                        let n = rooms.others[one.id]?.waiting.count ?? 0
                        Button(n > 0 ? "\(one.name) (\(n) waiting)" : rooms.isLive(one) ? one.name : "\(one.name) (saved)") { model.openRoom(one.id) }
                    }
                }
            }
            LinkItems(model: model, rooms: rooms, one: now)
            Toggle("Guest pointers", isOn: $call.allowsPointers).howTo("Point together, step by step")
            Divider()
            Button("Session Log...") { rooms.logOf = now.id }
            Divider()
            Button("Leave Room") { model.askLeave() }
            Button("Close Room...") { model.askClose(now) }
            Button("Delete Room...", role: .destructive) { model.askDelete(now) }
        } face: {
            Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
            if words { Text(now.name.count > 24 ? now.name.prefix(23) + "\u{2026}" : now.name) }
            PeopleCount(inside)
            // Beside the count of your own room, so it is marked as somebody at another door.
            if waiting > 0 { WaitingBadge(count: waiting) }
        }
        .howTo("Rooms", waiting > 0 ? "You are in \(now.name). \(waiting) waiting in another room." : "You are in \(now.name). \(RoomWords.people(inside)) in it. Takes are saved in it.")
        .accessibilityLabel("Room: \(now.name), \(RoomWords.people(inside))" + (waiting > 0 ? ", \(waiting) waiting in another room" : ""))
    }
}

/// How many people, with a small person beside the number.
struct PeopleCount: View {
    let count: Int
    init(_ count: Int) { self.count = count }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "person.fill").font(.system(size: 9))
            Text("\(count)").font(.system(size: 11.5)).monospacedDigit()
        }
        .foregroundStyle(.quiet).fixedSize()
    }
}

/// How many wait at a door, in amber.
struct WaitingBadge: View {
    let count: Int
    var body: some View { Text("\(count)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(.black).padding(.horizontal, 6).padding(.vertical, 1).background(Kit.amber, in: Capsule()) }
}

/// The sums and words of who is in a room, waited for and at the door.
enum RoomWords {
    static let sent = "Invite sent"

    /// People in a room. Yours: you and your guests. Another: none while nobody can reach it, else what the call server last
    /// said. nil: not known, so nothing is shown.
    static func inside(here: Bool, guests: Int, calls: Bool, reachable: Bool, heard: Int?) -> Int? {
        if here { return 1 + guests }
        guard calls else { return nil }
        return reachable ? heard : 0
    }

    static func people(_ n: Int) -> String { n == 1 ? "1 person" : "\(n) people" }

    /// What a room's row in the sidebar is, in words.
    static func row(_ name: String, here: Bool, waiting: Int, inside: Int?) -> String {
        [name, here ? "you are in it" : nil, inside.map { $0 == 0 ? "empty" : people($0) }, waiting > 0 ? "\(waiting) waiting" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    static func rowTip(here: Bool) -> String { here ? "The room you are in." : "Still open, so its link works. Click to go in, or close it." }

    /// How somebody on the list stands who is not here, in the order they are listed.
    enum Stands: Int {
        case waiting, notInvited, was
        var words: String { switch self { case .waiting: "Waiting for them"; case .notInvited: "Not invited yet"; case .was: "Was here" } }
        var icon: String { switch self { case .waiting: "hourglass"; case .notInvited: "envelope"; case .was: "checkmark" } }
    }

    static func stands(_ one: CallRoom.Member) -> Stands { one.joined != nil ? .was : one.invited != nil ? .waiting : .notInvited }

    /// Who is listed under Invited: not whoever is in the room, and not whoever is at the door.
    static func invited(_ all: [CallRoom.Member], isIn: (CallRoom.Member) -> Bool, atDoor: (CallRoom.Member) -> Bool) -> [CallRoom.Member] {
        all.filter { !isIn($0) && !atDoor($0) }.enumerated()
            .sorted { (stands($0.element).rawValue, $0.offset) < (stands($1.element).rawValue, $1.offset) }.map(\.element)
    }

    /// Up to two letters of a name. nil: no name.
    static func initials(_ name: String) -> String? {
        let letters = name.split(separator: " ").compactMap(\.first).filter(\.isLetter)
        guard let first = letters.first else { return nil }
        return (letters.count > 1 ? "\(first)\(letters[letters.count - 1])" : "\(first)").uppercased()
    }

    /// What the button of a hidden panel says. nil: nothing, and it is only its icon.
    static func atButton(waiting: [String], unread: Int) -> String? {
        if waiting.count == 1 { return "\(waiting[0].isEmpty ? "Your guest" : waiting[0]) is waiting" }
        if !waiting.isEmpty { return "\(waiting.count) are waiting" }
        return unread > 1 ? "\(unread) new messages" : unread == 1 ? "1 new message" : nil
    }
}
