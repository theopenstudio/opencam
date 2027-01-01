import AppKit
import Call
import Combine
import Document
import SwiftUI

// What opens from the pill: a notice, and under it or over it everything else. One window of OpenCam's, in no recording.

/// What the open part shows, at one moment.
struct ControlsState: Equatable {
    struct Person: Equatable, Identifiable {
        let id: String
        var name: String
        var picture: NSImage?
        /// They have a face on the monitor or could have one. Else there is nothing to do with it.
        var seen = false
        var ball = false, hidden = false
    }
    struct Screen: Equatable, Identifiable {
        var monitor: Monitor
        var on = false
        /// On its way into the take.
        var adding = false
        /// It can't be switched now: the only one that is on, or another is on its way.
        var fixed = false
        var id: CGDirectDisplayID { monitor.id }
    }
    var streaming = false
    var people: [Person] = []
    /// The link was just copied, or a mail with it was just opened.
    var copied = false, mailed = false
    var mailOpen = false
    var sending = false, sent = false, unsure = false
    var mailCleared = 0
    /// Why the mail wasn't made.
    var mailNote: String?
    /// nil: no face floats over a screen, so there is no shape to pick.
    var faces: FaceShape?
    /// nil: no face is on the monitor, so there is no size to pick.
    var size: PresentModel.FaceSize?
    var faceShown = true
    /// No camera, so there is no face of yours to show or hide.
    var noFace = false
    var view: PresentView?
    var guest = false
    var screens: [Screen] = []
    /// How several monitors show. nil: there is only one to show.
    var way: MonitorWay?
    var muted = false
}

extension PresentModel {
    var streaming: Bool { isStreaming() || inStream() }

    var controlsState: ControlsState {
        var s = ControlsState(streaming: streaming, copied: panelCopied, mailed: mailSent, mailOpen: mailOpen, mailNote: mailNote)
        (s.sending, s.sent, s.unsure, s.mailCleared) = (mailSending, mailDone, mailUnsure, mailCleared)
        s.people = people().map { .init(id: $0.id, name: $0.name.isEmpty ? "Your guest" : $0.name, picture: panelPictures[$0.id], seen: guestIDs.contains($0.id), ball: isBall(.guest($0.id)), hidden: hiddenGuests.contains($0.id)) }
        if app.scene.scene.floats, showsFace || hasGuest { s.faces = faceShape }
        if showsFace || hasGuest { s.size = faceSize }
        s.faceShown = showsFace
        s.noFace = faceless
        s.view = usesStudioSources ? nil : shownView
        s.guest = hasGuest
        s.screens = usesStudioSources ? [] : there().map { one in
            let on = monitors.contains { $0.id == one.id }
            return .init(monitor: one, on: on, adding: adding == one.id, fixed: adding != nil || on && monitors.count == 1)
        }
        if monitors.count > 1, view == .over || shownView == .over { s.way = shownWay }
        s.muted = app.muted
        return s
    }

    /// How whoever knocked looked, for after they are in.
    func keepPictures() {
        for one in knocks() { if let picture = knockPictures()[one.id] { panelPictures[one.id] = picture } }
    }

    // MARK: Invite

    /// The button says Copied itself, and the notice says it too.
    func copyFromControls() {
        panelCopied = true
        invite()
        if case .cant? = door { panelCopied = false }
        windows.sync()
    }

    func openMailField() {
        mailOpen.toggle()
        mailNote = nil
        if !mailOpen { closeMail() }
        windows.sync()
    }

    func closeMail() {
        (mailOpen, mailNote, mailText) = (false, nil, "")
        (mailDone, mailUnsure) = (false, false)
        windows.releaseKeys()
    }

    /// The stream's link to all of them: your site mails it, or a ready mail opens in your mail app.
    func sendMail() {
        guard !mailSending else { return }
        let (good, bad) = StreamInvite.addresses(mailText)
        (mailNote, mailDone) = (nil, false)
        if let bad {
            mailNote = "\"\(SnippetPlaces.short(bad, 24))\" isn't an email address."
            return windows.sync()
        }
        guard !good.isEmpty else { return }
        // Presenting alone, the stream is opened first. Nothing is copied.
        if !isStreaming() {
            quietOpening = true
            guard openStreamQuietly() else { quietOpening = false; return mailFailed("The room could not be opened.") }
        }
        // The second click, after a send that may have gone.
        if mailUnsure { return mailApp(good) }
        app.problem = nil
        guard let site = siteMail(good) else { return mailApp(good) }
        guard good.count <= InviteMail.most else { return mailFailed("Ten addresses at a time.") }
        mailSending = true
        windows.sync()
        let typed = mailText, turn = mailTurn
        Task { [weak self] in
            let outcome = await site()
            guard let self, turn == mailTurn else { return }
            mailSending = false
            came(InviteNext(outcome, people: good), to: good, typed: typed)
        }
    }

