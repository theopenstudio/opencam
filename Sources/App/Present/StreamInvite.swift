import AppKit
import Call
import Capture
import Document
import SwiftUI

/// The card before a stream: the link, who to mail it to, and which monitors. Nothing is recorded, no call is open and
/// nobody can come in before Start streaming.
@MainActor
final class StreamInvite: ObservableObject {
    unowned let app: AppModel
    @Published private(set) var isOpen = false
    /// The room's link. nil: not yet, and the card says why.
    @Published private(set) var link: String?
    /// Guest calls are off or not set up.
    @Published private(set) var missing: String?
    /// Something else is in the way of a stream.
    @Published private(set) var blocked: String?
    /// macOS doesn't let OpenCam record the screen yet.
    @Published private(set) var needsScreen = false
    /// What is typed in the email field.
    @Published var address = "" { didSet { if address != oldValue { (said, mailed, sent, unsure) = (nil, false, false, false) } } }
    /// Under the field.
    @Published private(set) var said: String?
    @Published private(set) var copied = false
    @Published private(set) var mailed = false
    /// Your site is sending it.
    @Published private(set) var sending = false
    @Published private(set) var sent = false
    /// It may have been sent, so the next click opens your mail app and sends nothing from the site.
    @Published private(set) var unsure = false
    /// Goes up when the card closes, so a late answer is for nobody.
    private var turn = 0
    /// The link was copied or mailed here, so starting leaves the clipboard alone.
    private(set) var taken = false
    private var room: String?
    /// Why no link could be made. Not tried again while the card is open.
    private var failed: String?
    private var copiedEnds: Task<Void, Never>?

    /// The whole monitor shared with Add screen. A test puts its own here.
    lazy var shared: () -> CGDirectDisplayID? = { [weak self] in
        guard let scene = self?.app.scene, scene.screenSize != nil else { return nil }
        return scene.screen.monitorID
    }

    init(_ app: AppModel) { self.app = app }

