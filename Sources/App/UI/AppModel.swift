import AVFoundation
import Agents
import AppKit
import Assist
import Call
import Capture
import Combine
import Document
import Editing
import Interop
import Jobs
import Render
import SwiftUI
import Transcription
import UniformTypeIdentifiers

/// Mic level, about 20 times a second. Its own object so only the meter redraws.
@MainActor
final class MeterModel: ObservableObject {
    @Published private(set) var peak: Float = -100
    @Published private(set) var rms: Float = -100
    @Published private(set) var clipping = false
    private var clipUntil = Date.distantPast

    func update(peak: Float, rms: Float) {
        if peak >= -0.1 { clipUntil = Date().addingTimeInterval(2) }
        self.peak = peak
        self.rms = rms
        let clip = Date() < clipUntil
        if clip != clipping { clipping = clip }
    }
}

/// Time, video stats and disk, up to 10 times a second.
@MainActor
final class ClockModel: ObservableObject {
    @Published var time = 0.0
    @Published var fps = 0.0
    @Published var dropped = 0
    @Published var width = 0
    @Published var height = 0
    @Published var fileSize: Int64 = 0
    @Published var freeSpace: Int64?
    /// The take so far, for the timeline strip. Gone once the take is saved.
    @Published var take: Take?
    /// The mark that can be adjusted right now.
    @Published var selected: ClosedRange<Double>?
    @Published var bar = RecordingBar()
    @Published var place = BarPlace()
    /// The mouse is on the Scrap button.
    @Published var aiming = false
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let engine: CaptureControlling
    let prompter = PrompterModel()
    let voice: VoiceFollower
    private let live: LiveWords
    let meter = MeterModel()
    let clock = ClockModel()
    /// Plays back a new take while it is paused.
    let playback = PausedPlayback()
    /// The paused take is read and can be played.
    @Published private(set) var playbackLoaded = false
    private var playbackLoads = 0
    private var playbackLoading = false
    private var playWhenLoaded = false
    private var followingPlayback = false
    /// The camera is on, but has sent nothing for some seconds.
    @Published private(set) var noPicture = false
    private var lastFrame = Date()
    private var lastPreviewRetry = Date.distantPast
    /// The mic has sent nothing for some seconds of a take.
    @Published private(set) var noSound = false
    private var lastSound = Date()
    @Published var showCamera = false
    /// The camera and mic are on: during a take, or because someone turned them on.
    @Published private(set) var cameraOn = false
    /// Record was pressed while they were off.
    @Published private(set) var warming = false
    /// What is asked about a version of the open take.
    @Published var versionAsk: VersionAsk?
    private var warmUp: Task<Void, Never>?
    var lastUse = Date()
    private var useMonitor: Any?
    /// Whether to offer HEVC to someone on ProRes. Asked once.
    @Published var codecAsked = UserDefaults.standard.bool(forKey: "codecAsked") { didSet { UserDefaults.standard.set(codecAsked, forKey: "codecAsked") } }
    /// The camera's USB connection, in megabits a second.
    var cameraSpeed: Int? { engine.linkSpeed }
    var smallerFormat: FormatInfo? { engine.smaller }

    func reconnectCamera() {
        turnOn()
        lastFrame = Date()
        noPicture = false
        show("Reconnecting the camera")
        engine.reconnect()
    }

