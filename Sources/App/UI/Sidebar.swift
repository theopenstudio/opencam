import Interop
import SwiftUI

/// A place in the app, with a row in the sidebar. Only rooms that work have one: nothing says "coming soon".
/// A new room is a case here, its words and icon below, and a view in `MainView`.
enum AppRoom: String, CaseIterable, Identifiable {
    case home, ideas, record, podcast, cutting, meetings, jobs, all, broll, finished, photos, skills, styles

    var id: String { rawValue }
    /// Home and the rooms that come from the person's own folders. They are only there with something in them.
    var content: ContentRoom? { ContentRoom(rawValue: rawValue) }
    init(_ room: ContentRoom) { self = AppRoom(rawValue: room.rawValue)! }
    /// The rooms with the camera.
    var films: Bool { self == .record || self == .podcast }
    /// The rooms of the Library.
    var place: LibraryPlace? { LibraryPlace(rawValue: rawValue) }
    var label: String { content?.label ?? place?.label ?? own.label }
    var icon: String { content?.icon ?? place?.icon ?? own.icon }
    /// The rest have their own.
    private var own: (label: String, icon: String) {
        switch self {
        // One place for both: alone, and in a room. The sidebar has one row for them.
        case .record: return ("Studio", "record.circle")
        case .podcast: return ("Studio", "record.circle")
        case .cutting: return ("Cutting room", "scissors")
        case .meetings: return ("Meetings", "person.2")
        case .jobs: return ("Jobs", "list.bullet.indent")
        default: return (rawValue, "film")
        }
    }
    var help: (entry: String, text: String) {
        switch self {
        case .home: return ("Home", "What needs you, and what is new.")
        case .ideas: return ("Ideas", "Your ideas, from your own files.")
        case .skills: return ("Skills folder", "What Claude knows how to do with your videos.")
        case .styles: return ("Styles folder", "Looks for a finished video.")
        case .record, .podcast: return ("Studio", "Your camera, your script and the record button, by yourself or in a room with people.")
        case .cutting: return ("Open a take", "Everything you recorded. Click a take to cut it.")
        case .meetings: return ("Meetings, step by step", "Recordings, transcripts, summaries and your notes.")
        case .jobs: return ("Jobs", "All AI work, its steps, tools and feedback.")
        case .all: return ("The Library", "Everything you filmed. Click a clip to play it.")
        case .broll: return ("B-roll room", "Your B-roll clips, and which ones you haven't used.")
        case .finished: return ("Finished videos", "What you exported from your takes.")
        case .photos: return ("Photos", "Photos from your cameras, by day.")
        }
    }
}