    /// What was typed, cut at commas and spaces. `bad`: the first piece that isn't an address, and then none is used.
    nonisolated static func addresses(_ text: String) -> (good: [String], bad: String?) {
        var good: [String] = []
        for part in text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }) {
            guard let one = GuestEmail.clean(String(part)) else { return ([], String(part)) }
            if !good.contains(one) { good.append(one) }
        }
        return (good, nil)
    }

    private var present: PresentModel { app.present }

    func open() {
        guard !isOpen, present.phase == .off else { return }
        present.choosing = false
        app.showHelp = false
        app.tour.cancel()
        // The field takes the keys only when it is clicked.
        app.window?.makeFirstResponder(nil)
        (link, room, failed, taken, copied) = (nil, nil, nil, false, false)
        address = ""
        (said, mailed, sent, unsure) = (nil, false, false, false)
        present.offer()
        if let one = shared(), present.choices.contains(where: { $0.id == one }) { present.ticked = [one] }
        isOpen = true
        refresh()
    }

    /// Looks again at everything that can be in the way. The link is made as soon as nothing is.
    func refresh() {
        guard isOpen else { return }
        missing = app.streamMissing
        blocked = missing == nil ? app.streamBlocked : nil
        needsScreen = !present.isAllowed()
        guard missing == nil, blocked == nil else { return link = nil }
        if link == nil, failed == nil { makeLink() }
        blocked = failed
    }

    /// What goes wrong with it is said in the card, not behind it.
    private func makeLink() {
        let was = app.problem
        app.problem = nil
        if let made = app.streamInvite() { (room, link) = (made.room, made.link) } else { failed = app.problem ?? "The stream's link could not be made." }
        app.problem = was
    }

    func cancel() {
        turn += 1
        sending = false
        isOpen = false
        copiedEnds?.cancel()
    }

    func copy() {
        guard let room, link != nil, app.rooms.copyLink(in: room) else { return }
        (taken, copied) = (true, true)
        copiedEnds?.cancel()
        copiedEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.copied = false }
        }
    }

    /// Sent by your guest page's site. When it can't be, a ready mail opens in your own mail app, and you send it.
    func email() {
        guard !sending, let room, link != nil else { return }
        let people = Self.addresses(address)
        if let bad = people.bad { return said = "\"\(SnippetPlaces.short(bad, 24))\" isn't an email address." }
        guard !people.good.isEmpty else { return }
        // The second click, after a send that may have gone.
        if unsure { return mailApp(room, people.good) }
        let to = Array(people.good.prefix(InviteMail.most))
        let was = app.problem
        app.problem = nil
        let site = app.rooms.siteMail(in: room, to: people.good)
        app.problem = was
        guard let site else { return mailApp(room, people.good) }
        if people.good.count > to.count { return said = "Ten addresses at a time." }
        (sending, said) = (true, nil)
        let typed = address, turn = turn
        Task { [weak self] in
            let outcome = await site()
            // Cancel was pressed meanwhile: nothing more opens.
            guard let self, turn == self.turn else { return }
            sending = false
            came(InviteNext(outcome, people: to), room: room, to: to, typed: typed)
        }
    }

    private func came(_ next: InviteNext, room: String, to people: [String], typed: String) {
        // What was typed meanwhile is not thrown away.
        let same = address == typed
        switch next {
        case .sent:
            taken = true
            if same { address = "" }
            sent = true
        case let .missed(who):
            taken = true
            if same { address = who.joined(separator: ", ") }
            said = next.says
        case let .unsure(who):
            if same { address = who.joined(separator: ", ") }
            (unsure, said) = (true, next.says)
        case let .mailApp(why):
            mailApp(room, people, why: why)
        }
    }

    private func mailApp(_ room: String, _ people: [String], why: String? = nil) {
        let was = app.problem
        app.problem = nil
        if app.rooms.mailLink(in: room, to: people) {
            (taken, mailed, unsure, said) = (true, true, false, why)
        } else {
            said = app.problem ?? "No mail app opened. Copy the link instead, and paste it in a message."
        }
        app.problem = was
    }

    /// The monitors it will stream. With one there is nothing to tick.
    var chosen: [Monitor] {
        present.choices.count > 1 ? present.choices.filter { present.ticked.contains($0.id) } : present.choices
    }

    /// Not while an invite is on its way: it takes a moment, and it may end in your mail app.
    var canStart: Bool { link != nil && missing == nil && blocked == nil && !needsScreen && !chosen.isEmpty && !sending }

    var mailButton: String { sending ? "Sending…" : unsure ? "Open mail" : sent ? "Sent" : mailed ? "Mail ready" : "Email it" }

    /// Exactly the stream's start from Record's monitors.
    func start() {
        refresh()
        guard isOpen, canStart else { return }
        let monitors = chosen, copies = !taken
        cancel()
        present.streams = true
        present.start(on: monitors, copies: copies)
    }

    /// The list in macOS's settings, with its card.
    func askForScreen() {
        cancel()
        SnippetModel.shared.askPermission { [weak self] in self?.open() }
    }

    /// A key while the card is open. false: it goes on, to the field or the menus.
    func key(_ code: UInt16, command: Bool, typing: Bool) -> Bool {
        if command { return false }
        switch code {
        case 53: cancel()
        // In the field, Return mails what is typed: going live is never a slip there, also not right after the field was emptied.
        // It also never opens the mail app for a mail that may have gone: that takes a click.
        case 36, 76:
            if typing, !address.trimmingCharacters(in: .whitespaces).isEmpty { if !unsure { email() } } else if !(typing && sent) { start() }
        case 48: return false
        default: return !typing
        }
        return true
    }
}

