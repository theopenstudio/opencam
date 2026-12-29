import AppKit
@testable import Document
@testable import Recorder
@testable import Render
import XCTest

/// A look that finds what it is told to, and counts.
private final class Pretend: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0, open = true
    var keys = [KeyTakes.key()]
    var fails = false
    var looks: Int { lock.withLock { count } }
    var held: Bool { get { lock.withLock { !open } } set { lock.withLock { open = !newValue } } }

    var look: KeyFinder.Look {
        { [self] _, progress in
            lock.withLock { count += 1 }
            progress(0.5)
            while held { try await Task.sleep(for: .milliseconds(20)) }
            if fails { throw CocoaError(.fileReadCorruptFile) }
            return keys
        }
    }
}

@MainActor
final class KeyFinderTests: XCTestCase {
    private var dir: URL!
    private var recording = false, on = true
    private var open: EditorModel?
    private let pretend = Pretend()

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("finder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func finder() -> KeyFinder {
        KeyFinder(look: pretend.look, isOn: { [unowned self] in on }, mayLook: { [unowned self] in !recording },
                  editor: { [unowned self] movie in open?.take.movie == movie ? open : nil }, place: { $0 })
    }
    private func kept(_ movie: URL) -> [FoundKey] { (try? Edit.load(for: movie))?.keys?.files[movie.lastPathComponent]?.found ?? [] }
    private func until(_ what: String, _ body: () -> Bool) async throws {
        for _ in 0..<600 where !body() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(body(), what)
    }

    func testLooksOnceWaitsForRecordingAndKeepsChoices() async throws {
        let movie = try await KeyTakes.quick(dir, 1, seconds: 1), finder = finder()
        recording = true
        async let one = finder.check(movie)
        async let two = finder.check(movie)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(pretend.looks, 0, "nothing is looked at while something is recorded")
        XCTAssertNotNil(finder.progress[movie.path])
        recording = false
        _ = await (one, two)
        XCTAssertEqual(pretend.looks, 1)
        XCTAssertNil(finder.progress[movie.path])
        XCTAssertEqual(kept(movie).count, 1, "saved with no editor open")
        await finder.check(movie)
        XCTAssertEqual(pretend.looks, 1)

        finder.choose(.show, [try XCTUnwrap(kept(movie).first).id], of: movie)
        pretend.keys = [KeyTakes.key()]
        await finder.check(movie, again: true)
        XCTAssertEqual(pretend.looks, 2)
        XCTAssertEqual(kept(movie).first?.choice, .show, "Check again keeps what was chosen")
    }

    func testOffAndFailure() async throws {
        let movie = try await KeyTakes.quick(dir, 2, seconds: 1), finder = finder()
        on = false
        await finder.check(movie)
        XCTAssertEqual(pretend.looks, 0)
        XCTAssertFalse(finder.needsLook(movie))
        on = true
        pretend.fails = true
        await finder.check(movie)
        XCTAssertTrue(finder.failed(movie))
        await finder.check(movie)
        XCTAssertEqual(pretend.looks, 1, "not tried again and again")
        XCTAssertTrue(kept(movie).isEmpty)
        pretend.fails = false
        await finder.check(movie, again: true)
        XCTAssertFalse(finder.failed(movie))
        XCTAssertEqual(kept(movie).count, 1)
    }

