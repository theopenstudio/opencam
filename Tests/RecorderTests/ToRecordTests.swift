@testable import Ideas
import XCTest

/// Takes to record are ideas with a few fields more, and a script never loses the one before.
final class ToRecordTests: XCTestCase {
    private let fm = FileManager.default
    private var root = URL(fileURLWithPath: "/")
    private var store: IdeaStore { IdeaStore(folders: [.idea: root.appendingPathComponent("new"), .inProgress: root.appendingPathComponent("doing")]) }
    private let long = Idea.Plan(rough: "2026-01-02_10-00-00", set: "run-1", isLong: true, seconds: 180, lens: "Business", hook: "Nobody \"weighs\" water: why?", moments: [.init(start: 12, end: 40.5), .init(start: 3, end: 9.25)])

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("to-record-" + UUID().uuidString)
        for f in ["new", "doing"] { try fm.createDirectory(at: root.appendingPathComponent(f), withIntermediateDirectories: true) }
    }
    override func tearDown() { try? fm.removeItem(at: root) }

    private func put(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: root.appendingPathComponent("new/" + name)) }
    private func bytes(_ name: String) throws -> String { String(decoding: try Data(contentsOf: root.appendingPathComponent("new/" + name)), as: UTF8.self) }
    private func names() throws -> [String] { try fm.contentsOfDirectory(atPath: root.appendingPathComponent("new").path).sorted() }

    func testAPlanIsKeptAndReadBack() throws {
        let made = try store.add([.init(title: "Weigh your water", thought: "Show the scale.", script: "Nobody weighs water.", linked: [.links: ["https://example.com/a"]], plan: long)])[0]
        XCTAssertEqual(made.plan?.moments, [.init(start: 12, end: 40.5), .init(start: 3, end: 9.2)], "In the order of the script, to a tenth of a second")
        var plan = try XCTUnwrap(store.get(made.id).plan)
        plan.moments = long.moments
        XCTAssertEqual(plan, long)
        XCTAssertEqual(made.thought, "Show the scale.")
        XCTAssertTrue(made.olderScripts.isEmpty)
        // The rest of the app still sees an idea, and changing it keeps the plan.
        let new = try store.update(made.id, .init(title: "Weigh it", add: [.takes: ["take-2"]], seen: made.version))
        XCTAssertEqual(new.plan, made.plan)
        XCTAssertEqual(new.linked[.takes], ["take-2"])
    }

    func testOlderFilesStayAsTheyAre() throws {
        let old = "---\ntype: idea\ntitle: \"Old\"\nmood: [\"calm\", 'odd']\nftc_schema: \"freethecam.idea/1\"\nftc_id: \"idea_1\"\n---\n\nThought.\n\n## Script\n\nOne.\n"
        try put("old.md", old)
        let idea = try store.get("idea_1")
        XCTAssertNil(idea.plan)
        XCTAssertEqual(idea.olderScripts, [])
        try store.update("idea_1", .init(add: [:]))
        XCTAssertEqual(try bytes("old.md"), old, "Nothing to change, nothing changed")
        try store.update("idea_1", .init(title: "New", seen: idea.version))
        XCTAssertEqual(try bytes("old.md"), old.replacingOccurrences(of: "\"Old\"", with: "\"New\""))
    }

    func testFieldsFromALaterAppAreKept() throws {
        try put("later.md", "---\ntitle: \"Later\"\nftc_schema: \"freethecam.idea/1\"\nftc_id: \"idea_2\"\nftc_rough_take: \"rough\"\nftc_length: \"long\"\nftc_moments:\n  - \"1.0-2.0\"\n  - \"nonsense\"\n  - \"9-3\"\nftc_weather: \"rain\"\nftc_parts:\n  one: 1\n---\n\n## Script\n\nOne.\n")
        let idea = try store.get("idea_2")
        XCTAssertEqual(idea.plan, .init(rough: "rough", isLong: true, moments: [.init(start: 1, end: 2)]), "What can't be a moment isn't one")
        let new = try store.update("idea_2", .init(script: "Two.", seen: idea.version))
        XCTAssertEqual(new.script, "Two.")
        let text = try bytes("later.md")
        for kept in ["ftc_weather: \"rain\"", "ftc_parts:\n  one: 1", "  - \"nonsense\"", "  - \"9-3\""] { XCTAssertTrue(text.contains(kept), kept) }
    }

    // MARK: Versions

    func testAScriptNeverLosesTheOneBefore() throws {
        let one = "First line.\n\n## With a heading\n\nAnd \"quotes\", a tab\tand \\n."
        var idea = try store.add(title: "A", script: one)
        idea = try store.update(idea.id, .init(script: "Second.", seen: idea.version))
        XCTAssertEqual(idea.olderScripts.map(\.text), [one])
        XCTAssertLessThan(abs(try XCTUnwrap(idea.olderScripts.first).until.timeIntervalSinceNow), 60)
        // Back to the first: the second is kept too.
        idea = try store.update(idea.id, .init(script: idea.olderScripts[0].text, seen: idea.version))
        XCTAssertEqual(idea.script, one)
        XCTAssertEqual(idea.olderScripts.map(\.text), [one, "Second."])
        // Going to and fro keeps each once.
        idea = try store.update(idea.id, .init(script: "Second.", seen: idea.version))
        XCTAssertEqual(idea.olderScripts.map(\.text), [one, "Second."])
        // Taken out whole, also in another stage.
        idea = try store.update(idea.id, .init(script: "Third.", seen: idea.version))
        idea = try store.update(idea.id, .init(script: "", stage: .inProgress, seen: idea.version))
        XCTAssertEqual(idea.script, "")
        XCTAssertEqual(idea.olderScripts.map(\.text), [one, "Second.", "Third."])
    }

    func testVersionsThatCantBeReadStopTheChange() throws {
        try put("odd.md", "---\ntitle: \"Odd\"\nftc_id: \"idea_3\"\nftc_script_versions:\n  one: 1\n---\n\n## Script\n\nOne.\n")
        let before = try bytes("odd.md"), idea = try store.get("idea_3")
        XCTAssertThrowsError(try store.update("idea_3", .init(script: "Two.", seen: idea.version)))
        XCTAssertEqual(try bytes("odd.md"), before)
    }

    // MARK: All or none

    func testASetIsWrittenWholeOrNotAtAll() throws {
        try put("mine.md", "Mine.")
        struct Quit: Error {}
        let set = ["One", "One", "Three"].map { IdeaStore.New(title: $0, script: "Words.", plan: long) }
        var broken = store
        broken.beforePlacing = { if $0 == 2 { throw Quit() } }
        XCTAssertThrowsError(try broken.add(set))
        XCTAssertEqual(try names(), ["mine.md"], "Not one of them, and nothing hidden")
        XCTAssertThrowsError(try store.add(set + [.init(title: " ")]))
        XCTAssertEqual(try names(), ["mine.md"])

        XCTAssertEqual(try store.add(set).map(\.title), ["One", "One", "Three"])
        XCTAssertEqual(try names(), ["mine.md", "one-2.md", "one.md", "three.md"])
        XCTAssertEqual(try store.add([]).count, 0)
    }

    func testASetInFoldersIsWrittenWholeOrNotAtAll() throws {
        for n in ["a", "b"] {
            try fm.createDirectory(at: root.appendingPathComponent("new/" + n), withIntermediateDirectories: true)
            try put(n + "/index.md", "x")
        }
        struct Quit: Error {}
        var broken = store
        broken.beforePlacing = { if $0 == 1 { throw Quit() } }
        let set = ["One", "Two"].map { IdeaStore.New(title: $0, plan: long) }
        XCTAssertThrowsError(try broken.add(set))
        XCTAssertEqual(try names(), ["a", "b"])
        try store.add(set).forEach { XCTAssertNotNil($0.folder) }
        XCTAssertEqual(try names(), ["a", "b", "one", "two"])
    }
}
