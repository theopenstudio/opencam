import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest

/// Presenter mode as one button: on and off again, what comes back, and what the take remembers of it.
/// A made-up camera and made-up monitors. Nothing is on the screen and nothing of the screen is recorded.
@MainActor
final class PresenterModeTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = [], feeds: [DispatchSourceTimer] = []
    private var present: PresentModel { model.present }
    private var scene: SceneModel { model.scene }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1280, height: 720), room: CGRect(x: 0, y: 0, width: 1280, height: 700))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1280, y: 0, width: 800, height: 600), room: CGRect(x: 1280, y: 0, width: 800, height: 580))
    private let three = Monitor(id: 93, name: "Side", frame: CGRect(x: -640, y: 0, width: 640, height: 480), room: CGRect(x: -640, y: 0, width: 640, height: 460))
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "faceShape", "presenterKeys"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("presenter-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        monitors = [one]
        // Never the real mouse: over the second made-up monitor, that is the one in the picture.
        present.mouse = { CGPoint(x: 640, y: 360) }
        present.there = { [unowned self] in monitors }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] id in
            await Task.yield()
            arrive(monitors.first { $0.id == id }!.frame.size, scene.screen)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            arrive(monitors.first { $0.id == id }!.frame.size, capture)
        }
        present.unshare = { [unowned self] in
            hush()
            scene.screen.onChange?(nil, nil)
        }
    }

    override func tearDown() async throws {
        hush()
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.putBack()
        model.closeEditor()
        SnippetModel.shared.pose(.idle)
        present.menu.present = nil
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<600 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    private func arrive(_ size: CGSize, _ capture: ScreenCapture) { capture.onChange?(size, nil) }

    /// Pictures of that size from now on, as a shared screen sends them.
    private func feed(_ capture: ScreenCapture, _ size: CGSize) {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        let picture = pb!
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "test.screen.\(feeds.count)"))
        timer.schedule(deadline: .now(), repeating: 1.0 / 30)
        timer.setEventHandler { capture.onQueue { capture.got(picture) } }
        timer.resume()
        feeds.append(timer)
    }

    private func hush() {
        feeds.forEach { $0.cancel() }
        feeds = []
    }

    private func on(_ chosen: [Monitor]? = nil) async throws {
        if let chosen { present.start(on: chosen) } else { present.toggle(); present.startTicked() }
        try await wait("presenting") { self.present.isOn }
    }

    private func off() async throws {
        present.toggle()
        XCTAssertFalse(present.isOn)
    }

    // MARK: Which monitors

    func testTheFirstTimeAsksAndThenItIsTheSameOnes() async throws {
        monitors = [one, two]
        model.record()
        present.toggle()
        XCTAssertTrue(present.choosing)
        XCTAssertEqual(present.phase, .off)
        present.tick(two)
        present.startTicked()
        try await wait("presenting") { self.present.isOn }
        try await off()
        present.toggle()
        XCTAssertTrue(present.choosing)
        XCTAssertEqual(present.ticked, [91, 92])
        present.startTicked()
        try await wait("again") { self.present.isOn }
        XCTAssertEqual(present.monitors, [one, two])
        try await off()
        // A right-click: the list again, ticked as it was.
        present.choose()
        XCTAssertTrue(present.choosing)
        XCTAssertEqual(present.ticked, [91, 92])
        present.choosing = false
        // The remembered ones aren't all there: it asks.
        monitors = [one, three]
        present.toggle()
        XCTAssertTrue(present.choosing)
        XCTAssertEqual(present.phase, .off)
    }

    // MARK: Off gives back what was there

    func testScreensFromAddScreenComeBackAsTheyWere() async throws {
        var again = 0
        present.keep = { [unowned self] in
            guard scene.screenSize != nil else { return nil }
            return { [unowned self] in
                await Task.yield()
                again += 1
                scene.screen.onChange?(CGSize(width: 1000, height: 700), nil)
            }
        }
        model.record()
        engine.currentTime = 1
        // Two screens put in by hand: a window, and one beside it.
        scene.screen.onChange?(CGSize(width: 1000, height: 700), nil)
        let beside = try await scene.addMonitor { $0.onChange?(CGSize(width: 640, height: 480), nil) }
        try await Task.sleep(for: .milliseconds(100))
        let before = scene.scene
        engine.currentTime = 2
        try await on([one])
        XCTAssertEqual(scene.screenSize, one.frame.size)
        XCTAssertNotNil(scene.monitors[beside], "It is still recorded")
        XCTAssertFalse(scene.scene.shows(.screen(beside)), "And not shown meanwhile")
        engine.currentTime = 3
        try await off()
        try await wait("shared again") { again == 1 && self.scene.screenSize == CGSize(width: 1000, height: 700) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(scene.scene, before, "The layout it had")
        XCTAssertNotNil(scene.monitors[beside])
        XCTAssertEqual(model.state, .recording)
        XCTAssertNil(model.problem)
        XCTAssertEqual(scene.file.presented(in: 4), [.init(start: 2, end: 3)])
        // And the same once more.
        engine.currentTime = 4
        try await on()
        engine.currentTime = 5
        try await off()
        try await wait("shared again") { again == 2 && self.scene.screenSize != nil }
        XCTAssertEqual(scene.file.presented(in: 6), [.init(start: 2, end: 3), .init(start: 4, end: 5)])
    }

    func testAScreenThatIsGoneIsSaidAndTheTakeGoesOn() async throws {
        present.keep = { [unowned self] in
            scene.screenSize == nil ? nil : { throw RecorderError("That window was closed.") }
        }
        model.record()
        scene.screen.onChange?(CGSize(width: 1000, height: 700), nil)
        try await on([one])
        try await off()
        try await wait("said") { self.model.problem != nil }
        XCTAssertTrue(model.problem?.contains("That window was closed. Your take goes on without it.") == true, model.problem ?? "")
        XCTAssertNil(scene.screenSize)
        XCTAssertEqual(model.state, .recording)
    }

    // MARK: One take

    func testOnAndOffSeveralTimesIsOneTake() async throws {
        monitors = [one, two]
        let zero = CACurrentMediaTime()
        engine.filmed = { CMTime(seconds: CACurrentMediaTime() - zero, preferredTimescale: 48000) }
        present.share = { [unowned self] id in
            await Task.yield()
            let size = monitors.first { $0.id == id }!.frame.size
            arrive(size, scene.screen)
            feed(scene.screen, size)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            let size = monitors.first { $0.id == id }!.frame.size
            arrive(size, capture)
            feed(capture, size)
        }
        /// The take's clock, after a moment of it.
        func pass(_ seconds: Double = 0.5) async throws -> Double {
            try await Task.sleep(for: .seconds(seconds))
            engine.currentTime = CACurrentMediaTime() - zero
            return engine.currentTime
        }
        model.record()
        let files = try XCTUnwrap(engine.currentFiles)
        var marks: [Timeline.Range] = []
        for turn in 0..<2 {
            let from = try await pass()
            try await on(turn == 0 ? monitors : nil)
            XCTAssertEqual(present.monitors, monitors)
            // Presenter mode can be on before the synthetic feed reaches the writer.
            // Start the measured hold only after this turn's second monitor is writing.
            let second = SceneFile.monitorURL(for: files.movie, turn + 1)
            try await wait("monitor file for turn \(turn + 1)") {
                FileManager.default.fileExists(atPath: second.path)
            }
            let to = try await pass()
            try await off()
            marks.append(.init(start: from, end: to))
        }
        let end = try await pass()
        XCTAssertEqual(engine.started, 1, "Never started again")
        XCTAssertEqual(engine.currentFiles, files, "One camera file")
        func same(_ found: [Timeline.Range]) {
            XCTAssertEqual(found.count, marks.count, "\(found)")
            for (a, b) in zip(found, marks) {
                XCTAssertEqual(a.start, b.start, accuracy: 0.05)
                XCTAssertEqual(a.end, b.end, accuracy: 0.05)
            }
        }
        same(scene.file.presented(in: end))
        model.stop()
        try await wait("saved") { !self.model.hasTake }
        hush()
        // Opened again.
        let saved = try XCTUnwrap(SceneFile.load(for: files.movie))
        same(saved.presented(in: end))
        XCTAssertTrue(saved.scene(at: 0.1).isJustMe)
        XCTAssertTrue(saved.scene(at: marks[0].start + 0.1).shows(.screen(0)))
        XCTAssertTrue(saved.scene(at: marks[0].end + 0.1).isJustMe, "Off gave back what was there")
        XCTAssertTrue(saved.scene(at: marks[1].start + 0.1).shows(.screen(0)))
        // The first screen is one file from the first time to the end. The second monitor has one for each time.
        XCTAssertEqual(SceneFile.screenURLs(for: files.movie).count, 1)
        let beside = SceneFile.monitorURLs(for: files.movie)
        XCTAssertEqual(beside, [[SceneFile.monitorURL(for: files.movie, 1)], [SceneFile.monitorURL(for: files.movie, 2)]])
        for url in [SceneFile.screenURL(for: files.movie)] + beside.flatMap({ $0 }) {
            let length = try await AVURLAsset(url: url).load(.duration).seconds
            XCTAssertEqual(length, end, accuracy: 0.15, "No gap: \(url.lastPathComponent)")
        }
    }

    // MARK: On disk and on the keys

    func testATakeWithoutTheMarkOpensAndNoneIsWritten() throws {
        var file = SceneFile()
        var shown = SceneLayout()
        shown.fill = true
        file.add(SceneLayout(), at: 0)
        file.add(shown, at: 1)
        let old = try JSONEncoder().encode(file)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("presenter"), "A take without it is saved as before")
        XCTAssertEqual(try JSONDecoder().decode(SceneFile.self, from: old).presented(in: 5), [])
        file.add(shown, at: 2, presenter: true)
        XCTAssertEqual(file.changes.count, 3, "The mark alone is a change")
        file.add(SceneLayout(), at: 3)
        XCTAssertEqual(file.presented(in: 5), [.init(start: 2, end: 5)], "nil leaves it as it was")
        file.add(SceneLayout(), at: 4, presenter: false)
        XCTAssertEqual(file.presented(in: 5), [.init(start: 2, end: 4)])
        XCTAssertEqual(try JSONDecoder().decode(SceneFile.self, from: JSONEncoder().encode(file)), file)
    }

    func testItsKeysAreControlOptionFAndCanBeChanged() {
        XCTAssertEqual(SnippetKey.presenter.shown, "\u{2303}\u{2325}F")
        XCTAssertEqual(Set(SnippetKey.Use.allCases.map { SnippetKey.usual($0).shown }).count, SnippetKey.Use.allCases.count, "No two uses come with the same keys")
        SnippetKey(code: 5, flags: [.command, .option], name: "G").save(.presenter)
        XCTAssertEqual(SnippetKey.presenter.shown, "\u{2325}\u{2318}G")
        SnippetKey.usual(.presenter).save(.presenter)
        XCTAssertNil(UserDefaults.standard.object(forKey: "presenterKeys"))
    }

    /// A scrap from before presenter mode is undone, and the take still knows when it was on. The other way round too: a star taken back during it leaves it on.
    func testUndoNeverTakesPresenterModeOut() async throws {
        model.record()
        engine.currentTime = 1
        model.keeper()
        let starred = model.livePast.count
        XCTAssertEqual(starred, 1)
        engine.currentTime = 2
        try await on([one])
        engine.currentTime = 3
        XCTAssertEqual(model.livePast.count, 1, "A mark's step stays")
        let on = scene.scene
        model.undo()
        XCTAssertEqual(scene.scene, on, "The star is gone, and presenter mode shows as before")
        XCTAssertEqual(scene.file.changes.last?.presenter, true)
        model.redo()
        XCTAssertEqual(scene.scene, on)
        try await off()
        engine.currentTime = 4
        let file = scene.file
        model.undo()
        XCTAssertEqual(scene.file, file)
        XCTAssertTrue(file.changes.contains { $0.presenter == true })
    }

    /// A layout picked before presenter mode has no step left once it was on, and one picked after it has.
    func testALayoutFromBeforeIsNotGoneBackTo() async throws {
        model.record()
        engine.currentTime = 1
        arrive(CGSize(width: 1600, height: 900), scene.screen)
        scene.set(.overlay)
        XCTAssertEqual(model.livePast.last?.name, "Layout")
        engine.currentTime = 2
        try await on([one])
        engine.currentTime = 3
        XCTAssertTrue(model.livePast.isEmpty)
        try await off()
        engine.currentTime = 4
        let file = scene.file
        model.undo()
        XCTAssertEqual(scene.file, file, "Nothing to undo")
    }
}
