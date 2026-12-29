import AppKit
import Call
import Editing
import SwiftUI

/// The Side panel, beside the Stage in the Studio: People, Chat, Script and Show. It can be made narrow, or hidden for a bigger picture.
struct StudioPanel: View {
    enum Tab: String { case people, chat, script, show, settings }

    static let hiddenKey = "studioPanelHidden", widthKey = "studioPanelWidth", tabKey = "studioTab"

    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @ObservedObject var call: CallModel
    @ObservedObject var chat: ChatModel
    @ObservedObject var rooms: RoomsModel
    @AppStorage(StudioPanel.tabKey) private var picked = Tab.people
    @AppStorage(StudioPanel.hiddenKey) private var hidden = false

    init(model: AppModel, prompter: PrompterModel) {
        (self.model, self.prompter, call, chat, rooms) = (model, prompter, model.call, model.call.chat, model.rooms)
    }

    /// Chat is there with a call, and stays for what was written.
    private var talks: Bool { call.isOn || !chat.lines.isEmpty }
    private var tab: Tab { picked == .chat && !talks ? .people : picked }
    private var tabs: [(tag: Tab, name: String, icon: String)] {
        [people(waiting: rooms.waiting.count)] + (talks ? [(.chat, chat.unread > 0 ? "Chat \(chat.unread)" : "Chat", chat.unread > 0 ? "bubble.left.fill" : "bubble.left")] : []) + [(.script, "Script", "text.alignleft"), (.show, "Show", "star.square.on.square")]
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
                Button { pick(tab == .settings ? .people : .settings) } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.round).overlay { if tab == .settings { Circle().strokeBorder(.white.opacity(0.7)).allowsHitTesting(false) } }.accessibilityAddTraits(tab == .settings ? .isSelected : []).focusable(false).howTo("Studio settings").accessibilityLabel("Studio settings")
                Button { hidden = true } label: { Image(systemName: "sidebar.right") }
                    .buttonStyle(.round).focusable(false).howTo("Side panel", "Hides this panel, for a bigger picture. People, above the picture, brings it back.").accessibilityLabel("Hide this panel")
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
            if tab == .script {
                PrompterHeader(model: model)
                PrompterView(model: prompter, overlay: false)
            } else if tab == .chat {
                ChatView(call: call, chat: chat)
            } else if tab == .show {
                OnScreenPanel(model: model.onScreen, scene: model.scene)
            } else if tab == .settings {
                StudioSettings(model: model)
            } else {
                PeopleView(model: model, call: model.call, rooms: model.rooms, scene: model.scene)
            }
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

/// Shows and hides the panel. While it's hidden, it says how the call is.
struct PeoplePill: View {
    @ObservedObject var call: CallModel
    @ObservedObject var chat: ChatModel
    @ObservedObject var rooms: RoomsModel
    @AppStorage(StudioPanel.hiddenKey) private var hidden = false
    @AppStorage(StudioPanel.tabKey) private var tab = StudioPanel.Tab.people
    /// Off where there is no room for them.
    let words: Bool

    init(call: CallModel, rooms: RoomsModel, words: Bool = true) { (self.call, chat, self.rooms, self.words) = (call, call.chat, rooms, words) }

    /// Somebody is at the door while the panel is hidden.
    private var knocking: String? { hidden ? rooms.waiting.first.map { $0.name.isEmpty ? "Your guest" : $0.name } : nil }
    private var said: String {
        if let knocking { return rooms.waiting.count == 1 ? "\(knocking) is waiting" : "\(rooms.waiting.count) are waiting" }
        if news { return chat.unread == 1 ? "1 new message" : "\(chat.unread) new messages" }
        return hidden && call.isOn ? call.short : "People"
    }

    /// Somebody wrote while the panel is hidden.
    private var news: Bool { hidden && call.isOn && chat.unread > 0 }

