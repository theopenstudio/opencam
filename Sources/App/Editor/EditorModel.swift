import AVFoundation
import Combine
import Agents
import Assist
import AppKit
import Capture
import Document
import Editing
import Interop
import Render
import SwiftUI
import Transcription

/// Its own object, so only the playhead redraws while playing.
@MainActor
final class Playhead: ObservableObject {
    /// Seconds in the recording.
    @Published var time = 0.0
    /// Seconds into a part that was added there.
    @Published var inside = 0.0
    /// In a part that was moved or copied: when it was recorded.
    @Published var moved: Double?
    /// When what is on screen was recorded.
    var recorded: Double { moved ?? time }

    /// One that never moves.
    static let still = Playhead()
}

/// One take, open in the editor.
@MainActor
final class EditorModel: ObservableObject {
    enum Selection: Equatable { case clip(Timeline.Range), voice(Timeline.Range), picture(Timeline.Range), cut(UUID), blur(UUID), note(UUID), layer(String), card(CardSource) }

    lazy var assistantConversation = EditAssistant.shared(for: take.name)
    @Published private(set) var take: TakeItem
    /// The only thing in the app that makes sound. Tests must never be heard.
    let player: AVPlayer = {
        let player = AVPlayer()
        player.isMuted = NSClassFromString("XCTestCase") != nil
        return player
    }()
    let head = Playhead()
    let live = LiveBlur()
    let color = ColorState()
    let grip = EditTimeline.Grip()
    /// A part of the editor being moved.
    let tiling = TileDrag()
    /// Layers being opened, and the real files for the next export. See EditorModel+Layers.
    let laying = Laying()
    let overlaySuggestions = OverlaySuggestions()
    /// How far looking for the person's face is, to place captions by it. nil: not looking.
    @Published var placing: Double?
    /// What the panel beside the words shows.
    @Published var inspector: Inspector? = EditorModel.stays ?? .layers
    @Published var showOverlays = false
    @Published var reviewOverlayRequest = 0
    /// What the person added to the project, newest first, and how many files are being copied in. See EditorModel+Assets.
    @Published var assets: [EditorAsset] = []
    @Published var copying = 0
    /// The person's tags and template for notes. Shared, and it changes by itself.
    let kits: NoteKitStore
    /// The text of the notes for the whole video, while it is typed. Its own object, so typing does not redraw the editor.
    let general = GeneralNotes()
    /// The page for the notes for the whole video is open.
    @Published var showGeneral = false

    /// Only `replaceMedia` and `useRoom` set it, so the room made ready is never lost when the media is opened again.
    @Published private(set) var media: EditMedia? { didSet { layout = Layout() } }
    /// The room being made ready, from `prepareRoomSoon`. nil: nothing is being made ready. See `roomReady`.
    var roomTask: Task<Void, Never>?
    /// Counts `prepareRoomSoon` calls, so only the last one clears `roomTask`.
    var roomRun = 0
    /// The rooms this take has looked for, by id: the saved room, or nil when its folder was gone. Only `setRoom` and `prepareRoom` fill it, so reading `room` never reads the disk.
    @Published var roomsSeen: [UUID: Rooms.Saved?] = [:]
    /// A room being made in the Room panel. Kept while the take is open, so leaving the panel loses nothing. Tests pass one that talks to a pretend KIE.
    let rooming: RoomJob
    @Published private(set) var timeline = Timeline() {
        didSet {
            layout = Layout()
            if oldValue.cuts != timeline.cuts, oldValue.cuts.filter(\.on) != timeline.cuts.filter(\.on) {
                overlaySuggestions.invalidate(kept: timeline.kept(in: length))
            }
            findVersion &+= 1
            // Undo and redo too: the room is made ready again, matched to its frame.
            if oldValue.room != timeline.room, media != nil { prepareRoomSoon() }
        }
    }
    /// Counts changes to what decides what is left to cut, so the lists are worked out once for each.
    var findVersion = 0
    var findCache: (version: Int, found: [ItemKind: [Timeline.Cut]])?
    @Published private(set) var playing = false
    private(set) var tallestPeak: Float = 0
    @Published private(set) var peaks: [Float] = [] {
        didSet {
            tallestPeak = peaks.max() ?? 0
            resettleWords()
            if oldValue.isEmpty { autoFind() }
        }
    }
    @Published private(set) var pictures: [(time: Double, image: CGImage)] = []
    /// The same for the parts that were added, by file, in their own time.
    private var partHeights: [String: Float] = [:]
    @Published private(set) var partPeaks: [String: [Float]] = [:] { didSet { partHeights = [:]; resettleWords() } }
    @Published private(set) var partPictures: [String: [(time: Double, image: CGImage)]] = [:]
    /// A voice is being made: cleaned, or with its sound. The voice that plays now plays until it is ready.
    @Published private(set) var cleaning = false
    /// The voice plays as Clean makes it, without the sound, while a key is held. Never saved. Only `peekSound` sets it,
    /// and it ends by itself when the sound goes away.
    @Published private(set) var soundPeeking = false
    /// The key held for a peek at the voice without its sound, to notice when it is let go where nobody heard.
    var soundPeekKey: UInt16?
    /// The take's voice as measured, for the curves on the Sound tiles. nil until measured, or when there is too little speech.
    @Published var takeTone: [Double]?
    var toneMeasured = false
    /// It was measured on the copy with no noise.
    var toneClear = false
    /// The Sound presets and their curves, as last read. nil: read them again.
    var presetCache: [SoundPreset]?
    /// The preset just deleted, and its file, so Undo in the Sound tab can put it back while the tab is open.
    @Published var deletedPreset: String?
    var deletedBytes: Data?
    /// The deleted preset was the one for new takes, so Undo makes it that again.
    var deletedWasDefault = false
    /// Making Clean's voice ahead, so a peek at the voice without its sound has it ready. Voices made after it wait for it.
    var voicePrep: Task<Void, Never>?
    /// Counts each change to the voice asked for. A voice made for an older one is dropped when it is ready.
    private(set) var voiceGeneration = 0
    private var voiceAsked: VoiceChoice?
    /// Making the voices, off the main thread. Closing the editor stops it before the next file.
    private(set) var voiceWork: Task<EditMedia, Error>?
    /// Stops the voice being made at once, for a newer change or the editor closing.
    private var voiceStop: VoiceSound.Stop?
    /// Stops the noise being taken out. Apart from `voiceStop`: it takes longer, and a change of sound still needs it.
    private(set) var clearStop = VoiceSound.Stop()
    /// Counts the voices started, so one that was stopped for a newer one does nothing when it ends.
    private var voiceTicket = 0
    /// What the voice being made is for.
    private var voiceMaking: VoiceChoice?
    /// The voice that was made last, which the media has unless a part was added since.
    var madeVoice: VoiceChoice?

    // MARK: Hearing a change to the sound at once (EditorModel+LiveSound)

    /// What playback does to the voice as it plays: the preview and the stretches made ahead.
    let liveVoice = LiveVoice()
    /// Each recording read once for the stretches, while the editor is open.
    let takes = VoiceSound.Takes()
    /// The voice the player's item plays, when it is all made with one choice. nil: not known, so nothing is put on top.
    var itemVoice: VoiceChoice?
    /// Where each stretch of the item's voice comes from, and its recordings.
    var voiceMap: [LiveVoice.Segment] = []
    /// The recordings the stretches are made from, numbered once for as long as the editor is open.
    var liveWavs: [URL] = []
    /// The voice made exactly with `stretchSound` for stretches of the take, played in place of the voice file.
    var stretches: [LiveVoice.Stretch] = []
    var stretchSound: Sound?
    var stretchStop: VoiceSound.Stop?
    var stretchTicket = 0
    var stretchWork: Task<Void, Never>?
    /// A change came while a stretch was being made during a drag: the newest is made after it.
    var stretchAgain = false
    /// The whole voice is made, and the player changes to it when it pauses or jumps, so nothing is heard change.
    var swapPending = false
    /// Measuring the take ahead with every preset, so a tile's first click only makes its stretch.
    var soundWarm: Task<Void, Never>?
    var soundWarmStop: VoiceSound.Stop?
    /// Removing voices made with sounds the take no longer has. Tests wait for it.
    private(set) var pruning: Task<Void, Never>?
    /// The guests' files that were asked for, and the ones that play, with the voice each has.
    var guestsAsked: [String: VoiceChoice] = [:], guestsMade: [String: VoiceChoice] = [:]
    var guestTicket = 0
    var guestWork: Task<Void, Never>?
    var guestStop: VoiceSound.Stop?
    /// The guest whose name is being typed.
    @Published var renaming: Guest?
    private(set) var turns: [String: [Turn]]?
    /// Keys and passwords found in the screen's picture. Not part of undo.
    @Published private(set) var keys: KeysFound?
    /// The one picked in Items or on the timeline.
    @Published var pickedKey: UUID?
    /// The screen files of the take, to look at for keys.
    private(set) var screenFiles: [(name: String, url: URL)] = []
    /// The recording each screen file was made beside, by name. Kept so a drawing never reads the disk.
    private(set) var screenOwners: [String: String] = [:]
    /// Tests give it one with a look of their own.
    var keyFinder = KeyFinder.shared { didSet { watchKeys() } }
    private var keyWatch: AnyCancellable?
    @Published var problem: String?
    @Published var selection: Selection? { didSet { selected() } }
    /// Dragging inside the selected card changes what shows in it, not where it is.
    @Published var cropping = false
    /// Where the playhead was when the corners of a desk or a board were opened. nil: they aren't.
    @Published var straightening: Double?
    /// Arrow keys on a card that are still one step. See EditorModel+Cards.
    var nudging: (name: String, by: CGSize, end: Task<Void, Never>)?
    /// What the Items panel shows, and what is selected in it.
    @Published private(set) var kind = ItemKind(rawValue: UserDefaults.standard.string(forKey: "itemKind") ?? "").flatMap { $0 == .parts ? nil : $0 } ?? .repeats {
        didSet { UserDefaults.standard.set(kind.rawValue, forKey: "itemKind") }
    }
    @Published private(set) var picked: Set<ItemID> = []
    /// The tries of the group that is selected or under the mouse in Items, for the timeline to mark.
    @Published var pickedTries: [Timeline.Range] = []
    @Published var hoveredTries: [Timeline.Range] = []
    private var lastPick: ItemID?
    private var picking = false
    @Published private(set) var cutIn: Double?
    /// The blur being drawn.
    @Published private(set) var blurTool: Blur.Shape?
    /// Its corners so far, when they are clicked one by one.
    @Published var blurCorners: [Blur.Point] = []

    enum Words: Equatable { case waiting, ask, working, failed(String), ready([Word]) }
    @Published private(set) var words = Words.waiting { didSet { if case .ready = words, words != oldValue { Task { @MainActor [weak self] in self?.findJoins() } } } }
    /// Words selected in the transcript.
    @Published var wordPick: Range<Int>?
    /// Plays the recording as it was, cuts and all.
    @Published private(set) var original = false
    @Published private(set) var zoom = 1.0
    @Published private(set) var left = 0.0
    /// Cuts take no room on the timeline.
    @Published private(set) var hidesCuts = UserDefaults.standard.bool(forKey: "hideCuts") { didSet { layout = Layout() } }
    /// While an end is dragged, the timeline keeps its scale, so nothing slips away from the mouse.
    private var held: (total: Double, left: Double)?
    /// How much time the timeline shows, zoomed out.
    var span: Double { held?.total ?? axis.total }

    var onSaved: (() -> Void)?
    /// Tells the person something short.
    var onSay: ((String) -> Void)?
    private(set) var told: String?
    /// The note being typed. A new one is only in the timeline once it has words.
    @Published private(set) var typing: Note?
    private(set) var typingNew = false
    /// The note being typed as it was when a drag of its box began.
    private var typingFrom: Note?
    /// The note whose link is being typed, in its own small field. Only one at a time.
    @Published private(set) var linkNote: UUID?
    private var resumes = false
    /// When typing a note ended, so the click that ended it does not also play or pause.
    private(set) var notedAt = Date.distantPast

    @Published private(set) var history = History()
    @Published private(set) var editHistory = EditHistory()
    @Published private(set) var editHistoryProblem: String?
    /// Keep entries around for a retry if the edit or its activity log cannot be written yet.
    private var pendingEditEvents: [EditHistory.Entry] = []
    /// The versions of this take the person saved.
    @Published var versions = FilmVersions() {
        didSet {
            baseline = versions.current.flatMap { try? FilmVersions.edit($0, for: take.movie) }
            if !closed && oldValue.current != versions.current {
                overlaySuggestions.newVersion(movie: take.movie, id: versions.current)
            }
        }
    }
    private var baseline: Edit?
    var versionChanged: Bool {
        guard let baseline else { return false }
        return !FilmVersions.sameEdit(baseline, Edit(timeline: timeline, more: more))
    }
    private var dragStart: Timeline?
    private var onPicture = false
    private var canSave = true
    private var more: [Edit.More] = []
    /// What was recorded on after it.
    var parts: [Edit.More] { more }
    private var firstSeek: Double?
    private(set) var pieces: [Timeline.Piece] = []
    var glidesMade: GlidesMade?
    private var pauseKey: PauseKey?
    private var pausesLeft: [Timeline.Pause] = []
    /// Seconds in the edited video. An added part is one point in the recording, so `head` is not enough.
    private(set) var place = 0.0
    private var seeking = false
    private var nextSeek: Double?
    private var observer: Any?
    private var ended: NSObjectProtocol?
    private var quitting: NSObjectProtocol?
    private var wordList: NSObjectProtocol?
    private var addOns: NSObjectProtocol?
    /// How the take was when the notes for the whole video began to be typed. One undo step for the whole session of typing.
    private var generalBefore: Timeline?
    private var generalSaving: Task<Void, Never>?
    private(set) var closed = false
    /// Where each recording's file has a jump in its frames, from reading it once.
    var frameGaps: [String: [(before: Double, after: Double)]] = [:]
    /// Clean up, which cuts. The finder only looks, and puts what it finds in the lists.
    let cleaner = Cleaner(), finder = Cleaner()
    /// What was looked for in the transcript already.
    @Published private(set) var finds: Edit.Finds? { didSet { findVersion &+= 1 } }
    /// Where the answers come from, and whether it may look now. Tests change it.
    var finderSource = Cleaner.Source()
    /// What the person decided about the finds, kept to teach the AI their taste. Tests give it a file of their own.
    var learning = Learning.live
    var mayFind: () -> Bool = { !AppModel.shared.recording && !AppModel.shared.isTaking }

