import AppKit
import AVFoundation
import Capture
import Combine
import Document
import Render
import ScreenCaptureKit

/// Quick screen recording: from the menu bar, the Dock icon or a key, to a video you can drag into a message.
/// It has its own recorder and its own small windows, so the main window doesn't have to be open.
@MainActor
final class SnippetModel: ObservableObject {
    static let shared = SnippetModel()

    enum Mode: String, CaseIterable, Identifiable {
        case area, window, screen
        var id: String { rawValue }
        var label: String { switch self { case .area: "Area"; case .window: "Window"; case .screen: "Whole screen" } }
        var icon: String { switch self { case .area: "rectangle.dashed"; case .window: "macwindow"; case .screen: "display" } }
        var hint: String {
            switch self {
            case .area: "Drag over what you want to record"
            case .window: "Click the window you want to record"
            case .screen: "Click the screen you want to record"
            }
        }
    }

    enum Phase: Equatable { case idle, picking, starting, recording, paused, saving }

    /// What is recorded, and where it is on the screen.
    struct Pick {
        var target: SnippetTarget
        /// In a few words: Safari, or Area 1280 x 720.
        var label: String
        var icon: String
        /// In macOS's own places. nil: not known, so the panels go to the bottom of the screen.
        var rect: CGRect?
    }

    /// A finished recording, on the card that comes up after it.
    struct Saved {
        var movie: URL
        var title: String
        var length: Double
        var picture: NSImage?
        /// The video to share, with a name people can read. nil: it is still being made.
        var share: URL?
        /// The same video in the project's exports.
        var made: URL?
        var progress = 0.0
        var problem: String?
        /// Stop can be taken back: it goes on where it stopped.
        var canGoOn = false
        /// How far the look for keys is. nil: there is none.
        var looking: Double?
        /// What the look found: how many are covered, how many may be a password, and whether it failed.
        var covered = 0, asked = 0, unchecked = false
    }

    /// What the card says when there is no recording to show.
    enum Card { case saved(Saved), permission, message(String), cancelled(String) }

    @Published private(set) var phase = Phase.idle {
        didSet { if phase == .starting { app.backups.cancel() } }
    }
    @Published var mode = Mode(rawValue: UserDefaults.standard.string(forKey: "snippetMode") ?? "") ?? .area { didSet { UserDefaults.standard.set(mode.rawValue, forKey: "snippetMode") } }
    @Published private(set) var pick: Pick?
    @Published private(set) var seconds = 0.0
    @Published private(set) var level: Float = 0
    @Published private(set) var muted = false
    /// Said on the pill while it records.
    @Published private(set) var trouble: String?
    @Published private(set) var card: Card?
    /// Who else asked for the Screen Recording switch.
    private(set) var waiting: (() -> Void)?
    @Published private(set) var copied = false
    /// X was pressed. It asks what to do with what there is, and goes on recording meanwhile. Nothing is thrown away without a yes.
    @Published private(set) var asks = false
    /// The key that also starts a recording was pressed, or OpenCam is quitting: it asks whether to stop, and goes on meanwhile.
    enum Ending { case key, quit }
    @Published private(set) var ending: Ending?
    private var endingGoes: Task<Void, Never>?
    /// For tests, so the question goes away sooner.
    var endingFor = 6.0
    /// Something else is being picked for the recording that is going on. It's paused meanwhile.
    @Published private(set) var changing = false
    /// The recording this one goes into.
    @Published private(set) var into: AppModel.Over?
    /// The cameras there are now, hidden or not.
    @Published private(set) var cameras: [DeviceInfo] = []

    // MARK: What to record with

    @Published var usesMic: Bool { didSet { store.set(usesMic, forKey: "snippetMic"); warm() } }
    @Published var usesFace: Bool { didSet { store.set(usesFace, forKey: "snippetFace"); warm() } }
    @Published var usesSound: Bool { didSet { store.set(usesSound, forKey: "snippetSound") } }
    @Published var chosenMic: String? { didSet { store.set(chosenMic, forKey: "snippetMicID"); warm() } }
    @Published var chosenFace: String? { didSet { store.set(chosenFace, forKey: "snippetFaceID"); warm() } }

    private let store = UserDefaults.standard
    let recorder = SnippetRecorder()
    let camera = SecondCapture()
    let picture = AVSampleBufferDisplayLayer()
    lazy var windows = SnippetWindows(self)
    /// Set by tests: the app, without its windows and devices.
    var app: AppModel { AppModel.shared }

    private var clock: Timer?
    private var awake: NSObjectProtocol?
    private var note: LiveNote?
    private var throwAway = false, again = false
    var layouts = SceneFile()
    private var mutes: [Take.Span] = []
    private var cameraName: String?, micName: String?
    /// Videos being made to share, by their recording.
    private var exports: [URL: ExportJob] = [:]
    private var preparing: Set<URL> = []
    /// Waiting for the look for keys, before their video is made.
    private var looking: Set<URL> = []
    /// Tests give it one with a look of their own.
    var keyFinder = KeyFinder.shared
    /// Go to the Trash as soon as their video has stopped being made.
    private var trashing: Set<URL> = []
    /// Which recording this is, so what was asked for one never does anything to the next.
    private var run = 0
    private var lastSave = Date.distantPast
    /// The main window's camera was turned off for this one.
    private var tookCamera = false
    /// Why it ended before it began.
    private var never: String?
    private var whenDone: [() -> Void] = []
    private var asking: Timer?
    private var picker: ApplePicker?
    /// It was recording when it was paused to ask or to pick, so it records again after that.
    private var goesOn = false
    /// Asked for in the editor. OpenCam comes back when it's done.
    private var fromEditor = false
    /// The card of the recording that is being continued.
    private var before: Saved?
    /// The last one that was thrown away, for as long as OpenCam is open.
    @Published private(set) var thrown: (trashed: AppModel.Trashed, movie: URL)?
    /// Videos to make again: what is in them changed.
    private var redo: Set<URL> = []
    private var faceID: String?
    private var ownWindow = false