    func copyCameraReport() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("OpenCam \(version)\n\(engine.report)", forType: .string)
        show("Camera details copied")
    }
    let scripts = ScriptLibrary()
    /// Writes scripts for the Generate Script sheet.
    let scriptMaker: ScriptMaker
    /// The chat about the script you read from.
    let scriptChat: ScriptChatModel
    /// The chat about the open take's script. Where both are about the same script, it is one chat.
    let editorChat: EditorChat
    private var chatWatch: Set<AnyCancellable> = []
    /// Finds takes to record in a rough one.
    /// Tests give it made-up answers.
    var rough: RoughMaker
    /// What goes on once the studio has a place.
    var afterStudio: (() -> Void)?
    @Published var showGenerate = false
    /// Where should your studio live?
    @Published var showStudio = false
    /// The add-ons, once, on a Mac that never had OpenCam.
    @Published var showAddOns = false
    /// The page waits until macOS has asked about the camera and the mic.
    private var addOnsWait = false
    /// Watches for a click away from the script being edited.
    private var clicks: Any?
    let library = TakeLibrary()
    lazy var backups: BackupModel = {
        let store = NSClassFromString("XCTestCase") == nil ? UserDefaults.standard : UserDefaults(suiteName: "backup-tests-" + UUID().uuidString)!
        let model = BackupModel(defaults: store)
        model.busy = { [weak self] in
            guard let self else { return true }
            return self.mustFinish || self.state != .idle || SnippetModel.shared.isOn
        }
        return model
    }()
    /// Home, Ideas, Skills and Styles.
    let content = ContentModel()
    /// What Home gets from Jobs and the Library. `content` holds them weakly.
    var contentFeeds: [AnyObject] = []
    let jobs = JobCenter()
    let markSettings = MarkSettings()
    let reactions = ReactionModel()
    /// Tests swap it, so your own list is never touched.
    var onScreen = OnScreenModel()
    /// The take that was just recorded in the Studio, until the next one or until it is put away.
    @Published var studioTake: URL?
    /// The finished take a room's bar shows. Kept apart from `studioTake`, so putting that notice away leaves the bar's buttons.
    @Published private(set) var barTake: URL?
    let scene = SceneModel()
    let pointer = PointerRecorder()
    let chatLog = ChatRecorder()
    /// The take goes on with a whole monitor in it, and OpenCam out of the way.
    private(set) lazy var floatingControls = FloatingControls(self)
    private(set) lazy var present = PresentModel(self)
    /// Somebody is in the room and nothing is recorded.
    private(set) lazy var notRecording = NotRecording(self)
    /// The chat in its own panel, over everything while a call runs.
    private(set) lazy var floating = FloatingChat(self)
    /// The card that comes before a stream.
    private(set) lazy var invite = StreamInvite(self)
    /// A call with guests who came by link, in the Studio.
    let call = CallModel()
    /// Writes down what was said, for Copy Transcript and after a call with people.
    private(set) lazy var transcripts: TranscriptMaker = {
        let maker = TranscriptMaker()
        maker.busy = { [weak self] in self.map { $0.state != .idle || $0.warming || $0.placing } ?? false }
        maker.coming = { [weak self] in self?.call.coming($0) != nil }
        maker.now = { [weak self] in self?.library.now($0) ?? $0 }
        maker.host = { Speaker.host() }
        if NSClassFromString("XCTestCase") != nil { maker.ready = { .no } }
        return maker
    }()
    lazy var meetings = MeetingBook(transcripts)
    /// Takes whose transcript was asked for and isn't there yet.
    var transcribing: Set<String> = []
    /// Tests copy to a board of their own, and pick the file themselves.
    var transcriptBoard = NSPasteboard.general
    lazy var pickTranscriptFile: (String) -> URL? = { AppModel.savePanelForTranscript($0) }
    /// Before the speech model is downloaded: what, and how much. Tests answer it themselves.
    lazy var askForSpeechModel: (@escaping () -> Void) -> Void = { [weak self] go in
        guard let self else { return }
        if Transcriber.Ear.picked == .bark { return askForTranscripts(go) }
        leavingOut = .init(title: "Get Apple's speech model?", details: "Transcripts are made on this Mac by Apple's speech model, which macOS downloads once. Nothing you say is sent.", yes: "Download", go: go)
    }
    /// The Studio's rooms, and the one you are in.
    private(set) lazy var rooms = RoomsModel(call: call, library: library)
    private var callWatch: AnyCancellable?
    private var callDevices: AnyCancellable?
    private var callMute: AnyCancellable?
    /// The take is stopping, and the call ends when it's closed.
    var leaving: Leaving?
    // Set only after confirming discard for this take. nil room means solo Studio.
    var closingDiscard: (movie: URL, room: String?)?
    /// The question about ending the take that runs. The take goes on meanwhile.
    @Published var ending: EndQuestion? { didSet { if ending != oldValue { present.windows.sync(); floatingControls.updateQuestion() } } }
    var endingGoes: Task<Void, Never>?
    /// For tests, so a question goes away sooner.
    var endingPace = 1.0
    /// Until then, a click or a key is still the press before it. `clickGrace` is 0 in tests, which press things one after the other.
    var samePressUntil = Date.distantPast
    var clickGrace = NSClassFromString("XCTestCase") == nil ? 1.0 : 0
    /// The person said that the take may end, so quitting goes through.
    var quitsAnyway = false
    /// A test puts its own here.
    lazy var quit: () -> Void = { NSApp.terminate(nil) }
    /// OpenCam waits for the call to end, and then quits.
    @Published var closingCall = false
    /// The person won't wait for the rest of their guest's recording.
    var quitNow = false
    /// The call was ended for quitting.
    var callClosed = false
    /// Asks before something that can't be taken back. Tests answer it themselves. The words: the question, what it means, no, yes.
    lazy var confirm: (String, String, String, String, @escaping () -> Void) -> Void = { [weak self] in self?.askInWindow($0, $1, $2, $3, $4) }
    /// A question with more than two answers. Tests answer themselves.
    lazy var choose: (String, String, [String], @escaping (Int) -> Void) -> Void = { [weak self] in self?.askInWindow($0, $1, $2, $3) }

    @Published private(set) var state: EngineState = .idle {
        didSet {
            if state != .idle { backups.cancel() }
            jobs.recording(state != .idle)
            scriptChat.engine(state)
            editorChat.model.engine(state)
            if state != .idle {
                tour.cancel()
                // No script is written during a take. A cancelled one makes no file.
                scriptMaker.cancel()
            }
            // A transcript being made waits too.
            if state != .idle { transcripts.stop() }
            // A run on a rough take waits, and goes on after it.
            rough.taking(state != .idle)
            floatingControls.sync()
        }
    }
    @Published var cameras: [DeviceInfo] = []
    @Published private(set) var detectedCameras: [DeviceInfo] = []
    @Published private(set) var hiddenCameras: Set<String> = []
    /// What Camera settings can offer for this camera.
    @Published private(set) var look = CameraLook()
    @Published private(set) var mics: [DeviceInfo] = []
    @Published private(set) var cameraID: String?
    @Published private(set) var ownCard = false
    /// The second camera, and a small live picture of it while recording.
    @Published private(set) var secondID: String? { didSet { scene.soloAngle = secondID != nil } }
    @Published private(set) var secondPicture: CGImage?
    /// What the second camera is for, as picked. In a room it is another angle whatever this says.
    @Published var secondJob = CameraJob.saved
    @Published var jobCameras: [JobCamera] = []
    /// Its picture was there, and stopped.
    @Published var filmStopped = false
    var deskSetup: DeskSetup?
    @Published private(set) var noReference = false
    /// The reminder was dismissed.
    @Published var reminded = false
    let updater = Updater()
    @Published private(set) var micID: String?
    /// Something to say about the mic that records: the one chosen is away, or a better one is connected.
    @Published private(set) var micAdvice: MicAdvice?
    /// The mic in use is a camera's own, under the camera's name.
    @Published private(set) var micLikeCamera = false
    @Published private(set) var formats: [FormatInfo] = []
    @Published private(set) var format: FormatInfo?
    @Published private(set) var prepared = false
    @Published private(set) var cameraAllowed = true
    @Published private(set) var micAllowed = true
    @Published private(set) var muted = false
    @Published private(set) var cutting = false
    @Published private(set) var flash: String?
    /// Waiting for a yes to record into the take.
    @Published var asking: Over?
    @Published var askFirst = UserDefaults.standard.object(forKey: "askFirst") as? Bool ?? true {
        didSet { UserDefaults.standard.set(askFirst, forKey: "askFirst") }
    }
    /// The take open in the editor.
    @Published var edit: EditorModel?
    @Published var export: ExportJob?
    /// By take name, for takes recorded since the app opened.
    @Published private(set) var takeStatus: [String: FootageHandoff.Status] = [:]
    @Published private(set) var takeProblems: [String: String] = [:]
    /// What was started after each of them.
    private(set) var takeAfter: [String: AfterTake] = [:]
    @Published var afterTake = AfterTake.saved(UserDefaults.standard.string(forKey: "afterTake")) {
        didSet { UserDefaults.standard.set(afterTake.rawValue, forKey: "afterTake") }
    }
    /// What is on screen once a new take is stopped.
    @Published var afterStop = AfterStop.saved() {
        didSet { UserDefaults.standard.set(afterStop.rawValue, forKey: AfterStop.key) }
    }
    /// The new take that was just saved: the editor and Record say so.
    @Published var finishTake: TakeItem?
    @Published var savedTake: SavedTake?
    /// Takes being put into a project right now, so two clicks make one.
    var filing: Set<String> = []
    /// Takes go to Footage only when asked, unless this is on.
    @Published var autoFootage = UserDefaults.standard.bool(forKey: "autoFootage") {
        didSet { UserDefaults.standard.set(autoFootage, forKey: "autoFootage") }
    }
    let hasFootage = FootageHandoff.findTool() != nil
    /// The Library's rooms.
    /// A test never asks the Footage on this Mac.
    var footageRoom = NSClassFromString("XCTestCase") == nil ? LibraryModel() : LibraryModel(find: { nil }, old: { [] })
    /// Clips made by AI, and the videos that clips are in. See AppModel+Covers.
    var coverWatch: AnyCancellable?, usesWatch: AnyCancellable?
    /// Footage keeps a list of the takes, where they are. Nothing is copied.
    @Published var listInFootage = UserDefaults.standard.object(forKey: "listInFootage") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(listInFootage, forKey: "listInFootage")
            if listInFootage { listTakes() } else { stopListing() }
        }
    }
    /// By take name, for what was sent since the app opened.
    @Published var footageStatus: [String: FootageHandoff.Status] = [:]
    /// Names of takes that were sent.
    @Published var sent = Set(UserDefaults.standard.stringArray(forKey: "inFootage") ?? []) {
        didSet { UserDefaults.standard.set(sent.sorted(), forKey: "inFootage") }
    }
    /// Videos being saved in a folder of the person's choice.
    @Published var saving: Saving?
    /// Videos being copied in.
    @Published var importing: Importing?
    var importTask: Task<Void, Never>?
    @Published var showFootage = false
    /// What Footage has brought in since last time.
    @Published var newClips: [FootageClip] = []
    @Published var cameraOffer: CameraOffer?
    var skippedOffers: Set<String> = []
    var offerChecks = 0
    var watching: AnyCancellable?
    @Published var lineUp: LineUpModel?
    /// Waiting for a yes to export much less than was recorded.
    @Published var leavingOut: LeavingOut?
    /// An export that waits for the look for keys.
    @Published var keyWait: KeyWait?
    /// Tests give it one with a look of their own.
    var keyFinder = KeyFinder.shared
    /// What Claude will get, on screen until the person starts it or cancels.
    @Published var overlayBrief: OverlayBrief?
    @Published var overlayNotice: OverlayNotice?
    /// The take whose separate tracks are on screen, and the save that runs or ran last.
    @Published var tracksOf: TakeItem?
    @Published var trackSave: TrackSave?
    @Published var backupFolder = UserDefaults.standard.string(forKey: "backupFolder").map { URL(fileURLWithPath: $0) } {
        didSet { UserDefaults.standard.set(backupFolder?.path, forKey: "backupFolder") }
    }
    @Published var afterCommand = UserDefaults.standard.string(forKey: "afterCommand") ?? "" {
        didSet { UserDefaults.standard.set(afterCommand, forKey: "afterCommand") }
    }
    @Published private(set) var lowDisk = false
    @Published var problem: String?
    /// The saved take that stopped unexpectedly in the Recording room.
    @Published private(set) var interruptedMovie: URL?
    /// Another app changed the camera's picture in the middle of a take. Goes away when it is back.
    @Published var pictureNotice: String?
    /// The take's camera or mic was unplugged, and it goes on without. nil: everything is there.
    @Published var deviceNotice: String?
    /// Minutes of recording that still fit on the disk. nil: not known.
    @Published var diskLeft: Int?
    var slept: AfterSleep?, waking: Task<Void, Never>?
    /// The What's new guide, drawn over the window like the How to card.
    @Published var showWhatsNew = false
    @Published var whatsNewPage = 0
    @Published var showHelp = false {
        // The guide is drawn over the card, so it makes way.
        didSet { if showHelp { showWhatsNew = false } else { helpEntry = nil; helpSearch.query = "" } }
    }
    /// What is typed in the How to card's search.
    let helpSearch = HelpSearch()
    /// The walk around the window. Its own object: only the layer over the window reads it.
    let tour = TourModel()
    /// The How to card waits for the first tour, so it comes after it and not on top.
    private var helpAfterTour = false
    private var tourAfterStudio = false
    private var panelBeforeTour: String?
    private var overlaysBeforeTour: Bool?
    /// The entry the How to card opens at.
    @Published var helpEntry: String?
    @Published var helpOnOpen = UserDefaults.standard.object(forKey: "helpOnOpen") as? Bool ?? true {
        didSet { UserDefaults.standard.set(helpOnOpen, forKey: "helpOnOpen") }
    }
    /// The room on screen. A take open for editing stays in the Cutting room until you continue it.
    private var contentChanged: AnyCancellable?
    var jobTicks = 0
    @Published var room = AppRoom.record {
        // However a room is left, by a take, the editor or the sidebar, the Library stops playing.
        didSet {
            if room != .record { filmsAtHome = false }
            // Back on Home, the camera comes on by itself.
            if room == .home, oldValue != .home { lastUse = Date(); wakeAtHomeSoon() }
            // From Home, recording is on your own.
            if room.films { studio = room } else if room == .home { studio = .record }
            if let place = page.place { footageRoom.show(place) } else if footageRoom.shown != nil { footageRoom.leave() }
            if oldValue == .home, room != .home, !room.films { restCamera() }
            // Their Stop button went with the Studio.
            if room != .podcast, !isTaking { onScreen.stopSounds() }
            if room.films, !oldValue.films { rooms.reload() }
            watchDoors()
        }
    }
    /// The take on screen was started with Home's Record, and Home stays where it is while it runs. `room` is `.record`, so
    /// keys, saving and all that asks whether the recorder is on work as they do there.
    @Published private(set) var filmsAtHome = false
    /// The room with the camera that was used last: Record or Podcast.
    private(set) var studio = AppRoom.record { didSet { scene.podcast = inPodcast; syncJob() } }
    /// What is recorded now is for two people: the Studio, or a part that goes into a podcast.
    var inPodcast: Bool { over.map { $0.take.podcast } ?? (studio == .podcast) }
    /// Where a take is recorded from here: the room you are in, or else by yourself. The Studio with nobody in it is the same page.
    private var cameraRoom: AppRoom { studio == .podcast && rooms.here == nil && over == nil ? .record : studio }
    /// The Cutting room's takes are on screen.
    var showTakes: Bool {
        get { page == .cutting && (looking != nil || edit == nil && over == nil) }
        set {
            if !newValue { room = cameraRoom } else if edit == nil, over == nil, !isTaking, !warming { go(.cutting) }
        }
    }
    /// A room without the camera is on screen, and no take is open.
    private var elsewhere: Bool { looking != nil || !room.films && edit == nil && over == nil }
    /// Another page is on screen while a take runs, or while you are still in a room: it is only looked at. The take, the room and
    /// the call stay where they are, and `room` is still theirs. nil: the page is `room`'s own.
    @Published var looking: AppRoom? {
        didSet {
            guard looking != oldValue else { return }
            floatingControls.sync()
            footageRoom.player.quiet = looking != nil
            if let place = page.place { footageRoom.show(place) } else if footageRoom.shown != nil { footageRoom.leave() }
        }
    }
    /// The page on screen.
    var page: AppRoom { looking ?? room }
    @Published var codec = VideoCodecChoice(rawValue: UserDefaults.standard.string(forKey: "codec") ?? "") ?? .hevc {
        didSet { UserDefaults.standard.set(codec.rawValue, forKey: "codec") }
    }
    /// How big finished videos are, for every way to make one.
    @Published var exportSize = ExportSize.saved(.standard) { didSet { exportSize.save(.standard) } }

    /// The next recording goes into an earlier take.
    struct Over: Equatable {
        enum Kind {
            /// In place of as much as was recorded.
            case from
            /// Added, with nothing removed.
            case insert
            /// Added at the end.
            case more

            /// What undo calls it.
            var name: String {
                switch self {
                case .from: return "Record Over"
                case .insert: return "Insert"
                case .more: return "Continue Recording"
                }
            }
        }

        let take: TakeItem
        /// Where it starts, in the recording.
        let start: Double
        var kind = Kind.from
        /// For an insert, the part it goes into.
        var cut: UUID?
        /// How far into that part.
        var inside = 0.0
        /// Where it starts, in the cut video and on the timeline.
        var place: Double?
        var shown = 0.0

        var question: String { kind == .insert ? "Do you want to insert a new part here?" : "Do you want to record over this point in the video?" }
        var details: String {
            kind == .insert ? "It goes in at \(clockText(shown)). Nothing is removed."
                : "It starts at \(clockText(shown)) and replaces the video for as long as you record. Undo brings the old part back."
        }
    }
    @Published private(set) var over: Over? {
        didSet {
            if over != nil { tour.cancel() }
            if over == nil {
                countdown?.cancel()
                countdown = nil
                count = nil
                dropOver = false
                edit?.stopGrowing()
                if oldValue?.kind == .more {
                    if voice.isOn { voice.toggle() }
                    room = .cutting
                }
            }
            scene.podcast = inPodcast
            syncJob()
            // A part for a two person take is done, and there is no room to be in.
            if over == nil, oldValue != nil { followRoomSoon() }
        }
    }
    /// 3, 2, 1 before recording into a take.
    @Published private(set) var count: Int?
    @Published private(set) var countdown: Task<Void, Never>?
    var startingContinuation: Bool { over?.kind == .more && countdown != nil }
    /// Esc during a recording into a take.
    var dropOver = false
    /// A new recording is being put into its take.
    @Published private(set) var placing = false
    /// An AI program asked for a recording, and this counts down to it.
    @Published var asked: Asked?
    /// What it called the next take.
    var askedTitle: String?
    /// The editable name of the next new take. A suggestion is shown until the person types a title.
    @Published var nextTakeTitle = ""

    var suggestedTakeTitle: String {
        let titles = library.takes.filter { $0.project == library.current }.map(\.title)
        return Self.nextTakeName(titles)
    }

    nonisolated static func nextTakeName(_ titles: [String]) -> String {
        let numbered = titles.compactMap { title -> Int? in
            guard title.hasPrefix("Take ") else { return nil }
            guard let number = Int(title.dropFirst(5)), number < Int.max else { return nil }
            return number
        }
        return "Take \(max(titles.count, numbered.max() ?? 0) + 1)"
    }

    var recordingTitle: String {
        if let askedTitle { return askedTitle }
        let custom = nextTakeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? suggestedTakeTitle : String(custom.prefix(120))
    }
    /// The movie being recorded, until it's closed.
    var liveMovie: URL? { active?.files.movie }
    private var requestTimer: Timer?
    /// The one camera picture. Only its parent view changes, so the camera is never disturbed.
    lazy var preview = PreviewNSView(model: self)

    weak var window: NSWindow? {
        didSet {
            full.use(window)
            if let window { hadWindow = true; windowKeeper.keep(window) }
            if window !== oldValue, isTaking { floatingControls.sync() }
        }
    }
    /// While a take runs, closing the window only hides it.
    private(set) lazy var windowKeeper = WindowKeeper(self)
    /// It is hidden like that now.
    @Published var windowAway = false { didSet { floatingControls.sync() } }
    /// The app can go on without its window, for screen recordings. Then nobody sees the camera's picture.
    private var hadWindow = false
    /// The live picture filling the display.
    let full = FullPicture()
    private var leavesFull: AnyCancellable?

    /// The take being recorded, from Record until its files are closed.
    private struct Active {
        let files: TakeFiles
        let session: TakeSession
        let writer: TakeFileWriter
        /// On the disk until the take is saved, so the next start can finish it if this one can't.
        let note: LiveNote?
        var lastSave = Date()
        /// When it was paused. nil: it runs.
        var pausedAt: Date?
    }

    /// Low on space: said while you record, and guests' pieces stop coming to this disk.
    nonisolated static let warnBytes: Int64 = 10_000_000_000
    nonisolated static let stopBytes: Int64 = 2_000_000_000

    let handoff = FootageHandoff()
    /// Queues of their own: a long transcript never holds up a copy, or the next take being listed.
    let lister = FootageHandoff()
    let describer = FootageHandoff()
    var listed: [String]?
    var listing = false
    var describing = false
    var describeAgain = false
    private var active: Active?
    /// A take is open: recording, paused or being closed.
    var hasTake: Bool { active != nil }
    /// Being typed on the live picture.
    @Published private(set) var typingNote: TakeNoteDraft?
    /// Written on the picture of the take being recorded, in its time. One without an end is still on.
    @Published private(set) var liveNotes: [Note] = []
    private var clockTimer: Timer?
    private var diskTimer: Timer?
    private var noteTimer: Timer?
    private var keyMonitor: Any?
    private var peekMonitor: Any?
    private var flashCount = 0
    private var selection: MarkRef?
    private var selectedUntil = Date.distantPast
    /// The person clicked or dragged the selected mark. Only then does it stay while paused, for Delete.
    private var selectionClicked = false
    private var drag: (ref: MarkRef, part: MarkPart, grab: Double, start: Double)?
    private var awake: NSObjectProtocol?
    var editAfter = false
    /// Start the next take as soon as this one is closed.
    var recordAfter = false
    /// This take goes to the Trash when it is closed.
    var throwAway = false
    /// What stopped the take, when it wasn't the person and nothing broke.
    private var cutShort: String?
    /// What was just put in the Trash.
    @Published private(set) var trashed: Trashed?

    struct Trashed {
        let id = UUID()
        let message: String
        let moved: [TakeLibrary.Moved]
        /// What Footage still has.
        var copies: [URL] = []
        /// What Footage puts its own copies back with.
        var receipt: String?
        /// Moved to another project, and not to the Trash.
        var elsewhere = false
        /// What else Move back takes back.
        var filed: Filed?
        /// The How to entry about it.
        var help = "Trash a take"
    }

    /// Takes that are selected in the list, to do something with all of them.
    @Published private(set) var picked: Set<String> = []
    private var pickedFrom: String?
    /// The one the arrow keys are at. The list scrolls to it.
    @Published private(set) var lastPicked: String?
    /// How many takes are in a row of the Cutting room now.
    var gridColumns = 1
    /// About to go to the Trash, when the person says yes.
    @Published var trashing: Trashing?
    /// Footage is checking copies that go to the Trash.
    var erasing = false

    struct Trashing {
        let takes: [TakeItem]
        let question: String, details: String
        /// The whole project goes.
        var project: String?
        /// What Footage has of them.
        var copies: [Everywhere.Copy] = []
        var bytes: Int64 = 0
    }
    private var lastMove = Date.distantPast
    private var whenFinished: (() -> Void)?

    /// The app has one. Tests make their own, with a camera that isn't real.
    init(engine: CaptureControlling = CaptureEngine(), chats: ScriptChatModel.Source? = nil) {
        self.engine = engine
        let chats = chats ?? .live(), talks = ScriptTalks()
        scriptChat = ScriptChatModel(source: chats, talks: talks)
        editorChat = EditorChat(source: chats, talks: talks)
        voice = VoiceFollower(prompter: prompter)
        live = LiveWords { [engine = engine] in engine.fileTime?.seconds }
        scriptMaker = ScriptMaker(source: .live(folder: { [scripts] in scripts.folder }))
        rough = RoughMaker(source: .live(folder: { [scripts] in scripts.folder }, library: library, store: { [content] in content.store }))
        scriptChat.watch(prompter)
        scriptChat.change = { [weak self] in try self?.changeScript($0) }
        editorChat.change = { [weak self] in try self?.changeScript(at: $0, $1) }
        $edit.sink { [weak self] now in MainActor.assumeIsolated { self?.editorChat.follow(now) } }.store(in: &chatWatch)
        // The script was changed in Record, and the take's may be the same one.
        prompter.$script.dropFirst().sink { [weak self] _ in MainActor.assumeIsolated { self?.editorChat.readIfShown() } }.store(in: &chatWatch)
        // Starts the first check of what AI is connected, so the first run after launch knows.
        _ = AIConnections.shared
        engine.delegate = self
        rough.ended = { [weak self] in self?.roughEnded($0, $1) }
        jobs.liveEdit = { [weak self] movie, folder, layers in
            guard let self, let edit, edit.take.movie.resolvingSymlinksInPath() == movie.resolvingSymlinksInPath(), active == nil, !exporting,
                  jobs.engine?.acceptsLiveEdit(folder) == true,
                  jobs.isOn, jobs.canEditDirectly else { throw JobTrouble("Open the original take and check editing permissions.") }
            return try edit.applyLive(layers, folder: folder)
        }
        jobs.stopRun = { [rough] in rough.stop($0) }
        full.holds = { [weak self] in self?.keepsButtons ?? false }
        // Published values are sent just before they change, so look once they have.
        leavesFull = Publishers.CombineLatest3($room, $over, $edit).receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.recording { self.full.leave() } }
        }
        engine.audioBufferTap = { [voice, live] in voice.append($0); live.append($0) }
        engine.pictureTap = { [weak self] image, t in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.addPicture(image, t) } }
        }
        if let camera = engine as? CaptureEngine {
            camera.onPictureChange = { [weak self] text in DispatchQueue.main.async { MainActor.assumeIsolated { self?.pictureNotice = text } } }
            camera.onDevices = { [weak self] missing, back in DispatchQueue.main.async { MainActor.assumeIsolated { self?.devicesOfTake(missing, back) } } }
            camera.onTurned = { [weak self] text in DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(text) } } }
            camera.onSecondProblem = { [weak self] why in DispatchQueue.main.async { MainActor.assumeIsolated { self?.problem = why } } }
            camera.secondPicture = { [weak self, weak camera] image in
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    guard let self, self.cameraOn, !self.cameraUnseen, let id = self.secondID, self.cameras.contains(where: { $0.id == id }) else { return }
                    self.secondPicture = FilmedPicture.image(image, self.scene.filmed)
                    if camera?.secondOn == true, camera?.secondJob.kind == nil { self.scene.secondChanged(CGSize(width: image.width, height: image.height)) }
                } }
            }
        }
        wireFilm()
        prompter.onMove = { [weak self] from, to, how in self?.prompterMoved(from, to, how) }
        // While the paused take plays back, the mic hears it, not a line being read.
        playback.onPlaying = { [voice] playing in voice.hold(!Self.followsVoice(playing: playing)) }
        scene.onProblem = { [weak self] in self?.problem = $0 }
        scene.onFine = { [weak self] why in if self?.problem?.contains(why) == true { self?.problem = nil } }
        scene.time = { [weak self] in self.flatMap { $0.isTaking ? $0.engine.currentTime : nil } }
        scene.willChange = { [weak self] in self?.sceneWillChange($0) }
        scene.keepsPresenterLayout = { [weak self] in
            guard let self, self.present.isOn else { return false }
            return self.present.pinnedSource != nil || self.present.followingMe
        }
        scene.onMoved = { [weak self] in self?.sceneMoved() }
        scene.onArranged = { [weak self] in self?.findFaces() }
        scene.onPauseKey = { [weak self] in self?.pressPause() }
        wireCall()
        handoff.onStatus = { [weak self] id, status in self?.handoffChanged(id, status) }
        lister.onStatus = { [weak self] _, status in self?.listingChanged(status) }
        describer.onStatus = { [weak self] _, status in self?.describingChanged(status) }
        footageRoom.askTrashTakes = { [weak self] takes in self?.askTrash(takes) }
        footageRoom.setPosted = { [weak self] posted, takes in self?.setPosted(posted, for: takes) }
    }

    /// Called once the window (and its preview layer) exists.
    func begin() {
        guard keyMonitor == nil else { return }
        tour.panelWanted = { [weak self] in self?.tourPanel($0) }
        // Sound is offered only for a take with a voice of its own (Items shows instead), so its stop is passed over.
        tour.skipped = { [weak self] in
            guard let edit = self?.edit else { return [] }
            return edit.take.wav == nil || edit.media?.hasVoice == false ? ["sound"] : []
        }
        tour.ended = { [weak self] _ in
            guard let self, self.helpAfterTour else { return }
            self.helpAfterTour = false
            if !self.openWhatsNewIfDue() { self.showHelp = self.helpOnOpen }
        }
        // First where things go, then the way around.
        if NSClassFromString("XCTestCase") == nil, canTour, StudioPick.isDue(.standard) {
            UserDefaults.standard.set(true, forKey: StudioPick.askedKey)
            tourAfterStudio = true
            showStudio = true
        } else { addOnsThenAround() }
        startContent(atHome: !tour.isOpen && !showStudio)
        library.reload()
        jobs.use(library.root)
        footageRoom.follow { [weak self] in self?.isRecordingNow ?? true }
        followCovers()
        finishCutShort()
        checkFootage()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lastUse = Date()
                self?.wakeAtHome()
                // Takes that were moved or thrown away in Finder go from the list.
                self?.library.reload()
                self?.checkFootage()
                self?.checkCameraFiles()
                self?.editorChat.readIfShown()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkCameraFiles(); self?.finishCutShort() }
        }
        watching = library.$takes.receive(on: RunLoop.main).sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.checkCameraFiles()
                self.listTakes()
                self.footageRoom.use(self.library.takes)
                self.meetings.load(self.library.everyTake.filter(\.hasMeeting).map(\.movie))
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) == true } ? nil : event
        }
        peekMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
            if event.charactersIgnoringModifiers == "\\" { MainActor.assumeIsolated { self?.edit?.peek(false); self?.edit?.peekSound(false, key: nil) } }
            return event
        }
        diskTimer = repeating(3) { [weak self] in self?.checkDisk() }
        requestTimer = repeating(0.5) { [weak self] in self?.takeRequests(); self?.edit?.checkPeek(); self?.edit?.checkSoundPeek() }
        noteTimer = repeating(2) { [weak self] in self?.takeNotes(); self?.checkCamera(); self?.wakeAtHome(); self?.showWaitingArrivals(); self?.lookAtJobs() }
        useMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.lastUse = Date()
                // Back in front of the Mac, after it rested.
                self?.wakeAtHome()
            }
            return event
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.goingToSleep()
                self?.restCamera(asked: true)
                // After the Mac wakes, it takes a move of the mouse.
                self?.lastUse = .distantPast
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.wokeUp() }
        }
        checkDisk()
        updater.isBusy = { [weak self] in self?.cantRestart ?? false }
        updater.begin()
        engine.prepare { [weak self] camera, mic in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.cameraAllowed = camera
                self.micAllowed = mic
                self.prepared = true
                self.refreshDevices()
                // The Studio was opened before the cameras were found.
                if self.room == .podcast { self.wakeForStudio() }
                self.wakeAtHome()
                self.voice.requestPermission()
                if self.addOnsWait {
                    self.addOnsWait = false
                    // Something else was opened meanwhile: the page is for the next time OpenCam opens.
                    if !self.showHelp, !self.showWhatsNew { self.addOnsThenAround() }
                }
            }
        }
    }

    // MARK: Notes from AI programs

    private func takeNotes() {
        guard active == nil else { return }
        let said = Self.takeNotes(in: AgentNote.folder, for: library.takes, open: edit, mayCut: UserDefaults.standard.object(forKey: "agentsCanCut") as? Bool ?? true) { [footageRoom] take, t in footageRoom.uses(take.name, title: take.title, t.libraryClips) }
        guard let last = said.last else { return }
        library.reload()
        say(last)
    }

    /// Only here, and never by the program that left it, is a take changed. Returns what to tell the person.
    static func takeNotes(in folder: URL, for takes: [TakeItem], open: EditorModel?, mayCut: Bool, changed: (TakeItem, Timeline) -> Void = { _, _ in }) -> [String] {
        var said: [String] = []
        for (url, note) in AgentNote.waiting(in: folder) {
            guard let note else { try? FileManager.default.removeItem(at: url); continue }
            guard let take = takes.first(where: { AgentLibrary.id($0.movie) == note.take }) else {
                // Its drive may be away, or the list isn't read yet.
                let left = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                if left.timeIntervalSinceNow < -7 * 86400 { try? FileManager.default.removeItem(at: url) }
                continue
            }
            let cut = note.apply && mayCut
            var n = 0
            // A new name isn't one of the edits, so it's saved on its own.
            if cut, let name = note.name, var edit = try? Edit.load(for: take.movie), edit.title != name {
                edit.title = name
                guard (try? edit.save(for: take.movie)) != nil else { continue }
                said.append("\(note.from) renamed \(take.title) to \(name).")
            }
            if let open, open.take.movie == take.movie {
                guard open.isSettled else { continue }
                n = open.take(note, cut: cut)
            } else {
                do {
                    var edit = try Edit.load(for: take.movie)
                    let was = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
                    var new = was
                    n = note.put(in: &new, length: take.length, cut: cut)
                    if new != was {
                        edit.step(note.step(cut: cut))
                        edit.timeline = new
                        try edit.save(for: take.movie)
                        _ = try? EditHistory.append([.init(name: note.step(cut: cut), kind: .ai)], for: take.movie)
                        changed(take, new)
                    }
                } catch { continue }
            }
            try? FileManager.default.removeItem(at: url)
            let parts = note.suggestions.count
            if n > 0, parts == 0 { said.append("\(note.from) changed \(take.title). Undo takes it back.") } else if n > 0 { said.append(cut ? "\(note.from) cut \(n) \(n == 1 ? "part" : "parts") of \(take.title). Undo brings them back." : "\(note.from) suggested \(n) \(n == 1 ? "cut" : "cuts") for \(take.title). See Items.") }
        }
        return said
    }

    private func repeating(_ seconds: Double, _ body: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: true) { _ in MainActor.assumeIsolated { body() } }
        RunLoop.main.add(timer, forMode: .common)  // keeps going while a menu is open
        return timer
    }

    // MARK: Camera on and off

    static let idleLimit = 120.0

    /// Whether the camera should go off, when there's no take.
    nonisolated static func shouldRest(editing: Bool, hidden: Bool, following: Bool, idle: Double) -> Bool {
        editing || hidden || !following && idle > idleLimit
    }

    /// The person chose to keep the camera off in this session.
    @Published private(set) var previewDeclined = false

    /// The camera and mic were turned off, and not on again.
    private var rested = false

    func turnOn() {
        previewDeclined = false
        rested = false
        // One of them at a time has the camera.
        guard !SnippetModel.shared.isOn else { return show("Your screen is being recorded. The camera comes back after that") }
        lastUse = Date()
        lastFrame = Date()
        engine.turnOn()
        refreshDevices()
    }

    /// Off in tests, unless one is about it, like `wakesAtHome`.
    var wakesToPresent = NSClassFromString("XCTestCase") == nil

    /// Presenter mode floats your face, so the camera you use comes on, or it would be black. Nothing is recorded.
    func wakeToPresent() {
        guard wakesToPresent, !cameraOn, state == .idle, cameraAllowed, ownCard || cameraID.map(cameras.map(\.id).contains) == true else { return }
        turnOn()
    }

    // MARK: Home's camera

    /// Off in tests, unless one is about it: nothing turns a camera on there by itself.
    var wakesAtHome = NSClassFromString("XCTestCase") == nil

    /// While Home is open and in sight the camera is on, by the Studio's rule. `resting`: nobody sees it, or the person is away.
    nonisolated static func shouldWakeAtHome(onHome: Bool, resting: Bool, allowed: Bool, screenRecording: Bool,
                                             chosen: String?, there: [String], on: Bool, declined: Bool) -> Bool {
        onHome && !resting && allowed && !screenRecording && shouldWake(chosen: chosen, there: there, on: on, declined: declined)
    }

    func wakeAtHome() {
        guard wakesAtHome, room == .home, !cameraOn, prepared, state == .idle, active == nil, !warming, !placing, countdown == nil else { return }
        let resting = Self.shouldRest(editing: cameraUnseen, hidden: windowHidden, following: voice.isOn || call.isOn, idle: Date().timeIntervalSince(lastUse))
        guard Self.shouldWakeAtHome(onHome: room == .home, resting: resting, allowed: cameraAllowed, screenRecording: SnippetModel.shared.isOn,
                                    chosen: cameraID, there: cameras.map(\.id), on: cameraOn, declined: previewDeclined) else { return }
        turnOn()
    }

    /// Once what is going on now is done: a take that opens closes the editor before it leaves Home.
    private func wakeAtHomeSoon() {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.wakeAtHome() } }
    }

    private var windowHidden: Bool { windowAway || NSApp?.isHidden == true || window.map { $0.isMiniaturized || !$0.isVisible } ?? hadWindow }

    /// The camera was on in the window before a screen recording used it.
    func wakeAfterSnippet() {
        guard let window, window.isVisible, !cameraUnseen, !previewDeclined else { return }
        turnOn()
    }

    func declinePreview() {
        guard state == .idle, !warming, !placing, countdown == nil else { return }
        previewDeclined = true
        restCamera(asked: true)
    }

    /// Turns the camera and mic off, unless a take needs them, or guests who see you. `asked`: you turned it off yourself, or the Mac sleeps.
    func restCamera(asked: Bool = false) {
        // Presenter mode floats your face with the window hidden.
        guard asked || !call.isLive && present.phase == .off, engine.isOn, engine.state == .idle, active == nil, !warming, !recordAfter, !placing,
              over == nil || (over?.kind == .more && countdown == nil) else { return }
        engine.turnOff()
        rested = true
        secondPicture = nil
        meter.update(peak: -100, rms: -100)
        refreshDevices()
    }

    /// Nobody sees its picture: a take is open, or another room is.
    var cameraUnseen: Bool { (!recording && (room != .home || edit != nil)) || footageRoom.shown != nil }

    private func checkCamera() {
        guard engine.isOn else { return }
        let hidden = windowHidden
        let now = Date()
        if !call.isLive, Self.shouldRest(editing: cameraUnseen, hidden: hidden, following: voice.isOn || call.isOn, idle: now.timeIntervalSince(lastUse)) {
            restCamera()
            return
        }
        if NSClassFromString("XCTestCase") == nil, state == .idle, active == nil, !warming, !placing, countdown == nil,
           !cameraUnseen, !hidden, cameraAllowed, !ownCard, noPicture, let cameraID, cameras.contains(where: { $0.id == cameraID }),
           Self.shouldRetryPreview(silent: now.timeIntervalSince(lastFrame), sinceRetry: now.timeIntervalSince(lastPreviewRetry)) {
            lastPreviewRetry = now
            engine.reconnect()
        }
    }

    /// Leave time for the engine's eight-second automatic format fallback and avoid restarting in a loop.
    nonisolated static func shouldRetryPreview(silent: Double, sinceRetry: Double) -> Bool { silent >= 12 && sinceRetry >= 16 }

    /// Returns when both send, or after some seconds. Starting then says what's wrong.
    private func waitForCamera() async {
        turnOn()
        guard !engine.isReady else { return }
        let until = Date().addingTimeInterval(8)
        while Date() < until, !Task.isCancelled, !engine.isReady, engine.isOn { try? await Task.sleep(for: .milliseconds(50)) }
        // The first pictures are dark.
        if !Task.isCancelled, engine.isReady { try? await Task.sleep(for: .milliseconds(600)) }
    }

    func stopWarming() {
        warmUp?.cancel()
        warmUp = nil
        warming = false
    }

    func isMirrored(_ camera: String?) -> Bool { !ownCard && camera.map { UserDefaults.standard.bool(forKey: "mirror:" + $0) } ?? false }

    func setMirrored(_ on: Bool) {
        guard let cameraID else { return }
        UserDefaults.standard.set(on, forKey: "mirror:" + cameraID)
        objectWillChange.send()
    }

    /// For a take in the list.
    func flip(_ take: TakeItem) {
        if let edit, edit.take.id == take.id { return edit.flip() }
        attempt {
            var edit = try Edit.load(for: take.movie)
            var new = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
            let layouts = new.scenes?[take.movie.lastPathComponent] ?? SceneFile.load(for: take.movie)?.changes ?? []
            // Cards stay where they are when their pictures are flipped.
            let screen = !SceneFile.allScreenURLs(for: take.movie).isEmpty || layouts.contains { $0.scene.arrangement != nil }
            new.flip(blurs: !screen)
            edit.step("Flip Picture")
            edit.timeline = new
            try edit.save(for: take.movie)
            _ = try? EditHistory.append([.init(name: "Flip Picture", kind: .edit)], for: take.movie)
            library.reload()
            if screen, !(new.blurs ?? []).isEmpty { problem = "The picture is flipped. Check that your blurs still hide what they should." }
            else { show(new.flipped == true ? "Picture flipped" : "Picture flipped back") }
        }
    }

    // MARK: Devices

    var isTaking: Bool { state == .recording || state == .paused }
    /// Why the camera, its size, the mic and the frame can't be changed now. nil: they can.
    var held: String? { state == .idle ? nil : "Stop recording to change." }
    var cameraName: String? { cameras.first { $0.id == cameraID }?.name }
    var micName: String? { mics.first { $0.id == micID }?.name }

    #if DEBUG
    /// For pictures of the app in tests: a made-up camera and mic, that nothing opens. nil: back to what is there.
    func pretend(_ made: (camera: DeviceInfo, format: FormatInfo, mic: DeviceInfo)?) {
        prepared = made != nil
        guard let made else { return refreshDevices() }
        (cameras, cameraID, cameraOn, noPicture, cameraAllowed) = ([made.camera], made.camera.id, true, false, true)
        (mics, micID, format, formats) = ([made.mic], made.mic.id, made.format, [made.format])
    }

    /// The same for a second camera. nil: it is connected and does nothing yet.
    func pretend(second one: JobCamera, _ job: CameraJob?, as device: DeviceInfo) {
        if !cameras.contains(where: { $0.id == one.id }) { cameras.append(device) }
        (jobCameras, secondID, secondJob) = ([one], job == nil ? nil : one.id, job ?? .angle)
    }
    #endif

    private func refreshDevices() {
        if cameraOn != engine.isOn { cameraOn = engine.isOn }
        if ownCard != engine.ownCard { ownCard = engine.ownCard }
        if noReference != engine.noReference { noReference = engine.noReference }
        let wasThere = cameraID.map { id in cameras.contains { $0.id == id } } == true
        cameras = engine.videoDevices
        // The chosen camera was plugged in.
        defer { if !wasThere, cameraID.map({ id in cameras.contains { $0.id == id } }) == true { wakeAtHomeSoon() } }
        let detected = (engine as? CaptureEngine)?.detectedVideoDevices ?? cameras
        let hidden = (engine as? CaptureEngine)?.hiddenCameras ?? []
        if detectedCameras != detected { detectedCameras = detected }
        if hiddenCameras != hidden { hiddenCameras = hidden }
        mics = engine.audioDevices
        if cameraID != engine.selectedVideoID { cameraID = engine.selectedVideoID; loadZoom() }
        refreshLook()
        let second = (engine as? CaptureEngine)?.secondID
        if secondID != second || !engine.isOn || !cameras.contains(where: { $0.id == second }) { secondPicture = nil }
        secondID = second
        if let camera = engine as? CaptureEngine {
            if camera.secondID == nil || camera.secondJob.kind != nil { scene.secondRemoved() } else if !camera.secondOn { scene.secondChanged(nil) }
        }
        syncJob()
        micID = engine.selectedAudioID
        let advice = (engine as? CaptureEngine)?.micAdvice
        if micAdvice != advice { micAdvice = advice }
        let like = (engine as? CaptureEngine)?.micLikeCamera ?? false
        if micLikeCamera != like { micLikeCamera = like }
        formats = engine.formats
        if format != engine.activeFormat { lastFrame = Date() }
        format = engine.activeFormat
    }

    /// So what is cut off a camera's picture to fit its place is never the face. Looked for once, when a layout is picked.
    private func findFaces() {
        guard let camera = engine as? CaptureEngine else { return }
        func found(_ source: CardSource) -> (CVPixelBuffer) -> Void {
            { [weak self] pixels in
                nonisolated(unsafe) let frame = pixels
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let face = Faces.find(frame) else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.scene.knows(face, in: source) } }
                }
            }
        }
        camera.nextFrame(found(.me))
        if camera.secondOn { camera.nextSecondFrame(found(.camera2)) }
    }

    /// Zoom is kept for each camera, like Mirror.
    func setZoom(_ z: Double, panX: Double? = nil, panY: Double? = nil) {
        scene.setZoom(z, panX: panX, panY: panY)
        guard let id = cameraID else { return }
        UserDefaults.standard.set([scene.zoom, scene.panX, scene.panY], forKey: "zoom:" + id)
    }

    private func loadZoom() {
        let saved = cameraID.flatMap { UserDefaults.standard.array(forKey: "zoom:" + $0) as? [Double] }
        scene.setZoom(saved?.first ?? 1, panX: saved.flatMap { $0.count > 1 ? $0[1] : nil } ?? 0, panY: saved.flatMap { $0.count > 2 ? $0[2] : nil } ?? 0)
    }

    /// Also when Camera settings opens, as Center Stage can be changed in Control Center.
    func refreshLook() {
        let now = engine.look
        if now != look { look = now }
    }

    func setCenterStage(_ on: Bool) { engine.setCenterStage(on); refreshLook() }

    /// One zoom button: the lens it needs, then the zoom into that lens's picture.
    func pickZoom(_ button: Double) {
        let pick = CameraLook.pick(button)
        if look.ultraWide, state == .idle {
            switch CameraLook.lensStep(button, crop: scene.zoom, ultraWideOn: look.ultraWideOn) {
            case .keep: break
            case .sayAgain: engine.sayLensAgain()
            case .change:
                engine.setUltraWide(pick.ultraWide)
                // The camera says so a moment later. Show it now, and check again then.
                look.ultraWideOn = pick.ultraWide
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refreshLook() }
            }
        }
        setZoom(pick.zoom)
    }
    func openVideoEffects() { CameraLook.openVideoEffects() }

    func selectCamera(_ id: String) {
        if id == Self.card { engine.setOwnCard(true, camera: nil) } else if ownCard { engine.setOwnCard(false, camera: id) } else { engine.selectVideo(id) }
        turnOn()
    }

    func showCamera(_ id: String) { (engine as? CaptureEngine)?.showCamera(id) }
    /// One that is plugged in but hidden: one click shows it again and uses it.
    func useHiddenCamera(_ id: String) {
        showCamera(id)
        choosePreviewCamera(id)
    }
    /// Why there is no camera to choose, in words.
    var noCameraText: String {
        if !detectedCameras.isEmpty { return "Click a camera to use it." }
        let away = (engine as? CaptureEngine)?.chosenCameraName.map { "\($0) isn't connected. Plug it in" } ?? "Plug one in"
        return "\(away), or bring your iPhone near. It shows up here by itself."
    }
    func hideCamera(_ id: String) { (engine as? CaptureEngine)?.hideCamera(id) }

    /// The central preview chooser and the status menu select one camera, or a pair of distinct cameras. Where you are, you stay.
    func choosePreviewCamera(_ first: String, second: String? = nil) {
        guard state == .idle, cameras.contains(where: { $0.id == first }), second != first else { return }
        selectSecond(nil)
        selectCamera(first)
        if let second, cameras.contains(where: { $0.id == second }) { selectSecond(second) }
    }

    func canSelectSecond(_ id: String?) -> Bool {
        #if DEBUG
        if !(engine is CaptureEngine), prepared, state == .idle {
            return id.map { candidate in candidate != cameraID && cameras.contains { $0.id == candidate } } ?? (secondID != nil)
        }
        #endif
        guard let camera = engine as? CaptureEngine, state == .idle || !inPodcast else { return false }
        if let id, id == cameraID { return false }
        return camera.canSelectSecond(id)
    }

    /// nil is none. The first camera stays selected.
    func selectSecond(_ id: String?) {
        guard canSelectSecond(id) else { return }
        if isTaking, id != nil {
            secondJob = .angle
            CameraJob.saved = .angle
        }
        (engine as? CaptureEngine)?.selectSecond(id)
        refreshDevices()
        if state == .idle, id != nil { turnOn() }
    }

    /// In the camera menu: the camera records to its own card.
    static let card = "own-card"
    /// "" is none.
    func selectReference(_ id: String) { engine.setOwnCard(true, camera: id); turnOn() }
    func selectMic(_ id: String) { engine.selectAudio(id) }
    /// The notice about a better mic was closed: the mic in use stays, and nothing more is said about it.
    func keepMic() { (engine as? CaptureEngine)?.keepMic() }
    func selectFormat(_ id: String?) { engine.selectFormat(id) }

    /// nil means Auto.
    var formatChoice: String? { engine.isAuto ? nil : format?.id }

    // MARK: Transport

    func record() { record(startNew: false) }

    func recordNew() { record(startNew: true) }

    private func record(startNew: Bool) {
        // Every way out without a take: Home goes back to itself, with the reason.
        defer { endHomeTakeIfNone() }
        if SnippetModel.shared.isOn {
            problem = "OpenCam is recording your screen. Stop that first, then record a take."
            return
        }
        guard engine.state == .idle, active == nil, !placing else {
            // Still closing the last one.
            if !isTaking, over == nil, !placing, active != nil || engine.state == .finishing { recordAfter = true }
            return
        }
        if let free = clock.freeSpace, free < Self.stopBytes {
            problem = "The disk is almost full. Free some space before recording."
            return
        }
        // Pressed again while the camera comes: it is on its way, and nobody means to take that back.
        if warming { return }
        if countdown != nil { return }
        if !startNew, canRecoverTake {
            recoverTake(continueRecording: true)
            return
        }
        if let over, over.kind == .more {
            guard let edit else { return }
            countDown(into: over, edit: edit)
            return
        }
        if over == nil { room = cameraRoom }
        if over == nil, !engine.isReady {
            closeEditor()
            warming = true
            warmUp = Task { [weak self] in
                await self?.waitForCamera()
                guard let self, !Task.isCancelled else { return }
                self.stopWarming()
                self.begin(over: false)
                self.endHomeTakeIfNone()
            }
            return
        }
        begin(over: over != nil)
    }

    func startHomeTake() {
        guard room == .record else { return }
        filmsAtHome = true
        record()
    }

    /// Home's take is over, or never began: Home is itself again.
    func endHomeTake() {
        guard filmsAtHome else { return }
        filmsAtHome = false
        lastUse = Date()
        room = .home
    }

    private func endHomeTakeIfNone() {
        if active == nil, !warming, !recordAfter { endHomeTake() }
    }

    /// The whole of Record, with the take still running.
    func openInRecord() { filmsAtHome = false }

    private func begin(over into: Bool) {
        guard engine.state == .idle, active == nil, into == (over != nil) else { return }
        if over != nil, !fitsOver() {
            if over?.kind != .more { over = nil }
            return
        }
        countdown?.cancel()
        countdown = nil
        count = nil
        edit?.pause()
        if over == nil { closeEditor() }
        start()
    }

    /// Whether the camera is set to the size of the take. Says so when it is not.
    private func fitsOver() -> Bool {
        if let over {
            let w = clock.width > 0 ? clock.width : format?.width ?? 0, h = clock.height > 0 ? clock.height : format?.height ?? 0
            guard over.take.width == 0 || (w == over.take.width && h == over.take.height) || isSmall(w, h) else {
                problem = "That take is \(over.take.width)x\(over.take.height) and the camera is set to \(w)x\(h). Pick the same size to continue this take."
                return false
            }
        }
        return true
    }

    /// Whether the picture is only for reference, so it's saved small. Into an older take, it has to be the size of that one.
    private func isSmall(_ w: Int, _ h: Int) -> Bool {
        guard ownCard else { return false }
        guard let over, over.take.width > 0 else { return true }
        return TakeWriter.reference(w, h) == (w: over.take.width, h: over.take.height)
    }

    private func start() {
        do {
            let small = isSmall(clock.width > 0 ? clock.width : format?.width ?? 0, clock.height > 0 ? clock.height : format?.height ?? 0)
            let codec = small ? .hevc : codec
            engine.projectFolder = over?.take.folder ?? library.folder
            let files = try engine.start(codec: codec, small: small)
            if over == nil { askedTitle = recordingTitle }
            library.live = files.baseName
            scene.start(ground: scene.ground.flatMap { withFile($0, for: files.movie) })
            scene.begin()
            let voice = inPodcast ? (engine as? CaptureEngine)?.voiceWriter(to: Guest.voiceURL(for: files.movie)) : nil
            scene.screen.begin({ SceneFile.screenURL(for: files.movie, $0) }, voice: voice) { [engine] in engine.fileTime }
            scene.beginMonitors(files.movie, pointerTime: { [engine] in
                engine.state == .recording ? engine.fileTime : nil
            }) { [engine] in engine.fileTime }
            beginPointer(files.movie)
            beginChat(files.movie)
            let script = prompter.script.map { Take.Script(path: $0.url?.path, title: $0.title, lines: $0.lines) }
            let session = TakeSession(
                info: .init(
                    startedAt: Date(), movieFile: files.movie.lastPathComponent, wavFile: files.wav.lastPathComponent,
                    width: clock.width > 0 ? clock.width : format?.width ?? 0,
                    height: clock.height > 0 ? clock.height : format?.height ?? 0,
                    fps: format?.fps ?? 0, codec: codec.jsonName, droppedFrames: 0,
                    camera: cameraName ?? "Camera", mic: micName ?? "Mic", sampleRate: 48000),
                script: script, line: prompter.currentLine, muted: engine.isMuted)
            session.podcast = inPodcast
            studioTake = nil
            livePast = []
            liveFuture = []
            liveNotes = []
            var facts = LiveFacts(movie: "", startedAt: session.info.startedAt, camera: cameraName ?? "Camera", mic: micName ?? "Mic", codec: codec.jsonName, fps: format?.fps ?? 0)
            facts.mirrored = isMirrored(cameraID)
            facts.ownCard = ownCard
            facts.title = over == nil ? askedTitle : nil
            facts.into = over?.take.title
            facts.host = (over?.take.movie).map { LiveNote.path($0, in: library.root) }
            active = Active(files: files, session: session, writer: TakeFileWriter(files), note: try? LiveNote(facts, movie: files.movie, in: library.root))
            // Guests on a call record each part of a new take. A recording that goes into an older take has none of theirs.
            if over == nil, inPodcast {
                call.takeStarted(files.baseName, movie: files.movie)
                // The engine said it was recording before this take was known here: the first part starts now.
                if engine.state == .recording { call.partStarted(files.baseName, at: 0) }
                // What is up already is there from the start.
                for item in onScreen.showing { attempt { session.show(item.id, try onScreen.layer(item, for: files.movie, in: scene.picture?.size), at: 0) } }
                // Presenting puts the window away, so it isn't made full.
                if StudioSettings.fullWhenRecording, !full.on, present.phase == .off { toggleFull() }
            }
            if engine.state == .recording { rooms.rolls(over?.take.name ?? files.baseName) }
        } catch {
            if over?.kind != .more { over = nil }
            problem = error.localizedDescription
            return
        }
        interruptedMovie = nil
        problem = nil
        showHelp = false
        showWhatsNew = false
        clearClock()
        live.start { [weak self] words in MainActor.assumeIsolated { self?.clock.bar.said = WordsToGetRight.apply(words, script: nil) } }
        Task { clock.bar.words = await Transcriber.ready(.apple) }
        awake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Recording")
        clockTimer = repeating(0.1) { [weak self] in self?.tick() }
        marksChanged()
    }


    /// Never plays back. Resuming stops playback first.
    func togglePause() {
        switch engine.state {
        case .recording: engine.pause()
        case .paused: if pausedHere { continueRecording() } else { engine.resume() }
        default: break
        }
    }

    func toggleMute() {
        engine.setMuted(!engine.isMuted)
        muted = engine.isMuted
        active?.session.setMuted(muted, at: engine.currentTime)
        if isTaking { autosave() }
    }

    private func tick() {
        guard let active, isTaking else { return }
        if call.isOn { call.tick((engine as? CaptureEngine)?.clockPair) }
        let t = engine.currentTime
        clock.time = t
        clock.take = active.session.take(at: t)
        // The playhead follows playback, and stays where it stopped.
        if playback.isPlaying || followingPlayback {
            followingPlayback = playback.isPlaying
            if clock.bar.playhead != playback.time { clock.bar.playhead = playback.time }
        }
        updateBar()
        showSelection()
        if let note = active.note, note.facts.second == nil, let second = (engine as? CaptureEngine)?.secondFile {
            note.change { $0.second = LiveNote.path(second.file, in: library.root); $0.secondOffset = second.offset; $0.secondName = second.name }
        }
        if Self.saves(active.lastSave, pausedAt: active.pausedAt) { autosave() }
    }

    /// Every 5 seconds. A pause can last for hours, or be forgotten: the last moment before it reaches its file a little after it began,
    /// so everything is put on the disk once more then, and once a minute after that. A power cut then costs nothing.
    nonisolated static func saves(_ last: Date, pausedAt: Date?, now: Date = Date()) -> Bool {
        guard let pausedAt else { return now.timeIntervalSince(last) >= 5 }
        let settled = pausedAt.addingTimeInterval(2)
        return now >= settled && last < settled || now.timeIntervalSince(last) >= 60
    }

    private func autosave() {
        guard let current = active else { return }
        active?.lastSave = Date()
        saveScene(current.files.movie)
        let files = [current.files.movie, current.files.wav] + SceneFile.allScreenURLs(for: current.files.movie) + Guest.voiceURLs(for: current.files.movie) + [(engine as? CaptureEngine)?.secondFile?.file, current.note?.url].compactMap { $0 }
        current.writer.saveSoon(current.session.take(at: engine.currentTime))
        Disk.flushSoon(files)
    }

    /// The lid was closed, say. Nothing records while the Mac sleeps, and a camera can come back as another one.
    func goingToSleep() {
        SnippetModel.shared.end("Your Mac went to sleep, so the recording was stopped there. It's saved.")
        guard isTaking, let active else { return }
        cutShort = "Your Mac went to sleep, so the take was stopped there. It's saved."
        noteSleep()
        recordAfter = false
        _ = try? active.writer.save(active.session.take(at: engine.currentTime))
        end(.sleep)
    }

    /// Takes that nothing finished, because the app or the Mac went away while recording. Finished now, as Stop would have.
    func finishCutShort() {
        guard !isTaking, !placing else { return }
        let root = library.root
        Task { await finishCutShort(in: root) }
    }

    func finishCutShort(in root: URL) async {
        let found = await Task.detached { await CutShort.find(in: root) }.value
        guard !found.isEmpty else { return }
        let missing = found.compactMap(finish)
        library.reload()
        showTakes = true
        problem = ([Self.cutShortText(found.map { ($0.take.duration, TakeLibrary.project(of: $0.movie), $0.note.facts.into) })] + missing).joined(separator: " ")
    }

    /// Returns what could not be done. The recording itself is saved either way.
    private func finish(_ one: CutShort) -> String? {
        let facts = one.note.facts, take = one.take
        problem = nil
        if facts.into == nil {
            if facts.mirrored { mirror(one.movie, take.marks, splits: take.splits, removed: take.removed) }
            SoundDefaults.apply(to: one.movie, marks: take.marks, splits: take.splits, removed: take.removed)
            if facts.ownCard { wait(for: one.movie, take.duration) }
            if let title = facts.title { name(one.movie, title) }
        }
        if let second = one.second {
            attempt {
                try second.keep(partOf: one.name, startedAt: take.startedAt, camera: facts.secondName ?? "Second camera")
                try second.attach(to: one.movie, marks: take.marks, splits: take.splits, removed: take.removed)
            }
        }
        attempt {
            guard try Guest.attach(to: one.movie, length: take.duration, marks: take.marks, splits: take.splits, removed: take.removed), take.isOfScreen else { return }
            // Beside a screen recording it's what the Mac played, not a person.
            var edit = try Edit.load(for: one.movie)
            for i in (edit.timeline?.guests ?? []).indices { edit.timeline?.guests?[i].name = SnippetModel.macSound }
            try edit.save(for: one.movie)
        }
        if facts.into == nil {
            attempt { try ReactionModel.attach(to: one.movie, take) }
            attempt { try OnScreenModel.attach(to: one.movie, take) }
        }
        let missing = problem
        takeProblems[one.name] = "Cut short. Saved up to here."
        hearTurns(one.movie)
        meetings.start(one.movie)
        sendAfter(one.movie, json: one.json)
        one.note.done()
        return missing
    }

    nonisolated static func cutShortText(_ all: [(length: Double, project: String?, into: String?)]) -> String {
        guard let one = all.first else { return "" }
        guard all.count == 1 else { return "\(all.count) recordings were cut short. Each one is saved up to where it stopped, in Takes." }
        let place = one.project ?? TakeLibrary.unsorted
        let text = "Your last recording was cut short. It's saved up to where it stopped, \(clockText(one.length)) long, in \(place)."
        return one.into.map { text + " It was going into \($0), and is a take of its own for now." } ?? text
    }

    /// The review sheet only suggests a folder for an unassigned recording of its own.
    func suggestedProject(for take: TakeItem) -> String? {
        guard take.project == nil, take.partOf == nil, !take.imported, !take.podcast else { return nil }
        if take.ofScreen { return TakeLibrary.screenFolder }
        // Screen files are already closed here, including screens removed during the take.
        // Private room calls are not broadcasts. There is no broadcast source for the Stream folder.
        let recordedScreen = SceneFile.allScreenURLs(for: take.movie).contains { screen in
            guard let facts = try? screen.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
            return facts.isRegularFile == true && (facts.fileSize ?? 0) > 0
        }
        return recordedScreen ? TakeLibrary.screenFolder : nil
    }

    private func saveScene(_ movie: URL) {
        // With a screen beside it, also when only you showed: the layouts can come later.
        let layout = scene.recordedFile
        guard !layout.isPlain || layout.pointerHistory != nil || !SceneFile.allScreenURLs(for: movie).isEmpty else { return }
        do { try layout.save(for: movie) } catch { problem = "Could not save the layout: \(error.localizedDescription)" }
    }

    private func finished(_ result: TakeResult) {
        // The take can end by itself, in the middle of a note.
        keepTakeNote()
        guard let done = active, done.files == result.files else { return }
        // The Studio says what it saved itself, and keeps its bar.
        let inStudio = inPodcast
        let notes = liveNotes
        liveNotes = []
        done.session.info = .init(
            startedAt: result.startedAt, movieFile: result.files.movie.lastPathComponent,
            wavFile: result.files.wav.lastPathComponent, width: result.width, height: result.height, fps: result.fps,
            codec: result.codec.jsonName, droppedFrames: result.droppedFrames, camera: result.cameraName,
            mic: result.micName, sampleRate: result.sampleRate)
        let take = done.session.take(at: result.durationSeconds)
        secondPicture = nil
        active = nil
        drag = nil
        selection = nil
        clock.selected = nil
        live.stop()
        clock.bar.next = nil
        clock.bar.done = nil
        clock.bar.picked = nil
        stopClock()
        cutting = false
        clock.take = take
        clock.time = result.durationSeconds

        saveScene(result.files.movie)
        pointer.finish(at: result.durationSeconds)
        chatLog.finish(at: result.durationSeconds)
        var json: URL?
        do { json = try done.writer.save(take) } catch {
            problem = "Could not write the take file: \(error.localizedDescription)"
        }
        let second = keepSecond(result, marks: take.marks, splits: take.splits, removed: take.removed)
        let waits = ownCard && !throwAway && result.durationSeconds > 0
        if isMirrored(cameraID), over == nil, !throwAway, result.durationSeconds > 0 { mirror(result.files.movie, take.marks, splits: take.splits, removed: take.removed) }
        if over == nil, !throwAway, result.durationSeconds > 0 { SoundDefaults.apply(to: result.files.movie, marks: take.marks, splits: take.splits, removed: take.removed) }
        if over == nil, !throwAway, result.durationSeconds > 0, !result.pictureNotes.isEmpty { notePictureChanges(result, marks: take.marks, splits: take.splits, removed: take.removed) }
        if over == nil, !throwAway, result.durationSeconds > 0 {
            attempt { try Guest.attach(to: result.files.movie, length: result.durationSeconds, marks: take.marks, splits: take.splits, removed: take.removed) }
            attempt { try ReactionModel.attach(to: result.files.movie, take) }
            attempt { try OnScreenModel.attach(to: result.files.movie, take) }
        }
        var notesKept = true
        if over == nil, !throwAway, result.durationSeconds > 0 {
            do { try Edit.keep(notes, in: result.files.movie, of: take) } catch {
                notesKept = false
                problem = "Could not save your notes: \(error.localizedDescription) They are tried again the next time OpenCam opens."
            }
        }
        if over == nil, !throwAway, result.durationSeconds > 0 { hearTurns(result.files.movie) }
        if waits, over == nil { wait(for: result.files.movie, result.durationSeconds) }
        if let title = askedTitle, over == nil, !throwAway, result.durationSeconds > 0 {
            name(result.files.movie, title)
            nextTakeTitle = ""
        }
        askedTitle = nil
        let id = result.files.baseName
        if over == nil, !throwAway, result.durationSeconds > 0 {
            if let rough = content.recorded(id, reading: prompter.script) { attempt { try TakeProgress.change(for: result.files.movie) { $0.roughTake = rough } } }
        }
        let dropped = dropOver && over != nil
        let thrown = throwAway, again = recordAfter && whenFinished == nil
        call.takeFinished(result.files.baseName, length: result.durationSeconds, thrown: thrown || result.durationSeconds <= 0)
        let discard = closingDiscard
        closingDiscard = nil
        let out = leaving
        leaving = nil
        throwAway = false
        recordAfter = false
        takeProblems[id] = result.problem
        let cutShort = thrown ? nil : cutShort
        self.cutShort = nil
        // What goes into a take never shows in the list.
        if over == nil || thrown || result.durationSeconds <= 0 { library.live = nil }
        library.reload()
        if let why = result.problem, !thrown {
            problem = "The take ended early: \(why)"
        } else if let cutShort {
            problem = cutShort
        }
        let fm = FileManager.default
        var opening = false
        if over == nil, !thrown, result.problem != nil || cutShort != nil,
           result.durationSeconds > 0, fm.fileExists(atPath: result.files.movie.path) {
            showInterruptedTake(result.files.movie)
        }
        if thrown {
            throwOut([result.files.movie], again ? "Started over. The last try is in the Trash." : "Recording cancelled. It's in the Trash.")
            if over == nil { prompter.rewind() }
        } else if fm.fileExists(atPath: result.files.movie.path), result.durationSeconds > 0 {
            sendAfter(result.files.movie, json: json)
            if over == nil, inPodcast { (studioTake, barTake) = (result.files.movie, result.files.movie) }
            if over == nil { meetings.start(result.files.movie) }
        } else {
            handoffChanged(id, .failed("No video was recorded."))
        }
        // Put into the older take first. Without a take file, the next start tries again.
        let goesIn = !dropped && over != nil && result.durationSeconds > 0 && fm.fileExists(atPath: result.files.movie.path)
        if json == nil || !notesKept { done.note?.change { $0.stopped = true } } else if !goesIn { done.note?.done() }
        if dropped {
            over = nil
        } else if let over, result.durationSeconds > 0, fm.fileExists(atPath: result.files.movie.path) {
            let movie = result.files.movie, marks = take.marks, length = result.durationSeconds
            placing = true
            Task {
                defer {
                    placing = false
                    if !inStudio { clearClock() }
                    library.live = nil
                    library.reload()
                    if json != nil { done.note?.done() }
                    restCamera()
                    stayHere()
                    tellFinished()
                }
                do {
                    try await Task.detached { try await EditorModel.record(over, with: movie, marks: marks, splits: take.splits, removed: take.removed, waiting: waits, second: second, notes: notes) }.value
                    guard self.over == over else { return }
                    if let edit, edit.take.id == over.take.id { await edit.landed(movie.lastPathComponent, after: length) { if self.over == over { self.over = nil } } }
                    if self.over == over { self.over = nil }
                    meetings.start(over.take.movie)
                    if over.kind == .more {
                        takeProblems[over.take.name] = result.problem
                        if result.problem != nil || cutShort != nil { showInterruptedTake(over.take.movie) }
                    }
                } catch {
                    self.over = nil
                    meetings.start(movie)
                    problem = "Could not add the new part: \(error.localizedDescription) Your new recording is in the Takes list."
                    attempt { try Edit.keep(notes, in: movie, of: take); try Guest.attach(to: movie, length: length, marks: marks) }
                    if let second { attempt { try second.keep(partOf: id, startedAt: result.startedAt, camera: "Second camera"); try second.attach(to: movie, marks: marks) } }
                }
            }
        }
        else if let over {
            self.over = nil
            if over.kind == .more, result.problem != nil || cutShort != nil {
                showInterruptedTake(over.take.movie)
            }
        }
        else if !thrown, !again, interruptedMovie == nil, whenFinished == nil, result.durationSeconds > 0, fm.fileExists(atPath: result.files.movie.path) {
            // E goes back to fix what was just said. Stop is for looking at the take, from its start.
            let opens = !inStudio && !waits && afterStop == .open
            // Looking at another page, that page stays.
            let at = looking != nil ? nil : editAfter ? max(0, result.durationSeconds - 5) : opens ? 0 : nil
            // Staying: back on Home first. Opening: Home stays as it is until the editor is there.
            if at == nil { endHomeTake() } else { opening = true }
            saved(result.files.movie, openAt: at, says: !inStudio,
                  review: !editAfter && !inStudio && !waits && looking == nil && out == nil && window != nil)
        }
        editAfter = false
        if !opening, !again { endHomeTake() }
        if !placing, !inStudio { clearClock() }
        if !placing { tellFinished() }
        // The engine is still telling everyone it is done.
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated {
            if thrown, let discard, discard.movie == result.files.movie {
                self?.finishDiscardClose(discard.room)
            } else if let out { self?.carryOut(out) }
            if !again { self?.stayHere() }
            // On Home the camera stays on, as it was.
            if again, out == nil { self?.record() } else if self?.previewAtHome != true { self?.restCamera() }
        } }
    }

    /// Does what Settings says happens after each take.
    func sendAfter(_ movie: URL, json: URL?) {
        backups.saved(library.root)
        let fm = FileManager.default, id = movie.deletingPathExtension().lastPathComponent, wav = movie.deletingPathExtension().appendingPathExtension("WAV")
        let sound = fm.fileExists(atPath: wav.path) ? wav : nil
        // A screen in it is looked at for keys right away, so an export doesn't have to wait.
        Task { await keyFinder.check(movie) }
        if Package.of(movie) != nil { Task.detached(priority: .utility) { try? TakeStore.register(movie) } }
        let words = afterTake.words(
            movie: movie, wav: sound, take: json, project: TakeLibrary.project(of: movie),
            folder: backupFolder, command: afterCommand, footage: FootageHandoff.findTool(),
            extras: ([TakeStore.url(for: movie) ?? SceneFile.url(for: movie)] + SceneFile.allScreenURLs(for: movie) + Guest.voiceURLs(for: movie) + PointerTrack.files(for: movie) + ChatTrack.files(for: movie)).filter { fm.fileExists(atPath: $0.path) })
        if let words {
            takeAfter[id] = afterTake
            handoff.enqueue(.init(id: id, movie: movie, wav: sound, take: json, words: words))
        } else if afterTake == .nothing {
            handoffChanged(id, .local)
        } else {
            handoffChanged(id, .failed("Saved on this Mac, but After each take isn't set up. Check Settings."))
        }
        if autoFootage { sendFiles(of: movie) }
    }

    /// What the second camera recorded is kept with the take, and added as its camera 2. Nothing switches by itself.
    /// Returns it when the take goes into another one, which does the same.
    private func keepSecond(_ result: TakeResult, marks: [Mark], splits: [Double], removed: [Mark]) -> SecondResult? {
        guard let two = result.second else { return nil }
        guard two.duration > 0 else {
            if !throwAway { problem = "The second camera recorded nothing, so there is no camera 2. " + (two.problem ?? "") }
            return nil
        }
        if throwAway { try? FileManager.default.trashItem(at: two.file, resultingItemURL: nil); return nil }
        guard result.durationSeconds > 0 else { return nil }  // its file stays, as a take of its own
        if over != nil { return two }
        let name = two.cameraName ?? "Second camera"
        attempt {
            try two.keep(partOf: result.files.baseName, startedAt: result.startedAt, camera: name)
            try two.attach(to: result.files.movie, marks: marks, splits: splits, removed: removed)
        }
        return nil
    }

    /// Editor notes where the camera's picture changed size, so whoever edits knows why it is smaller there. Notes are never in an export.
    private func notePictureChanges(_ result: TakeResult, marks: [Mark], splits: [Double], removed: [Mark]) {
        attempt {
            var edit = try Edit.load(for: result.files.movie)
            var timeline = edit.timeline ?? Timeline(marks: marks, splits: splits, removed: removed)
            timeline.notes = (timeline.notes ?? []) + result.pictureNotes.map {
                Note($0.text, start: min($0.at, result.durationSeconds), end: min($0.at + 4, result.durationSeconds), x: 0.03, y: 0.03, width: 0.4, height: 0.1)
            }
            edit.timeline = timeline
            try edit.save(for: result.files.movie)
        }
    }

    private var roomWatch: AnyCancellable?, barWatch: AnyCancellable?, doorsWatch: AnyCancellable?, doorsAdded: Set<AnyCancellable> = []
    private var presentWatch: AnyCancellable?
    /// What the guests see now. Only this one is watched.
    private(set) var watched: ScreenCapture?
    private var watchingAngle = false
    // Invalidate late callbacks before switching between the independent capture queues.
    private var currentFeed: SharedFrameFeed?

    private func stopFeed() {
        currentFeed?.end()
        currentFeed = nil
        if watchingAngle { (engine as? CaptureEngine)?.watchAngle(nil) }
        watchingAngle = false
        watched?.watch(nil)
        watched = nil
    }
    private var watchedSize: CGSize?, watchedCrop: CGRect?

    private func wireCall() {
        call.devices = { [weak self] in
            guard let self else { return (nil, nil, "") }
            let w = clock.width > 0 ? clock.width : format?.width ?? 0, h = clock.height > 0 ? clock.height : format?.height ?? 0
            // Off here is off for them too. And it is opened there only once its size is known, or it would change it.
            let camera = !cameraOn || cameraID == nil || w == 0 ? nil : FromApp.Camera(label: cameraName, width: w > 0 ? w : nil, height: h > 0 ? h : nil, fps: format?.fps)
            return (camera, micID == nil ? nil : FromApp.Mic(label: micName), CallSettingsView.hostName)
        }
        AddOnStore.callIsOn = { [weak self] in self?.call.isOn == true }
        call.onProblem = { [weak self] in self?.problem = $0 }
        rooms.onProblem = { [weak self] in self?.problem = $0 }
        rooms.onShow = { [weak self] in self?.show($0) }
        rooms.sharesScreen = { [weak self] in self?.scene.hasScreen == true }
        // Going in or out changes the whole window: the lobby, the Take bar and the Control bar.
        roomWatch = rooms.$here.removeDuplicates().dropFirst().sink { [weak self] _ in MainActor.assumeIsolated {
            // Another room, or none: the last one's take leaves the bar.
            if self?.barTake != nil { self?.clearClock() }
            self?.objectWillChange.send()
            self?.followRoomSoon()
        } }
        // Moved, to another room's project or anywhere: the list is read again, and the bar lets the take go.
        barWatch = library.$takes.receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.dropBarTake() } }
        // The sidebar lists the rooms from the start, not only once the Studio was open.
        doorsWatch = rooms.$all.sink { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.watchDoors() } } }
        NotificationCenter.default.publisher(for: AddOnStore.changed).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.watchDoors() } }.store(in: &doorsAdded)
        // In a moment, when the recordings folder is the one that will be used. Then once for the links that were ended: whoever still has one open is told.
        Task { [weak self] in
            self?.rooms.reload()
            await self?.rooms.look()
        }
        call.findTake = { [weak self] take in
            guard let self, let room = call.room, let name = rooms.find(room)?.name else { return nil }
            return Self.movie(of: take, first: Package.url(name, in: library.root), in: library.root)
        }
        // Presenting began, ended or lost a monitor: the guests see another one, and the call's page may be back.
        _ = notRecording
        presentWatch = present.$phase.map { _ in () }.dropFirst().merge(with: present.$monitors.map { _ in () }.dropFirst())
            .receive(on: DispatchQueue.main).sink { [weak self] in MainActor.assumeIsolated {
                self?.shareAgain()
                self?.preview.needsLayout = true
            } }
        onScreen.onProblem = { [weak self] in self?.problem = $0 }
        onScreen.onChange = { [weak self] in self?.noteShown($0, $1) }
        onScreen.onBackground = { [weak self] in self?.useBackground($0) }
        scene.start(ground: onScreen.background.flatMap(ground))
        scene.onGround = { [weak self] in self?.onScreen.keepBackground($0) }
        call.onReact = { [weak self] in self?.react($0, from: $1) }
        // Published values are sent just before they change, and a camera that starts changes several at once.
        callDevices = Publishers.CombineLatest4($cameraOn, $cameraID, $micID, $format).map { _ in () }.merge(with: $cameras.map { _ in () }, $mics.map { _ in () }, clock.$width.map { _ in () })
            .debounce(for: .seconds(0.4), scheduler: DispatchQueue.main).sink { [weak self] in MainActor.assumeIsolated { self?.call.devicesChanged() } }
        callMute = $muted.sink { [weak self] on in MainActor.assumeIsolated { self?.call.muted = on } }
        scene.screen.onOwnApp = { [weak self] in
            MainActor.assumeIsolated { self?.problem = "You are sharing a whole display. If OpenCam is on it, your guest sees OpenCam too. Share a window, or put OpenCam on another display." }
        }
        scene.onShared = { [weak self] in
            guard let self else { return }
            shareScreen(call.isOn)
            floating.start()
            rooms.screenChanged()
        }
        callWatch = call.$phase.map { $0 != .off }.removeDuplicates().dropFirst().sink { [weak self] on in MainActor.assumeIsolated { self?.shareScreen(on) } }
        // Opened in the middle of a take: whoever comes is recorded from here, or from Resume when it's paused.
        call.onStarted = { [weak self] in
            guard let self, let active, over == nil, inPodcast else { return }
            call.join(active.files.baseName, movie: active.files.movie, recordingAt: engine.state == .recording ? engine.currentTime : nil)
        }
        call.onShow = { [weak self] in self?.show($0) }
        call.onShots = { [weak self] movie, id, name, shots in self?.addLinkGuest(movie, id, name, shots) ?? false }
        call.onCards = { [weak self] in self?.scene.linkedChanged($0) }
        call.onLayout = { [weak self] in self?.preview.needsLayout = true }
    }

    /// The page follows the room. Once it is done: going from one room to another leaves the first one for a moment.
    private func followRoomSoon() {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.followRoom() } }
    }

    private func followRoom() {
        guard over == nil, state == .idle else { return }
        if looking != nil, rooms.here == nil { return stayHere() }
        if rooms.here != nil, room == .record { room = .podcast }
        // Out of a room you are in the Studio, on your own.
        else if rooms.here == nil, room == .podcast { room = .record }
    }

    /// Who waits at the other rooms is asked while a room there has a link somebody can open, on any page. With none, nothing runs.
    func watchDoors() {
        let linked = rooms.active.contains { $0.id != rooms.here && ($0.room.link?.works() == true || !$0.room.invites.isEmpty) }
        rooms.watch(linked && call.missing == nil)
    }

    /// What you share goes to the guests too, while there is a call: the monitor you are on while presenting, else the main screen of the layout.
    func shareScreen(_ on: Bool) {
        scene.screen.hidesOwnApp = on
        for one in scene.monitors.values { one.hidesOwnApp = on }
        // Pinning a camera must never silently share the first display.
        let pin = present.isOn ? present.pinnedSource : nil
        if on, pin == .camera2, let camera = engine as? CaptureEngine, let size = scene.secondSize {
            guard !watchingAngle || size != watchedSize else { return }
            stopFeed()
            let feed = SharedFrameFeed(call.live)
            currentFeed = feed
            watchingAngle = true
            (watchedSize, watchedCrop) = (size, nil)
            camera.watchAngle { feed.send($0, crop: nil) }
            call.share(size, crop: nil)
            return
        }
        let source: CardSource?
        if !on { source = nil }
        else if let pin { source = pin.isScreen ? pin : nil }
        else if present.followingMe { source = present.liveSource }
        else { source = [present.liveSource, scene.scene.mainScreen, .screen(0)].compactMap { $0 }.first { scene.capture(of: $0) != nil } }
        guard let source, let capture = scene.capture(of: source), let size = scene.size(of: source) else {
            stopFeed()
            (watched, watchedSize, watchedCrop) = (nil, nil, nil)
            return call.share(nil, crop: nil)
        }
        // Only a window or app has a part with something in it. A monitor is all picture.
        let crop = capture === scene.screen ? scene.crop : nil
        guard capture !== watched || size != watchedSize || crop != watchedCrop else { return }
        if capture !== watched {
            stopFeed()
            let feed = SharedFrameFeed(call.live)
            currentFeed = feed
            capture.watch { feed.send($0, crop: $1) }
        }
        (watched, watchedSize, watchedCrop) = (capture, size, crop)
        call.share(size, crop: crop)
    }

    /// A take of the stream may have begun before the stream did, so it lives in that project: the room's own is looked in first, then the others.
    private static func movie(of take: String, first: URL, in root: URL) -> URL? {
        let all = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return ([first] + all.filter { $0.pathExtension == Package.ext }).map { $0.appendingPathComponent("media/\(take).mov") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Stream was pressed in the middle of a take in Record: the same take goes on in the same file, now in the Studio and in this room.
    func takeIntoStudio(_ id: String) {
        guard over == nil, isTaking, let movie = active?.files.movie else { return }
        // A guest's voice file is only made as a take starts, so the sound of what is shared can't begin now.
        if scene.wantsSound { scene.toggleSound() }
        studioTake = nil
        rooms.form = nil
        // Before the room: its call joins the take as it opens, and only one for two people.
        active?.session.podcast = true
        room = .podcast
        if let g = scene.ground, let kept = withFile(g, for: movie) { scene.keep(ground: kept) }
        // What is up already shows from here.
        for item in onScreen.showing { attempt { active?.session.show(item.id, try onScreen.layer(item, for: movie, in: scene.picture?.size), at: engine.currentTime) } }
        rooms.enter(id, keepsProject: true)
        if engine.state == .recording { rooms.rolls(movie.deletingPathExtension().lastPathComponent) }
        autosave()
        StudioPanel.show(.people, self)
    }

    /// A guest's own recording from a call link goes into their take: through the editor when it's open, so its next save keeps it.
    private func addLinkGuest(_ movie: URL, _ id: String, _ name: String, _ shots: [Timeline.Picture]) -> Bool {
        if let edit, edit.take.movie.standardizedFileURL == movie.standardizedFileURL {
            edit.addLinkGuest(id, name: name, in: movie, shots, color: call.chat.tints[id])
            meetings.start(movie)
            return true
        }
        do {
            try Guest.attachLink(to: movie, id: id, name: name, shots, color: call.chat.tints[id])
        } catch {
            problem = "\(name)'s own recording could not go into the take: \(error.localizedDescription)"
            return false
        }
        hearTurns(movie)
        meetings.start(movie)
        return true
    }

    /// Who talked when, saved with a take of two people for editing later. Nothing is cut by it.
    private func hearTurns(_ movie: URL) {
        guard let heard = try? Edit.load(for: movie), heard.timeline?.guests?.isEmpty == false else { return }
        Task {
            // Moved while it listened: it listens again where the take is then.
            var movie = movie, turns: [String: [Turn]]?
            repeat {
                let at = library.now(movie)
                movie = at
                turns = await Task.detached(priority: .utility) { try? await BlockingRead.run { _ in Turns.hear(heard, at) } }.value
            } while library.now(movie) != movie
            guard let turns else { return }
            // Opened meanwhile: the editor saves them, or its next save would drop them.
            if let edit, edit.take.movie == movie { return edit.keep(turns: turns) }
            guard FileManager.default.fileExists(atPath: movie.path), var now = try? Edit.load(for: movie), now.timeline?.guests == heard.timeline?.guests else { return }
            now.turns = turns
            attempt { try now.save(for: movie) }
        }
    }

    private func mirror(_ movie: URL, _ marks: [Mark], splits: [Double], removed: [Mark]) {
        attempt {
            var edit = try Edit.load(for: movie)
            edit.timeline = edit.timeline ?? Timeline(marks: marks, splits: splits, removed: removed)
            edit.timeline?.flipped = true
            try edit.save(for: movie)
        }
    }

    /// To the Trash, with the parts recorded into it, and a way back.
    func throwOut(_ movies: [URL], _ message: String, receipt: String? = nil) {
        var moved: [TakeLibrary.Moved] = [], copies: [URL] = [], bytes: Int64 = 0
        for movie in movies {
            let name = movie.deletingPathExtension().lastPathComponent
            stopSending(name)
            takeStatus[name] = nil
            takeProblems[name] = nil
            copies += FootageHandoff.copies(of: name)
            let size = TakeLibrary.size((try? TakeLibrary.files(of: movie)) ?? [])
            do { try TakeLibrary.trash(movie, &moved); bytes += size } catch {
                problem = "Not everything could be moved to the Trash: \(error.localizedDescription)"
            }
        }
        var message = message + " Empty the Trash to free \(sizeText(bytes))."
        if !copies.isEmpty { message += Self.footage(copies) }
        library.reload()
        if footageRoom.shown != nil { footageRoom.reload() }
        // A take that was thrown away as it stopped leaves nothing behind. A finished one goes only if it was this.
        if barTake == nil, !hasTake { clearClock() }
        dropBarTake()
        if let movie = studioTake, !FileManager.default.fileExists(atPath: movie.path) { studioTake = nil }
        if let movie = savedTake?.movie, !FileManager.default.fileExists(atPath: movie.path) { savedTake = nil }
        guard !moved.isEmpty || receipt != nil else { return }
        offerBack(Trashed(message: message, moved: moved, copies: copies, receipt: receipt))
    }

    /// Says what happened, with a way back, for a while.
    func offerBack(_ new: Trashed) {
        trashed = new
        DispatchQueue.main.asyncAfter(deadline: .now() + (new.copies.isEmpty && new.receipt == nil ? 15 : 45)) { [weak self] in
            MainActor.assumeIsolated { if self?.trashed?.id == new.id { self?.trashed = nil } }
        }
    }

    static func footage(_ copies: [URL]) -> String {
        " Footage still has \(copies.count == 1 ? "its own copy" : "its own copies"), \(sizeText(TakeLibrary.size(copies)))."
    }

    /// One that was thrown away before, also after its notice has gone.
    func putBack(_ old: Trashed) {
        trashed = old
        putBack()
    }

    func putBack() {
        guard let old = trashed else { return }
        if old.elsewhere {
            // What stayed can be tried again.
            guard moveBack(old) else { return }
            if trashed?.id == old.id { trashed = nil }
        } else {
            let there = Set(old.moved.map(\.to))
            do { try release(library.takes.filter { there.contains($0.movie) }) } catch { return problem = error.localizedDescription }
            trashed = nil
            attempt { try TakeLibrary.putBack(old.moved) }
        }
        if let receipt = old.receipt, let tool = FootageHandoff.findTool() {
            Task {
                do { try await Everywhere.putBack(receipt, tool: tool) } catch { problem = "Footage's copy wasn't put back. \(error.localizedDescription)" }
                library.reload()
            }
        }
        pickNone()
        library.reload()
        Task { await content.read() }
        if footageRoom.shown != nil { footageRoom.reload() }
    }

    /// The bar and the numbers are only for the take being recorded. A finished one never looks as if it went on.
    private func clearClock() {
        barTake = nil
        clock.take = nil
        clock.time = 0
        clock.fileSize = 0
        clock.dropped = 0
        clock.bar = RecordingBar(words: clock.bar.words)
        if !clock.place.whole { clock.place.live() }
    }

    /// Deleted, or moved away: the bar doesn't go on showing it.
    private func dropBarTake() {
        if let barTake, !FileManager.default.fileExists(atPath: barTake.path) { clearClock() }
    }

    /// The take of `barTake`, once nothing records. nil until its list has it.
    var barItem: TakeItem? {
        guard state == .idle, !hasTake, let movie = barTake?.standardizedFileURL else { return nil }
        return library.takes.first { $0.movie.standardizedFileURL == movie }
    }

    private func stopClock() {
        clockTimer?.invalidate()
        clockTimer = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    private func handoffChanged(_ id: String, _ status: FootageHandoff.Status) {
        if id.hasSuffix(Self.footageID) { return footageChanged(String(id.dropLast(Self.footageID.count)), status) }
        takeStatus[id] = status
        if case let .failed(why) = status {
            // The take says so too, but in the Cutting room, which may not be on screen.
            problem = why
        }
    }

    // MARK: Takes and the editor

    func pickFolder(_ start: URL? = nil, prompt: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if let start { panel.directoryURL = start }
        if let prompt { panel.prompt = prompt }
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseRecordings() {
        guard let chosen = pickFolder(), state == .idle else { return }
        over = nil
        closeEditor()
        library.use(TakeLibrary.root(in: chosen))
        jobs.use(library.root)
        rooms.reload()
        checkDisk()
    }

    func chooseBackup() { if let chosen = pickFolder() { backupFolder = chosen } }

    func reveal(_ take: TakeItem) { NSWorkspace.shared.activateFileViewerSelecting([take.movie]) }

    func attempt(_ body: () throws -> Void) {
        do { try body() } catch { problem = error.localizedDescription }
    }

    func openEditor(_ take: TakeItem) {
        guard !isTaking else { return show("Takes open when the recording is done") }
        // Still in a room: playing it would be heard there, so you go out first.
        if looking != nil {
            guard rooms.here == nil else { return leaveStudio { [weak self] in self?.openEditor(take) } }
            stayHere()
        }
        guard state == .idle, active == nil, !placing, !warming else { return show("Still saving. Try again in a moment.") }
        guard edit?.take.id != take.id else { return }
        // Its files were moved or thrown away outside OpenCam.
        guard FileManager.default.fileExists(atPath: take.movie.path) else {
            library.reload()
            return show("\(take.title) is no longer on this Mac")
        }
        interruptedMovie = nil
        over = nil
        closeEditor()
        room = .cutting
        if voice.isOn { voice.toggle() }  // it would follow the playback
        use(EditorModel(take))
    }

    func use(_ new: EditorModel) {
        tour.cancel()
        stopWarming()
        restCamera()
        new.onSaved = { [weak self, weak new] in
            self?.library.reload()
            if new?.canUndo == true { self?.savedTake = nil }  // the first edit
        }
        new.onSay = { [weak self] in self?.say($0) }
        new.studioBackgrounds = { [weak self] in self.map { app in app.onScreen.kit.backgrounds.reversed().compactMap { item in app.onScreen.url(item).map { (item.label, $0) } } } ?? [] }
        edit = new
        followUses(of: new)
    }

    func closeEditor() {
        tour.cancel()
        if let edit { tellUses(of: edit) }
        usesWatch = nil
        versionAsk = nil
        edit?.close()
        edit = nil
        savedTake = nil
        if room == .home { wakeAtHomeSoon() }
    }

    // MARK: Rooms

    /// Goes to a room, at its start: the Cutting room shows its takes.
    /// `entering`: a room of the Studio is entered right after. Without one, the Studio is the page you record on by yourself.
    func go(_ new: AppRoom, entering: Bool = false) {
        let new = new == .podcast && rooms.here == nil && !entering ? .record : new
        // A take that runs on Home: Home is where you are, and Record is where it goes.
        if filmsAtHome, new == .home { return backToTake() }
        if filmsAtHome, new == .record { backToTake(); return openInRecord() }
        // While a take runs nothing stops and nothing is asked: the other page is only looked at.
        if isTaking || looking != nil { return look(new) }
        if over?.kind == .more, state == .idle, active == nil, !placing {
            if new == .cutting { cancelOver(); return }
            if new == .record { return }
        }
        if new == room, edit == nil { return footageRoom.closeClip() }
        guard state == .idle, over == nil, !warming, !placing, asked == nil else { return show("Stop the take first") }
        guard new.content.map(content.shows) ?? true else { return }
        if new != .podcast, rooms.here != nil { return leaveStudio { [weak self] in self?.go(new) } }
        guard new.films || prompter.draft == nil || endScriptEdit(keep: true) else { return }
        closeEditor()
        if !new.films { interruptedMovie = nil }
        if !new.films, room.films, voice.isOn { voice.toggle() }
        showCamera = false
        room = new
        if new != .home, !new.films { restCamera() }
        if new == .podcast { wakeForStudio() }
        if new != .cutting { pickNone() }
        if new == .jobs { jobs.close(); jobs.refresh(); jobs.count() }
        if new == .meetings || new == .cutting || new == .all || new == .finished { library.reload() }
    }

    func showAround() {
        if offerTour(.recording) { helpAfterTour = true } else if !openWhatsNewIfDue() { showHelp = helpOnOpen }
    }

    /// Once for each edition of the guide, in place of the How to card. Not in tests.
    @discardableResult func openWhatsNewIfDue() -> Bool {
        guard NSClassFromString("XCTestCase") == nil, WhatsNewGuide.isDue() else { return false }
        openWhatsNew()
        return true
    }

    /// Help, Settings and the How to card open it here, at its first page.
    func openWhatsNew() {
        guard !isTaking else { return show("The guide is not shown while you record") }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        showHelp = false
        whatsNewPage = 0
        showWhatsNew = true
    }

    func closeWhatsNew() {
        showWhatsNew = false
        WhatsNewGuide.markSeen()
    }

    /// Settings has a button for it: the question is in the main window.
    func openStudio() {
        guard state == .idle else { return show("Finish what you are doing first") }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        guard window?.attachedSheet == nil else { return }
        showStudio = true
    }

    /// The studio is there: the rooms read it, and jobs that ended get their logs.
    func studioPicked() {
        showStudio = false
        content.follow()
        jobs.refresh()
        show("Your studio is ready")
        let then = afterStudio
        afterStudio = nil
        then?()
    }

    func studioClosed() {
        afterStudio = nil
        guard tourAfterStudio else { return }
        tourAfterStudio = false
        if !showHelp { addOnsThenAround() }
    }

    /// The first-open page comes after the studio's question and before the tour. Not in tests.
    private func addOnsThenAround() {
        guard NSClassFromString("XCTestCase") == nil else { return showAround() }
        switch FirstOpen.next(asked: prepared, free: canTour) {
        case .wait: addOnsWait = true
        case .goOn: showAround()
        case .page:
            FirstOpen.pageShown()
            showAddOns = true
        }
    }

    /// Reads the person's folders. The window opens at Home if Home had something last time, so it never jumps there later.
    func startContent(atHome: Bool) {
        joinContent()
        if atHome, content.homeWasThere, edit == nil, over == nil, state == .idle { room = .home }
        contentChanged = content.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.checkRoom() } }
        content.follow()
    }

    /// A room that lost what it shows is left, for the one with the camera.
    private func checkRoom() {
        guard content.isRead else { return }
        if content.knowsHome { content.keepHome() }
        if edit == nil || looking != nil, let here = page.content, here != .home || content.knowsHome, !content.shows(here) { go(.record) }
    }

    func recordOver() {
        guard let edit, edit.media != nil else { return }
        ask(Over(take: edit.take, start: edit.head.time, place: edit.here, shown: edit.shownHere))
    }

    /// The take is already saved. Leave the two recovery actions in the room it was recorded in.
    func showInterruptedTake(_ movie: URL) {
        if edit != nil { closeEditor() }
        filmsAtHome = false
        // It needs you, so wherever you were looking, this is on screen.
        looking = nil
        room = cameraRoom
        interruptedMovie = movie
    }

    /// The saved part of a take that stopped early is still available where it was recorded.
    var canRecoverTake: Bool {
        interruptedMovie != nil && room.films && edit == nil && over == nil &&
            state == .idle && active == nil && !placing && !warming && asked == nil
    }

    func recoverTake(continueRecording: Bool) {
        guard canRecoverTake, let movie = interruptedMovie else { return }
        Task {
            let item = await TakeLibrary.item(movie)
            guard canRecoverTake, interruptedMovie == movie else { return }
            guard item.length > 0, FileManager.default.fileExists(atPath: movie.path) else {
                interruptedMovie = nil
                problem = "The saved recording could not be found."
                return
            }
            problem = nil
            openEditor(item)
            if continueRecording {
                recordInto(Over(take: item, start: item.length, kind: .more))
                if over?.kind == .more { record() }
            }
        }
    }

    func recordMore() {
        guard let edit, edit.media != nil else { return }
        recordInto(Over(take: edit.take, start: edit.length, kind: .more))
    }

    func insertHere() {
        guard let edit, edit.media != nil else { return }
        let spot = edit.insertSpot
        ask(Over(take: edit.take, start: edit.head.time, kind: .insert, cut: spot?.id, inside: spot?.seconds ?? 0, place: edit.here, shown: edit.shownHere))
    }

    /// Near the end, adding to the end may be what was meant.
    func isAtEnd(_ new: Over) -> Bool { (new.place ?? 0) > (edit?.editedLength ?? 0) - 0.5 }

    private func ask(_ new: Over) {
        guard over == nil, state == .idle, active == nil, !placing else { return }
        edit?.pause()
        if askFirst || isAtEnd(new) { asking = new } else { recordInto(new) }
    }

    /// The recorder is on screen, also when it records into the take that is open.
    var recording: Bool { looking == nil && (over != nil || edit == nil && room.films) }
    func toggleFull() {
        if full.on { return full.leave() }
        guard recording else { return }
        openInRecord()  // the full picture is Record's
        tour.cancel()
        full.enter()
    }

    /// The buttons over a full picture stay: the Picture panel is open, the name is being typed, or the keyboard moves between controls.
    private var keepsButtons: Bool {
        if showCamera { return true }
        guard let first = window?.firstResponder, first !== window, first !== window?.contentView, prompter.draft == nil, typingNote == nil else { return false }
        return first is NSText && !(first is WordsView) || NSApp.isFullKeyboardAccessEnabled
    }

    /// Which screen has the camera's picture: Home while it is showing, the recorder otherwise.
    var previewAtHome: Bool { looking == nil && (filmsAtHome || room == .home && !recording) }
    /// The room the sidebar marks: a take started on Home is still Home's.
    var sidebarRoom: AppRoom { looking ?? (filmsAtHome ? .home : room) }
    /// New recordings and continuations use the full recording bar and paused playback.
    var fullRecorder: Bool { over == nil || over?.kind == .more }
    /// How much of the take there is already, when recording more of it.
    var before: Double { over?.kind == .more ? over?.start ?? 0 : 0 }

    func recordInto(_ new: Over) {
        asking = nil
        guard over == nil, state == .idle, active == nil, let edit, edit.take.id == new.take.id, !placing, !warming else { return }
        // A screen recording goes on as one, with its own tools.
        if new.take.ofScreen {
            edit.pause()
            return SnippetModel.shared.add(to: new)
        }
        let take = new.take
        savedTake = nil
        over = new
        if new.kind == .more { room = new.take.podcast ? .podcast : .record }
        edit.pause()
        turnOn()
        // The script goes to where that part was read, if it is still the same script.
        let lastPart = new.kind == .more ? (try? Edit.load(for: take.movie))?.more?.last : nil
        let scriptMovie = lastPart.map { take.folder.appendingPathComponent($0.file) } ?? take.movie
        if let old = Take.load(for: scriptMovie), let lines = old.script?.lines,
           let said = old.lineTimes.last(where: { $0.at <= new.start + 0.1 })?.line, lines.indices.contains(said), old.script?.path == prompter.script?.url?.path,
           let line = prompter.script?.lines.indices.filter({ prompter.script?.lines[$0] == lines[said] }).min(by: { abs($0 - said) < abs($1 - said) }) {
            prompter.jump(to: line, how: .key)
        }
        // Continuing opens the Recorder first, so the camera and script can be set up.
        if new.kind == .more {
            edit.seek(source: new.start)
            if edit.media != nil { edit.grow(.more) }
            return
        }
        guard fitsOver() else { over = nil; return }
        edit.grow(new.kind)
        countDown(into: new, edit: edit)
    }

    /// A screen recording that was made to go into a take. It is saved by itself already, and stays that way if this throws.
    func put(_ movie: URL, length: Double, face: SecondResult?, camera: String, into over: Over) async throws {
        guard !placing else { throw TakeLibrary.Problem("Another part is being added.") }
        placing = true
        defer {
            placing = false
            library.reload()
        }
        let open = edit.flatMap { $0.take.id == over.take.id ? $0 : nil }
        open?.pause()
        open?.grow(over.kind)
        do {
            try await Task.detached {
                try await EditorModel.record(over, with: movie, marks: [], second: face)
                // What the Mac played, and not a person.
                var now = try Edit.load(for: over.take.movie)
                for i in (now.timeline?.guests ?? []).indices where now.timeline?.guests?[i].name == Guest.unnamed { now.timeline?.guests?[i].name = SnippetModel.macSound }
                try now.save(for: over.take.movie)
                try? face?.keep(partOf: over.take.name, startedAt: Date(), camera: camera)
            }.value
        } catch {
            open?.stopGrowing()
            throw error
        }
        if let open, edit === open { await open.landed(movie.lastPathComponent, after: length) {} }
    }

    private func countDown(into new: Over, edit: EditorModel) {
        // Plays the last 2 seconds, so the new part can match how it sounded.
        countdown = Task { [weak self] in
            guard let self else { return }
            if new.kind == .more {
                let until = Date().addingTimeInterval(8)
                while edit.media == nil, Date() < until, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                if Task.isCancelled { return }
                guard edit.media != nil else {
                    problem = edit.problem ?? "This take is still opening. Try again in a moment."
                    countdown = nil
                    return
                }
                await waitForCamera()
                if Task.isCancelled { return }
                guard engine.isReady || ownCard else {
                    problem = "Reconnect the camera and mic, then click Continue Recording."
                    countdown = nil
                    return
                }
                guard fitsOver() else {
                    countdown = nil
                    return
                }
                edit.grow(.more)
            }
            let place = new.kind == .more ? edit.editedLength : edit.here
            for n in [3, 2, 1] {
                self.count = n
                if n == 2 { edit.lead(to: place, seconds: 2) }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            edit.pause()
            edit.go(to: place)
            if new.kind != .more { await self.waitForCamera() }
            if Task.isCancelled { return }
            self.countdown = nil
            self.count = nil
            self.begin(over: true)
            if self.active == nil {
                if new.kind == .more {
                    edit.stopGrowing()
                } else {
                    self.over = nil
                }
            }
        }
    }

    /// Back to the take as it was. What was recorded so far goes to the Trash.
    func cancelOver() {
        guard let over, !placing else { return }
        if isTaking {
            end(.part)
        } else if state == .idle, active == nil {
            edit?.pause()
            if let place = over.place { edit?.go(to: place) }
            self.over = nil
            restCamera()
        }
    }

    var exporting: Bool { export?.running == true || saving?.running == true || trackSave?.running == true }

    func startExport(_ kind: ExportKind) {
        checkLeftOut { [weak self] in self?.export(kind) }
    }

    private func export(_ kind: ExportKind) {
        guard let edit, edit.media != nil, edit.ready, !exporting else { return }
        // A room still being made ready would be left out of the video: wait for it.
        if edit.roomTask != nil {
            Task { [weak self] in
                await edit.roomReady()
                self?.export(kind)
            }
            return
        }
        guard edit.hasOriginals else { return edit.openOriginals { [weak self] in self?.export(kind) } }
        guard let media = edit.takeOriginals() else { return }
        edit.pause()
        edit.endGeneral()
        do { export = ExportJob(try kind.session(media, edit.timeline, size: exportSize), name: edit.take.name) } catch {
            problem = error.localizedDescription
        }
        export?.hold(media.voiceFiles) { [weak edit] in edit?.pruneSounds() }
        // The job changes by itself; this makes the Export button notice.
        let kit = edit.kits.kit, take = edit.take
        let notes = edit.timeline.placedNotes(in: media.length, files: Set(media.fills.keys), minimum: kit.minimumNoteLength)
        let general = kit.exportedGeneral(edit.timeline)
        export?.onEnd = { [weak self, weak job = export] in
            self?.objectWillChange.send()
            if let url = job?.done {
                self?.writeNotes(notes, take, besides: url, general: general, kit: kit)
                self?.library.reload()
            }
        }
    }

    /// The notes go beside the video. If they can't, the export still stands, and this says so.
    func writeNotes(_ notes: [(note: Note, start: Double, end: Double)], _ take: TakeItem, besides url: URL, general: String = "", kit: NoteKit = .standard) {
        do { try RawPackage.writeNotes(notes, take: take.name, title: take.title, besides: url, general: general, kit: kit) } catch {
            problem = "The video was saved, but not its notes: \(error.localizedDescription)"
        }
    }

    /// In the project's exports or beside the take, unless `elsewhere`.
    /// The voice in it is as recorded, so Clear voice makes no difference.
    func startRaw(elsewhere: Bool, then done: ((URL) -> Void)? = nil) {
        checkLeftOut(clear: false, keys: false) { [weak self] in self?.raw(elsewhere, done) }
    }

    private func raw(_ elsewhere: Bool, _ done: ((URL) -> Void)?) {
        guard let edit, edit.media != nil, !exporting else { return }
        if edit.hasFootage, !edit.hasOriginals { return edit.openOriginals { [weak self] in self?.raw(elsewhere, done) } }
        let media = edit.hasFootage ? edit.takeOriginals() : edit.media
        if let lost = media?.footageProblems(edit.timeline).first { return problem = lost.localizedDescription }
        guard let raw = edit.raw(media) else { return }
        var place = Package.of(edit.take.movie)?.appendingPathComponent("exports") ?? edit.take.folder
        if elsewhere {
            guard let chosen = pickFolder() else { return }
            place = chosen
        }
        edit.pause()
        let job = ExportJob(raw, in: place)
        job.onEnd = { [weak self, weak job] in
            self?.objectWillChange.send()
            if let url = job?.done { done?(url) }
        }
        export = job
    }

    func say(_ message: String) { show(message) }

    /// Files must not move under something that is using them.
    func release(_ takes: [TakeItem]) throws {
        guard state == .idle else { throw TakeLibrary.Problem("Stop the take first.") }
        for take in takes {
            if let why = SnippetModel.shared.holds(take.movie) { throw TakeLibrary.Problem(why) }
            if isBusy(take.name) { throw TakeLibrary.Problem("This take is still being copied or sent. You can move it when that's done, and you can keep recording.") }
            if isExporting(take) { throw TakeLibrary.Problem("This take is being exported. Try again when it is done.") }
        }
        // A guest's own recording is written where the take was when the call started it.
        if call.isOn, takes.contains(where: \.podcast) { throw TakeLibrary.Problem("Leave the call first. A guest's own recording may still be arriving for this take.") }
        if let edit, takes.contains(where: { $0.id == edit.take.id }) {
            if edit.rooming.busy { throw TakeLibrary.Problem("A frame expansion is being made for this take. Try again when it is done.") }
            if edit.copying > 0 { throw TakeLibrary.Problem("Files are still being copied into this take's project. Try again when they're in.") }
        }
        if let waiting = over?.take, takes.contains(where: { $0.id == waiting.id }) { over = nil }
        if let open = edit?.take, takes.contains(where: { $0.id == open.id }) { closeEditor() }
    }

    func rename(_ take: TakeItem, to title: String) throws {
        try library.rename(take, to: title)
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let edit, edit.take.id == take.id { edit.renamed(name.isEmpty ? TakeLibrary.plainTitle(take.date) : name) }
    }

    func renameProject(_ old: String, to name: String) throws {
        if let why = SnippetModel.shared.holds(project: old) { throw TakeLibrary.Problem(why) }
        if let why = jobs.busy(project: Package.url(old, in: library.root)) { throw TakeLibrary.Problem(why) }
        try release(library.takes.filter { $0.project == old })
        if let one = rooms.all.first(where: { $0.name == old }), rooms.here == one.id || call.room == one.id { throw TakeLibrary.Problem("Leave the room \(old) first. Then you can rename it.") }
        try library.renameProject(old, to: name)
    }

    // MARK: Several takes at once

    var pickedTakes: [TakeItem] { library.shown.filter { picked.contains($0.id) } }

    func pick(_ take: TakeItem, range: Bool = false) {
        edit?.clearSelection()  // so Delete can only mean the takes
        (picked, pickedFrom) = TakeLibrary.pick(
            take.id, in: library.shown.map(\.id), picked: Set(pickedTakes.map(\.id)), from: pickedFrom ?? edit?.take.id, range: range)
        lastPicked = take.id  // the arrow keys go on from here
    }

    func pickAll() {
        edit?.clearSelection()
        picked = Set(library.shown.map(\.id))
    }

    func pickNone() {
        pickedFrom = nil
        if lastPicked != nil { lastPicked = nil }
        if !picked.isEmpty { picked = [] }
    }

    /// One take further along, or one row with `by` as wide as a row. With nothing picked, the first.
    func pickNext(_ by: Int) {
        let shown = library.shown
        guard !shown.isEmpty else { return }
        let at = shown.firstIndex { $0.id == lastPicked } ?? shown.firstIndex { picked.contains($0.id) }
        let to: Int
        if let at, gridColumns > 1, abs(by) == gridColumns {
            guard let next = ShootGroup.adjacentRow(from: at, by: by, columns: gridColumns, groups: library.groups) else { return }
            to = next
        } else {
            to = at.map { $0 + by } ?? 0
        }
        guard shown.indices.contains(to) else { return }
        picked = [shown[to].id]
        pickedFrom = shown[to].id
        lastPicked = shown[to].id
    }

    /// A take, or every selected one if it is one of those.
    func withPicked(_ take: TakeItem) -> [TakeItem] { picked.contains(take.id) ? pickedTakes : [take] }

    // MARK: To the Trash

    /// With the parts recorded into them.
    func allOf(_ takes: [TakeItem]) -> [TakeItem] {
        let ids = Set(takes.map(\.id)), others = library.takes.filter { !ids.contains($0.id) }
        return takes + takes.flatMap { TakeLibrary.parts(of: $0, in: others) }
    }

    /// Why these can't go now.
    func busy(_ all: [TakeItem]) -> String? {
        for take in all {
            if take.name == active?.files.baseName { return "Stop the take first" }
            if let why = SnippetModel.shared.holds(take.movie) { return why }
            if placing || over?.take.id == take.id { return "Finish recording into this take first" }
            if isExporting(take) { return "\(take.title) is being exported. Try again when it's done." }
            if let why = jobs.busy(take.movie) { return why }
            // Their files are still being written beside it.
            if let who = call.coming(take.name) { return "\(who)'s part is still coming in. Try again in a moment." }
        }
        return nil
    }

    /// All of the take that is open in the editor.
    func trashOpenTake() {
        guard let edit else { return }
        edit.pause()
        askTrash([edit.take])
    }

    func answerLastTake(_ take: TakeItem, _ choice: EverywhereSheet.Choice) -> String? {
        if choice == .cancel { return nil }
        if let why = lastTakeBlock(take) { return why }
        if choice == .everywhere {
            guard FootageHandoff.findTool() != nil else { return "Footage is unavailable. Try again when it is connected." }
            trashEverywhere([take])
        } else {
            trash([take])
        }
        return nil
    }

    func lastTakeBlock(_ take: TakeItem) -> String? {
        guard state == .idle else { return "Stop recording first." }
        guard library.takes.contains(where: { $0.id == take.id }), FileManager.default.fileExists(atPath: take.movie.path) else {
            return "This take moved or is no longer available. Check the Cutting room."
        }
        if erasing { return "Footage is moving copies to the Trash. Try again when it finishes." }
        if backups.status != nil { return "A library backup is running. Try again when it finishes." }
        let all = allOf([take])
        if let why = busy(all) { return why }
        if all.contains(where: { transcribing.contains($0.name) }) { return "OpenCam is making a transcript. Try again when it finishes." }
        if all.contains(where: { isBusy($0.name) }) { return "This take is still being copied or sent. Try again when it finishes." }
        if let edit, all.contains(where: { $0.id == edit.take.id }) {
            if edit.rooming.busy { return "A frame expansion is in progress. Try again when it finishes." }
            if edit.copying > 0 { return "Files are still being copied into this take. Try again when they finish." }
        }
        return nil
    }

    func trashPrompt(_ takes: [TakeItem], all: [TakeItem]) -> Trashing {
        let bytes = all.reduce(Int64(0)) { $0 + TakeLibrary.size((try? TakeLibrary.files(of: $1.movie)) ?? []) }
        return Trashing(takes: takes, question: TakeLibrary.trashQuestion(takes), details: TakeLibrary.trashDetails(takes, size: sizeText(bytes)) + footageNote(all), bytes: bytes)
    }

    /// Asks first.
    func askTrash(_ takes: [TakeItem]) {
        guard !takes.isEmpty else { return }
        let all = allOf(takes)
        if let why = busy(all) { return show(why) }
        var ask = trashPrompt(takes, all: all)
        guard hasFootage, !erasing else { return trashing = ask }
        Task {
            ask.copies = await Everywhere.copies(of: all.map(\.movie), tool: FootageHandoff.findTool())
            trashing = ask
        }
    }

    /// The person said yes.
    @discardableResult func trash(_ takes: [TakeItem], receipt: String? = nil) -> Bool {
        let all = allOf(takes)
        guard !all.isEmpty else { return false }
        if let why = busy(all) { show(why); return false }
        if let edit, all.contains(where: { $0.id == edit.take.id }) { closeEditor() }
        if let clip = footageRoom.clip(footageRoom.open), all.contains(where: { $0.movie == clip.file }) {
            footageRoom.closeClip()
        }
        footageRoom.pickNone()
        pickNone()
        // What was already copied or sent stays there.
        let copied = takes.contains { takeStatus[$0.name] == .saved && takeAfter[$0.name] == .copy }
        let what = takes.count == 1 ? "\(takes[0].title) is" : "\(takes.count) takes are"
        // A take that isn't there uses no clips. Put back and opened again, it does.
        for take in all { footageRoom.uses(take.name, title: take.title, []) }
        throwOut(all.map(\.movie), "\(what) in the Trash\(receipt == nil ? "" : ", with Footage's copy").\(copied ? " The copy in your other folder stays." : "")", receipt: receipt)
        return true
    }

    /// Parts nothing uses. They can be got back from the Trash.
    func cleanUp(_ parts: [TakeItem]) {
        // What is on disk decides, not what the window shows.
        Task {
            let now = await TakeLibrary.scan(library.root).0
            let safe = Set(TakeLibrary.unused(in: now.map(\.name), of: now).map(\.id))
            attempt {
                let parts = parts.filter { safe.contains($0.id) }
                try release(parts)
                for part in parts { try library.trash(part) }
            }
        }
    }

    // MARK: Quitting

    var mustFinish: Bool { active != nil || engine.state != .idle || placing }

    /// Stops and closes the take, then calls back. Gives up waiting after 10 s.
    func finishThen(_ done: @escaping () -> Void) {
        whenFinished = done
        // A timer, not the main queue: it also fires in the loop AppKit runs while quitting.
        let cap = Timer(timeInterval: 10, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tellFinished() }
        }
        RunLoop.main.add(cap, forMode: .common)
        if let active { _ = try? active.writer.save(active.session.take(at: engine.currentTime)) }
        engine.stop()  // does nothing if it is already finishing
    }

    private func tellFinished() {
        let done = whenFinished
        whenFinished = nil
        done?()
    }

    func willQuit() {
        rooms.leave()
        rough.quit()
        jobs.quit()
        handoff.detachPending()
    }

    // MARK: Marks

    private func mark(_ body: (TakeSession, Double) -> String?) {
        guard isTaking, let active else { return }
        let before = liveStep("")
        guard let message = body(active.session, engine.currentTime) else { return }
        if let before { push(.init(name: message, marks: before.marks)) }
        show(message)
        marksChanged()
    }

    /// For marks that add something: it can be adjusted for the next few seconds.
    private func addMark(_ body: (TakeSession, Double) -> String?) {
        mark { session, t in
            guard let message = body(session, t) else { return nil }
            select(session.marks.isEmpty ? nil : .mark(session.marks.count - 1))
            return message
        }
    }

    // MARK: Notes while recording

    /// A double-click on the live picture, at a place in the frame. The note is about what is on screen then: the paused take's picture, or what is being recorded.
    /// Recording goes on. Nothing is kept until there are words.
    func addTakeNote(x: Double, y: Double) {
        guard isTaking, active != nil else { return }
        keepTakeNote()
        let at = shownTime
        playback.stop()
        typingNote = TakeNoteDraft(Note.new(at: at, x: x, y: y, beside: liveNotes))
    }

    /// When what is on screen was recorded: the paused take's picture, or what is being recorded now.
    private var shownTime: Double {
        guard let playhead = clock.bar.playhead, PreviewNSView.showsPlayback(paused: pausedHere, loaded: playbackLoaded, playhead: true) else { return engine.currentTime }
        return playback.isPlaying ? playback.time : playhead
    }

    /// End now on a note that is still on. It stops at this moment of the take, which goes on.
    func endTakeNote(_ id: UUID) {
        guard isTaking, let i = liveNotes.firstIndex(where: { $0.id == id }) else { return }
        guard let ended = liveNotes[i].ended(at: shownTime) else { return show(pausedHere ? "Move past the start of the note first" : "The note just started") }
        liveNotes[i] = ended
        saveTakeNotes()
        show("Note ended")
    }

    /// Dragged to here, as shares of the frame. Saved when the drag is over.
    func moveTakeNote(_ id: UUID, to p: CGPoint, done: Bool) {
        guard isTaking, let i = liveNotes.firstIndex(where: { $0.id == id }) else { return }
        (liveNotes[i].x, liveNotes[i].y) = (min(p.x, 1 - liveNotes[i].width), min(p.y, 1 - liveNotes[i].height))
        if done { saveTakeNotes() }
    }

    /// End now while it's being typed: its words are kept too.
    func endTakeNote(typing draft: TakeNoteDraft) {
        keepTakeNote(draft)
        endTakeNote(draft.note.id)
    }

    /// So they are there if the app goes away in the middle of the take.
    private func saveTakeNotes() { active?.note?.change { $0.notes = liveNotes } }

    /// Enter, clicking away, or the end of the take. No words make no note.
    func keepTakeNote(_ draft: TakeNoteDraft? = nil) {
        guard let typing = typingNote, draft == nil || draft === typing else { return }
        typingNote = nil
        guard !throwAway, active != nil, let note = typing.kept(on: scene.picture) else { return }
        liveNotes.append(note)
        saveTakeNotes()
        show("Note added")
    }

    func dropTakeNote(_ draft: TakeNoteDraft) {
        if typingNote === draft { typingNote = nil }
    }

    private static let selectSeconds = 6.0

    /// `clicked`: the person picked it. A mark the app selected (a Scrap, a cut just made) goes after a few seconds, even while paused.
    private func select(_ ref: MarkRef?, clicked: Bool = false) {
        selection = ref
        selectionClicked = clicked && ref != nil
        selectedUntil = Date().addingTimeInterval(Self.selectSeconds)
        showSelection()
    }

    /// A clicked mark stays while paused, for Don't cut. Anything else goes when its time is up.
    nonisolated static func keepsSelection(dragging: Bool, expired: Bool, paused: Bool, clicked: Bool) -> Bool {
        dragging || !expired || paused && clicked
    }

    private func showSelection() {
        if !Self.keepsSelection(dragging: drag != nil, expired: Date() > selectedUntil, paused: pausedHere, clicked: selectionClicked) { selection = nil }
        let now = engine.currentTime
        let span = selection.flatMap { active?.session.span(of: $0, now: now) }
        if span == nil { selection = nil }
        if clock.selected != span { clock.selected = span }
    }

    /// Option and an arrow. False when no mark is selected.
    private func nudge(_ seconds: Double, end: Bool) -> Bool {
        guard isTaking, let session = active?.session, let ref = selection,
              let span = session.span(of: ref, now: engine.currentTime) else { return false }
        if let step = liveStep("Move Mark") { push(step) }
        session.move(ref, end ? .end : .start, to: (end ? span.upperBound : span.lowerBound) + seconds, now: engine.currentTime)
        select(ref, clicked: selectionClicked)
        marksChanged()
        return true
    }

    /// Times are seconds on the timeline strip.
    /// False: there is no mark there.
    @discardableResult
    func dragMark(from grab: Double, to time: Double, tolerance: Double) -> Bool {
        guard isTaking, let session = active?.session else { drag = nil; return false }
        let now = engine.currentTime
        if drag == nil {
            guard let hit = session.hit(at: grab, tolerance: tolerance, selected: selection, now: now),
                  let span = session.span(of: hit.ref, now: now) else { return false }
            clock.bar.picked = nil
            if let step = liveStep("Move Mark") { push(step) }
            let edge = hit.part == .end ? span.upperBound : span.lowerBound
            drag = (hit.ref, hit.part, grab, edge)
            select(hit.ref, clicked: true)
        }
        guard let drag, time != drag.grab else { return true }
        session.move(drag.ref, drag.part, to: drag.start + time - drag.grab, now: now)
        // Paused, the picture follows the edge.
        if pausedHere, let span = session.span(of: drag.ref, now: now) { setPlayhead(drag.part == .end ? span.upperBound : span.lowerBound) }
        clock.take = session.take(at: now)
        showSelection()
        return true
    }

    /// A click picks the sentence there, a drag what it goes over. What Scrap cuts stays the same.
    /// Going back to an older part pauses a new take. Paused, a click also moves the playhead.
    func pickOnBar(from a: Double, to b: Double) {
        let length = clock.take?.duration ?? 0
        let low = min(max(0, min(a, b)), length), high = min(max(a, b), length)
        let new = a != b ? (low < high ? low...high : nil) : a > length ? nil : clock.bar.sentences.last { $0.contains(a) }
        if clock.bar.picked != new { clock.bar.picked = new }
        guard isTaking, fullRecorder else { return }
        var paused = state == .paused
        if state == .recording, let new, Self.pausesForPick(new, last: clock.bar.sentences.last, growing: growingScrap) {
            engine.pause()
            paused = true
        }
        guard paused, a == b else { return }
        if selection != nil { select(nil) }
        setPlayhead(min(max(0, a), length))
    }

    /// The Scrap that X again makes longer.
    private var growingScrap: ClosedRange<Double>? {
        guard let done = clock.bar.done else { return nil }
        guard let next = clock.bar.next else { return done }
        return min(done.lowerBound, next.lowerBound)...max(done.upperBound, next.upperBound)
    }

    func zoomBar(_ k: Double) { clock.place.zoom(by: k, clock.take?.duration ?? 0) }

    func cutPicked() {
        guard let span = clock.bar.picked else { return }
        clock.bar.picked = nil
        addMark { s, _ in s.cut(span) ? "Cut" : nil }
    }

    func endDrag() {
        guard let ref = drag?.ref else { return }
        drag = nil
        select(ref, clicked: true)
        marksChanged()
    }

    private func marksChanged() {
        guard let active else { return }
        cutting = active.session.cutIn != nil
        clock.take = active.session.take(at: engine.currentTime)
        updateBar()
        refreshSkipping()
        autosave()
    }

    /// What the recording bar shows besides the take.
    private func updateBar() {
        guard let session = active?.session, isTaking else { return }
        let now = engine.currentTime, from = max(0, now - RecordingBar.seconds)
        let rule = markSettings.scrap, words = clock.bar.said
        var bar = clock.bar
        bar.sentences = RecordingBar.join(bar.sentences, session.sentences(from: from, to: now, rule: rule, words: words), from: from)
        if !fullRecorder {
            bar.sound = session.sound(since: from).map { .init(t: $0.t, db: $0.db) }
        } else {
            let shown = clock.place.range(now)
            bar.sound = words.isEmpty ? RecordingBar.fewer(session.sound(since: shown.lowerBound).prefix { $0.t <= shown.upperBound }.map { .init(t: $0.t, db: $0.db) }) : []
        }
        let span = session.scrapSpan(at: now, rule: rule, words: words)
        bar.next = span.end - span.start > 0.2 ? span.start...(span.again.flatMap { session.span(of: .mark($0), now: now)?.lowerBound } ?? span.end) : nil
        bar.done = span.again.flatMap { session.span(of: .mark($0), now: now) }
        clock.bar = bar
    }

    private func addPicture(_ image: CGImage, _ t: Double) {
        guard isTaking else { return }
        clock.bar.add(.init(image: image, t: t))
    }

    func scrap() {
        addMark { s, t in
            let span = s.scrapSpan(at: t, rule: markSettings.scrap, words: clock.bar.said)
            guard s.scrap(at: t, rule: markSettings.scrap, words: clock.bar.said) else {
                show("Nothing left to cut")
                return nil
            }
            clock.place.reach(back: span.start, t)
            return span.again != nil ? "Cut one more sentence" : "Cut last sentence"
        }
    }
    func markIn() {
        mark { s, t in
            s.markIn(at: max(0, t - markSettings.cutInBack))
            select(.open)
            return "Cut starts here"
        }
    }
    func markOut() {
        addMark { s, t in
            let end = t - markSettings.cutOutBack
            // A cut shorter than the trim keeps its full length.
            return s.markOut(at: end > (s.cutIn ?? 0) ? end : t) ? "Cut marked" : nil
        }
    }
    /// In the Studio: a moment to come back to when it's edited.
    func marker() {
        mark { s, t in
            guard s.marker(at: t) else { return nil }
            // The window that says it is away: the pill does.
            if present.isAway { present.say(.done("Marker added")) }
            return "Marker"
        }
    }
    /// Everybody sees it for a moment. While recording it is saved with the take too.
    func react(_ emoji: String, from: String? = nil) {
        reactions.show(emoji)
        if from == nil { call.react(emoji) }
        if isTaking, over == nil, let active { active.session.react(emoji, from: from, at: engine.currentTime) }
    }
    /// A banner, logo or picture came on or went away: the take says when, and it's a layer after Stop.
    private func noteShown(_ item: OnScreenItem, _ on: Bool) {
        guard isTaking, over == nil, inPodcast, let active else { return }
        let t = engine.currentTime
        if !on { return active.session.hide(item.id, at: t) }
        attempt { active.session.show(item.id, try onScreen.layer(item, for: active.files.movie, in: scene.picture?.size), at: t) }
    }

    // MARK: Behind the tiles

    private func ground(_ item: OnScreenItem) -> SceneModel.Ground? { onScreen.url(item).map { .init(id: item.id, url: $0) } }

    private func useBackground(_ item: OnScreenItem?) {
        let new = item.flatMap(ground)
        scene.use(ground: isTaking ? new.flatMap { g in active.flatMap { withFile(g, for: $0.files.movie) } } : new)
        // It may not have worked.
        onScreen.keepBackground(scene.ground?.id)
    }

    /// With a copy of the picture in the project of the take at `movie`. nil: that didn't work, and the plain color shows. Record has none of it.
    private func withFile(_ g: SceneModel.Ground, for movie: URL) -> SceneModel.Ground? {
        var new = g
        new.file = nil
        guard scene.podcast else { return new }
        do {
            new.file = try ProjectAssets.add(g.url, for: movie).file
            return new
        } catch {
            problem = "Could not use the background: \(error.localizedDescription)"
            return nil
        }
    }

    func keeper() { addMark { s, t in s.keeper(at: t); return "Starred" } }
    /// While typing, Cmd+Z is the usual text undo.
    private var text: NSTextView? { window?.firstResponder as? NSTextView }
    func menuUndo() { undoOrRedo(undo: true) }
    func menuRedo() { undoOrRedo(undo: false) }

    private func undoOrRedo(undo: Bool) {
        if text != nil, !(text is WordsView) {
            let m = text?.undoManager
            if undo { m?.undo() } else { m?.redo() }
        } else if isTaking {
            undo ? self.undo() : redo()
        } else if undo, edit == nil, trashed != nil {
            putBack()
        } else if let edit, over == nil, !placing, let name = undo ? edit.undo() : edit.redo() {
            show("\(undo ? "Undid" : "Redid"): \(name)")
        }
    }

    // MARK: Undo while recording

    /// The marks or the layout, as they were before something was done. Never both: undoing a mark leaves the layout alone.
    struct LiveStep {
        let name: String
        var marks: TakeSession.Marks?
        var scene: SceneModel.Saved?
    }
    @Published private(set) var livePast: [LiveStep] = []
    @Published private(set) var liveFuture: [LiveStep] = []

    private func liveStep(_ name: String) -> LiveStep? { active.map { .init(name: name, marks: $0.session.saved) } }
    private func sceneStep(_ name: String) -> LiveStep? { active.map { _ in .init(name: name, scene: scene.saved) } }

    /// Presenter mode, a screen or a person changed the layout. Going back to one from before that would take it out of the take.
    private func sceneMoved() {
        livePast.removeAll { $0.scene != nil }
        liveFuture.removeAll { $0.scene != nil }
    }

    private func push(_ step: LiveStep) {
        livePast = Array((livePast + [step]).suffix(History.depth))
        liveFuture = []
    }

    private func sceneWillChange(_ moving: Bool) {
        guard isTaking, let step = sceneStep(moving ? "Move" : "Layout") else { return }
        // One drag is one step.
        defer { lastMove = moving ? Date() : .distantPast }
        if moving, Date().timeIntervalSince(lastMove) < 1 { return }
        push(step)
    }

    func undo() { live(&livePast, &liveFuture, "Undid") }
    func redo() { live(&liveFuture, &livePast, "Redid") }

    private func live(_ from: inout [LiveStep], _ to: inout [LiveStep], _ word: String) {
        guard isTaking, let active, let step = from.last, let now = step.scene == nil ? liveStep(step.name) : sceneStep(step.name) else { return }
        from.removeLast()
        to.append(now)
        if let marks = step.marks { active.session.saved = marks }
        if let old = step.scene { scene.restore(old) }
        select(nil)
        show("\(word): \(step.name)")
        marksChanged()
    }
    func back() { prompter.back(markSettings.backLines) }

    private func prompterMoved(_ from: Int, _ to: Int, _ how: PrompterMove) {
        guard isTaking, let session = active?.session else { return }
        let t = engine.currentTime
        let before = liveStep("Back Line")
        let retake = to < from && (how == .click || how == .back) && session.retake(from: from, to: to, at: t)
        session.moved(to: to, at: t)
        if retake {
            if let before { push(before) }
            show("Back to line \(to + 1). The last try is marked to cut.")
            select(.mark(session.marks.count - 1))
            marksChanged()
        }
    }

    func show(_ message: String) {
        flashCount += 1
        let mine = flashCount
        flash = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.flashCount == mine { self.flash = nil }
            }
        }
    }

    // MARK: Paused

    /// The current part is paused: the recording screen is a small editor.
    var pausedHere: Bool { state == .paused && fullRecorder }

    /// Reads the take so far. The file is still open and grows, so it is read again at every pause.
    private func loadPlayback() {
        guard pausedHere, let movie = liveMovie else { return }
        playbackLoads += 1
        let mine = playbackLoads
        playbackLoading = true
        Task { [weak self] in
            guard let self else { return }
            // Checked before the item goes on the player: a late load must not hold the file while recording, or replace a newer one.
            let ok = await self.playback.load(movie) { [weak self] in mine == self?.playbackLoads && self?.pausedHere == true }
            guard mine == self.playbackLoads else { return }
            self.playbackLoading = false
            guard ok, self.pausedHere else {
                // Nothing to show yet. What an earlier pause loaded is not kept.
                self.playback.stop()
                self.playback.player.replaceCurrentItem(with: nil)
                self.playbackLoaded = false
                self.playWhenLoaded = false
                return
            }
            self.playbackLoaded = true
            self.refreshSkipping()
            if let at = self.clock.bar.playhead { self.playback.seek(to: at) }
            if self.playWhenLoaded {
                self.playWhenLoaded = false
                self.togglePlayback()
            }
        }
    }

    /// Stops playback and lets go of the file, before recording again or closing the take.
    func endPlayback() {
        playbackLoads += 1
        playbackLoading = false
        playWhenLoaded = false
        followingPlayback = false
        playback.stop()
        playback.skipping = []
        if playback.player.currentItem != nil { playback.player.replaceCurrentItem(with: nil) }
        if playbackLoaded { playbackLoaded = false }
        if clock.bar.playhead != nil { clock.bar.playhead = nil }
    }

    private func setPlayhead(_ t: Double) {
        if clock.bar.playhead != t { clock.bar.playhead = t }
        if playbackLoaded { playback.seek(to: t) }
    }

    /// With the cuts hidden, playback jumps over them.
    private func refreshSkipping() {
        let cuts = pausedHere && !clock.bar.showCuts ? (clock.take?.marks ?? []).compactMap { mark -> ClosedRange<Double>? in
            if case let .cut(a, b, _, _) = mark { return a...max(a, b) } else { return nil }
        } : []
        if playback.skipping != cuts { playback.skipping = cuts }
    }

    /// Space while paused. From the playhead, or from the start of the last sentence.
    /// After playing to the end, from the start of the last sentence again. Past what the file holds yet, from just before its end.
    func togglePlayback() {
        guard pausedHere else { return }
        if playback.isPlaying { return playback.stop() }
        guard playbackLoaded else {
            if playbackLoading { playWhenLoaded = true } else { show("Nothing to play yet") }
            return
        }
        refreshSkipping()
        // The last sentence that plays: one inside a hidden cut would be jumped over at once.
        let last = clock.bar.sentences.last { PausedPlayback.skip($0.lowerBound, playback.skipping) == nil }?.lowerBound
        setPlayhead(PausedPlayback.start(at: clock.bar.playhead ?? last ?? 0, duration: playback.duration, ranToEnd: playback.ranToEnd, lastSentence: last))
        playback.play()
    }

    /// Return while paused. Recording carries on at the end of the take, as one video.
    func continueRecording() {
        guard state == .paused else { return }
        endPlayback()
        engine.resume()
        if fullRecorder { clock.place.live() }
    }

    /// The playhead is on a split, so S takes it away. With no playhead, the end of the take.
    var onSplit: Bool {
        guard let session = active?.session else { return false }
        let at = clock.bar.playhead ?? engine.currentTime
        return session.splits.contains { abs($0 - at) <= 0.15 }
    }

    /// S while paused: splits at the playhead, or takes away the split there.
    func splitHere() {
        guard pausedHere else { return }
        mark { s, t in
            let at = clock.bar.playhead ?? t
            if s.removeSplit(near: at) { return "Split removed" }
            return s.split(at: at) ? "Split" : nil
        }
    }

    /// The selected mark is a cut, or a cut still open.
    var selectedIsCut: Bool {
        guard let ref = selection, let session = active?.session else { return false }
        switch ref {
        case .open: return session.cutIn != nil
        case let .mark(i):
            guard session.marks.indices.contains(i), case .cut = session.marks[i] else { return false }
            return true
        }
    }

    /// The selected cut stays in the video after all. It is kept, switched off, and Cmd Z brings it back.
    func dontCut() {
        guard pausedHere, selectedIsCut, let ref = selection else { return }
        mark { s, _ in s.remove(ref) ? "Brought back" : nil }
        select(nil)
    }

    /// H while paused, and the Show cuts switch.
    func setShowCuts(_ on: Bool, say: Bool = false) {
        clock.bar.showCuts = on
        refreshSkipping()
        if say { show(on ? "Cuts shown" : "Cuts hidden") }
    }

    // MARK: Script

    func openScript() {
        guard state == .idle else { return show("Stop the take first") }
        guard window?.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md"), .plainText].compactMap { $0 }
        panel.allowsMultipleSelection = false
        // Where to start looking: set once with `defaults write local.recorder scriptFolder <path>`.
        if let folder = UserDefaults.standard.string(forKey: "scriptFolder") {
            let start = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
            if FileManager.default.fileExists(atPath: start.path) { panel.directoryURL = start }
        } else if FileManager.default.fileExists(atPath: scripts.folder.path) {
            panel.directoryURL = scripts.folder
        }
        let chosen: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            MainActor.assumeIsolated {
                if response == .OK, let url = panel.url { self?.loadScript(url) }
            }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: chosen)
        } else {
            panel.begin(completionHandler: chosen)
        }
    }

    private var canSwitch: Bool {
        guard state == .idle else { show("Stop the take first"); return false }
        return window?.attachedSheet == nil
    }

    // MARK: Editing the script, also while recording

    /// An empty one, with the cursor in it.
    func newScript() {
        guard window?.attachedSheet == nil, endScriptEdit(keep: true) else { return }
        prompter.load(PrompterScript(text: "", title: "", url: nil))
        edit(ScriptDraft(file: nil))
    }

    /// The Generate Script sheet. What it writes opens as a new file, never over the one that is open.
    func generateScript() {
        if let why = Self.cantGenerate(idle: state == .idle, writing: scriptMaker.working != nil) { return show(why) }
        guard window?.attachedSheet == nil, !showGenerate else { return }
        scriptMaker.refresh()
        scriptMaker.problem = nil
        showGenerate = true
    }

    /// Writes three versions in the background; the script panel shows them to pick from. The sheet has already closed; the script panel shows the write.
    /// With `again`, another of that script, from the same choices.
    func startGenerating(again script: URL? = nil) {
        guard state == .idle, !scriptMaker.writingScript else { return }
        // If the open edit can't be saved, nothing starts. The save says why.
        guard endScriptEdit(keep: true) else { return }
        // The script panel is in Record. An open take stays open.
        if elsewhere { go(.record) }
        if edit != nil, over == nil { say("Generating script. It will be in the Studio.") }
        if prompter.layout == .hidden { prompter.layout = .side }
        // With the editor open and no script, the side panel isn't there to show it.
        if over != nil, prompter.script == nil { say("Generating script...") }
        let chosen = prompter.layout
        Task {
            // A take may have started since the click.
            guard state == .idle else { return }
            if let script { await scriptMaker.again(script) } else { await scriptMaker.generate() }
            // The three versions are waiting in the script panel; it opens on Use This.
            // The panel moves to the side only when nothing else has changed it since Generate.
            if scriptMaker.choices != nil { prompter.layout = PrompterLayout.whenPicking(now: prompter.layout, atStart: chosen, idle: state == .idle) }
        }
    }

    /// Why Generate Script can't open now: never during a take, and one script at a time.
    nonisolated static func cantGenerate(idle: Bool, writing: Bool) -> String? {
        if !idle { return "Stop the take first" }
        if writing { return "Still writing a script" }
        return nil
    }

    /// Puts the cursor in the script, at a line.
    func editScript(at line: Int? = nil) {
        guard window?.attachedSheet == nil, prompter.draft == nil else { return }
        guard let script = prompter.script else { return newScript() }
        guard let url = script.url else { return edit(ScriptDraft(file: nil, text: script.text, lines: script.lines, line: line ?? prompter.currentLine)) }
        do { edit(ScriptDraft(file: try ScriptFile(url), lines: script.lines, line: line ?? prompter.currentLine)) } catch {
            problem = "Could not open \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func edit(_ draft: ScriptDraft) {
        if elsewhere { go(.record) }
        showHelp = false
        showWhatsNew = false
        if prompter.layout == .hidden { prompter.layout = .side }
        if UserDefaults.standard.bool(forKey: "pauseToEdit"), state == .recording {
            togglePause()
            draft.paused = true
        }
        prompter.draft = draft
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.clicked(event) }
            return event
        }
    }

    /// A click anywhere else keeps the edit. Most of the window takes no focus, so nothing else would end it.
    private func clicked(_ event: NSEvent) {
        guard prompter.draft != nil, let window, event.window === window, let text = window.firstResponder as? ScriptTextView else { return }
        let hit = window.contentView.flatMap { $0.hitTest($0.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow) }
        if let hit, let box = text.enclosingScrollView, hit.isDescendant(of: box) { return }
        endScriptEdit(keep: true)
    }

    /// false: it could not be saved, and is still open.
    @discardableResult
    func endScriptEdit(keep: Bool) -> Bool {
        guard let draft = prompter.draft else { return true }
        if keep, draft.changed, !save(draft) { return false }
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        prompter.draft = nil
        if window?.firstResponder is ScriptTextView { window?.makeFirstResponder(nil) }
        if draft.paused, state == .paused { togglePause() }
        return true
    }

    private func save(_ draft: ScriptDraft) -> Bool {
        let old = prompter.script?.lines ?? [], title = prompter.script?.title ?? ""
        // Text that is all formatting would leave nothing to read.
        guard !PrompterScript(text: draft.text, title: "", url: nil).lines.isEmpty else {
            if draft.file != nil { problem = "The script was empty, so your change was not saved." }
            return true
        }
        do {
            let url: URL
            if let file = draft.file {
                do {
                    try file.save(draft.text)
                    url = file.url
                } catch {
                    url = try ScriptFile.create(title: title, text: draft.text, in: scripts.folder)
                    problem = "\(file.url.lastPathComponent) could not be changed, so your version is saved as a new script, \(url.lastPathComponent)."
                }
            } else {
                url = try ScriptFile.create(title: title, text: draft.text, in: scripts.folder)
            }
            let script = PrompterScript(text: draft.text, title: url.deletingPathExtension().lastPathComponent, url: url)
            use(script, line: ScriptFile.place(of: prompter.currentLine, from: old, to: script.lines))
            scripts.used(url)
            return true
        } catch {
            problem = "Could not save the script: \(error.localizedDescription)"
            return false
        }
    }

    /// Changes the open script the way a line edit does: the same save, and the reader's place is kept. `make` gets the script as it is now.
    /// When it throws, nothing was changed.
    func changeScript(_ make: (String) throws -> String) throws {
        guard endScriptEdit(keep: true) else { throw Trouble("The line you are editing could not be saved, so nothing was changed.") }
        guard let script = prompter.script else { throw Trouble("There is no script open.") }
        let draft = ScriptDraft(file: try script.url.map(ScriptFile.init), text: script.text)
        draft.text = try make(draft.text)
        guard !PrompterScript(text: draft.text, title: "", url: nil).lines.isEmpty else { throw Trouble("That would leave nothing to read, so nothing was changed.") }
        guard save(draft) else { throw Trouble("The script could not be saved, so nothing was changed.") }
    }

    /// The same for a script that may not be the open one: the open take's. It never makes a new file. When it can't be saved, it throws and nothing was changed.
    func changeScript(at file: URL, _ make: (String) throws -> String) throws {
        func isOpen() -> Bool { prompter.script?.url.map { ScriptChatStore.Key(url: $0, title: "") == ScriptChatStore.Key(url: file, title: "") } ?? false }
        if isOpen(), !endScriptEdit(keep: true) { throw Trouble("The line you are editing could not be saved, so nothing was changed.") }
        let script = try ScriptFile(file), new = try make(script.text)
        guard !PrompterScript(text: new, title: "", url: nil).lines.isEmpty else { throw Trouble("That would leave nothing to read, so nothing was changed.") }
        try script.save(new)
        // The reader has it too: it shows there, at the same place.
        guard isOpen(), let old = prompter.script else { return }
        let now = PrompterScript(text: new, title: old.title, url: old.url)
        use(now, line: ScriptFile.place(of: prompter.currentLine, from: old.lines, to: now.lines))
    }

    /// Opens or closes the chat about the open take's script.
    func toggleEditorChat() {
        guard let edit else { return }
        editorChat.model.wantsTyping = edit.showOverlays || edit.inspector != .chat
        edit.toggleChat()
    }

    private func use(_ script: PrompterScript, line: Int) {
        scriptChat.follow(script)
        prompter.load(script, line: line)
        active?.session.edited(.init(path: script.url?.path, title: script.title, lines: script.lines), line: prompter.currentLine, at: engine.currentTime)
    }

    /// Only ones written here: other files may be linked to by their name.
    var canRenameScript: Bool {
        guard let script = prompter.script else { return false }
        return script.url.map { $0.deletingLastPathComponent().standardizedFileURL.path == scripts.folder.standardizedFileURL.path } ?? true
    }

    func renameScript(_ title: String) {
        guard canRenameScript, let script = prompter.script, title != script.title, !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard let url = script.url else { return prompter.load(PrompterScript(text: "", title: title, url: nil)) }
        let new = url.deletingLastPathComponent().appendingPathComponent(ScriptFile.fileName(title)).appendingPathExtension(url.pathExtension)
        guard new != url else { return }
        do {
            try FileManager.default.moveItem(at: url, to: new)
            use(try PrompterScript.load(new), line: prompter.currentLine)
            scripts.used(new)
        } catch {
            problem = "Could not rename the script: \(error.localizedDescription)"
        }
    }

    func openRecent(_ url: URL) {
        guard canSwitch else { return }
        loadScript(url)
    }

    /// A script Generate Script just wrote. It goes in Recent Scripts first, so it is not lost when the window can't switch now.
    func openGenerated(_ url: URL) {
        scripts.used(url)
        openRecent(url)
        if let about = scriptMaker.made(url)?.about { content.wrote(url, about: about) }
        if prompter.script?.url?.standardizedFileURL.path != url.standardizedFileURL.path { show("The new script is in Recent Scripts.") }
    }

    private func loadScript(_ url: URL) {
        guard endScriptEdit(keep: true) else { return }
        if elsewhere { go(.record) }  // where the script is read
        do {
            let script = try PrompterScript.load(url)
            guard !script.lines.isEmpty else {
                problem = "\(url.lastPathComponent) has no text to read."
                return
            }
            prompter.load(script)
            scripts.used(url)
            if prompter.layout == .hidden { prompter.layout = .side }
        } catch {
            problem = "Could not open \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func closeScript() {
        guard canSwitch, endScriptEdit(keep: true) else { return }
        prompter.clear()
    }

    /// The chat is in the script's own panel, so with the script over the picture it moves to the side.
    func toggleScriptChat() {
        let shown = scriptChat.isOpen && prompter.layout == .side
        if !shown, prompter.layout != .side { setScriptLayout(.side) }
        scriptChat.wantsTyping = !shown
        scriptChat.isOpen = !shown
    }

    func setScriptLayout(_ layout: PrompterLayout) {
        guard endScriptEdit(keep: true) else { return }
        openInRecord()  // only Record has a place for the script
        prompter.layout = layout
    }
    func nextLayout() { setScriptLayout(prompter.layout.next) }

    // MARK: Disk

    private func checkDisk() {
        let movie = active?.files.movie, root = library.root
        Task { [weak self] in
            let (free, size) = await Task.detached(priority: .utility) {
                (Self.freeSpace(root), movie.map(Self.fileSize))
            }.value
            self?.diskMeasured(free: free, size: size, of: movie)
        }
    }

    private func diskMeasured(free: Int64?, size: Int64?, of movie: URL?) {
        if clock.freeSpace != free { clock.freeSpace = free }
        if let size, movie == active?.files.movie { clock.fileSize = size }
        let left = isTaking && movie != nil ? Self.minutesLeft(free: free, size: size, seconds: clock.time) : nil
        // By the pill too: at first, and once more near the end.
        if let left, left <= Self.warnMinutes, diskLeft ?? 99 > Self.warnMinutes || left <= 5 && diskLeft ?? 99 > 5 { sayAnywhere(Self.diskWords(left), trouble: true) }
        if diskLeft != left { diskLeft = left }
        let low = free.map { $0 < Self.warnBytes } ?? false || left.map { $0 <= Self.warnMinutes } ?? false
        if low != lowDisk { lowDisk = low }
        if let free, free < Self.stopBytes, isTaking {
            end(.fullDisk)
            problem = "Stopped: the disk is almost full. The take is safe."
        }
    }

    private nonisolated static func fileSize(_ url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// On the disk that holds the recordings. nil when it cannot be measured.
    nonisolated static func freeSpace(_ root: URL) -> Int64? {
        var path = root.path
        while path != "/", !FileManager.default.fileExists(atPath: path) { path = (path as NSString).deletingLastPathComponent }
        // A fresh URL each time: URLs cache these values.
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard let v = try? url.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) else { return nil }
        // The first is 0 on disks that are not APFS.
        if let important = v.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return v.volumeAvailableCapacity.map(Int64.init)
    }

    // MARK: Hotkeys

    /// True when the key was ours.
    func handleKey(_ event: NSEvent) -> Bool {
        // The question about ending the recording: Return and Esc keep it. Every other key is as always.
        if ending != nil, event.window === window, [53, 36, 76].contains(event.keyCode), event.modifierFlags.isDisjoint(with: [.command, .control, .option]) {
            keepRecording()
            return true
        }
        // A part of the editor being dragged goes back.
        if event.keyCode == 53, event.window === window, edit?.tiling.cancel() == true { return true }
        // While the guide is open its keys page through it, and none reach the recording commands.
        if showWhatsNew, asked == nil, event.window === window, window?.attachedSheet == nil {
            if event.modifierFlags.contains(.command) { return false }
            let last = WhatsNewGuide.pages.count - 1
            switch event.keyCode {
            case 53: closeWhatsNew()
            case 123: whatsNewPage = max(whatsNewPage - 1, 0)
            case 124, 36: if whatsNewPage < last { whatsNewPage += 1 } else if event.keyCode == 36 { closeWhatsNew() }
            default: break
            }
            return true
        }
        // The invite is over the window: Return starts and Esc cancels, and no key reaches the recording commands.
        if invite.isOpen, asked == nil, event.window === window, window?.attachedSheet == nil {
            return invite.key(event.keyCode, command: event.modifierFlags.contains(.command), typing: window?.firstResponder is NSText)
        }
        // The tour is drawn over the window: its keys work, and none go on to the recording commands.
        if tour.isOpen, !showHelp, event.window === window, window?.attachedSheet == nil {
            if event.modifierFlags.contains(.command) { return false }
            _ = tour.press(event.keyCode)
            return true
        }
        if asked != nil, event.window === window, event.modifierFlags.isDisjoint(with: [.command]) {
            if event.keyCode == 53 { asked = nil }
            return true
        }
        // Nothing else in the window takes plain keys, so macOS would beep at them, into the mic.
        if prompter.draft != nil, event.window === window, event.modifierFlags.intersection([.command, .control, .option]) == .command, isTaking,
           [".", "r"].contains(event.charactersIgnoringModifiers ?? "") { return act(event) }
        if let typingNote, event.window === window, window?.attachedSheet == nil {
            switch TakeNoteDraft.key(event.modifierFlags, event.keyCode, event.charactersIgnoringModifiers ?? "", inBox: text != nil) {
            case .take: return act(event)
            case .drop: dropTakeNote(typingNote); return true
            case .nothing: return true
            case .box: break
            }
        }
        return ours(event) && (act(event) || Self.beeps(event.modifierFlags, event.keyCode))
    }

    /// Keys macOS would answer with a beep. Tab moves around, and Command and Control belong to the menus.
    nonisolated static func beeps(_ modifiers: NSEvent.ModifierFlags, _ key: UInt16) -> Bool {
        modifiers.isDisjoint(with: [.command, .control]) && key != 48
    }

    /// Typed at the main window, and not into text.
    private func ours(_ event: NSEvent) -> Bool {
        guard let window, !windowAway, event.window === window, window.attachedSheet == nil, NSApp.modalWindow == nil,
              !(window.firstResponder is NSText) || window.firstResponder is WordsView else { return false }
        return true
    }

    /// Opens the How to card, at an entry or a section.
    func explain(_ entry: String?) {
        if let entry, let (section, marked) = HelpCatalog.target(entry) {
            UserDefaults.standard.set(section, forKey: "helpSection")
            helpEntry = marked
        }
        showHelp = true
    }

    /// Settings has a button for it: the card is in the main window.
    func openHowTo(_ entry: String? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        explain(entry)
    }

    // MARK: Tour

    /// The tour must never turn the camera on, start a recording, change a take or open while one is being made.
    private var canTour: Bool {
        TourModel.canOpen(idle: state == .idle, recordingInto: over != nil, asked: asked != nil, placing: placing, sheet: window?.attachedSheet != nil)
    }

    /// Opens a tour by itself, once. True if it opened.
    @discardableResult func offerTour(_ kind: TourKind) -> Bool {
        guard canTour, !tour.isOpen, !tour.seen(kind) || tour.hasNew(kind) else { return false }
        if kind == .editor, edit == nil { return false }
        return tour.startIfDue(kind)
    }

    /// The stops that are new, for someone who has been around already.
    func offerNew(_ kind: TourKind) {
        guard tour.seen(kind) else { return }
        offerTour(kind)
    }

    /// Show Tour in the Help menu: the one for what is on screen.
    func showTour() { runTour(edit != nil && over == nil ? .editor : (room == .meetings ? .meetings : room == .jobs ? .jobHistory : .recording)) }

    func runTour(_ kind: TourKind) {
        guard canTour else { return show(state == .idle ? "Finish what you are doing first" : "The tour is not shown while you record") }
        if kind != .recording, kind != .jobHistory, kind != .meetings, edit == nil { return show("Open a take first, then the tour has something to show") }
        if kind == .recording, edit != nil { return show("Close the take first, to see the recording tour") }
        full.leave()
        showHelp = false
        showWhatsNew = false
        if kind == .recording { go(.record) }
        tour.start(kind)
    }

    /// Shows the editor panel for this stop, then restores the previous panel.
    private func tourPanel(_ panel: String?) {
        let defaults = UserDefaults.standard
        if let panel {
            if panelBeforeTour == nil { panelBeforeTour = defaults.string(forKey: "editTab") ?? "transcript" }
            if overlaysBeforeTour == nil { overlaysBeforeTour = edit?.showOverlays }
            edit?.showOverlays = panel == "overlays"
            if panel != "overlays" { defaults.set(panel, forKey: "editTab") }
        } else if let before = panelBeforeTour {
            defaults.set(before, forKey: "editTab")
            if let overlaysBeforeTour { edit?.showOverlays = overlaysBeforeTour }
            panelBeforeTour = nil
            overlaysBeforeTour = nil
        }
    }

    func act(_ event: NSEvent) -> Bool {
        if event.keyCode == 53, showHelp {
            if helpSearch.query.isEmpty { showHelp = false } else { helpSearch.query = "" }
            return true
        }
        if event.characters == "?" {
            if showHelp { showHelp = false } else { explain(Hovered.help) }
            return true
        }
        // Nothing is recorded from the Library by a key that plays a clip there.
        if footageRoom.shown != nil {
            return event.modifierFlags.isDisjoint(with: [.command, .control, .option]) && footageRoom.key(event.keyCode, event.charactersIgnoringModifiers?.lowercased() ?? "")
        }
        if event.keyCode == 53, scene.straightening { scene.straightening = false; return true }
        if event.keyCode == 53, let edit, edit.straightening != nil { edit.straightening = nil; return true }
        if event.keyCode == 53, showCamera { showCamera = false; return true }
        if event.keyCode == 53, over != nil {
            cancelOver()
            return true
        }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if modifiers == .command, key == ".", isTaking {
            if !event.isARepeat { end(.menu) }
            return true
        }
        if modifiers == .command, isTaking, over == nil, key == "r" || event.keyCode == 51 {
            if !event.isARepeat { end(key == "r" ? .restart : .cancel) }
            return true
        }
        if over == nil || looking != nil, showTakes {
            if modifiers == .command, key == "a", text == nil {
                pickAll()
                return true
            }
            if modifiers.isEmpty, event.keyCode == 53, !picked.isEmpty {
                pickNone()
                return true
            }
            if modifiers.isEmpty || modifiers == .command, event.keyCode == 51 || event.keyCode == 117, !pickedTakes.isEmpty,
               edit == nil || edit?.selection == nil && edit?.wordPick == nil && edit?.picked.isEmpty == true {
                if !event.isARepeat { askTrash(pickedTakes) }
                return true
            }
        }
        if let edit, over == nil, looking == nil { return modifiers.isEmpty && editKey(event, key, edit) }
        // The recording keys do nothing here: there is no picture to see what they did.
        if showTakes { return modifiers.isEmpty && takesKey(event, key) }
        if page == .jobs, looking != nil || over == nil {
            guard modifiers.isEmpty, event.keyCode == 53, jobs.page != nil else { return false }
            jobs.close()
            return true
        }
        if elsewhere { return false }
        if modifiers == .option, event.keyCode == 123 || event.keyCode == 124 {
            return nudge(event.keyCode == 123 ? -0.25 : 0.25, end: event.modifierFlags.contains(.shift))
        }
        guard modifiers.isEmpty else { return false }

        // In a room Space is the big button too, so it pauses and goes on. Playing back has its own button there.
        if inRoom, isTaking, over == nil, key == " " {
            if !event.isARepeat { if playback.isPlaying { togglePlayback() } else { roll() } }
            return true
        }
        // A paused new take is a small editor: Space plays, Return records again.
        if isTaking, let command = Self.pausedCommand(key: key, keyCode: event.keyCode, paused: state == .paused, over: !fullRecorder) {
            if !event.isARepeat {
                switch command {
                case .play: togglePlayback()
                case .continueRecording: continueRecording()
                case .split: splitHere()
                case .toggleCuts: setShowCuts(!clock.bar.showCuts, say: true)
                }
            }
            return true
        }

        if event.keyCode == 51 || event.keyCode == 117,
           let command = Self.deleteCommand(taking: isTaking, picked: clock.bar.picked != nil, paused: pausedHere, clickedCut: selectionClicked && selectedIsCut) {
            // Held down, or pressed twice, it must not cut and then bring the cut straight back.
            if !event.isARepeat {
                switch command {
                case .cutPicked: cutPicked()
                case .dontCut: dontCut()
                }
            }
            return true
        }
        // Paused, Delete with nothing to do is still the take's key: no system beep, even held down.
        if (event.keyCode == 51 || event.keyCode == 117) && pausedHere { return true }
        switch event.keyCode {
        case 53 where clock.bar.picked != nil: clock.bar.picked = nil; return true
        // Last: everything else Esc does comes first.
        case 53 where full.on: full.leave(); return true
        case 125: prompter.next(); return true
        case 126: prompter.previous(); return true
        default: break
        }
        let action: () -> Void
        switch key {
        case "+", "=": prompter.bigger(); return true
        case "-", "_": prompter.smaller(); return true
        case "r": action = inRoom ? roll : pressRecord
        case " ": action = pressPause
        case "m": action = toggleMute
        case "1", "2", "3", "4", "5", "6", "7", "8", "9":
            // The row of layouts, in its order. With only you there is no row: 1 to 3 are still just you, and the two that ask for a screen.
            guard let n = Int(key) else { return false }
            if scene.choices.count >= n { action = { self.scene.quick(n) } } else {
                guard scene.choices.isEmpty, n <= 3 else { return false }
                action = { self.scene.set([.camera, .overlay, .background][n - 1]) }
            }
        case "x": action = scrap
        case "i": action = markIn
        case "o": action = markOut
        case "b": action = back
        case "e": action = { self.end(.editKey) }
        case "k": action = keeper
        case "d": action = marker
        case "t": action = nextLayout
        case "v": action = voice.toggle
        case "f": action = toggleFull
        default: return false
        }
        if !event.isARepeat { action() }
        return true
    }
}

