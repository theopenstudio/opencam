import AppKit
@testable import Assist
@testable import Document
@testable import Ideas
@testable import Recorder
@testable import Transcription
import XCTest

/// A new take into a project, from the line over it. No camera, and no AI is asked.
@MainActor final class TakeProjectTests: XCTestCase {
    private let fm = FileManager.default
    private var dir: URL!, ideas: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    /// How often an AI was asked.
    private var asked = 0

    override func setUp() async throws {
        _ = NSApplication.shared
        let d = UserDefaults.standard
        was = ["recordingsFolder", "project", AfterStop.key, "afterTake", "autoFootage", "askFirst", "allTakes", ContentFolders.idea, Transcriber.Ear.key].map { ($0, d.object(forKey: $0)) }
        for (key, _) in was { d.removeObject(forKey: key) }
        // Nothing is downloaded to listen.
        d.set(Transcriber.Ear.apple.rawValue, forKey: Transcriber.Ear.key)
        dir = fm.temporaryDirectory.appendingPathComponent("filed-\(UUID().uuidString)")
        ideas = fm.temporaryDirectory.appendingPathComponent("filed-ideas-\(UUID().uuidString)")
        try fm.createDirectory(at: ideas, withIntermediateDirectories: true)
        d.set(ideas.path, forKey: ContentFolders.idea)
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3), try await DrawnTakes.make(dir, 2, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        model.nextTakeTitle = "Take 19"
        asked = 0
    }