    private func came(_ next: InviteNext, to people: [String], typed: String) {
        // What was typed meanwhile is not thrown away. A line that was closed is empty.
        let same = mailOpen && mailText == typed
        func leave(_ text: String) {
            guard same else { return }
            mailText = text
            mailCleared += 1
        }
        switch next {
        case .sent:
            leave("")
            mailDone = true
            forget { $0.mailDone = false }
        case let .missed(who):
            leave(who.joined(separator: ", "))
            note(next.says)
        case let .unsure(who):
            leave(who.joined(separator: ", "))
            mailUnsure = same
            note(next.says)
        case let .mailApp(why):
            return mailApp(people, why: why)
        }
        windows.sync()
    }

    /// Under the line, or at the pill when what is under it is closed.
    private func note(_ words: String?) {
        guard let words else { return }
        mailNote = words
        if pillOpen != .all { say(.cant(words)) }
    }

    private func mailApp(_ people: [String], why: String? = nil) {
        app.problem = nil
        guard mailLink(people) else { return mailFailed("No mail app opened. Copy the link instead.") }
        closeMail()
        mailSent = true
        note(why)
        windows.sync()
        forget { $0.mailSent = false }
    }

    /// The button says it for a moment.
    private func forget(_ what: @escaping (PresentModel) -> Void) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.noticeFor ?? 0))
            guard let self else { return }
            what(self)
            windows.sync()
        }
    }

    private func mailFailed(_ otherwise: String) {
        note(app.problem ?? otherwise)
        windows.sync()
    }

    /// The Hide from Screen menu, as everywhere.
    func popHideMenu() {
        let menu = NSMenu()
        HiddenFromScreen.shared.addSubmenu(to: menu)
        guard !SnippetWindows.isOff, let list = menu.items.first?.submenu else { return }
        list.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

// MARK: The view

/// The notice nearest the pill, then what is open, each on its own glass. `above`: the pill is above the face, so this goes up from it.
struct PresentDrop: View {
    enum Open: Equatable {
        case none
        /// `height`: what is shown of it. Longer than that, it scrolls.
        case all(ControlsState, height: Double, scrolls: Bool = false)
    }

    var door: PresentModel.Door?
    var face: NSImage?
    var tint = ChatTint.you
    var open = Open.none
    var above = true
    var model: PresentModel?

    var body: some View {
        VStack(spacing: PillPlaces.apart) {
            if above { opened; notice } else { notice; opened }
        }
        .padding(Icy.shadow)
        .fixedSize()
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var notice: some View {
        if let door {
            PresentDoor(says: door, face: face, tint: tint,
                        letIn: { if case let .knock(one, _, _) = door { model?.app.rooms.letIn(one.id, visit: one.visit) } },
                        deny: { if case let .knock(one, _, _) = door { model?.app.rooms.deny(one.id) } },
                        read: { model?.showChat(true) },
                        keep: { model?.app.keepRecording() }, end: { model?.app.endAnyway() }, discard: { model?.app.discardSession() },
                        record: { model?.app.notRecording.record() }, pause: { model?.app.notRecording.pause() }, close: { model?.app.notRecording.close() })
        }
    }

    @ViewBuilder private var opened: some View {
        switch open {
        case .none: EmptyView()
        case let .all(state, height, scrolls):
            VStack(spacing: 0) {
                ScrollView { PresentControlsList(state: state, model: model) }
                    .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
                if scrolls {
                    KitLine()
                    Label("Scroll for more", systemImage: "chevron.down").labelStyle(.titleAndIcon)
                        .font(.system(size: 11, weight: .semibold)).frame(height: 25)
                }
            }
                .frame(width: PillPlaces.all, height: height)
                .foregroundStyle(.white)
                .icy(Kit.Corner.card + 4)
        }
    }
}

/// Everything: who to invite, who is in, the faces, the view, the screens.
struct PresentControlsList: View {
    let state: ControlsState
    var model: PresentModel?
    private static let inner = PillPlaces.all - 28

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            invite
            if !state.people.isEmpty {
                section("People") {
                    if let model { RoomPictures(call: model.app.call, scene: model.app.scene, presenter: model) }
                    ForEach(state.people) { person($0) }
                }
            }
            // With no camera and no guest there is no face to set and every view is just the screen.
            if !state.noFace || state.guest {
                faces
                if model?.usesStudioSources != true { section("View") { views } }
            }
            if model != nil || !state.screens.isEmpty {
                section("Screens") {
                    if let model {
                        HStack {
                            AddScreenButton(scene: model.app.scene).tourStop(.addScreen)
                            let extra = model.additionalShares
                            if !extra.isEmpty {
                                Menu("Stop sharing") {
                                    ForEach(extra, id: \.self) { source in
                                        Button(model.app.scene.screenName(source)) { model.app.scene.remove(source) }
                                    }
                                }
                            }
                        }
                    }
                    VStack(spacing: 0) { ForEach(state.screens) { screen($0) } }
                    if let way = state.way { ways(way) }
                }
            }
            KitLine()
            foot
        }
        .padding(14)
        .frame(width: PillPlaces.all, alignment: .leading)
    }

    private func section(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var invite: some View {
        section(state.streaming ? "Invite" : "Let someone join") {
            HStack(spacing: 8) {
                Button { model?.copyFromControls() } label: { Label(state.copied ? "Copied" : "Copy link", systemImage: state.copied ? "checkmark" : "link") }
                    .buttonStyle(.pill).focusable(false)
                Button { model?.openMailField() } label: {
                    Label(state.sending ? "Sending…" : state.sent ? "Sent" : state.mailed ? "Mail ready" : "Email it", systemImage: state.sent || state.mailed ? "checkmark" : "envelope")
                }
                .buttonStyle(.pill(on: state.mailOpen)).focusable(false).disabled(state.sending)
                .help("Sends the invite, or opens your mail app on the screen you are presenting.")
            }
            .labelStyle(.titleAndIcon)
            if state.mailOpen { mail }
            if let note = state.mailNote {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    // Red words can't be read on light glass, so the sign is red and the words are white.
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Kit.warn).accessibilityHidden(true)
                    Text(note).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11.5, weight: .medium)).frame(width: Self.inner, alignment: .leading)
            }
        }
    }

    private var mail: some View {
        HStack(spacing: 6) {
            PanelMail(model: model, cleared: state.mailCleared)
                .frame(height: 18).padding(.horizontal, 9).frame(height: 28)
                .background(.black.opacity(0.18), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
            Button { model?.sendMail() } label: { Image(systemName: state.unsure ? "envelope.open" : "paperplane.fill").font(.system(size: 11)) }
                .buttonStyle(.round).focusable(false).disabled(state.sending)
                .help(state.unsure ? "Opens a ready mail. You send it." : "Sends the invite.").accessibilityLabel(state.unsure ? "Open mail" : "Send the invite")
        }
    }

    private func person(_ one: ControlsState.Person) -> some View {
        HStack(spacing: 8) {
            Group {
                if let picture = one.picture {
                    Image(nsImage: picture).resizable().scaledToFill()
                } else {
                    Text(String(one.name.prefix(1)).uppercased()).font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Kit.on)
                }
            }
            .frame(width: 22, height: 22).clipShape(Circle()).accessibilityHidden(true)
            Text(one.name).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 4)
            if one.hidden {
                Button { model?.bringBack(.guest(one.id)) } label: { Label("Show", systemImage: "eye.slash").labelStyle(.titleAndIcon) }
                    .buttonStyle(.pill).controlSize(.small).focusable(false).help("\(one.name) is hidden, still heard and recorded. Click to show.").accessibilityLabel("\(one.name) is hidden. Show")
            }
            Menu {
                if one.seen, !one.hidden {
                    Button(one.ball ? "Big Again" : "Little Ball") { model?.ball(.guest(one.id), !one.ball) }
                    Button("Hide \(one.name)") { model?.hide(.guest(one.id)) }
                    Divider()
                }
                Button("Take Out of the Room", role: .destructive) { model?.removePerson(one.id) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 28, height: 24).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().focusable(false)
            .accessibilityLabel("More for \(one.name)")
        }
        .frame(height: 24)
    }

    private var faces: some View {
        section("Faces") {
            if let shape = state.faces {
                HStack(spacing: 8) {
                    ForEach(FaceShape.allCases) { one in
                        Button { model?.faceShape = one } label: { FacePicture(shape: one, on: one == shape) }
                            .buttonStyle(.plain).focusable(false).help(one.label)
                            .accessibilityLabel("Faces: \(one.label)").accessibilityAddTraits(one == shape ? .isSelected : [])
                    }
                }
            }
            HStack(spacing: 6) {
                if let size = state.size {
                    ForEach(PresentModel.FaceSize.allCases) { one in
                        Button(one.label) { model?.faceSize = one }.buttonStyle(PillStyle(main: one == size)).focusable(false)
                            .accessibilityLabel("Face size: \(one.label)").accessibilityAddTraits(one == size ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                }
                if !state.noFace {
                    let name = state.faceShown ? "Hide My Face" : "Show My Face"
                    Button { model?.showFace(!state.faceShown) } label: {
                        if state.size == nil { Label(name, systemImage: state.faceShown ? "person.slash" : "person").labelStyle(.titleAndIcon) }
                        else { Image(systemName: state.faceShown ? "person.slash" : "person") }
                    }
                    .buttonStyle(.pill).focusable(false).help(name).accessibilityLabel(name)
                }
            }
            .controlSize(.small)
        }
    }

    private var views: some View {
        HStack(spacing: 6) {
            ForEach(PresentView.allCases) { one in
                let on = one == state.view
                Button { model?.setView(one) } label: {
                    Image(systemName: one.icon).font(.system(size: 14)).frame(width: 46, height: 30)
                        .background(on ? Color.white.opacity(0.18) : .black.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(on ? 0.85 : 0.18), lineWidth: on ? 1.5 : 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).help(one.label(guest: state.guest))
                .accessibilityLabel(one.label(guest: state.guest)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func screen(_ one: ControlsState.Screen) -> some View {
        Button { model?.turn(one.monitor, on: !one.on) } label: {
            HStack(spacing: 8) {
                Image(systemName: one.on ? "checkmark.circle.fill" : "circle").font(.system(size: 14)).foregroundStyle(.white.opacity(one.on ? 1 : 0.65)).frame(width: 22)
                Text(one.monitor.name).font(.system(size: 13)).foregroundStyle(.white.opacity(one.on ? 1 : 0.95)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if one.adding { Text("adding").font(.system(size: 11)).foregroundStyle(.white) }
            }
            .frame(height: 24).contentShape(Rectangle())
        }
        .buttonStyle(BareStyle()).focusable(false).disabled(one.fixed)
        .help(one.on ? one.fixed ? "The last screen stays on." : "Take this screen out of the video." : "Add this screen to the video.")
        .accessibilityLabel("Screen \(one.monitor.name)").accessibilityValue(one.on ? "On" : "Off")
    }

    private func ways(_ picked: MonitorWay) -> some View {
        KitTabs(tabs: MonitorWay.allCases.map { (tag: $0, name: $0.label, icon: PresentChoices.icon($0)) },
                picked: Binding(get: { picked }, set: { model?.setWay($0) }))
            .frame(width: Self.inner, alignment: .leading)
            .accessibilityElement(children: .contain).accessibilityLabel("How the monitors show")
    }

    private var foot: some View {
        HStack(spacing: 8) {
            Button { model?.app.toggleMute(); model?.windows.sync() } label: { Image(systemName: state.muted ? "mic.slash.fill" : "mic.fill") }
                .buttonStyle(.round).focusable(false).help(state.muted ? "Turn Mic On" : "Turn Mic Off").accessibilityLabel(state.muted ? "Turn Mic On" : "Turn Mic Off")
            Button { model?.popHideMenu() } label: { Image(systemName: "eye.slash") }
                .buttonStyle(.round).focusable(false).help("Hide from Screen").accessibilityLabel("Hide from Screen")
            Spacer(minLength: 0)
            // Words only: with the icon they are cut off.
            Button("Back to Studio") { model?.back() }.buttonStyle(.pill).focusable(false)
        }
    }
}

/// A small screen with a face on it in one of the shapes. The one picked is outlined.
private struct FacePicture: View {
    let shape: FaceShape, on: Bool

    var body: some View {
        VStack(spacing: 4) {
            let high = 16.0, wide = high * shape.ratio
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? Color.white.opacity(0.14) : .black.opacity(0.08))
                VStack(alignment: .leading, spacing: 3) {
                    ForEach([30.0, 40, 24], id: \.self) { Capsule().fill(.white.opacity(0.32)).frame(width: $0, height: 2.5) }
                }
                .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                RoundedRectangle(cornerRadius: shape.radius(high), style: .continuous).fill(.white.opacity(0.92))
                    .overlay { Image(systemName: "person.fill").font(.system(size: 9)).foregroundStyle(.black.opacity(0.65)) }
                    .frame(width: wide, height: high).padding(5)
            }
            .frame(width: 82, height: 44)
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(on ? 0.95 : 0.22), lineWidth: on ? 2 : 1))
            Text(shape.label).font(.system(size: 11, weight: on ? .semibold : .regular)).foregroundStyle(.white.opacity(on ? 1 : 0.95))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
    }
}

/// A row as it is, also when it can't be switched: a screen that is on must not look off.
private struct BareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.7 : 1) }
}

/// The line for addresses, which is AppKit's so it takes keys only while it is typed in.
struct PanelMail: NSViewRepresentable {
    var model: PresentModel?
    /// Changes when the model emptied or changed the line itself.
    var cleared = 0

    func makeCoordinator() -> Typing { Typing(model) }

    func makeNSView(context: Context) -> ChatField {
        let field = ChatField("Email addresses")
        field.font = .systemFont(ofSize: 12.5)
        field.lineBreakMode = .byTruncatingHead
        field.delegate = context.coordinator
        field.onClick = { [weak field] in
            if let field { (field.window?.contentView as? KeyContent)?.takeKeys(field) }
        }
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: ChatField, context: Context) {
        // While you type the two are the same, so they differ only when a send changed the line.
        if let text = model?.mailText, field.stringValue != text { field.stringValue = text }
    }

    @MainActor final class Typing: NSObject, NSTextFieldDelegate {
        private weak var model: PresentModel?
        init(_ model: PresentModel?) { self.model = model }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField, let model else { return }
            model.mailText = field.stringValue
            if model.mailUnsure || model.mailDone {
                (model.mailUnsure, model.mailDone, model.mailNote) = (false, false, nil)
                model.windows.sync()
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.cancelOperation(_:)): model?.windows.releaseKeys()
            case #selector(NSResponder.insertNewline(_:)):
                model?.mailText = textView.string
                // After a send that may have gone, only a click opens the mail app.
                if model?.mailUnsure != true { model?.sendMail() }
            default: return false
            }
            return true
        }
    }
}