extension AppModel {
    /// What a key does while a new take is paused.
    enum PausedCommand: Equatable { case play, continueRecording, split, toggleCuts }

    /// nil while rolling, and while recording into an earlier take: there the keys mean what they always did.
    nonisolated static func pausedCommand(key: String, keyCode: UInt16, paused: Bool, over: Bool) -> PausedCommand? {
        guard paused, !over else { return nil }
        switch keyCode {
        case 49: return .play
        case 36, 76: return .continueRecording
        default: break
        }
        switch key {
        case " ": return .play
        case "\r": return .continueRecording
        case "s", "c": return .split
        case "h": return .toggleCuts
        default: return nil
        }
    }

    enum DeleteCommand: Equatable { case cutPicked, dontCut }

    /// What Delete does on a new take. It brings a cut back only when the person clicked that cut: the cut Delete just made
    /// is selected too, and a second Delete must not undo it.
    nonisolated static func deleteCommand(taking: Bool, picked: Bool, paused: Bool, clickedCut: Bool) -> DeleteCommand? {
        if taking, picked { return .cutPicked }
        if paused, clickedCut { return .dontCut }
        return nil
    }

    /// Follow Voice listens while paused too, so you can read ahead. Not while the take plays back: the mic hears the line
    /// you mean to redo, and the prompter only moves forward.
    nonisolated static func followsVoice(playing: Bool) -> Bool { !playing }

