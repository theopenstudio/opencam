import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
import SwiftUI
import XCTest

/// Stands in for the camera and the mic. Each recording is a drawn video that is already in the folder.
final class PretendEngine: CaptureControlling {
    weak var delegate: CaptureEngineDelegate?
    let session = AVCaptureSession()
    private(set) var state = EngineState.idle { didSet { if state != oldValue { delegate?.engine(didChangeState: state) } } }
    var videoDevices = [DeviceInfo(id: "camera", name: "Camera")], audioDevices = [DeviceInfo(id: "mic", name: "Mic")]
    var selectedVideoID: String? = "camera", selectedAudioID: String? = "mic"
    let activeFormat: FormatInfo? = FormatInfo(id: "f", width: 1280, height: 720, fps: 30)
    var formats: [FormatInfo] { [activeFormat].compactMap { $0 } }
    let report = "", smaller: FormatInfo? = nil, isAuto = true, linkSpeed: Int? = nil, look = CameraLook()
    var currentTime = 0.0
    /// Set by a test that writes the screen beside the take.
    var filmed: (() -> CMTime?)?
    var fileTime: CMTime? { filmed?() }
    private(set) var isMuted = false
    private(set) var currentFiles: TakeFiles?
    var projectFolder: URL?
    var audioBufferTap: ((CMSampleBuffer) -> Void)?
    var pictureTap: ((CGImage, Double) -> Void)?
    private(set) var isOn = false, ownCard = false
    var isReady: Bool { isOn && !slow }
    /// The camera takes its time.
    var slow = false
    /// The black picture asked for, for a take with no camera.
    private(set) var without: CGSize?
    func goWithoutCamera(_ size: CGSize?) {
        guard state == .idle else { return }
        without = size
        delegate?.engineDevicesChanged()
    }
    let noReference = false

    /// What the next recordings give, and how long each is.
    var movies: [URL] = [], seconds = 3.0
    /// The files are closed only when a test says so.
    var holds = false
    var started = 0
    private var problem: String?

    func turnOn() { isOn = true; delegate?.engineDevicesChanged() }
    func turnOff() { isOn = false; delegate?.engineDevicesChanged() }
    func prepare(completion: @escaping (Bool, Bool) -> Void) { completion(true, true) }
    func selectVideo(_ id: String) {}
    func setOwnCard(_ on: Bool, camera: String?) { ownCard = on; delegate?.engineDevicesChanged() }
    func selectFormat(_ id: String?) {}
    func reconnect() {}
    func setCenterStage(_ on: Bool) {}
    func setUltraWide(_ on: Bool) {}
    func sayLensAgain() {}
    func selectAudio(_ id: String) {}
    func setMuted(_ muted: Bool) { isMuted = muted }

    func start(codec: VideoCodecChoice, small: Bool) throws -> TakeFiles {
        guard !movies.isEmpty else { without = nil; throw CocoaError(.fileNoSuchFile) }
        guard selectedVideoID != nil || without != nil else { throw RecorderError("No camera connected") }
        let movie = movies.removeFirst(), name = movie.deletingPathExtension()
        let files = TakeFiles(movie: movie, wav: name.appendingPathExtension("WAV"), folder: movie.deletingLastPathComponent(), baseName: name.lastPathComponent)
        (currentFiles, currentTime, problem) = (files, seconds, nil)
        started += 1
        state = .recording
        return files
    }

    func pause() { if state == .recording { state = .paused } }
    func resume() { if state == .paused { state = .recording } }
    func stop() { end(nil) }

    /// `problem`: the take ended by itself.
    func end(_ problem: String?) {
        guard state == .recording || state == .paused else { return }
        self.problem = problem
        state = .finishing
        if !holds { DispatchQueue.main.async { self.close() } }
    }

    func close() {
        guard state == .finishing, let files = currentFiles else { return }
        currentFiles = nil
        without = nil
        state = .idle
        delegate?.engine(didFinishTake: TakeResult(
            files: files, startedAt: Date(timeIntervalSince1970: 1_796_000_000), durationSeconds: currentTime, width: 1280, height: 720, fps: 30,
            droppedFrames: 2, codec: .hevc, cameraName: "Camera", micName: "Mic", sampleRate: 48000, problem: problem))
    }
}

