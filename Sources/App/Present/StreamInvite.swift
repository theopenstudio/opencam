import AppKit
import Call
import Document
import SwiftUI

/// The card that opens a room: its name, its link, who to mail it to, and the rooms from before. It also invites to a
/// room there is. Nothing is recorded, and nobody can come in until you are in the room.
@MainActor
final class StreamInvite: ObservableObject {
    unowned let app: AppModel
    @Published private(set) var isOpen = false
    /// The room there is that the card invites to. nil: the card opens a new one.
    @Published private(set) var of: String?
    /// The new room's name.
    @Published var name = "" { didSet { if isOpen, name != oldValue { refresh() } } }
    /// The new room, once its link was copied or mailed: it is there from then on, whatever the card does next.
    @Published private(set) var written: String?
    /// The room's link. nil: not yet, and the card says why.
    @Published private(set) var link: String?
    /// Guest calls are off or not set up.
    @Published private(set) var missing: String?
    /// Something else is in the way of going into a room.
    @Published private(set) var blocked: String?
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
    /// Your own address was missing when the card opened, so it asks for it here.
    @Published private(set) var asksEmail = false
    /// The cursor is in a field where Return doesn't mail anybody.
    var elsewhere = false
    /// Goes up when the card closes, so a late answer is for nobody.
    var editingHours = false
    private var turn = 0
    /// The new room as it will be, so its link can be shown before it is made.
    private var draft = CallRoom()
    private var copiedEnds: Task<Void, Never>?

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

    private var rooms: RoomsModel { app.rooms }
    /// The room the card is about, when there is one yet.
    var room: String? { of ?? written }
    /// A new room can't be made: five are open.
    private var usesStudio: Bool {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return room == nil && (typed.isEmpty || typed == rooms.nextName)
    }
    var full: Bool { room == nil && rooms.isFull && !(usesStudio && rooms.studioRoom?.room.state == .active) }

    /// A new room.
    func open() {
        guard !isOpen, app.present.phase == .off else { return }
        show(rooms.here)
    }

    /// Invite by email, for a room there is.
    func open(room id: String) {
        guard app.present.phase == .off else { return }
        rooms.reload()
        guard rooms.find(id)?.room.state == .active else { return }
        cancel()
        show(id)
    }

    private func show(_ id: String?) {
        app.present.choosing = false
        app.showHelp = false
        app.tour.cancel()
        // A field takes the keys only when it is clicked.
        app.window?.makeFirstResponder(nil)
        rooms.reload()
        draft = CallRoom()
        draft.replaceLink(with: .init())
        (of, written, link, copied, elsewhere) = (id, nil, nil, false, false)
        address = ""
        (said, mailed, sent, unsure) = (nil, false, false, false)
        name = id.flatMap(rooms.find)?.name ?? rooms.nextName
        asksEmail = rooms.myEmail == nil
        isOpen = true
        refresh()
    }

    /// Looks again at everything that can be in the way.
    func refresh() {
        guard isOpen else { return }
        // Closed or deleted meanwhile: there is nothing to invite to.
        if let id = room, rooms.find(id)?.room.state != .active { return cancel() }
        missing = app.streamMissing
        blocked = missing == nil ? app.streamBlocked : nil
        let new: String?
        if missing != nil || full { new = nil }
        else if let room { new = rooms.roomLink(room) }
        else if usesStudio, let studio = rooms.studioRoom {
            // Preview a closed room's next link without reopening it on Cancel.
            if studio.room.state == .active { new = rooms.roomLink(studio.id) }
            else { new = draft.link.flatMap { app.call.link($0, in: studio.id) } }
        } else { new = rooms.link(of: draft) }
        if link != new { link = new }
    }

    func cancel() {
        turn += 1
        sending = false
        isOpen = false
        copiedEnds?.cancel()
    }