    var body: some View {
        Button {
            if knocking != nil { tab = .people } else if news, tab != .script { tab = .chat }
            hidden.toggle()
        } label: { ShortLabel(name: said, icon: knocking != nil ? "hand.raised" : news ? "bubble.left" : call.isOn ? "person.2.wave.2" : "person.2", words: words) }
            .buttonStyle(.pill(on: !hidden || knocking != nil)).focusable(false)
            .howTo("Side panel", hidden ? "Shows who is in the studio, and your script." : "Hides the Side panel, for a bigger picture.")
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
    @Environment(\.openSettings) private var openSettings
    /// The email being added to the room's list.
    @State private var adding = ""
    /// What happened to it.
    @State private var said: String?
    @State private var sending = false
    /// Your own address was missing, so it is asked for here.
    @State private var asksEmail = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // On one line where it fits, else the call's words are under it.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { heading; Spacer(minLength: 8); status }
                        VStack(alignment: .leading, spacing: 3) { heading; status }
                    }
                    ViewThatFits(in: .horizontal) {
                        invites(0)
                        invites(1)
                        invites(2)
                        invites(3)
                    }
                    if let now = rooms.now, rooms.form == .calls(now.id) { CallsOffer(rooms: rooms) }
                    WaitingList(rooms: rooms)
                    HiddenScreens(scene: scene, recording: taking)
                    if !scene.choices.isEmpty { layouts }
                    YouCard(model: model, call: call)
                    ForEach(call.guests) { guest($0) }
                    if scene.recordsSound { callWindow }
                    if let now = rooms.now { canComeIn(now) }
                    note
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            footer
        }
    }

    // MARK: Bringing somebody in

    private var heading: some View {
        HStack(spacing: 8) {
            KitLabel("In the room")
            CountPill(1 + call.guests.count + (scene.recordsSound ? 1 : 0))
        }
        .fixedSize()
    }

    @ViewBuilder private var status: some View {
        if call.isOn { Text(call.status).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).fixedSize() }
    }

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

    private func guest(_ g: CallGuest) -> some View {
        personCard(call.name(of: g.id), "person.fill") {
            personLine(g.camera ? "video" : "video.slash", g.camera ? "Camera on" : "Camera off")
            personLine(g.mic ? "mic" : "mic.slash", g.mic ? "Mic on" : "Mic off")
            personLine(g.canRecord ? "desktopcomputer" : "exclamationmark.triangle", CallModel.place(g, taking: taking), g.canRecord ? Kit.quiet : Kit.amber)
            StudioMeter(meter: call.meter(of: g.id)).apart().frame(height: 6).padding(.leading, 26)
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2").font(.system(size: 11, weight: .medium)).frame(width: 18).foregroundStyle(.quiet)
                Slider(value: Binding(get: { call.volumes[g.id] ?? 1 }, set: { call.setVolume($0, of: g.id) }), in: 0...1).controlSize(.mini).accessibilityLabel("How loud you hear \(call.name(of: g.id))")
            }
            .howTo("Hear and mute your guests", "How loud you hear them. Their recording stays as it is.")
            if let came = CallModel.came(here: call.here[g.id] ?? 0, left: call.left[g.id] ?? 0) { personLine("arrow.down.circle", came).monospacedDigit() }
            if g.isWeak { personLine("wifi.exclamationmark", "Weak connection. Their own recording isn't affected.", Kit.amber) }
        }
        .howTo("Side panel", "Your guest. What they recorded comes to this Mac while you talk.")
        .contextMenu { guestMenu(g) }
        .overlay(alignment: .topTrailing) {
            PillMenu(arrow: false) { guestMenu(g) } face: { Image(systemName: "ellipsis") }
                .buttonStyle(.pill).focusable(false).fixedSize().padding(6)
                .howTo("Leave a room", "Mute them, or take them out.").accessibilityLabel("More for \(call.name(of: g.id))")
        }
    }

    @ViewBuilder private func guestMenu(_ g: CallGuest) -> some View {
        Button("Mute \(call.name(of: g.id))") { call.hush(g.id) }.disabled(!g.mic || call.phase != .on)
        Button("Remove \(call.name(of: g.id))...", role: .destructive) { model.removeGuest(g.id) }
    }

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

    // MARK: Who can come in

    /// The room's list: who was invited and who has been let in. They stay on it until they are taken off.
    private func canComeIn(_ now: RoomsModel.Listed) -> some View {
        let people = now.room.members
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                KitLabel("Can come in")
                if !people.isEmpty { CountPill(people.count) }
            }
            ForEach(people) { member($0, in: now.id) }
            HStack(spacing: 8) {
                TextField("Add an email", text: $adding).kitField("envelope").onSubmit { add(to: now.id) }.accessibilityLabel("Email of somebody to invite")
                Button { add(to: now.id) } label: { Text(sending ? "Sending\u{2026}" : "Invite") }
                    .buttonStyle(.pill).controlSize(.small).focusable(false).disabled(sending || adding.trimmingCharacters(in: .whitespaces).isEmpty)
                    .howTo("Invite with a link", "Puts them on the list and mails them the room's link.")
            }
            if asksEmail, !adding.isEmpty { MyEmail() }
            if let said { Text(said).font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true) }
        }
        .onChange(of: now.id) { _, _ in (adding, said, sending) = ("", nil, false) }
        .onChange(of: adding.isEmpty) { _, empty in if !empty, rooms.myEmail == nil { asksEmail = true } }
    }

    private func member(_ one: CallRoom.Member, in room: String) -> some View {
        let here = rooms.isIn(one)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(one.label).font(.kit(.body)).lineLimit(1).truncationMode(.middle)
                if let email = one.email, email != one.label { Text(email).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle) }
                Text(here ? "In now" : one.joined != nil ? "Was here" : one.invited != nil ? "Invited" : "Not invited yet").font(.kit(.small)).foregroundStyle(here ? Color.green : Kit.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { askTakeOff(one, from: room) } label: { Image(systemName: "xmark") }
                .buttonStyle(.round(20)).focusable(false).howTo("Leave a room", "Takes them off the list. They wait to be let in again.").accessibilityLabel("Take \(one.label) off the list")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.tile)
        .accessibilityElement(children: .contain).accessibilityLabel(one.label)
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

    // MARK: The call

    private var footer: some View {
        HStack(spacing: 8) {
            if let now = rooms.now {
                Group {
                    Button("Leave") { model.askLeave() }.howTo("Leave a room", "Leave. It asks whether the room stays active or is closed.")
                    Button("Close room") { model.askClose(now) }.howTo("Leave a room", "Close room. Its link stops and nobody can come in. Everything recorded stays.")
                }
                .disabled(model.leaving != nil || model.state == .finishing)
            }
            Spacer(minLength: 0)
            PillMenu(arrow: false) {
                if let now = rooms.now {
                    Button("Mute All Guests") { call.hush() }.disabled(call.phase != .on || !call.guests.contains(where: \.mic))
                    Divider()
                    LinkItems(model: model, rooms: rooms, one: now)
                    Divider()
                }
                Button("Calls Settings...") {
                    SettingsTab.calls.pick()
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                Button("How to Invite a Guest...") { model.openHowTo("Invite with a link") }
            } face: { Image(systemName: "ellipsis") }
                .fixedSize().howTo("Invite with a link", "Mute everyone, copy a link, and the settings for calls.").accessibilityLabel("More for calls")
        }
        .buttonStyle(.pill).focusable(false)
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

private func personCard<Content: View>(_ name: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 18)
            Text(name).font(.kit(.title)).fixedSize(horizontal: false, vertical: true)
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

/// You, as you are recorded.
struct YouCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var call: CallModel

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
        }
        .howTo("Side panel", "You, as you are recorded: your camera's own size, and your mic.")
    }
}

/// How loud you are. On its own, as it changes many times a second.
private struct StudioMeter: View {
    @ObservedObject var meter: MeterModel

    var body: some View { LevelBar(peak: meter.peak, rms: meter.rms).accessibilityHidden(true) }
}