/// What opens from the pill, in its window.
final class DropContent: KeyContent {
    let host: SnippetHost<PresentDrop>

    init(_ view: PresentDrop) {
        host = SnippetHost(rootView: view)
        host.sizingOptions = []
        super.init(host)
    }

    required init?(coder: NSCoder) { nil }
}

/// The content of a small window with a line to write in. It takes keys only after a click in the line, and gives them back on Esc, when the line goes,
/// and with a click elsewhere. While it has them, none of them reaches the take.
class KeyContent: NSView {
    private weak var field: NSTextField?
    private var watching: AnyCancellable?

    init(_ view: NSView) {
        super.init(frame: CGRect(x: 0, y: 0, width: PillPlaces.all, height: PillPlaces.height))
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        watching = NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification).sink { [weak self] note in
            MainActor.assumeIsolated { if let self, note.object as? NSWindow === self.window { self.release() } }
        }
    }

    required init?(coder: NSCoder) { nil }

    private var panel: SnippetPanel? { window as? SnippetPanel }
    var takesKeys: Bool { panel?.takesKeys == true }

    /// After a click in a line, and never by itself.
    func takeKeys(_ field: NSTextField) {
        guard let panel else { return }
        self.field = field
        panel.takesKeys = true
        if !SnippetWindows.isOff { panel.makeKey() }
        panel.makeFirstResponder(field)
    }

    /// Back to the app you were in, which stayed in front all along.
    func release() {
        guard let panel, panel.takesKeys else { return }
        panel.takesKeys = false
        panel.makeFirstResponder(nil)
        guard !SnippetWindows.isOff, panel.isKeyWindow else { return }
        // A window that stays up keeps the keys, so it goes and comes back.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        gaveBack()
    }

    /// The keys are free again.
    func gaveBack() {}

    /// Command keys stop, pause and save in OpenCam's menus, so while you write none goes on. Writing's own are done here.
    /// Control with Option are yours from anywhere, and go on working.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard takesKeys, event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        ChatField.edit(field, event)
        return true
    }
}
