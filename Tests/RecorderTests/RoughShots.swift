@testable import Document
@testable import Ideas
@testable import Jobs
@testable import Recorder
import SwiftUI
import XCTest

/// Pictures of the takes to record. Only with RECORDER_SHOTS=<folder>, and never on screen.
@MainActor final class RoughShots: XCTestCase {
    private let sizes: [(CGSize, String, Double)] = [(CGSize(width: 1440, height: 900), "", 226), (CGSize(width: 800, height: 600), "-small", 76)]

    func testCards() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("rough-shots-" + UUID().uuidString), suite = "rough-shots-" + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { try? fm.removeItem(at: root); defaults.removePersistentDomain(forName: suite) }
        for (key, f) in [(ContentFolders.idea, "new"), (ContentFolders.inProgress, "doing"), (ContentFolders.published, "out")] {
            try fm.createDirectory(at: root.appendingPathComponent(f), withIntermediateDirectories: true)
            defaults.set(root.appendingPathComponent(f).path, forKey: key)
        }
        let movie = try await DrawnTakes.make(root.appendingPathComponent("takes"), 4, title: "Thoughts on a first camera", wide: true, seconds: 24), name = movie.deletingPathExtension().lastPathComponent
        let library = TakeLibrary(root: root.appendingPathComponent("takes")), content = ContentModel(defaults: defaults), a = ContentActions(rough: RoughMaker(source: .live(folder: { root }, library: TakeLibrary(root: root), store: { nil })))
        library.reload()
        for _ in 0..<200 where library.takes.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        await content.read()
        content.cards = .init()
        func shot(_ name: String) async throws {
            for (size, n, side) in sizes { try await Shots.picture(Shots.room(IdeasView(content: content, library: library, actions: a), size, side: side), size, name + n, out) }
        }
        try await shot("record-empty")

