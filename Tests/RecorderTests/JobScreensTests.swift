@testable import Agents
import AppKit
@testable import Document
@testable import Jobs
@testable import Recorder
import SwiftUI
import XCTest

/// The list and the page, without a window: what they say, what they start, and what they never do.
final class JobScreensTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("jobs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        suite = "jobs-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        defaults.removePersistentDomain(forName: suite)
    }

    private func job(_ sentence: String, _ state: Job.State = .done, group: String? = nil, ago: Double = 0, skill: String? = nil, take: String? = nil) -> JobStore.Found {
        var j = Job(sentence: sentence, skill: skill.map { .init(name: $0) }, inputs: take.map { [.init(kind: .take, path: "/x/\($0).mov", title: "A title")] } ?? [], group: group, now: Date(timeIntervalSince1970: 1_765_800_000 - ago))
        j.state = state
        return .init(job: j, folder: URL(fileURLWithPath: "/x/Inbox.ftc/jobs/\(j.id)"))
    }

    private let now = Date(timeIntervalSince1970: 1_765_800_000)
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func testWhatNeedsThePersonIsOnTop() {
        let all = [job("a", .working), job("b", .done, ago: 60), job("c", .needsYou, ago: 120), job("d", .waiting, ago: 180), job("e", .done, ago: 86_400), job("f", .stopped, ago: 86_400 * 20)]
        let s = JobRow.sections(all, .init(), now: now, calendar: utc)
        XCTAssertEqual(s.first?.title, nil)
        XCTAssertEqual(s[0].rows.map(\.face.job.sentence), ["c", "a", "d"])
        XCTAssertEqual(s[1].title, "Earlier today")
        XCTAssertEqual(s[2].title, "Yesterday")
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(JobRow.counts(all), "1 working, 1 in line, 1 waiting for you")
    }

    func testAGroupIsOneRow() {
        let all = [job("five", .waiting, group: "g"), job("five", .working, group: "g", ago: 1), job("five", .toReview, group: "g", ago: 2), job("other", .done, ago: 9)]
        let rows = JobRow.rows(all)
        XCTAssertEqual(rows.map(\.jobs.count), [3, 1])
        XCTAssertEqual(rows[0].face.job.state, .working)
        XCTAssertEqual(rows[0].now, "2 of 3: Working. 1 ready to review")
        XCTAssertEqual(rows[0].progress ?? 0, 1.0 / 3, accuracy: 0.001)
        XCTAssertNil(rows[1].progress)
    }

    func testSearchAndFilters() {
        let all = [job("Make a short about coffee", .done, skill: "short-form-cut", take: "REC_1"), job("Captions", .failed, ago: 5, take: "REC_2")]
        func n(_ f: JobRow.Filter) -> [String] { JobRow.sections(all, f, now: now, calendar: utc).flatMap(\.rows).map(\.face.job.sentence) }
        XCTAssertEqual(n(.init(text: "COFFEE short")), ["Make a short about coffee"])
        XCTAssertEqual(n(.init(text: "tea")), [])
        XCTAssertEqual(n(.init(show: .stopped)), ["Captions"])
        XCTAssertEqual(n(.init(skill: "short-form-cut")), ["Make a short about coffee"])
        XCTAssertEqual(n(.init(take: "REC_2.mov")), ["Captions"])
    }

    func testTimeAndMoney() {
        XCTAssertEqual(JobRow.time(40), "40 s")
        XCTAssertEqual(JobRow.time(380, exact: true), "6 min 20 s")
        XCTAssertEqual(JobRow.time(3900), "1 h 5 min")
        XCTAssertEqual(JobRow.money(0.003), "under $0.01")
        XCTAssertEqual(JobRow.money(0.43), "$0.43")
    }

    func testASummaryCantHaveLinks() {
        XCTAssertTrue(JobPageView.marked("See [this](https://example.com) **now**").runs.allSatisfy { $0.link == nil })
        XCTAssertFalse(JobPageView.opens(URL(fileURLWithPath: "/x/run.command")))
        XCTAssertFalse(JobPageView.opens(URL(fileURLWithPath: "/x/page.html")))
    }

    @MainActor
    func testItIsOffUntilThePersonTurnsItOn() async throws {
        let box = JobCenter(defaults: defaults, claude: { nil })
        box.use(dir, training: .init(root: dir.appendingPathComponent("Training")), notes: dir.appendingPathComponent("notes"))
        XCTAssertFalse(box.isOn)
        XCTAssertEqual(box.block, .off)
        XCTAssertThrowsError(try box.start("Make a short")) { XCTAssertTrue($0.localizedDescription.contains("Let Claude work in the background")) }
        box.turn(on: true)
        XCTAssertTrue(defaults.bool(forKey: "agentsCanWork"))
        XCTAssertEqual(box.block, .noClaude)
        XCTAssertThrowsError(try box.start("Make a short")) { XCTAssertTrue($0.localizedDescription.contains("Claude Code")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: Package.url("Inbox", in: dir).path), "nothing is made when nothing starts")
        box.quit()
    }

    @MainActor
    private func until(_ what: String, _ ok: () -> Bool) async throws {
        for _ in 0..<800 where !ok() { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(ok(), what)
    }

    @MainActor
    func testTheListAndThePageFollowTheFolders() async throws {
        let box = JobCenter(defaults: defaults, claude: { nil }), store = JobStore(root: dir)
        box.use(dir, training: .init(root: dir.appendingPathComponent("Training")), notes: dir.appendingPathComponent("notes"))
        var j = Job(sentence: "Cut it", inputs: [.init(kind: .take, path: dir.path + "/Inbox.ftc/media/REC_1.mov")], by: "Claude Code", outside: true)
        j.state = .working
        j.started = Date()
        let found = try store.make(j, in: Package.url("Inbox", in: dir))
        try JobLog.add(.init(.note, "First"), to: found.log)
        box.refresh()
        try await until("listed") { box.all.count == 1 }
        XCTAssertEqual(box.of(URL(fileURLWithPath: "/elsewhere/REC_1.mov")).map(\.id), [j.id], "also after the take was moved")
        XCTAssertEqual(box.active, 1)
        box.open(j.id, inPanel: true)
        XCTAssertTrue(box.inspecting)
        let page = try XCTUnwrap(box.page)
        box.open(j.id)
        XCTAssertFalse(box.inspecting)
        XCTAssertTrue(box.page === page, "Full job keeps the log already loaded")
        try await until("read") { page.steps.map(\.title) == ["First"] }
        try JobLog.add(.init(.tool, "A sound", dollars: 0.02, source: .reported), to: found.log)
        try Data("x".utf8).write(to: found.folder.appendingPathComponent("assets/a.txt"))
        try Data("Cut two repeats.\n\n## Could not do\n\nNo logo.\n".utf8).write(to: found.summary)
        box.refresh()
        try await until("grows") { page.steps.count == 2 && page.files.map(\.path) == ["assets/a.txt"] }
        XCTAssertEqual(page.costs.map(\.name), ["Claude", "A sound"])
        XCTAssertEqual(page.summary, "Cut two repeats.")
        XCTAssertEqual(page.couldNot, "No logo.")
        // Its folder went somewhere else: the page closes, nothing breaks.
        try FileManager.default.removeItem(at: found.folder)
        box.refresh()
        try await until("gone") { box.all.isEmpty && box.page == nil }
        box.quit()
    }

    /// From one sentence to a version, a change and the lesson, as Home's box and the page do it.
    @MainActor
    func testAJobThroughTheList() async throws {
        let fm = FileManager.default, fake = dir.appendingPathComponent("claude"), root = dir.appendingPathComponent("recordings"), project = Package.url("Course", in: root)
        try Data(JobEngineTests.script.utf8).write(to: fake)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        try Package.create(project)
        let movie = project.appendingPathComponent("media/REC_1.mov"), training = TrainingFolder(root: dir.appendingPathComponent("Training"))
        try Data("the recording".utf8).write(to: movie)
        let box = JobCenter(defaults: defaults, claude: { fake })
        box.turn(on: true)
        box.use(root, training: training, notes: dir.appendingPathComponent("notes"))
        defer { box.quit() }
        let starter: JobStarter = box
        XCTAssertNil(starter.block)
        let id = try starter.start("FINISH", takes: [movie], skill: .init(name: "short"))
        XCTAssertNotNil(box.found(id), "listed at once")
        try await until("made") { box.found(id)?.job.state == .toReview }
        XCTAssertEqual(box.found(id)?.project.lastPathComponent, "Course.ftc")
        XCTAssertNil(box.busy(movie))
        box.open(id)
        try await until("plays") { box.page?.video?.lastPathComponent == "a.mp4" && box.page?.version == 1 }
        box.change(id, "Less zooming")
        XCTAssertNil(box.problem)
        XCTAssertTrue(training.jobLessons("short").first?.hasSuffix("Less zooming") == true)
        try await until("again") { box.found(id)?.job.state == .toReview && box.page?.version == 2 }
        XCTAssertEqual(box.found(id)?.job.results.last?.note, "Less zooming")
        box.approve(id)
        try await until("done") { box.found(id)?.job.state == .done }
        XCTAssertEqual(try Data(contentsOf: movie), Data("the recording".utf8))
    }

    func testAMovedTakeIsFoundAgain() throws {
        let fm = FileManager.default, store = JobStore(root: dir), one = Package.url("One", in: dir), two = Package.url("Two", in: dir)
        for p in [one, two] { try Package.create(p) }
        let movie = two.appendingPathComponent("media/REC_1.mov"), out = two.appendingPathComponent("exports/REC_1_reel_v1")
        try fm.createDirectory(at: movie.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: movie)
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        let now = store.now(.init(kind: .take, id: "One/REC_1", path: one.path + "/media/REC_1.mov"))
        XCTAssertEqual(now.url.standardizedFileURL.path, movie.standardizedFileURL.path)
        XCTAssertEqual(now.id, "Two/REC_1")
        let found = try store.make(Job(sentence: "x"), in: one)
        XCTAssertEqual(store.place(of: .init(version: 1, path: "exports/REC_1_reel_v1"), in: found).standardizedFileURL.path, out.standardizedFileURL.path)
    }

    func testLessonsAreKeptForTheSkill() throws {
        let t = TrainingFolder(root: dir.appendingPathComponent("Training"))
        func noon(_ day: Int) -> Date { Calendar.current.date(from: DateComponents(year: 1970, month: 1, day: day, hour: 12))! }
        t.addJobLesson("Less zooming,\nplease", skill: "short-form-cut", day: noon(1))
        t.addJobLesson("Bigger words", skill: "short-form-cut", day: noon(3))
        XCTAssertEqual(t.jobLessons("short-form-cut"), ["1970-01-03: Bigger words", "1970-01-01: Less zooming, please"])
        XCTAssertEqual(t.jobLessons("other"), [])
        XCTAssertEqual(t.jobLessonsFile("../../x").deletingLastPathComponent().lastPathComponent, "jobs")
        // What the person wrote in it stays.
        var text = try String(contentsOf: t.jobLessonsFile("short-form-cut"), encoding: .utf8)
        text = text.replacingOccurrences(of: "- 1970-01-03: Bigger words\n", with: "My own line.\n")
        try Data(text.utf8).write(to: t.jobLessonsFile("short-form-cut"))
        t.addJobLesson("Third", skill: "short-form-cut")
        XCTAssertTrue(try String(contentsOf: t.jobLessonsFile("short-form-cut"), encoding: .utf8).contains("My own line."))
        XCTAssertEqual(t.jobLessons("short-form-cut").count, 2)
    }

    /// Pictures of the two screens, with made-up takes, when RECORDER_SHOTS names a folder.
    @MainActor
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel.shared, jobs = model.jobs
        var movies: [URL] = []
        for (n, t) in ["The wrong first camera", "Desk by the window", "Ten takes a day"].enumerated() { movies.append(try await DrawnTakes.make(dir, n + 1, title: t, wide: n == 1, seconds: 6)) }
        defer { UserDefaults.standard.removeObject(forKey: "recordingsFolder"); model.room = .record; jobs.close(); Look.shared.pick(.dusk) }
        model.library.use(dir)
        jobs.use(dir, training: .init(root: dir.appendingPathComponent("Training")), notes: dir.appendingPathComponent("notes"))
        for _ in 0..<100 where model.library.pictures.count < 3 { try await Task.sleep(for: .milliseconds(50)) }
        let was = model.footageRoom
        model.footageRoom = LibraryModel(find: { [film = movies[1].path] in FakeFootage.made(["a": film, "b": film], film: film) }, old: { [] })
        model.footageRoom.reload()
        await model.footageRoom.settle()
        model.joinContent()
        defer { model.footageRoom = was; model.contentFeeds = [] }
        let store = JobStore(root: dir), project = Package.url("Inbox", in: dir), skill = Job.Skill(name: "short-form-cut")
        func make(_ text: String, _ movie: Int?, ago: Double, group: String? = nil, _ set: (inout Job) -> Void) throws -> JobStore.Found {
            var j = Job(sentence: text, skill: skill, inputs: movie.map { [.init(kind: .take, path: movies[$0].path, title: nil)] } ?? [], group: group, now: Date().addingTimeInterval(-ago))
            j.next = nil
            // Nothing is there to run it, and nobody may call it left behind.
            j.owner = .me
            set(&j)
            j.outside = j.state == .working || j.state == .needsYou
            return try store.make(j, in: project)
        }
        let ask = try make("Make a short about buying a camera", 0, ago: 300) { j in
            j.state = .needsYou; j.worked = 190; j.money.claude = 0.18
            j.question = .init(text: "Which logo should I use for the shop you name at 0:22?", options: ["Leave it out"], file: true)
        }
        for n in 0..<3 { _ = try make("Make three shorts from the long take", n, ago: 900 - Double(n), group: "g") { j in
            j.state = [.toReview, .working, .waiting][n]; j.worked = 400; j.money.claude = 0.37
            if n == 1 { j.started = Date(); j.doing = "Cutting repeats"; j.progress = 0.4 }
            if n == 0 { j.results = [.init(version: 1, path: "exports/none")] }
        } }
        _ = try make("Find every clip where I talk about light", nil, ago: 40) { j in j.state = .working; j.started = Date().addingTimeInterval(-40); j.doing = "Reading transcripts, 31 of 77"; j.progress = 0.4; j.money.claude = 0.04 }
        _ = try make("Captions on the window talk", 1, ago: 4000) { j in j.state = .stopped; j.doing = "Stopped by you after 1 minute. 4 files kept."; j.worked = 63; j.money.claude = 0.06 }
        let place = project.appendingPathComponent("exports/\(movies[0].deletingPathExtension().lastPathComponent)_reel_v2")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: movies[0], to: place.appendingPathComponent("short.mov"))
        let main = try make("Cut this morning's take into a short", 0, ago: 3000) { j in
            j.state = .toReview; j.worked = 380; j.money.claude = 0.41; j.money.paid = 0.02
            j.shown = [.init(id: "a", start: 4, note: "Morning light on the desk"), .init(id: "b", start: 47, note: "The window, wide"), .init(id: AgentLibrary.id(movies[2]), start: 2, note: "You say it again here")]
            j.results = [.init(version: 1, path: "exports/\(place.lastPathComponent)"), .init(version: 2, path: "exports/\(place.lastPathComponent)", note: "Less zooming, and use the desk for the window line.")]
        }
        let picture = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in NSColor.systemTeal.setFill(); r.fill(); return true }
        try NSBitmapImageRep(data: picture.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: main.folder.appendingPathComponent("assets/window.png"))
        for f in ["cues.json", "plan.md", "list.txt"] { try Data("A plan".utf8).write(to: main.folder.appendingPathComponent("assets/\(f)")) }
        let steps: [JobStep] = [
            .init(.skill, "Read the skill short-form-cut", asked: "SKILL.md", got: "And its 41 lessons from your notes", seconds: 4), .init(.file, "Read the transcript", asked: "REC", got: "Okay so um", seconds: 2),
            .init(.command, "Cut 14 fillers and 2 repeats", got: "49 seconds out. Undo them in the Cutting room", seconds: 38, source: .reported),
            .init(.search, "Searched your footage for \u{201C}desk window\u{201D}", step: "open", asked: "desk, window, morning light. Only B-roll", got: "9 clips, best match at 0:47 in the first", seconds: 3, files: ["assets/window.png"]),
            .init(.tool, "Made a sound", asked: "One soft whoosh", got: "1.2 seconds", seconds: 6, dollars: 0.02, source: .reported),
            .init(.tool, "Tried to reach example.com, which jobs can't", wrong: true), .init(.render, "Rendered version 2", got: "1:42, 1080 by 1920", seconds: 252)]
        for s in steps { try JobLog.add(s, to: main.log) }
        try Data("Opens on **the first camera I bought was the wrong one**. The warm-up before it is out.\n\nThe window line is covered with your own clip. Nothing was bought or made for it.\n\n## Could not do\n\nNo clear picture of a lens in your footage, so that line stays on you.\n".utf8).write(to: main.summary)
        // One that laid its work on the take, and made no file.
        let overlays = try make("Make the overlays my notes ask for", 1, ago: 5000) { j in
            j.state = .toReview; j.worked = 240; j.money.claude = 0.52
            j.overlays = .init(notes: [.init(id: "a", text: "Open it with a bar door")], whole: false)
            j.overlays?.laid = ["x": ["1", "2"]]
        }
        var e = (try? Edit.load(for: movies[1])) ?? Edit(), t = e.timeline ?? Timeline(), door = Layer(.transition, start: 0, end: 3, by: overlays.id), words = Layer(.caption, start: 1, end: 5, by: overlays.id)
        door.transition = .barDoor
        words.words = "Only what you asked for"
        t.frame = .wide
        t.layers = [door, words]
        e.timeline = t
        try e.save(for: movies[1])
        try Data("The film opens with your bar door, over the whole frame.\n".utf8).write(to: overlays.summary)
        jobs.refresh()
        for _ in 0..<100 where jobs.all.count < 8 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(jobs.all.count, 8)
        for (name, w, size) in [("jobs", Wallpaper.dusk, CGSize(width: 1440, height: 900)), ("job", .dusk, CGSize(width: 1440, height: 900)), ("job", .night, CGSize(width: 1440, height: 900)), ("jobs", .dune, CGSize(width: 1180, height: 760)), ("jobs", .dusk, Fit.smallest), ("job", .dusk, Fit.smallest), ("laid", .dusk, CGSize(width: 1440, height: 900)), ("laid", .dusk, Fit.smallest), ("question", .dusk, CGSize(width: 1440, height: 900))] {
            Look.shared.pick(w)
            model.room = .jobs
            jobs.close()
            if name == "job" { jobs.open(main.id); jobs.page?.opened = ["open"] }
            if name == "question" { jobs.open(ask.id) }
            if name == "laid" {
                jobs.open(overlays.id)
                for _ in 0..<100 where jobs.page?.playsTake != true { try await Task.sleep(for: .milliseconds(50)) }
                XCTAssertEqual(jobs.page?.laid, 2)
                XCTAssertEqual(jobs.page?.playsTake, true)
            }
            try await Task.sleep(for: .seconds(0.5))
            let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
            let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
            XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, "\(size) \(name)")
            XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, "\(size) \(name)")
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(1.5))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name)-\(w.rawValue)-\(Int(size.width)).png"))
            window.close()
        }
        jobs.quit()
        let on = JobCenter(defaults: defaults, claude: { nil })
        on.turn(on: true)
        let host = NSHostingView(rootView: Form { WorkSettings(jobs: jobs); WorkSettings(jobs: on) }.formStyle(.grouped).frame(width: 520, height: 420).preferredColorScheme(.dark))
        host.frame = NSRect(x: 0, y: 0, width: 520, height: 420)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        try await Task.sleep(for: .seconds(0.5))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("settings.png"))
        window.close()
    }
}