    /// A pick on the bar pauses, unless it is inside the last sentence or the Scrap still growing: fixing a Scrap keeps rolling.
    nonisolated static func pausesForPick(_ span: ClosedRange<Double>, last: ClosedRange<Double>?, growing: ClosedRange<Double>?) -> Bool {
        ![last, growing].contains { $0.map { $0.lowerBound <= span.lowerBound && span.upperBound <= $0.upperBound } ?? false }
    }

    /// In the Cutting room: the arrows pick a take, Return opens it, and R goes to Record and starts.
    private func takesKey(_ event: NSEvent, _ key: String) -> Bool {
        switch event.keyCode {
        case 123: pickNext(-1)
        case 124: pickNext(1)
        case 125: pickNext(gridColumns)
        case 126: pickNext(-gridColumns)
        case 36, 76:
            guard let take = pickedTakes.first, pickedTakes.count == 1 else { return true }
            if !event.isARepeat { pickNone(); openEditor(take) }
        default:
            guard key == "r" else { return false }
            if !event.isARepeat { record() }
        }
        return true
    }

    private func editKey(_ event: NSEvent, _ key: String, _ edit: EditorModel) -> Bool {
        // Meant for the note, which is about to have the focus.
        if edit.typing != nil { return true }
        let shift = event.modifierFlags.contains(.shift)
        if edit.pickedCard != nil {
            let by = shift ? 20.0 : 2
            switch event.keyCode {
            case 123: if edit.nudge(-by, 0) { return true }
            case 124: if edit.nudge(by, 0) { return true }
            case 125: if edit.nudge(0, by) { return true }
            case 126: if edit.nudge(0, -by) { return true }
            case 36, 76, 53: if edit.cropping { edit.cropping = false; return true }
            default: break
            }
        }
        switch event.keyCode {
        case 123: edit.step(shift ? -1 : -1.0 / 30); return true
        case 124: edit.step(shift ? 1 : 1.0 / 30); return true
        case 51, 117: edit.deleteSelection(); return true
        case 53: edit.clearSelection(); return true
        case 36, 76: if edit.blurTool != nil { edit.finishDrawing(); return true }
        default: break
        }
        // Held: the picture shows without color until it is let go. With Sound open, the voice plays without its sound instead.
        if key == "\\" {
            if !event.isARepeat {
                if UserDefaults.standard.string(forKey: "editTab") == "sound", edit.take.wav != nil { edit.peekSound(true, key: event.keyCode) } else { edit.peek(true, key: event.keyCode) }
            }
            return true
        }
        let action: () -> Void
        switch key {
        case "r": action = { self.go(.record) }
        case " ": action = edit.togglePlay
        case "i": action = edit.markIn
        case "o": action = edit.markOut
        case "s", "c": action = edit.split
        case "m": action = edit.silence
        case "n": action = recordOver
        case "a": action = insertHere
        case "e": action = recordMore
        case "k": action = edit.star
        case "w": action = { edit.addNote() }
        case "x": action = edit.cutPick
        case "b": action = { edit.startBlur(.box) }
        case "1" where edit.hasSecondCamera && !edit.podcast: action = { edit.switchCamera(1) }
        case "2" where edit.hasSecondCamera && !edit.podcast: action = { edit.switchCamera(2) }
        case _ where (edit.podcast || !edit.hasSecondCamera) && edit.cardStage != nil && Int(key).map({ $0 > 0 }) == true:
            let row = edit.layoutChoices(at: edit.head.recorded), at = Int(key)! - 1
            guard row.indices.contains(at) else { return false }
            action = { edit.pickLayout(row[at]) }
        case "u": action = edit.toggleOriginal
        case "h": action = edit.toggleCuts
        default: return false
        }
        if !event.isARepeat { action() }
        return true
    }
}