/// The rooms, the last take, How to and Settings. Only icons in a small window, or once it is folded.
struct Sidebar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    @ObservedObject var footage: LibraryModel
    @ObservedObject var jobs: JobCenter
    @ObservedObject var content: ContentModel
    /// The window is too small for the names.
    let tight: Bool
    @AppStorage(Sidebar.foldedKey) private var folded = false
    /// The icon under the mouse, for its name. Pictures of the panel set it.
    @State private var feedbackOpen = false
    @State var tip: SideTip?
    @Environment(\.openSettings) private var openSettings

    /// Kept for the next time the app opens.
    static let foldedKey = "sidebarFolded"
    /// The rooms under Studio are put away.
    static let roomsShutKey = "sidebarRoomsShut"
    /// Only icons.
    private var small: Bool { tight || folded }

    static func width(small: Bool) -> Double { small ? 76 : 226 }
    /// Where macOS puts its three buttons.
    static let lights = 34.0

    var body: some View {
        VStack(alignment: small ? .center : .leading, spacing: 2) {
            brand.frame(maxWidth: .infinity, alignment: small ? .center : .leading).padding(.top, Self.lights).padding(.bottom, 14).background(WindowHandle())
            // In a low window the rooms scroll, so How to and Settings always show.
            ScrollView {
                VStack(alignment: small ? .center : .leading, spacing: 2) {
                    ForEach(rooms) { room in
                        if room == .all { heading("Library") } else if room == rooms.first(where: { $0 == .skills || $0 == .styles }) { heading("Know-how") }
                        if room == .record {
                            StudioRows(model: model, rooms: model.rooms, call: model.call, small: small, tip: $tip)
                        } else {
                            row(room.label, room.icon, on: model.sidebarRoom == room, count: count(room)) { model.go(room) }
                                .howTo(room.help.entry, room.help.text)
                                .modifier(TakesStop(on: room == .cutting))
                        }
                    }
                }
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).padding(.bottom, 8)
            if !small { LastTake(model: model, library: library).padding(.bottom, 8) }
            row("Feedback", "lightbulb", on: feedbackOpen) { feedbackOpen = true }
                .howTo("Feedback, step by step", "Suggest a change or report a problem.")
                .tourStop(.productFeedback)
                .sheet(isPresented: $feedbackOpen) { FeedbackSheet() }
            row("How to", "questionmark.circle", on: false) { model.showHelp.toggle() }
                .help("How to use OpenCam. Or press ? with the mouse on something.")
            row("Settings", "gearshape", on: false) {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            .howTo("Wallpaper", "Settings: the wallpaper, where takes go, what happens after each one, and more.")
        }
        .padding(.horizontal, small ? 10 : 12).padding(.vertical, 14)
        .frame(width: Self.width(small: small))
        .frame(maxHeight: .infinity, alignment: .top)
        .glass(Kit.Corner.sidebar)
        .coordinateSpace(name: SideTip.space)
        // Outside the panel, over whatever is beside it.
        .overlay(alignment: .topLeading) { if small, let tip { SideTipView(tip: tip).offset(x: Self.width(small: true) + 6, y: tip.y - SideTipView.height / 2) } }
        .onChange(of: small) { tip = nil }
    }

    /// The same button in both sizes. In a small window there is no room for the names, so it isn't there.
    private var fold: some View {
        Button { folded.toggle() } label: { Image(systemName: "sidebar.left").font(.system(size: 14)).frame(width: 30, height: 28).contentShape(Rectangle()) }
            .buttonStyle(.plain).focusable(false).foregroundStyle(.quiet)
            .howTo("Fold the side panel", folded ? "Show the names again." : "Show only the icons, for more space.")
            .accessibilityLabel(folded ? "Show the side panel" : "Fold the side panel")
            .modifier(TipWhenSmall(name: small ? "Show names" : nil, shown: $tip))
    }

    /// `podcast` has no row of its own: it is the Studio with a room.
    private var rooms: [AppRoom] { AppRoom.allCases.filter { $0 != .podcast && $0.content.map(content.shows) ?? $0.place.map(footage.has) ?? true } }

    private func count(_ room: AppRoom) -> Int? {
        switch room {
        case .record, .podcast: return nil
        case .cutting: return library.takes.filter { $0.partOf == nil }.count
        case .jobs: return jobs.active
        default: return room.content.map(content.count) ?? room.place.map(footage.count)
        }
    }

    @ViewBuilder private func heading(_ title: String) -> some View {
        if small { Kit.line.frame(width: 28, height: 1).padding(.vertical, 5) } else { KitLabel(title).padding(.leading, 10).padding(.top, 12).padding(.bottom, 4) }
    }

    /// Only a picture of the app sets it.
    static var version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    private var brand: some View {
        let version = Self.version
        let name = HStack(spacing: 9) {
            Image(systemName: "video").font(.system(size: 17, weight: .medium)).frame(width: 22)
            if !small {
                Text("OpenCam").font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Text(version).font(.system(size: 11)).monospacedDigit().foregroundStyle(.quiet)
            }
        }
        .help("OpenCam \(version)")
        .accessibilityElement(children: .ignore).accessibilityLabel("OpenCam \(version)")
        return Group {
            if small {
                VStack(spacing: 8) { name; if !tight { fold } }
            } else {
                HStack(spacing: 4) { name; fold }.padding(.leading, 10)
            }
        }
    }

    private func row(_ title: String, _ icon: String, on: Bool, count: Int? = nil, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.system(size: 15, weight: .regular)).frame(width: 20)
                if !small {
                    Text(title).font(.kit(.row)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let count, count > 0 { CountPill(count) }
                }
            }
        }
        .buttonStyle(RowStyle(on: on, small: small))
        .accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
        .modifier(TipWhenSmall(name: small ? title : nil, count: count, shown: $tip))
    }

    /// The Studio, and under it the rooms that are active. With none it is one row like any other.
    private struct StudioRows: View {
        @ObservedObject var model: AppModel
        @ObservedObject var rooms: RoomsModel
        /// Who is in your room, for its count.
        @ObservedObject var call: CallModel
        let small: Bool
        @Binding var tip: SideTip?
        @AppStorage(Sidebar.roomsShutKey) private var shut = false
        @State private var renaming: RoomsModel.Listed?
        @State private var name = ""

        var body: some View {
            let active = rooms.live, waiting = rooms.waitingElsewhere + rooms.waiting.count
            let people = active.reduce(0) { $0 + (rooms.inside($1) ?? 0) }
            // On Home, while it records there, Home is the page.
            let on = model.sidebarRoom.films
            VStack(alignment: small ? .center : .leading, spacing: 2) {
                Button { model.go(rooms.here == nil ? .record : .podcast) } label: {
                    HStack(spacing: 11) {
                        Image(systemName: AppRoom.record.icon).font(.system(size: 15)).frame(width: 20)
                        if !small {
                            Text(AppRoom.record.label).font(.kit(.row)).lineLimit(1)
                            Spacer(minLength: 0)
                            // With the rooms put away, whoever waits still shows.
                            if waiting > 0, shut || rooms.waitingElsewhere > 0 { WaitingBadge(count: waiting) }
                            if people > 0 { PeopleCount(people) }
                        }
                    }
                    .padding(.trailing, small || active.isEmpty ? 0 : 22)
                }
                .buttonStyle(RowStyle(on: on, small: small))
                .accessibilityLabel(AppRoom.record.label).accessibilityValue(people > 0 ? "\(RoomWords.people(people)) in your rooms" : "").accessibilityAddTraits(on ? .isSelected : [])
                .modifier(TipWhenSmall(name: small ? AppRoom.record.label : nil, count: people, people: true, shown: $tip))
                .howTo(AppRoom.record.help.entry, AppRoom.record.help.text)
                .overlay(alignment: .trailing) {
                    if !small, !active.isEmpty {
                        Button { shut.toggle() } label: {
                            Image(systemName: shut ? "chevron.right" : "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.quiet).frame(width: 26, height: 36).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).focusable(false).padding(.trailing, 2)
                        .howTo("Rooms", shut ? "Show your rooms." : "Put your rooms away.")
                        .accessibilityLabel(shut ? "Show rooms" : "Hide rooms")
                    }
                }
                if !small, !shut, !active.isEmpty {
                    KitLabel("Live rooms").padding(.leading, 16).padding(.top, 8).padding(.bottom, 2)
                    ForEach(active) { one in
                        RoomRow(name: one.name, here: rooms.here == one.id, waiting: self.waiting(one.id), inside: rooms.inside(one),
                                go: { model.openRoom(one.id) }, close: { model.askClose(one) })
                            .contextMenu { menu(one) }
                    }
                }
            }
            .alert("Rename the room", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $name)
                Button("Save") { if let one = renaming { model.attempt { try rooms.rename(one.id, to: name) } } }
                Button("Cancel", role: .cancel) {}
            }
        }

        private func waiting(_ id: String) -> Int { id == rooms.here ? rooms.waiting.count : rooms.others[id]?.waiting.count ?? 0 }

        @ViewBuilder private func menu(_ one: RoomsModel.Listed) -> some View {
            Button("Go in") { model.openRoom(one.id) }.disabled(rooms.here == one.id && model.looking == nil)
            Button("Copy link") { link(one, mail: false) }
            Button("Invite by email") { link(one, mail: true) }
            Divider()
            Button("Rename...") { name = one.name; renaming = one }
            Button("Close room...") { model.askClose(one) }
            Button("Delete...", role: .destructive) { model.askDelete(one) }
        }

        /// With calls not set up, what to do is in the room's own panel, which may not be on screen: it is said instead.
        private func link(_ one: RoomsModel.Listed, mail: Bool) {
            if let why = rooms.call.missing { model.problem = why } else { model.copyLink(one.id, mail: mail) }
        }
    }

    private struct TakesStop: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View { if on { content.tourStop(.takes) } else { content } }
    }

    fileprivate struct RowStyle: ButtonStyle {
        let on: Bool, small: Bool
        var height = 36.0
        /// A soft fill with no edge: the room you are in.
        var soft = false

        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, on: on, small: small, height: height, soft: soft) }

        private struct Face: View {
            let configuration: Configuration, on: Bool, small: Bool, height: Double, soft: Bool
            @State private var over = false

            var body: some View {
                let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                configuration.label
                    .padding(.horizontal, small ? 0 : 10).frame(height: height).frame(maxWidth: .infinity, alignment: small ? .center : .leading)
                    .background(.white.opacity(on ? 0.18 : soft ? 0.14 : over ? 0.08 : 0), in: shape)
                    .overlay { if on { shape.strokeBorder(.white.opacity(0.4)) } }
                    .contentShape(shape)
                    .opacity(configuration.isPressed ? 0.75 : 1)
                    .onHover { over = $0 }
            }
        }
    }
}

