import AppKit
import Call
import Document
import Editing
import SwiftUI

/// The Side panel, beside the Stage in the Studio: People, Script and Show. The chat is a panel of its own (`FloatingChat`), with a button here. It can be made narrow, or hidden for a bigger picture.
struct StudioPanel: View {
    enum Tab: String { case people, script, show, settings }

    static let hiddenKey = "studioPanelHidden", widthKey = "studioPanelWidth", tabKey = "studioTab"

    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @ObservedObject var call: CallModel
    @ObservedObject var rooms: RoomsModel
    @AppStorage(StudioPanel.tabKey) private var picked = Tab.people
    @AppStorage(StudioPanel.hiddenKey) private var hidden = false
    /// Nothing but the picture and this panel: the bar above the picture fades away, so the panel hides itself.
    private let filled: Bool

    init(model: AppModel, prompter: PrompterModel, filled: Bool = false) {
        (self.model, self.prompter, call, rooms, self.filled) = (model, prompter, model.call, model.rooms, filled)
    }

    private var tab: Tab { picked }
    private var tabs: [(tag: Tab, name: String, icon: String)] {
        [people(waiting: rooms.waiting.count), (.script, "Script", "text.alignleft"), (.show, "Show", "star.square.on.square")]
    }

    /// Says so when somebody is at the door, as their card can't be seen from another tab.
    private func people(waiting: Int) -> (tag: Tab, name: String, icon: String) {
        waiting > 0 && tab != .people ? (.people, "\(waiting) waiting", "hand.raised.fill") : (.people, "People", "person.2")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                KitTabs(tabs: tabs, picked: Binding(get: { tab }, set: pick)).howTo("Side panel")
                Spacer(minLength: 0)
                if call.isOn { ChatButton(model.floating).tourStop(.chat) }
                Button { pick(tab == .settings ? .people : .settings) } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.round).overlay { if tab == .settings { Circle().strokeBorder(.white.opacity(0.7)).allowsHitTesting(false) } }.accessibilityAddTraits(tab == .settings ? .isSelected : []).focusable(false).howTo("Studio settings").accessibilityLabel("Studio settings")
                if filled {
                    Button { hidden = true } label: { Image(systemName: "sidebar.right") }
                        .buttonStyle(.round).focusable(false).howTo("Side panel", "Hide the Side panel, for a bigger picture. The button above the picture brings it back.").accessibilityLabel("Hide the Side panel")
                }
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
            if tab == .script {
                PrompterHeader(model: model)
                PrompterView(model: prompter, overlay: false)
            } else if tab == .show {
                OnScreenPanel(model: model.onScreen, scene: model.scene)
            } else if tab == .settings {
                StudioSettings(model: model)
            } else {
                PeopleView(model: model, call: model.call, rooms: model.rooms, scene: model.scene)
            }
            // The ways out of a room are under every tab. With no room there is only the menu, beside the people.
            if rooms.now != nil || tab == .people { RoomFooter(model: model, call: model.call, rooms: model.rooms) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous))
        .glass()
    }

    private func pick(_ new: Tab) { if new != tab { Self.show(new, model) } }

    /// Opens the panel at a tab. `section`: which part of the settings.
    static func show(_ new: Tab, section: String? = nil, _ model: AppModel) {
        // Words being typed are saved first.
        guard model.endScriptEdit(keep: true) else { return }
        let d = UserDefaults.standard
        d.set(section, forKey: StudioSettings.atKey)
        d.set(new.rawValue, forKey: tabKey)
        d.set(false, forKey: hiddenKey)
        if new == .script, model.prompter.layout != .side { model.prompter.layout = .side }
    }

    /// The script was opened, or T was pressed: the panel shows what the person asked for.
    static func follow(_ layout: PrompterLayout, opened: Bool = false) {
        let d = UserDefaults.standard
        if layout == .side {
            d.set(Tab.script.rawValue, forKey: tabKey)
            d.set(false, forKey: hiddenKey)
        } else if !opened, d.string(forKey: tabKey) == Tab.script.rawValue {
            d.set(Tab.people.rawValue, forKey: tabKey)
        }
    }
}

/// Shows and hides the panel, beside it in the bar above the picture. While the panel is hidden and somebody waits or wrote, it says so in words.
struct PanelButton: View {
    @ObservedObject var call: CallModel
    @ObservedObject var chat: ChatModel
    @ObservedObject var floating: FloatingChat
    @ObservedObject var rooms: RoomsModel
    @AppStorage(StudioPanel.hiddenKey) private var hidden = false
    @AppStorage(StudioPanel.tabKey) private var tab = StudioPanel.Tab.people
    /// Off where there is no room for them.
    let words: Bool