    /// Something is being picked, recorded or saved.
    var isOn: Bool { phase != .idle }
    var isRecording: Bool { phase == .recording || phase == .paused }
    /// This recording has a mic.
    var hasMic: Bool { micName != nil }

    init() {
        usesMic = store.object(forKey: "snippetMic") as? Bool ?? true
        usesFace = store.bool(forKey: "snippetFace")
        usesSound = store.bool(forKey: "snippetSound")
        chosenMic = store.string(forKey: "snippetMicID")
        chosenFace = store.string(forKey: "snippetFaceID")
        picture.videoGravity = .resizeAspectFill
        recorder.onState = { [weak self] in self?.changed($0) }
        recorder.onLevel = { [weak self] in self?.level = $0 }
        recorder.onTrouble = { [weak self] in self?.trouble = $0 }
        recorder.onFine = { [weak self] why in if self?.trouble == why { self?.trouble = nil } }
        recorder.onAsk = { done in MainActor.assumeIsolated { HiddenFromScreen.shared.ask(done) } }
        recorder.onFinish = { [weak self] in self?.finished($0) }
        cameras = CaptureEngine.present()
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let gone = name == AVCaptureDevice.wasDisconnectedNotification ? (n.object as? AVCaptureDevice)?.uniqueID : nil
                MainActor.assumeIsolated { self?.camerasChanged(gone: gone) }
            }
        }
        camera.onError = { [weak self] why in
            guard let self else { return }
            self.trouble = "Your camera isn't recorded: \(why)"
            self.windows.sync()
        }
    }

    // MARK: Devices

    var mics: [DeviceInfo] { app.mics }
    private var micDevice: AVCaptureDevice? {
        guard usesMic, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return nil }
        return [chosenMic, app.micID].compactMap { $0 }.lazy.compactMap { AVCaptureDevice(uniqueID: $0) }.first ?? AVCaptureDevice.default(for: .audio)
    }
    private var faceDevice: AVCaptureDevice? {
        guard usesFace, AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return nil }
        return usedFace.flatMap { AVCaptureDevice(uniqueID: $0.id) }
    }
    /// The one your face comes from: the one you picked for this, else OpenCam's own, else any there is.
    private var usedFace: DeviceInfo? { [chosenFace, app.cameraID].compactMap { $0 }.lazy.compactMap { id in self.cameras.first { $0.id == id } }.first ?? cameras.first }
    var noCamera: Bool { cameras.isEmpty }
    var noMic: Bool { mics.isEmpty && AVCaptureDevice.default(for: .audio) == nil }

    /// One was plugged in or taken out.
    private func camerasChanged(gone: String?) {
        lookForCameras()
        if isRecording, let gone, gone == faceID {
            faceID = nil
            trouble = "Your camera was unplugged, so your face isn't recorded any more. Your screen is."
        }
        warm()
    }

    func lookForCameras() {
        let now = CaptureEngine.present()
        if now != cameras { cameras = now }
    }
    /// Wanted, and turned off for OpenCam in macOS.
    var micBlocked: Bool { usesMic && [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio)) }
    var faceBlocked: Bool { usesFace && [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }
    func openPrivacy(_ what: String) {
        cancelPicking()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(what)") { NSWorkspace.shared.open(url) }
    }
    var micShown: String { micDevice?.localizedName ?? "Mic" }
    var faceShown: String { usedFace?.name ?? "Camera" }

    /// Asks macOS once, the first time each is wanted.
    private func ask(_ type: AVMediaType) {
        guard AVCaptureDevice.authorizationStatus(for: type) == .notDetermined else { return }
        AVCaptureDevice.requestAccess(for: type) { _ in DispatchQueue.main.async { self.warm() } }
    }

    /// The mic and the camera are on from the moment you pick, so the first word and the first look are in it. Off again when nothing is being picked or recorded.
    private func warm() {
        guard phase != .saving else { return }
        if isOn, usesMic { ask(.audio) }
        if isOn, usesFace { ask(.video) }
        // What records stays as it began.
        guard phase == .idle || phase == .picking else { return }
        recorder.listen(to: isOn ? micDevice : nil)
        if isOn, let device = faceDevice {
            // The main window's picture of the same camera would hold its settings.
            if app.cameraID == device.uniqueID, app.cameraOn { app.restCamera(asked: true); tookCamera = true }
            camera.display = picture
            camera.start(device)
        } else {
            camera.stop()
            camera.display = nil
            picture.flushAndRemoveImage()
            if tookCamera, phase == .idle {
                tookCamera = false
                app.wakeAfterSnippet()
            }
        }
        windows.sync()
    }

    // MARK: Picking

    /// What is in the way of a quick recording. nil: nothing.
    private var inTheWay: String? {
        if app.isTaking || app.hasTake { return "OpenCam is recording a take. Stop it first, then record your screen." }
        if app.present.phase != .off { return "Presenter mode is on. Turn it off first, then record your screen." }
        if app.call.isLive { return "You're on a call in OpenCam. Leave it first, then record your screen." }
        if let free = try? app.library.root.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free > 0, free < 2_000_000_000 {
            return "The disk is almost full. Free some space before recording."
        }
        return nil
    }

    /// From a menu or a key.
    func choose(_ mode: Mode) {
        guard phase == .idle || phase == .picking || changing else { return }
        self.mode = mode
        if phase == .picking || changing { return windows.sync() }
        (into, before, fromEditor) = (nil, nil, false)
        open()
    }

    private func open() {
        if let why = inTheWay { return show(.message(why)) }
        guard CGPreflightScreenCaptureAccess() else { return askPermission() }
        show(nil)
        (trouble, pick) = (nil, nil)
        lookForCameras()
        phase = .picking
        warm()
    }

    /// In the editor: more of this screen recording, with the tools it was made with. It goes into it by itself, and OpenCam comes back.
    func add(to over: AppModel.Over) {
        guard phase == .idle else { return app.show("Your screen is being recorded already") }
        let was = Take.load(for: over.take.movie)?.screen
        if let kind = was.flatMap({ Mode(rawValue: $0.kind) }) { mode = kind }
        if let area = was?.area, area.count == 4 { store.set(area, forKey: "snippetArea") }
        (into, before, fromEditor) = (over, nil, true)
        // What is recorded is mostly behind OpenCam's window. It stays when it was in the picture itself.
        guard was?.own != true, !SnippetWindows.isOff, inTheWay == nil, CGPreflightScreenCaptureAccess() else { return open() }
        NSApp.hide(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.phase == .idle, self.into != nil else { return }
            self.open()
        }
    }

    /// The area that is there when the picker opens.
    var startArea: CGRect? {
        if changing { return pick?.target.isArea == true ? pick?.rect : nil }
        return into == nil ? nil : lastArea?.rect
    }

    /// The key: picks. While it records it asks, and a second press is a yes, so a slip never ends a recording.
    func key() {
        if isRecording, app.isSamePress { return }
        isRecording ? ending == .key ? stop() : ask(.key) : phase == .picking ? cancelPicking() : choose(mode)
    }

    func cancelPicking() {
        if changing { return stayHere() }
        guard phase == .picking else { return }
        picker?.close()
        picker = nil
        windows.quiet = false
        phase = .idle
        warm()
        leave()
    }

    /// Nothing was added. Back to where it was asked for.
    private func leave() {
        let old = before, editor = fromEditor
        (into, before, fromEditor) = (nil, nil, false)
        if editor { windows.openMain() }
        if let old { again(old) }
    }

    /// The card of an earlier recording, back.
    private func again(_ old: Saved) {
        show(.saved(old))
        if old.share == nil, holds(old.movie) == nil { prepare(old.movie) }
    }

    // MARK: Something else, in the middle of it

    /// Pauses, and lets you pick another area, window or screen. It goes on as soon as you have.
    func changeWhat() {
        guard isRecording, !changing, !asks else { return }
        goesOn = phase == .recording
        recorder.pause()
        if let now = pick?.target { mode = now.isArea ? .area : now.isWindow ? .window : .screen }
        changing = true
        windows.sync()
    }

    /// Esc: it goes on with what it had.
    private func stayHere() {
        changing = false
        windows.sync()
        if goesOn { recorder.resume() }
    }

    private func change(to new: Pick) {
        let old = pick, mine = run
        changing = false
        pick = new
        windows.sync()
        windows.moveFace()
        Task {
            do {
                try await recorder.change(to: new.target, hide: windows.hidden)
                guard mine == run, isRecording else { return }
                trouble = hiddenNote
                placeFace()
            } catch {
                guard mine == run, isRecording else { return }
                pick = old
                trouble = "That could not be recorded, so it's still what you had before. \(error.localizedDescription)"
                windows.moveFace()
            }
            windows.sync()
            if goesOn { recorder.resume() }
        }
    }

    /// The area of the last recording, in macOS's own places, if its display is still there.
    var lastArea: (rect: CGRect, screen: NSScreen)? {
        guard let all = store.array(forKey: "snippetArea") as? [Double], all.count == 4 else { return nil }
        let r = CGRect(x: all[0], y: all[1], width: all[2], height: all[3])
        return NSScreen.screens.first { $0.frame.contains(r) }.map { (r, $0) }
    }

    func recordSameArea() {
        guard phase == .idle, let last = lastArea else { return choose(.area) }
        choose(.area)
        if phase == .picking { record(area: last.rect, on: last.screen) }
    }

    func record(area: CGRect, on screen: NSScreen) {
        guard let id = screen.displayID else { return }
        store.set([area.minX, area.minY, area.width, area.height].map(Double.init), forKey: "snippetArea")
        start(.init(target: .area(id, SnippetPlaces.inDisplay(area, screen: screen.frame)), label: "Area \(Int(area.width)) x \(Int(area.height))", icon: Mode.area.icon, rect: area))
    }

    func record(screen: NSScreen) {
        guard let id = screen.displayID else { return }
        start(.init(target: .display(id), label: screen.localizedName, icon: Mode.screen.icon, rect: screen.frame))
    }

    func record(window: SnippetWindow) {
        start(.init(target: .window(window.id), label: window.app, icon: Mode.window.icon, rect: window.rect))
        if trouble == nil { trouble = hiddenNote }
    }

    /// One window that was picked shows, also when it is on the hidden list.
    private var hiddenNote: String? {
        if case .window(let id)? = pick?.target { return HiddenFromScreen.shared.note(window: id) }
        return nil
    }
    /// For the menu while it records.
    var hideScreen: HideScreen { HideScreen(whole: recorder.hidesNow != nil, hidesNow: recorder.hidesNow ?? false) }

    // MARK: Permission

    /// `then`: something else than a quick recording waits for it.
    func askPermission(then: (() -> Void)? = nil) {
        waiting = then
        show(.permission)
        asking?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard case .permission? = self.card else { self.asking?.invalidate(); return }
                if CGPreflightScreenCaptureAccess() { self.asking?.invalidate(); self.allowed() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        asking = timer
    }

    private func allowed() {
        guard let then = waiting else { return open() }
        waiting = nil
        show(nil)
        then()
    }

    /// macOS puts OpenCam in its list once it has asked.
    func openPermission() {
        Task {
            await ScreenSwitch.clearOld()
            CGRequestScreenCaptureAccess()
            openList()
        }
    }

    private func openList() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
    }

    /// macOS's own picker works without the permission. Only a window: in a whole screen our pill would be in the picture, and only the permission lets us leave it out.
    func pickWithApple() {
        if let why = inTheWay { return show(.message(why)) }
        show(nil)
        (trouble, pick) = (nil, nil)
        phase = .picking
        windows.quiet = true
        warm()
        let one = ApplePicker { [weak self] filter in
            guard let self else { return }
            self.picker = nil
            self.windows.quiet = false
            guard let filter else { return self.cancelPicking() }
            let r = filter.contentRect, first = NSScreen.screens.first?.frame
            self.start(.init(target: .picked(filter), label: "Window", icon: Mode.window.icon, rect: r.width > 0 && r.height > 0 ? first.map { SnippetPlaces.flipped(r, first: $0) } : nil))
        }
        picker = one
        one.open()
    }

    // MARK: Recording

    static let project = "Screen recordings"

    private func start(_ new: Pick) {
        if changing { return change(to: new) }
        guard phase == .picking else { return }
        if let why = inTheWay { cancelPicking(); return show(.message(why)) }
        pick = new
        begin()
    }

    private func begin() {
        guard let pick else { return cancelPicking() }
        phase = .starting
        run += 1
        never = nil
        lastSave = Date()
        let mine = run
        (seconds, level, muted, mutes, throwAway, again) = (0, 0, false, [], false, false)
        cameraName = camera.isRunning ? faceDevice?.localizedName : nil
        faceID = camera.isRunning ? faceDevice?.uniqueID : nil
        ownWindow = isOwn(pick)
        micName = micDevice?.localizedName
        if micBlocked { trouble = "macOS doesn't let OpenCam use your mic, so your voice isn't recorded." }
        if usesFace, noCamera { trouble = "No camera connected, so your face isn't recorded." }
        if faceBlocked { trouble = "macOS doesn't let OpenCam use your camera, so your face isn't recorded." }
        windows.sync()
        Task {
            do {
                // Beside the recording it goes into.
                let folder = into?.take.folder ?? Package.url(Self.project, in: app.library.root).appendingPathComponent("media")
                let size = into.flatMap { Take.load(for: $0.take.movie)?.video }.map { CGSize(width: $0.width, height: $0.height) }
                let files = try SnippetRecorder.newFiles(in: folder)
                app.library.live = files.baseName
                var facts = LiveFacts(movie: "", startedAt: Date(), camera: Take.ofScreen, mic: micName ?? Self.noMic, codec: VideoCodecChoice.hevc.jsonName, fps: SnippetRecorder.fps)
                facts.title = title
                facts.into = into?.take.title
                note = try? LiveNote(facts, movie: files.movie, in: app.library.root)
                layouts = SceneFile()
                placeFace()
                try await recorder.start(pick.target, files: files, face: camera.isRunning ? camera : nil, sound: usesSound, hide: windows.hidden, size: size)
                if mine == run, isOn, camera.isRunning { try? layouts.save(for: files.movie) }
            } catch {
                guard mine == run else { return }
                note?.done()
                note = nil
                rest()
                failed("Your screen could not be recorded. \(error.localizedDescription)")
            }
        }
        // macOS says nothing when no picture comes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.phase == .starting, self.run == mine else { return }
            self.never = "macOS didn't answer. If it is asking you something, answer that and try again."
            self.recorder.stop(because: "macOS sent no picture of it.")
        }
    }

    /// Nothing was recorded. What there was before is still there, and the card says so.
    private func failed(_ why: String) {
        let old = before
        leave()
        if var old { old.problem = why; show(.saved(old)) } else { show(.message(why)) }
    }

    /// OpenCam's own window is what is in the picture.
    private func isOwn(_ pick: Pick) -> Bool {
        guard !SnippetWindows.isOff else { return false }
        let all = SnippetWindow.all()
        if case .window(let id) = pick.target { return all.first { $0.id == id }?.own ?? false }
        return pick.rect.flatMap { r in all.first { $0.rect.contains(CGPoint(x: r.midX, y: r.midY)) } }?.own ?? false
    }

    nonisolated static let noMic = "No mic", macSound = "Computer sound"

    private var title: String { "\(pick?.target.isArea == true ? "Screen area" : pick?.label ?? "Screen") \(Date().formatted(date: .omitted, time: .shortened))" }

    private func changed(_ state: SnippetRecorder.State) {
        switch state {
        case .recording:
            // A second press of the key right after the first is the same press.
            app.pressed(for: phase == .paused ? AppModel.shortly : AppModel.afterStart)
            phase = .recording
            if clock == nil { tick() }
        case .paused: phase = .paused
        case .finishing:
            (phase, asks, changing) = (.saving, false, false)
            keepGoing()
        case .starting: phase = .starting
        // Nothing had begun yet, so nothing will be handed over.
        case .idle:
            if phase == .starting {
                run += 1
                note?.done()
                note = nil
                rest()
                if let never { failed(never) } else { leave() }
            }
        }
        windows.sync()
    }

    private func tick() {
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical], reason: "Recording the screen")
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.seconds = self.recorder.seconds
                if let note = self.note, note.facts.second == nil, let face = self.recorder.faceFile {
                    note.change { $0.second = LiveNote.path(face.url, in: self.app.library.root); $0.secondOffset = face.offset; $0.secondName = self.cameraName }
                }
                self.windows.menu.tick()
                if Date().timeIntervalSince(self.lastSave) >= 3 { self.lastSave = Date(); self.lookAfter() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    /// Every few seconds: what there is is put on the disk, and what would spoil it ends it in time.
    private func lookAfter() {
        guard isRecording, let note else { return }
        let root = app.library.root, movie = root.appendingPathComponent(note.facts.movie), mine = run
        if camera.isRunning { try? layouts.save(for: movie) }
        Disk.flushSoon([movie, movie.deletingPathExtension().appendingPathExtension("WAV"), recorder.faceFile?.url, note.url].compactMap { $0 } + Guest.voiceURLs(for: movie))
        // macOS doesn't always say that a window was closed. Its last picture would go on for ever.
        if case .window(let id)? = pick?.target, SnippetWindow.isGone(id) { return end("The window was closed, so the recording stopped. Everything up to then is saved.") }
        Task { [weak self] in
            let free = await Task.detached(priority: .utility) { AppModel.freeSpace(root) }.value
            guard let self, self.run == mine, self.isRecording, let free, free < AppModel.stopBytes else { return }
            self.end("The disk is almost full, so the recording stopped. Everything up to then is saved.")
        }
    }

    /// It ends by itself, and is saved.
    func end(_ why: String) {
        guard isRecording || phase == .starting else { return }
        recorder.stop(because: why)
    }

    func togglePause() {
        if changing { return }
        if asks { keep() }
        phase == .paused ? recorder.resume() : recorder.pause()
    }

    func toggleMute() {
        guard isRecording, micName != nil else { return }
        muted.toggle()
        recorder.mute(muted)
        let now = recorder.seconds
        if muted { mutes.append(.init(start: now, end: now)) } else if !mutes.isEmpty { mutes[mutes.count - 1].end = now }
    }

    /// Stops and saves.
    func stop() {
        guard isRecording || phase == .starting else { return }
        recorder.stop()
    }

    /// Asks by the pill whether to stop. It records on, and without an answer it simply goes on.
    func ask(_ why: Ending) {
        guard isRecording else { return }
        if changing { stayHere() }
        keep()
        ending = why
        if why == .key { app.pressed(for: AppModel.shortly) }
        endingGoes?.cancel()
        windows.sync()
        guard why == .key else { return }
        endingGoes = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.endingFor ?? 0))
            if !Task.isCancelled { self?.keepGoing() }
        }
    }

    /// The answer Return and Esc give, and no answer.
    func keepGoing() {
        endingGoes?.cancel()
        guard ending != nil else { return }
        ending = nil
        windows.sync()
    }

    /// The other answer.
    func endAnyway() {
        guard let ending else { return }
        if ending == .quit { finishThen { NSApp.terminate(nil) } } else { stop() }
    }

    /// X. A slip of the hand never costs a recording: it goes on, and you say what to do with it.
    func askToCancel() {
        guard isRecording else { return cancel() }
        guard !asks else { return }
        keepGoing()
        // Picking something else had paused it.
        if changing { stayHere() }
        asks = true
        windows.sync()
    }

    /// As it was before X: recording, or paused.
    func keep() {
        guard asks else { return }
        asks = false
        windows.sync()
    }

    /// Stops, and what was recorded goes to the Trash, with a way back.
    func cancel() {
        guard isRecording || phase == .starting else { return cancelPicking() }
        throwAway = true
        recorder.stop()
    }

    /// The same again from the start. What there was goes to the Trash.
    func startOver() {
        guard isRecording else { return }
        (throwAway, again) = (true, true)
        recorder.stop()
    }

    /// The app is quitting. Calls back when what was recorded is saved.
    func finishThen(_ done: @escaping () -> Void) {
        guard phase != .idle, phase != .picking else { cancelPicking(); return done() }
        whenDone.append(done)
        stop()
    }

    // MARK: The face

    /// The circle was put somewhere, or is there for the first time: where it is on the screen is where it is in the video, from now on.
    func placeFace() {
        // The window may have been moved since.
        if case .window(let id)? = pick?.target, let now = SnippetWindow.all().first(where: { $0.id == id })?.rect { pick?.rect = now }
        guard camera.isRunning, let circle = windows.circle, let rect = windows.recorded else { return }
        let box = SnippetPlaces.card(circle, on: rect)
        store.set([box.x, box.y], forKey: "snippetFacePlace")
        guard !changing else { return }
        layouts.add(.face(at: SnippetPlaces.inFrame(box, seen: rect.size, frame: recorder.frame)), at: isRecording ? recorder.seconds : 0)
    }

    /// Where it goes on a recording: where it was last time.
    func faceSpot(on r: CGRect) -> CGRect {
        guard let at = store.array(forKey: "snippetFacePlace") as? [Double], at.count == 2 else { return SnippetPlaces.faceStart(on: r) }
        let d = SnippetPlaces.face(on: r)
        return SnippetPlaces.kept(CGRect(x: r.minX + at[0] * r.width - d / 2, y: r.maxY - at[1] * r.height - d / 2, width: d, height: d), in: r)
    }

    // MARK: Saving

    private func rest() {
        clock?.invalidate()
        clock = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        app.library.live = nil
        phase = .idle
        warm()
        windows.sync()
        let all = whenDone
        whenDone = []
        all.forEach { $0() }
    }

    private func finished(_ r: SnippetResult) {
        let movie = r.files.movie, title = note?.facts.title ?? title
        guard r.duration > 0 else {
            note?.done()
            note = nil
            rest()
            return throwAway ? leave() : failed("Nothing was recorded. \(r.problem ?? "")")
        }
        var wrong = r.problem, isSaved = true
        do { try save(r, title) } catch {
            isSaved = false
            // The note stays as it is, so the next start finishes it, with the face and the Mac's sound.
            note = nil
            wrong = "The video is on your Mac, but OpenCam could not finish saving it: \(error.localizedDescription) It tries again the next time it opens."
        }
        note?.done()
        note = nil
        let gone = throwAway, more = again
        if gone { throwOut([movie] + (r.face.map { [$0.file] } ?? []), "Screen recording cancelled. It's in the Trash.") }
        if gone, more, whenDone.isEmpty {
            phase = .picking  // the mic and the camera stay on
            return begin()
        }
        if let into, !gone, isSaved {
            // Still saving, so quitting waits for it too.
            Task { await join(r, title, wrong, to: into) }
            return
        }
        let added = into != nil
        rest()
        app.library.reload()
        if gone {
            before = nil
            leave()
            return show(.cancelled(added ? "What you added is in the Trash. The recording before it is still there." : "It's in the Trash."))
        }
        leave()
        finish(movie, title, r.duration, wrong, saved: isSaved)
    }

    private func finish(_ movie: URL, _ title: String, _ length: Double, _ wrong: String?, saved isSaved: Bool) {
        var saved = Saved(movie: movie, title: title, length: length)
        (saved.problem, saved.canGoOn) = (wrong, isSaved)
        show(.saved(saved))
        remake(movie)
        if isSaved { app.meetings.start(movie); app.sendAfter(movie, json: TakeStore.url(for: movie)) }
    }

    /// The new part goes into the recording it was made for. It's saved by itself already, so whatever goes wrong here, it isn't lost.
    private func join(_ r: SnippetResult, _ title: String, _ wrong: String?, to over: AppModel.Over) async {
        let movie = r.files.movie, editor = fromEditor
        var wrong = wrong, isIn = true
        do { try await app.put(movie, length: r.duration, face: r.face, camera: cameraName ?? "Camera", into: over) } catch {
            isIn = false
            wrong = "It could not be added to \(over.take.title), so it is a recording of its own. \(error.localizedDescription)"
        }
        (into, before, fromEditor) = (nil, nil, false)
        rest()
        app.library.reload()
        let host = await TakeLibrary.item(isIn ? over.take.movie : movie)
        if isIn { app.sendAfter(movie, json: TakeStore.url(for: movie)) }
        guard editor else { return isIn ? finish(host.movie, host.title, host.length, wrong, saved: true) : finish(movie, title, r.duration, wrong, saved: true) }
        app.meetings.start(host.movie)
        windows.openMain()
        app.openEditor(host)
        if let wrong { app.problem = wrong }
    }

    private func throwOut(_ movies: [URL], _ message: String) {
        let was = app.trashed?.id
        app.throwOut(movies, message)
        if let now = app.trashed, now.id != was { thrown = (now, movies[0]) }
    }

    /// Stop was pressed too soon. It goes on with the same picture, sound and face, in the same recording.
    func goOn() {
        guard phase == .idle, case .saved(let old)? = card, old.canGoOn, let pick else { return }
        if let why = inTheWay { return change(old.movie) { $0.problem = why } }
        phase = .picking  // nothing else begins meanwhile
        Task {
            let take = await TakeLibrary.item(old.movie)
            guard phase == .picking else { return }
            guard case .saved(let now)? = card, now.movie == old.movie else { phase = .idle; return warm() }
            (into, before, fromEditor) = (.init(take: take, start: take.length, kind: .more), now, false)
            show(nil)
            trouble = nil
            lookForCameras()
            warm()
            // Its window was closed: pick another.
            if case .window(let id) = pick.target, SnippetWindow.isGone(id) { return }
            begin()
        }
    }

    /// Makes a take of the files, like any other in the Cutting room.
    func save(_ r: SnippetResult, _ title: String) throws {
        let movie = r.files.movie, seconds = (r.duration * 1000).rounded() / 1000
        if muted, !mutes.isEmpty { mutes[mutes.count - 1].end = seconds }
        var take = Take(
            startedAt: r.startedAt, duration: seconds,
            video: .init(file: movie.lastPathComponent, width: r.width, height: r.height, fps: r.fps, codec: VideoCodecChoice.hevc.jsonName, droppedFrames: r.dropped),
            audio: .init(file: r.files.wav.lastPathComponent, device: micName ?? Self.noMic, sampleRate: 48000),
            camera: Take.ofScreen, segments: [.init(start: 0, end: seconds, firstLine: nil, lastLine: nil)], mutes: mutes, marks: [], lineTimes: [])
        if let pick {
            let area = pick.target.isArea ? pick.rect.map { [$0.minX, $0.minY, $0.width, $0.height].map(Double.init) } : nil
            take.screen = .init(kind: (pick.target.isArea ? Mode.area : pick.target.isWindow ? .window : .screen).rawValue, area: area, own: ownWindow ? true : nil)
        }
        var edit = (try? Edit.load(for: movie)) ?? Edit()
        edit.title = title
        try edit.save(for: movie)
        if r.face != nil { try layouts.save(for: movie) } else if SceneFile.load(for: movie) != nil { try SceneFile().save(for: movie) }
        _ = try TakeFileWriter(r.files).save(take)
        if let face = r.face {
            try face.keep(partOf: r.files.baseName, startedAt: r.startedAt, camera: cameraName ?? "Camera")
            try face.attach(to: movie, marks: [])
        }
        if r.hasSound {
            var edit = try Edit.load(for: movie), t = edit.timeline ?? Timeline(marks: [], splits: [], removed: [])
            let sound = Guest.voiceURL(for: movie).lastPathComponent
            t.guests = [Guest(name: Self.macSound, voices: [movie.lastPathComponent: [.init(file: sound, offset: 0, length: r.duration)]])]
            edit.timeline = t
            try edit.save(for: movie)
        }
        if micName != nil { SoundDefaults.apply(to: movie, marks: []) }
        try TakeStore.register(movie)
    }

    // MARK: After it

    /// Again, once the one that is being made has stopped: what is in it changed.
    private func remake(_ movie: URL) {
        guard holds(movie) != nil else { return prepare(movie) }
        redo.insert(movie)
        exports[movie]?.cancel()
    }

    /// Makes the video to share, in the background, the way the Cutting room's Export does.
    func prepare(_ movie: URL) {
        preparing.insert(movie)
        Task {
            // No video and no picture before the screen was looked at: either could show a key.
            if keyFinder.needsLook(movie) {
                await look(movie)
                if trashing.contains(movie) {
                    preparing.remove(movie)
                    return trashNow(movie)
                }
                // Nothing of it was read yet, so what changed meanwhile is in it.
                redo.remove(movie)
            }
            noteKeys(movie)
            let still = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
            still.maximumSize = CGSize(width: 720, height: 720)
            still.appliesPreferredTrackTransform = true
            if let read = try? await still.image(at: .zero), let image = KeyCovers.covered(read.image, movie: movie, at: [0, read.actualTime.seconds]) {
                change(movie) { $0.picture = NSImage(cgImage: image, size: .zero) }
            }
            do {
                let (media, timeline) = try await EditorModel.opened(await TakeLibrary.item(movie))
                preparing.remove(movie)
                if trashing.contains(movie) { return trashNow(movie) }
                if redo.remove(movie) != nil { return prepare(movie) }
                let job = ExportJob(try ExportKind.mp4.session(media, timeline), name: movie.deletingPathExtension().lastPathComponent)
                exports[movie] = job
                let watch = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.change(movie) { $0.progress = job.progress } } }
                RunLoop.main.add(watch, forMode: .common)
                job.onEnd = { [weak self, weak job] in
                    watch.invalidate()
                    guard let self, let job else { return }
                    self.exports[movie] = nil
                    if self.trashing.contains(movie) { return self.trashNow(movie) }
                    if self.redo.remove(movie) != nil { return self.prepare(movie) }
                    if let url = job.done { self.ready(url, movie) } else { self.change(movie) { $0.problem = job.problem } }
                    self.app.library.reload()
                }
            } catch {
                preparing.remove(movie)
                if trashing.contains(movie) { return trashNow(movie) }
                change(movie) { $0.problem = "The video could not be made: \(error.localizedDescription)" }
            }
        }
    }

    private func look(_ movie: URL) async {
        looking.insert(movie)
        change(movie) { $0.looking = 0 }
        let watch = keyFinder.$progress.sink { [weak self] all in
            if let part = all[movie.path] { self?.change(movie) { $0.looking = part } }
        }
        await keyFinder.check(movie, first: true)
        watch.cancel()
        looking.remove(movie)
        change(movie) { $0.looking = nil }
    }

    private func noteKeys(_ movie: URL) {
        let covered = keyFinder.covered(movie).count, asked = keyFinder.asked(movie).count, failed = keyFinder.failed(movie)
        change(movie) { ($0.covered, $0.asked, $0.unchecked) = (covered, asked, failed) }
    }

    /// What is covered in it changed: the video made before is not offered any more, and is made again.
    func keysChanged(_ movie: URL) {
        if before?.movie == movie {
            before?.share = nil
            before?.made = nil
        }
        // Still being looked at for the first time: nothing was made yet.
        guard !looking.contains(movie) else { return }
        var shown = false
        if case .saved(let s)? = card, s.movie == movie { shown = true }
        if shown {
            change(movie) { ($0.share, $0.made, $0.progress, $0.picture) = (nil, nil, 0, nil) }
            noteKeys(movie)
        }
        if shown || preparing.contains(movie) || exports[movie] != nil { remake(movie) }
    }

    /// A video is still being made. Quitting waits for it no longer than for any export.
    var isMaking: Bool { !preparing.isEmpty || !exports.isEmpty }

    /// Why this recording's files can't be moved now. nil: they can.
    func holds(_ movie: URL) -> String? {
        if isOn, phase != .picking, into?.take.movie == movie { return "Your screen is being recorded into it. Stop that first." }
        return preparing.contains(movie) || exports[movie] != nil ? "Its video is still being made. Try again when it's done." : nil
    }

    func holds(project: String) -> String? {
        guard project == Self.project || project == into?.take.project else { return nil }
        return phase != .idle && phase != .picking ? "Your screen is being recorded into it. Stop that first." : isMaking ? "A video in it is still being made. Try again when it's done." : nil
    }

    private func change(_ movie: URL, _ body: (inout Saved) -> Void) {
        guard case .saved(var s)? = card, s.movie == movie else { return }
        body(&s)
        card = .saved(s)
    }

    private func ready(_ url: URL, _ movie: URL) {
        guard case .saved(let s)? = card, s.movie == movie else { return }
        let share = Self.readable(url, named: s.title)
        change(movie) { ($0.share, $0.made, $0.progress) = (share, url, 1) }
        Task {
            let still = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            still.maximumSize = CGSize(width: 720, height: 720)
            if let image = try? await still.image(at: .zero).image { change(movie) { $0.picture = NSImage(cgImage: image, size: .zero) } }
        }
    }

    /// The same video under a name to send. On this Mac's disk it takes no space of its own. Ones older than a day go.
    nonisolated static func readable(_ url: URL, named title: String, in folder: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("OpenCam/To share")) -> URL {
        let fm = FileManager.default
        for old in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let made = try? old.resourceValues(forKeys: [.creationDateKey]).creationDate, Date().timeIntervalSince(made) > 86400 { try? fm.removeItem(at: old) }
        }
        let name = ExportName.safe(title.replacingOccurrences(of: ":", with: "."), take: "") ?? "Screen recording"
        let place = folder.appendingPathComponent(UUID().uuidString), new = place.appendingPathComponent(name + "." + url.pathExtension)
        do {
            try fm.createDirectory(at: place, withIntermediateDirectories: true)
            try fm.copyItem(at: url, to: new)
            return new
        } catch { return url }
    }

    func copy() {
        guard case .saved(let s)? = card, let url = s.share else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([url as NSURL])
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.copied = false }
    }

    func reveal() {
        guard case .saved(let s)? = card else { return }
        NSWorkspace.shared.activateFileViewerSelecting([s.made ?? s.movie])
        show(nil)
    }

    /// In the Cutting room. `look`: on Masking, with the first key picked.
    func edit(look: Bool = false) {
        guard case .saved(let s)? = card else { return }
        show(nil)
        windows.openMain()
        if look { UserDefaults.standard.set("cuts", forKey: "editTab") }
        Task {
            app.openEditor(await TakeLibrary.item(app.library.now(s.movie)))
            guard look, let edit = app.edit else { return }
            for _ in 0..<100 where !edit.ready { try? await Task.sleep(for: .milliseconds(100)) }
            guard app.edit === edit else { return }
            let rows = edit.keyRows
            if let first = rows.first(where: { $0.key.asks }) ?? rows.first(where: { $0.key.isCovered }) { edit.pickKey(first.id) } else { edit.show(.blurs) }
        }
    }

    func trash() {
        guard case .saved(let s)? = card else { return }
        // Its video is still being made. That stops first, or its file would be left behind.
        guard holds(s.movie) == nil else {
            trashing.insert(s.movie)
            exports[s.movie]?.cancel()
            keyFinder.cancel(s.movie)
            return
        }
        trashNow(s.movie)
    }

    private func trashNow(_ movie: URL) {
        trashing.remove(movie)
        throwOut([movie] + SnippetFace.files(of: movie), "The screen recording is in the Trash.")
        // Not over the card of a newer one.
        if case .saved(let s)? = card, s.movie != movie { return }
        show(.cancelled("It's in the Trash."))
    }

    /// Out of the Trash, and on its card again. Also long after its card has gone, from the menu.
    func putBack() {
        guard let old = thrown, phase == .idle else { return }
        thrown = nil
        app.putBack(old.trashed)
        show(nil)
        guard FileManager.default.fileExists(atPath: old.movie.path) else { return }
        Task {
            let take = await TakeLibrary.item(old.movie)
            guard phase == .idle, card == nil else { return }
            show(.saved(.init(movie: old.movie, title: take.title, length: take.length)))
            if holds(old.movie) == nil { prepare(old.movie) }
        }
    }

    /// Only for pictures of the small windows in tests.
    func pose(_ phase: Phase, _ pick: Pick? = nil, seconds: Double = 0, level: Float = 0, muted: Bool = false, trouble: String? = nil, mic: String? = nil, card: Card? = nil, asks: Bool = false, changing: Bool = false, into: AppModel.Over? = nil, cameras: [DeviceInfo]? = nil) {
        (self.phase, self.pick, self.seconds, self.level, self.muted, self.trouble, micName, self.card) = (phase, pick, seconds, level, muted, trouble, mic, card)
        (self.asks, self.changing, self.into) = (asks, changing, into)
        if let cameras { self.cameras = cameras }
    }

    func show(_ new: Card?) {
        card = new
        copied = false
        windows.sync()
    }
}