    override func tearDown() async throws {
        model.closeEditor()
        try? await Task.sleep(for: .milliseconds(100))
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? fm.removeItem(at: dir)
        try? fm.removeItem(at: ideas)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    /// Records one, stops it, and waits for the line over it. Returns its movie.
    private func take() async throws -> URL {
        let movie = engine.movies[0]
        model.record()
        model.stop()
        try await wait("closed") { !self.model.hasTake && self.model.state == .idle }
        try await wait("line") { self.model.savedTake != nil && (self.model.afterStop == .stay || self.model.edit?.media != nil) }
        return movie
    }

    private func place(_ movie: URL, in project: String) -> URL { Package.url(project, in: dir).appendingPathComponent("media/" + movie.lastPathComponent) }
    private func there(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }
    private func wav(_ movie: URL) -> URL { movie.deletingPathExtension().appendingPathExtension("WAV") }
    private func files(_ movie: URL) throws -> [String] { try TakeLibrary.files(of: movie).map(\.lastPathComponent).sorted() }
    private func rough(_ movie: URL) throws -> Bool { try TakeProgress.load(for: movie).roughAt != nil }
    private func made(_ project: String) -> Bool { there(Package.url(project, in: dir)) }

    /// The open editor is on `movie`, loaded, and the line is over it.
    private func isOpen(_ movie: URL, at time: Double? = nil, bar: Bool = true) async throws {
        try await wait("open again") { self.model.edit?.media != nil }
        XCTAssertEqual(model.edit?.take.movie.standardizedFileURL, movie.standardizedFileURL)
        if let time { XCTAssertEqual(model.edit?.head.time ?? -1, time, accuracy: 0.05) }
        XCTAssertEqual(model.savedTake?.movie.standardizedFileURL, bar ? movie.standardizedFileURL : nil)
    }

    func testIntoAProjectThatIsThere() async throws {
        try model.library.addProject("Course", open: false)
        let movie = try await take(), new = place(movie, in: "Course")
        model.edit?.seek(1)
        await model.fileTake(movie, in: "Course")
        XCTAssertNil(model.problem)
        XCTAssertTrue(there(new))
        XCTAssertTrue(there(wav(new)))
        XCTAssertEqual(try files(movie), [])
        XCTAssertEqual(model.library.current, "Course")
        XCTAssertEqual(model.edit?.take.project, "Course")
        XCTAssertEqual(model.trashed?.message, "Take 19 is in Course now.")
        XCTAssertFalse(try rough(new))
        try await isOpen(new, at: 1)
        // The one it is in, picked again.
        model.library.current = nil
        await model.fileTake(new, in: "Course")
        XCTAssertEqual(model.library.current, "Course")
        model.putBack()
        XCTAssertNil(model.trashed)
    }

    func testANewProjectAndMoveBack() async throws {
        try model.library.addProject("Before")
        let second = engine.movies[1], movie = try await take()
        // A second camera's recording is part of it.
        var part = try Edit.load(for: second)
        part.partOf = movie.deletingPathExtension().lastPathComponent
        try part.save(for: second)
        model.edit?.seek(2)
        let had = try files(movie)
        await model.startProject("Idea one", from: movie)
        XCTAssertNil(model.problem)
        let new = place(movie, in: "Idea one")
        XCTAssertTrue(there(new))
        XCTAssertTrue(there(place(second, in: "Idea one")), "Its parts go with it")
        XCTAssertEqual(try files(movie), [])
        XCTAssertTrue(try rough(new))
        XCTAssertEqual(model.library.current, "Idea one")
        try await isOpen(new, at: 2)
        model.putBack()
        XCTAssertNil(model.problem)
        XCTAssertNil(model.trashed)
        XCTAssertTrue(there(movie))
        XCTAssertTrue(there(second))
        XCTAssertEqual(try files(new), [])
        XCTAssertTrue(Set(try files(movie)).isSuperset(of: had))
        XCTAssertFalse(try rough(movie))
        XCTAssertEqual(model.library.current, "Before")
        XCTAssertFalse(made("Idea one"), "Only made for this, and nothing is in it")
        XCTAssertEqual(model.library.projects, ["Before"])
        try await isOpen(movie, at: 2)
    }

    func testAnEditAfterTheMoveIsSavedWhereTheTakeIs() async throws {
        let movie = try await take(), old = try XCTUnwrap(model.edit)
        await model.startProject("Idea", from: movie)
        let new = place(movie, in: "Idea")
        try await isOpen(new)
        XCTAssertFalse(old === model.edit)
        model.edit?.seek(1)
        model.edit?.split()
        XCTAssertEqual(try Edit.load(for: new).timeline?.splits.count, 1)
        XCTAssertNil(model.savedTake, "The first edit")
        // Nothing left of the old editor writes where the take was.
        old.keep(turns: ["x": []])
        old.split()
        XCTAssertEqual(try files(movie), [])
        model.putBack()
        XCTAssertEqual(try files(new), [], "What was made of it since goes back with it")
        XCTAssertEqual(try Edit.load(for: movie).timeline?.splits.count, 1)
        XCTAssertFalse(made("Idea"))
        try await isOpen(movie, bar: false)
    }

    func testAProjectWithSomethingInItStays() async throws {
        let movie = try await take()
        await model.startProject("Idea", from: movie)
        let assets = Package.url("Idea", in: dir).appendingPathComponent("assets")
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: assets.appendingPathComponent("logo.png"))
        model.putBack()
        XCTAssertTrue(there(movie))
        XCTAssertTrue(there(assets.appendingPathComponent("logo.png")))
        XCTAssertEqual(model.library.projects, ["Idea"])
    }

    private func stayed(_ movie: URL, _ says: String, projects: [String], _ line: UInt = #line) async throws {
        XCTAssertTrue(model.problem?.contains(says) == true, "\(model.problem ?? "no problem")", line: line)
        model.problem = nil
        XCTAssertTrue(there(movie), line: line)
        XCTAssertTrue(there(wav(movie)), line: line)
        XCTAssertNil(model.trashed, line: line)
        XCTAssertNil(model.library.current, line: line)
        XCTAssertEqual(model.library.projects, projects, line: line)
        try await isOpen(movie)
    }

