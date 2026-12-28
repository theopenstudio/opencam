@testable import Assist
@testable import Document
@testable import Ideas
@testable import Jobs
@testable import Recorder
import XCTest

/// The whole run on a rough take, with made-up answers. No AI is asked, and nothing is listened to.
@MainActor final class RoughMakerTests: XCTestCase {
    private let fm = FileManager.default
    private var root = URL(fileURLWithPath: "/"), suite = "", defaults = UserDefaults.standard
    private var asked = Asked(), ends: [RoughMaker.End] = [], marks: [Bool] = []

    /// Everything that was sent, and what is answered.
    private final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(system: String, text: String)] = []
        var find = "", failOn: String?, slow: Set<String> = []
        var sent: [(system: String, text: String)] { lock.withLock { all } }
        var finds: Int { sent.filter { $0.text.hasPrefix("<rough_take>") }.count }
        func writes(_ title: String) -> Int { sent.filter { $0.text.contains("<about>\n\(title)") }.count }

        func answer(_ system: String, _ text: String) async throws -> Data {
            let (find, fail, slow) = lock.withLock { all.append((system, text)); return (self.find, failOn, self.slow) }
            if slow.contains(where: text.contains) { try await Task.sleep(for: .seconds(60)) }
            if let fail, text.contains(fail) { throw Trouble("The AI is out of breath.") }
            if text.hasPrefix("<rough_take>") { return Data(find.utf8) }
            let title = text.split(separator: "\n")[1]
            return Data(#"{"title":"Not used","parts":[{"heading":"","lines":["Script of \#(title).","[Say what it cost]"]}]}"#.utf8)
        }
    }

    private static let three = #"{"lens":"Educational","takes":[{"kind":"short","title":"Sound","hook":"Mute it.","seconds":30,"parts":[{"first":5,"last":6}]},{"kind":"long","title":"Story","hook":"I was wrong.","seconds":180,"parts":[{"first":3,"last":4},{"first":1,"last":1}]},{"kind":"short","title":"Window","hook":"Turn your desk.","seconds":40,"parts":[{"first":3,"last":3}]}]}"#

    override func setUp() async throws {
        root = fm.temporaryDirectory.appendingPathComponent("rough-" + UUID().uuidString)
        suite = "rough-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        try fm.createDirectory(at: root.appendingPathComponent("new"), withIntermediateDirectories: true)
        defaults.set(root.appendingPathComponent("new").path, forKey: ContentFolders.idea)
        (asked, ends, marks) = (Asked(), [], [])
        asked.find = Self.three
    }
    override func tearDown() async throws {
        try? fm.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }

    /// Eight sentences of ten words, a second each word.
    private static let words: [Word] = (0..<80).map { i in
        Word(text: "w\(i)" + (i % 10 == 9 ? "." : ""), start: Double(i), end: Double(i) + 0.9)
    }
    private var take: TakeItem {
        TakeItem(name: "REC_1", movie: root.appendingPathComponent("REC_1.mov"), wav: nil, project: nil, title: "A secret title", date: Date(), length: 80, bytes: 1, width: 16, height: 9, marks: [], cuts: 0, stars: 0)
    }

    private func maker(_ words: [Word]? = RoughMakerTests.words, library: @escaping () -> ContentLibrary = { ContentLibrary(folder: nil) }, listen: ((TakeItem) async throws -> Void)? = nil, run: (@MainActor () throws -> ClaudeCode.Run)? = nil) -> RoughMaker {
        let asked = asked, defaults = defaults, root = root
        let writer = ScriptMaker.Source(run: run ?? { { s, t, _ in try await asked.answer(s, t) } }, fetch: { _ in "" }, reelLink: { _ in "" }, reelVideo: { _ in "" }, canPullLinks: { false },
                                        library: library, folder: { root }, defaults: defaults, today: Date.init,
                                        log: GenerationLog(folder: root.appendingPathComponent("log")), ratings: ScriptFeedback(file: root.appendingPathComponent("ratings.md")), reader: { "plan" }, trash: { _ in })
        let m = RoughMaker(source: .init(writer: writer, said: { _ in words }, listen: listen ?? { _ in }, store: { ContentFolders.ideas(defaults) }, mark: { [unowned self] in marks.append($1); return true }))
        m.ended = { [unowned self] in ends.append($1) }
        return m
    }

    private var saved: [Idea] { (try? ContentFolders.ideas(defaults)!.list().ideas) ?? [] }
    /// Nothing at all, hidden or not.
    private var files: [String] { (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent("new").path)) ?? [] }
    private func until(_ what: String = "", _ so: () -> Bool) async throws {
        for _ in 0..<500 where !so() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(so(), what)
    }

    func testAWholeRun() async throws {
        let m = maker(), id = try XCTUnwrap(m.start(take))
        XCTAssertNil(m.start(take), "One at a time on a take")
        await m.done(id)
        XCTAssertEqual(ends, [.made(long: true, shorts: 2)])
        XCTAssertEqual(marks, [true])
        XCTAssertTrue(m.runs.isEmpty)
        let cards = ToRecord.batches(saved, run: id).flatMap(\.cards)
        XCTAssertEqual(cards.map(\.title), ["Story", "Window", "Sound"])
        let story = try XCTUnwrap(cards.first?.plan)
        XCTAssertEqual(story.rough, "REC_1")
        XCTAssertEqual(story.lens, "Educational", "The guess is on the card")
        XCTAssertEqual(story.hook, "I was wrong.")
        XCTAssertEqual(story.moments.map { [$0.start.rounded(.down), $0.end.rounded()] }, [[20, 40], [0, 10]], "In the order of the script")
        XCTAssertTrue(cards[0].script.contains("Script of Story."))
        XCTAssertEqual(cards[0].thought, "", "The scratch pad is the person's")
        XCTAssertTrue(cards.allSatisfy { $0.plan!.moments.allSatisfy { $0.start >= 0 && $0.end <= 80 } })
    }

    func testOnlyWordsAreSent() async throws {
        let m = maker()
        await m.done(m.start(take)!)
        XCTAssertEqual(asked.sent.count, 4)
        for s in asked.sent.map({ $0.system + $0.text }) {
            for no in [root.path, "REC_1", ".mov", "A secret title", "/Users", NSUserName(), "file://"] { XCTAssertFalse(s.contains(no), no) }
        }
    }

    func testASecondRunWithAnotherLensAddsASet() async throws {
        let m = maker(), one = m.start(take)!
        await m.done(one)
        let before = Dictionary(uniqueKeysWithValues: try files.map { ($0, try Data(contentsOf: root.appendingPathComponent("new/\($0)"))) })
        let two = m.start(take, lens: "Business")!
        await m.done(two)
        XCTAssertEqual(ToRecord.batches(saved).count, 2)
        XCTAssertEqual(Set(ToRecord.batches(saved, run: two).flatMap(\.cards).compactMap(\.plan?.lens)), ["Business"])
        for (name, data) in before { XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("new/\(name)")), data, "What was there is as it was") }
        await m.done(m.start(take, lens: "Not there")!)
        XCTAssertEqual(ends.last, .failed("Not there isn't in your content library any more. Pick another."))
        XCTAssertEqual(ToRecord.batches(saved).count, 2)
    }

    /// The library is the one the app really gives it, so this also holds for Generate Script.
    func testItReadsTheStudioFolderWhenNoLibraryIsPicked() async throws {
        let studio = root.appendingPathComponent("studio")
        for (path, text) in ["script-types/Rant.md": "HOW TO RANT", "script-audiences/Founders.md": "WHO FOUNDERS ARE", "scripts.md": "MY PLAYBOOK"] {
            let file = studio.appendingPathComponent("_Playbook/" + path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        let live = ScriptMaker.Source.live(folder: { [root] in root }, defaults: defaults).library
        XCTAssertFalse(maker(library: live).lenses.contains("Rant"), "No studio folder yet")
        defaults.set(studio.path, forKey: Studio.key)
        let m = maker(library: live)
        XCTAssertTrue(Set(m.lenses).isSuperset(of: ["Business", "Rant", "Founders"]))
        await m.done(m.start(take, lens: "Rant")!)
        XCTAssertEqual(ends, [.made(long: true, shorts: 2)])
        let writes = asked.sent.filter { !$0.text.hasPrefix("<rough_take>") }.map { $0.system + $0.text }
        XCTAssertEqual(writes.count, 3)
        for sent in writes { for part in ["HOW TO RANT", "MY PLAYBOOK"] { XCTAssertTrue(sent.contains(part), part) } }
        // A folder that was picked still wins.
        defaults.set(root.appendingPathComponent("mine").path, forKey: ContentLibrary.key)
        XCTAssertFalse(m.lenses.contains("Rant"))
    }

    func testTooShortAndNoIdeaMakeNothing() async throws {
        var m = maker(Array(Self.words.prefix(RoughFinder.fewest - 1)))
        await m.done(m.start(take)!)
        XCTAssertEqual(ends, [.nothing(RoughMaker.tooShort)])
        XCTAssertTrue(asked.sent.isEmpty, "No AI is asked")
        asked.find = #"{"lens":"Business","takes":[]}"#
        m = maker()
        await m.done(m.start(take)!)
        XCTAssertEqual(ends.last, .nothing(RoughMaker.noIdea))
        XCTAssertEqual(files, [])
    }

    func testAFailureLeavesNothing() async throws {
        asked.failOn = "<about>\nSound"
        let m = maker()
        await m.done(m.start(take)!)
        XCTAssertEqual(ends, [.failed("The AI is out of breath.")])
        XCTAssertEqual(files, [])
        XCTAssertEqual(marks, [true], "It is still a rough take")
    }

    func testCancelLeavesNothingAndTakesTheMarkOff() async throws {
        asked.slow = ["<about>\nSound"]
        let m = maker(), id = m.start(take)!
        try await until { m.runs.first?.step == .writing && asked.writes("Sound") == 1 }
        let work = Task { await m.done(id) }
        m.stop(id)
        await work.value
        try await until { m.runs.isEmpty }
        XCTAssertEqual(ends, [.stopped])
        XCTAssertEqual(files, [])
        XCTAssertEqual(marks, [true, false])
    }

    func testATakeStopsTheWritingAndItGoesOnAfter() async throws {
        asked.slow = ["<about>\nSound"]
        let m = maker(), id = m.start(take)!
        // Story and Window are written, Sound is on its way.
        try await until { asked.writes("Sound") == 1 && asked.writes("Story") == 1 && asked.writes("Window") == 1 }
        try await Task.sleep(for: .milliseconds(100))
        m.taking(true)
        try await until("It says so") { m.runs.first?.step == .waiting }
        XCTAssertEqual(ends, [])
        XCTAssertEqual(files, [])
        let sent = asked.sent.count
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(asked.sent.count, sent, "Nothing is asked during a take")
        asked.slow = []
        m.taking(false)
        await m.done(id)
        XCTAssertEqual(ends, [.made(long: true, shorts: 2)])
        XCTAssertEqual([asked.finds, asked.writes("Story"), asked.writes("Window"), asked.writes("Sound")], [1, 1, 1, 2], "Only what was not done is asked again")
        XCTAssertEqual(saved.count, 3)
    }

    func testStartedDuringATakeItWaitsAndCanBeStopped() async throws {
        let m = maker()
        m.taking(true)
        let id = m.start(take)!
        try await until { m.runs.first?.step == .waiting }
        XCTAssertTrue(asked.sent.isEmpty)
        m.stop(id)
        try await until { m.runs.isEmpty }
        XCTAssertEqual(ends, [.stopped])
    }

    func testItListensFirstWhenNobodyDid() async throws {
        var heard = false
        let m = maker(nil, listen: { _ in heard = true })
        await m.done(m.start(take)!)
        XCTAssertTrue(heard)
        XCTAssertEqual(ends, [.failed("This take has no sound to listen to.")])
    }

    /// Only a Claude key is there, and nobody picked it: it is never used.
    func testNeverTheKeyByItself() async throws {
        let defaults = defaults
        let m = maker(run: { try ScriptMaker.Source.routed(defaults, connected: [.claude], key: { "sk-test" }).run })
        await m.done(m.start(take)!)
        guard case let .failed(why)? = ends.first else { return XCTFail("\(ends)") }
        XCTAssertTrue(why.contains("Connect one in Settings"), why)
        XCTAssertEqual(files, [])
    }

    func testWordsThatWereCutAreLeftOut() {
        let words = Self.words, cuts: [Timeline.Cut] = [.init(start: 10, end: 20, why: "Detour"), .init(start: 30, end: 40, why: "Maybe", on: false), .init(start: 50, end: 60, why: Timeline.Cut.pause)]
        XCTAssertEqual(RoughMaker.Source.without(cuts, words).map(\.text), words.filter { !(10..<20).contains(Int($0.start)) }.map(\.text))
    }

    func testItSaysWhenThereIsNoLongOrNoShortOne() async throws {
        XCTAssertEqual(RoughMaker.words(long: true, shorts: 3), "4 takes to record.")
        XCTAssertEqual(RoughMaker.words(long: false, shorts: 2), "2 takes to record, all short.")
        XCTAssertEqual(RoughMaker.words(long: false, shorts: 1), "1 take to record, a short one.")
        asked.find = #"{"lens":"Business","takes":[{"kind":"long","title":"Story","hook":"H","seconds":120,"parts":[{"first":1,"last":8}]}]}"#
        let m = maker()
        await m.done(m.start(take)!)
        XCTAssertEqual(ends, [.made(long: true, shorts: 0)])
        XCTAssertEqual(RoughMaker.words(long: true, shorts: 0), "1 take to record: the whole story. Nothing short in it stands on its own.")
        XCTAssertEqual(saved.map(\.title), ["Story"])
    }

    func testLengthIsWhatIsSpoken() {
        XCTAssertEqual(RoughMaker.seconds("## Part 1\n\n" + String(repeating: "word ", count: 150) + "\n\n[Show the desk and all that is on it here]"), 60)
        XCTAssertEqual(RoughMaker.seconds("Hi."), 5)
    }

    // MARK: In Jobs

    func testJobsShowsTheStepAndHowMany() async throws {
        let dir = root.appendingPathComponent("jobs"), store = JobStore(root: root.appendingPathComponent("rec")), history = JobHistory(directory: dir)
        asked.slow = ["<rough_take>"]
        try await AIActivity.$root.withValue(dir) {
            let m = maker(), id = m.start(take)!
            try await until { m.runs.first?.step == .finding }
            let now = try XCTUnwrap(history.read(store).first { $0.id == id }?.job)
            XCTAssertEqual(now.process, "Rough take")
            XCTAssertTrue(JobRow.now(now).hasSuffix("Finding the story"), JobRow.now(now))
            XCTAssertEqual(now.activitySteps.filter { $0.kind == .said }.map(\.title), ["Listening", "Finding the story"])
            XCTAssertTrue(now.canStop)
            XCTAssertFalse(now.hasTakesToRecord)
            m.taking(true)
            try await until { m.runs.first?.step == .waiting }
            asked.slow = []
            m.taking(false)
            await m.done(id)
            let done = try XCTUnwrap(history.read(store).first { $0.id == id }?.job)
            XCTAssertEqual(done.state, .done)
            XCTAssertEqual(done.doing, "3 takes to record.")
            XCTAssertTrue(done.hasTakesToRecord)
            XCTAssertFalse(done.canStop)
            // Never what was said.
            let kept = try String(contentsOf: dir.appendingPathComponent(id).appendingPathComponent("run.json"), encoding: .utf8)
            for no in ["w12", "I was wrong", "Script of"] { XCTAssertFalse(kept.contains(no)) }
        }
        // Runs from before have none of the new fields, and can't be stopped here.
        let old = #"{"process":"Generate script","title":"x","tool":"Claude Code","location":"y","pid":1,"started":1,"state":"working"}"#
        let record = try JSONDecoder().decode(AIActivity.Record.self, from: Data(old.utf8))
        XCTAssertNil(record.steps)
        XCTAssertNil(record.toRecord)
    }

    func testTheMarkIsKeptBesideWhatWasThere() throws {
        let movie = root.appendingPathComponent("REC_1.mov")
        try Data("x".utf8).write(to: movie)
        try TakeProgress(postedAt: Date(timeIntervalSince1970: 5)).save(for: movie)
        let library = TakeLibrary(root: root)
        XCTAssertTrue(library.setRough(true, for: take))
        XCTAssertFalse(library.setRough(true, for: take), "It was one already")
        XCTAssertNotNil(try TakeProgress.load(for: movie).roughAt)
        XCTAssertEqual(try TakeProgress.load(for: movie).postedAt, Date(timeIntervalSince1970: 5))
        XCTAssertTrue(library.setRough(false, for: take))
        XCTAssertNil(try TakeProgress.load(for: movie).roughAt)
        XCTAssertEqual(try Data(contentsOf: movie), Data("x".utf8), "The recording is only read")
    }
}