    /// The room is made the first time it is needed, and takes the name in the field. nil: why is said in the card.
    private func write() -> String? {
        if let of { return of }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let written {
                if !typed.isEmpty { try rooms.rename(written, to: typed) }
                return written
            }
            written = try usesStudio ? rooms.openStudioRoom(draft: draft) : rooms.create(typed, draft: draft)
            if let written { name = rooms.find(written)?.name ?? typed }
            return written
        } catch {
            said = error.localizedDescription
            return nil
        }
    }

    /// What goes wrong inside is said in the card, not behind it.
    private func quietly<T>(_ work: () -> T) -> (T, String?) {
        let was = app.problem
        app.problem = nil
        let out = work(), why = app.problem
        app.problem = was
        return (out, why)
    }

    func copy() {
        guard link != nil, let id = write() else { return }
        let (went, why) = quietly { rooms.copyLink(in: id) }
        guard went else { return said = why }
        copied = true
        copiedEnds?.cancel()
        copiedEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.copied = false }
        }
    }

    /// Sent by your guest page's site. When it can't be, a ready mail opens in your own mail app, and you send it.
    func email() {
        guard !sending, link != nil else { return }
        let people = Self.addresses(address)
        if let bad = people.bad { return said = "\"\(SnippetPlaces.short(bad, 24))\" isn't an email address." }
        guard !people.good.isEmpty else { return }
        guard rooms.myEmail != nil else { asksEmail = true; return said = "Type your own email too: an invite needs it." }
        guard let room = write() else { return }
        // The second click, after a send that may have gone.
        if unsure { return mailApp(room, people.good) }
        let to = Array(people.good.prefix(InviteMail.most))
        guard let site = quietly({ rooms.siteMail(in: room, to: to) }).0 else { return mailApp(room, people.good) }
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
            if same { address = "" }
            sent = true
        case let .missed(who):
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
        let (went, problem) = quietly { rooms.mailLink(in: room, to: people) }
        if went {
            (mailed, unsure, said) = (true, false, why)
        } else {
            said = problem ?? "No mail app opened. Copy the link instead, and paste it in a message."
        }
    }

    /// Not while an invite is on its way: it takes a moment, and it may end in your mail app.
    var canOpen: Bool { missing == nil && blocked == nil && !full && !sending }

    var mailButton: String { sending ? "Sending…" : unsure ? "Open mail" : sent ? "Sent" : mailed ? "Mail ready" : "Email it" }

    /// Makes the room, when the card hasn't yet, and goes in.
    func openRoom() {
        refresh()
        guard isOpen, canOpen, let id = write() else { return }
        go(to: id)
    }

    /// Into a room there is.
    func go(to id: String) {
        cancel()
        app.openRoom(id)
    }

    func reopen(_ id: String) {
        cancel()
        app.reopenRoom(id)
    }

    /// A key while the card is open. false: it goes on, to the field or the menus.
    func key(_ code: UInt16, command: Bool, typing: Bool) -> Bool {
        if command || editingHours { return false }
        switch code {
        case 53: cancel()
        // In the email field, Return mails what is typed, and going in is never a slip there, also not right after the field
        // was emptied. It also never opens the mail app for a mail that may have gone: that takes a click.
        case 36, 76:
            if typing, !elsewhere, !address.trimmingCharacters(in: .whitespaces).isEmpty { if !unsure { email() } } else if !(typing && sent) { if of != nil, app.rooms.here == of { cancel() } else { openRoom() } }
        case 48: return false
        default: return !typing
        }
        return true
    }
}

/// Over the whole window while the card is open.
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

    private var card: some View { StreamInviteCard(app: model, invite: invite, rooms: model.rooms) }
}