    func testThroughTheOpenEditorAndUndoDoesNotUncover() async throws {
        let movie = try await KeyTakes.quick(dir, 3), finder = finder()
        let e = EditorModel(await TakeLibrary.item(movie))
        e.keyFinder = finder
        XCTAssertTrue(e.player.isMuted)
        open = e
        defer { open = nil; e.close() }
        try await until("open") { e.ready }
        try await until("looked") { e.keys != nil && e.keysProgress == nil }
        XCTAssertEqual(pretend.looks, 1)
        XCTAssertEqual(e.media?.keys[movie.lastPathComponent]?.count, 1, "drawn over at once")
        XCTAssertEqual(kept(movie).count, 1)
        XCTAssertEqual(e.keyRows.count, 1)
        XCTAssertEqual(e.maskLines, 1)
        e.change("Masking") { $0.blurs = [Blur(.box, box: .init(x: 0, y: 0, width: 0.1, height: 0.1), from: 0, to: 2)] }
        XCTAssertEqual(e.maskLines, 2, "a mask and a key at once have a row each")
        XCTAssertEqual(e.undo(), "Masking")
        XCTAssertEqual(e.keys?.covered.count, 1, "undo doesn't uncover")
        let id = try XCTUnwrap(e.keyRows.first).id
        e.choose(.show, key: id)
        XCTAssertEqual(e.media?.keys.count, 0)
        XCTAssertEqual(kept(movie).first?.choice, .show)
        e.choose(.cover, key: id)
        e.sizeKey(id, 1.5)
        XCTAssertEqual(kept(movie).first?.grown, 1.5)
        XCTAssertEqual(e.media?.keys.count, 1)
    }

    /// An export waits for the look, then asks about what isn't sure, and keeps the answer.
    func testExportWaitsAndAsks() async throws {
        let movie = try await KeyTakes.quick(dir, 4, seconds: 1), model = AppModel(engine: PretendEngine())
        model.keyFinder = finder()
        pretend.keys = [KeyTakes.key(sure: false)]
        pretend.held = true
        var exported = 0
        model.askKeys([(movie, "A take")]) { exported += 1 }
        XCTAssertNotNil(model.keyWait)
        XCTAssertEqual(exported, 0)
        pretend.held = false
        try await until("asked") { model.leavingOut != nil }
        XCTAssertNil(model.keyWait)
        let ask = try XCTUnwrap(model.leavingOut)
        XCTAssertEqual(ask.title, "1 thing may be a password")
        XCTAssertEqual(ask.details, "00:00   Looks like a key. It is not covered.")
        XCTAssertEqual(ask.yes, "Leave It and Export")
        XCTAssertEqual(ask.more?.name, "Cover and Export")
        XCTAssertEqual(exported, 0)
        ask.more?.go()
        try await until("exported") { exported == 1 }
        XCTAssertEqual(kept(movie).first?.choice, .cover)
        model.leavingOut = nil
        model.askKeys([(movie, "A take")]) { exported += 1 }
        XCTAssertEqual(exported, 2, "asked once")
        XCTAssertNil(model.leavingOut)
    }

    func testQuickCardHasNoVideoBeforeTheLook() async throws {
        let movie = try await KeyTakes.quick(dir, 5, seconds: 2), finder = finder(), snippet = SnippetModel()
        snippet.keyFinder = finder
        finder.changed.append { [unowned snippet] in snippet.keysChanged($0) }
        pretend.held = true
        snippet.pose(.idle, card: .saved(.init(movie: movie, title: "A screen recording", length: 2)))
        var card: SnippetModel.Saved? { if case .saved(let s)? = snippet.card { s } else { nil } }
        snippet.prepare(movie)
        try await until("looking") { (card?.looking ?? 0) > 0 }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(card?.share)
        XCTAssertNil(card?.picture, "nor a picture")
        XCTAssertTrue(snippet.isMaking)
        XCTAssertNotNil(snippet.holds(movie))
        pretend.held = false
        try await until("the video") { card?.share != nil }
        XCTAssertNil(card?.looking)
        XCTAssertEqual(card?.covered, 1)
        XCTAssertEqual(pretend.looks, 1)

        // Uncovered afterwards: the video made before is not offered as it was.
        finder.choose(.show, [try XCTUnwrap(kept(movie).first).id], of: movie)
        XCTAssertNil(card?.share)
        XCTAssertEqual(card?.covered, 0)
        try await until("made again") { card?.share != nil && !snippet.isMaking }
    }
}