    init(floating: FloatingChat, rooms: RoomsModel, words: Bool = true) { (call, chat, self.floating, self.rooms, self.words) = (floating.app.call, floating.chat, floating, rooms, words) }

    var body: some View {
        let knocking = hidden && !rooms.waiting.isEmpty
        let said = hidden ? RoomWords.atButton(waiting: rooms.waiting.map(\.name), unread: floating.form == .away ? floating.new : 0) : nil
        let name = hidden ? "Show the Side panel" : "Hide the Side panel"
        Group {
            if let said {
                Button {
                    guard knocking else { return floating.open() }
                    tab = .people
                    hidden = false
                } label: { ShortLabel(name: said, icon: knocking ? "hand.raised" : "bubble.left", words: words) }
                    .buttonStyle(.pill(on: knocking))
                    .accessibilityLabel("\(said). \(knocking ? name : "Open Chat")")
            } else {
                Button { hidden.toggle() } label: { Image(systemName: "sidebar.right") }
                    .buttonStyle(RoundStyle(size: 28, on: !hidden))
                    .accessibilityLabel(name).accessibilityAddTraits(hidden ? [] : .isSelected)
            }
        }
        .focusable(false)
        .howTo("Side panel", hidden ? "Show the Side panel: who is in the room, and your script." : "Hide the Side panel, for a bigger picture.")
    }
}

extension CallModel {
    /// How the call is.
    var status: String {
        if phase == .ending {
            let left = left.values.reduce(0, +)
            return left > 0 ? "Getting the rest, \(Self.megabytes(left))" : "Ending the call"
        }
        switch state.room {
        case .idle, .connecting: return "Joining the call"
        case .reconnecting: return "Joining again"
        case .disconnected: return "Not in the call"
        case .connected: return guests.isEmpty ? "Waiting for your guest" : "In the call"
        }
    }

    /// The status only where it matters: joining, joining again, out of the call, or getting what is left of it.
    /// Who is here and who is waited for is what the lists say.
    var trouble: String? { isOn && (phase == .ending || state.room != .connected) ? status : nil }

    /// The same, with who it is once they are here.
    var short: String {
        guard phase == .on, state.room == .connected, let first = guests.first else { return status }
        return guests.count == 1 ? name(of: first.id) : "\(guests.count) guests"
    }

    static func megabytes(_ bytes: Int) -> String { "\(max(1, bytes / 1_000_000)) MB" }

    /// Where a guest is recorded. `taking`: recording now.
    static func place(_ guest: CallGuest, taking: Bool) -> String {
        guest.canRecord ? taking ? "Recording on their own computer" : "Records on their own computer" : "Only the call's copy, their browser can't record"
    }

    /// How much of theirs is on this Mac, and how much is still to come. nil: nothing yet.
    static func came(here: Int, left: Int) -> String? {
        if left > 0 { return (here > 0 ? "\(megabytes(here)) here, " : "") + "\(megabytes(left)) on the way" }
        return here > 0 ? "\(megabytes(here)) here, nothing on the way" : nil
    }
}