    func testWhatCannotBeDoneLeavesEverything() async throws {
        try model.library.addProject("Course", open: false)
        let movie = try await take()
        await model.startProject("  ", from: movie)
        try await stayed(movie, "Type a name first.", projects: ["Course"])
        await model.startProject("Unsorted", from: movie)
        try await stayed(movie, "is taken", projects: ["Course"])
        await model.startProject("Course", from: movie)
        try await stayed(movie, "already a project", projects: ["Course"])

        // A file in the way.
        let clash = wav(place(movie, in: "Course"))
        try Data("other".utf8).write(to: clash)
        await model.fileTake(movie, in: "Course")
        try await stayed(movie, "already in that project", projects: ["Course"])
        XCTAssertEqual(try Data(contentsOf: clash), Data("other".utf8))

        // A file that won't move, once the project is made.
        try fm.setAttributes([.immutable: true], ofItemAtPath: wav(movie).path)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: wav(movie).path) }
        await model.startProject("Idea", from: movie)
        try await stayed(movie, "be moved", projects: ["Course"])
        XCTAssertFalse(made("Idea"))
        try fm.setAttributes([.immutable: false], ofItemAtPath: wav(movie).path)
        await model.startProject("Idea", from: movie)
        XCTAssertNil(model.problem, "The same name works again")
        XCTAssertTrue(there(place(movie, in: "Idea")))
    }

    func testStayInRecord() async throws {
        model.afterStop = .stay
        let movie = try await take()
        await model.startProject("Idea", from: movie)
        let new = place(movie, in: "Idea")
        XCTAssertNil(model.edit)
        XCTAssertEqual(model.room, .record)
        XCTAssertEqual(model.savedTake?.movie.standardizedFileURL, new.standardizedFileURL)
        XCTAssertTrue(try rough(new))
        await model.fileTake(new, in: nil)
        XCTAssertNil(model.library.current)
        XCTAssertTrue(there(movie))
        XCTAssertEqual(model.savedTake?.movie.standardizedFileURL, movie.standardizedFileURL)
    }

    func testTheNextTakeGoesThere() async throws {
        let movie = try await take()
        await model.startProject("Idea", from: movie)
        model.newRecording()
        engine.turnOn()
        model.record()
        XCTAssertEqual(engine.projectFolder?.standardizedFileURL.path, Package.url("Idea", in: dir).appendingPathComponent("media").standardizedFileURL.path)
        model.cancelTake()
        try await wait("closed") { !self.model.hasTake }
    }

    func testACardsRecordItGoesToTheRoughTakesProject() async throws {
        let movie = try await take()
        await model.startProject("Idea", from: movie)
        try await wait("listed") { self.model.library.takes.contains { $0.project == "Idea" } }
        model.newRecording()
        let store = try XCTUnwrap(model.content.store)
        func card(_ rough: String) throws -> Idea {
            try XCTUnwrap(store.add([.init(title: "A card", script: "Say it.", by: "OpenCam", plan: .init(rough: rough, set: "one", isLong: false, seconds: 10, lens: "Business", hook: nil, moments: []))]).first)
        }
        model.library.current = nil
        XCTAssertTrue(model.read(try card("REC_gone")))
        XCTAssertNil(model.library.current)
        XCTAssertTrue(model.read(try card(movie.deletingPathExtension().lastPathComponent)))
        XCTAssertEqual(model.library.current, "Idea")
    }

    // MARK: Rough take

    private static let words: [Word] = (0..<80).map { Word(text: "w\($0)" + ($0 % 10 == 9 ? "." : ""), start: Double($0), end: Double($0) + 0.9) }

    /// Asked for what to record, it says there is nothing, so nothing goes anywhere.
    private func pretendRough(said: @escaping (TakeItem) async throws -> [Word]?, listen: @escaping (TakeItem) async throws -> Void = { _ in }) throws {
        let defaults = UserDefaults.standard, dir: URL = ideas
        let writer = ScriptMaker.Source(run: { [unowned self] in { _, _, _ in await MainActor.run { self.asked += 1 }; return Data(#"{"lens":"Educational","takes":[]}"#.utf8) } },
                                        fetch: { _ in "" }, reelLink: { _ in "" }, reelVideo: { _ in "" }, canPullLinks: { false }, library: { ContentLibrary(folder: nil) },
                                        folder: { dir }, defaults: defaults, today: Date.init, log: GenerationLog(folder: dir.appendingPathComponent("log")),
                                        ratings: ScriptFeedback(file: dir.appendingPathComponent("ratings.md")), reader: { "plan" }, trash: { _ in })
        let library = model.library
        model.rough = RoughMaker(source: .init(writer: writer, said: { try await RoughMaker.Source.said($0, now: library.now, from: said) }, listen: listen,
                                               store: { ContentFolders.ideas(defaults) }, mark: { library.setRough($1, for: library.now($0)) }))
    }

    func testARoughTakeFromUnsortedMakesOneProject() async throws {
        try pretendRough(said: { _ in Self.words })
        let movie = try await take(), item = try XCTUnwrap(model.edit?.take)
        model.roughTake(item)
        model.roughTake(item)
        try await wait("asked") { self.asked == 1 }
        try await wait("done") { self.model.rough.runs.isEmpty }
        XCTAssertEqual(model.library.projects, ["Take 19"])
        XCTAssertEqual(model.library.current, "Take 19")
        let new = place(movie, in: "Take 19")
        XCTAssertTrue(there(new))
        XCTAssertTrue(try rough(new))
        XCTAssertEqual(model.trashed?.message, "Take 19 is in Take 19 now.")
        try await isOpen(new)
        // In a project already: none is made, also from where it was before.
        model.roughTake(item)
        try await wait("asked again") { self.asked == 2 }
        try await wait("done") { self.model.rough.runs.isEmpty }
        XCTAssertEqual(model.library.projects, ["Take 19"])
        XCTAssertNil(model.problem)
    }

    func testATakenNameGetsANumber() async throws {
        try pretendRough(said: { _ in Self.words })
        try model.library.addProject("Take 19", open: false)
        let movie = try await take()
        model.roughTake(try XCTUnwrap(model.edit?.take))
        try await wait("asked") { self.asked == 1 }
        XCTAssertTrue(there(place(movie, in: "Take 19 2")))
    }

    func testNoRunWhenItCannotMove() async throws {
        try pretendRough(said: { _ in Self.words })
        let movie = try await take()
        try fm.setAttributes([.immutable: true], ofItemAtPath: wav(movie).path)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: wav(movie).path) }
        model.roughTake(try XCTUnwrap(model.edit?.take))
        try await wait("said why") { self.model.problem != nil && self.model.filing.isEmpty }
        XCTAssertTrue(model.rough.runs.isEmpty)
        XCTAssertEqual(asked, 0)
        XCTAssertEqual(model.library.projects, [])
        XCTAssertTrue(there(movie))
        XCTAssertFalse(try rough(movie))
    }

    /// The take moves, and moves back, while it is listened to.
    func testARunGoesOnWhenItsTakeMoves() async throws {
        try model.library.addProject("Course", open: false)
        let movie = try await take()
        Transcript.folder = dir.appendingPathComponent("words")
        defer { Transcript.folder = Caches.folder }
        let library = model.library, gate = Gate()
        try pretendRough(said: { take in
            guard FileManager.default.fileExists(atPath: take.movie.path) else { throw Trouble("Gone") }
            return RoughMaker.Source.sounds(take).allSatisfy { Transcript.saved(for: $0) != nil } ? Self.words : nil
        }, listen: { take in
            try await RoughMaker.Source.listen(take, now: library.now) { wav, _ in
                await gate.stop()
                guard FileManager.default.fileExists(atPath: wav.path) else { throw Trouble("Gone") }
                return Self.words
            }
        })
        try await wait("open") { self.model.edit != nil }
        // In a project that is there, so none is made for it first.
        await model.fileTake(movie, in: "Course")
        model.roughTake(try XCTUnwrap(model.edit?.take))
        try await wait("listening") { gate.isWaiting }
        model.putBack()
        XCTAssertNil(model.problem)
        gate.go()
        try await wait("listening again") { gate.isWaiting || self.asked == 1 }
        gate.go()
        try await wait("done") { self.model.rough.runs.isEmpty }
        XCTAssertEqual(asked, 1)
        XCTAssertTrue(there(movie))
        XCTAssertTrue(try rough(movie), "Marked where it is now")
    }
}

/// Holds one caller until it is told to go.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { lock.withLock { waiting != nil } }
    func stop() async { await withCheckedContinuation { c in lock.withLock { waiting = c } } }
    func go() {
        let c = lock.withLock { let c = waiting; waiting = nil; return c }
        c?.resume()
    }
}
