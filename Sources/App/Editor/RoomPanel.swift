import AppKit
import Assist
import Document
import ImageIO
import Render
import SwiftUI

/// A room being made and put on the take. Lives on the editor, so leaving the Room panel while KIE works loses nothing.
/// Each click that sends (Expand the Room, Try again, a setting that has to be made again) makes one room: the first version is saved and put on the take at once,
/// and the second, if KIE gave two, waits here for Other version.
@MainActor
final class RoomJob: ObservableObject {
    let maker: RoomMaker
    /// His description of a new room, under Options. Empty: the default one.
    @Published var words = ""
    /// His own words for KIE, in place of the ones built from the rules and `words`, edited in Settings, AI, Frame expansion. Empty: the built ones.
    /// Read from Settings each time, so a change there is used by a panel that is already open.
    var prompt: String {
        get { UserDefaults.standard.string(forKey: Self.promptKey) ?? "" }
        set {
            guard newValue != prompt else { return }
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: Self.promptKey)
        }
    }
    nonisolated static let promptKey = "roomPrompt"
    /// The setting being made again for this take, while it is made. nil: a new room.
    @Published private(set) var again: Rooms.Saved?
    @Published private(set) var saving = false
    /// The setting being checked for fit after a tile click.
    @Published private(set) var checking: UUID?
    @Published var problem: String?
    /// The version from the last make that is on the take.
    @Published private(set) var shown: Rooms.Saved?
    /// The other version from the last make: not saved yet, or saved and one click away.
    @Published private(set) var other: Other?
    /// How the last room was made, for Try again.
    private(set) var last: (again: Rooms.Saved?, size: RoomSize, words: String)?
    /// What the versions were made from, so each is saved with the same frame, size and words, and lit by the moment it was made from (nil: the playhead). `tall`: made vertical.
    private var made: (frame: CGImage, size: RoomSize, words: String, again: Rooms.Saved?, at: Double?, tall: Bool)?
    /// A make started with `start`: kept, so closing the take stops it.
    @Published private var running: Task<Void, Never>?

    enum Other {
        case unsaved(RoomMaker.Choice)
        case saved(Rooms.Saved)
    }

    init(maker: RoomMaker? = nil) { self.maker = maker ?? RoomMaker() }

    /// Everything KIE is told for a new room, as it goes: his own words, or the ones built from the rules and the description.
    var told: String {
        get { prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? KIE.words(words) : prompt }
        set { prompt = newValue.trimmingCharacters(in: .whitespacesAndNewlines) == KIE.words(words) ? "" : newValue }
    }
    /// His own words are sent, not the built ones.
    var ownPrompt: Bool { !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// What goes to KIE for a room with these words: his own prompt when he set one, as it is sent, else the words the app builds.
    /// `tall`: for a vertical expansion.
    nonisolated static func sent(words: String, prompt: String, tall: Bool = false) -> String {
        let own = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? KIE.words(words, tall: tall) : own
    }

    nonisolated static let noRoom = "There is no frame expansion on this take."

    /// Give feedback: what he says is off with the room on the take is kept on this Mac, with the take's file name, the playhead, what KIE would be told for this room,
    /// and copies of the room's files (`RoomFeedback`). Written off the main thread. Nothing is sent.
    func feedback(_ note: String, on edit: EditorModel) async throws -> RoomFeedback.Saved {
        guard let saved = edit.room else { throw RecorderError(Self.noRoom) }
        let told = Self.sent(words: saved.room.words, prompt: prompt, tall: saved.room.isTall), take = edit.take.movie.lastPathComponent, time = edit.head.recorded
        let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return try await Task.detached { try RoomFeedback.save(note, about: saved, prompt: told, take: take, time: time, app: app) }.value
    }

    private var making: Bool { if case .working = maker.state { return true } else { return false } }

    /// Something is being sent, saved or checked: every click that could send is ignored until it ends.
    var busy: Bool { making || saving || running != nil || checking != nil }

    /// The take uses `setting`, or a room made again from it.
    static func uses(_ edit: EditorModel, _ setting: Rooms.Saved) -> Bool {
        edit.timeline.room?.id == setting.id || (edit.room?.room.from).map { $0 == setting.id } == true
    }

    /// Makes a room around `frame`, then saves the first version and puts the take in it. `sent` is the copy that goes to KIE, with the take's blurs on it;
    /// `at` is the recording time `frame` is from. With `again`, the setting is made again for this take, at its size and with its words.
    /// While one is being made or saved, this does nothing, so one click never sends twice.
    /// `tall`: a vertical expansion; `frame` and `sent` are then the camera cut in from its sides.
    func make(_ frame: CGImage, sent: CGImage? = nil, size: RoomSize, words: String? = nil, again: Rooms.Saved? = nil, at: Double? = nil, tall: Bool = false, into edit: EditorModel) async {
        guard !making, !saving else { return }
        problem = nil
        let words = KIE.roomDescription(again?.room.words ?? words ?? self.words)
        made = (frame, size, words, again, at, tall)
        last = (again, size, words)
        self.again = again
        defer { self.again = nil }
        await maker.make(frame: frame, sent: sent, size: size, words: words, prompt: prompt, tall: tall, take: edit.take.movie)
        guard case .picking = maker.state, let first = maker.choices.first else { return }
        let second = maker.choices.dropFirst().first
        other = nil
        guard let saved = await keep(first, into: edit) else { return }
        shown = saved
        other = second.map { .unsaved($0) }
    }

    /// Expand the Room, or Try again: from the take's frame at the playhead. Nothing is sent before this. The work is kept here, so `cancel` stops it.
    func start(_ edit: EditorModel, size: RoomSize, again: Rooms.Saved? = nil, words: String? = nil) {
        guard !busy else { return }
        running = Task { [weak self, weak edit] in
            if let edit, let still = await edit.roomFrame(size: size) {
                // The take may have closed while the frame was read: nothing goes.
                guard !Task.isCancelled else { return }
                await self?.make(still.real, sent: still.sent, size: size, words: words, again: again, at: still.at, tall: still.tall, into: edit)
            } else if !Task.isCancelled {
                self?.problem = "There is no camera picture here."
            }
            // A make stopped by `cancel` leaves the handle to whatever started after it.
            if !Task.isCancelled { self?.running = nil }
        }
    }

    /// Try again: the last room made again the same way, from the frame at the playhead.
    func retry(_ edit: EditorModel) {
        guard let last else { return }
        start(edit, size: last.size, again: last.again, words: last.words)
    }

    /// A tile of the setting was clicked. In use already: nothing. Fits this take: put on, free. A room made again from it for this take before: put on, free.
    /// Otherwise it is made again for this take, from the frame at the playhead, at its size and with its words. Clicks while something runs are ignored.
    func pick(_ setting: Rooms.Saved, on edit: EditorModel) async {
        guard !busy else { return }
        let setting = setting.room.from.flatMap(Rooms.find) ?? setting
        if Self.uses(edit, setting) { return }
        checking = setting.id
        let free = await fitting(setting, on: edit)
        checking = nil
        if let free {
            edit.setRoom(free)
        } else {
            start(edit, size: setting.room.size, again: setting)
        }
    }

    /// What a click on the setting puts on this take for free: the setting, if it fits, or the newest room made again from it that fits. nil: it has to be made again.
    func fitting(_ setting: Rooms.Saved, on edit: EditorModel) async -> Rooms.Saved? {
        if await edit.roomFits(setting) { return setting }
        for remake in Rooms.all() where remake.room.from == setting.id {
            if await edit.roomFits(remake) { return remake }
        }
        return nil
    }

    /// Other version: the take goes to the other version from the last make, saved the first time.
    func swap(_ edit: EditorModel) async {
        guard !busy, let other, let shown else { return }
        switch other {
        case let .saved(saved):
            edit.setRoom(saved, at: made?.at)
            self.shown = saved
        case let .unsaved(choice):
            guard let saved = await keep(choice, into: edit) else { return }
            self.shown = saved
        }
        self.other = .saved(shown)
    }

    /// Stops a make started with `start`, as when the take closes. Nothing more is asked of KIE.
    func cancel() {
        running?.cancel()
        running = nil
    }

    /// Saves a version and puts the take in it. A new one is named "Expansion", one made again the setting's name, made unique among the saved rooms.
    private func keep(_ choice: RoomMaker.Choice, into edit: EditorModel) async -> Rooms.Saved? {
        guard let made else { return nil }
        saving = true
        defer { saving = false }
        let from = made.again.map { $0.room.from ?? $0.id }
        do {
            let saved = try await maker.keep(choice, frame: made.frame, size: made.size, words: made.words, name: made.again?.room.name ?? "Expansion", from: from, tall: made.tall)
            edit.setRoom(saved, at: made.at)
            return saved
        } catch {
            problem = RoomMaker.words(error)
            return nil
        }
    }

    /// Where the take's camera goes on a tile of `size`, from the top left: where the picture puts it (`SceneCompositor.roomArea`), scaled to the tile.
    /// `canvas`: the room's own size (`RoomCanvas.size(tall:)`), and `camera` its shape there (cut in, for a vertical expansion).
    nonisolated static func cameraRect(_ box: Room.Box, camera: CGSize, canvas: CGSize = RoomCanvas.size, in size: CGSize) -> CGRect {
        let a = SceneCompositor.roomArea(camera: camera, place: CGRect(x: box.x, y: box.y, width: box.width, height: box.height), size: canvas)
        return CGRect(x: a.minX * size.width, y: a.minY * size.height, width: a.width * size.width, height: a.height * size.height)
    }
}