/// Who is in the studio, how to bring somebody in, and the call's own buttons.
private struct PeopleView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var call: CallModel
    @ObservedObject var rooms: RoomsModel
    @ObservedObject var scene: SceneModel
    /// The email being added to the room's list.
    @State private var adding = ""
    /// What happened to it.
    @State private var said: String?
    @State private var sending = false
    /// Your own address was missing, so it is asked for here.
    @State private var asksEmail = false
    /// What happened when somebody was invited again, by their row.
    @State private var again: [String: String] = [:]
    /// Whose invite is on its way.
    @State private var asking: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    invites(0)
                    invites(1)
                    invites(2)
                    invites(3)
                }
                if let now = rooms.now, rooms.form == .calls(now.id) { CallsOffer(rooms: rooms) }
                WaitingList(rooms: rooms)
                inRoom
                if let now = rooms.now { invited(now) }
                HiddenScreens(scene: scene, recording: taking)
                if !scene.choices.isEmpty { layouts }
                note
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 12)
        }
        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
        .onChange(of: rooms.here) { _, _ in (adding, said, sending, again, asking) = ("", nil, false, [:], []) }
    }

    // MARK: Bringing somebody in

    /// Small: `short` 0 has all the words, 1 has fewer, 2 only the link's, 3 is only the icons.
    private func invites(_ short: Int) -> some View {
        let shares = scene.screenSize == nil
        return HStack(spacing: 6) {
            Button { if let id = rooms.here { model.copyLink(id) } } label: { ShortLabel(name: "Copy link", icon: "link", words: short < 3) }
                .howTo("Invite with a link", "Copy link. Send it to anyone, and let them in when they come.")
            Button { scene.chooseScreen() } label: { ShortLabel(name: shares ? short == 0 ? "Share a call's window" : "Share a window" : short == 0 ? "Change the screen" : "Screen", icon: "macwindow.on.rectangle", words: short < 2) }
                .howTo("Record a call", shares ? "Share a call's window, or any window or screen." : "Change the screen you share.")
        }
        .buttonStyle(.pill).controlSize(.small).focusable(false)
    }

    // MARK: How the Stage is laid out

    private var layouts: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                KitLabel("Layout")
                Spacer(minLength: 0)
                if scene.canSwap || scene.scene.canGap || scene.scene.floatsFaces || LayoutChoices.canFill(scene.scene) {
                    PillMenu(arrow: false) {
                        if scene.canSwap { Button("Swap Sides") { scene.swapSides() } }
                        if LayoutChoices.canFill(scene.scene) { Toggle("Fill", isOn: $scene.fill) }
                        if scene.scene.canGap { Toggle("Margins", isOn: $scene.gaps) }
                        if scene.scene.floatsFaces { Menu("Faces") { FaceChoices(shape: scene.faces) { scene.faces = $0 } } }
                    } face: { Image(systemName: "ellipsis") }
                        .fixedSize().focusable(false).howTo("Layouts", "Swap sides, and the space between the tiles.").accessibilityLabel("More for the layout")
                }
            }
            LiveLayoutRow(scene: scene, wraps: true)
        }
    }

    // MARK: Who is here

    private var taking: Bool { model.state == .recording }

    private var inRoom: some View {
        VStack(alignment: .leading, spacing: 8) {
            // On one line where it fits, else the call's words are under it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { heading; Spacer(minLength: 8); status }
                VStack(alignment: .leading, spacing: 3) { heading; status }
            }
            if !call.guests.isEmpty { RoomPictures(call: call, scene: scene) }
            YouCard(model: model, call: call, scene: model.scene)
            ForEach(call.guests) { guest($0) }
            if scene.recordsSound { callWindow }
        }
    }

    private var heading: some View {
        HStack(spacing: 8) {
            KitLabel("In the room")
            CountPill(1 + call.guests.count + (scene.recordsSound ? 1 : 0))
        }
        .fixedSize()
    }

    @ViewBuilder private var status: some View {
        if let trouble = call.trouble { Text(trouble).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).fixedSize() }
    }

    private func guest(_ g: CallGuest) -> some View {
        let name = call.name(of: g.id), member = rooms.now?.room.members.first { $0.identities.contains(g.id) }
        let who = HStack(spacing: 8) {
            Image(systemName: "person.fill").font(.system(size: 13, weight: .medium)).frame(width: 18)
            Text(name).font(.kit(.title)).fixedSize(horizontal: false, vertical: true)
        }
        let acts = HStack(spacing: 6) {
            Button(g.mic ? "Mute" : "Muted") { call.hush(g.id) }.disabled(!g.mic || call.phase != .on)
                .howTo("Hear and mute your guests", "Mute \(name). They can turn their mic on again.").accessibilityLabel(g.mic ? "Mute \(name)" : "\(name) is muted")
            Button("Remove") { model.removeGuest(g.id) }
                .howTo("Leave a room", "Take \(name) out of the call. It asks first.").accessibilityLabel("Remove \(name)")
        }
        .buttonStyle(.pill).controlSize(.small).focusable(false).fixedSize()
        return VStack(alignment: .leading, spacing: 6) {
            // Where the whole name doesn't fit beside the buttons, they are under it, so a name is never cut.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { who.fixedSize(); Spacer(minLength: 2); acts }
                VStack(alignment: .leading, spacing: 6) { who; acts.padding(.leading, 26) }
            }
            HStack(spacing: 8) {
                // Camera and mic on one line, so the card stays low.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { camera(g, "Camera on", "Camera off"); mic(g) }
                    VStack(alignment: .leading, spacing: 6) { camera(g, "Camera on", "Camera off"); mic(g) }
                }
                Spacer(minLength: 0)
                let who = CardSource.guest(g.id), seen = scene.sources.contains(who)
                if seen || member != nil || call.allowsPointers {
                    PillMenu(arrow: false) {
                        if call.allowsPointers {
                            Button(call.mutedPointers.contains(g.id) ? "Allow pointer" : "Hide pointer") {
                                call.mutedPointers.formSymmetricDifference([g.id])
                            }
                        }
                        if seen { PersonItems(scene: scene, who: who, name: name) }
                        if let member, let now = rooms.now {
                            if seen { Divider() }
                            Button("Take Off the List...") { askTakeOff(member, from: now.id) }
                        }
                    } face: { Image(systemName: "ellipsis") }
                        .buttonStyle(.pill).controlSize(.small).focusable(false).fixedSize()
                        .howTo("Move, shrink and hide people", "A little ball, hide them, and more.").accessibilityLabel("More for \(name)")
                }
            }
            personLine(g.canRecord ? "desktopcomputer" : "exclamationmark.triangle", CallModel.place(g, taking: taking), g.canRecord ? Kit.quiet : Kit.amber)
            StudioMeter(meter: call.meter(of: g.id)).apart().frame(height: 6).padding(.leading, 26)
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2").font(.system(size: 11, weight: .medium)).frame(width: 18).foregroundStyle(.quiet)
                Slider(value: Binding(get: { call.volumes[g.id] ?? 1 }, set: { call.setVolume($0, of: g.id) }), in: 0...1).controlSize(.mini).accessibilityLabel("How loud you hear \(name)")
            }
            .howTo("Hear and mute your guests", "How loud you hear them. Their recording stays as it is.")
            if let came = CallModel.came(here: call.here[g.id] ?? 0, left: call.left[g.id] ?? 0) { personLine("arrow.down.circle", came).monospacedDigit() }
            if g.isWeak { personLine("wifi.exclamationmark", "Weak connection. Their own recording isn't affected.", Kit.amber) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.card)
        .accessibilityElement(children: .contain).accessibilityLabel(name)
        .howTo("Side panel", "Your guest. What they recorded comes to this Mac while you talk.")
    }

    private func camera(_ g: CallGuest, _ on: String, _ off: String) -> some View { personLine(g.camera ? "video" : "video.slash", g.camera ? on : off).fixedSize() }
    private func mic(_ g: CallGuest) -> some View { personLine(g.mic ? "mic" : "mic.slash", g.mic ? "Mic on" : "Mic off").fixedSize() }

    private var callWindow: some View {
        personCard("The call's window", "macwindow") { personLine("waveform", taking ? "Recording its sound as your guest's voice" : "Its sound is recorded as your guest's voice") }.howTo("Record a call")
    }

    private var note: some View {
        Text((scene.recordsSound && !call.isOn ? "Your guest's voice is recorded from the call, in a file of its own, never mixed with yours." : "Each of you records on your own computer, in separate files, never mixed.") + (scene.onSpeakers && (call.isOn || scene.recordsSound) ? " Use headphones so their voice stays off your mic." : ""))
            .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            .task(id: call.isOn || scene.recordsSound) {
                while !Task.isCancelled, call.isOn || scene.recordsSound {
                    scene.speakersChanged()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }

    // MARK: Who was invited

    /// Everybody on the room's list who is not in the room and not at the door, and the line that invites one more.
    private func invited(_ now: RoomsModel.Listed) -> some View {
        let all = now.room.members, people = RoomWords.invited(all, isIn: rooms.isIn, atDoor: rooms.isAtDoor)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                KitLabel("Invited")
                if !people.isEmpty { CountPill(people.count) }
            }
            if all.isEmpty { Text("Nobody is invited yet. Add an email, or send the link.").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
            ForEach(people) { member($0, in: now.id) }
            HStack(spacing: 8) {
                TextField("Add an email", text: $adding).kitField("envelope").onSubmit { add(to: now.id) }.accessibilityLabel("Email of somebody to invite")
                Button { add(to: now.id) } label: { Text(sending ? "Sending\u{2026}" : "Invite") }
                    .buttonStyle(.pill).controlSize(.small).focusable(false).disabled(sending || adding.trimmingCharacters(in: .whitespaces).isEmpty)
                    .howTo("Invite with a link", "Puts them on the list and mails them the room's link.")
            }
            if asksEmail, !adding.isEmpty || again.values.contains(RoomsModel.needsEmail) { MyEmail() }
            if let said { Text(said).font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true) }
        }
        .onChange(of: adding.isEmpty) { _, empty in if !empty, rooms.myEmail == nil { asksEmail = true } }
    }

    private func member(_ one: CallRoom.Member, in room: String) -> some View {
        let stands = RoomWords.stands(one)
        let face = ZStack {
            Circle().fill(.black.opacity(0.28))
            if let initials = RoomWords.initials(one.name) { Text(initials).font(.kit(.tag)) } else { Image(systemName: "envelope").font(.system(size: 11)) }
        }
        .foregroundStyle(.quiet).frame(width: 28, height: 28).accessibilityHidden(true)
        let how = HStack(spacing: 4) {
            Image(systemName: stands.icon).font(.system(size: 10, weight: .medium))
            Text(stands.words).font(.kit(.small))
        }
        .foregroundStyle(stands == .waiting ? Kit.amber : Kit.quiet).fixedSize()
        let invite = Button(asking.contains(one.id) ? "Sending\u{2026}" : one.invited == nil && stands == .notInvited ? "Invite" : "Invite again") { if let email = one.email { invite(email, row: one.id, in: room) } }
            .buttonStyle(.pill).controlSize(.small).focusable(false).disabled(asking.contains(one.id)).fixedSize()
            .howTo("Invite with a link", "Mails them the room's link.").accessibilityLabel("Invite \(one.label) again")
        let off = Button { askTakeOff(one, from: room) } label: { Image(systemName: "xmark") }
            .buttonStyle(.round(22)).focusable(false).howTo("Leave a room", "Takes them off the list. They wait to be let in again.").accessibilityLabel("Take \(one.label) off the list")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                face
                VStack(alignment: .leading, spacing: 1) {
                    Text(one.label).font(.kit(.body)).lineLimit(1).truncationMode(.middle)
                    if let email = one.email, email != one.label { Text(email).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                off
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { how; Spacer(minLength: 0); if one.email != nil { invite } }
                VStack(alignment: .leading, spacing: 6) { how; if one.email != nil { invite } }
            }
            .padding(.leading, 36)
            if let what = again[one.id] { Text(what).font(.kit(.small)).foregroundStyle(what == RoomWords.sent ? Kit.green : Kit.amber).fixedSize(horizontal: false, vertical: true).padding(.leading, 36) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.tile)
        .accessibilityElement(children: .contain).accessibilityLabel("\(one.label), \(stands.words)")
    }

    private func invite(_ email: String, row: String, in room: String) {
        guard asking.insert(row).inserted else { return }
        again[row] = nil
        if rooms.myEmail == nil { asksEmail = true }
        Task {
            let why = await rooms.invite([email], to: room)
            guard rooms.here == room else { return }
            asking.remove(row)
            again[row] = why ?? RoomWords.sent
        }
    }

    private func askTakeOff(_ one: CallRoom.Member, from room: String) {
        let here = rooms.isIn(one)
        model.confirm("Take \(one.label) off the list?", (here ? "They leave the call now. " : "") + "They can't come in by themselves any more, and wait until you let them in. What they recorded stays.", "Cancel", "Take Off") { [rooms] in rooms.takeOff(one, from: room) }
    }

    private func add(to room: String) {
        let typed = adding.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty, !sending else { return }
        let people = StreamInvite.addresses(typed)
        if let bad = people.bad { return said = "\"\(SnippetPlaces.short(bad, 24))\" isn't an email address." }
        guard !people.good.isEmpty else { return }
        (sending, said) = (true, nil)
        Task {
            let why = await rooms.invite(people.good, to: room)
            // Another room by now: this was about that one.
            guard rooms.here == room else { return }
            (sending, said) = (false, why)
            if why == nil { adding = "" }
        }
    }

}