// The engine calls all of these on the main thread.
extension AppModel: CaptureEngineDelegate {
    nonisolated func engine(didUpdateAudioLevel peakDB: Float, rmsDB: Float) {
        MainActor.assumeIsolated {
            lastSound = Date()
            // Nothing shows the level while the editor is up. The last one can come after the mic went off.
            if !cameraUnseen, !rested { meter.update(peak: peakDB, rms: rmsDB) }
            if state == .recording { active?.session.addLevel(rmsDB, at: engine.currentTime) }
        }
    }

    nonisolated func engine(didUpdateVideoStats fps: Double, dropped: Int, width: Int, height: Int) {
        MainActor.assumeIsolated {
            if clock.fps != fps { clock.fps = fps }
            if clock.width != width { clock.width = width }
            if clock.height != height { clock.height = height }
            if width > 0 || format == nil || !engine.isOn || engine.ownCard { lastFrame = Date() }
            let none = Date().timeIntervalSince(lastFrame) > 4
            if none != noPicture { noPicture = none }
            let quiet = state == .recording && Date().timeIntervalSince(lastSound) > 4
            if quiet != noSound { noSound = quiet }
            guard let session = active?.session else { return }
            if clock.dropped != dropped { clock.dropped = dropped }
            session.info.droppedFrames = dropped
            if width > 0 {
                session.info.width = width
                session.info.height = height
            }
        }
    }

