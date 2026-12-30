import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// Quick screen recording, with made-up pictures and sound. No screen, camera or mic is recorded, and nothing is shown or played.
final class SnippetPlacesTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), right = CGRect(x: 1512, y: 200, width: 1920, height: 1080)

    func testDragMakesAnArea() {
        XCTAssertEqual(SnippetPlaces.area(from: CGPoint(x: 300.4, y: 500), to: CGPoint(x: 100, y: 200.2), in: screen), CGRect(x: 100, y: 200, width: 201, height: 300))
        // Out over the edge: cut to the display it began on.
        XCTAssertEqual(SnippetPlaces.area(from: CGPoint(x: 1400, y: 900), to: CGPoint(x: 1700, y: 1200), in: screen), CGRect(x: 1400, y: 900, width: 112, height: 82))
        XCTAssertFalse(SnippetPlaces.isArea(SnippetPlaces.area(from: CGPoint(x: 5, y: 5), to: CGPoint(x: 9, y: 8), in: screen)))
        XCTAssertFalse(SnippetPlaces.isArea(.null))
    }

    func testHandlesPullAndStop() throws {
        let r = CGRect(x: 100, y: 100, width: 400, height: 300)
        XCTAssertEqual(SnippetPlaces.handle(at: CGPoint(x: 102, y: 97), on: r), .init(x: -1, y: -1))
        XCTAssertEqual(SnippetPlaces.handle(at: CGPoint(x: 498, y: 250), on: r), .init(x: 1, y: 0))
        XCTAssertNil(SnippetPlaces.handle(at: CGPoint(x: 300, y: 250), on: r))
        XCTAssertEqual(SnippetPlaces.resized(r, .init(x: 1, y: 1), to: CGPoint(x: 600, y: 500), in: screen), CGRect(x: 100, y: 100, width: 500, height: 400))
        // Never turned inside out, never off the display.
        XCTAssertEqual(SnippetPlaces.resized(r, .init(x: -1, y: 0), to: CGPoint(x: 900, y: 0), in: screen).width, SnippetPlaces.least.width)
        XCTAssertEqual(SnippetPlaces.resized(r, .init(x: 1, y: 0), to: CGPoint(x: 9000, y: 0), in: screen).maxX, screen.maxX)
        XCTAssertEqual(SnippetPlaces.moved(r, by: CGSize(width: -500, height: 5000), in: screen).origin, CGPoint(x: 0, y: 682))
    }

    func testDisplaysAndWindowsShareOneSum() {
        // On a second display that is higher up.
        let r = CGRect(x: 1612, y: 1080, width: 300, height: 100)
        XCTAssertEqual(SnippetPlaces.inDisplay(r, screen: right), CGRect(x: 100, y: 100, width: 300, height: 100))
        let listed = CGRect(x: 10, y: 25, width: 200, height: 100), mac = SnippetPlaces.flipped(listed, first: screen)
        XCTAssertEqual(mac, CGRect(x: 10, y: 857, width: 200, height: 100))
        XCTAssertEqual(SnippetPlaces.flipped(mac, first: screen), listed)
    }

    func testThePillIsNearAndNotInTheWay() {
        let size = CGSize(width: 300, height: 50)
        let middle = CGRect(x: 400, y: 300, width: 500, height: 400), low = CGRect(x: 400, y: 10, width: 500, height: 400)
        XCTAssertLessThan(SnippetPlaces.panel(size, near: middle, in: screen).maxY, middle.minY)
        XCTAssertGreaterThan(SnippetPlaces.panel(size, near: low, in: screen).minY, low.maxY)
        XCTAssertTrue(screen.contains(SnippetPlaces.panel(size, near: screen, in: screen)))
        XCTAssertTrue(screen.contains(SnippetPlaces.panel(size, near: CGRect(x: 0, y: 300, width: 60, height: 60), in: screen)))
    }

    func testTheFaceIsWhereItWasSeen() throws {
        let area = CGRect(x: 200, y: 100, width: 1000, height: 500), circle = CGRect(x: 1000, y: 120, width: 140, height: 140)
        let box = SnippetPlaces.card(circle, on: area)
        XCTAssertEqual(box.x, 0.87, accuracy: 0.001)
        XCTAssertEqual(box.y, 0.82, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(box.width), 0.14, accuracy: 0.001)
        // As it is drawn in a video of that area, twice as sharp: a circle, in the same place.
        let frame = CGSize(width: 2000, height: 1000)
        let places = SceneLayout.face(at: box).places(in: frame) { $0 == .me ? frame : $0 == .camera2 ? CGSize(width: 1920, height: 1080) : nil }
        let face = try XCTUnwrap(places.last), screen = try XCTUnwrap(places.first)
        XCTAssertEqual(face.source, .camera2)
        XCTAssertEqual(face.box.midX, 1740, accuracy: 3)
        XCTAssertEqual(face.box.midY, 820, accuracy: 3)
        XCTAssertEqual(face.box.width, 280, accuracy: 3)
        XCTAssertEqual(face.box.height, face.box.width, accuracy: 1)
        XCTAssertEqual(face.radius, face.box.width / 2, accuracy: 1)
        XCTAssertEqual(screen.box, CGRect(origin: .zero, size: frame))
    }

    /// Beside each other, all of the screen shows. Only a face is cut to its place.
    func testTheScreenIsNeverCut() throws {
        let frame = CGSize(width: 1600, height: 900), all = LayoutChoices.ofScreen(.face(at: .init(x: 0.8, y: 0.8, width: 0.2)), .native)
        for choice in all where ["Side by side", "Stacked"].contains(choice.title) {
            let screen = try XCTUnwrap(choice.scene.places(in: frame) { $0 == .me ? frame : CGSize(width: 1920, height: 1080) }.first { $0.source == .me })
            XCTAssertEqual(screen.box, screen.picture, choice.title)
            XCTAssertEqual(screen.box.width / screen.box.height, 16.0 / 9, accuracy: 0.01, choice.title)
        }
    }

    /// Another shape in the same video: whole, in the middle, and the face stays where it was seen.
    func testAnotherShapeIsWholeWithBars() {
        let frame = CGSize(width: 1600, height: 900)
        XCTAssertEqual(SnippetRecorder.fitted(CGSize(width: 800, height: 450), in: frame), CGRect(origin: .zero, size: frame))
        XCTAssertEqual(SnippetRecorder.fitted(CGSize(width: 900, height: 900), in: frame), CGRect(x: 350, y: 0, width: 900, height: 900))
        XCTAssertEqual(SnippetRecorder.fitted(CGSize(width: 3200, height: 900), in: frame), CGRect(x: 0, y: 225, width: 1600, height: 450))
        XCTAssertEqual(SnippetRecorder.fitted(CGSize(width: 1066, height: 600), in: frame), CGRect(origin: .zero, size: frame), "Rounding is not a bar")
        let box = SnippetPlaces.inFrame(.init(x: 0.5, y: 0.5, width: 0.2), seen: CGSize(width: 900, height: 900), frame: frame)
        XCTAssertEqual(box.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(box.width, 180.0 / 1600, accuracy: 0.001)
        XCTAssertEqual(SnippetPlaces.inFrame(.init(x: 0, y: 1, width: 0.2), seen: CGSize(width: 900, height: 900), frame: frame).x, 350.0 / 1600, accuracy: 0.001)
    }

    func testKeysOfYourOwn() {
        let both: NSEvent.ModifierFlags = [.control, .option]
        XCTAssertEqual(SnippetKey.typed(code: 15, flags: both, characters: "r"), .key(.usual(.record)))
        XCTAssertEqual(SnippetKey.usual(.record).shown, "\u{2303}\u{2325}R")
        XCTAssertEqual(SnippetKey.typed(code: 53, flags: [], characters: nil), .stop)
        guard case .no = SnippetKey.typed(code: 15, flags: [], characters: "r"), case .no = SnippetKey.typed(code: 15, flags: .shift, characters: "R"),
              case .no = SnippetKey.typed(code: 8, flags: .command, characters: "c") else { return XCTFail("These keys are needed for typing") }
        // A function key needs nothing with it, and macOS's own marks on it don't count.
        guard case .key(let f) = SnippetKey.typed(code: 96, flags: .function, characters: "\u{F708}") else { return XCTFail("F5") }
        XCTAssertEqual(f.shown, "F5")
        XCTAssertEqual(f.flags, [])
        let old = UserDefaults.standard.object(forKey: "snippetRecordKeys")
        defer { UserDefaults.standard.set(old, forKey: "snippetRecordKeys") }
        f.save(.record)
        XCTAssertEqual(SnippetKey.record, f)
        SnippetKey.usual(.record).save(.record)
        XCTAssertNil(UserDefaults.standard.object(forKey: "snippetRecordKeys"))
    }

    /// After an update macOS's list has an entry that no longer counts. It goes once for each build, never one that was just turned on.
    @MainActor func testTheOldSwitchGoesOncePerBuild() async {
        let name = "screen-switch-\(UUID().uuidString)", store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        actor Seen { var apps: [String] = []; func add(_ app: String) { apps.append(app) } }
        let seen = Seen()
        func ask(_ build: String?, app: String? = "x.y", works: Bool = true) async -> Int {
            await ScreenSwitch.clearOld(app: app, build: build, store: store) { await seen.add($0); return works }
            return await seen.apps.count
        }
        var n = await ask("one", works: false)
        XCTAssertEqual(n, 1)
        n = await ask("one")
        XCTAssertEqual(n, 2, "It didn't work, so it is tried again")
        n = await ask("one")
        XCTAssertEqual(n, 2, "The switch may be on now, and count after a restart")
        n = await ask("two")
        XCTAssertEqual(n, 3, "An update")
        n = await ask("three", app: nil)
        XCTAssertEqual(n, 3, "swift run has no entry of its own")
        let apps = await seen.apps
        XCTAssertEqual(Set(apps), ["x.y"])
    }

    func testTheTakeSaysWhatItIsOf() throws {
        var take = Take(startedAt: Date(timeIntervalSince1970: 0), duration: 1, video: .init(file: "a.mov", width: 2, height: 2, fps: 30, codec: "hevc", droppedFrames: 0),
                        audio: .init(file: "", device: "", sampleRate: 48000), camera: Take.ofScreen, segments: [], mutes: [], marks: [], lineTimes: [])
        XCTAssertFalse(String(decoding: try take.jsonData(), as: UTF8.self).contains("\"screen\""))
        take.screen = .init(kind: "area", area: [1, 2, 300, 200], own: true)
        XCTAssertEqual(try JSONDecoder().decode(Take.self, from: take.jsonData()).screen, take.screen)
    }

    func testLongNamesAreShort() {
        XCTAssertEqual(SnippetPlaces.short("iPhone"), "iPhone")
        XCTAssertEqual(SnippetPlaces.short("MacBook Pro Camera"), "MacBook Pro Camera")
        let long = SnippetPlaces.short("Somebody's iPhone 19 Pro Max Desk View Camera")
        XCTAssertLessThanOrEqual(long.count, 22)
        XCTAssertTrue(long.hasPrefix("Somebody's") && long.hasSuffix("Camera"), long)
    }

    func testClock() {
        XCTAssertEqual([0, 9.9, 61, 3725].map(SnippetPlaces.clock), ["0:00", "0:09", "1:01", "1:02:05"])
    }

    func testLayoutsSayScreenAndMe() throws {
        let box = SceneLayout.Box(x: 0.8, y: 0.8, width: 0.2), all = LayoutChoices.ofScreen(.face(at: box), .native)
        XCTAssertEqual(all.map(\.title), ["Only the screen", "Me in the corner", "Side by side", "Stacked", "Only me"])
        XCTAssertEqual(all.filter(\.on).map(\.title), ["Me in the corner"])
        XCTAssertEqual(all[1].scene.card(.camera2)?.box, box, "Where it was put stays")
        XCTAssertEqual(LayoutChoices.ofScreen(all[0].scene, .native)[1].scene.card(.camera2)?.circle, true, "Round again after it was off")
    }

    @MainActor func testNamesOnThePicture() {
        XCTAssertEqual([CardSource.me, .camera2].map { EditorModel.cardName($0, ofScreen: true) }, ["Screen", "Me"])
        XCTAssertEqual([CardSource.me, .camera2].map { EditorModel.cardName($0, ofScreen: false) }, ["Me", "Camera 2"])
    }
}