/// One active room under Studio: which one you are in, its name, who waits and how many are inside. Under the mouse, a way to close it.
struct RoomRow: View {
    let name: String, here: Bool, waiting: Int
    /// nil: not known.
    let inside: Int?
    let go: () -> Void, close: () -> Void
    /// The mouse is on it. Pictures of the panel set it.
    @State var over = false

    var body: some View {
        Button(action: go) {
            HStack(spacing: 8) {
                Circle().fill(here ? Color.green : .clear).overlay { if !here { Circle().strokeBorder(.white.opacity(0.6)) } }.frame(width: 7, height: 7).frame(width: 20)
                Text(name).font(.system(size: 12.5, weight: here ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if waiting > 0 { WaitingBadge(count: waiting) }
                if let inside {
                    if inside > 0 { PeopleCount(inside) } else { Text("Empty").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).fixedSize() }
                }
            }
            .padding(.trailing, over ? 20 : 0)
        }
        .buttonStyle(Sidebar.RowStyle(on: false, small: false, height: 28, soft: here))
        .howTo("Rooms", RoomWords.rowTip(here: here))
        .accessibilityLabel(RoomWords.row(name, here: here, waiting: waiting, inside: inside)).accessibilityAddTraits(here ? .isSelected : [])
        .overlay(alignment: .trailing) {
            if over {
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 22, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).focusable(false).foregroundStyle(.quiet).padding(.trailing, 4)
                    .howTo("Leave a room", "Close this room. It asks first.").accessibilityLabel("Close \(name)")
            }
        }
        .onHover { over = $0 }
    }
}