/// The room's own buttons, under every tab of the panel: the two ways out, and the rest in a menu.
private struct RoomFooter: View {
    @ObservedObject var model: AppModel
    @ObservedObject var call: CallModel
    @ObservedObject var rooms: RoomsModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            KitLine().padding(.horizontal, 14)
            HStack(spacing: 8) {
                if let now = rooms.now {
                    HStack(spacing: 8) {
                        Button("Leave") { model.askLeave() }.buttonStyle(.pill).howTo("Leave a room", "Leave. It asks whether the room stays active or is closed.")
                        Button("Close room") { model.askClose(now) }.buttonStyle(.pill(tint: Kit.stop)).howTo("Leave a room", "Close room. Its link stops and nobody can come in. Choose whether to save or discard the current recording.")
                    }
                    .disabled(busy)
                    .tourStop(.room)
                }
                Spacer(minLength: 0)
                PillMenu(arrow: false) {
                    if let now = rooms.now {
                        Button("Mute All Guests") { call.hush() }.disabled(call.phase != .on || !call.guests.contains(where: \.mic))
                        Divider()
                        LinkItems(model: model, rooms: rooms, one: now)
                        Button("Session Log...") { rooms.logOf = now.id }
                        Divider()
                    }
                    Button("Calls Settings...") {
                        SettingsTab.calls.pick()
                        NSApp.activate(ignoringOtherApps: true)
                        openSettings()
                    }
                    Button("How to Invite a Guest...") { model.openHowTo("Invite with a link") }
                    if let now = rooms.now {
                        Divider()
                        Button("Delete Room...", role: .destructive) { model.askDelete(now) }.disabled(busy)
                    }
                } face: { Image(systemName: "ellipsis") }
                    .buttonStyle(.pill).fixedSize().howTo("Invite with a link", "Mute everyone, copy a link, the session log, and more.").accessibilityLabel("More for the room")
            }
            .focusable(false)
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    private var busy: Bool { model.leaving != nil || model.state == .finishing }
}