/// Over the whole window while the invite is open.
struct StreamInviteLayer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var invite: StreamInvite

    var body: some View {
        if invite.isOpen {
            ZStack {
                Color.black.opacity(0.45).contentShape(Rectangle()).onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
                // A small window scrolls it.
                ViewThatFits(in: .vertical) {
                    card
                    ScrollView { card }.scrollIndicators(.never)
                }
                .padding(Kit.edge)
            }
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            // Settings was open meanwhile, or the take was still being saved.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in invite.refresh() }
            .onChange(of: [model.state != .idle, model.placing, model.warming, model.asked != nil]) { _, _ in invite.refresh() }
            // A take was started another way: the card is out of its way.
            .onChange(of: model.isTaking) { _, on in if on { invite.cancel() } }
        }
    }

    private var card: some View { StreamInviteCard(app: model, invite: invite, present: model.present) }
}

struct StreamInviteCard: View {
    let app: AppModel
    @ObservedObject var invite: StreamInvite
    @ObservedObject var present: PresentModel
    @FocusState private var typing: Bool
    private static let width = 420.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Invite people").font(.system(size: 24, weight: .light)).accessibilityAddTraits(.isHeader)
                Text("They open the link in a browser. You let each one in.").font(.kit(.body)).foregroundStyle(.quiet)
            }
            if let missing = invite.missing {
                VStack(alignment: .leading, spacing: 10) {
                    warning(missing)
                    StreamSettingsButton(app: app)
                }
            } else {
                if let link = invite.link { share(link) }
                if present.choices.count > 1 { monitors }
                if let why = invite.blocked { warning(why) }
                if invite.needsScreen {
                    VStack(alignment: .leading, spacing: 10) {
                        warning("macOS doesn't let OpenCam record your screen yet. Turn it on in the list, then start the stream.")
                        Button("Open the list") { invite.askForScreen() }.buttonStyle(.pill)
                    }
                }
                if present.choices.isEmpty { warning("OpenCam can't find a monitor to present.") }
            }
            HStack(spacing: 8) {
                Button("Cancel") { invite.cancel() }.buttonStyle(.pill)
                Spacer(minLength: 12)
                Button("Start streaming") { invite.start() }.buttonStyle(.pill(tint: Kit.stop)).disabled(!invite.canStart)
            }
            .controlSize(.large)
        }
        .frame(width: Self.width, alignment: .leading)
        .padding(22).fixedSize(horizontal: false, vertical: true)
        .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous))
        .floatingGlass()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .focusable(false)
        .onAppear { typing = false }
    }

    private func warning(_ why: String) -> some View {
        Text(why).font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
    }

    private func share(_ link: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(link).font(.kit(.body)).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(.black.opacity(0.18), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line))
                    .accessibilityLabel("Your stream's link: \(link)")
                Button { invite.copy() } label: { Text(invite.copied ? "Copied" : "Copy link").frame(width: 62) }.buttonStyle(.pillMain)
            }
            HStack(spacing: 8) {
                TextField("Add an email", text: $invite.address).focused($typing).kitField("envelope").accessibilityLabel("Email addresses")
                Button { invite.email() } label: { Text(invite.mailButton).frame(width: 62) }
                    .buttonStyle(.pill).disabled(invite.sending || invite.address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let said = invite.said { warning(said) }
        }
    }

    private var monitors: some View {
        let count = Double(present.choices.count), width = min(190, (Self.width - 12 * (count - 1)) / count)
        return VStack(alignment: .leading, spacing: 10) {
            KitLabel("Monitors")
            HStack(alignment: .top, spacing: 12) {
                ForEach(present.choices) { one in
                    let on = present.ticked.contains(one.id)
                    Button { present.tick(one) } label: { MonitorTile(monitor: one, picture: present.pictures[one.id], width: width, on: on) }
                        .buttonStyle(.plain).accessibilityLabel(one.name).accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityHint(on ? "Takes it out" : "Adds it")
                }
            }
            if invite.chosen.count > 1 {
                HStack(spacing: 8) {
                    KitLabel("Show")
                    KitTabs(tabs: MonitorWay.allCases.map { (tag: $0, name: $0.label, icon: PresentChoices.icon($0)) },
                            picked: Binding(get: { present.way }, set: { present.setWay($0) }))
                        .accessibilityElement(children: .contain).accessibilityLabel("How the monitors show")
                }
            }
        }
    }
}