    init(_ take: TakeItem, kits: NoteKitStore = .shared, rooming: RoomJob? = nil) {
        self.take = take
        self.kits = kits
        self.rooming = rooming ?? RoomJob()
        versions = (try? FilmVersions.load(for: take.movie)) ?? FilmVersions()
        baseline = versions.current.flatMap { try? FilmVersions.edit($0, for: take.movie) }
        do {
            let edit = try Edit.load(for: take.movie)
            timeline = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
            more = edit.more ?? []
            history = edit.history ?? History()
            finds = edit.finds
            turns = edit.turns
            keys = edit.keys
        } catch {
            timeline = Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
            canSave = false
            problem = "The saved edits for this take could not be read, so changes here will not be saved."
        }
        reloadEditHistory()
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.played(to: time.seconds) }
        }
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, note.object as? AVPlayerItem === self.player.currentItem else { return }
                self.playing = false
                if self.swapPending { self.rebuild() }
            }
        }
        quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.overlaySuggestions.flush(); self?.endGeneral() }
        }
        wordList = NotificationCenter.default.addObserver(forName: WordsToGetRight.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.listChanged() }
        }
        addOns = NotificationCenter.default.addObserver(forName: AddOnStore.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.addOnsChanged() }
        }
        color.attach(self)
        watchKeys()
        Task { await load() }
    }

    func close() {
        layoutRequest?.cancel()
        overlaySuggestions.close()
        endNudge()
        endGeneral()
        stopPlacing()
        if let quitting { NotificationCenter.default.removeObserver(quitting) }
        quitting = nil
        if let wordList { NotificationCenter.default.removeObserver(wordList) }
        wordList = nil
        if let addOns { NotificationCenter.default.removeObserver(addOns) }
        addOns = nil
        color.task?.cancel()
        // A room being made stops here: nothing more is asked of KIE for a take that is closed.
        rooming.cancel()
        voiceWork?.cancel()
        voiceStop?.stop()
        guestWork?.cancel()
        guestStop?.stop()
        clearStop.stop()
        stopStretches()
        soundWarmStop?.stop()
        soundWarm?.cancel()
        takes.close()
        voicePrep?.cancel()
        pruneSounds()
        cleaner.stop()
        finder.stop()
        closed = true
        previewing = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        if let ended { NotificationCenter.default.removeObserver(ended) }
        ended = nil
    }

    var length: Double { media?.length ?? 0 }
    /// Reuse geometry across playhead ticks, hover and scrolling. Drop it whenever
    /// the timeline, available media (including fills) or cut visibility changes.
    private struct Layout {
        var axis: Timeline.Axis?
        var sections: [Timeline.Block]?
        var blocks: [Timeline.Range]?
        var editedLength: Double?
        var items: ItemData?
    }
    private var layout = Layout()

    /// What the rows of items are worked out from, asked for all the time while the timeline draws.
    var itemData: ItemData {
        if let items = layout.items { return items }
        let value = makeItemData()
        layout.items = value
        return value
    }
    /// When in the recording the selected item was picked, so its bar stays the picked one while the playhead moves on.
    @Published var pickedAt = 0.0
    var sourceFocus: [SourceFocus] = []
    var layoutRequest: Task<Void, Never>?

    var editedLength: Double {
        if let length = layout.editedLength { return length }
        let value = (media?.pieces(timeline) ?? []).reduce(0) { $0 + $1.length }
        layout.editedLength = value
        return value
    }
    /// What undo would take back.
    var undoName: String? { history.past.last?.name }
    var redoName: String? { history.future.last?.name }
    var canUndo: Bool { undoName != nil }
    var axis: Timeline.Axis {
        if let axis = layout.axis { return axis }
        let value = timeline.axis(in: length, files: Set(media?.fills.keys.map { $0 } ?? []), hide: hidesCuts)
        layout.axis = value
        return value
    }

    /// A stretch of the take that shows more than camera 1.
    struct LayoutPart: Equatable {
        let file: String
        /// Where that file starts in the take, and how long it is.
        let offset: Double, length: Double
        let shown: SceneFile.Shown
        var range: Timeline.Range { .init(start: shown.range.start + offset, end: shown.range.end + offset) }
    }

    /// Made of more than one picture side by side or on each other: for two people, or your face on a screen recording. A take like that is laid out as a whole, with its guests.
    var podcast: Bool { take.podcast || take.ofScreen }

    /// The files in this take with something to lay out, and where they start.
    var laid: [(media: EditMedia, offset: Double, length: Double)] {
        var at = 0.0, out: [(media: EditMedia, offset: Double, length: Double)] = []
        for part in media?.files(in: .init(start: 0, end: length)) ?? [] {
            if let m = part.media, cards(m).count > 1 { out.append((m, at, part.range.length)) }
            at += part.range.length
        }
        return out
    }

    /// The files with something to lay out.
    var laidFiles: [String] { laid.map { $0.media.movie.lastPathComponent } }

    func cards(_ m: EditMedia, _ t: Timeline? = nil) -> [CardSource] {
        let t = t ?? timeline, file = m.movie.lastPathComponent
        let people: [CardSource] = podcast ? (t.guests ?? []).filter { $0.pictures?[file]?.isEmpty == false }.map { .guest($0.id) } : []
        // An ordinary alternate angle stays on the Angle row. A second camera explicitly
        // included in a layout has its own source row, even on a solo recording.
        let hasSecondCard = t.angles?[file]?.isEmpty == false &&
            (podcast || m.layouts(t).changes.contains { $0.scene.arrangement != nil && $0.scene.card(.camera2) != nil })
        return [.me] + people + (hasSecondCard ? [.camera2] : []) + m.screenSources
    }

    private func laid(at t: Double) -> (media: EditMedia, offset: Double, length: Double)? { laid.first { t >= $0.offset && t < $0.offset + $0.length } }

    var hasScreen: Bool { laid.contains { $0.media.hasScreen } }
    /// There is a screen or a second camera, so there is a Layout row.
    var hasLayouts: Bool { !laid.isEmpty }

    var layoutParts: [LayoutPart] {
        laid.flatMap { s in s.media.layouts(timeline).shown(in: s.length).map { .init(file: s.media.movie.lastPathComponent, offset: s.offset, length: s.length, shown: $0) } }
    }

    func layoutPart(at t: Double) -> LayoutPart? { layoutParts.first { $0.range.contains(t) } }

    /// What there is to lay out at `t`.
    func cards(at t: Double) -> [CardSource] { laid(at: t).map { cards($0.media) } ?? [] }

    func dragLayout(_ part: LayoutPart, start: Bool, to t: Double) {
        drag { new in self.relayout(&new, part.file) { $0.move(part.shown, start: start, to: t - part.offset, in: part.length) } }
    }

    /// The ways to lay out `t`: the same list as the row of pictures while recording.
    func layoutChoices(at t: Double) -> [LayoutChoice] {
        layout(at: t).map { isScreenAndMe($0.media) ? LayoutChoices.ofScreen($0.scene, frame) : LayoutChoices.row($0.scene, has: cards($0.media), frame, names: names) } ?? []
    }

    func layoutName(_ scene: SceneLayout) -> String {
        // With several monitors the row says which one, so the switches can be told apart.
        if hasSeveral, scene.way != nil, let main = scene.mainScreen {
            if scene.arrangement == .round { return SceneLayout.name(main, names) }
            if scene.arrangement == .staggered { return "Staggered, \(SceneLayout.name(main, names).lowercased()) big" }
        }
        // A desk or a board says its own name, not that of a view of the Mac.
        let names = names, films = scene.shownCards.contains { names[$0] != nil }
        return (take.ofScreen ? LayoutChoices.ofScreenName(scene) : nil) ?? (films ? nil : scene.viewName) ?? scene.label(tall: frame == .tall, names: names)
    }

    /// A screen recording with your face on it, and nobody else.
    func isScreenAndMe(_ media: EditMedia) -> Bool { take.ofScreen && cards(media) == [.me, .camera2] }

    /// With someone else in the take: the ways that are about one of them, and who shows.
    func moreLayouts(at t: Double) -> [LayoutChoice] {
        guard let s = layout(at: t), !isScreenAndMe(s.media) else { return [] }
        let has = cards(s.media), row = LayoutChoices.row(s.scene, has: has, frame, names: names).map(\.scene.look)
        guard has.contains(where: { $0 != .me && !$0.isScreen }) else { return [] }
        return LayoutChoices.all(s.scene, has: has, frame, names: names).flatMap { $0 }.filter { !row.contains($0.scene.look) }
    }

    /// The layout of the recording at `t`.
    func layout(at t: Double) -> (media: EditMedia, offset: Double, length: Double, scene: SceneLayout)? {
        laid(at: t).map { ($0.media, $0.offset, $0.length, $0.media.layouts(timeline).scene(at: t - $0.offset)) }
    }

    /// The stretch at `t` becomes `scene`. Where there is only camera 1, it shows from `t` until the next stretch, or for 5 seconds. One undo step.
    /// `all`: where only you show, that whole stretch, not 5 seconds of it.
    func lay(_ scene: SceneLayout, at t: Double, faces: [CardSource: CGRect] = [:], all: Bool = false) {
        guard let s = laid(at: t) else { return }
        let part = layoutPart(at: t)
        if part == nil, scene.isJustMe { return }
        let next = layoutParts.map(\.range.start).filter { $0 > t }.min() ?? .infinity
        func placed(_ was: SceneLayout) -> SceneLayout {
            // Its own crop, file and zoom, as they were at that moment.
            var new = was
            // Each moment keeps the shape its faces had, and one that had no layout takes the picked one's.
            let shape = (was.arrangement == nil ? scene.faces : was.faces) ?? .circle
            (new.mode, new.box, new.arrangement, new.cards, new.stack, new.gaps) = (scene.mode, scene.box, scene.arrangement, scene.shaped(shape).cards, scene.stack, scene.gaps)
            new.faces = new.arrangement == nil || shape == .circle ? nil : shape
            new.monitorSplit = scene.monitorSplit
            if new.arrangement == nil { new.screenSide = nil }
            if new.arrangement == nil, new.mode != .background { new.fill = nil }
            for (source, face) in faces { new = new.knowing(face, in: source) }
            return new
        }
        change(podcast ? scene.isJustMe ? "Just Me" : "Layout" : scene.isJustMe ? "Hide Screen" : part == nil ? "Show Screen" : "Screen Layout") { new in
            relayout(&new, s.media.movie.lastPathComponent) { file in
                if let part { file.change(part.shown, placed) } else if all {
                    file.change(in: file.stretch(at: t - s.offset, in: s.length).range, placed)
                } else {
                    file.put(placed(file.scene(at: t - s.offset)), from: t - s.offset, to: min(t + 5, s.offset + s.length, next) - s.offset)
                }
            }
        }
        if hasSecondCamera { Task { await loadPictures() } }
    }

    /// The same, after looking where the faces are, so none is cut off.
    func lay(_ choice: LayoutChoice, at t: Double, all: Bool = false) {
        layoutRequest?.cancel()
        guard choice.scene.arrangement != nil, let media, let s = laid(at: t) else { return lay(choice.scene, at: t, all: all) }
        let file = s.media.movie.lastPathComponent, start = layoutPart(at: t)?.range.start ?? t, before = timeline
        layoutRequest = Task {
            let faces = await media.faces(before, file: file, at: max(0, start - s.offset) + 0.1)
            guard !Task.isCancelled, !closed, timeline == before else { return }
            lay(choice.scene, at: t, faces: faces, all: all)
        }
    }

    /// Whether the screen covers its place there, edges cut off. nil: it floats, or doesn't show.
    func fills(at t: Double) -> Bool? { layout(at: t).flatMap { LayoutChoices.canFill($0.scene) ? $0.scene.fill == true : nil } }
    func toggleFill(at t: Double) {
        guard let on = fills(at: t), let part = layoutPart(at: t) else { return }
        change("Fill") { relayout(&$0, part.file) { $0.change(part.shown) { var new = $0; new.fill = on ? nil : true; return new } } }
    }

    /// Whether there is space between the tiles there. nil: that layout has no such choice.
    func gaps(at t: Double) -> Bool? { layout(at: t).flatMap { $0.scene.canGap ? $0.scene.gaps == true : nil } }
    func toggleGaps(at t: Double) {
        guard let on = gaps(at: t), let part = layoutPart(at: t) else { return }
        change("Margins") { relayout(&$0, part.file) { $0.change(part.shown) { var new = $0; new.gaps = !on; return new } } }
    }

    /// The shape of the faces there. nil: none floats over a screen.
    func faces(at t: Double) -> FaceShape? { layout(at: t).flatMap { $0.scene.floatsFaces ? $0.scene.faces ?? .circle : nil } }
    func setFaces(_ new: FaceShape, at t: Double) {
        guard faces(at: t) != nil, let part = layoutPart(at: t) else { return }
        change("Faces") { relayout(&$0, part.file) { $0.change(part.shown) { $0.shaped(new) } } }
    }

    /// The Studio's backgrounds, newest first.
    var studioBackgrounds: () -> [(name: String, url: URL)] = { [] }

    /// Whether the layout there can have a picture behind its tiles: a podcast take's, where something behind them shows, or would with Margins. One that has a picture always can, to take it away.
    func canBack(at t: Double) -> Bool {
        guard let s = layout(at: t), !s.scene.isJustMe else { return false }
        if s.scene.behind != nil { return true }
        let has = cards(s.media), camera = CGSize(width: 16, height: 9), source = s.scene.source ?? 0
        let screen = (s.media.screens.indices.contains(source) ? s.media.screens[source]?.size : nil) ?? camera
        return podcast && (s.scene.canGap || s.scene.showsBehind(in: frameSize) { !has.contains($0) ? nil : $0.isScreen ? screen : camera })
    }
    /// The file of the picture behind the tiles there. nil: the plain color.
    func background(at t: Double) -> String? { layout(at: t)?.scene.behind }

    /// `url`: any picture. It's copied into the project. nil: the plain color. One undo step.
    func setBackground(_ url: URL?, at t: Double) {
        guard let part = layoutPart(at: t) else { return }
        do {
            let file = try url.map { try ProjectAssets.add($0, for: take.movie).file }
            change("Background") {
                relayout(&$0, part.file) {
                    $0.change(part.shown) {
                        var new = $0
                        new.behind = file
                        if file != nil, new.canGap { new.gaps = true }
                        return new
                    }
                }
            }
        } catch { onSay?("Could not use \(url?.lastPathComponent ?? "it"): \(error.localizedDescription)") }
    }

    private var isTall: Bool { frameSize.height > frameSize.width }
    func canSwap(at t: Double) -> Bool { layout(at: t)?.scene.screenPlace(tall: isTall) != nil }
    func swapSides(at t: Double) {
        guard let part = layoutPart(at: t), let new = layout(at: t)?.scene.swapped(tall: isTall) else { return }
        change("Swap Sides") { relayout(&$0, part.file) { $0.change(part.shown) { var one = $0.unplaced; one.screenSide = new.screenSide; return one } } }
    }

    /// Without camera 2, its card goes from every layout.
    func layOutWithoutSecondCamera(_ t: inout Timeline) {
        for s in laid where s.media.layouts(t).changes.contains(where: { $0.scene.arrangement != nil && $0.scene.shows(.camera2) }) {
            let has = cards(s.media)
            relayout(&t, s.media.movie.lastPathComponent) { file in
                for i in file.changes.indices where file.changes[i].scene.arrangement != nil { file.changes[i].scene = file.changes[i].scene.hiding(.camera2, has: has, file.frame) }
            }
        }
    }

    func relayout(_ t: inout Timeline, _ name: String, _ body: (inout SceneFile) -> Void) {
        guard let s = laid.first(where: { $0.media.movie.lastPathComponent == name }) else { return }
        var file = s.media.layouts(t)
        let was = file
        body(&file)
        t.scenes = (t.scenes ?? [:]).merging([name: file.changes]) { $1 }
        t.tieMasks(name, to: was, from: s.offset, to: s.offset + s.length)
    }

    func tallestPeak(of fill: Timeline.Fill) -> Float {
        if fill.isHere { return tallestPeak }
        if let height = partHeights[fill.file] { return height }
        let height = partPeaks[fill.file]?.max() ?? 0
        partHeights[fill.file] = height
        return height
    }

    func peaks(of fill: Timeline.Fill) -> [Float]? { fill.isHere ? peaks : partPeaks[fill.file] }
    func pictures(of fill: Timeline.Fill) -> [(time: Double, image: CGImage)]? { fill.isHere ? pictures : partPictures[fill.file] }

    /// What to draw as one block: each kept part and each cut, also divided where something was added.
    var blocks: [Timeline.Range] {
        if let blocks = layout.blocks { return blocks }
        let axis = axis, points = Set(axis.inserts.map(\.at)).sorted()
        let cuts = timeline.cuts.filter { $0.on && $0.gone != true && $0.end > $0.start && !hidesCuts && $0.fill == nil }.map { Timeline.Range(start: $0.start, end: $0.end) }
        let blocks = timeline.clips(in: length, axis) + Timeline.merged(cuts, in: length).flatMap { r -> [Timeline.Range] in
            let at = [r.start] + points.filter { $0 > r.start && $0 < r.end } + [r.end]
            return zip(at, at.dropFirst()).map { .init(start: $0, end: $1) }
        }
        layout.blocks = blocks
        return blocks
    }

    var canClean: Bool { take.wav != nil }

    // MARK: Loading

    private func load() async {
        do {
            var media = try await EditMedia.open(movie: take.movie, wav: take.wav)
            // As recorded first, so it opens at once. `switchVoice` then makes the voice the edit asks for.
            media.fills = await openFills(voice: .init(clean: false, sound: nil))
            media.more = try await Self.openMore(more, near: take.movie, voice: .init(clean: false, sound: nil))
            var missing = Set(timeline.files).subtracting(media.fills.keys)
            for (part, open) in zip(more, media.more) where open.media == nil { missing.insert(part.file) }
            if !missing.isEmpty { problem = "A part of this take can't be found, so it won't play: \(Set(missing.map { file in timeline.cuts.first { $0.fill?.file == file && $0.fill?.isFootage == true }?.why ?? file }).sorted().joined(separator: ", "))" }
            await media.openLayers(timeline)
            // Theirs as recorded first too. `syncGuests` then makes the voice they should have.
            let theirs = Self.guestVoices(timeline).mapValues { _ in VoiceChoice(clean: false, sound: nil) }
            if !theirs.isEmpty { media.guests = try await Self.openGuests(theirs, near: take.movie) }
            let lost = Set(theirs.keys).subtracting(media.guests.keys)
            if !lost.isEmpty { problem = "Your guest's file can't be found, so it won't play: \(lost.sorted().joined(separator: ", "))" }
            guard !closed else { return }
            guestWork?.cancel()
            guestTicket &+= 1
            guestsAsked = theirs
            guestsMade = theirs
            media.said = take.wav.flatMap(Transcript.saved) ?? []
            replaceMedia(media)
            if canSave { overlaySuggestions.open(movie: take.movie, version: versions.current, kept: timeline.kept(in: length), defaults: kits.defaults) }
            rebuild()
            syncGuests()
            if turns == nil, !guests.isEmpty { hearTurns() }
            if timeline.room != nil { prepareRoomSoon() }
            if let t = firstSeek { seek(t) }
            warmSound()
            if clearMissing { tell("This take asks for Clear voice, which isn't added, so it plays with plain Remove noise. Add it in the Sound tab.") }
            await hearPeaks(media)
            await loadWords()
            await loadPictures()
            await loadPartPictures()
        } catch {
            problem = "Could not open this take: \(error.localizedDescription)"
        }
    }

    func hearPeaks(_ opened: EditMedia? = nil) async {
        guard let media = opened ?? media else { return }
        let t = timeline, some = t.guests?.isEmpty == false
        if media.hasVoice || some, let found = try? await BlockingRead.run({ _ in try Self.peaks(media, t) }) { peaks = found }
        for (file, part) in media.fills where (part.hasVoice || some) && !closed {
            if let found = try? await BlockingRead.run({ _ in try Self.peaks(of: part, media, t) }) { partPeaks[file] = found }
        }
    }

    /// A take as it would be exported, without opening it on screen. `room: false` leaves the room out, for a check that only needs the timing: making a room ready reads its 4K pictures.
    nonisolated static func opened(_ take: TakeItem, room withRoom: Bool = true) async throws -> (EditMedia, Timeline) {
        let edit = try Edit.load(for: take.movie), t = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
        let choice = t.voiceChoice(for: wavs(of: take.movie, wav: take.wav, files: t.files + (edit.more ?? []).map(\.file)))
        var voice: URL?
        if let wav = take.wav { voice = try await cleaned(wav, voice: choice, main: wav) }
        var media = try await EditMedia.open(movie: take.movie, wav: take.wav, voice: voice)
        media.said = take.wav.flatMap(Transcript.saved) ?? []
        media.fills = try await openFills(Set(t.files), near: take.movie, voice: choice, original: true)
        media.more = try await openMore(edit.more ?? [], near: take.movie, voice: choice)
        media.guests = try await openGuests(guestVoices(t), near: take.movie)
        if withRoom { await media.openLayers(t, original: true) }
        if withRoom, let ref = t.room, let saved = Rooms.find(ref.id) { media.room = await roomLook(saved, media, t) }
        return (media, t)
    }

    /// The same, only to look at: with light copies if that is what is here, and the voice as recorded.
    nonisolated static func laidOut(_ movie: URL, snapshot: Edit? = nil) async throws -> (EditMedia, Timeline) {
        let take = await TakeLibrary.item(movie), edit = try snapshot ?? Edit.load(for: movie), t = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
        var media = try await EditMedia.open(movie: movie, wav: take.wav)
        media.said = take.wav.flatMap(Transcript.saved) ?? []
        let plain = VoiceChoice(clean: false, sound: nil)
        media.fills = try await openFills(Set(t.files), near: movie, voice: plain)
        media.more = try await openMore(edit.more ?? [], near: movie, voice: plain)
        await media.openLayers(t)
        if let ref = t.room, let saved = Rooms.find(ref.id) { media.room = await roomLook(saved, media, t) }
        return (media, t)
    }

    /// Opens every take recorded over this one. What can't be opened is left out.
    nonisolated static func openFills(_ files: Set<String>, near movie: URL, voice choice: VoiceChoice, original: Bool = false, stop: VoiceSound.Stop? = nil, clearing: VoiceSound.Stop? = nil) async throws -> [String: EditMedia] {
        var out: [String: EditMedia] = [:]
        for file in files.sorted() {
            if Timeline.Fill.isFootage(file) {
                if let media = try? await EditMedia.openFootage(file, near: movie, original: original) { out[file] = media }
                continue
            }
            guard let url = EditMedia.find(file, near: movie) else { continue }
            let wav = EditMedia.wav(of: url)
            var voice: URL?
            if let wav { voice = try await cleaned(wav, voice: choice, main: EditMedia.wav(of: movie), stop: stop, clearing: clearing) }
            if let media = try? await EditMedia.open(movie: url, wav: wav, voice: voice) { out[file] = media }
        }
        return out
    }

    nonisolated static func openMore(_ more: [Edit.More], near movie: URL, voice: VoiceChoice, stop: VoiceSound.Stop? = nil, clearing: VoiceSound.Stop? = nil) async throws -> [(length: Double, media: EditMedia?)] {
        let open = try await openFills(Set(more.map(\.file)), near: movie, voice: voice, stop: stop, clearing: clearing)
        return more.map { ($0.length, open[$0.file]) }
    }

    private func openFills(voice: VoiceChoice) async -> [String: EditMedia] {
        // Undo can bring back any of them.
        let states = [timeline] + (history.past + history.future).compactMap(\.state.timeline)
        let used = states.flatMap(\.files)
        return (try? await Self.openFills(Set(used), near: take.movie, voice: voice)) ?? [:]
    }

    /// The voice `choice` asks for, made the first time it is asked for. nil: the recording as it is.
    /// `main` is the take's own recording: every part gets its tone, so an insert sounds like the take around it.
    /// A part gets its own tone only when `main` has too little speech to tell. Stops before it starts on a file once its task is cancelled,
    /// and `stop` stops it in the middle of one, leaving nothing behind.
    nonisolated static func cleaned(_ wav: URL, voice choice: VoiceChoice, main: URL?, stop: VoiceSound.Stop? = nil, clearing: VoiceSound.Stop? = nil) async throws -> URL? {
        let bytes = Int64((try? wav.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let target = voiceURL(for: wav, bytes: bytes, choice, main: main)
        guard target != wav else { return nil }
        if !FileManager.default.fileExists(atPath: target.path) {
            try Task.checkCancellation()
            try stop?.check()
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let source = try source(for: wav, clear: choice.clear, stop: stop, clearing: clearing)
            try Task.checkCancellation()
            try stop?.check()
            if let sound = choice.sound {
                let main = try main.map { try self.source(for: $0, clear: choice.clear, stop: stop, clearing: clearing) }
                // The sound starts from the recording, or its copy with no noise: it runs Clean's rumble cut and room gate itself, and its compressor takes the place of Clean's.
                try VoiceSound.render(source, to: target, sound: sound, tone: await soundTone(for: source, main: main), stop: stop ?? VoiceSound.Stop())
            } else {
                try VoiceCleaner.clean(source, to: target)
            }
        }
        return target
    }

    func loadPictures() async {
        guard !closed, media?.hasPicture == true else { return }
        // The ones from before stay until these are there.
        var found: [(time: Double, image: CGImage)] = []
        let replaces = !pictures.isEmpty
        defer { if replaces, !closed { pictures = found } }
        var makers: [URL: AVAssetImageGenerator] = [:]
        let count = 36
        let slack = CMTime(seconds: length / Double(count), preferredTimescale: 600)
        let step = length / Double(count)
        for i in 0..<count where !closed {
            let t = (Double(i) + 0.5) * step
            guard let media, let place = media.files(in: .init(start: t, end: t + 0.01)).first, let from = place.media,
                  let shot = media.shots(timeline, of: from, in: place.range).first else { continue }
            let url = shot.media.movie
            let maker = makers[url] ?? AVAssetImageGenerator(asset: AVURLAsset(url: url))
            makers[url] = maker
            maker.appliesPreferredTrackTransform = true
            maker.maximumSize = CGSize(width: 200, height: 200)
            maker.requestedTimeToleranceBefore = slack
            maker.requestedTimeToleranceAfter = slack
            let at = shot.range.start + shot.shift
            if let read = try? await maker.image(at: EditMedia.time(at)), let image = media.covered(read.image, file: url, at: [at, read.actualTime.seconds]) {
                found.append((Double(i) * step, image))
                if !replaces { pictures = found }
            }
        }
    }

    private func loadPartPictures() async {
        for (file, part) in media?.fills ?? [:] where part.hasPicture && partPictures[file] == nil {
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: part.movie))
            maker.appliesPreferredTrackTransform = true
            maker.maximumSize = CGSize(width: 200, height: 200)
            let step = part.length / 8
            maker.requestedTimeToleranceBefore = EditMedia.time(step)
            maker.requestedTimeToleranceAfter = EditMedia.time(step)
            var found: [(time: Double, image: CGImage)] = []
            for i in 0..<8 where !closed {
                let t = (Double(i) + 0.5) * step
                if let image = try? await maker.image(at: EditMedia.time(t)).image { found.append((t, image)) }
            }
            if closed { return }
            partPictures[file] = found
        }
    }

    /// The voice to play: what the edit asks for, as it was before a drag until the drag ends, and without the sound while peeking.
    /// With Voice off the take keeps its sound in the voice file (so a voice-only export sounds like the take), but none can be picked.
    var wantedVoice: VoiceChoice {
        if peeking { return .init(clean: true, sound: nil, clear: voiceChoice.clear) }
        return choice(dragStart ?? timeline)
    }

    /// A peek counts only while the edit has a sound to hear without.
    private var peeking: Bool { soundPeeking && timeline.voiceOn && timeline.voiceChoice.sound != nil }

    /// Plays the voice without the sound while `on`, to hear the difference. Never saved, and nothing to export meanwhile.
    func peekSound(_ on: Bool) {
        guard soundPeeking != on, !on || (canSound && timeline.voiceChoice.sound != nil) else { return }
        soundPeeking = on
        updateLive()
        switchVoice()
    }

    /// Loads the voice the edit asks for: plain, cleaned, or with its sound, for every recording in the take.
    /// One is made at a time. A change while one is made stops it at once and the newest is made instead.
    func switchVoice() {
        guard let wav = take.wav, let media, !closed else { return }
        let choice = wantedVoice
        if choice != voiceAsked {
            voiceAsked = choice
            voiceGeneration &+= 1
        }
        if !choice.clear, voiceMaking?.clear == true {
            clearStop.stop()
            clearStop = VoiceSound.Stop()
        }
        let wanted = Self.voiceFiles(media, choice)
        if Self.same(media.voiceFiles, wanted) {
            // Back to the voice that plays: the one being made is not needed.
            if cleaning { stopVoice() }
            return
        }
        if cleaning, voiceMaking == choice { return }
        stopVoice()
        cleaning = true
        voiceMaking = choice
        voiceTicket &+= 1
        let stop = VoiceSound.Stop()
        voiceStop = stop
        let ticket = voiceTicket, generation = voiceGeneration, movie = take.movie, files = Set(media.fills.keys), more = more, prep = voicePrep, clearing = clearStop
        let work = Task.detached(priority: .userInitiated) {
            // Never two at once on the same file: Clean's voice made ahead is finished first, then found here.
            await prep?.value
            var new = try await EditMedia.open(movie: movie, wav: wav, voice: try await Self.cleaned(wav, voice: choice, main: wav, stop: stop, clearing: clearing))
            new.fills = try await Self.openFills(files, near: movie, voice: choice, stop: stop, clearing: clearing)
            new.more = try await Self.openMore(more, near: movie, voice: choice, stop: stop, clearing: clearing)
            guard Self.same(new.voiceFiles, Self.voiceFiles(new, choice)) else { throw CocoaError(.fileReadUnknown) }
            return new
        }
        voiceWork = work
        Task {
            do {
                let new = try await work.value
                guard ticket == voiceTicket else { return }  // stopped for a newer one
                cleaning = false
                voiceWork = nil
                voiceMaking = nil
                guard !closed else { return }
                // Asked for before the last change, or the parts changed while it was made: the newest is made instead.
                guard generation == voiceGeneration, Set(self.media.map { Array($0.fills.keys) } ?? []) == files, self.more == more else { return switchVoice() }
                replaceMedia(new)
                madeVoice = choice
                voiceMade()
                if choice.sound != nil { pruneSounds(keeping: choice) }
            } catch {
                guard ticket == voiceTicket else { return }
                cleaning = false
                voiceWork = nil
                voiceMaking = nil
                guard !closed, !(error is CancellationError) else { return }
                guard generation == voiceGeneration else { return switchVoice() }
                if error is VoiceClear.Failure, choice.clear, !VoiceClear.isHere { return switchVoice() }  // removed meanwhile: the take still asks for it
                if error is VoiceClear.Failure {
                    problem = "Could not make Clear voice, so it is off for this take: \(error.localizedDescription)"
                    timeline.clearVoice = nil
                } else if choice.sound != nil, !soundPeeking {
                    problem = "Could not make the voice's sound: \(error.localizedDescription)"
                    timeline.sound = nil
                } else {
                    problem = "Could not clean the voice: \(error.localizedDescription)"
                    timeline.clean = false
                    timeline.sound = nil
                    timeline.clearVoice = nil
                    soundPeeking = false
                }
                save()
                if choice.clean || choice.sound != nil { switchVoice() }
            }
        }
    }

    /// Stops the voice being made, at once.
    private func stopVoice() {
        guard cleaning else { return }
        voiceStop?.stop()
        voiceWork?.cancel()
        voiceTicket &+= 1
        voiceWork = nil
        voiceMaking = nil
        cleaning = false
    }

    /// The whole voice is made. While it plays with stretches of the same sound, the player keeps playing and changes
    /// to it when it pauses or jumps; otherwise it changes now.
    private func voiceMade() {
        if Self.swapsLater(playing: playing, original: original, made: madeVoice, item: itemVoice) {
            swapPending = true
            updateLive()
            if let sound = askedSound, stretchSound != sound { makeStretches(from: here) } else { aheadIfNeeded() }
        } else {
            rebuild()
        }
    }

    /// Whether the player keeps the voice it plays when the whole voice is made, and changes to it at the next pause or jump.
    /// While it plays a voice with a sound: the stretches and the preview already play it, and a change now would be heard as a skip.
    /// A voice with no sound (None, Clean) changes at once, since nothing else plays it.
    /// So does one that goes to or from Clear voice: nothing plays that ahead.
    nonisolated static func swapsLater(playing: Bool, original: Bool, made: VoiceChoice?, item: VoiceChoice? = nil) -> Bool {
        playing && !original && made?.sound != nil && (item == nil || item?.clear == made?.clear)
    }

    /// For tests: playing as far as the editor can tell, with nothing sent to the speakers.
    func pretendPlaying(_ on: Bool) { playing = on }

    /// For tests: whether a voice is being made for `choice`.
    var makingVoice: VoiceChoice? { voiceMaking }

    /// Removes the voices made with sounds this take no longer has, so the caches don't grow with every slider.
    /// Kept: `current`, the edit's sound and the saved one. Only those cache files, never a recording.
    func pruneSounds(keeping current: VoiceChoice? = nil) {
        guard let media else { return }
        // The voice the player is still playing too, until it changes to the newest at a pause or a jump.
        let keep = [current, timeline.askedVoice, dragStart?.askedVoice, itemVoice].compactMap { $0 }, movie = take.movie, before = pruning
        pruning = Task.detached(priority: .utility) {
            await before?.value
            let saved = (try? Edit.load(for: movie))?.timeline?.askedVoice
            Self.prune(media, keeping: keep + [saved].compactMap { $0 })
        }
    }

    /// Ready to export: the voice in use is the one the edit asks for.
    var ready: Bool { notReady == nil }
    /// Why it isn't, in words for the person.
    var notReady: String? {
        if media == nil { return "This take is still opening. Try again in a moment." }
        if cleaning { return "The voice is still being cleaned up. Try again when that's done." }
        if !guestsReady { return "Your guest's voice is still being made. Try again when that's done." }
        return peeking ? "You're listening without your sound changes. Let go of that first, then try again." : nil
    }

    // MARK: Playing

    func rebuild() {
        guard let media, !closed else { return }
        let swapped = swapPending
        swapPending = false
        let t = head.time, spot = spot
        pieces = original ? [.init(.init(start: 0, end: media.length))] : media.pieces(timeline)
        do {
            let built = original
                ? try media.build(Timeline(), pieces: pieces, picture: true, voice: true)
                : try media.build(color.peeking ? timeline.withoutColor : timeline, pieces: pieces, picture: timeline.pictureOn, voice: timeline.voiceOn, live: liveVoice)
            itemBuilt(built, media)
            // The voice it played until now is not needed any more.
            if swapped { pruneSounds() }
            if built.asset.tracks.isEmpty || pieces.isEmpty {
                player.replaceCurrentItem(with: nil)
                playing = false
            } else {
                let item = AVPlayerItem(asset: built.asset)
                item.audioMix = built.mix
                item.videoComposition = built.video
                player.replaceCurrentItem(with: item)
            }
        } catch {
            problem = "Could not play this take: \(error.localizedDescription)"
        }
        seeking = false
        nextSeek = nil
        if let spot, let at = start(of: spot.id) { go(to: at.output + min(spot.seconds, at.length)) } else { seek(t) }
        if playing { player.play() }
        switchVoice()
        if live.image != nil { hideLive() }
    }

    /// Only color changed: the same item gets a new video composition, so playing goes on without a jump.
    func applyColor() {
        guard let media, !closed, !original, let item = player.currentItem else { return }
        color.applied += 1
        var t = color.shown ?? timeline
        if color.peeking { t.clearColor() }
        guard let built = try? media.build(t, pieces: pieces, picture: timeline.pictureOn, voice: timeline.voiceOn),
              built.asset.tracks.map(\.trackID) == item.asset.tracks.map(\.trackID), built.asset.duration == item.asset.duration else { return rebuild() }
        item.videoComposition = built.video
    }

    private func played(to output: Double) {
        guard playing, !seeking, output.isFinite else { return }
        place = output
        aheadIfNeeded()
        showPlace()
        follow()
        if let stopAt, output >= stopAt { pause() }
    }

    private func showPlace() {
        let (t, inside) = spot(at: place)
        head.time = t
        if inside != head.inside { head.inside = inside }
        let recorded = Timeline.recorded(place, pieces), moved = abs(recorded - t) > 0.0001 ? recorded : nil
        if moved != head.moved { head.moved = moved }
    }

    /// Where that is in the recording. In a part that was put in: where it starts, and how far past that.
    private func spot(at place: Double) -> (time: Double, inside: Double) {
        var left = place
        for p in pieces {
            if left < p.length {
                if p.fill != nil { return (p.span.start, place - Timeline.output(p.span.start, pieces)) }
                break
            }
            left -= p.length
        }
        return (Timeline.source(place, pieces), 0)
    }

    /// Where that is on the timeline.
    private func view(at place: Double) -> Double {
        if place >= pieces.reduce(0, { $0 + $1.length }) { return axis.total }
        let s = spot(at: place)
        return axis.view(s.time) + s.inside
    }

    // MARK: Recording into it

    /// A part that is being recorded, on the timeline.
    struct Growing: Equatable {
        let kind: AppModel.Over.Kind
        /// Where it starts: on the timeline, and in the cut video.
        let start: Double, place: Double
        /// How much of the timeline shows, and from where at first.
        let shown: Double, first: Double
        func left(_ seconds: Double) -> Double { max(first, start + seconds - shown * 0.7) }
    }
    @Published private(set) var growing: Growing?

    /// What is after the new part, once it is this long.
    func rest(after seconds: Double, _ g: Growing) -> Double {
        switch g.kind {
        case .insert: return g.start
        case .more: return axis.total
        case .from: return view(at: g.place + seconds)
        }
    }

    /// Where the playhead is, in the cut video.
    var here: Double { place }
    var shownHere: Double { view(at: place) }

    func grow(_ kind: AppModel.Over.Kind) {
        if original { toggleOriginal() }
        clearSelection()
        let start = kind == .more ? axis.total : view(at: place), now = span / zoom, shown = min(max(now, 10), 40)
        // As it is now, if the new part is in sight.
        let same = shown == now && start >= left && start <= left + now * 0.7
        growing = .init(kind: kind, start: start, place: place, shown: shown, first: same ? left : max(0, start - shown / 2))
    }

    func stopGrowing() { growing = nil }

    /// The new part is in the saved edit. Shows it, at the same place on screen.
    func landed(_ file: String, after seconds: Double, shown: () -> Void) async {
        do {
            let edit = try Edit.load(for: take.movie)
            var new = media
            // Cleaned at once if Clean is on. Its sound, if any, is made after it shows, like a change of sound.
            let voice = VoiceChoice(clean: timeline.clean, sound: nil)
            let added = try await Self.openFills([file], near: take.movie, voice: voice)
            if edit.more ?? [] != more {
                new?.more = try await Self.openMore(edit.more ?? [], near: take.movie, voice: voice)
            } else {
                new?.fills.merge(added) { $1 }
            }
            guard !closed else { return }
            if let new { replaceMedia(new) }
            timeline = edit.timeline ?? timeline
            more = edit.more ?? []
            history = edit.history ?? history
            reloadEditHistory()
            syncGuests()
            hearTurns()
        } catch {
            growing = nil
            problem = "Could not show the new part: \(error.localizedDescription) Open the take again."
            return
        }
        if let g = growing {
            zoom = min(max(1, span / g.shown), mostZoom)
            scroll(to: g.left(seconds))
        }
        rebuild()
        if let cut = timeline.cuts.first(where: { $0.fill?.file == file }) { show(part: cut.id) } else if let g = growing { scrub(to: g.start) }
        growing = nil
        shown()
        if let media, media.hasVoice {
            let t = timeline
            if let found = try? await BlockingRead.run({ _ in try Self.peaks(media, t) }) { peaks = found }
            if let part = media.fills[file], part.hasVoice, let found = try? await BlockingRead.run({ _ in try Self.peaks(of: part, media, t) }) { partPeaks[file] = found }
        }
        await loadPartPictures()
        if more.contains(where: { $0.file == file }) { await loadPictures() }
        await loadWords()
    }

    /// Puts footage in between two parts, or at an end, and shows it there. nil `before`: at the end. What can't be opened is said, and nothing changes.
    func insert(_ all: [(name: String, file: String, from: Double, seconds: Double?)], before target: Timeline.Section?) async {
        var added: [String: EditMedia] = [:], fills: [(name: String, fill: Timeline.Fill)] = []
        do {
            for one in all {
                let part: EditMedia
                if let there = added[one.file] ?? media?.fills[one.file] { part = there } else { part = try await EditMedia.openFootage(one.file, near: take.movie, original: false) }
                added[one.file] = part
                let from = min(max(one.from, 0), max(0, part.length - 1)), end = min(part.length, from + (one.seconds ?? part.length))
                fills.append((one.name, .init(file: one.file, parts: [.init(start: from, end: end)])))
            }
        } catch {
            return onSay?("It can't go in. \((error as? LayerProblem)?.why ?? error.localizedDescription)") ?? ()
        }
        guard takesDrops, media != nil, let first = fills.first else { return }
        if playing { pause() }
        media?.fills.merge(added) { $1 }
        let panel = inspector
        var new: [UUID] = []
        change(fills.count > 1 ? "Insert \(fills.count) Clips" : "Insert Clip") { new = $0.insert(fills, before: target, in: length) }
        if let id = new.first { show(part: id) }
        // The panel stays for the next one.
        if panel == .footage || panel == .chat { inspector = panel }
        onSay?(fills.count > 1 ? "\(fills.count) clips went in, one after the other. What follows plays later" : "\(first.name) went in. What follows plays later")
        for (file, part) in added where part.hasVoice && partPeaks[file] == nil {
            if let found = try? await BlockingRead.run({ _ in try EditMedia.peaks(of: part.voiceURL) }) { partPeaks[file] = found }
        }
        await loadPartPictures()
    }

    /// Something that isn't this recording plays where the playhead is.
    var inOtherPart: Bool { spot.flatMap { s in timeline.cuts.first { $0.id == s.id }?.fill }.map { !$0.isHere } ?? false }

    /// The part that was put in where the playhead is, and how far into it.
    var spot: (id: UUID, seconds: Double)? {
        var left = place
        for p in pieces {
            if left < p.length { return p.cut.map { ($0, left) } }
            left -= p.length
        }
        return nil
    }

    private func start(of id: UUID) -> (output: Double, length: Double)? {
        var at = 0.0
        for p in pieces {
            if p.cut == id { return (at, p.length) }
            at += p.length
        }
        return nil
    }

    /// Where Insert adds something, if that is inside a part that was put in.
    var insertSpot: (id: UUID, seconds: Double)? { spot }

    /// When what is there on the timeline was recorded.
    func recorded(at v: Double) -> Double {
        let axis = axis
        guard let part = axis.inside(v)?.part, let fill = timeline.cuts.first(where: { $0.id == part.id })?.fill, fill.isHere else { return axis.time(v) }
        return fill.time(v - part.view)
    }

    /// Where a stretch of the recording is on the timeline. More than one place if it was copied.
    func views(_ r: Timeline.Range, _ axis: Timeline.Axis) -> [Timeline.Range] {
        var out: [Timeline.Range] = []
        let main = Timeline.Range(start: axis.view(r.start), end: axis.view(r.end))
        if main.length > 0 { out.append(main) }
        for part in axis.inserts {
            guard let fill = timeline.cuts.first(where: { $0.id == part.id })?.fill, fill.isHere else { continue }
            var at = part.view
            for p in fill.parts {
                let a = max(p.start, r.start), b = min(p.end, r.end)
                if b > a { out.append(.init(start: at + a - p.start, end: at + b - p.start)) }
                at += p.length
            }
        }
        return out
    }

    /// Like `seek`, in the timeline's time. An added part can be moved around in.
    func scrub(to v: Double) {
        if !original, let at = axis.inside(v) { go(to: Timeline.output(at.part.at, pieces) + at.seconds) } else { seek(axis.time(v)) }
    }

    func togglePlay() {
        guard player.currentItem != nil else { return }
        live.hide()
        stopAt = nil
        if playing {
            player.pause()
            playing = false
            if swapPending { rebuild() }
        } else {
            let total = pieces.reduce(0) { $0 + $1.length }
            if place >= total - 0.05 { seek(0) }
            player.play()
            playing = true
        }
        endPreview()
    }

    func pause() { if playing { togglePlay() } else { endPreview() } }

    /// A stretch is playing from the uncut recording, and Show original is only on for as long as that takes.
    private var previewing: Double?

    /// Plays this stretch of the original recording, even if it is cut out of the video, then stops and puts the video back as it was. The edit is not touched.
    func playOriginal(_ r: Timeline.Range) {
        pause()
        guard media != nil, r.end > r.start else { return }
        let back = head.time, wasOriginal = original
        if !wasOriginal { toggleOriginal() }
        guard player.currentItem != nil else { if !wasOriginal { toggleOriginal() }; return }
        go(to: r.start)
        stopAt = r.end
        previewing = wasOriginal ? nil : back
        player.play()
        playing = true
    }

    /// Ends a play of the original: the video is the edited one again, at the place it was.
    private func endPreview() {
        guard let back = previewing else { return }
        previewing = nil
        if original { toggleOriginal() }
        seek(back)
    }
    /// Where in the cut video to stop by itself.
    private var stopAt: Double?

    func seek(_ t: Double) {
        go(to: Timeline.output(min(max(t, 0), length), pieces, atEnd: true))
    }

    /// A moment of the recording, now or once it has loaded.
    func seek(source t: Double) { if player.currentItem == nil { start(at: min(max(t, 0), take.length)) } else { seek(t) } }

    /// Where to be once it has loaded.
    func start(at t: Double) {
        firstSeek = t
        head.time = t
    }

    /// Plays the last seconds before a point in the cut video.
    func lead(to end: Double, seconds: Double) {
        pause()
        guard player.currentItem != nil, end > 0.1 else { return }
        go(to: max(0, end - seconds))
        player.play()
        playing = true
    }

    func go(to output: Double) {
        if swapPending { rebuild() }  // the whole voice is made: the player changes to it at the jump
        endPreview()
        if abs(output - place) > 0.001 { live.hide() }
        stopAt = nil
        place = output
        showPlace()
        guard player.currentItem != nil else { return live.hide() }
        if seeking { nextSeek = output } else { run(output) }
    }

    private func run(_ output: Double) {
        seeking = true
        let item = player.currentItem
        player.seek(to: EditMedia.time(output), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, item === self.player.currentItem else { return }
                    self.seeking = false
                    if let next = self.nextSeek {
                        self.nextSeek = nil
                        self.run(next)
                    }
                }
            }
        }
    }

    /// Steps in the cut video, so it never gets stuck at a cut.
    func step(_ seconds: Double) {
        pause()
        let total = pieces.reduce(0) { $0 + $1.length }
        go(to: min(max(place + seconds, 0), total))
        follow()
    }

    func toggleOriginal() {
        live.hide()
        original.toggle()
        rebuild()
    }

    // MARK: Editing

    /// Every edit comes through here. `name` is what undo calls it.
    func change(_ name: String, kind: EditHistory.Kind = .edit, _ body: (inout Timeline) -> Void) {
        endNudge()
        var new = timeline
        body(&new)
        commit(name, from: timeline, to: new, kind: kind)
    }

    /// What was found, kept with the take. It is not a step to undo, and the picture and sound stay as they are.
    func keep(finds new: Edit.Finds?) {
        finds = new
        changed(onlyNotes: true)
    }

    private func commit(_ name: String, from old: Timeline, to new: Timeline, kind: EditHistory.Kind = .edit) {
        guard new != old else { return }
        endPreview()
        var edit = Edit(timeline: old, more: more, history: history)
        edit.step(name)
        history = edit.history ?? history
        timeline = new
        var a = old, b = new
        a.notes = nil
        b.notes = nil
        a.generalNotes = nil
        b.generalNotes = nil
        let color = !old.sameColor(new)
        if color {
            a.clearColor()
            b.clearColor()
        }
        pendingEditEvents.append(.init(name: name, kind: kind))
        changed(onlyNotes: a == b, onlyVoice: Self.onlyVoice(a, b))
        if color, a == b { colorChanged(now: true) }
        // Another layout right where the playhead is: see it, not the first moment of the way there.
        if new.scenes != old.scenes { waitForMove() }
    }

    /// Only the voice's sound or Clean changed: the picture and the cuts are the same, so playback goes on and the voice changes under it.
    static func onlyVoice(_ a: Timeline, _ b: Timeline) -> Bool {
        guard a.askedVoice != b.askedVoice else { return false }
        var a = a, b = b
        a.sound = nil
        b.sound = nil
        a.clean = false
        b.clean = false
        a.clearVoice = nil
        b.clearVoice = nil
        return a == b
    }

    private func changed(onlyNotes: Bool = false, onlyVoice: Bool = false, alreadySaved: Bool = false) {
        // Undo, No Sound, Clean off or Voice off took the sound away: the peek ends with it, key-up or not.
        if soundPeeking, !timeline.voiceOn || timeline.voiceChoice.sound == nil { soundPeeking = false }
        if case let .cut(id)? = selection, !timeline.cuts.contains(where: { $0.id == id }), finds?.cuts?.contains(where: { $0.id == id }) != true { selection = nil }
        if case let .blur(id)? = selection, timeline.blur(id) == nil { selection = nil }
        if case let .note(id)? = selection, note(id) == nil { selection = nil }
        if case let .layer(id)? = selection, timeline.layer(id) == nil { selection = nil }
        openNewLayers()
        if case let .clip(r)? = selection, !clips.contains(r) { selection = nil }
        // A stretch of one row, once its split is gone.
        if case let .voice(r)? = selection, !rowStretches(.voice).contains(where: { $0.own && $0.range == r }) { selection = nil }
        if case let .picture(r)? = selection, !rowStretches(.picture).contains(where: { $0.own && $0.range == r }) { selection = nil }
        if onlyNotes {  // the picture and sound are the same, so playback goes on
            save()
            return
        }
        syncGuests()
        if onlyVoice, media != nil, player.currentItem != nil, !original {
            // Heard at once (the preview and the stretches), while the whole voice is made under it.
            save()
            switchVoice()
            soundChanged()
            return
        }
        if !picked.isEmpty {
            let left = picked.intersection(items(kind).map(\.id))
            if left != picked { choose(left) }
        }
        refreshWords()
        if alreadySaved { onSaved?() } else { save() }
        rebuild()
        scroll(to: left)
    }

    private func editForSaving() throws -> Edit {
        var edit = try Edit.load(for: take.movie)  // the title may have changed
        edit.timeline = timeline
        edit.more = more.isEmpty ? nil : more
        edit.history = history
        edit.finds = finds
        edit.turns = turns
        edit.keys = keys
        return edit
    }

    /// Persist the edit before advancing the job's baseline. Commit the UI only
    /// after the job store releases its lock, or restore the old edit on failure.
    func stageLiveLayers(_ layers: [Layer]) throws -> (Bool) throws -> Void {
        if FileManager.default.fileExists(atPath: LayersFile.url(for: take.movie).path),
           LayersFile.read(for: take.movie) == nil { throw CocoaError(.fileReadCorruptFile) }
        let previous = try editForSaving()
        var next = previous
        next.step("Live overlays")
        next.timeline?.layers = layers
        do {
            try next.save(for: take.movie)
            guard LayersFile.read(for: take.movie)?.layers == layers else {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            // Layers are a sidecar written before the edit and history.
            try previous.save(for: take.movie)
            throw error
        }
        return { [self] commit in
            guard commit else { return try previous.save(for: take.movie) }
            endPreview()
            history = next.history ?? history
            timeline = next.timeline ?? timeline
            recordEditEvent("Live overlays", kind: .ai)
            changed(alreadySaved: true)
        }
    }

    @discardableResult private func save() -> Bool {
        guard canSave else { return false }
        do {
            try editForSaving().save(for: take.movie)
            flushEditEvents()
            onSaved?()
            return true
        } catch {
            problem = "Could not save the edit: \(error.localizedDescription)"
            return false
        }
    }

    private func reloadEditHistory() {
        do {
            editHistory = try EditHistory.load(for: take.movie)
            editHistoryProblem = nil
        } catch {
            editHistoryProblem = "Could not read edit history: \(error.localizedDescription)"
        }
    }

    /// Records a change after its own save succeeded.
    func recordEditEvent(_ name: String, kind: EditHistory.Kind) {
        pendingEditEvents.append(.init(name: name, kind: kind))
        flushEditEvents()
    }

    private func flushEditEvents() {
        guard !pendingEditEvents.isEmpty else { return }
        do {
            editHistory = try EditHistory.append(pendingEditEvents, for: take.movie)
            pendingEditEvents.removeAll()
            editHistoryProblem = nil
        } catch {
            editHistoryProblem = "Could not save edit history: \(error.localizedDescription)"
        }
    }

    /// Everything that was typed or changed, as it goes into a version. nil: it can't be read or saved now, and `problem` says why.
    func settled() -> Edit? {
        endNudge()
        endGeneral()
        return save() ? try? Edit.load(for: take.movie) : nil
    }

    /// Another version was put in place of this edit, so nothing that still ends here may save over it.
    func stopSaving() { canSave = false }

    /// What was undone.
    @discardableResult func undo() -> String? {
        let name = travel(.undo) { $0.undo() }
        if let name { learning.undone(step: name) }
        return name
    }
    @discardableResult func redo() -> String? { travel(.redo) { $0.redo() } }

    func keep(turns new: [String: [Turn]]?) {
        guard !closed, turns != new else { return }
        turns = new
        save()
    }

    /// Saves what was found or chosen, and draws the picture again if other things are covered now.
    func keep(keys new: KeysFound?) {
        guard !closed, keys != new else { return }
        keys = new
        save()
        guard let old = media?.keys, old != new?.covered ?? [:] else { return }
        media?.cover(new)
        rebuild()
    }

    /// The panel and the timeline say how far a look is.
    private func watchKeys() {
        keyWatch = keyFinder.$progress.map { [path = take.movie.path] in $0[path] }.removeDuplicates().dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }
    }

    private func travel(_ kind: EditHistory.Kind, _ body: (inout Edit) -> String?) -> String? {
        endNudge()
        guard dragStart == nil else { return nil }
        endGeneral()
        var edit = Edit(timeline: timeline, more: more.isEmpty ? nil : more, history: history)
        guard let name = body(&edit) else { return nil }
        history = edit.history ?? History()
        let before = timeline
        timeline = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
        if timeline.pictures != before.pictures || timeline.angles != before.angles || timeline.angleRanges != before.angleRanges || hasSecondCamera && timeline.scenes != before.scenes { Task { await loadPictures() } }
        let other = edit.more ?? [], moreChanged = other != more
        if moreChanged {  // the take is longer or shorter now
            more = other
            firstSeek = nil
            Task { await load() }
        }
        var a = before, b = timeline
        a.notes = nil
        b.notes = nil
        a.generalNotes = nil
        b.generalNotes = nil
        a.clearColor()
        b.clearColor()
        let color = !before.sameColor(timeline), general = before.generalNotes != timeline.generalNotes, quiet = (color || general) && a == b && !moreChanged
        defer { syncGeneral() }
        pendingEditEvents.append(.init(name: name, kind: kind))
        changed(onlyNotes: quiet, onlyVoice: !moreChanged && Self.onlyVoice(a, b))
        if quiet, color { colorChanged(now: true) }
        return name
    }

    /// The same place, inside a part that was put in.
    private var cutInSpot: (id: UUID, seconds: Double)?
    private(set) var cutInside = 0.0

    func markIn() {
        cutInSpot = spot
        cutInside = head.inside
        cutIn = head.time
    }

    func markOut() {
        guard let start = cutIn else { return }
        cutIn = nil
        if let a = cutInSpot {
            // Up to where it ends, if the playhead is past it.
            let b = spot, to = b?.id == a.id ? b?.seconds : self.start(of: a.id)?.length
            if let to { return change("Cut") { $0.cutPart(a.id, from: min(a.seconds, to), to: max(a.seconds, to)) } }
        }
        let end = head.time
        change("Cut") { t in _ = t.addCut(start, end, why: "Cut", in: length) }
        learnByHand(min(start, end), max(start, end), step: "Cut")
    }

    /// Parts are deleted. A cut is put back.
    func deleteSelection() {
        if wordPick != nil { return cutPick() }
        if !picked.isEmpty { return removePicked() }
        switch selection {
        case let .clip(r)?: change("Delete Part") { $0.delete(r, in: length) }
        case .voice?: silence()
        case let .picture(r)?: togglePictureHidden(r)
        case let .cut(id)? where timeline.cuts.first { $0.id == id }?.fill != nil: deletePart(id)
        case let .cut(id)?: dontCut([id])
        case let .blur(id)?: change("Remove Masking") { $0.removeBlur(id) }
        case let .note(id)?: endNote(id)
        case let .layer(id)?: deleteLayer(id)
        case let .card(source)?: hideCard(source)
        case nil: break
        }
    }

    // MARK: Sections

    var clips: [Timeline.Range] { timeline.clips(in: length, axis) }
    var sections: [Timeline.Block] {
        if let sections = layout.sections { return sections }
        let value = timeline.sections(in: length, axis)
        layout.sections = value
        return value
    }
    func section(at v: Double) -> Timeline.Block? { sections.first { v >= $0.view && v < $0.end } }

    var selectedSection: Timeline.Section? {
        switch selection {
        case .card?, .voice?, .picture?: return nil
        case let .clip(r)?: return .clip(r)
        case let .cut(id)?: return timeline.cuts.contains { $0.id == id && $0.fill != nil } ? .part(id) : nil
        case .blur?, .note?, .layer?, nil: return nil
        }
    }

    /// Selects it, and goes to its start.
    func show(part id: UUID) {
        selection = .cut(id)
        if let part = axis.inserts.first(where: { $0.id == id }) { scrub(to: part.view) }
        follow()
    }

    func duplicate(_ s: Timeline.Section) {
        pause()
        var new: UUID?
        change("Duplicate") { new = $0.duplicate(s, in: length) }
        if let new { show(part: new) }
    }

    /// nil: to the end.
    func move(_ s: Timeline.Section, before target: Timeline.Section?) {
        pause()
        var new: UUID?
        change("Move") { new = $0.move(s, before: target, in: length) }
        if let new { show(part: new) }
    }

    func delete(_ s: Timeline.Section) {
        switch s {
        case let .clip(r): change("Delete Part") { $0.delete(r, in: length) }
        case let .part(id): deletePart(id)
        }
    }

    /// Where a section dropped here would go. nil: it would stay where it is.
    func drop(_ s: Timeline.Section, at v: Double) -> (before: Timeline.Section?, view: Double)? {
        let all = sections
        guard let from = all.firstIndex(where: { $0.section == s }) else { return nil }
        func away(_ i: Int) -> Double {
            let a = i > 0 ? all[i - 1].end : all[0].view, b = i < all.count ? all[i].view : a
            return v < a ? a - v : max(0, v - b)
        }
        guard let to = (0...all.count).min(by: { away($0) < away($1) }), to != from, to != from + 1 else { return nil }
        return (to < all.count ? all[to].section : nil, to < all.count ? all[to].view : all[to - 1].end)
    }

    /// Where the take is split near `v`, within `reach`, and at its two ends: footage dropped there goes in between. nil: not near one.
    /// Never more than a third of a part, so there is always room to drop on top of it.
    func gap(at v: Double, reach: Double) -> (before: Timeline.Section?, view: Double)? {
        let all = sections
        var best: (before: Timeline.Section?, view: Double)?, least = Double.infinity
        for (i, b) in all.enumerated() {
            let near = min(reach, b.length / 3), next = i + 1 < all.count ? all[i + 1] : nil
            if abs(v - b.view) <= near, abs(v - b.view) < least { (best, least) = ((b.section, b.view), abs(v - b.view)) }
            if abs(v - b.end) <= near, abs(v - b.end) < least { (best, least) = ((next?.section, next?.view ?? b.end), abs(v - b.end)) }
        }
        if let best { return best }
        // Past the end of what plays.
        return all.last.map { v > $0.end } == true ? (nil, all[all.count - 1].end) : nil
    }

    func trim(_ s: Timeline.Section, start: Bool, by seconds: Double) {
        var room = length
        if case let .part(id) = s, let fill = timeline.cuts.first(where: { $0.id == id })?.fill, !fill.isHere { room = media?.fills[fill.file]?.length ?? 0 }
        if held == nil { held = (axis.total, left) }
        drag { $0.trim(s, start: start, by: seconds, in: length, room: room) }
        // The end that is not dragged stays where it is.
        if start, let held { left = held.left + axis.total - held.total }
    }

    func toggleCuts() {
        hidesCuts.toggle()
        UserDefaults.standard.set(hidesCuts, forKey: "hideCuts")
        scroll(to: left)
        follow()
    }

    // MARK: Items

    /// Something was selected on the timeline or the picture: the Items panel follows.
    private func selected() {
        if let id = linkNote, selection != .note(id) { linkNote = nil }
        endNudge()
        if selection != nil { pickedKey = nil }
        var card = false
        if case .card? = selection { card = true }
        if card { pickedAt = head.recorded }
        if card || selectedBlur != nil { waitForMove() }
        if !card, cropping { cropping = false }
        guard !picking else { return }
        pickedTries = []
        if case .layer? = selection {
            if showOverlays { showOverlays = false }
            inspector = .layers
        } else if selection == nil || card, inspector == .layers, let stays = Self.stays { inspector = stays }
        switch selection {
        case let .cut(id)?:
            guard let cut = timeline.cuts.first(where: { $0.id == id }) ?? finds?.cuts?.first(where: { $0.id == id }) else { return picked = [] }
            kind = ItemKind(cut)
            picked = [.cut(id)]
            lastPick = .cut(id)
        case let .blur(id)?:
            kind = .blurs
            picked = [.blur(id)]
            lastPick = .blur(id)
        case .clip?, .voice?, .picture?, .note?, .layer?, .card?, nil: if !picked.isEmpty { picked = [] }
        }
    }

    /// One of them is also selected on the timeline and the picture.
    func choose(_ new: Set<ItemID>) {
        picking = true
        defer { picking = false }
        picked = new
        pickedTries = []
        wordPick = nil
        switch new.count == 1 ? new.first : nil {
        case let .cut(id)?: selection = .cut(id)
        case let .blur(id)?: selection = .blur(id)
        case .star?, nil: selection = nil
        }
    }

    func show(_ new: ItemKind) {
        guard new != kind else { return }
        choose([])
        kind = new
    }

    func clearPicks() { if !picked.isEmpty, selectedBlur == nil { choose([]) } }

    /// `add` keeps the others. `through` takes everything from the last one to this one.
    func pick(_ id: ItemID, add: Bool = false, through: Bool = false) {
        let ids = items(kind).map(\.id)
        if through, let last = lastPick, let a = ids.firstIndex(of: last), let b = ids.firstIndex(of: id) {
            return choose(picked.union(ids[min(a, b)...max(a, b)]))
        }
        lastPick = id
        choose(add ? picked.symmetricDifference([id]) : [id])
    }

    var pickedBlurs: [Blur] { timeline.hidden.filter { picked.contains(.blur($0.id)) } }
    /// Cuts are put back, and everything else is deleted.
    func removePicked() { remove(picked) }

    func remove(_ gone: Set<ItemID>) {
        let length = length
        let name: String
        let parts = gone.contains { if case let .cut(id) = $0 { return timeline.cuts.first { $0.id == id }?.fill != nil } else { return false } }
        switch kind {
        case _ where parts: name = "Delete Part"
        case .blurs: name = "Remove Masking"
        case .stars: name = "Remove Star"
        case .parts: name = "Delete Part"
        default: name = "Don't Cut"
        }
        choose([])
        let stored = finds?.cuts ?? []
        change(name) { t in
            for id in gone {
                switch id {
                case let .cut(id):
                    if let c = t.cuts.first(where: { $0.id == id }) ?? stored.first(where: { $0.id == id }), c.isSuggestion { t.decline(c.start, c.end, c.why) }
                    if t.cuts.first(where: { $0.id == id })?.fill != nil { t.deletePart(id, in: length) } else { t.cuts.removeAll { $0.id == id } }
                case let .blur(id): t.removeBlur(id)
                case let .star(s): t.stars.removeAll { $0 == s }
                }
            }
        }
    }

    func changeBlurs(_ ids: [UUID], _ body: (inout Blur) -> Void) { change("Change Masking") { for id in ids { $0.changeBlur(id, body) } } }

    func renamed(_ title: String) { take.title = title }

    /// Deletes a part that was recorded in.
    func deletePart(_ id: UUID) { change("Delete Part") { $0.deletePart(id, in: length) } }

    /// Keeps the new part, and deletes what it replaced.
    func deleteOriginal(of id: UUID) {
        change("Delete Original") { t in
            guard let i = t.cuts.firstIndex(where: { $0.id == id }) else { return }
            t.cuts[i].settled = true
            t.cuts[i].on = true
        }
    }

    func restore(_ id: UUID) { change("Don't Cut") { $0.cuts.removeAll { $0.id == id } } }

    /// Cut in to here, or the selected clip.
    func silence() {
        if let start = cutIn {
            cutIn = nil
            let range = Timeline.Range(start: min(start, head.time), end: max(start, head.time))
            if range.length > Timeline.shortest { change("Silence") { $0.toggleQuiet(range, in: length) } }
        } else {
            switch selection {
            case let .clip(r)?, let .voice(r)?: change("Silence") { $0.toggleQuiet(r, in: length) }
            default: break
            }
        }
    }

    var canSilence: Bool {
        if cutIn != nil { return true }
        switch selection {
        case .clip?, .voice?: return true
        default: return false
        }
    }

    // MARK: Another camera's picture

    func flip() {
        // Cards stay where they are when their pictures are flipped, so blurs do too.
        let placed = hasScreen || layoutParts.contains { $0.shown.scene.arrangement != nil }
        let check = placed && !(timeline.blurs ?? []).isEmpty
        change("Flip Picture") { $0.flip(blurs: !placed) }
        if check { problem = "The picture is flipped. Check that your blurs still hide what they should." }
    }

    var cameraSound: Bool { timeline.pictures?.values.joined().contains { $0.sound } == true }

    func toggleCameraSound() {
        let on = !cameraSound
        change(on ? "Camera Sound" : "Mic Sound") { t in t.pictures = t.pictures?.mapValues { $0.map { var p = $0; p.sound = on; return p } } }
    }

    /// Where it goes: in which recordings, and which stretches of them.
    struct Place { let host: String, offset: Double, start: Double?, end: Double? }

    func replacePicture(with movie: URL, at places: [Place], sound: Bool, from: String? = nil) async throws {
        let file = movie.lastPathComponent
        let added = try await Self.openFills([file], near: movie, voice: .init(clean: timeline.clean, sound: nil))
        guard !closed, let length = added[file]?.ownLength else { throw CocoaError(.fileReadUnknown) }
        media?.fills.merge(added) { $1 }
        change("Replace Picture") { t in
            var all = (t.pictures ?? [:]).mapValues { $0.filter { $0.file != file } }.filter { !$0.value.isEmpty }
            for p in places { all[p.host, default: []].append(.init(file: file, offset: p.offset, sound: sound, length: length, from: from, start: p.start, end: p.end)) }
            t.pictures = all
        }
        Task { await loadPictures() }
    }

    /// Adds the camera's file as camera 2. What plays does not change.
    func addSecondCamera(with movie: URL, at places: [Place], from: String? = nil) async throws {
        let file = movie.lastPathComponent
        let added = try await Self.openFills([file], near: movie, voice: .init(clean: timeline.clean, sound: nil))
        guard !closed, let length = added[file]?.ownLength else { throw CocoaError(.fileReadUnknown) }
        media?.fills.merge(added) { $1 }
        change("Add Second Camera") { t in
            var all = (t.angles ?? [:]).mapValues { $0.filter { $0.file != file } }.filter { !$0.value.isEmpty }
            for p in places { all[p.host, default: []].append(.init(file: file, offset: p.offset, length: length, from: from, start: p.start, end: p.end)) }
            t.angles = all
        }
    }

    func originalPicture() {
        change("Original Picture") { $0.pictures = nil }
        Task { await loadPictures() }
    }

    /// Saves a new recording into a take. If it is open, nothing else may change it, and `landed` shows it.
    nonisolated static func record(_ over: AppModel.Over, with movie: URL, marks: [Mark], splits: [Double] = [], removed: [Mark] = [], waiting: Bool = false, second: SecondResult? = nil, notes: [Note] = []) async throws {
        let take = over.take
        let old = try await EditMedia.open(movie: take.movie, wav: take.wav)
        let new = try await EditMedia.open(movie: movie, wav: EditMedia.wav(of: movie))
        guard old.matches(new) else {
            throw TakeLibrary.Problem("The new recording is a different picture size, so it was saved as its own take.")
        }
        var edit = try Edit.load(for: take.movie)
        var t = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
        let call = Guest.voiceURLs(for: movie).first
        var after = edit.more
        let length = (edit.more ?? []).reduce(old.length) { $0 + $1.length }
        if over.kind == .more {
            t.splits.append(length)  // a part of its own
            t.append(marks, splits: splits, removed: removed, at: length)
            after = (edit.more ?? []) + [.init(file: movie.lastPathComponent, length: new.length)]
        } else {
            // Nothing is taken for silence while the guest talks.
            let peaks = try await BlockingRead.run { _ in
                var peaks = try EditMedia.peaks(of: new.voiceURL)
                if let call { for (i, p) in try EditMedia.peaks(of: call).enumerated() where i < peaks.count { peaks[i] = max(peaks[i], p) } }
                return peaks
            }
            var parts = Timeline.fillParts(marks: marks, peaks: peaks, rate: EditMedia.peakRate, length: new.length)
            if parts.isEmpty { parts = [.init(start: 0, end: new.length)] }
            let fill = Timeline.Fill(file: movie.lastPathComponent, parts: parts)
            let start = over.start
            switch over.kind {
            case .insert:
                if let id = over.cut {  // inside another part
                    let second = t.splitPart(id, at: over.inside)
                    if let i = t.cuts.firstIndex(where: { $0.id == (second ?? id) }) {
                        let at = second == nil && over.inside >= Timeline.shortest ? t.cuts[i].end : t.cuts[i].start, first = second == nil && over.inside < Timeline.shortest
                        t.cuts.insert(.init(start: at, end: at, why: "Added", fill: fill), at: second != nil || first ? i : i + 1)
                        break
                    }
                }
                t.insert(fill, at: start)
            case .from, .more:
                let files = Set(t.files)
                t.recordOver(at: over.place ?? Timeline.output(start, t.pieces(in: length, files: files)), with: fill, in: length, files: files)
            }
        }
        // The time inside a part has no place of its own, so a note there starts where the part does, like one added to it in the editor.
        // One that was ended stops where the part does.
        let part = t.cuts.first { $0.fill?.file == movie.lastPathComponent }
        let added = notes.map { note in
            var n = note.inside(new.length)
            if over.kind == .more {
                n.start += length
                n.end = n.end.map { $0 + length }
            } else {
                n.start = part?.start ?? over.start
                if n.end != nil { n.end = max(part?.end ?? 0, n.start + 0.1) }
            }
            return n
        }
        if !added.isEmpty { t.notes = (t.notes ?? []) + added }
        if let second { t.angles = (t.angles ?? [:]).merging([movie.lastPathComponent: [second.picture]]) { $1 } }
        if let call { t.addCall(call.lastPathComponent, for: movie.lastPathComponent, length: new.length) }
        edit.step(over.kind.name)
        edit.timeline = t
        edit.more = after
        if waiting { edit.waiting = (edit.waiting ?? []) + [.init(file: movie.lastPathComponent, length: new.length)] }
        try edit.save(for: take.movie)
        _ = try? EditHistory.append([.init(name: over.kind.name, kind: .edit)], for: take.movie)
        var own = (try? Edit.load(for: movie)) ?? Edit()
        own.partOf = take.name
        try own.save(for: movie)
        try second?.keep(partOf: take.name, startedAt: Date(), camera: "Second camera")
    }

    // MARK: Transcript

    /// As the speech model gave them, and then moved onto the sound. Never saved: the saved transcript keeps its own times.
    private var heardMain: [Word]?, heardParts: [String: [Word]] = [:]
    /// The same for the guests, in the take's time and in each part's.
    private var heardGuests: [Word] = [], heardGuestParts: [String: [Word]] = [:]
    private var mainWords: [Word] = [], partWords: [String: [Word]] = [:]
    var said: [Word] { if case let .ready(words) = words { return words } else { return [] } }

    /// Each mic recording in this take, where it starts, and how much of it counts.
    private var voices: [(wav: URL?, start: Double, length: Double)] {
        guard let media else { return [] }
        var at = 0.0
        return media.files(in: .init(start: 0, end: length)).map { part in
            defer { at += part.range.length }
            return (part.media?.wav, at, part.range.length)
        }
    }

    private var wavs: [URL] {
        let files = Set(timeline.parts)
        return voices.compactMap(\.wav) + (media?.fills.filter { files.contains($0.key) }.values.compactMap(\.wav) ?? []) + guestWavs
    }

    /// Uses what is saved. Listens only if nothing has to be downloaded.
    func loadWords() async {
        let wavs = wavs
        guard !wavs.isEmpty else { words = .failed("This take has no separate mic file to listen to."); return }
        if wavs.allSatisfy({ Transcript.saved(for: $0) != nil }) { return useSavedWords() }
        switch await Transcriber.ready() {
        case .yes: transcribe()
        case .needsDownload: words = .ask
        case .no: words = .failed("Transcripts need macOS 26 and a Mac that supports them.")
        }
    }

    private func useSavedWords() {
        hearSaved()
        setSaid(mainWords)
        words = .ready(timeline.transcript(mainWords, parts: partWords))
        autoFind()
    }

    /// What is saved, with the words to get right put in. The saved transcript is not changed, so a change to the list shows at once.
    private func hearSaved() {
        let script = Take.load(for: take.movie)?.script?.lines
        func saved(_ wav: URL) -> [Word]? { Transcript.saved(for: wav).map { WordsToGetRight.apply($0, script: script) } }
        heardMain = voices.flatMap { voice -> [Word] in
            (voice.wav.flatMap(saved) ?? []).filter { $0.start < voice.length }.map {
                Word(text: $0.text, start: $0.start + voice.start, end: min($0.end, voice.length) + voice.start)
            }
        }
        heardParts = media?.fills.compactMapValues { $0.wav.flatMap(saved) } ?? [:]
        var at = 0.0
        heardGuests = guests.isEmpty ? [] : (media?.files(in: .init(start: 0, end: length)) ?? []).flatMap { part -> [Word] in
            defer { at += part.range.length }
            return part.media.map { guestWords($0, length: part.range.length, saved) }?.map { Word(text: $0.text, start: $0.start + at, end: $0.end + at, who: $0.who) } ?? []
        }
        heardGuestParts = guests.isEmpty ? [:] : media?.fills.mapValues { guestWords($0, length: $0.ownLength, saved) } ?? [:]
        settleWords()
    }

    /// The list of words to get right changed.
    private func listChanged() {
        guard !closed, case .ready = words else { return }
        hearSaved()
        refreshWords()
    }

    /// Words go onto the sound they are. Whichever comes later, the sound or the words, does it.
    private func settleWords() {
        guard let heard = heardMain else { return }
        let rate = EditMedia.peakRate
        mainWords = WordTimes.settled(heard, peaks: peaks, rate: rate)
        partWords = heardParts.reduce(into: [:]) { out, part in out[part.key] = WordTimes.settled(part.value, peaks: partPeaks[part.key] ?? [], rate: rate) }
        // Each person's words by themselves, then together in the order they were said.
        guard !guests.isEmpty else { return }
        func both(_ mine: [Word], _ theirs: [Word], _ peaks: [Float]) -> [Word] {
            (mine + guests.flatMap { g in WordTimes.settled(theirs.filter { $0.who == g.id }, peaks: peaks, rate: rate).map { var w = $0; w.who = g.id; return w } }).sorted { $0.start < $1.start }
        }
        mainWords = both(mainWords, heardGuests, peaks)
        for (file, words) in heardGuestParts { partWords[file] = both(partWords[file] ?? [], words, partPeaks[file] ?? []) }
    }

    private func resettleWords() {
        guard heardMain != nil else { return }
        settleWords()
        refreshWords()
    }

    /// Parts come and go with edits.
    private func refreshWords() {
        guard case let .ready(old) = words else { return }
        let new = timeline.transcript(mainWords, parts: partWords)
        guard new != old else { return }
        wordPick = nil
        setSaid(mainWords)
        words = .ready(new)
    }

    /// Everything recorded, and the cuts, for another editing program.
    var raw: RawPackage? { raw(media) }

    /// `media`: the take with the real files of what was put in.
    func raw(_ media: EditMedia?) -> RawPackage? {
        var words: [Word]?
        if case let .ready(all) = self.words { words = all }
        endGeneral()
        return media?.raw(timeline, name: take.name, title: take.title, fileTitle: ExportName.title(of: take.movie), words: words, kit: kits.kit, host: Speaker.host())
    }

    /// Hums that aren't in the words, in the time of the whole take.
    func hums() async -> [Timeline.Range] {
        let voices = voices
        return await Task.detached(priority: .utility) {
            voices.flatMap { v -> [Timeline.Range] in
                guard let wav = v.wav, let words = Transcript.saved(for: wav), let found = try? Hums.find(in: wav, words: words) else { return [] }
                return found.filter { $0.end <= v.length }.map { .init(start: $0.start + v.start, end: $0.end + v.start) }
            }
        }.value.filter { r in !timeline.cuts.contains { $0.on && $0.start < r.end && $0.end > r.start } }
    }

    var currentWord: Int? { timeline.word(at: place, pieces, in: said) }

    func go(to word: Word) { go(to: timeline.output(of: word, pieces)) }

    /// How far listening is. It changes often, so it's apart.
    final class Listening: ObservableObject { @Published var step = Bark.Step.listening }
    let listening = Listening()

    /// Again: also what was listened to before. What was saved stays until there's something new.
    func transcribe(again: Bool = false) {
        guard words != .working else { return }
        // Only what the person clicked is downloaded, and they see how much first.
        if needsTranscripts, again || wavs.contains(where: { Transcript.saved(for: $0) == nil }) {
            if AddOnStore.shared.adding[.transcripts] != nil { return addTranscripts(again: again) }
            return AppModel.shared.askForTranscripts { [weak self] in self?.addTranscripts(again: again) }
        }
        words = .working
        wordPick = nil
        listening.step = .listening
        let wavs = wavs, listening = listening, movie = take.movie
        let step: @Sendable (Bark.Step) -> Void = { s in DispatchQueue.main.async { if listening.step != s { listening.step = s } } }
        Task {
            do {
                for wav in Set(wavs) where again || Transcript.saved(for: wav) == nil {
                    guard !closed else { return }
                    try await TranscriptQueue.shared.hear(wav, again: again, take: movie, step: step)
                }
                guard !closed else { return }
                useSavedWords()
            } catch {
                if again, wavs.allSatisfy({ Transcript.saved(for: $0) != nil }) {
                    useSavedWords()
                    AppModel.shared.problem = "Could not make the transcript again: \(error.localizedDescription)"
                } else {
                    words = .failed("Could not make the transcript: \(error.localizedDescription)")
                }
            }
        }
    }

    private var needsTranscripts: Bool { Transcriber.Ear.picked == .bark && !Bark.isHere }

    /// Adds Transcripts, then listens. Cancelled or failed, everything is as it was.
    private func addTranscripts(again: Bool) {
        words = .working
        wordPick = nil
        listening.step = .downloading(0)
        let store = AddOnStore.shared, work = store.add(.transcripts)
        let far = store.$adding.sink { [listening] in if let done = $0[.transcripts] { listening.step = .downloading(done) } }
        Task {
            let added = await work.value
            far.cancel()
            guard !closed else { return }
            words = .waiting
            if added { return transcribe(again: again) }
            if wavs.allSatisfy({ Transcript.saved(for: $0) != nil }) { useSavedWords() } else { words = store.problems[.transcripts].map { .failed($0) } ?? .ask }
        }
    }

    /// Added in Settings while the take waited for it.
    func transcriptsAdded() {
        guard words == .ask, !needsTranscripts else { return }
        words = .waiting
        Task { await loadWords() }
    }

    func cut(_ picked: [Range<Int>], why: String) {
        learnWords(picked)
        change("Cut Words") { t in for r in picked { t.cutWords(r, of: said, why: why, in: length) } }
    }

    /// Cuts the selected words. If they are all cut already, puts them back.
    func cutPick() {
        guard let pick = wordPick, pick.upperBound <= said.count else { return }
        if pick.allSatisfy({ timeline.isCut(said[$0]) }) {
            change("Put Words Back") { $0.restoreWords(pick, of: said) }
        } else {
            cut([pick], why: "Words")
        }
        wordPick = nil
    }

    func restoreWord(_ i: Int) { change("Put Words Back") { $0.restoreWords(i..<i + 1, of: said) } }

    func goToPick() { if let pick = wordPick, pick.lowerBound < said.count { go(to: said[pick.lowerBound]) } }

    // MARK: Suggestions

    struct Found {
        /// What was said twice, and other parts to leave out.
        var parts: [Timeline.Suggestion] = [], fillers: [Timeline.Suggestion] = []
        /// Which pauses. nil: they stay.
        var pause: PauseRule?
        /// A Clean Up also takes the finds at joins. Off when the caller already decided which.
        var joins = true
    }

    func cutRepeats(_ rule: Repeats.Rule) -> Int { cut(.init(parts: timeline.repeats(in: said, rule)), "Cut Repeats")[.repeats] ?? 0 }

    /// Cuts all of it, as one undo, and says how many of each kind. What is cut already doesn't count.
    func cut(_ found: Found, _ name: String) -> [ItemKind: Int] {
        var n: [ItemKind: Int] = [:], found = found
        if name == "Clean Up", found.joins { found.parts = Tidy.join(found.parts, joinParts()) }
        change(name, kind: name == "Clean Up" ? .ai : .edit) { t in
            for (kind, all) in [(ItemKind.repeats, found.parts.filter(Self.isRepeat)), (.slips, found.parts.filter { !Self.isRepeat($0) }), (.fillers, found.fillers)] {
                let why = kind == .slips ? "Clean up" : kind.why
                // Not what was declined, and never over a cut that is made already, one made by hand included.
                let made = Timeline.merged(t.cuts.filter { $0.on && $0.gone != true && $0.fill == nil }.map { .init(start: $0.start, end: $0.end) }, in: length)
                let all = all.filter { s in !(t.declined ?? []).contains { $0.covers(s.range.start, s.range.end, why) } }.flatMap { s -> [Timeline.Suggestion] in
                    let pieces = Timeline.subtract(made, from: [s.range])
                    return pieces == [s.range] ? [s] : pieces.filter { $0.length >= Timeline.shortest }.map { .init(range: $0, hint: s.hint) }
                }
                n[kind] = t.suggest(all, why: kind == .slips ? "Clean up" : kind.why, in: length, replace: false, on: true)
            }
            // Earlier ones that were never answered.
            if n.values.contains(where: { $0 > 0 }) { t.cuts.removeAll { $0.isSuggestion && $0.hint?.by == nil } }
            // Last, so silences that now meet are one pause.
            if let pause = found.pause { n[.pauses] = cutPauses(&t, pause) }
        }
        return n
    }

    static func isRepeat(_ s: Timeline.Suggestion) -> Bool {
        s.hint.keep != nil || s.hint.reason.range(of: #"\b(repeat\w*|again|twice|retake|duplicate\w*|false start|restart\w*|redo\w*)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The saved edits were read, so what is here is the take's own.
    var isReadable: Bool { canSave }
    /// It can take in what another program suggests: it's open, and nothing is being dragged.
    var isSettled: Bool { length > 0 && dragStart == nil && canSave }

    var agentCuts: Int { timeline.cuts.filter { $0.hint?.done == true && $0.gone != true }.count }
    func undoAgents() { change("Undo Claude's Edits") { $0.cuts.removeAll { $0.hint?.done == true } } }

    func take(_ note: AgentNote, cut: Bool) -> Int {
        var n = 0
        if cut, let title = note.name { renamed(title) }
        change(note.step(cut: cut), kind: .ai) { n = note.put(in: &$0, length: length, cut: cut) }
        return n
    }

    func suggestions(_ kind: ItemKind) -> [UUID] { timeline.cuts.filter { $0.isSuggestion && ItemKind($0) == kind }.map(\.id) }

    /// Plays from just before a cut.
    func hear(_ t: Double) {
        pause()
        seek(max(0, t - 1))
        togglePlay()
    }

    /// Plays a stretch of the recording and stops.
    func play(_ r: Timeline.Range) {
        pause()
        guard player.currentItem != nil else { return }
        seek(r.start)
        stopAt = Timeline.output(r.end, pieces, atEnd: true)
        guard let stopAt, stopAt > place + 0.05 else { self.stopAt = nil; return }
        player.play()
        playing = true
    }

    func star() { change("Star") { $0.toggleStar(at: head.time) } }
    func toggleVoice() { change("Voice") { $0.voiceOn.toggle() } }
    func togglePicture() { change("Picture") { $0.pictureOn.toggle() } }
    var frame: FrameShape { media?.frame(timeline) ?? .native }
    func toggleClean() {
        let sound = timeline.sound != nil, clear = timeline.clearVoice == true
        guard timeline.clean, sound || clear else { return change("Clean") { $0.clean.toggle() } }
        change("Clean") { $0.clean = false; $0.sound = nil; $0.clearVoice = nil }
        tell(sound && clear ? "Sound and Clear voice are off too. They need Remove noise." : "\(sound ? "Sound" : "Clear voice") is off too. It needs Remove noise.")
    }
    func setVolume(_ v: Double) { change("Volume") { $0.volume = v } }

    func cutPauses(_ rule: PauseRule) -> Int {
        var n = 0
        change("Cut Pauses") { n = cutPauses(&$0, rule) }
        return n
    }

    /// The ones that are left in the video as it is now.
    func pauses(_ rule: PauseRule) -> [Timeline.Pause] {
        let key = PauseKey(rule: rule, timeline: timeline, peaks: peaks.count, parts: partPeaks.mapValues(\.count), words: mainWords, partWords: partWords)
        if key != pauseKey {
            pauseKey = key
            pausesLeft = pauses(rule, in: timeline)
        }
        return pausesLeft
    }

    /// Measures the silences again, also when nothing else changed.
    func forgetPauses() {
        pauseKey = nil
        objectWillChange.send()
    }

    private struct PauseKey: Equatable { var rule: PauseRule, timeline: Timeline, peaks: Int, parts: [String: Int], words: [Word], partWords: [String: [Word]] }

    private func pauses(_ rule: PauseRule, in t: Timeline) -> [Timeline.Pause] {
        t.pauses(rule, in: length, files: Set(media?.fills.keys.map { $0 } ?? []), rate: EditMedia.peakRate, words: words(in:)) { $0.map { $0.isFootage ? nil : peaks(of: $0) } ?? peaks }.filter { p in
            guard case let .recording(r)? = p.places.first else { return true }
            return !(t.declined ?? []).contains { $0.covers(r.start, r.end, Timeline.Cut.pause) }
        }
    }

    /// What is said in a piece's own file, cut or not. Empty until there is a transcript.
    private func words(in fill: Timeline.Fill?) -> [Word] { fill.map { $0.isHere ? mainWords : partWords[$0.file] ?? [] } ?? mainWords }

    private func cutPauses(_ t: inout Timeline, _ rule: PauseRule) -> Int {
        let found = pauses(rule, in: t)
        t.cut(found, in: length)
        return found.count
    }

    // MARK: Blur

    /// For the Size choice in Export. nil: there is no picture to export.
    var sizeGain: SizeGain? { media?.hasPicture == true && timeline.pictureOn ? media?.sizeGain(timeline) : nil }
    var frameSize: CGSize { media?.hasPicture == true && timeline.pictureOn ? media?.frameSize(timeline) ?? .zero : .zero }

    /// Where blurs live, as fractions of the shown frame from the top left. With a room on, camera 1 at the playhead, and the layout there not Background,
    /// the take's own picture sits in the room's camera box (`Room.frame`), kept to its shape, so blurs are drawn and dragged where it really is.
    /// Worked out by the compositor's own `roomArea`, so the editor and the export agree. Otherwise the whole frame.
    var blurArea: CGRect {
        guard let media, let look = media.room(timeline), blursInRoom else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return SceneCompositor.roomArea(camera: look.shape(of: cameraShapeAtHead), place: look.place, size: look.size)
    }

    /// The layout at the playhead, and the size of the screen there. Without a screen, Camera and no screen.
    var sceneAtHead: (scene: SceneLayout, screen: CGSize?) {
        let t = head.recorded
        guard let s = laid(at: t) else { return (SceneLayout(), nil) }
        let scene = s.media.layouts(timeline).scene(at: t - s.offset), at = scene.source ?? 0
        // With several monitors, the first one can be unplugged while the take goes on.
        if !s.media.monitors.isEmpty, let first = s.media.file(of: 0, in: scene), !first.range.containsTime(EditMedia.time(t - s.offset)) { return (scene, nil) }
        return (scene, (s.media.screens.indices.contains(at) ? s.media.screens[at] : nil)?.size ?? s.media.screens.compactMap { $0 }.first?.size)
    }

    /// Where camera 1's whole picture is in a frame of `frame` at the playhead.
    func cameraPlace(in frame: CGSize, camera: CGSize) -> CGRect {
        let here = sceneAtHead
        guard here.scene.arrangement != nil || here.scene.isPlaced else { return here.scene.place(in: frame, camera: camera, screen: here.screen).camera }
        var sizes = otherSizes(at: head.recorded)
        sizes[.me] = camera
        sizes[.screen(0)] = here.screen
        let places = here.scene.places(in: frame, mirrored: timeline.flipped == true ? [.me, .camera2] : []) { sizes[$0] }
        // Not in the picture: nothing drawn there is on it.
        return places.first { $0.source == .me }?.picture ?? CGRect(x: -frame.width * 2, y: 0, width: frame.width, height: frame.height)
    }

    /// Blurs at the playhead are drawn on the take's own picture inside a room: a room is on, camera 1 plays there, and the layout isn't Background.
    var blursInRoom: Bool {
        let scene = sceneAtHead.scene
        return media?.room(timeline) != nil && cameraAtHead != 2 && scene.takesRoom(tall: media?.frame(timeline) == .tall)
    }

    /// The camera's upright size at the playhead, in its true shape when the stretch there was fixed.
    var cameraShapeAtHead: CGSize {
        guard let media else { return .zero }
        let camera = media.uprightSize(timeline)
        return shapeFix(atRecorded: head.recorded)?.ratio.map { SceneCompositor.unstretched(camera, to: $0) } ?? camera
    }

    /// Puts `new` in place of the take's media, keeping the room already made ready for it. Every place that opens the media again goes through this:
    /// the room lives on the media but is made ready apart from it, so a plain assignment (or a merge that brings one back) would quietly drop it until the take opens again.
    func replaceMedia(_ new: EditMedia) {
        var new = new
        new.room = media?.room
        if new.said.isEmpty { new.said = media?.said ?? [] }
        if new.layers.isEmpty { new.layers = media?.layers ?? [:] }
        if new.guests.isEmpty { new.guests = media?.guests ?? [:] }
        new.cover(keys)
        screenFiles = new.keyFiles
        for movie in ([new] + new.more.compactMap(\.media) + Array(new.fills.values)).map(\.movie) {
            for url in SceneFile.allScreenURLs(for: movie) { screenOwners[url.lastPathComponent] = movie.lastPathComponent }
        }
        media = new
        checkKeys()
    }

    func setGuests(_ guests: [String: EditMedia]) { media?.guests = guests }
    func setSaid(_ words: [Word]) { media?.said = words }
    func addFootage(_ new: [String: EditMedia]) {
        guard !new.isEmpty else { return }
        media?.fills.merge(new) { $1 }
        Task { await loadPartPictures() }
    }

    func setLayers(_ layers: [String: LayerMedia]) { media?.layers = layers }

    /// The room made ready for this take, from `prepareRoom`. Plays and exports from the next build on.
    func useRoom(_ look: RoomLook?) {
        guard media != nil, !closed else { return }
        let was = media?.room(timeline) != nil
        media?.room = look
        if was || media?.room(timeline) != nil { rebuild() }
    }

    var selectedBlur: Blur? { if case let .blur(id)? = selection { return timeline.blur(id) } else { return nil } }

    func startBlur(_ shape: Blur.Shape) {
        guard frameSize != .zero else { return }
        pause()
        if original { toggleOriginal() }
        clearSelection()
        waitForMove()
        blurTool = shape
    }

    private func stopDrawing() {
        blurTool = nil
        blurCorners = []
        live.hide()
    }

    /// From here, for a few seconds.
    private func newBlur(_ make: (Double, Double) -> Blur) {
        stopDrawing()
        let start = max(0, min(head.recorded, length - 0.5))
        let blur = make(start, min(length, start + 5))
        change("Masking") { $0.blurs = $0.hidden + [blur] }
        showLive()
        hideLive()
        selection = .blur(blur.id)
    }

    func addBlur(_ shape: Blur.Shape, _ box: Blur.Box) {
        guard box.width > 0.005, box.height > 0.005 else { return }
        newBlur { Blur(shape, box: box, from: $0, to: $1) }
    }

    func finishDrawing() {
        let corners = blurCorners
        guard corners.count > 2 else { return stopDrawing() }
        newBlur { Blur(drawn: corners, from: $0, to: $1) }
    }

    /// Shows a new blur while it is being drawn.
    func tryBlur(_ blur: Blur) { showLive(with: [blur]) }

    func duplicateBlur(_ id: UUID) {
        pause()
        var new: UUID?
        change("Duplicate Masking") { t in
            // The copy is for moving by hand, so it is made from what is seen here.
            var one = t
            ownMask(id, in: &one)
            new = one.duplicateBlur(id)
            if let copy = new.flatMap({ one.blur($0) }) { t.blurs = t.hidden + [copy] }
        }
        if let new { selection = .blur(new) }
    }

    func deleteBlur(_ id: UUID) {
        selection = .blur(id)
        deleteSelection()
    }

    /// The mouse is over a blur, so it may be dragged soon.
    func prepareLive() {
        guard let media, !playing, !original, frameSize != .zero, !pieces.isEmpty else { return }
        live.prepare(media, timeline, pieces, at: place, area: blurArea)
    }

    private func showLive(with more: [Blur] = []) {
        guard !original, frameSize != .zero else { return }
        prepareLive()
        live.show(masksNow + more.map { ($0, nil) }, at: head.recorded)
    }

    /// Once the video shows the same thing.
    private func hideLive() {
        guard let item = player.currentItem else { return live.hide() }
        Task { [weak self] in
            for _ in 0..<40 where item.status == .unknown || self?.seeking == true { try? await Task.sleep(for: .milliseconds(50)) }
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, self.dragStart == nil, self.player.currentItem === item else { return }
            self.live.hide()
        }
    }

    func changeBlur(_ id: UUID, _ body: (inout Blur) -> Void) { change("Change Masking") { $0.changeBlur(id, body) } }

    func endBlur(_ id: UUID, start: Bool) {
        let t = head.recorded
        changeBlur(id) { $0.moveEnd(start: start, to: t, in: length) }
    }

    // MARK: Notes

    func note(_ id: UUID) -> Note? { timeline.notes?.first { $0.id == id } }
    var selectedNote: Note? { if case let .note(id)? = selection { return note(id) } else { return nil } }

    static func with(note id: UUID, in t: inout Timeline, _ body: (inout Note) -> Void) {
        guard let i = t.notes?.firstIndex(where: { $0.id == id }) else { return }
        body(&t.notes![i])
    }

    /// Starts a new note, centred here (shares of the frame), from the playhead now. Playback waits while it is typed.
    func addNote(x: Double = 0.5, y: Double = 0.5, playing was: Bool? = nil, view: Double? = nil) {
        guard frameSize != .zero, !original, typing == nil, blurTool == nil else { return }
        let start = max(0, min(view.map { recorded(at: $0) } ?? head.recorded, length))
        resumes = was ?? playing
        pause()
        if let view { scrub(to: view) }
        typing = Note.new(at: start, x: x, y: y, beside: timeline.notes ?? [])
        typingNew = true
        selection = nil
    }

    func editNote(_ id: UUID) {
        guard typing == nil, let n = note(id) else { return }
        resumes = playing
        pause()
        typing = n
        typingNew = false
        selection = .note(id)
    }

    /// Enter, or clicking away. Words make a new note. Nothing makes none.
    /// `height` is how tall the box had to be for the words, as a share of the frame.
    func finishNote(_ text: String, height: Double? = nil) {
        guard var n = typing else { return }
        typing = nil
        typingFrom = nil
        notedAt = Date()
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Its tag and style say it all.
        if words.isEmpty, typingNew, n.isTransition { words = n.look.name }
        if typingNew {
            if !words.isEmpty {
                n.text = words
                n.fit(height: height)
                change("Note") { $0.notes = ($0.notes ?? []) + [n] }
                selection = .note(n.id)
            }
        } else if let was = note(n.id) {
            let now = words.isEmpty ? was.text : words
            let moved = [n.x, n.y, n.width, n.height] != [was.x, was.y, was.width, was.height] || n.sized != was.sized
            let tall = !was.sized && height.map { $0 > was.height + 0.0005 } ?? false
            if now != was.text || n.tag != was.tag || n.placement != was.placement || n.link != was.link || n.transition != was.transition || tall || moved {
                changeNote(n.id, "Change Note") {
                    $0.text = now
                    $0.tag = n.tag
                    $0.placement = n.placement
                    $0.transition = n.transition
                    $0.link = n.link
                    $0.take(box: n)
                    $0.fit(height: height)
                }
            }
        }
        resume()
    }

    func cancelNote() {
        guard typing != nil else { return }
        typing = nil
        typingFrom = nil
        notedAt = Date()
        resume()
    }

    private func resume() {
        if resumes, !playing { togglePlay() }
        resumes = false
    }

    func changeNote(_ id: UUID, _ name: String = "Change Note", _ body: (inout Note) -> Void) {
        change(name) { Self.with(note: id, in: &$0, body) }
    }

    /// Playing goes on while a note is dragged.
    func dragNote(_ id: UUID, _ body: (inout Note) -> Void) {
        // One being typed moves with its words, and is kept with them as one step.
        if let now = typing, now.id == id {
            let from = typingFrom ?? now
            typingFrom = from
            // Only the box is the drag's: a tag picked meanwhile stays.
            var new = from
            body(&new)
            typing?.take(box: new)
        } else {
            drag(pausing: false) { Self.with(note: id, in: &$0, body) }
        }
    }

    func endNoteDrag(_ name: String) {
        typingFrom = nil
        endDrag(name)
    }

    func tell(_ text: String) {
        told = text
        onSay?(text)
    }

    /// Just after it starts, it was a mistake and it goes. Later, it stops at the playhead and stays. Playing goes on.
    @discardableResult func endNote(_ id: UUID) -> Bool {
        guard let n = note(id) else { return false }
        let t = head.recorded
        if t <= n.start + 0.5 {
            deleteNote(id)
        } else {
            changeNote(id, "End Note") { $0.end = min(t, length) }
            tell("Note ends here. Right-click it to delete it.")
        }
        return true
    }

    /// The notes showing now.
    var showing: [Note] { (timeline.notes ?? []).filter { $0.shows(at: head.recorded) } }

    /// Every note that shows now stops here, as one undo step.
    func clearScreen() {
        let t = head.recorded, ids = Set(showing.map(\.id))
        guard !ids.isEmpty else { return }
        change("Clear Screen") { tl in for id in ids { Self.with(note: id, in: &tl) { if t > $0.start { $0.end = min(t, length) } } } }
    }

    func deleteNote(_ id: UUID) {
        if selection == .note(id) { selection = nil }
        change("Remove Note") {
            $0.notes?.removeAll { $0.id == id }
            if $0.notes?.isEmpty == true { $0.notes = nil }
        }
    }

    /// A note being typed has its tag kept with the words, as one step.
    func tagNote(_ id: UUID, _ tag: Note.Tag?) {
        if typing?.id == id { typing?.tag = tag } else { changeNote(id, "Tag Note") { $0.tag = tag } }
    }

    /// Where on the screen the picture goes. nil: whoever edits decides. A note being typed keeps it with the words, as one step.
    func placeNote(_ id: UUID, _ placement: Note.Placement?) {
        if typing?.id == id { typing?.placement = placement } else { changeNote(id, "Place Note") { $0.placement = placement } }
    }

    /// Which transition a Transition note asks for.
    func styleNote(_ id: UUID, _ style: FilmTransition) {
        if typing?.id == id { typing?.transition = style } else { changeNote(id, "Change Transition") { $0.transition = style } }
    }

    /// The app makes these itself, so they are exactly as long as their notes: nothing to guess, and no job. One undo brings the notes back.
    @discardableResult func useTransitions(_ ids: [UUID]) -> [UUID] {
        let new = ids.compactMap { note($0)?.transitionLayer(in: length) }
        guard !new.isEmpty else { return [] }
        change(new.count == 1 ? "Add Transition" : "Add Transitions") { $0.addLayers(new) }
        if new.count == 1 { selectLayer(new[0].id) }
        return new.compactMap(\.note)
    }

    /// Opens the small field for the note's link, with the note on the picture and selected.
    func editLink(_ id: UUID) {
        guard note(id) != nil || typing?.id == id else { return }
        if let n = note(id), !n.shows(at: head.recorded) { seek(n.start) }
        selection = .note(id)
        linkNote = id
    }

    func closeLink() { linkNote = nil }

    /// Sets the link from what was typed. Blank takes it off. Gives false, and changes nothing, if it is not a web address.
    @discardableResult func setLink(_ id: UUID, _ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = trimmed.isEmpty ? nil : Note.web(trimmed)
        guard trimmed.isEmpty || link != nil else { return false }
        if typing?.id == id { typing?.link = link } else if note(id)?.link != link { changeNote(id, link == nil ? "Remove Link" : "Link Note") { $0.link = link } }
        if linkNote == id { linkNote = nil }
        return true
    }

    /// Not at the note's very start, or a note of no length would be left.
    func canEndNoteHere(_ id: UUID) -> Bool {
        guard let n = note(id) else { return false }
        let t = head.recorded
        return t > n.start + 0.05 && t < (n.end ?? length)
    }

    /// Ends it at the playhead and keeps it. Never removes it, unlike X right after it starts.
    func endNoteHere(_ id: UUID) {
        guard canEndNoteHere(id) else { return }
        let t = head.recorded
        changeNote(id, "End Note") { $0.end = t }
    }

    /// A copy from the playhead, a little to the side, selected. The same words, tag, size and length.
    func duplicateNote(_ id: UUID) {
        guard var n = note(id) else { return }
        let was = n, last = max(0, length - 0.5)
        n.id = UUID()
        n.start = min(max(head.recorded, 0), last)
        if let end = was.end { n.end = min(max(n.start + (end - was.start), n.start + 0.1), max(length, n.start + 0.1)) }
        n.x = n.x + 0.03 > 1 - n.width ? max(0, n.x - 0.03) : n.x + 0.03
        n.y = n.y + 0.03 > 1 - n.height ? max(0, n.y - 0.03) : n.y + 0.03
        change("Duplicate Note") { $0.notes = ($0.notes ?? []) + [n] }
        selection = .note(n.id)
    }

    // MARK: Notes for the whole video

    /// What the page shows: this take's own words, or the template's.
    var generalText: String { kits.kit.generalText(timeline.generalNotes) }
    var hasOwnGeneral: Bool { timeline.generalNotes != nil }

    /// When the page opens, and after anything that changes the words from outside, such as undo.
    func syncGeneral() {
        guard generalBefore == nil else { return }
        general.own = hasOwnGeneral
        general.text = generalText
    }

    /// Every change to the words. The first one makes them this take's own copy. The text is saved a moment after the last key, and the whole session is one undo step.
    func typeGeneral(_ new: String) {
        guard new != general.text else { return }
        if generalBefore == nil { generalBefore = timeline }
        general.text = new
        general.own = true
        generalSaving?.cancel()
        generalSaving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.saveGeneral()
        }
    }

    /// What was typed so far goes to the file. Not an undo step yet.
    private func saveGeneral() {
        guard generalBefore != nil, timeline.generalNotes != general.text else { return }
        timeline.generalNotes = general.text
        save()
    }

    /// The typing is over: the page closed, another take opened, the editor closed or the app is quitting. Nothing typed is lost.
    func endGeneral() {
        generalSaving?.cancel()
        generalSaving = nil
        guard let before = generalBefore else { return }
        generalBefore = nil
        var new = timeline
        // Typed back to the template's own words: still none of its own.
        new.generalNotes = before.generalNotes == nil && general.text == kits.kit.templateText ? nil : general.text
        commit("General Notes", from: before, to: new)
        if timeline.generalNotes != new.generalNotes {
            timeline.generalNotes = new.generalNotes
            save()
        }
        general.own = hasOwnGeneral
    }

    /// Back to the template: this take has no words of its own. One undo step.
    func startOverGeneral() {
        endGeneral()
        guard hasOwnGeneral else { return }
        change("Start Over from Template") { $0.generalNotes = nil }
        syncGeneral()
    }

    func openGeneral() {
        syncGeneral()
        showGeneral = true
    }

    // MARK: The timeline on screen

    /// In the timeline's time.
    /// `row`: the click was on the Picture or the Voice row. A stretch that row's own split made is then picked alone.
    func select(view v: Double, row: Timeline.Track? = nil) {
        if let row, let r = rowStretch(row, at: v) {
            wordPick = nil
            selection = row == .voice ? .voice(r) : .picture(r)
        } else if let part = axis.inside(v)?.part {
            wordPick = nil
            selection = .cut(part.id)
        } else {
            select(at: axis.time(v))
        }
    }

    func select(at t: Double) {
        wordPick = nil
        if let cut = timeline.cuts.last(where: { $0.on && $0.gone != true && t >= $0.start && t < $0.end }) {
            selection = .cut(cut.id)
        } else {
            selection = clips.first { $0.contains(t) }.map { .clip($0) }
        }
    }

    func edge(near t: Double, tolerance: Double) -> (id: UUID, start: Bool)? {
        for cut in timeline.cuts.reversed() where cut.on && cut.gone != true && cut.fill == nil && !hidesCuts {
            if abs(cut.start - t) <= tolerance { return (cut.id, true) }
            if abs(cut.end - t) <= tolerance { return (cut.id, false) }
        }
        return nil
    }

    func dragEdge(_ id: UUID, start: Bool, to t: Double) {
        drag { $0.moveEdge(of: id, start: start, to: t, in: length) }
    }

    /// Shows a change while the mouse moves. `endDrag` makes it real, as one undo.
    func drag(pausing: Bool = true, _ body: (inout Timeline) -> Void) {
        if dragStart == nil { dragStart = timeline; if pausing { pause() } }
        guard var new = dragStart else { return }
        body(&new)
        timeline = new
        if new.blurs != dragStart?.blurs { showLive() }
    }

    func endDrag(_ name: String) {
        guard let before = dragStart else { return }
        dragStart = nil
        held = nil
        scroll(to: left)
        guard before != timeline else { return live.hide() }
        commit(name, from: before, to: timeline)
        hideLive()
    }

    /// A mask changed on the picture. The rows below stay as they were until it ends: one more would make the picture smaller under the mouse.
    func dragMask(_ body: (inout Timeline) -> Void) {
        onPicture = true
        drag(body)
    }
    var maskRows: [(blur: Blur, row: Int)] { (onPicture ? dragStart ?? timeline : timeline).blurRows }

    func endMaskDrag() {
        onPicture = false
        let divided = dragStart.map { $0.hidden.count < timeline.hidden.count } ?? false
        endDrag("Move Masking")
        if divided { tell("Only this mask changed, in this part. Everything else stays covered.") }
    }

    var mostZoom: Double { max(1, span / 2) }

    func setZoom(_ new: Double, around t: Double? = nil) {
        let axis = axis, total = span
        guard total > 0 else { return }
        let anchor = t ?? axis.view(head.time) + head.inside
        let place = (anchor - left) / (total / zoom)
        zoom = min(max(new, 1), mostZoom)
        scroll(to: anchor - min(max(place, 0), 1) * total / zoom)
    }

    /// `left` and these are in the timeline's time, where what was deleted takes none.
    func scroll(to v: Double) {
        let total = axis.total
        let new = min(max(0, v), max(0, total - total / zoom))
        if new != left { left = new }
    }

    private func follow() {
        let axis = axis, v = axis.view(head.time) + head.inside
        if v < left || v > left + axis.total / zoom { scroll(to: v) }
    }

    func clearSelection() {
        selection = nil
        wordPick = nil
        cutIn = nil
        stopDrawing()
    }
}