extension SnippetTarget {
    var isArea: Bool { if case .area = self { true } else { false } }
    /// Also one from macOS's own picker, which has only windows here.
    var isWindow: Bool { switch self { case .window, .picked: true; default: false } }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { $0.uint32Value } }
}

/// The other files of a screen recording: the face, what was recorded into it later, and the face of that.
enum SnippetFace {
    static func files(of movie: URL) -> [URL] {
        guard let edit = try? Edit.load(for: movie) else { return [] }
        let name = movie.deletingPathExtension().lastPathComponent, all = (edit.more ?? []).map(\.file) + (edit.timeline?.files ?? [])
        var seen: Set<String> = []
        return all.filter { seen.insert($0).inserted }.compactMap { EditMedia.find($0, near: movie) }.filter { (try? Edit.load(for: $0))?.partOf == name }
    }
}

/// macOS's own picker, for one choice.
@MainActor
private final class ApplePicker: NSObject, @preconcurrency SCContentSharingPickerObserver {
    private let done: (SCContentFilter?) -> Void
    init(_ done: @escaping (SCContentFilter?) -> Void) { self.done = done }

    func open() {
        let picker = SCContentSharingPicker.shared
        picker.add(self)
        var setup = SCContentSharingPickerConfiguration()
        setup.allowedPickerModes = [.singleWindow]
        picker.defaultConfiguration = setup
        picker.isActive = true
        picker.present()
    }

    private var over = false

    func close() {
        over = true
        SCContentSharingPicker.shared.remove(self)
        SCContentSharingPicker.shared.isActive = false
    }

    private func end(_ filter: SCContentFilter?) {
        guard !over else { return }
        close()
        done(filter)
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) { DispatchQueue.main.async { self.end(filter) } }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) { DispatchQueue.main.async { self.end(nil) } }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) { DispatchQueue.main.async { self.end(nil) } }
}