        let store = try XCTUnwrap(ContentFolders.ideas(defaults)), now = Date()
        let picture = root.appendingPathComponent("desk.png")
        try Shots.drawing(0.55).write(to: picture)
        func new(_ title: String, _ hook: String, long: Bool = false, _ seconds: Int, _ script: String, at: Double, lens: String = "Educational", run: String, thought: String = "", links: [Idea.Link: [String]] = [:]) -> IdeaStore.New {
            .init(title: title, thought: thought, script: script, by: "OpenCam", linked: links, plan: .init(rough: name, set: run, isLong: long, seconds: seconds, lens: lens, hook: hook, moments: [.init(start: at, end: long ? 24 : at + 8)]))
        }
        let story = "The first camera I bought was the wrong one. Nobody tells you the light matters more.\n\nBefore you spend anything, turn your desk to face a window. Film ten takes there.\n\n[Say which camera it was, and what it cost]\n\nThen watch them back with the sound off. If you still look good, keep the camera you have."
        var cards = try store.add([
            new("The camera is the last thing to buy", "The first camera I bought was the wrong one.", long: true, 180, story, at: 0, run: "one", thought: "Wear the blue shirt. Desk by the window, in the morning.", links: [.links: ["https://www.example.com/window-light"], .pictures: [picture.path, root.appendingPathComponent("moved.png").path]]),
            new("Face the window", "Turn your desk around before you spend a cent.", 40, "Turn your desk to face a window.", at: 9, run: "one"),
            new("Watch it with the sound off", "If you still look good on mute, keep your camera.", 30, "Watch them back with the sound off.", at: 16, run: "one"),
        ], now: now)
        _ = try store.add([new("What a bad purchase taught me about buying anything at all for a small business", "I paid for the wrong thing, and it was worth it.", 45, "The first camera I bought was the wrong one.", at: 0, lens: "Business", run: "two")], now: now - 90_000)
        _ = try store.update(cards[1].id, .init(add: [.takes: [name]]))
        cards[0] = try store.update(cards[0].id, .init(script: story + "\n\nThat is all it takes.", seen: cards[0].version))
        await content.read()
        try await shot("record-cards")
        content.cards = .init(run: "one")
        try await shot("record-cards-of-a-run")
        content.cards = .init()
        content.open = cards[0].id
        try await shot("record-card-open")
    }

    func testJobs() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rough-jobs-" + UUID().uuidString), dir = root.appendingPathComponent("jobs"), was = UserDefaults.standard.object(forKey: "recordingsFolder")
        defer { try? FileManager.default.removeItem(at: root); UserDefaults.standard.set(was, forKey: "recordingsFolder") }
        let movie = try await DrawnTakes.make(root.appendingPathComponent("takes"), 4, title: "Thoughts on a first camera", wide: true, seconds: 24)
        let model = AIActivity.$root.withValue(dir) { AppModel() }
        model.library.use(root.appendingPathComponent("takes"))
        model.jobs.use(root.appendingPathComponent("takes"))
        defer { model.jobs.quit() }
        func run(_ title: String) -> AIActivity {
            let a = AIActivity.$root.withValue(dir) { AIActivity("Rough take", title: "Rough take \u{00B7} " + title, take: movie, tool: "Claude Code", location: "Third party \u{00B7} Anthropic", model: "sonnet", stops: true) }
            a.step("Listening"); a.step("Finding the story")
            return a
        }
        let short = run("A test of the mic"), done = run("Thoughts on a first camera"), now = run("Thoughts on a first camera")
        short.finish(RoughMaker.tooShort)
        done.step("Writing"); done.finish(RoughMaker.words(long: true, shorts: 3), toRecord: 4)
        now.step("Writing")
        for _ in 0..<200 where model.jobs.all.count < 3 || model.library.takes.isEmpty || model.jobs.all.filter({ $0.job.state == .done }).count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.jobs.all.count, 3)
        func shot(_ name: String) async throws {
            for (size, n, side) in sizes { try await Shots.picture(Shots.room(JobsRoom(model: model), size, side: side), size, name + n, out) }
        }
        try await shot("jobs-rough-going-and-done")
        for (a, name) in [(now, "job-rough-going"), (done, "job-rough-done")] {
            model.jobs.open(a.id)
            try await Task.sleep(for: .milliseconds(300))
            try await shot(name)
        }
        model.jobs.close()
        now.finish("Stopped", stopped: true)
        // The bar over a new take, at its narrowest. Unsorted, and in a project with a long name.
        let item = try XCTUnwrap(model.library.takes.first)
        model.openEditor(item)
        for _ in 0..<200 where model.edit?.media == nil { try await Task.sleep(for: .milliseconds(20)) }
        let inProject = Package.url("A launch video for the spring course", in: root.appendingPathComponent("takes")).appendingPathComponent("media/" + item.movie.lastPathComponent)
        func bar(_ name: String) async throws {
            for (width, n) in [(1190.0, ""), (700.0, "-small"), (560.0, "-narrow")] {
                try await Shots.picture(VStack { SavedTakeNotice(model: model); Spacer(minLength: 0) }.padding(8).background(WallpaperView()).foregroundStyle(.white), CGSize(width: width, height: 100), name + n, out)
            }
        }
        model.savedTake = SavedTake(movie: item.movie, title: item.title, length: item.length)
        try await bar("rough-in-the-bar")
        let filed = UserDefaults.standard.object(forKey: "project")
        defer { UserDefaults.standard.set(filed, forKey: "project") }
        await model.startProject("A launch video for the spring course", from: item.movie)
        XCTAssertEqual(model.problem, nil)
        for _ in 0..<200 where model.edit?.media == nil { try await Task.sleep(for: .milliseconds(20)) }
        try await bar("saved-bar-in-project")
        // The line in Record, for a take that is in a project.
        model.closeEditor()
        model.go(.record)
        model.savedTake = SavedTake(movie: inProject, title: item.title, length: item.length)
        try await bar("saved-in-record")
        model.tell(.init(text: "4 takes to record from Thoughts on a first camera.", cards: done.id), stays: true)
        model.savedTake = nil
        model.closeEditor()
    }
}

/// Views drawn into a picture, in a window that never shows.
@MainActor enum Shots {
    static func room(_ view: some View, _ size: CGSize, side: Double) -> some View {
        ZStack(alignment: .topLeading) {
            WallpaperView()
            HStack(spacing: Kit.gap) { Color.clear.frame(width: side).glass(Kit.Corner.sidebar); view }.padding(Kit.edge)
        }
        .coordinateSpace(name: WindowSpace.name).environment(\.windowSize, size).environment(\.fit, Fit.of(size)).foregroundStyle(.white).environment(\.colorScheme, .dark)
    }

    static func drawing(_ hue: Double) throws -> Data {
        let image = NSImage(size: .init(width: 320, height: 240), flipped: false) { r in
            NSGradient(starting: .init(hue: hue, saturation: 0.5, brightness: 0.75, alpha: 1), ending: .init(hue: hue + 0.08, saturation: 0.6, brightness: 0.3, alpha: 1))?.draw(in: r, angle: 50)
            return true
        }
        return try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(using: .png, properties: [:]))
    }

    static func picture(_ view: some View, _ size: CGSize, _ name: String, _ out: String) async throws {
        let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
        XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, name)
        XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, name)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        XCTAssertFalse(window.isVisible)
        window.close()
    }
}
