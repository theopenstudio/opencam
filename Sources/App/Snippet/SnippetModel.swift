import AppKit
import AVFoundation
import Capture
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
    }

    /// What the card says when there is no recording to show.
    enum Card { case saved(Saved), permission, message(String), cancelled }

    @Published private(set) var phase = Phase.idle
    @Published var mode = Mode(rawValue: UserDefaults.standard.string(forKey: "snippetMode") ?? "") ?? .area { didSet { UserDefaults.standard.set(mode.rawValue, forKey: "snippetMode") } }
    @Published private(set) var pick: Pick?
    @Published private(set) var seconds = 0.0
    @Published private(set) var level: Float = 0
    @Published private(set) var muted = false
    /// Said on the pill while it records.
    @Published private(set) var trouble: String?
    @Published private(set) var card: Card?
    @Published private(set) var copied = false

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
        recorder.onFinish = { [weak self] in self?.finished($0) }
        camera.onError = { [weak self] why in
            guard let self else { return }
            self.trouble = "Your camera isn't recorded: \(why)"
            self.windows.sync()
        }
    }

    // MARK: Devices

    var mics: [DeviceInfo] { app.mics }
    var cameras: [DeviceInfo] { app.cameras }
    private var micDevice: AVCaptureDevice? {
        guard usesMic, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return nil }
        return [chosenMic, app.micID].compactMap { $0 }.lazy.compactMap { AVCaptureDevice(uniqueID: $0) }.first ?? AVCaptureDevice.default(for: .audio)
    }
    private var faceDevice: AVCaptureDevice? {
        guard usesFace, AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return nil }
        return [chosenFace, app.cameraID].compactMap { $0 }.lazy.compactMap { AVCaptureDevice(uniqueID: $0) }.first ?? AVCaptureDevice.default(for: .video)
    }
    /// Wanted, and turned off for OpenCam in macOS.
    var micBlocked: Bool { usesMic && [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .audio)) }
    var faceBlocked: Bool { usesFace && [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }
    func openPrivacy(_ what: String) {
        cancelPicking()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(what)") { NSWorkspace.shared.open(url) }
    }
    var micShown: String { micDevice?.localizedName ?? "Mic" }
    var faceShown: String { faceDevice?.localizedName ?? "Camera" }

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
        if app.call.isLive { return "You're on a call in OpenCam. Leave it first, then record your screen." }
        if let free = try? app.library.root.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free > 0, free < 2_000_000_000 {
            return "The disk is almost full. Free some space before recording."
        }
        return nil
    }

    /// From a menu or a key.
    func choose(_ mode: Mode) {
        guard phase == .idle || phase == .picking else { return }
        self.mode = mode
        if phase == .picking { return windows.sync() }
        if let why = inTheWay { return show(.message(why)) }
        guard CGPreflightScreenCaptureAccess() else { return askPermission() }
        show(nil)
        (trouble, pick) = (nil, nil)
        phase = .picking
        warm()
    }

    /// The key: picks, or stops and saves what is being recorded.
    func key() { isRecording ? stop() : phase == .picking ? cancelPicking() : choose(mode) }

    func cancelPicking() {
        guard phase == .picking else { return }
        picker?.close()
        picker = nil
        windows.quiet = false
        phase = .idle
        warm()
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
    }

    // MARK: Permission

    private func askPermission() {
        show(.permission)
        asking?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard case .permission? = self.card else { self.asking?.invalidate(); return }
                if CGPreflightScreenCaptureAccess() { self.asking?.invalidate(); self.choose(self.mode) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        asking = timer
    }

    /// macOS puts OpenCam in its list once it has asked.
    func openPermission() {
        CGRequestScreenCaptureAccess()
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
        micName = micDevice?.localizedName
        if micBlocked { trouble = "macOS doesn't let OpenCam use your mic, so your voice isn't recorded." }
        if faceBlocked { trouble = "macOS doesn't let OpenCam use your camera, so your face isn't recorded." }
        windows.sync()
        Task {
            do {
                let folder = Package.url(Self.project, in: app.library.root).appendingPathComponent("media")
                let files = try SnippetRecorder.newFiles(in: folder)
                app.library.live = files.baseName
                var facts = LiveFacts(movie: "", startedAt: Date(), camera: Take.ofScreen, mic: micName ?? Self.noMic, codec: VideoCodecChoice.hevc.jsonName, fps: SnippetRecorder.fps)
                facts.title = title
                note = try? LiveNote(facts, movie: files.movie, in: app.library.root)
                layouts = SceneFile()
                placeFace()
                try await recorder.start(pick.target, files: files, face: camera.isRunning ? camera : nil, sound: usesSound, hide: windows.hidden)
                if mine == run, isOn, camera.isRunning { try? layouts.save(for: files.movie) }
            } catch {
                guard mine == run else { return }
                note?.done()
                note = nil
                rest()
                show(.message("Your screen could not be recorded. \(error.localizedDescription)"))
            }
        }
        // macOS says nothing when no picture comes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.phase == .starting, self.run == mine else { return }
            self.never = "macOS didn't answer. If it is asking you something, answer that and try again."
            self.recorder.stop(because: "macOS sent no picture of it.")
        }
    }

    static let noMic = "No mic", macSound = "Computer sound"

    private var title: String { "\(pick?.target.isArea == true ? "Screen area" : pick?.label ?? "Screen") \(Date().formatted(date: .omitted, time: .shortened))" }

    private func changed(_ state: SnippetRecorder.State) {
        switch state {
        case .recording:
            phase = .recording
            if clock == nil { tick() }
        case .paused: phase = .paused
        case .finishing: phase = .saving
        case .starting: phase = .starting
        // Nothing had begun yet, so nothing will be handed over.
        case .idle:
            if phase == .starting {
                run += 1
                note?.done()
                note = nil
                rest()
                if let never { show(.message(never)) }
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

    func togglePause() { phase == .paused ? recorder.resume() : recorder.pause() }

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

    /// Stops, and what was recorded goes to the Trash, with a way back. Nothing asks: the way back is quicker than a question.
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
        layouts.add(.face(at: box), at: isRecording ? recorder.seconds : 0)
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
            return throwAway ? () : show(.message("Nothing was recorded. \(r.problem ?? "")"))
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
        let thrown = throwAway, more = again
        if thrown { app.throwOut([movie] + (r.face.map { [$0.file] } ?? []), "Screen recording cancelled. It's in the Trash.") }
        if thrown, more, whenDone.isEmpty {
            phase = .picking  // the mic and the camera stay on
            return begin()
        }
        rest()
        app.library.reload()
        if thrown { return show(.cancelled) }
        var saved = Saved(movie: movie, title: title, length: r.duration)
        saved.problem = wrong
        show(.saved(saved))
        prepare(movie)
        if isSaved { app.sendAfter(movie, json: TakeStore.url(for: movie)) }
    }

    /// Makes a take of the files, like any other in the Cutting room.
    func save(_ r: SnippetResult, _ title: String) throws {
        let movie = r.files.movie, seconds = (r.duration * 1000).rounded() / 1000
        if muted, !mutes.isEmpty { mutes[mutes.count - 1].end = seconds }
        let take = Take(
            startedAt: r.startedAt, duration: seconds,
            video: .init(file: movie.lastPathComponent, width: r.width, height: r.height, fps: r.fps, codec: VideoCodecChoice.hevc.jsonName, droppedFrames: r.dropped),
            audio: .init(file: r.files.wav.lastPathComponent, device: micName ?? Self.noMic, sampleRate: 48000),
            camera: Take.ofScreen, segments: [.init(start: 0, end: seconds, firstLine: nil, lastLine: nil)], mutes: mutes, marks: [], lineTimes: [])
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

    /// Makes the video to share, in the background, the way the Cutting room's Export does.
    func prepare(_ movie: URL) {
        preparing.insert(movie)
        Task {
            let still = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
            still.maximumSize = CGSize(width: 720, height: 720)
            still.appliesPreferredTrackTransform = true
            if let image = try? await still.image(at: .zero).image { change(movie) { $0.picture = NSImage(cgImage: image, size: .zero) } }
            do {
                let (media, timeline) = try await EditorModel.opened(await TakeLibrary.item(movie))
                preparing.remove(movie)
                if trashing.contains(movie) { return trashNow(movie) }
                let job = ExportJob(try ExportKind.mp4.session(media, timeline), name: movie.deletingPathExtension().lastPathComponent)
                exports[movie] = job
                let watch = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.change(movie) { $0.progress = job.progress } } }
                RunLoop.main.add(watch, forMode: .common)
                job.onEnd = { [weak self, weak job] in
                    watch.invalidate()
                    guard let self, let job else { return }
                    self.exports[movie] = nil
                    if self.trashing.contains(movie) { return self.trashNow(movie) }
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

    /// A video is still being made. Quitting waits for it no longer than for any export.
    var isMaking: Bool { !preparing.isEmpty || !exports.isEmpty }

    /// Why this recording's files can't be moved now. nil: they can.
    func holds(_ movie: URL) -> String? {
        preparing.contains(movie) || exports[movie] != nil ? "Its video is still being made. Try again when it's done." : nil
    }

    func holds(project: String) -> String? {
        guard project == Self.project else { return nil }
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

    /// In the Cutting room.
    func edit() {
        guard case .saved(let s)? = card else { return }
        show(nil)
        windows.openMain()
        Task { app.openEditor(await TakeLibrary.item(s.movie)) }
    }

    func trash() {
        guard case .saved(let s)? = card else { return }
        // Its video is still being made. That stops first, or its file would be left behind.
        guard holds(s.movie) == nil else {
            trashing.insert(s.movie)
            exports[s.movie]?.cancel()
            return
        }
        trashNow(s.movie)
    }

    private func trashNow(_ movie: URL) {
        trashing.remove(movie)
        app.throwOut([movie] + SnippetFace.files(of: movie), "The screen recording is in the Trash.")
        // Not over the card of a newer one.
        if case .saved(let s)? = card, s.movie != movie { return }
        show(.cancelled)
    }

    func putBack() {
        app.putBack()
        show(nil)
    }

    /// Only for pictures of the small windows in tests.
    func pose(_ phase: Phase, _ pick: Pick? = nil, seconds: Double = 0, level: Float = 0, muted: Bool = false, trouble: String? = nil, mic: String? = nil, card: Card? = nil) {
        (self.phase, self.pick, self.seconds, self.level, self.muted, self.trouble, micName, self.card) = (phase, pick, seconds, level, muted, trouble, mic, card)
    }

    func show(_ new: Card?) {
        card = new
        copied = false
        windows.sync()
    }
}

extension SnippetTarget {
    var isArea: Bool { if case .area = self { true } else { false } }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { $0.uint32Value } }
}

/// The face's file of a screen recording: a take of its own that is part of it.
enum SnippetFace {
    static func files(of movie: URL) -> [URL] {
        let t = (try? Edit.load(for: movie))?.timeline
        return (t?.angles?[movie.lastPathComponent] ?? []).map { movie.deletingLastPathComponent().appendingPathComponent($0.file) }.filter { FileManager.default.fileExists(atPath: $0.path) }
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