private func personCard<Content: View, Menu: View>(_ name: String, _ icon: String, @ViewBuilder content: () -> Content, @ViewBuilder menu: () -> Menu = { EmptyView() }) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 18)
            Text(name).font(.kit(.title)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            menu()
        }
        content()
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .plate(Kit.Corner.card)
    .accessibilityElement(children: .contain).accessibilityLabel(name)
}

private func personLine(_ icon: String, _ text: String, _ color: Color = Kit.quiet) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: icon).font(.system(size: 11, weight: .medium)).frame(width: 18)
        Text(text).font(.kit(.small)).fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(color)
}

/// In a menu for one person: a little ball or big again, and hidden or back.
struct PersonItems: View {
    @ObservedObject var scene: SceneModel
    let who: CardSource, name: String

    var body: some View {
        if scene.canBall(who) { Button(scene.isBall(who) ? "Big Again" : "Little Ball") { scene.ball(who, !scene.isBall(who)) } }
        if scene.hiddenPeople.contains(who) { Button("Show \(name)") { scene.bringBack(who) } } else { Button("Hide \(name)") { scene.hide(who) }.disabled(!scene.canHide(who)) }
    }
}

/// You, as you are recorded.
struct YouCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var call: CallModel
    @ObservedObject var scene: SceneModel

    var body: some View {
        personCard("You", "person.fill") {
            if model.ownCard { personLine("sdcard", "Your camera records to its own card") } else {
                let off = model.cameraID != nil && !model.cameraOn
                personLine(model.cameraID == nil || off ? "video.slash" : "video", off ? "\(model.cameraName ?? "Camera"), off" : (model.cameraName ?? "No camera") + (model.format.map { ", \($0.width)x\($0.height), \($0.rate) fps" } ?? ""), model.cameraID == nil || off ? Kit.amber : Kit.quiet)
            }
            personLine(model.muted ? "mic.slash" : "mic", model.muted ? "\(model.micName ?? "Mic"), muted" : model.micName ?? "No mic", model.muted || model.micID == nil ? Kit.amber : Kit.quiet)
            StudioMeter(meter: model.meter).apart().frame(height: 6).padding(.leading, 26)
            personLine("internaldrive", model.state == .recording ? "Recording on this Mac" : "Records on this Mac")
            if call.sharing { personLine("rectangle.on.rectangle", call.guests.isEmpty ? "Your guest will see the screen you share" : "\(call.names) can see the screen you share") }
        } menu: {
            if !call.guests.isEmpty, scene.sources.contains(.me) || scene.hiddenPeople.contains(.me) {
                PillMenu(arrow: false) { PersonItems(scene: scene, who: .me, name: "Me") } face: { Image(systemName: "ellipsis") }
                    .buttonStyle(.pill).controlSize(.small).focusable(false).fixedSize()
                    .help("Little ball, or hide me").accessibilityLabel("Me on the picture")
            }
        }
        .howTo("Side panel", "You, as you are recorded: your camera's own size, and your mic.")
    }
}

/// How loud you are. On its own, as it changes many times a second.
private struct StudioMeter: View {
    @ObservedObject var meter: MeterModel

    var body: some View { LevelBar(peak: meter.peak, rms: meter.rms).accessibilityHidden(true) }
}
