import Combine
@testable import Ideas
@testable import Recorder
import SwiftUI
import XCTest

@MainActor final class ContentTests: XCTestCase {
    private let fm = FileManager.default
    private var root = URL(fileURLWithPath: "/"), defaults = UserDefaults.standard, suite = ""
    private let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("content-" + UUID().uuidString)
        for f in ["new", "doing", "out", "skills", "styles", "scripts"] { try fm.createDirectory(at: root.appendingPathComponent(f), withIntermediateDirectories: true) }
        suite = "content-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
    }
    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? fm.removeItem(at: root)
    }

    private func put(_ path: String, _ text: String) throws {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    private func pick(_ key: String, _ folder: String) { defaults.set(root.appendingPathComponent(folder).path, forKey: key) }
    private func pickIdeas() {
        pick(ContentFolders.key(.idea), "new")
        pick(ContentFolders.key(.inProgress), "doing")
        pick(ContentFolders.key(.published), "out")
    }
    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<200 { if done() { return }; try await Task.sleep(for: .milliseconds(50)) }
        XCTFail("never: \(what)")
    }

    // MARK: Home

    func testGreeting() {
        func at(_ h: String) -> String { Home.greeting(date("2026-12-15T\(h):00:00Z"), name: "Sam", calendar: utc) }
        XCTAssertEqual(["05", "11", "12", "17", "18", "04"].map(at), ["Good morning, Sam", "Good morning, Sam", "Good afternoon, Sam", "Good afternoon, Sam", "Good evening, Sam", "Good evening, Sam"])
        XCTAssertEqual(Home.greeting(date("2026-12-15T09:00:00Z"), name: "", calendar: utc), "Good morning")
        XCTAssertEqual(Home.firstName("Sam van der Berg"), "Sam")
        XCTAssertEqual(Home.firstName(" "), "")
    }

    func testLineSaysWhatNeedsYouFirst() {
        XCTAssertNil(Home.line(needsYou: 0, toReview: 0, uncutToday: 0, ideas: 0))
        XCTAssertEqual(Home.line(needsYou: 1, toReview: 2, uncutToday: 3, ideas: 4), "One job needs an answer from you.")
        XCTAssertEqual(Home.line(needsYou: 0, toReview: 2, uncutToday: 3, ideas: 4), "Two videos are ready for you to look at.")
        XCTAssertEqual(Home.line(needsYou: 0, toReview: 0, uncutToday: 1, ideas: 4), "One take from today is waiting to be cut.")
        XCTAssertEqual(Home.line(needsYou: 0, toReview: 0, uncutToday: 0, ideas: 12), "12 ideas are waiting.")
    }

    func testDays() {
        let now = date("2026-12-15T10:00:00Z")  // a Tuesday
        XCTAssertEqual(["2026-12-15T01:00:00Z", "2026-12-14T23:00:00Z", "2026-12-02T10:00:00Z", "2025-12-02T10:00:00Z"].map { Home.day(date($0), now: now, calendar: utc) }, ["today", "yesterday", "December 2", "December 2, 2025"])
        XCTAssertEqual(Home.since(date("2026-12-11T10:00:00Z"), now: now, calendar: utc), "since Friday")
        XCTAssertEqual(Home.since(date("2026-12-08T10:00:00Z"), now: now, calendar: utc), "since December 8")
        XCTAssertEqual([0.4, 65, 3725].map(Home.time), ["0:00", "1:05", "1:02:05"])
    }

    // MARK: Which rooms there are

    func testRoomsWithoutFoldersAreHidden() async throws {
        let c = ContentModel(defaults: defaults)
        await c.read()
        XCTAssertEqual(ContentRoom.allCases.filter(c.shows), [])
        c.keepHome()
        XCTAssertFalse(c.homeWasThere)
        XCTAssertEqual(c.stages(), [])

        pickIdeas()
        pick(ContentFolders.skills, "skills")
        pick(ContentFolders.styles, "styles")
        await c.read()
        // Ideas is there to write the first one. An empty skills folder has nothing to show.
        XCTAssertEqual(ContentRoom.allCases.filter(c.shows), [.ideas])
        try put("skills/cut/SKILL.md", "---\nname: cut\ndescription: Cuts.\n---\n")
        try put("styles/bold/STYLE.md", "# Bold\n\nBig words.\n")
        await c.read()
        // Picking the folders starts a read too. When that one is the newest, this one leaves the result to it.
        try await until("the skills and styles are there") { c.shows(.skills) && c.shows(.styles) }
        XCTAssertEqual(ContentRoom.allCases.filter(c.shows), [.ideas, .skills, .styles], "Nothing to show at Home yet")
        _ = await c.add(title: "Water")
        try await until("the idea is there") { c.shows(.home) }
        XCTAssertEqual(ContentRoom.allCases.filter(c.shows), ContentRoom.allCases)
        c.keepHome()
        XCTAssertTrue(ContentModel(defaults: defaults).homeWasThere)
        XCTAssertNil(c.count(.styles))
        XCTAssertEqual(c.count(.skills), 1)
    }

    func testAMissingFolderIsSaid() async throws {
        pick(ContentFolders.key(.idea), "new")
        pick(ContentFolders.key(.published), "unplugged")
        let c = ContentModel(defaults: defaults)
        await c.read()
        XCTAssertTrue(c.shows(.ideas))
        XCTAssertEqual(c.gone, [.published])
    }

    /// What Claude adds, and a folder picked in Settings, show up without doing anything.
    func testFollowsTheFolders() async throws {
        let c = ContentModel(defaults: defaults)
        c.follow()
        try await until("first read") { c.isRead }
        pickIdeas()
        try await until("the folders") { c.shows(.ideas) && c.stages().count == 3 }
        try await Task.sleep(for: .milliseconds(500))
        _ = try XCTUnwrap(c.store).add(title: "From Claude", by: "Claude")
        try await until("the new idea") { c.waiting.map(\.title) == ["From Claude"] }
        XCTAssertEqual(c.waiting.first?.tag, "From Claude")
    }

    // MARK: Writing

    private func idea(_ title: String = "One", thought: String = "a") throws -> (IdeaStore, Idea) {
        pickIdeas()
        let store = try XCTUnwrap(ContentFolders.ideas(defaults))
        return (store, try store.add(title: title, thought: thought))
    }

    func testOpeningWritesNothing() async throws {
        let file = "new/old.md", text = "---\ntitle: Old\n---\n\nA thought.  \n\n\n"
        try put(file, text)
        pickIdeas()
        let store = try XCTUnwrap(ContentFolders.ideas(defaults)), d = IdeaDraft(try XCTUnwrap(store.list().ideas.first), store: store)
        XCTAssertNil(d.change)
        let saved = await d.save()
        XCTAssertTrue(saved)
        d.thought += "\n"  // nothing to see
        XCTAssertNil(d.change)
        d.title = "  "
        XCTAssertNil(d.change)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8), text)
    }

    func testSavesOnlyWhatChanged() async throws {
        let (store, i) = try idea()
        let d = IdeaDraft(i, store: store)
        d.script = "Hello."
        XCTAssertEqual(d.change, .init(script: "Hello.", seen: i.version))
        let saved = await d.save()
        XCTAssertTrue(saved)
        XCTAssertEqual(try store.get(i.id).script, "Hello.")
        XCTAssertNil(d.change)
        // Quitting right after typing.
        d.thought = "b"
        d.saveNow()
        XCTAssertEqual(try store.get(i.id).thought, "b")
    }

    /// Typed into the room's own text field, in a window that is never on screen. Then the app quits before the save would come.
    func testTypedWordsAreSavedWhenTheAppQuits() async throws {
        _ = NSApplication.shared
        let (store, i) = try idea()
        let c = ContentModel(defaults: defaults)
        await c.read()
        let host = NSHostingView(rootView: IdeasView(content: c, library: TakeLibrary(root: root.appendingPathComponent("takes")), actions: .init()).frame(width: 1100, height: 700))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? v.subviews.flatMap(fields) }
        var field: NSTextField?
        for _ in 0..<80 where field == nil {
            try await Task.sleep(for: .milliseconds(25))
            field = fields(host).first { $0.isEditable && $0.stringValue == i.thought }
        }
        let thought = try XCTUnwrap(field, "The thought is there to write in")
        XCTAssertTrue(window.makeFirstResponder(thought))
        let editor = try XCTUnwrap(thought.currentEditor() as? NSTextView)
        editor.insertText(" Typed.", replacementRange: NSRange(location: (i.thought as NSString).length, length: 0))
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(try store.get(i.id).thought, i.thought, "Not saved yet")
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApp)
        XCTAssertEqual(try store.get(i.id).thought, i.thought + " Typed.")
    }

    func testOtherWordsAreNeverLost() async throws {
        let (store, i) = try idea()
        let d = IdeaDraft(i, store: store)
        // A new link isn't a conflict.
        d.follow(try store.update(i.id, .init(add: [.takes: ["REC_1"]])))
        d.thought = "mine"
        let theirs = try store.update(i.id, .init(thought: "theirs", seen: i.version))
        d.follow(theirs)
        XCTAssertEqual(d.thought, "mine")
        var saved = await d.save()
        XCTAssertFalse(saved)
        XCTAssertTrue(d.isConflict)
        XCTAssertEqual(try store.get(i.id).thought, "theirs")
        await d.settle(keepMine: true)
        XCTAssertEqual(try store.get(i.id).thought, "mine")

        _ = try store.update(i.id, .init(thought: "again", seen: try store.get(i.id).version))
        d.thought = "mine 2"
        saved = await d.save()
        XCTAssertFalse(saved)
        await d.settle(keepMine: false)
        XCTAssertEqual(d.thought, "again")
        XCTAssertFalse(d.isConflict)
        // Untouched words follow the file.
        d.follow(try store.update(i.id, .init(thought: "last", seen: d.idea.version)))
        XCTAssertEqual(d.thought, "last")
    }

    // MARK: Recording from one

    /// The disk goes away while something is typed: the words stay, and are saved when it is back.
    func testWordsOutliveTheirFolder() async throws {
        _ = NSApplication.shared
        let (store, i) = try idea(), other = try store.add(title: "Two", thought: "b")
        let c = ContentModel(defaults: defaults), fm = FileManager.default
        await c.read()
        c.open = i.id
        let host = NSHostingView(rootView: IdeasView(content: c, library: TakeLibrary(root: root.appendingPathComponent("takes")), actions: .init()).frame(width: 1100, height: 700))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        try await until("It opens") { c.draft?.idea.id == i.id }
        let draft = try XCTUnwrap(c.draft), folder = try XCTUnwrap(store.folders[.idea]), away = root.appendingPathComponent("unplugged")
        try fm.moveItem(at: folder, to: away)
        draft.thought = "Typed."
        await c.read()
        XCTAssertEqual(c.gone, [.idea])
        XCTAssertTrue(c.ideas.isEmpty)
        try await until("It says why") { draft.problem != nil }
        XCTAssertTrue(c.draft === draft && c.shows(.ideas))
        XCTAssertEqual(draft.thought, "Typed.")
        // Leaving the room keeps them too.
        window.contentView = NSView()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(c.draft === draft)
        window.contentView = NSHostingView(rootView: IdeasView(content: c, library: TakeLibrary(root: root.appendingPathComponent("takes")), actions: .init()).frame(width: 1100, height: 700))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(c.draft === draft)
        XCTAssertEqual(draft.thought, "Typed.")
        // Another idea doesn't open over them.
        let saved = await draft.save()
        XCTAssertFalse(saved)

        try fm.moveItem(at: away, to: folder)
        await c.read()
        try await until("It is saved when the folder is back") { draft.change == nil && draft.problem == nil }
        XCTAssertEqual(try store.get(i.id).thought, "Typed.")
        c.open = other.id
        try await until("And the other one opens") { c.draft?.idea.id == other.id }
        XCTAssertFalse(window.isVisible)
    }

    /// An idea asked for while the open one can't be saved waits, and nothing is lost.
    func testAnotherIdeaWaitsForWordsThatCantBeSaved() async throws {
        _ = NSApplication.shared
        let (store, i) = try idea(), other = try store.add(title: "Two", thought: "b"), c = ContentModel(defaults: defaults)
        await c.read()
        c.open = i.id
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: IdeasView(content: c, library: TakeLibrary(root: root.appendingPathComponent("takes")), actions: .init()).frame(width: 1100, height: 700))
        defer { window.close() }
        try await until("It opens") { c.draft?.idea.id == i.id }
        let draft = try XCTUnwrap(c.draft)
        _ = try store.update(i.id, .init(thought: "theirs", seen: i.version))
        draft.thought = "mine"
        c.open = other.id
        try await until("It asks, and stays") { draft.isConflict && c.open == i.id }
        XCTAssertTrue(c.draft === draft)
        XCTAssertEqual(draft.thought, "mine")
        // The page has to have seen that pick, as it has before a person can make the next one. Else, on a slow Mac,
        // it can see the pick go there and back between two updates, and never tell of it.
        window.contentView?.layoutSubtreeIfNeeded()
        draft.drop()
        XCTAssertNil(draft.change)
        c.open = other.id
        try await until("Then the other one opens") { c.draft?.idea.id == other.id }
    }

    /// What was typed goes along, the next idea opens, and it can be put back.
    func testDeletingTheOpenIdea() async throws {
        _ = NSApplication.shared
        let was = IdeaStore.toTrash, bin = root.appendingPathComponent("bin")
        defer { IdeaStore.toTrash = was }
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        IdeaStore.toTrash = { let to = bin.appendingPathComponent($0.lastPathComponent); try FileManager.default.moveItem(at: $0, to: to); return to }
        let (store, i) = try idea(), other = try store.add(title: "Two", thought: "b"), c = ContentModel(defaults: defaults)
        await c.read()
        c.open = i.id
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: IdeasView(content: c, library: TakeLibrary(root: root.appendingPathComponent("takes")), actions: .init()).frame(width: 1100, height: 700))
        defer { window.close() }
        try await until("It opens") { c.draft?.idea.id == i.id }
        // Words that can't be saved: it stays.
        let draft = try XCTUnwrap(c.draft)
        _ = try store.update(i.id, .init(thought: "theirs", seen: i.version))
        draft.thought = "mine"
        let no = await c.trash(i)
        XCTAssertNil(no)
        XCTAssertNotNil(c.problem)
        XCTAssertTrue(fm.fileExists(atPath: i.file.path))
        await draft.settle(keepMine: true)
        draft.thought = "Typed last."
        let gone = await c.trash(draft.idea), went = try XCTUnwrap(gone)
        XCTAssertNil(c.problem)
        XCTAssertFalse(fm.fileExists(atPath: i.file.path))
        XCTAssertTrue(try String(contentsOf: went.to, encoding: .utf8).contains("Typed last."))
        try await until("The other one opens") { c.draft?.idea.id == other.id }
        XCTAssertEqual(c.ideas.map(\.id), [other.id])
        try TakeLibrary.putBack([went])
        await c.read()
        XCTAssertEqual(Set(c.ideas.map(\.id)), [i.id, other.id])
        XCTAssertFalse(window.isVisible)
    }

    func testTakesAreLinked() async throws {
        let (store, i) = try idea("My title", thought: "Say this.")
        let c = ContentModel(defaults: defaults)
        let script = c.script(for: i)
        XCTAssertEqual(script.lines, ["Say this."])
        XCTAssertNil(script.url)
        c.recorded("REC_1", reading: script)
        // Edited while reading: saved as a file with the same name and a number.
        c.recorded("REC_2", reading: PrompterScript(text: "x", title: "My title 2", url: nil))
        try await until("both takes") { (try? store.get(i.id).linked[.takes]?.count) == 2 }
        // Another script: not this idea's, and nothing after it is either.
        c.recorded("REC_3", reading: PrompterScript(text: "x", title: "My title is another", url: nil))
        c.recorded("REC_4", reading: script)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(Set(try store.get(i.id).linked[.takes] ?? []), ["REC_1", "REC_2"])
    }

    func testAWrittenScriptGoesIntoTheIdea() async throws {
        let (store, i) = try idea("My title", thought: "Why.")
        let c = ContentModel(defaults: defaults)
        let about = c.about(i)
        XCTAssertEqual(about, "My title\n\nWhy.")
        let text = "# A hook\n\n## First\n\nHello.\n\n## Then\n\nBye."
        try put("scripts/A hook.md", text + "\n")
        let file = root.appendingPathComponent("scripts/A hook.md")
        c.wrote(file, about: "Something else")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(try store.get(i.id).hasScript)
        c.wrote(file, about: about + "\n\nMake it short.")
        try await until("the script") { (try? store.get(i.id).hasScript) == true }
        XCTAssertEqual(try store.get(i.id).script, text)
        XCTAssertEqual(try store.get(i.id).thought, "Why.")
        c.recorded("REC_1", reading: PrompterScript(text: "x", title: "A hook", url: file))
        try await until("the take") { (try? store.get(i.id).linked[.takes]) == ["REC_1"] }
    }

    /// An idea's script has no file of its own. Editing it in the script panel starts with its words.
    func testEditingAnIdeasScript() {
        let d = ScriptDraft(file: nil, text: "Hello.")
        XCTAssertEqual(d.text, "Hello.")
        XCTAssertFalse(d.changed)
        d.text = "Hi."
        XCTAssertTrue(d.changed)
        XCTAssertFalse(ScriptDraft(file: nil).changed)
    }

    func testOnlyWebLinksOpen() {
        XCTAssertEqual(["https://www.example.com/a", "http://example.com"].compactMap(WebLink.url).map(WebLink.label), ["example.com", "example.com"])
        XCTAssertEqual(["file:///etc/hosts", "javascript:alert(1)", "x-apple.systempreferences:", "https://", "hello"].compactMap(WebLink.url), [])
    }

    func testFinding() async throws {
        pickIdeas()
        let store = try XCTUnwrap(ContentFolders.ideas(defaults))
        _ = try store.add(title: "Coffee at home", thought: "Beans first")
        _ = try store.add(title: "Tea")
        let all = try store.list().ideas
        XCTAssertEqual(IdeasView.found(all, .idea, "beans COFFEE").map(\.title), ["Coffee at home"])
        XCTAssertEqual(IdeasView.found(all, .published, "").count, 0)
        XCTAssertEqual(IdeasView.found(all, .idea, "").count, 2)
    }
}
