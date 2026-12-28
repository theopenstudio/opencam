import AppKit
import CoreMedia
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render
import XCTest

/// The pointer beside a take, with made-up monitors, a made-up mouse and a made-up clock. The real mouse is never read or moved.
@MainActor
final class PointerTests: XCTestCase {
    private var dir: URL!, movie: URL!, recorder: PointerRecorder!
    private var t: Double? = 0, mouse = CGPoint.zero
    private var screens: [PointerRecorder.Monitor] = []
    private var heard: (@MainActor (PointerRecorder.Input) -> Void)?
    /// The first display, one to its left and lower, one above. macOS counts from the bottom left of the first.
    private let one: PointerRecorder.Monitor = (0, CGRect(x: 0, y: 0, width: 1920, height: 1080))
    private let left: PointerRecorder.Monitor = (1, CGRect(x: -1280, y: -200, width: 1280, height: 720))
    private let above: PointerRecorder.Monitor = (2, CGRect(x: 200, y: 1080, width: 1000, height: 500))

    override func setUp() async throws {
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("pointer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        movie = dir.appendingPathComponent("REC_1.mov")
        (t, mouse, screens, heard) = (0, CGPoint(x: 960, y: 540), [one], nil)
        recorder = made()
    }

    override func tearDown() async throws {
        recorder.finish(at: 0)
        try? FileManager.default.removeItem(at: dir)
    }

    private func made() -> PointerRecorder {
        let r = PointerRecorder()
        r.mouse = { [unowned self] in mouse }
        r.now = { [unowned self] in t.map { CMTime(seconds: $0, preferredTimescale: 600_000) } }
        r.listen = { [unowned self] take in
            heard = take
            return { self.heard = nil }
        }
        return r
    }

    private func begin() { recorder.begin(movie: movie, time: { nil }, screens: { [unowned self] in screens }) }

    private func at(_ time: Double?, _ x: Double, _ y: Double) {
        (t, mouse) = (time, CGPoint(x: x, y: y))
        recorder.tick()
    }

    private func done(_ end: Double) throws -> PointerTrack {
        recorder.finish(at: end)
        XCTAssertFalse(FileManager.default.fileExists(atPath: PointerTrack.log(for: movie).path), "The log goes once the file is there")
        return try XCTUnwrap(PointerTrack.load(for: movie))
    }

    func testFractionsAreFromTheTopLeftOfEachMonitor() throws {
        screens = [one, left, above]
        begin()
        at(1, 480, 810)
        at(2, -1280, 520)
        at(3, -640, 160)
        at(4, 450, 1455)
        let track = try done(5)
        XCTAssertEqual(track.position(at: 1), .init(screen: 0, x: 0.25, y: 0.25))
        XCTAssertEqual(track.position(at: 2), .init(screen: 1, x: 0, y: 0))
        XCTAssertEqual(track.position(at: 3), .init(screen: 1, x: 0.5, y: 0.5))
        XCTAssertEqual(track.position(at: 4), .init(screen: 2, x: 0.25, y: 0.25))
        XCTAssertEqual(track.screens.map { [Double($0.n), $0.w, $0.h] }, [[0, 1920, 1080], [1, 1280, 720], [2, 1000, 500]])
    }

    func testBetweenSamplesItMovesOnlyWhereItWasMoving() throws {
        begin()
        at(1, 192, 540)
        at(1.02, 384, 540)
        at(3, 960, 540)
        let track = try done(4)
        XCTAssertEqual(try XCTUnwrap(track.position(at: 1.01)).x, 0.15, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(track.position(at: 2)).x, 0.2, "It stood still: no gliding")
        XCTAssertEqual(try XCTUnwrap(track.position(at: 3.9)).x, 0.5)
        XCTAssertNil(track.position(at: 4.5), "After the end")
    }

    func testOnlyAMoveIsWritten() throws {
        begin()
        XCTAssertTrue(recorder.isSampling)
        for i in 1...10 { at(Double(i), 960, 540) }
        at(11, 960.4, 540)
        at(12, 962, 540)
        let track = try done(13)
        XCTAssertEqual(track.moves.t, [0, 12])
        XCTAssertFalse(recorder.isSampling)
        XCTAssertNil(heard, "The mouse is not heard any more")
    }

    func testAPauseLeavesNothingAndTheTimeDoesNotJump() throws {
        begin()
        at(1, 100, 100)
        at(nil, 500, 500)
        heard?(.down(.left, count: 1))
        heard?(.scroll(dx: 0, dy: 5))
        at(nil, 900, 900)
        at(1.02, 200, 100)
        let track = try done(2)
        XCTAssertEqual(track.moves.t, [0, 1, 1.02])
        XCTAssertTrue(track.events.isEmpty)
        XCTAssertEqual(track.screens.map(\.to), [2])
    }

    func testNothingIsKeptOfAMonitorThatIsNotRecorded() throws {
        begin()
        at(1, 100, 100)
        at(2, -640, 160)
        heard?(.down(.left, count: 1))
        heard?(.up(.left, count: 1))
        heard?(.scroll(dx: 0, dy: 5))
        at(3, -600, 100)
        at(4, 100, 100)
        let track = try done(5)
        XCTAssertEqual(track.moves.n, [0, 0, -1, 0])
        XCTAssertEqual(track.moves.x[2], 0)
        XCTAssertTrue(track.events.isEmpty)
        XCTAssertNil(track.position(at: 2.5))
        XCTAssertNotNil(track.position(at: 4))
    }

    func testAMonitorThatComesAndGoes() throws {
        begin()
        at(1, -640, 160)
        screens = [one, left]
        at(2, -640, 160)
        screens = [one]
        at(3, -640, 160)
        screens = []
        at(4, 100, 100)
        XCTAssertFalse(recorder.isSampling, "No monitor, no timer")
        screens = [(0, above.frame)]
        t = 6
        recorder.screensChanged()
        XCTAssertTrue(recorder.isSampling)
        at(7, 700, 1330)
        let track = try done(8)
        XCTAssertEqual(track.screens, [.init(n: 0, from: 0, to: 4, w: 1920, h: 1080), .init(n: 1, from: 2, to: 3, w: 1280, h: 720), .init(n: 0, from: 6, to: 8, w: 1000, h: 500)])
        XCTAssertNil(track.position(at: 1.5), "Not yet recorded")
        XCTAssertEqual(track.position(at: 2.5)?.screen, 1)
        XCTAssertNil(track.position(at: 5))
        XCTAssertEqual(track.position(at: 7), .init(screen: 0, x: 0.5, y: 0.5))
    }

    func testClicksDragsAndAnUpWithoutADown() throws {
        screens = [one, left]
        begin()
        at(0.5, 960, 540)
        heard?(.up(.left, count: 1))
        at(1, 960, 540)
        heard?(.down(.left, count: 2))
        t = 1.1
        heard?(.up(.left, count: 2))
        at(2, 192, 108)
        heard?(.down(.right, count: 1))
        heard?(.down(.left, count: 1))
        at(3, -640, 160)
        heard?(.up(.left, count: 1))
        at(4, 960, 540)
        heard?(.scroll(dx: 1, dy: 10))
        t = 4.1
        heard?(.scroll(dx: 2, dy: 5))
        t = 4.2
        heard?(.scroll(dx: 0, dy: 0))
        t = 4.8
        heard?(.scroll(dx: 0, dy: -3))
        let track = try done(9)
        let clicks = track.clicks
        XCTAssertEqual(clicks.map(\.button), [.left, .left], "Right never came up")
        XCTAssertEqual(clicks[0].count, 2)
        XCTAssertEqual([clicks[1].down.n, clicks[1].up.n], [0, 1], "A drag: down on one, up on the other")
        XCTAssertEqual([clicks[1].down.x, clicks[1].down.y, clicks[1].up.x, clicks[1].up.y], [0.1, 0.9, 0.5, 0.5])
        XCTAssertEqual(track.clicks(in: 1.5...2.5).map(\.down.t), [2])
        let scrolls = track.events.filter { $0.k == .scroll }
        XCTAssertEqual(scrolls.map(\.t), [4, 4.8])
        XCTAssertEqual(scrolls.map(\.dy), [15, -3])
        XCTAssertEqual(scrolls[0].dx, 3)
    }

    func testNoMonitorNoFile() {
        screens = []
        begin()
        at(1, 100, 100)
        XCTAssertFalse(recorder.isSampling)
        XCTAssertNil(heard)
        recorder.finish(at: 2)
        XCTAssertTrue(PointerTrack.files(for: movie).isEmpty)
    }

    func testWhatIsThereIsNeverWrittenOver() throws {
        let url = PointerTrack.url(for: movie)
        try Data("mine".utf8).write(to: url)
        begin()
        at(1, 100, 100)
        recorder.finish(at: 2)
        XCTAssertEqual(try Data(contentsOf: url), Data("mine".utf8))
        XCTAssertThrowsError(try PointerTrack().save(for: movie))
        XCTAssertNil(PointerTrack.load(for: movie), "Broken reads as none")
    }

    /// The app goes away: the log has it, and the next start makes the file, up to where the video ends.
    func testWhatWasWrittenSurvivesACrash() async throws {
        try Package.create(Package.url("Inbox", in: dir))
        movie = try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)
        try FileManager.default.removeItem(at: XCTUnwrap(TakeStore.url(for: movie)))
        begin()
        at(1, 480, 810)
        heard?(.down(.left, count: 1))
        heard?(.scroll(dx: 0, dy: 4))
        at(2.5, 960, 540)
        at(30, 100, 100)
        // Written at least every second. The app is gone now: nothing is finished.
        try await Task.sleep(for: .milliseconds(1100))
        at(31, 200, 100)
        let log = PointerTrack.log(for: movie)
        for _ in 0..<200 where (try? String(contentsOf: log, encoding: .utf8).contains("m 31.0")) != true { try await Task.sleep(for: .milliseconds(10)) }
        let half = try FileHandle(forWritingTo: log)
        try half.seekToEnd()
        try half.write(contentsOf: Data("m 2.9 0 0.1".utf8))
        try half.close()
        XCTAssertEqual(PointerTrack.load(for: movie)?.clicks.count, 0)
        XCTAssertEqual(PointerTrack.load(for: movie)?.events.map(\.k), [.down, .scroll])
        var facts = LiveFacts(movie: "", startedAt: Date(), camera: "Camera", mic: "Mic", codec: "hevc", fps: 30)
        facts.pid = nil
        _ = try LiveNote(facts, movie: movie, in: dir)
        let found = await CutShort.find(in: dir)
        XCTAssertEqual(found.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.path))
        let track = try XCTUnwrap(PointerTrack.load(for: movie))
        let length = try XCTUnwrap(found.first).take.duration
        XCTAssertEqual(track.moves.t, [0, 1, 2.5])
        XCTAssertEqual(track.screens, [.init(n: 0, from: 0, to: length, w: 1920, h: 1080)])
        XCTAssertTrue(FileManager.default.fileExists(atPath: PointerTrack.url(for: movie).path))
        recorder = made()
    }

    /// An hour of a pointer that never rests: the most there can be.
    func testAnHourOfMovingIsSmallAndComesBack() throws {
        begin()
        let count = 60 * 60 * 60
        for i in 0..<count {
            let k = Double(i)
            at(k / 60, 960 + 900 * sin(k / 37), 540 + 500 * cos(k / 53))
        }
        heard?(.down(.left, count: 1))
        heard?(.up(.left, count: 1))
        let began = Date()
        recorder.finish(at: 3600)
        let took = Date().timeIntervalSince(began)
        let size = try XCTUnwrap(PointerTrack.url(for: movie).resourceValues(forKeys: [.fileSizeKey]).fileSize)
        print("Pointer file for an hour of movement: \(size) bytes, finished in \(took) s")
        XCTAssertLessThan(size, 8_000_000)
        let track = try XCTUnwrap(PointerTrack.load(for: movie))
        XCTAssertGreaterThan(track.moves.t.count, count - 100)
        XCTAssertEqual(track.clicks.count, 1)
        let again = try JSONDecoder().decode(PointerTrack.self, from: JSONEncoder().encode(track))
        XCTAssertEqual(again, track)
    }
}