/// One export. Lives in the app, so it carries on after the editor closes.
@MainActor
final class ExportJob: ObservableObject {
    @Published private(set) var progress = 0.0
    @Published private(set) var done: URL?
    @Published private(set) var problem: String?
    let name: String
    var onEnd: (() -> Void)?
    private var release: (() -> Void)?
    private var afterRelease: (() -> Void)?

    /// Keeps these voice files from being pruned while this job reads them; `then` runs when it lets go.
    func hold(_ files: [URL], then: @escaping () -> Void) {
        release?()
        release = EditorModel.hold(files)
        afterRelease = then
        if !running { letGo() }
    }

    private func letGo() {
        guard let release else { return }
        self.release = nil
        release()
        afterRelease?()
        afterRelease = nil
    }
    /// Something to do with the finished video before the job counts as done, such as making pictures from it. Cancelling the job cancels it.
    var afterwards: ((URL) async -> Void)?
    private var finishing: Task<Void, Never>?
    private var cancelled = false
    private let session: AVAssetExportSession?
    private var copying: Task<Void, Never>?
    private var timer: Timer?

    /// A raw package.
    init(_ raw: RawPackage, in folder: URL) {
        session = nil
        name = raw.name
        copying = Task {
            let work = Task.detached(priority: .userInitiated) { try raw.write(in: folder) }
            do {
                done = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            } catch is CancellationError {
                problem = "Export cancelled."
            } catch {
                problem = "Could not make the raw package: \(error.localizedDescription)"
            }
            onEnd?()
        }
    }