/// The name of an icon in the folded side panel. macOS waits more than a second before it shows a tooltip, and this one doesn't wait.
struct SideTip: Equatable {
    static let space = "sidebar"
    let name: String, count: Int?, y: Double
    /// The count is of people.
    var people = false
}

/// Says which icon the mouse is on. Nothing when `name` is missing.
private struct TipWhenSmall: ViewModifier {
    let name: String?
    var count: Int?
    var people = false
    @Binding var shown: SideTip?
    @State private var middle = 0.0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Double.self) { $0.frame(in: .named(SideTip.space)).midY } action: { middle = $0 }
            .onHover { over in
                // The mouse may already be on the next one, whose name stays.
                if over, let name { shown = SideTip(name: name, count: count, y: middle, people: people) } else if shown?.name == name { shown = nil }
            }
    }
}

private struct SideTipView: View {
    static let height = 30.0
    let tip: SideTip

    var body: some View {
        HStack(spacing: 8) {
            Text(tip.name).font(.system(size: 13, weight: .medium))
            if let count = tip.count, count > 0 {
                if tip.people { PeopleCount(count) } else { Text("\(count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.quiet) }
            }
        }
        .lineLimit(1).fixedSize().padding(.horizontal, 11).frame(height: Self.height)
        .foregroundStyle(.white)
        .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.22)) }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The newest take, so what you just recorded is one click away, and says what is happening to it.
struct LastTake: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    @State private var asking: TakeItem?

    var latest: TakeItem? {
        // Wait for the saved movie to appear in the scan instead of offering an older take.
        if let saved = model.barTake ?? model.savedTake?.movie {
            return library.takes.first { $0.partOf == nil && $0.movie.standardizedFileURL == saved.standardizedFileURL }
        }
        return library.takes.filter { $0.partOf == nil }.max(by: { $0.date < $1.date })
    }

