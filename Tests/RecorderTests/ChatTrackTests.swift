import AppKit
@testable import Call
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render
import XCTest

/// The chat beside a take: a made-up camera, a made-up call whose page loads nothing, no window and no sound.
@MainActor
final class ChatTrackTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var movie: URL!, page: CallPage!
    private var was: [(String, Any?)] = []
    private let keys = ["recordingsFolder", "project", AfterStop.key, "afterTake", "autoFootage", "askFirst"]

    override func setUp() async throws {
        _ = NSApplication.shared
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("chattrack-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        movie = try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)
        engine.movies = [movie]
        engine.turnOn()
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.putBack()
        model.closeEditor()
        model.call.leave()
        page?.close()
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine, page) = (nil, nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    /// A call that has joined, with Sam let in. Nothing is asked of any server.
    private func call() throws {
        let folder = dir.appendingPathComponent("page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        page = try XCTUnwrap(CallPage(files: folder))
        model.call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        model.call.secret = { "hush" }
        model.call.ask = { _ in }
        model.call.limits.measure = { _ in nil }
        model.call.open(page)
        model.call.admit("guest-sam", visit: "")
        page.onMessage?(.ready(version: ToApp.version))
        page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: "guest-sam", name: "Sam", visit: "")])))
    }

    private func sam(_ text: String, only: Bool = false) { page.onMessage?(.chat(guest: "guest-sam", text: text, only: only)) }
    private var exists: Bool { FileManager.default.fileExists(atPath: ChatTrack.url(for: movie).path) }

    /// The package for an editor goes to other people.
    func testPrivateLinesStayOutOfThePackage() {
        var track = ChatTrack()
        track.lines = [.init(t: 1, at: Date(), from: "a", to: nil, name: "Sam", text: "hi", only: false), .init(t: 2, at: Date(), from: "a", to: nil, name: "Sam", text: "psst", only: true)]
        XCTAssertEqual(track.open?.lines.map(\.text), ["hi"])
        track.lines.removeFirst()
        XCTAssertNil(track.open)
    }

    func testRoundTrip() throws {
        var track = ChatTrack()
        let at = Date(timeIntervalSince1970: 1_796_000_000)
        track.lines = [.init(t: 1.25, at: at, from: "guest-sam", to: nil, name: "Sam", text: "Hi \"you\" / me\nagain", only: false),
                       .init(t: 2, at: at + 3, from: nil, to: "guest-sam", name: "Ariel", text: "Psst", only: true)]
        try track.save(for: movie)
        XCTAssertEqual(ChatTrack.load(for: movie), track)
        let text = try String(contentsOf: ChatTrack.url(for: movie), encoding: .utf8)
        XCTAssertTrue(text.contains("freethecam.chat/1") && text.contains("\"2026-11-30T00:53:20Z\""), text)
        XCTAssertFalse(FileManager.default.fileExists(atPath: SafeFile.journal(ChatTrack.url(for: movie)).path))
        try Data("{broken".utf8).write(to: ChatTrack.url(for: movie))
        XCTAssertNil(ChatTrack.load(for: movie))
    }

    func testBothSidesWithTheirTimesAlsoWhilePaused() async throws {
        try call()
        var roomKept: [String] = []
        let room = model.call.chat.onLine
        model.call.chat.onLine = { roomKept.append($0.text); room($0) }
        sam("Before the take")
        model.record()
        model.call.chat.onLine = { roomKept.append($0.text) }
        XCTAssertFalse(exists)
        engine.currentTime = 1.5
        sam("Ready?")
        try await wait("written while the take runs") { ChatTrack.load(for: self.movie)?.lines.count == 1 }
        engine.pause()
        engine.currentTime = 2
        XCTAssertTrue(model.call.say("  One\u{0007}moment  ", to: "guest-sam"))
        engine.resume()
        engine.currentTime = 2.5
        sam("Only you", only: true)
        // The camera's last frame came before the last line.
        engine.currentTime = 2.4
        model.stop()
        sam("While it closes")
        try await wait("saved") { !self.model.hasTake && self.engine.state == .idle }
        sam("After")
        let lines = try XCTUnwrap(ChatTrack.load(for: movie)).lines
        XCTAssertEqual(lines.map(\.text), ["Ready?", "One moment", "Only you"])
        XCTAssertEqual(lines.map(\.t), [1.5, 2, 2.4])
        XCTAssertEqual(lines.map(\.from), ["guest-sam", nil, "guest-sam"])
        XCTAssertEqual(lines.map(\.to), [nil, "guest-sam", nil])
        XCTAssertEqual(lines.map(\.only), [false, true, true])
        XCTAssertEqual(lines[0].name, "Sam")
        XCTAssertEqual(lines[0].at.timeIntervalSinceNow, 0, accuracy: 30)
        XCTAssertEqual(roomKept.count, 6, "The room's own copy has every line, as before")
        XCTAssertEqual(try TakeStore.read(movie).media?.contains { $0.file.contains("chat") } ?? false, false)
    }

    func testNothingWrittenNoFile() async throws {
        try call()
        sam("Before")
        model.record()
        engine.currentTime = 2
        model.stop()
        try await wait("saved") { !self.model.hasTake && self.engine.state == .idle }
        XCTAssertTrue(ChatTrack.files(for: movie).isEmpty)
    }

    func testItGoesWhereTheTakeGoes() async throws {
        try call()
        model.record()
        engine.currentTime = 1
        sam("Hello")
        model.stop()
        try await wait("saved") { !self.model.isTaking && self.exists }

        let item = await TakeLibrary.item(movie)
        let size = { (url: URL) in (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        XCTAssertEqual(item.bytes, Int64(size(movie) + size(movie.deletingPathExtension().appendingPathExtension("WAV")) + size(ChatTrack.url(for: movie))))

        let media = try await EditMedia.open(movie: movie, wav: nil)
        let out = try media.raw(Timeline(), name: "REC_1", title: "Test", words: nil).write(in: dir.appendingPathComponent("raw"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("Chat/\(ChatTrack.url(for: movie).lastPathComponent)").path))
        XCTAssertTrue(try String(contentsOf: out.appendingPathComponent("README.txt"), encoding: .utf8).contains("Chat/"))

        try model.library.addProject("Course", open: false)
        let moved = try model.library.move([item], to: "Course")
        XCTAssertEqual(ChatTrack.load(for: model.library.now(movie))?.lines.map(\.text), ["Hello"])
        XCTAssertFalse(exists)
        try model.library.undo(moved)
        XCTAssertTrue(exists)

        var trashed: [TakeLibrary.Moved] = []
        try TakeLibrary.trash(movie, &trashed, cache: dir)
        XCTAssertFalse(exists)
        try TakeLibrary.putBack(trashed)
        XCTAssertTrue(exists)
    }

    /// Noting what was recorded runs in the background, and can come after the take was thrown away.
    func testALateNoteLeavesNothingBehindForAThrownAwayTake() throws {
        let document = try XCTUnwrap(TakeStore.url(for: movie))
        try Edit(title: "Mine").save(for: movie)
        var trashed: [TakeLibrary.Moved] = []
        try TakeLibrary.trash(movie, &trashed, cache: dir)
        try TakeStore.register(movie)
        XCTAssertFalse(FileManager.default.fileExists(atPath: document.path))
        try TakeLibrary.putBack(trashed)
        XCTAssertEqual(try Edit.load(for: movie).title, "Mine")
        try TakeStore.register(movie)
        XCTAssertEqual(try TakeStore.read(movie).media?.first?.file, movie.lastPathComponent)
        XCTAssertEqual(try Edit.load(for: movie).title, "Mine")
    }

    func testCancelTakesItAlong() async throws {
        try call()
        model.record()
        sam("Never mind")
        model.cancelTake()
        try await wait("thrown") { !self.model.isTaking && !FileManager.default.fileExists(atPath: self.movie.path) }
        XCTAssertFalse(exists)
        model.putBack()
        XCTAssertEqual(ChatTrack.load(for: movie)?.lines.map(\.text), ["Never mind"])
    }

    func testWhatIsThereIsNeverWrittenOver() throws {
        try Data("mine".utf8).write(to: ChatTrack.url(for: movie))
        let log = ChatRecorder()
        log.begin(movie: movie) { 1 }
        log.add(ChatLine(from: nil, to: nil, name: "Ariel", text: "Hi", only: false))
        log.finish(at: 2)
        XCTAssertEqual(try Data(contentsOf: ChatTrack.url(for: movie)), Data("mine".utf8))
    }

    func testAFailedWriteLeavesTheTakeAlone() throws {
        let log = ChatRecorder(), gone = dir.appendingPathComponent("not-there/REC_9.mov")
        log.begin(movie: gone) { 1 }
        log.add(ChatLine(from: nil, to: nil, name: "Ariel", text: "Hi", only: false))
        log.finish(at: 2)
        XCTAssertNil(ChatTrack.load(for: gone))
    }

    func testACutShortTakeKeepsItsChatUpToTheEnd() async throws {
        try FileManager.default.removeItem(at: XCTUnwrap(TakeStore.url(for: movie)))
        let log = ChatRecorder()
        var t = 1.0
        log.begin(movie: movie) { t }
        log.add(ChatLine(from: nil, to: nil, name: "Ariel", text: "Early", only: false))
        t = 99
        log.add(ChatLine(from: "guest-sam", to: nil, name: "Sam", text: "Late", only: false))
        // The app is gone now: nothing is finished.
        try await wait("written") { ChatTrack.load(for: self.movie)?.lines.count == 2 }
        var facts = LiveFacts(movie: "", startedAt: Date(), camera: "Camera", mic: "Mic", codec: "hevc", fps: 30)
        facts.pid = nil
        _ = try LiveNote(facts, movie: movie, in: dir)
        let found = await CutShort.find(in: dir)
        let length = try XCTUnwrap(found.first).take.duration
        XCTAssertEqual(ChatTrack.load(for: movie)?.lines.map(\.t), [1, (length * 1000).rounded() / 1000])
    }
}