    nonisolated func engine(didChangeState new: EngineState) {
        MainActor.assumeIsolated {
            // Also one that began by itself. After a pause this is short, as Pause and Continue are in the same place.
            if new == .recording { pressed(for: state == .paused ? Self.shortly : Self.afterStart) }
            if new == .finishing { pressed(for: Self.shortly) }
            state = new
            switch new {
            case .recording:
                active?.pausedAt = nil
                endPlayback()
                active?.session.resume(at: engine.currentTime)
                // Sounds went on during the pause: from here they are further in.
                for item in onScreen.items(.sound) where onScreen.up.contains(item.id) { noteShown(item, true) }
                if let take = active?.files.baseName {
                    call.partStarted(take, at: engine.currentTime)
                    rooms.rolls(over?.take.name ?? take)
                }
            case .paused:
                for item in onScreen.items(.sound) where onScreen.up.contains(item.id) { noteShown(item, false) }
                active?.session.pause(at: engine.currentTime)
                call.partEnded(at: engine.currentTime)
                rooms.paused()
                active?.pausedAt = Date()
                autosave()
                loadPlayback()
            case .finishing, .idle:
                if new == .finishing { call.partEnded(at: engine.currentTime) }
                rooms.stopped(thrown: throwAway)
                endPlayback()
                keepRecording()
                // It was only hidden for the recording.
                if new == .idle { showWindow(front: false) }
            }
            present.menu.follow()
        }
    }

    nonisolated func engineDevicesChanged() {
        MainActor.assumeIsolated { refreshDevices() }
    }

    nonisolated func engine(didFinishTake result: TakeResult) {
        MainActor.assumeIsolated {
            scene.finish(at: result.durationSeconds) { [self] why, unheard, monitor in
                MainActor.assumeIsolated {
                    let thrown = throwAway
                    finished(result)
                    if let monitor { problem = monitor }
                    if let unheard { problem = unheard + " Your own voice and video are fine." }
                    if let why { problem = "The screen was not saved: \(why) The camera video is fine." }
                    present.takeSaved(thrown ? "The recording is in the Trash" : result.durationSeconds > 0 ? "Saved" : "No video was recorded")
                    // Whoever came while it was being saved.
                    notRecording.look()
                }
            }
        }
    }

    nonisolated func engine(didTrySmaller from: FormatInfo, to: FormatInfo) {
        MainActor.assumeIsolated { show("No picture at \(from.label). Trying \(to.label).") }
    }

    nonisolated func engine(didFail error: Error) {
        MainActor.assumeIsolated { problem = error.localizedDescription }
    }
}