/// The pointer in a whole take, made the way the app makes one.
@MainActor
final class PointerTakeTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var movie: URL!, mouse = CGPoint(x: 100, y: 100)
    private let desk = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private var present: PresentModel { model.present }
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("pointertake-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        movie = try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)
        engine.movies = [movie]
        engine.turnOn()
        present.there = { [unowned self] in [desk] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.mouse = { [unowned self] in mouse }
        present.share = { [unowned self] _ in model.scene.screen.onChange?(desk.frame.size, nil) }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
        model.pointer.mouse = { [unowned self] in mouse }
        model.pointer.now = { [unowned self] in engine.state == .paused ? nil : CMTime(seconds: engine.currentTime, preferredTimescale: 600) }
        model.pointer.listen = { _ in {} }
    }

    override func tearDown() async throws {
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
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    private func presenting() async throws {
        model.record()
        engine.currentTime = 1
        present.start(on: [desk])
        try await wait("presenting") { self.present.isOn }
        try await wait("sampling") { self.model.pointer.isSampling }
        engine.currentTime = 2
        mouse = CGPoint(x: 960, y: 540)
        model.pointer.tick()
    }

    private var exists: Bool { FileManager.default.fileExists(atPath: PointerTrack.url(for: movie).path) }

    func testATakeWithAMonitorHasItAndItGoesWhereTheTakeGoes() async throws {
        try await presenting()
        model.stop()
        try await wait("saved") { !self.model.isTaking && self.exists }
        let track = try XCTUnwrap(PointerTrack.load(for: movie))
        XCTAssertEqual(track.position(at: 2), .init(screen: 0, x: 0.5, y: 0.5))
        XCTAssertEqual(track.screens.map(\.n), [0])
        XCTAssertFalse(track.moves.n.contains(-1), "The monitor going away at Stop is not the pointer leaving")
        XCTAssertFalse(model.pointer.isSampling)
        XCTAssertEqual(try TakeStore.read(movie).media?.contains { $0.file.contains("pointer") } ?? false, false, "Older versions can't read a role they don't know")

        let item = await TakeLibrary.item(movie)
        let camera = try XCTUnwrap(movie.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let beside = try XCTUnwrap(PointerTrack.url(for: movie).resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let wav = (try? movie.deletingPathExtension().appendingPathExtension("WAV").resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        XCTAssertEqual(item.bytes, Int64(camera + wav + beside))

        let media = try await EditMedia.open(movie: movie, wav: nil)
        let out = try media.raw(Timeline(), name: "REC_1", title: "Test", words: nil).write(in: dir.appendingPathComponent("raw"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("Pointer/\(PointerTrack.url(for: movie).lastPathComponent)").path))
        XCTAssertTrue(try String(contentsOf: out.appendingPathComponent("README.txt"), encoding: .utf8).contains("Pointer/"))

        try model.library.addProject("Course", open: false)
        let moved = try model.library.move([item], to: "Course")
        let there = model.library.now(movie)
        XCTAssertNotNil(PointerTrack.load(for: there))
        XCTAssertNil(PointerTrack.load(for: movie))
        try model.library.undo(moved)
        XCTAssertTrue(exists)

        var trashed: [TakeLibrary.Moved] = []
        try TakeLibrary.trash(movie, &trashed, cache: dir)
        XCTAssertFalse(exists)
        try TakeLibrary.putBack(trashed)
        XCTAssertNotNil(PointerTrack.load(for: movie))

        try Data("{broken".utf8).write(to: PointerTrack.url(for: movie))
        let still = await TakeLibrary.item(movie)
        XCTAssertGreaterThan(still.length, 0)
        _ = try await EditMedia.open(movie: movie, wav: nil)
        XCTAssertNil(PointerTrack.load(for: movie))
    }

    func testAThrownAwayTakeTakesItAlong() async throws {
        try await presenting()
        model.cancelTake()
        try await wait("thrown") { !self.model.isTaking && !FileManager.default.fileExists(atPath: self.movie.path) }
        XCTAssertFalse(exists)
        XCTAssertFalse(FileManager.default.fileExists(atPath: PointerTrack.log(for: movie).path))
        model.putBack()
        XCTAssertTrue(exists, "Put back, it is there again")
    }

    func testACameraOnlyTakeHasNone() async throws {
        model.record()
        engine.currentTime = 2
        model.pointer.tick()
        XCTAssertFalse(model.pointer.isSampling)
        model.stop()
        try await wait("saved") { !self.model.isTaking }
        XCTAssertTrue(PointerTrack.files(for: movie).isEmpty)
    }
}