    var body: some View {
        if let take = latest, model.state == .idle {
            HStack(spacing: 0) {
                Button { model.openEditor(take) } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            Color.black.opacity(0.4)
                            if let picture = library.pictures[take.id] { Image(nsImage: picture).resizable().scaledToFill() }
                        }
                        .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(take.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                            Text(status(take)).font(.system(size: 11)).foregroundStyle(failed(take) ? Kit.amber : Kit.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false)
                .howTo("Last take", "Your last take: \(take.title). Click to cut it.")
                .accessibilityLabel("Last take, \(take.title)")
                .accessibilityAction(named: "Move to Trash...") { asking = take }

                Button { asking = take } label: {
                    Image(systemName: "trash").font(.system(size: 14))
                        .frame(width: 36, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .howTo("Last take", "Move to Trash. Asks first.")
                .accessibilityLabel("Move to Trash...")
                .popover(item: $asking, arrowEdge: .top) { selected in
                    LastTakeQuestion(model: model, take: selected) { asking = nil }
                }
                .padding(.trailing, 4)
            }
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .tourStop(.lastTake)
            .onDisappear { asking = nil }
            .contextMenu {
                Button("Open") { model.openEditor(take) }
                Button("Reveal in Finder") { model.reveal([take]) }
                TranscriptMenuItems(model: model, take: take)
                Divider()
                Button("Move to Trash...") { asking = take }
            }
        }
    }

    private func failed(_ take: TakeItem) -> Bool { if case .failed? = model.takeStatus[take.name] { return true } else { return false } }

    func status(_ take: TakeItem) -> String {
        let after = model.takeAfter[take.name] ?? .nothing
        switch model.takeStatus[take.name] {
        case .waiting?, .running?: return after.busy
        case .saved?: return "\(clockText(take.length)), \(after.done.prefix(1).lowercased() + after.done.dropFirst())"
        case .failed?: return "Saved here. See the take for more."
        case .local?, nil: return "\(clockText(take.length)), last take"
        }
    }
}

/// Puts macOS's three window buttons inside the sidebar, and lets the wallpaper go under them.
struct WindowDress: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) { (view as? Probe)?.place() }

    final class Probe: NSView {
        private var watching: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watching.forEach(NotificationCenter.default.removeObserver)
            watching = []
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarSeparatorStyle = .none
            // macOS puts the buttons back where they were after each of these.
            for name in [NSWindow.didResizeNotification, NSWindow.didExitFullScreenNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didChangeScreenNotification] {
                watching.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.place() } })
            }
            place()
            DispatchQueue.main.async { [weak self] in self?.place() }
        }

        /// 14 in from the sidebar's corner.
        func place() {
            // SwiftUI may have put its own delegate back.
            if let window, AppModel.shared.window === window { AppModel.shared.windowKeeper.keep(window) }
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
            guard buttons.count == 3, let bar = buttons[0].superview, let box = bar.superview, let frame = box.superview else { return }
            let height = 52.0
            if box.frame.height != height { box.frame = CGRect(x: 0, y: frame.bounds.height - height, width: frame.bounds.width, height: height) }
            for (i, button) in buttons.enumerated() {
                let at = CGPoint(x: 25 + Double(i) * 20, y: (bar.frame.height - 33 - button.frame.height / 2).rounded())
                if button.frame.origin != at { button.setFrameOrigin(at) }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Moves the window when dragged, and fills the screen on a double-click, like a title bar.
struct WindowHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Handle() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Handle: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }
}

/// The question belongs to the clicked take, even if the library refreshes during the copy check.
struct LastTakeQuestion: View {
    @ObservedObject var model: AppModel
    let take: TakeItem
    let close: () -> Void
    @State private var question: AppModel.Trashing?
    @State private var reason: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let question, reason == nil, !question.copies.isEmpty {
                EverywhereSheet(model: model, what: question, choose: confirm)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(TakeLibrary.trashQuestion([take])).font(.headline)
                    Text(reason ?? question?.details ?? "Checking the take and its copies…")
                    HStack {
                        Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                        Spacer()
                        if reason != nil {
                            Button("Try Again") { reason = nil; question = nil; attempt += 1 }
                        } else if question != nil {
                            Button("Move to Trash", role: .destructive) { confirm(.local) }
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true).padding(16).frame(width: 320)
            }
        }
        .task(id: attempt) {
            if let why = model.lastTakeBlock(take) { reason = why; return }
            let all = model.allOf([take])
            var ask = model.trashPrompt([take], all: all)
            if model.hasFootage {
                ask.copies = await Everywhere.copies(of: all.map(\.movie), tool: FootageHandoff.findTool())
            }
            guard !Task.isCancelled else { return }
            reason = model.lastTakeBlock(take)
            question = ask
        }
    }

    private func confirm(_ choice: EverywhereSheet.Choice) {
        reason = model.answerLastTake(take, choice)
        if reason == nil { close() }
    }
}