/// Room, in the right panel: Expand the Room, then the settings (the saved rooms), each with this take in it.
struct RoomPanel: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var job: RoomJob
    @ObservedObject var maker: RoomMaker
    @AppStorage("roomSize") private var size = RoomSize.medium
    /// The settings: saved rooms that are not a room made again from another.
    @State private var rooms: [Rooms.Saved] = []
    @State private var thumbs: [UUID: CGImage] = [:]
    /// This take's camera at the playhead, small, for the tiles.
    @State private var take: CGImage?
    @State private var keyThere = false
    /// Whether a click on each setting goes to KIE (true) or is free (false), for its tooltip. Missing: not known yet.
    @State private var sends: [UUID: Bool] = [:]
    @State private var options = false
    @State private var renaming: Rooms.Saved?
    @State private var newName = ""
    @State private var deleting: Rooms.Saved?
    /// Give feedback is open.
    @State private var feedback = false
    /// What he is writing. Kept here, so a click outside the box loses nothing.
    @State private var feedbackNote = ""
    @State private var feedbackProblem: String?
    @State private var feedbackSaving = false
    /// The last note was kept, and the panel says so until the room changes.
    @State private var feedbackKept = false

    init(edit: EditorModel) {
        _edit = ObservedObject(wrappedValue: edit)
        _job = ObservedObject(wrappedValue: edit.rooming)
        _maker = ObservedObject(wrappedValue: edit.rooming.maker)
    }

    static let cost = "One still frame of your camera, with your blurs on it, and the words for it go to KIE. About 25 cents (up to 50)."

    @Environment(\.tile) private var tile

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(edit.roomTall ? "Adds a bigger scene above and below your vertical frame, made by AI. Your video stays vertical. Only the area around your frame is made new."
                     : "Widens your frame with a bigger scene made by AI. Only the area around your frame is made new.")
                    .font(.system(size: 12)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    .howTo("Frame expansion")
                if edit.roomMissing {
                    Text("The expansion this take used is gone. It plays without it.").font(.system(size: 12)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                }
                expand
                if let problem = job.problem { Text(problem).font(.system(size: 12)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true) }
                if edit.timeline.room != nil {
                    HStack(alignment: .firstTextBaseline) {
                        Button("Remove expansion") { edit.setRoom(nil) }.disabled(job.busy)
                            .howTo("Frame expansion", "Takes the expansion off. Your take shows as it did before.")
                        Spacer()
                        if edit.room != nil { giveFeedback }
                    }
                    if feedbackKept {
                        Text(Self.feedbackKeptLine).font(.system(size: 12)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !rooms.isEmpty {
                    KitLine()
                    Text("Settings").font(.system(size: 13, weight: .semibold))
                    tiles
                }
            }
            .font(.system(size: 13))
            .focusable(false)
            .padding(.trailing, 4)
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in keyThere = KIEKey.there }
        .onChange(of: edit.timeline.room) {
            reload()
            feedbackKept = false
        }
        .task(id: rooms.map(\.id)) { await loadThumbs() }
        .task(id: edit.media == nil) { take = await edit.media?.cameraFrame(edit.timeline, at: edit.head.recorded, camera: 1, maxWidth: 480) }
        .task(id: TileCheck(rooms: rooms.map(\.id), media: edit.media != nil, room: edit.timeline.room?.id)) { await checkTiles() }
        .alert("Rename the expansion", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { saved in
            TextField("Name", text: $newName)
            Button("Save") { rename(saved) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(deleting?.room.name ?? "the expansion")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { saved in
            Button("Move to Trash", role: .destructive) { delete(saved) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Moves this expansion to the Trash. Takes that use it show without it.")
        }
    }

    // MARK: Expand the Room

    @ViewBuilder private var expand: some View {
        if !keyThere {
            AISettingsButton(page: .connections) { Text(tile.width < 250 ? "Add your KIE key" : "Add your KIE key in Settings, AI, Connections") }
                .howTo("Frame expansion", "Opens the AI settings, where the KIE key goes.")
        } else {
            Button { job.start(edit, size: size) } label: { Text("Expand the Frame").frame(maxWidth: .infinity) }
                .buttonStyle(.pillMain).controlSize(.large).disabled(job.busy || edit.frameSize == .zero)
                .howTo("Frame expansion", "Makes a new expansion around your frame at the playhead and puts your take in it. \(Self.cost)")
            Text(Self.cost).font(.system(size: 12)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        }
        DisclosureGroup("Options", isExpanded: $options) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Describe the room", text: $job.words, axis: .vertical).lineLimit(2...4).textFieldStyle(.kitBox).disabled(job.busy || job.ownPrompt)
                    .accessibilityLabel("What the expansion looks like")
                    .howTo("Frame expansion", "Leave this blank to extend your room in the style of the reference. Your position and size in the frame guide what fits.")
                Picker("", selection: $size) { ForEach(RoomSize.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().disabled(job.busy).accessibilityLabel("Size")
                    .howTo("Frame expansion", edit.roomTall ? "How big you are in a new vertical expansion. Small shows your whole camera, and leaves the most space around you. Medium and Large cut in from the sides."
                                                : "How big you are in a new expansion. Small leaves the most space around you.")
                HStack(spacing: 4) {
                    Text(job.ownPrompt ? "Your own prompt is sent, so the description above is not used." : "What KIE is told is in")
                        .foregroundStyle(job.ownPrompt ? Kit.amber : Kit.quiet).fixedSize(horizontal: false, vertical: true)
                    AISettingsButton(page: .frame) { Text(job.ownPrompt ? "Settings" : "Settings, AI, Frame expansion") }.buttonStyle(.kitLink)
                }
                .font(.system(size: 11))
                .howTo("Frame expansion", "Everything KIE is told is in Settings, AI, Frame expansion, where you can change it or put it back.")
            }
            .padding(.top, 4)
        }
        .font(.system(size: 12))
        .howTo("Frame expansion", "What a new expansion looks like, and how big you are in it.")
        Text("Pick a moment where you sit still with your arms in.").font(.system(size: 11)).foregroundStyle(.quiet).lineLimit(tile.width < 250 ? 2 : 1).minimumScaleFactor(0.8)
        if keyThere { progress }
    }

    @ViewBuilder private var progress: some View {
        switch maker.state {
        case let .working(text):
            VStack(alignment: .leading, spacing: 4) {
                if let again = job.again { Text("Making \(again.room.name) again for this take.").font(.system(size: 12)).foregroundStyle(.quiet) }
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text).font(.system(size: 12)) }
            }
        case let .failed(text):
            Text(text).font(.system(size: 12)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
        case .idle, .picking:
            if job.saving {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Saving the expansion").font(.system(size: 12)) }
            }
        }
        if !job.busy {
            HStack {
                if job.other != nil, let shown = job.shown, edit.timeline.room?.id == shown.id {
                    Button("Other version") { Task { await job.swap(edit) } }.controlSize(.small)
                        .howTo("Frame expansion", "Puts your take in the other expansion KIE made with this one. Free: nothing is sent.")
                }
                if job.last != nil {
                    Button("Try again") { job.retry(edit) }.controlSize(.small)
                        .howTo("Frame expansion", "Makes the last expansion again the same way, from the frame at the playhead, and puts your take in it. About 25 cents (up to 50).")
                }
            }
        }
    }

    // MARK: Give feedback

    static let feedbackKeptLine = "Saved. It is kept with the expansion's pictures for the next round of fixes."

    /// A small link beside Remove room, only while the take has a room. It opens a box to write what is off.
    private var giveFeedback: some View {
        Button("Give feedback...") {
            feedbackKept = false
            feedbackProblem = nil
            feedback = true
        }
        .buttonStyle(.kitLink).font(.system(size: 12)).focusable(false)
        .howTo("Frame expansion", "Write what is off with this expansion. It is kept on this Mac with its pictures, for fixing how expansions are made. Nothing is sent.")
        .popover(isPresented: $feedback, arrowEdge: .leading) { feedbackBox.kitSheet() }
    }

    private var feedbackBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What is off with this expansion?").font(.system(size: 13, weight: .semibold))
            TextField("The mic, the desk, the light, something cut off...", text: $feedbackNote, axis: .vertical)
                .lineLimit(4...8).textFieldStyle(.kitBox).disabled(feedbackSaving)
                .accessibilityLabel("What is off with this expansion")
            if let feedbackProblem {
                Text(feedbackProblem).font(.system(size: 12)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    feedbackNote = ""
                    feedback = false
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") { keepFeedback() }
                    .buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
                    .disabled(feedbackSaving || feedbackNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .font(.system(size: 13))
        .padding(14)
        .frame(width: 300)
    }

    /// Save, in the box. Kept: the box closes and the panel says so. Not kept: the box stays open with his words and says why.
    private func keepFeedback() {
        guard !feedbackSaving else { return }
        feedbackSaving = true
        feedbackProblem = nil
        Task {
            defer { feedbackSaving = false }
            do {
                _ = try await job.feedback(feedbackNote, on: edit)
                feedbackNote = ""
                feedback = false
                feedbackKept = true
            } catch {
                feedbackProblem = RoomMaker.words(error)
            }
        }
    }

    // MARK: Settings

    private var tiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8, alignment: .top), GridItem(.flexible(), spacing: 8, alignment: .top)], spacing: 10) {
            ForEach(rooms) { saved in
                RoomTile(saved: saved, thumb: thumbs[saved.id], take: take.map { saved.room.isTall ? RoomCanvas.tallFrame($0, size: saved.room.size) : $0 }, selected: RoomJob.uses(edit, saved), checking: job.checking == saved.id) {
                    Task { await job.pick(saved, on: edit) }
                }
                .disabled(job.busy)
                .howTo("Frame expansion", tip(saved))
                .contextMenu {
                    Button("Rename...") { newName = saved.room.name; renaming = saved }
                    Button("Delete...") { deleting = saved }
                }
            }
        }
    }

    /// What a click on the tile does, and what it costs.
    private func tip(_ saved: Rooms.Saved) -> String {
        let click: String
        if RoomJob.uses(edit, saved) {
            click = "Your take uses this expansion."
        } else {
            switch sends[saved.id] {
            case true?: click = "Makes this expansion again for this take. About 25 cents."
            case false?: click = "Puts this expansion on your take. Free."
            case nil: click = "Puts this expansion on your take, free if it fits. If not, makes it again for this take, about 25 cents."
            }
        }
        return click + " Right-click to rename or delete it."
    }

    /// For each setting, whether a click sends: checked against this take's frame at the playhead.
    private func checkTiles() async {
        var found: [UUID: Bool] = [:]
        for saved in rooms {
            if Task.isCancelled { return }
            found[saved.id] = await job.fitting(saved, on: edit) == nil
        }
        sends = found
    }

    private func rename(_ saved: Rooms.Saved) {
        do {
            edit.roomRenamed(try Rooms.rename(saved.id, to: newName))
            reload()
        } catch {
            job.problem = RoomMaker.words(error)
        }
    }

    /// The setting goes to the Trash. Rooms made again from it stay, so the takes that use them keep them.
    private func delete(_ saved: Rooms.Saved) {
        do {
            try Rooms.trash(saved.id)
            edit.roomGone(saved.id)
            reload()
        } catch {
            job.problem = RoomMaker.words(error)
        }
    }

    // MARK: Loading

    private func refresh() {
        keyThere = KIEKey.there
        reload()
    }

    private func reload() { rooms = Rooms.all().filter { $0.room.from == nil } }

    /// Small pictures of the rooms, read off the main thread. The camera box is filled from the room around it, as the picture does, so a frame from another session never shows.
    private func loadThumbs() async {
        for saved in rooms where thumbs[saved.id] == nil {
            let image = saved.image, f = saved.room.frame
            let made = await Task.detached {
                let room = Self.small(image).map { r in
                    RoomCanvas.emptied(room: r, place: CGRect(x: f.x * Double(r.width), y: f.y * Double(r.height), width: f.width * Double(r.width), height: f.height * Double(r.height)))
                }
                return room
            }.value
            if let made { thumbs[saved.id] = made }
        }
    }

    nonisolated private static func small(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 480, kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// What the tiles' fit check depends on.
private struct TileCheck: Equatable {
    let rooms: [UUID]
    let media: Bool
    let room: UUID?
}

/// A saved room with this take's camera in its camera box. Nothing is drawn over the take's picture.
private struct RoomTile: View {
    let saved: Rooms.Saved
    let thumb: CGImage?
    let take: CGImage?
    let selected: Bool
    let checking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                // A vertical expansion is shown at the same height as the others, in the middle of its tile.
                Color.black.opacity(0.35).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { GeometryReader { geo in picture(saved.room.isTall ? CGSize(width: geo.size.height * 9 / 16, height: geo.size.height) : geo.size, in: geo.size) } }
                    .overlay(alignment: .topTrailing) {
                        if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.black, .white).padding(4) }
                    }
                    .overlay { if checking { ProgressView().controlSize(.small) } }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text(saved.room.name).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(4)
            .background(selected ? Kit.on : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.white.opacity(0.85) : .white.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel("Expansion \(saved.room.name)").accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    /// The room at `size`, centered in the tile (`tile`).
    @ViewBuilder private func picture(_ size: CGSize, in tile: CGSize) -> some View {
        if let thumb {
            ZStack(alignment: .topLeading) {
                Image(decorative: thumb, scale: 1).resizable().frame(width: size.width, height: size.height)
                if let take {
                    let r = RoomJob.cameraRect(saved.room.frame, camera: CGSize(width: take.width, height: take.height), canvas: RoomCanvas.size(tall: saved.room.isTall), in: size)
                    Image(decorative: take, scale: 1).resizable().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                }
            }
            .frame(width: size.width, height: size.height)
            .offset(x: (tile.width - size.width) / 2)
        }
    }
}