/// What is on screen after Stop.
@MainActor
final class StopOpensTakeTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        let d = UserDefaults.standard
        was = ["recordingsFolder", "project", AfterStop.key, "afterTake", "autoFootage", "askFirst"].map { ($0, d.object(forKey: $0)) }
        for (key, _) in was { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("stop-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3), try await DrawnTakes.make(dir, 2, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        model.nextTakeTitle = "Take 19"
    }

    override func tearDown() async throws {
        // Nothing of a test stays in the Trash.
        model.putBack()
        model.closeEditor()
        try? await Task.sleep(for: .milliseconds(100))
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    /// Long enough for something that must not happen.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(500)) }

    /// Records one and stops it. Returns its movie.
    @discardableResult private func take() async throws -> URL {
        let movie = engine.movies[0]
        model.record()
        XCTAssertEqual(model.state, .recording)
        model.stop()
        try await wait("closed") { !self.model.hasTake && self.model.state == .idle }
        return movie
    }

    private func isClear(_ line: UInt = #line) {
        let c = model.clock
        XCTAssertNil(c.take, line: line)
        XCTAssertEqual(c.time, 0, line: line)
        XCTAssertEqual(c.fileSize, 0, line: line)
        XCTAssertEqual(c.dropped, 0, line: line)
        XCTAssertTrue(c.bar.pictures.isEmpty && c.bar.sentences.isEmpty && c.bar.said.isEmpty && c.bar.sound.isEmpty, line: line)
    }

    // MARK: Stop

    func testFinishTake() async throws {
        let movie = engine.movies[0], original = try Data(contentsOf: movie)
        model.go(.record)
        model.saved(movie, openAt: 0, review: true)
        try await wait("review") { self.model.finishTake != nil }
        let pending = try XCTUnwrap(model.finishTake)
        XCTAssertNil(model.edit)
        try model.checkFinish(pending)
        let result = await model.file(movie, new: "Window light")
        var filed = try XCTUnwrap(result)
        try model.checkFinish(filed)
        try model.rename(filed, to: "Morning")
        filed.title = "Morning"
        let first = try model.saveVersion(filed, name: "Original")
        model.completeTake(filed)
        XCTAssertNil(model.finishTake)
        XCTAssertEqual(model.edit?.take.title, "Morning")
        XCTAssertEqual(model.edit?.versions.current, first.id)
        XCTAssertEqual(try Data(contentsOf: filed.movie), original)
        XCTAssertThrowsError(try model.checkFinish(pending))
    }

    func testFinishAndStay() async throws {
        model.go(.record)
        model.afterStop = .stay
        model.saved(engine.movies[0], openAt: nil, review: true)
        try await wait("review") { self.model.finishTake != nil }
        let pending = try XCTUnwrap(model.finishTake)
        try model.checkFinish(pending)
        model.completeTake(pending)
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.savedTake?.movie, pending.movie)
    }

    func testStopOpensTheTakeAtItsStart() async throws {
        XCTAssertEqual(model.afterStop, .open, "Open it is the default")
        let movie = try await take()
        try await wait("open") { self.model.edit?.media != nil }
        let edit = try XCTUnwrap(model.edit)
        XCTAssertEqual(edit.take.movie.standardizedFileURL, movie.standardizedFileURL)
        XCTAssertEqual(edit.take.title, "Take 19")
        XCTAssertEqual(edit.head.time, 0)
        XCTAssertNotNil(edit.player.currentItem, "Its picture shows")
        XCTAssertEqual(model.room, .cutting)
        XCTAssertFalse(model.recording)
        XCTAssertFalse(engine.isOn, "The camera and mic go off after a take")
        XCTAssertNil(model.problem)
        isClear()
    }

    func testEStillOpensNearTheEnd() async throws {
        engine.movies = [try await DrawnTakes.make(dir, 3, title: "x", wide: true, seconds: 8)]
        engine.seconds = 8
        model.record()
        model.editNow()
        try await wait("open") { self.model.edit?.media != nil }
        XCTAssertEqual(model.edit?.head.time ?? 0, 3, accuracy: 0.05)
        XCTAssertNotNil(model.savedTake)
    }

    func testEOpensTheTakeAlsoWithStayInRecord() async throws {
        model.afterStop = .stay
        model.record()
        model.editNow()
        try await wait("open") { self.model.edit != nil }
        XCTAssertEqual(model.room, .cutting)
    }

    func testAPausedTakeOpensToo() async throws {
        model.record()
        model.togglePause()
        XCTAssertEqual(model.state, .paused)
        model.stop()
        try await wait("open") { self.model.edit != nil }
        XCTAssertEqual(model.edit?.head.time, 0)
    }

    /// Something else was chosen while the take was being read.
    func testItDoesNotPullYouOutOfAnotherRoom() async throws {
        engine.holds = true
        model.record()
        model.stop()
        engine.close()
        model.go(.cutting)
        XCTAssertEqual(model.room, .cutting)
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertTrue(model.showTakes)
    }

    // MARK: The bar

    func testTheBarSaysWhichTakeIsSaved() async throws {
        let movie = try await take()
        try await wait("bar") { self.model.savedTake != nil }
        XCTAssertEqual(model.savedTake, SavedTake(movie: movie, title: "Take 19", length: 3))
        XCTAssertNotNil(model.edit)
        XCTAssertEqual(SavedTake.words("Take 19", 493), "Take 19 is saved. 8:13")
        XCTAssertEqual(SavedTake.words("Long", 3725), "Long is saved. 1:02:05")
    }

    func testTheBarGoesWithTheFirstEdit() async throws {
        try await take()
        try await wait("open") { self.model.edit?.media != nil && self.model.savedTake != nil }
        let edit = try XCTUnwrap(model.edit)
        try await wait("words") { if case .ready = edit.words { true } else { false } }
        XCTAssertNotNil(model.savedTake, "Opening a take is not an edit")
        edit.seek(1)
        edit.split()
        XCTAssertTrue(edit.canUndo)
        XCTAssertNil(model.savedTake)
        _ = edit.undo()
        XCTAssertNil(model.savedTake, "It doesn't come back")
    }

    func testTheBarGoesWhenAnotherTakeIsOpened() async throws {
        let other = engine.movies[1]
        try await take()
        try await wait("bar") { self.model.savedTake != nil }
        model.openEditor(await TakeLibrary.item(other))
        XCTAssertEqual(model.edit?.take.movie, other)
        XCTAssertNil(model.savedTake)
    }

    func testTheBarGoesWhenTheTakeIsClosed() async throws {
        try await take()
        try await wait("bar") { self.model.savedTake != nil }
        model.closeEditor()
        XCTAssertNil(model.savedTake)
    }

    func testContinueRecordingFromTheBar() async throws {
        let movie = try await take()
        try await wait("open") { self.model.edit?.media != nil && self.model.savedTake != nil }
        model.recordMore()
        XCTAssertEqual(model.over?.kind, .more)
        XCTAssertEqual(model.over?.take.movie.standardizedFileURL, movie.standardizedFileURL)
        XCTAssertEqual(model.room, .record)
        XCTAssertNil(model.savedTake)
        model.cancelOver()
        XCTAssertEqual(model.room, .cutting)
    }

    func testNewRecordingFromTheBar() async throws {
        try await take()
        try await wait("bar") { self.model.savedTake != nil }
        model.newRecording()
        XCTAssertEqual(model.room, .record)
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        XCTAssertTrue(model.recording)
        XCTAssertFalse(model.canRecoverTake)
        isClear()
        XCTAssertEqual(engine.started, 1, "It waits for Record")
    }

    func testTrashFromTheBarAsksNothingAndCanBePutBack() async throws {
        let movie = try await take()
        try await wait("open") { self.model.edit?.media != nil && self.model.savedTake != nil }
        model.trashSaved()
        XCTAssertNil(model.trashing, "No question")
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        XCTAssertFalse(FileManager.default.fileExists(atPath: movie.path))
        XCTAssertNotNil(model.trashed)
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path))
        XCTAssertNil(model.problem)
    }

    // MARK: Stay in Record

    func testARoughTakeRunWaitsWhileYouRecordAndSaysWhatItMade() async throws {
        XCTAssertFalse(model.rough.isTaking)
        model.record()
        XCTAssertTrue(model.rough.isTaking)
        let item = await TakeLibrary.item(engine.currentFiles!.movie), run = RoughMaker.Run(id: "AI_1", take: item, lens: nil)
        model.roughEnded(run, .made(long: true, shorts: 2))
        XCTAssertNil(model.overlayNotice, "Nothing comes over a take")
        model.stop()
        try await wait("closed") { !self.model.hasTake && self.model.state == .idle }
        XCTAssertFalse(model.rough.isTaking)
        model.roughEnded(run, .made(long: true, shorts: 2))
        XCTAssertEqual(model.overlayNotice?.text, "\(item.title): 3 takes to record.")
        XCTAssertEqual(model.overlayNotice?.cards, "AI_1")
        model.roughEnded(run, .nothing(RoughMaker.tooShort))
        XCTAssertEqual(model.overlayNotice?.text, RoughMaker.tooShort)
        XCTAssertNil(model.overlayNotice?.cards)
    }

    func testWhatWaitedForTheStudioGoesOnOnce() {
        var went = 0
        model.afterStudio = { went += 1 }
        model.studioPicked()
        model.studioClosed()
        model.studioPicked()
        XCTAssertEqual(went, 1)
        model.afterStudio = { went += 1 }
        model.studioClosed()
        model.studioPicked()
        XCTAssertEqual(went, 1, "Closed without a place: nothing starts later")
    }

    func testStayInRecordSaysItIsSavedAndOpensIt() async throws {
        model.afterStop = .stay
        let movie = try await take()
        isClear()
        try await wait("line") { self.model.savedTake != nil }
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.room, .record)
        XCTAssertEqual(model.savedTake?.title, "Take 19")
        XCTAssertFalse(engine.isOn)
        model.openSaved()
        try await wait("open") { self.model.edit != nil }
        XCTAssertEqual(model.edit?.take.movie.standardizedFileURL, movie.standardizedFileURL)
        XCTAssertEqual(model.edit?.head.time, 0)
    }

    func testTheLineGoesWithTheNextTake() async throws {
        model.afterStop = .stay
        try await take()
        try await wait("line") { self.model.savedTake != nil }
        engine.turnOn()
        model.record()
        XCTAssertEqual(model.state, .recording)
        XCTAssertNil(model.savedTake)
        model.cancelTake()
        try await wait("closed") { !self.model.hasTake }
    }

    func testTheSettingIsKept() {
        XCTAssertEqual(AfterStop.saved(), .open)
        model.afterStop = .stay
        XCTAssertEqual(AfterStop.saved(), .stay)
        XCTAssertEqual(AppModel(engine: PretendEngine()).afterStop, .stay)
        XCTAssertEqual(model.afterTake, .nothing, "Copying is another setting")
    }

    // MARK: What stays as it was

    func testRWhileSavingGoesStraightOn() async throws {
        engine.holds = true
        model.record()
        model.stop()
        XCTAssertEqual(model.state, .finishing)
        model.record()
        engine.close()
        try await wait("next") { self.engine.started == 2 }
        try await settle()
        XCTAssertEqual(model.state, .recording)
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        engine.holds = false
        model.cancelTake()
        try await wait("closed") { !self.model.hasTake }
    }

    func testRightAfterItIsClosedRecordWins() async throws {
        engine.holds = true
        model.record()
        model.stop()
        engine.close()
        while model.hasTake { await Task.yield() }
        XCTAssertNil(model.edit)
        engine.turnOn()
        model.record()
        try await wait("next") { self.engine.started == 2 }
        try await settle()
        XCTAssertEqual(model.state, .recording)
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        engine.holds = false
        model.cancelTake()
        try await wait("closed") { !self.model.hasTake }
    }

    func testCancelStaysInRecord() async throws {
        let movie = engine.movies[0]
        model.record()
        model.cancelTake()
        try await wait("closed") { !self.model.hasTake }
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        XCTAssertEqual(model.room, .record)
        XCTAssertFalse(FileManager.default.fileExists(atPath: movie.path))
        XCTAssertNotNil(model.trashed)
        isClear()
    }

    func testRestartRecordsAgain() async throws {
        model.record()
        model.cancelTake(startOver: true)
        try await wait("again") { self.engine.started == 2 }
        try await settle()
        XCTAssertEqual(model.state, .recording)
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        model.putBack()
        model.cancelTake()
        try await wait("closed") { !self.model.hasTake }
    }

    func testATakeThatEndedEarlyIsCarriedOnFromRecord() async throws {
        model.record()
        engine.end("The camera was unplugged")
        try await wait("closed") { !self.model.hasTake }
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        XCTAssertTrue(model.canRecoverTake)
        XCTAssertEqual(model.room, .record)
        XCTAssertEqual(model.problem, "The take ended early: The camera was unplugged")
        isClear()
    }

    func testATakeStoppedBySleepIsCarriedOnFromRecord() async throws {
        model.record()
        model.goingToSleep()
        try await wait("closed") { !self.model.hasTake }
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertTrue(model.canRecoverTake)
    }

    func testAStudioRecordingStaysInTheStudio() async throws {
        try model.rooms.create()
        model.go(.podcast)
        model.enterRoom(try XCTUnwrap(model.rooms.all.first?.id))
        defer { model.rooms.leave() }
        engine.turnOn()
        XCTAssertTrue(model.inPodcast)
        let movie = try await take()
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
        XCTAssertEqual(model.room, .podcast)
        XCTAssertEqual(model.studioTake, movie)
        XCTAssertNotNil(model.clock.take)
    }

    func testATakeThatWaitsForItsCameraFileStaysInRecord() async throws {
        engine.setOwnCard(true, camera: nil)
        let movie = try await take()
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.room, .record)
        XCTAssertFalse(try Edit.load(for: movie).waiting?.isEmpty ?? true)
        XCTAssertNotNil(model.savedTake, "The bar is empty again, so it says where the take went")
        isClear()
    }

    func testDiscardContinuedRecordingClosesOnlyNewPart() async throws { try await discardPart(more: true) }
    func testDiscardOverdubClosesOnlyNewPart() async throws { try await discardPart(more: false) }

    private func discardPart(more: Bool) async throws {
        model.askFirst = false
        let original = try await take()
        try await wait("open") { self.model.edit?.media != nil }
        let before = try Data(contentsOf: original)
        if more { model.recordMore() } else { model.recordOver() }
        engine.turnOn()
        if more { model.record() }
        try await wait("part") { self.model.state == .recording }
        let part = try XCTUnwrap(model.liveMovie)
        model.end(.session)
        model.discardSession()
        XCTAssertEqual(model.ending?.why, .part)
        model.endAnyway()
        try await wait("closed") { self.model.over == nil && !self.model.hasTake && self.model.page == self.model.outside }
        XCTAssertEqual(try Data(contentsOf: original), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: part.path))
        XCTAssertNil(model.meetings[part])
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: part.path))
    }

    func testAContinuedTakeOpensAsItDid() async throws {
        try await take()
        try await wait("open") { self.model.edit?.media != nil }
        let edit = try XCTUnwrap(model.edit), was = edit.length
        model.recordMore()
        engine.turnOn()
        model.record()
        try await wait("part") { self.model.state == .recording }
        model.stop()
        try await wait("placed") { self.model.over == nil && !self.model.placing && !self.model.hasTake }
        try await settle()
        XCTAssertTrue(model.edit === edit)
        XCTAssertEqual(edit.length, was + 3, accuracy: 0.2)
        XCTAssertNil(model.savedTake)
        XCTAssertEqual(model.room, .cutting)
        isClear()
    }

    func testRecordOverAndInsertStayInTheEditor() async throws {
        model.askFirst = false
        try await take()
        try await wait("open") { self.model.edit?.media != nil }
        let edit = try XCTUnwrap(model.edit)
        model.insertHere()
        XCTAssertEqual(model.over?.kind, .insert)
        XCTAssertNil(model.savedTake)
        engine.turnOn()
        try await wait("part") { self.model.state == .recording }
        model.stop()
        try await wait("placed") { self.model.over == nil && !self.model.placing && !self.model.hasTake }
        try await settle()
        XCTAssertTrue(model.edit === edit)
        XCTAssertNil(model.savedTake)
    }

    /// Quitting closes the take. Nothing is opened on the way out.
    func testQuittingOpensNothing() async throws {
        model.record()
        var done = false
        model.finishThen { done = true }
        try await wait("done") { done }
        try await settle()
        XCTAssertNil(model.edit)
        XCTAssertNil(model.savedTake)
    }

    /// The next take never waits for copying.
    func testCopyingHoldsNothingUp() async throws {
        model.afterTake = .command
        model.afterCommand = "/bin/sleep 5"
        defer { UserDefaults.standard.removeObject(forKey: "afterCommand") }
        let copied = try await take()
        try await wait("open") { self.model.edit != nil }
        model.newRecording()
        engine.turnOn()
        model.record()
        XCTAssertEqual(model.state, .recording)
        model.cancelTake()
        try await wait("closed") { !self.model.hasTake }
        model.handoff.cancel(copied.deletingPathExtension().lastPathComponent)
    }

    func testALongNameIsShortenedForANarrowWindow() {
        XCTAssertEqual(SavedTake.short("Take 19"), "Take 19")
        XCTAssertEqual(SavedTake.short("The one about light and lamps"), "The one about ligh...")
    }

    // MARK: Pictures

    /// The window after Stop, both ways, when RECORDER_SHOTS names a folder. Drawn offscreen.
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        func shot(_ view: some View, _ size: CGSize, _ name: String) async throws {
            let host = NSHostingView(rootView: view.environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height).background(Color(white: 0.12)).foregroundStyle(.white).environment(\.colorScheme, .dark).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            try await Task.sleep(for: .milliseconds(700))
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            func player(_ v: NSView) -> AVPlayerLayer? { v.layer as? AVPlayerLayer ?? v.subviews.lazy.compactMap(player).first }
            // The player's own picture can't be drawn offscreen, so it's asked whether it has one.
            if let layer = player(host) { XCTAssertTrue(layer.isReadyForDisplay, name) }
            try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("stop-\(name).png"))
        }
        let sizes = [("", CGSize(width: 1500, height: 920)), ("-mid", CGSize(width: 1100, height: 720)), ("-small", Fit.smallest)]
        func main(_ name: String) async throws { for (n, size) in sizes { try await shot(MainView(model: model, prompter: model.prompter), size, name + n) } }

        model.tour.cancel()
        try await main("before")
        try await take()
        try await wait("open") { self.model.edit?.media != nil && self.model.savedTake != nil }
        try await settle()
        try await main("open")
        let edit = try XCTUnwrap(model.edit)
        try model.rename(edit.take, to: "The one about light, and why a window beats every lamp you can buy")
        try await main("long-name")
        model.newRecording()
        try await main("new-recording")
        model.afterStop = .stay
        engine.turnOn()
        try await take()
        try await wait("line") { self.model.savedTake != nil }
        try await main("stay")
        try await shot(SettingsView(model: model, library: model.library, scripts: model.scripts).general, CGSize(width: 640, height: 900), "settings")
    }
}

final class FinishProjectTests: XCTestCase {
    func testEmptyFoldersAndHiddenRoomDestinations() {
        let names = ["Client", "Room 1", "Old interview", "Room 2", "Stream"]
        XCTAssertEqual(TakeLibrary.destinations(names, excluding: ["Room 1", "Old interview"]),
                       ["Client", "Room 2", "Stream", "Screen recordings"])
        XCTAssertEqual(TakeLibrary.destinations([], excluding: []), ["Screen recordings", "Stream"])
    }

    func testProjectNameRequiredOnlyForCreation() {
        XCTAssertFalse(FinishProject.create.canSave(title: "Intro", folder: "  "))
        XCTAssertTrue(FinishProject.create.canSave(title: "Intro", folder: "Interviews"))
        XCTAssertTrue(FinishProject.existing(nil).canSave(title: "Intro", folder: ""))
        XCTAssertFalse(FinishProject.existing("Interviews").canSave(title: " ", folder: "Folder"))
        XCTAssertNotEqual(FinishProject.existing("New Project…"), .create)
    }
}