@MainActor
final class SnippetRecordingTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("snippet-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: dir) }

    static func picture(_ w: Int, _ h: Int, luma: Int32, cb: UInt8 = 128, cr: UInt8 = 128) -> CVPixelBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CVPixelBufferLockBaseAddress(pb!, [])
        memset(CVPixelBufferGetBaseAddressOfPlane(pb!, 0), luma, CVPixelBufferGetBytesPerRowOfPlane(pb!, 0) * h)
        let c = CVPixelBufferGetBaseAddressOfPlane(pb!, 1)!.assumingMemoryBound(to: UInt8.self)
        for i in stride(from: 0, to: CVPixelBufferGetBytesPerRowOfPlane(pb!, 1) * CVPixelBufferGetHeightOfPlane(pb!, 1) - 1, by: 2) { (c[i], c[i + 1]) = (cb, cr) }
        CVPixelBufferUnlockBaseAddress(pb!, [])
        return pb!
    }

    private func until(_ what: String, _ seconds: Double = 20, _ body: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !body() {
            guard Date() < end else { return XCTFail("Waited too long: \(what)") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// A tone in memory, never played, as a mic sends it: on the recorder's queue, and without holes when the Mac is late.
    private func talk(_ r: SnippetRecorder) -> DispatchSourceTimer {
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: r.work), began = CMClockGetTime(CMClockGetHostTimeClock())
        var sent = 0
        t.schedule(deadline: .now(), repeating: 0.02)
        t.setEventHandler {
            let due = Int((CMClockGetTime(CMClockGetHostTimeClock()) - began).seconds * 48000) - sent
            guard due > 0 else { return }
            r.hear([Float](repeating: 0.4, count: due), channels: 1, at: began + CMTime(value: CMTimeValue(sent), timescale: 48000))
            sent += due
        }
        t.resume()
        return t
    }

    func testAStillScreenIsRecordedAllTheWay() async throws {
        // A Mac's first encoder can take half a second to start, as on GitHub's. One short take first, not the one looked at.
        let first = SnippetRecorder()
        var warm = false
        first.onFinish = { _ in warm = true }
        first.begin(try SnippetRecorder.newFiles(in: dir.appendingPathComponent("first")))
        first.got(Self.picture(640, 400, luma: 120))
        try await until("the first take") { first.state == .recording }
        try await Task.sleep(for: .milliseconds(300))
        first.stop()
        try await until("its end") { warm }
        let r = SnippetRecorder(), files = try SnippetRecorder.newFiles(in: dir)
        var result: SnippetResult?, states: [SnippetRecorder.State] = []
        r.onState = { states.append($0) }
        r.onFinish = { result = $0 }
        r.begin(files)
        let voice = talk(r)
        defer { voice.cancel() }
        // What was recorded is measured: a busy Mac sleeps longer than asked.
        let clock = ContinuousClock()
        var went = clock.now
        // One picture only: nothing on the screen moves.
        r.got(Self.picture(640, 400, luma: 120))
        try await until("the first picture") { r.state == .recording }
        try await Task.sleep(for: .milliseconds(700))
        var recorded = clock.now - went
        r.pause()
        let held = r.seconds
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(r.seconds, held, accuracy: 0.02, "Nothing counts while it's paused")
        went = clock.now
        r.resume()
        try await Task.sleep(for: .milliseconds(300))
        r.mute(true)
        try await Task.sleep(for: .milliseconds(500))
        recorded += clock.now - went
        r.stop()
        try await until("the end") { result != nil }
        let done = try XCTUnwrap(result)
        XCTAssertNil(done.problem)
        XCTAssertEqual([done.width, done.height], [640, 400])
        XCTAssertEqual(states, [.starting, .recording, .paused, .recording, .finishing, .idle])
        XCTAssertEqual(done.duration, recorded / .seconds(1), accuracy: 0.3, "About 1.5 s, without the pause")
        let movie = AVURLAsset(url: files.movie), length = try await movie.load(.duration).seconds
        XCTAssertEqual(length, done.duration, accuracy: 0.1)
        let track = try await movie.loadTracks(withMediaType: .video)[0], rate = try await track.load(.nominalFrameRate)
        XCTAssertGreaterThan(rate, 24, "A picture thirty times a second, though only one came")
        // Loud, and silent where the mic was off.
        let file = try AVAudioFile(forReading: files.wav), buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let all = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        XCTAssertEqual(Double(all.count) / 48000, done.duration, accuracy: 0.1)
        XCTAssertEqual(all[all.count / 4], 0.4, accuracy: 0.05)
        XCTAssertEqual(all.suffix(9600).map(abs).max() ?? 1, 0, accuracy: 0.001)
    }

    func testStoppedBeforeAPictureCame() async throws {
        let r = SnippetRecorder(), files = try SnippetRecorder.newFiles(in: dir)
        var result: SnippetResult?
        r.onFinish = { result = $0 }
        r.begin(files)
        r.stop(because: "macOS sent no picture of it.")
        try await until("the end") { result != nil }
        XCTAssertEqual(result?.duration, 0)
        XCTAssertEqual(r.state, .idle)
        XCTAssertEqual(result?.problem, "macOS sent no picture of it.")
    }

    /// From the first picture to a video to send, then cancelled ones, in a library of its own.
    private func inOwnLibrary(_ model: SnippetModel? = nil, _ body: (SnippetModel, AppModel) async throws -> Void) async throws {
        _ = NSApplication.shared
        let app = AppModel.shared, old = app.library.root, place = UserDefaults.standard.object(forKey: "recordingsFolder")
        app.library.use(dir)
        defer {
            app.library.use(old)
            UserDefaults.standard.set(place, forKey: "recordingsFolder")
        }
        try await body(model ?? SnippetModel(), app)
    }

    private func record(_ model: SnippetModel, seconds: Double = 0.8) async throws -> TakeFiles {
        let files = try SnippetRecorder.newFiles(in: Package.url(SnippetModel.project, in: dir).appendingPathComponent("media"))
        model.recorder.begin(files)
        model.recorder.got(Self.picture(1280, 720, luma: 60))
        try await until("recording") { model.phase == .recording }
        try await Task.sleep(for: .seconds(seconds))
        return files
    }

    func testSavedAsATakeWithAVideoToSend() async throws {
        try await inOwnLibrary { model, app in
            let files = try await record(model)
            XCTAssertGreaterThan(model.seconds, 0.3)
            model.stop()
            try await until("the card") { if case .saved = model.card { true } else { false } }
            XCTAssertEqual(model.phase, .idle)
            let take = try XCTUnwrap(Take.load(for: files.movie))
            XCTAssertTrue(take.isOfScreen)
            XCTAssertEqual(take.audio.device, SnippetModel.noMic)
            let item = await TakeLibrary.item(files.movie)
            XCTAssertTrue(item.ofScreen)
            XCTAssertEqual(item.project, "Screen recordings")
            XCTAssertTrue(item.title.hasPrefix("Screen"), item.title)
            var saved: SnippetModel.Saved?
            try await until("the video", 60) { if case .saved(let s)? = model.card, s.share != nil || s.problem != nil { saved = s; return true } else { return false } }
            XCTAssertNil(saved?.problem)
            let share = try XCTUnwrap(saved?.share)
            XCTAssertEqual(share.pathExtension, "mp4")
            XCTAssertTrue(share.lastPathComponent.hasPrefix("Screen"))
            XCTAssertFalse(share.lastPathComponent.contains(":"))
            let length = try await AVURLAsset(url: share).load(.duration).seconds
            XCTAssertEqual(length, take.duration, accuracy: 0.15)
            XCTAssertFalse(model.isMaking)
            try? FileManager.default.removeItem(at: share.deletingLastPathComponent())
        }
    }

    func testCancelGoesToTheTrashAndComesBack() async throws {
        try await inOwnLibrary { model, app in
            let files = try await record(model)
            model.cancel()
            try await until("the card") { if case .cancelled? = model.card { true } else { false } }
            XCTAssertFalse(FileManager.default.fileExists(atPath: files.movie.path))
            XCTAssertNotNil(app.trashed)
            // Also when the notice about it is long gone.
            XCTAssertNotNil(model.thrown)
            model.putBack()
            XCTAssertNil(model.thrown)
            XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: files.wav.path))
            XCTAssertNotNil(Take.load(for: files.movie))
            try await until("its card again", 60) { if case .saved(let s)? = model.card { s.movie == files.movie && (s.share != nil || s.problem != nil) } else { false } }
        }
    }

    /// X only asks. Whatever is answered, nothing is lost.
    func testXAsksAndKeepsEverything() async throws {
        try await inOwnLibrary { model, _ in
            let files = try await record(model, seconds: 0.4)
            model.askToCancel()
            XCTAssertTrue(model.asks)
            XCTAssertEqual(model.phase, .recording, "A question never stops the recording")
            let then = model.recorder.seconds
            try await until("it goes on") { model.recorder.seconds > then }
            model.keep()
            XCTAssertFalse(model.asks)
            XCTAssertEqual(model.phase, .recording)
            // Paused by hand first: it stays paused.
            model.togglePause()
            try await until("paused") { model.phase == .paused }
            model.askToCancel()
            model.keep()
            XCTAssertEqual(model.phase, .paused)
            // Pause's button works while it asks.
            model.askToCancel()
            model.togglePause()
            XCTAssertFalse(model.asks)
            try await until("on again") { model.phase == .recording }
            // The key asks, goes away by itself, and only a second press stops.
            model.endingFor = 0.2
            model.key()
            XCTAssertEqual(model.ending, .key)
            XCTAssertEqual(model.phase, .recording)
            try await until("the question goes") { model.ending == nil }
            XCTAssertEqual(model.phase, .recording)
            // Quitting asks too, and waits.
            model.ask(.quit)
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(model.ending, .quit)
            model.keepGoing()
            XCTAssertEqual(model.phase, .recording)
            model.endingFor = 6
            model.key()
            model.key()
            XCTAssertNil(model.ending)
            try await until("saved", 60) { if case .saved(let s)? = model.card { s.share != nil || s.problem != nil } else { false } }
            XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path))
        }
    }

    /// Another area is picked while it's paused. Esc goes on with what there was.
    func testPickingSomethingElse() async throws {
        try await inOwnLibrary { model, _ in
            _ = try await record(model, seconds: 0.3)
            model.changeWhat()
            XCTAssertTrue(model.changing)
            XCTAssertEqual(model.phase, .paused)
            model.togglePause()
            XCTAssertEqual(model.phase, .paused, "Not while you pick")
            model.choose(.window)
            XCTAssertTrue(model.changing)
            model.cancelPicking()
            XCTAssertFalse(model.changing)
            XCTAssertEqual(model.phase, .recording)
            model.changeWhat()
            model.stop()
            XCTAssertFalse(model.changing)
            try await until("saved", 60) { if case .saved(let s)? = model.card { s.share != nil || s.problem != nil } else { false } }
        }
    }

    /// More of a recording, with a face and the Mac's sound, goes into it, is one video, and leaves the list as it was.
    func testGoesOnInTheSameRecording() async throws {
        try await inOwnLibrary { model, app in
            let first = try await record(model)
            model.stop()
            try await until("the first", 60) { if case .saved(let s)? = model.card { s.share != nil || s.problem != nil } else { false } }
            guard case .saved(let card)? = model.card else { return XCTFail("no card") }
            XCTAssertTrue(card.canGoOn)
            let host = await TakeLibrary.item(first.movie)
            let over = AppModel.Over(take: host, start: host.length, kind: .more)
            model.pose(.idle, into: over)
            let second = try await record(model)
            XCTAssertNotNil(model.holds(first.movie), "It can't be thrown away under it")
            model.stop()
            try await until("both", 60) { if case .saved(let s)? = model.card { s.movie == first.movie && (s.share != nil || s.problem != nil) } else { false } }
            guard case .saved(let both)? = model.card else { return XCTFail("no card") }
            XCTAssertNil(both.problem)
            XCTAssertEqual(both.title, host.title)
            let parts = try XCTUnwrap(Edit.load(for: first.movie).more)
            XCTAssertEqual(parts.map(\.file), [second.movie.lastPathComponent])
            XCTAssertEqual(try Edit.load(for: second.movie).partOf, host.name)
            let length = try await AVURLAsset(url: try XCTUnwrap(both.share)).load(.duration).seconds
            XCTAssertEqual(length, host.length + parts[0].length, accuracy: 0.2)
            XCTAssertEqual(both.length, length, accuracy: 0.2)
            let list = await TakeLibrary.scan(dir).0
            XCTAssertEqual(list.filter { $0.partOf == nil }.map(\.name), [host.name])
            // Thrown away, all of it goes, and all of it comes back.
            XCTAssertEqual(SnippetFace.files(of: first.movie).map(\.lastPathComponent), [second.movie.lastPathComponent])
            model.trash()
            XCTAssertFalse(FileManager.default.fileExists(atPath: second.movie.path))
            model.putBack()
            XCTAssertTrue(FileManager.default.fileExists(atPath: second.movie.path))
            try await until("its video", 60) { if case .saved(let s)? = model.card { s.share != nil || s.problem != nil } else { false } }
            _ = app
        }
    }

    /// It can't go in: another shape, which the recorder never makes. What was recorded is a recording of its own, and the card says so.
    func testWhatDoesNotFitIsNotLost() async throws {
        try await inOwnLibrary { model, _ in
            let first = try await record(model)
            model.stop()
            try await until("the first", 60) { if case .saved(let s)? = model.card { s.share != nil || s.problem != nil } else { false } }
            let host = await TakeLibrary.item(first.movie)
            model.pose(.idle, into: .init(take: host, start: host.length, kind: .more))
            let files = try SnippetRecorder.newFiles(in: Package.url(SnippetModel.project, in: dir).appendingPathComponent("media"))
            model.recorder.begin(files)
            model.recorder.got(Self.picture(640, 400, luma: 60))
            try await until("recording") { model.phase == .recording }
            try await Task.sleep(for: .milliseconds(500))
            model.stop()
            try await until("its own card", 60) { if case .saved(let s)? = model.card { s.movie == files.movie } else { false } }
            guard case .saved(let s)? = model.card else { return }
            XCTAssertTrue(try XCTUnwrap(s.problem).contains("a recording of its own"))
            XCTAssertNotNil(Take.load(for: files.movie))
            XCTAssertNil(try Edit.load(for: first.movie).more)
            try await until("at rest", 60) { !model.isMaking }
        }
    }

    /// Start over begins the same again, and the first one is in the Trash.
    func testStartOver() async throws {
        try await inOwnLibrary { model, app in
            let first = try await record(model, seconds: 0.4)
            model.startOver()
            // There is no screen to pick here, so the second one ends by itself. What matters is that the first is safe.
            try await until("the Trash") { app.trashed != nil }
            XCTAssertFalse(FileManager.default.fileExists(atPath: first.movie.path))
            try await until("at rest") { !model.isOn }
            app.putBack()
            XCTAssertTrue(FileManager.default.fileExists(atPath: first.movie.path))
        }
    }

    /// Thrown away while its video is still being made: nothing of it stays behind.
    func testTrashWhileItsVideoIsMade() async throws {
        // The app's own one, so what the rest of the app may do meanwhile is asked of it.
        try await inOwnLibrary(.shared) { model, app in
            let files = try await record(model)
            model.stop()
            try await until("the card") { if case .saved = model.card { true } else { false } }
            XCTAssertNotNil(model.holds(files.movie))
            XCTAssertNotNil(model.holds(project: SnippetModel.project))
            XCTAssertThrowsError(try app.renameProject(SnippetModel.project, to: "Other"))
            model.trash()
            try await until("the Trash", 60) { if case .cancelled? = model.card { true } else { false } }
            XCTAssertFalse(FileManager.default.fileExists(atPath: files.movie.path))
            XCTAssertFalse(model.isMaking)
            XCTAssertNil(model.holds(project: SnippetModel.project))
            model.putBack()
            XCTAssertTrue(FileManager.default.fileExists(atPath: files.movie.path))
        }
    }

    /// The app died in the middle: the next start has the recording, its name, and the Mac's sound by its own name.
    func testCutShort() async throws {
        try await inOwnLibrary { model, app in
            let files = try await record(model)
            model.recorder.stop()
            try await until("saved") { if case .saved(let s)? = model.card { s.share != nil || s.problem != nil } else { false } }
            // As it is on the disk before anything was saved.
            try FileManager.default.removeItem(at: try XCTUnwrap(TakeStore.url(for: files.movie)))
            XCTAssertNil(Take.load(for: files.movie))
            try FileManager.default.copyItem(at: files.wav, to: Guest.voiceURL(for: files.movie))
            var facts = LiveFacts(movie: "", startedAt: Date(), camera: Take.ofScreen, mic: SnippetModel.noMic, codec: "hevc", fps: 30)
            facts.title = "Safari 10:42"
            do { _ = try LiveNote(facts, movie: files.movie, in: dir) }
            await app.finishCutShort(in: dir)
            app.problem = nil
            let item = await TakeLibrary.item(files.movie)
            XCTAssertEqual(item.title, "Safari 10:42")
            XCTAssertTrue(item.ofScreen)
            XCTAssertEqual(try Edit.load(for: files.movie).timeline?.guests?.map(\.name), [SnippetModel.macSound])
        }
    }

    func testQuittingSavesItFirst() async throws {
        try await inOwnLibrary { model, _ in
            let files = try await record(model, seconds: 0.4)
            var done = false
            model.finishThen { done = true }
            try await until("saved") { done }
            XCTAssertNotNil(Take.load(for: files.movie))
            XCTAssertFalse(model.isOn)
            // Let the video end before its folder goes.
            try await until("the video", 60) { if case .saved(let s)? = model.card { s.share != nil || s.problem != nil } else { true } }
        }
    }

    /// Your face where you saw it, round, over the screen, in the finished video.
    func testTheFaceIsInTheVideo() async throws {
        try await inOwnLibrary { model, _ in
            let files = try SnippetRecorder.newFiles(in: Package.url(SnippetModel.project, in: dir).appendingPathComponent("media"))
            let base = CMTime(seconds: 1000, preferredTimescale: 600)
            let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1), two = SecondWriter(url: SecondResult.url(beside: files), fps: 30) { [main] in main.map($0) }
            func sample(_ pb: CVPixelBuffer, _ s: Double) -> CMSampleBuffer {
                var fmt: CMVideoFormatDescription?, sb: CMSampleBuffer?
                CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &fmt)
                var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: base + CMTime(seconds: s, preferredTimescale: 600), decodeTimeStamp: .invalid)
                CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: fmt!, sampleTiming: &timing, sampleBufferOut: &sb)
                return sb!
            }
            // A dark screen, and a bright green face.
            let screen = Self.picture(1280, 720, luma: 40), face = Self.picture(640, 360, luma: 160, cb: 60, cr: 60)
            for i in 0..<45 {
                main.appendVideo(sample(screen, Double(i) / 30))
                two.appendVideo(sample(face, Double(i) / 30))
                usleep(4000)
            }
            main.pause(at: base + CMTime(seconds: 1.5, preferredTimescale: 600))
            let a = await withCheckedContinuation { c in main.finish { c.resume(returning: $0) } }, b = await withCheckedContinuation { c in two.finish { c.resume(returning: $0) } }
            model.layouts.add(.face(at: .init(x: 0.75, y: 0.7, width: 0.2)), at: 0)
            try model.save(SnippetResult(files: files, startedAt: Date(), duration: a.duration, width: a.width, height: a.height, fps: 30, dropped: 0,
                                         face: SecondResult(file: two.url, offset: b.offset, duration: b.duration, width: b.width, height: b.height, problem: nil), hasSound: false, problem: nil), "Safari")
            let (media, t) = try await EditorModel.opened(await TakeLibrary.item(files.movie))
            let job = ExportJob(try ExportKind.mp4.session(media, t), name: files.baseName)
            try await until("the video", 60) { job.done != nil || job.problem != nil }
            XCTAssertNil(job.problem)
            let still = AVAssetImageGenerator(asset: AVURLAsset(url: try XCTUnwrap(job.done)))
            let image = try await still.image(at: CMTime(seconds: 0.7, preferredTimescale: 600)).image
            XCTAssertEqual([image.width, image.height], [1280, 720])
            let rep = NSBitmapImageRep(cgImage: image)
            func green(_ x: Int, _ y: Int) -> Bool { let c = rep.colorAt(x: x, y: y)!; return c.greenComponent > c.redComponent + 0.2 && c.greenComponent > 0.4 }
            XCTAssertTrue(green(960, 504), "The middle of the face")
            XCTAssertTrue(green(960 + 110, 504))
            XCTAssertFalse(green(960 + 115, 504 - 115), "Round: its corners are the screen")
            XCTAssertFalse(green(200, 200))
            // The face's own file isn't a take in the list.
            let list = await TakeLibrary.scan(dir).0
            XCTAssertEqual(list.filter { $0.partOf == nil }.map(\.name), [files.baseName])
            // In the Cutting room, in the words for a screen.
            let edit = EditorModel(await TakeLibrary.item(files.movie))
            defer { edit.close() }
            try await until("the editor") { edit.media != nil && !edit.laidFiles.isEmpty }
            XCTAssertEqual(edit.layoutChoices(at: 0.5).first(where: \.on)?.title, "Me in the corner")
            XCTAssertFalse(edit.hasAngles)
            XCTAssertEqual(edit.moreLayouts(at: 0.5), [])
        }
    }

    func testTheMenuIsShortAndTheSameInTheDock() throws {
        _ = NSApplication.shared
        let model = SnippetModel(), menu = NSMenu()
        model.windows.menu.menuNeedsUpdate(menu)
        let titles = menu.items.map(\.title), dock = model.windows.menu.dock().items.map(\.title)
        XCTAssertEqual(Array(titles.prefix(3)), ["Record Area...", "Record Window...", "Record Whole Screen..."])
        XCTAssertEqual(Array(titles.suffix(2)), ["Open OpenCam", "Quit OpenCam"])
        XCTAssertEqual(dock, Array(titles.prefix(dock.count)))
        XCTAssertFalse(dock.contains { $0.contains("Quit") }, "The Dock has its own")
        // It says when there is no camera, and has it when there is.
        model.pose(.idle, cameras: [])
        XCTAssertTrue(model.noCamera)
        XCTAssertTrue(model.windows.menu.dock().items.contains { $0.title == "My Face: No camera connected" && !$0.isEnabled })
        model.pose(.idle, cameras: [.init(id: "x", name: "Cam")])
        XCTAssertFalse(model.windows.menu.dock().items.contains { $0.title.contains("No camera connected") })
    }

    func testWindowsOfAppsAreListedWithoutAsking() {
        _ = NSApplication.shared
        for w in SnippetWindow.all() {
            XCTAssertGreaterThanOrEqual(w.rect.width, 80)
            XCTAssertFalse(w.app.isEmpty)
        }
    }
}
