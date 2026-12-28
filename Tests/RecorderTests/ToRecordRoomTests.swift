@testable import Document
@testable import Ideas
@testable import Recorder
import XCTest

/// The page of takes to record: what is on it and in what order, older scripts, the link back to the rough take, and hearing it.
@MainActor final class ToRecordRoomTests: XCTestCase {
    private let fm = FileManager.default
    private var root = URL(fileURLWithPath: "/"), suite = ""
    private var defaults = UserDefaults.standard

    override func setUp() async throws {
        root = fm.temporaryDirectory.appendingPathComponent("record-room-" + UUID().uuidString)
        suite = "record-room-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        try fm.createDirectory(at: root.appendingPathComponent("new"), withIntermediateDirectories: true)
        defaults.set(root.appendingPathComponent("new").path, forKey: ContentFolders.idea)
    }
    override func tearDown() async throws {
        try? fm.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }

    private var store: IdeaStore { ContentFolders.ideas(defaults)! }
    private func plan(_ rough: String, _ run: String?, long: Bool = false, at: Double = 0) -> Idea.Plan { .init(rough: rough, set: run, isLong: long, seconds: long ? 170 : 45, lens: "Business", hook: "Hook", moments: [.init(start: at, end: at + 5)]) }

    func testOrderAndWhichRun() throws {
        let now = Date()
        _ = try store.add(title: "Only an idea", now: now)
        _ = try store.add([.init(title: "Said last", plan: plan("REC_1", "one", at: 90)), .init(title: "Said first", plan: plan("REC_1", "one", at: 5)), .init(title: "The story", plan: plan("REC_1", "one", long: true, at: 40))], now: now - 500)
        _ = try store.add([.init(title: "Again", plan: plan("REC_1", "two"))], now: now)
        let all = try store.list().ideas
        XCTAssertEqual(ToRecord.batches(all).map { $0.cards.map(\.title) }, [["Again"], ["The story", "Said first", "Said last"]], "A second run is a set of its own")
        XCTAssertEqual(ToRecord.batches(all, run: "one").map { $0.cards.count }, [3])
        XCTAssertEqual(ToRecord.batches(all, search: "story").flatMap(\.cards).map(\.title), ["The story"])
        XCTAssertTrue(ToRecord.batches(all, run: "gone").isEmpty)
        XCTAssertEqual(ToRecord.length(plan("a", nil, long: true)), "Long, 3 min")
        XCTAssertEqual(ToRecord.length(plan("a", nil)), "Short, 45 s")
        XCTAssertEqual(ToRecord.length(.init(rough: "a")), "Short")
    }

    func testATakeSaysWhichRoughTakeItCameFrom() async throws {
        let card = try store.add([.init(title: "The story", script: "One.", plan: plan("REC_1", "one"))])[0]
        let c = ContentModel(defaults: defaults)
        await c.read()
        let script = c.script(for: card)
        XCTAssertEqual(c.recorded("REC_2", reading: script), "REC_1")
        for _ in 0..<100 where (try? store.get(card.id).linked[.takes]) == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(ToRecord.isRecorded(try store.get(card.id)))
        XCTAssertNil(c.recorded("REC_3", reading: nil), "Read from nothing: not this card's")

        // On disk beside the take, with what was there.
        let movie = root.appendingPathComponent("REC_2.mov")
        try TakeProgress(postedAt: Date(timeIntervalSince1970: 5)).save(for: movie)
        try TakeProgress.change(for: movie) { $0.roughTake = "REC_1" }
        XCTAssertEqual(try TakeProgress.load(for: movie), .init(postedAt: Date(timeIntervalSince1970: 5), roughTake: "REC_1"))
    }

    // MARK: Older versions