struct StreamInviteCard: View {
    let app: AppModel
    @ObservedObject var invite: StreamInvite
    @ObservedObject var rooms: RoomsModel
    @State private var hoursOpen = false
    @State private var editing: RoomsModel.Listed?
    private enum Field { case name, email, own }
    @FocusState private var typing: Field?
    private static let width = 420.0, row = 34.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(invite.of == nil ? "Open a room" : "Invite to \(invite.name)").font(.system(size: 24, weight: .light)).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(about).font(.kit(.body)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if let missing = invite.missing {
                VStack(alignment: .leading, spacing: 10) {
                    warning(missing)
                    StreamSettingsButton(app: app)
                }
            } else if invite.full {
                warning(RoomsModel.fullWords)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if invite.of == nil {
                        TextField(rooms.nextName, text: $invite.name).focused($typing, equals: .name).kitField("door.left.hand.open").accessibilityLabel("Room name")
                    }
                    if let link = invite.link { share(link) }
                }
                if let why = invite.blocked { warning(why) }
            }
            if invite.of == nil {
                if invite.missing == nil && !rooms.isFull {
                    Button("New client room...") { editing = nil; hoursOpen = true }
                        .buttonStyle(.pill).controlSize(.small).howTo("Client hours, step by step")
                }
                before
            }
            buttons
        }
        .frame(width: Self.width, alignment: .leading)
        .padding(22).fixedSize(horizontal: false, vertical: true)
        .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous))
        .floatingGlass()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .focusable(false)
        .sheet(isPresented: $hoursOpen) {
            ClientHoursForm(rooms: rooms, invite: invite, editing: editing)
        }
        .onChange(of: hoursOpen) { _, open in invite.editingHours = open }
        .onAppear { typing = nil }
        .onChange(of: typing) { _, now in invite.elsewhere = now == .name || now == .own }
        // A room was closed, renamed or made meanwhile.
        .onChange(of: rooms.all) { _, _ in invite.refresh() }
    }

    /// An emailed invite comes straight in only when your own site sends it.
    private var about: String {
        if let id = invite.of, let hours = rooms.find(id)?.room.hours {
            let day = Calendar(identifier: .gregorian).weekdaySymbols[hours.weekday - 1]
            func time(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
            return "Guests can join while you are here every \(day), \(time(hours.start)) to \(time(hours.end)) (\(hours.zone))."
        }
        if invite.of == nil, let studio = rooms.studioRoom, studio.name == invite.name, studio.room.state == .active {
            return "Reuses this link. Previously admitted guests can return. Type another name for a separate room."
        }
        return app.call.place().site.isEmpty ? "They join from a browser, and you let each one in."
            : "They join from a browser. People you email come straight in while you're there. Anyone with the copied link waits for you."
    }

    private var buttons: some View {
        let inIt = invite.of != nil && rooms.here == invite.of
        return HStack(spacing: 8) {
            Button(invite.written != nil || invite.of != nil ? "Done" : "Cancel") { invite.cancel() }.buttonStyle(.pill)
            Spacer(minLength: 12)
            if !inIt {
                Button(invite.of == nil ? "Open room" : "Go in") { invite.openRoom() }.buttonStyle(.pillMain).disabled(!invite.canOpen)
            }
        }
        .controlSize(.large)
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
                    .accessibilityLabel("The room's link: \(link)")
                Button { invite.copy() } label: { Text(invite.copied ? "Copied" : "Copy link").frame(width: 62) }.buttonStyle(.pill)
            }
            HStack(spacing: 8) {
                TextField("Emails to invite", text: $invite.address).focused($typing, equals: .email).kitField("envelope").accessibilityLabel("Email addresses to invite")
                Button { invite.email() } label: { Text(invite.mailButton).frame(width: 62) }
                    .buttonStyle(.pill).disabled(invite.sending || invite.address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            // What is wrong with the addresses is said right under them.
            if let said = invite.said { warning(said) }
            if invite.asksEmail, !invite.address.isEmpty { MyEmail().focused($typing, equals: .own) }
        }
    }

    // MARK: The rooms from before

    @ViewBuilder private var before: some View {
        let active = rooms.active.filter { $0.id != invite.written }, closed = rooms.closed
        // With the fields gone there is room for more rows. Half a row says the list goes on.
        let most = invite.full || invite.missing != nil ? 6.5 : 4.5
        if !active.isEmpty || !closed.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                KitLabel("Your rooms")
                // A long list scrolls, in the card.
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(active) { line($0) }
                        ForEach(closed) { line($0) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(Double(active.count + closed.count), most) * Self.row)
            }
        }
    }

    private func line(_ one: RoomsModel.Listed) -> some View {
        let open = one.room.state == .active, here = rooms.here == one.id, waiting = rooms.others[one.id]?.waiting.count ?? 0
        let live = open && rooms.isLive(one)
        return HStack(spacing: 8) {
            Circle().fill(live ? Color.green : .clear).overlay(Circle().strokeBorder(live ? .clear : Kit.quiet)).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(one.name).font(.kit(.body)).lineLimit(1).truncationMode(.middle)
            Text(!open ? "Closed" : here ? "You're in it" : one.room.hours != nil && waiting == 0 ? "Client" : waiting > 0 ? "\(waiting) waiting" : live ? "Live" : "Saved").font(.kit(.small)).foregroundStyle(waiting > 0 && !here ? Kit.amber : Kit.quiet).lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            Group {
                if !open {
                    Button("Open again") { invite.reopen(one.id) }.disabled(rooms.isFull || invite.blocked != nil || invite.missing != nil)
                } else if !here {
                    if invite.full { Button("Close room") { app.askClose(one) } }
                    Button("Go in") { invite.go(to: one.id) }.disabled(invite.blocked != nil)
                }
            }
            .buttonStyle(.pill).controlSize(.small).fixedSize()
        }
        .frame(height: Self.row)
        .contentShape(Rectangle())
        .contextMenu {
            if open && !here && one.room.hours != nil {
                Button("Client hours...") { editing = one; hoursOpen = true }
                Button("Copy client link") { rooms.copyLink(in: one.id) }
            }
            if open { Button("Close Room...") { app.askClose(one) } }
            Button("Open in Cutting Room") { invite.cancel(); app.openRoomTakes(one) }
            Button("Show in Finder") { app.revealProject(one.name) }
            Button("Session Log...") { rooms.logOf = one.id }
            Divider()
            Button("Delete Room...", role: .destructive) { app.askDelete(one) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(one.name)
    }
}

/// Your own address, asked for where it is first needed. The same one as in Settings, Calls.
struct MyEmail: View {
    @AppStorage("call.replies") private var email = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Your own email", text: $email).kitField("person").accessibilityLabel("Your email")
            Text(!email.isEmpty && GuestEmail.clean(email) == nil ? "That isn't an email address yet." : "Answers to your invites go there.")
                .font(.kit(.small)).foregroundStyle(.quiet)
        }
    }
}