    /// The files as recorded, and not a finished video.
    var isRaw: Bool { session == nil }

    /// nil: no telling how far along it is.
    var part: Double? { session == nil ? nil : progress }

    var running: Bool { done == nil && problem == nil }

    init(_ session: AVAssetExportSession, name: String) {
        self.session = session
        self.name = name
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, let s = self.session { self.progress = Double(s.progress) } }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Task {
            await session.export()
            self.timer?.invalidate()
            if session.status == .completed {
                if let url = session.outputURL, let afterwards, !cancelled {
                    let task = Task { await afterwards(url) }
                    finishing = task
                    await task.value
                    finishing = nil
                }
                if cancelled { problem = "Export cancelled." } else { done = session.outputURL }
            } else {
                problem = session.status == .cancelled ? "Export cancelled."
                    : Self.isFull(session.error) ? "There isn't enough room on that disk for the video. Nothing was saved."
                    : "Export failed: \(session.error?.localizedDescription ?? "unknown reason")"
            }
            letGo()
            onEnd?()
        }
    }

    /// The disk ran out of space, however deep in the error that is said.
    nonisolated static func isFull(_ error: Error?) -> Bool {
        guard let e = error as NSError? else { return false }
        return e.domain == AVFoundationErrorDomain && e.code == AVError.diskFull.rawValue || e.domain == NSPOSIXErrorDomain && e.code == Int(ENOSPC)
            || e.domain == NSCocoaErrorDomain && e.code == NSFileWriteOutOfSpaceError || isFull(e.userInfo[NSUnderlyingErrorKey] as? Error)
    }

    func cancel() {
        cancelled = true
        session?.cancelExport()
        copying?.cancel()
        finishing?.cancel()
    }
}