    func testWritingKeepsTheScriptOnceAndNotEveryPause() async throws {
        let idea = try store.add(title: "A", script: "The script as Claude wrote it."), d = IdeaDraft(idea, store: store)
        for more in [" And", " And then", " And then more."] {
            d.script = "The script as Claude wrote it." + more
            let saved = await d.save()
            XCTAssertTrue(saved)
        }
        XCTAssertEqual(d.idea.olderScripts.map(\.text), ["The script as Claude wrote it."])
        // Most of it goes in one step: what was there is kept, though it was a moment ago.
        d.script = "Something else altogether, and not one word of the old."
        await d.save()
        XCTAssertEqual(d.idea.olderScripts.map(\.text), ["The script as Claude wrote it.", "The script as Claude wrote it. And then more."])
        // Back to the first, with words that weren't saved yet: they are kept as well.
        d.script += " Half a thought"
        let back = await d.bringBack(d.idea.olderScripts[0])
        XCTAssertTrue(back)
        XCTAssertEqual(d.script, "The script as Claude wrote it.")
        XCTAssertEqual(try store.get(idea.id).script, "The script as Claude wrote it.")
        XCTAssertEqual(try store.get(idea.id).olderScripts.last?.text, "Something else altogether, and not one word of the old. Half a thought")
        // The app quits in the middle of a word.
        d.script = "New"
        d.saveNow()
        XCTAssertEqual(try store.get(idea.id).script, "New")
    }

    func testDeletingLetterByLetterKeepsAVersionOnTheWay() async throws {
        let text = String(repeating: "word ", count: 30) + "end", idea = try store.add(title: "A", script: text), d = IdeaDraft(idea, store: store)
        d.script = String(text.dropLast(10)); await d.save()
        for n in stride(from: 20, through: 140, by: 10) { d.script = String(text.dropLast(n)); await d.save() }
        XCTAssertGreaterThan(d.idea.olderScripts.count, 2)
        XCTAssertLessThan(d.idea.olderScripts.count, 6)
        XCTAssertEqual(IdeaDraft.lost("abcdef", "abXef"), 2)
        XCTAssertEqual(IdeaDraft.lost("abab", "ab"), 2)
        XCTAssertEqual(IdeaDraft.lost("", "ab"), 0)
    }

    // MARK: Hear the original

    func testAPartPlaysWhereItWasSaidAndStopsThere() async throws {
        let movie = try await DrawnTakes.make(root.appendingPathComponent("takes"), 3, title: "Rough", wide: true, seconds: 8), library = TakeLibrary(root: root.appendingPathComponent("takes"))
        library.reload()
        for _ in 0..<200 where library.takes.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let take = try XCTUnwrap(library.takes.first { $0.movie.lastPathComponent == movie.lastPathComponent })
        let hear = HearOriginal(), part = "Turn your desk to face a window. Film ten takes there.", script = "\(part)\n\n[Show the desk here]\n\nNobody says that."
        XCTAssertTrue(hear.player.player.isMuted, "Never a sound in a test")
        await hear.use(take, plan: .init(rough: take.name, moments: [.init(start: 0, end: 8)]), script: script)
        let place = try XCTUnwrap(hear.places[part])
        XCTAssertNil(hear.places["[Show the desk here]"])
        hear.toggle("[Show the desk here]")
        XCTAssertNil(hear.part, "Nothing to play")
        hear.toggle(part)
        XCTAssertEqual(hear.part, part)
        for _ in 0..<200 where hear.player.time < place.lowerBound + 0.1 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThanOrEqual(hear.player.time, place.lowerBound - 0.1)
        for _ in 0..<400 where hear.part != nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(hear.part, "It stops where that part ends")
        XCTAssertLessThan(hear.player.time, place.upperBound + 0.7)
        hear.toggle(part)
        hear.toggle(part)
        XCTAssertNil(hear.part, "The same part again stops it")
        await hear.use(nil, plan: .init(rough: "gone"), script: script)
        XCTAssertTrue(hear.places.isEmpty)
        hear.player.close()
    }
}
