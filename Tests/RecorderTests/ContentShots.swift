import Combine
@testable import Capture
@testable import Ideas
@testable import Jobs
@testable import Recorder
import SwiftUI
import XCTest

/// Pictures of Home, Ideas, Skills and Styles with made-up content, when RECORDER_SHOTS names a folder.
@MainActor final class ContentShots: XCTestCase {
    private final class Feeds: JobsFeed, AskStarter, LibraryFeed, QuickAnswerer {
        let answerBlock: JobEngine.Block? = nil
        var heard: ((QuickAsk.Event) -> Void)?
        func ask(_ question: String, _ heard: @escaping @MainActor (QuickAsk.Event) -> Void) { self.heard = heard }
        func stopAnswer() {}
        let changed = PassthroughSubject<Void, Never>().eraseToAnyPublisher()
        let now: Date, isRead = true
        init(_ now: Date) { self.now = now }
        /// Drawn once, as files, the way the app gets them.
        static func picture(_ hue: Double) -> URL {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("shots-hue-\(Int(hue * 100)).png")
            guard !FileManager.default.fileExists(atPath: url.path) else { return url }
            let image = NSImage(size: .init(width: 320, height: 180), flipped: false) { r in
                NSGradient(starting: .init(hue: hue, saturation: 0.5, brightness: 0.75, alpha: 1), ending: .init(hue: hue + 0.08, saturation: 0.6, brightness: 0.3, alpha: 1))?.draw(in: r, angle: 50)
                return true
            }
            try? image.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(using: .png, properties: [:])?.write(to: url)
            return url
        }
        var working: [HomeJob] { [.init(id: "1", title: "A short about coffee", doing: "Cutting the pauses", progress: 0.4, started: now - 95), .init(id: "2", title: "Captions for the tea video", doing: "Which font should it use?", started: now - 300, needsYou: true)] }
        var toReview: [HomeResult] { [.init(id: "3", title: "Coffee short", note: "Pauses are out, and the first line comes sooner.", version: 2, seconds: 48, picture: Self.picture(0.05)), .init(id: "4", title: "Tea", version: 1, seconds: 31, picture: Self.picture(0.3))] }
        func last(skill: String) -> [PastJob] { skill == "add-captions" ? [.init(id: "5", title: "Coffee short", date: now - 86_400)] : [] }
        func stop(_ id: String) {}
        func open(_ id: String) {}
        func open(_ id: String, at: Double?) {}
        var block: JobEngine.Block?
        func start(_ ask: JobAsk) throws {}
        var newest: [HomeClip] { (0..<6).map { .init(id: "\($0)", title: ["Pouring water", "Beans close up", "The street", "Kitchen", "Hands", "Steam"][$0], seconds: Double(8 + $0 * 7), picture: Self.picture(Double($0) / 7)) } }
        var since: Date? { now - 4 * 86_400 }
        var total: Int? { 34 }
        func clip(_ id: String) -> HomeClip? { newest.first { $0.id == id } }
    }

    /// Home's takes and picture, in the whole window, when RECORDER_SHOTS names a folder. A pretend camera that shows black.
    func testHomeTakeShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let d = UserDefaults.standard, keys = ["recordingsFolder", "project", "frame", "screenFill", ContentFolders.key(.idea)], was = keys.map { d.object(forKey: $0) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("home-shots-" + UUID().uuidString)
        defer {
            for (key, value) in zip(keys, was) { if let value { d.set(value, forKey: key) } else { d.removeObject(forKey: key) } }
            try? FileManager.default.removeItem(at: root)
        }
        Look.shared.pick(.dusk)
        let now = Date(), feeds = Feeds(now)
        let ideas = root.appendingPathComponent("ideas")
        try FileManager.default.createDirectory(at: ideas, withIntermediateDirectories: true)
        d.set(ideas.path, forKey: ContentFolders.key(.idea))
        let store = try XCTUnwrap(ContentFolders.ideas(d))
        for t in ["Why I weigh my water", "A morning without a phone", "Three mugs and what they say", "Tea people are right"] { _ = try store.add(title: t, now: now) }
        let big = CGSize(width: 1440, height: 900), middle = CGSize(width: 1100, height: 700), small = Fit.smallest
        let titles = ["Why I weigh my water", "The wrong first camera, and what I would buy today instead", "A morning without a phone"]
        for count in 0...3 {
            let engine = PretendEngine(), model = AppModel(engine: engine), dir = root.appendingPathComponent("\(count)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for i in 0..<count { _ = try await DrawnTakes.make(dir, i + 1, title: titles[i], wide: true, seconds: 2) }
            model.library.use(dir)
            for _ in 0..<200 where model.library.takes.count < count || model.library.pictures.count < count { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(model.library.takes.count, count)
            model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
            engine.turnOn()
            engine.turnOff()
            model.content.jobs = feeds; model.content.starter = feeds; model.content.library = feeds
            await model.content.read()
            model.room = .home
            func shot(_ size: CGSize, _ name: String) async throws {
                try await StartShots.save(StartShots.window(model, size).environment(\.colorScheme, .dark), size, name, out)
            }
            try await shot(big, "takes-\(count)")
            if count == 2 {
                try await shot(middle, "takes-2-middle")
                try await shot(small, "takes-2-small")
                engine.turnOn()
                model.meter.update(peak: -14, rms: -24)
                XCTAssertTrue(model.cameraOn)
                try await shot(big, "on-takes-2")
                try await shot(small, "on-takes-2-small")
                engine.turnOff()
                // With nothing in the side panel.
                model.content.jobs = nil; model.content.library = nil
                try await shot(big, "takes-2-no-panel")
            }
        }
    }

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("shots-" + UUID().uuidString), suite = "shots-" + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { try? fm.removeItem(at: root); defaults.removePersistentDomain(forName: suite) }
        func put(_ path: String, _ text: String) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        for (key, f) in [(ContentFolders.key(.idea), "new"), (ContentFolders.key(.inProgress), "doing"), (ContentFolders.key(.published), "out"), (ContentFolders.skills, "skills"), (ContentFolders.styles, "styles")] {
            try fm.createDirectory(at: root.appendingPathComponent(f), withIntermediateDirectories: true)
            defaults.set(root.appendingPathComponent(f).path, forKey: key)
        }
        let store = try XCTUnwrap(ContentFolders.ideas(defaults)), now = Date()
        for (i, t) in ["Why I weigh my water", "A morning without a phone", "Three mugs and what they say", "The cheapest grinder that works", "Tea people are right"].enumerated() {
            _ = try store.add(title: t, thought: i == 1 ? "" : "Most people think the beans matter most. It is the water, and nobody measures it.", by: i == 3 ? "Claude" : nil, now: now - Double(i + 1) * 90_000)
        }
        let first = try store.add(title: "Nobody needs a perfect cup", thought: "Good is enough on a Tuesday. Say what I stopped doing, and what I kept.", script: "I used to own four grinders.\n\nNow I own one, and the coffee is better. Here is what I stopped caring about.", source: "https://www.example.com/coffee", linked: [.clips: ["0", "1", "4"], .links: ["https://example.org/water"]], now: now)
        _ = try store.add(title: "Older idea", now: now - 900_000)
        for (g, n, d) in [("Video", "cut-a-short", "Cuts a talking take into a short. Keeps the best line first."), ("Video", "add-captions", "Puts captions on a finished video."), ("Video", "find-broll", "Finds clips that fit what is said."), ("Words", "write-a-hook", "Writes ten first lines and picks the best."), ("Words", "shorten", "Makes a script shorter without losing the point.")] {
            try put("skills/\(g)/\(n)/SKILL.md", "---\nname: \(n)\ndescription: \(d)\n---\n\n# \(n)\n" + (n == "add-captions" ? "\n## Lessons\n\n- 2026-11-03: Start on the first real line, not on the hello.\n- 2026-11-20: Leave a breath before the last sentence.\n- Never cut in the middle of a laugh.\n" : ""))
        }
        try put("styles/board/STYLE.md", "---\nsource: https://example.com/v\ncreated: 2026-11-06\n---\n# Drawn board\n\nA still picture. The space beside you fills up with drawings as you talk.\n")
        try put("styles/stack/STYLE.md", "# Stacked words\n\nBig words build up, one for each beat, and go all at once.\n\nSource: a short film\n")

        let content = ContentModel(defaults: defaults), library = TakeLibrary(root: root.appendingPathComponent("takes")), feeds = Feeds(now)
        await content.read()
        XCTAssertEqual(content.ideas.count, 7)
        let a = ContentActions()
        func shot(_ view: some View, _ size: CGSize, _ name: String, side: Double = 226) async throws {
            let all = ZStack(alignment: .topLeading) {
                WallpaperView()
                HStack(spacing: Kit.gap) { Color.clear.frame(width: side).glass(Kit.Corner.sidebar); view }.padding(Kit.edge)
            }
            .coordinateSpace(name: WindowSpace.name).environment(\.windowSize, size).environment(\.fit, Fit.of(size)).foregroundStyle(.white).environment(\.colorScheme, .dark)
            try await picture(all, size, name, out)
        }
        let big = CGSize(width: 1440, height: 900), small = CGSize(width: 800, height: 600)
        Look.shared.pick(.dusk)
        try await Task.sleep(for: .seconds(0.5))
        try await shot(HomeView(content: content, library: library, actions: a, model: AppModel.shared, name: "Sam"), big, "home-today")
        content.jobs = feeds; content.starter = feeds; content.library = feeds
        feeds.block = .off
        content.start(.init(sentence: "x"))
        for (size, n, side) in [(big, "", 226.0), (small, "-small", 76)] { try await shot(HomeView(content: content, library: library, actions: a, model: AppModel.shared, name: "Sam"), size, "home-blocked" + n, side: side) }
        feeds.block = nil
        for (size, n, side) in [(big, "", 226.0), (small, "-small", 76)] {
            try await shot(HomeView(content: content, library: library, actions: a, model: AppModel.shared, name: "Sam"), size, "home" + n, side: side)
            content.open = first.id
            try await shot(IdeasView(content: content, library: library, actions: a), size, "ideas" + n, side: side)
            try await shot(SkillsView(content: content, actions: a), size, "skills" + n, side: side)
            try await shot(StylesView(content: content, actions: a), size, "styles" + n, side: side)
        }
        content.answerer = feeds
        let attached: [Attachment] = [.init(kind: .take(root.appendingPathComponent("REC_1.mov")), title: "The wrong first camera"), .init(kind: .clip("0"), title: "Pouring water"), .init(kind: .file(root), title: "brief.pdf")]
        for (size, n, side) in [(big, "", 226.0), (small, "-small", 76)] { try await shot(HomeView(content: content, library: library, actions: a, model: AppModel.shared, name: "Sam", attached: attached), size, "home-attached" + n, side: side) }
        XCTAssertTrue(content.send(.init(sentence: "Find every clip where I talk about coffee")))
        feeds.heard?(.step("Searched your footage for \u{201C}coffee\u{201D}"))
        try await shot(HomeView(content: content, library: library, actions: a, model: AppModel.shared, name: "Sam"), big, "home-looking")
        feeds.heard?(.step("Looked at your takes"))
        feeds.heard?(.step("Read the transcript of REC_20261201_090000"))
        feeds.heard?(.shown([.init(id: "0", start: 3, note: "You pour and say the water matters most"), .init(id: "1", start: 11, note: "Beans up close while you name the roast"), .init(id: "4", start: 2, note: "Grinding by hand"), .init(id: "5", note: "Steam over the cup")]))
        feeds.heard?(.words("You talk about coffee in **four clips**. The best one is Pouring water, where you say the water matters more than the beans."))
        feeds.heard?(.end(wrong: nil))
        for (size, n, side) in [(big, "", 226.0), (small, "-small", 76)] { try await shot(HomeView(content: content, library: library, actions: a, model: AppModel.shared, name: "Sam"), size, "home-answer" + n, side: side) }
        content.closeAnswer()
        // Words that can't be saved, because the folder went away.
        let folder = root.appendingPathComponent("new"), away = root.appendingPathComponent("away")
        content.open = first.id
        content.draft = IdeaDraft(first, store: store)
        content.draft?.thought += " And what I got back."
        try fm.moveItem(at: folder, to: away)
        await content.read()
        await content.draft?.save()
        for (size, n, side) in [(big, "", 226.0), (small, "-small", 76)] { try await shot(IdeasView(content: content, library: library, actions: a), size, "ideas-unsaved" + n, side: side) }
        try fm.moveItem(at: away, to: folder)
        content.draft = nil
        await content.read()
        try await rooms(defaults, root, big, out)
        // The studio folder and its five folder rows need the content form's full height.
        let s = CGSize(width: 688, height: 500)
        try await picture(ContentSettings(defaults: defaults).background(Color(white: 0.16)).environment(\.colorScheme, .dark), s, "settings-content", out)
        for f in try store.list().ideas { XCTAssertEqual(f.changed.timeIntervalSince(now) < 5, true) }
    }

    /// The whole window with its sidebar, for each room. Never on screen.
    private func rooms(_ from: UserDefaults, _ root: URL, _ size: CGSize, _ out: String) async throws {
        let model = AppModel.shared, was = model.footageRoom, keys = Idea.Stage.allCases.map(ContentFolders.key) + [ContentFolders.skills, ContentFolders.styles]
        // The sidebar with every room: a made-up Footage has the Library's.
        model.footageRoom = LibraryModel(find: { FakeFootage.made() }, old: { [] })
        model.footageRoom.reload()
        await model.footageRoom.settle()
        defer { model.room = .record; model.footageRoom = was; model.contentFeeds = []; for key in keys + ["homeWasThere", "recordingsFolder"] { UserDefaults.standard.removeObject(forKey: key) } }
        for key in keys { UserDefaults.standard.set(from.string(forKey: key), forKey: key) }
        _ = try await DrawnTakes.make(root.appendingPathComponent("window"), 1, title: "The wrong first camera", wide: false, seconds: 2)
        model.library.use(root.appendingPathComponent("window"))
        model.startContent(atHome: false)
        for _ in 0..<100 where !model.content.shows(.home) { try await Task.sleep(for: .milliseconds(50)) }
        for room in [AppRoom.home, .ideas, .skills, .styles] {
            model.go(room)
            XCTAssertEqual(model.room, room)
            try await picture(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).environment(\.colorScheme, .dark).ignoresSafeArea(), size, "window-" + room.rawValue, out)
            if room == .home {
                let small = Fit.smallest
                try await picture(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(small)).environment(\.colorScheme, .dark).ignoresSafeArea(), small, "window-home-small", out)
                for (s, suffix) in [(size, ""), (small, "-small")] {
                    let screen = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(s)).environment(\.colorScheme, .dark)
                        .overlay {
                            StatusTipLayout(icon: CGRect(x: s.width - 42, y: 15, width: 24, height: 26)) {
                                StatusTipPill(text: "Films: connected · Archive: not connected")
                            }.padding(.trailing, Kit.edge)
                        }
                    try await picture(screen.ignoresSafeArea(), s, "window-home-status-tip" + suffix, out)
                }
            }
        }
        let settingsSize = CGSize(width: 688, height: 480)
        try await picture(StorageSettings(recordings: model.library, library: model.footageRoom, backup: model.backups).background(Color(white: 0.16)).environment(\.colorScheme, .dark), settingsSize, "settings-storage", out)
        try await picture(CameraSettings(model: model).background(Color(white: 0.16)).environment(\.colorScheme, .dark), settingsSize, "settings-cameras", out)
        // What Record it does: its script beside the camera, with nothing recording.
        XCTAssertTrue(model.read(try XCTUnwrap(model.content.ideas.first { $0.hasScript })))
        model.go(.record)
        XCTAssertEqual(model.state, .idle)
        try await picture(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).environment(\.colorScheme, .dark).ignoresSafeArea(), size, "window-record-it", out)
        let small = Fit.smallest
        try await picture(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(small)).environment(\.colorScheme, .dark).ignoresSafeArea(), small, "window-record-small", out)
        model.showCamera = true
        defer { model.showCamera = false }
        try await picture(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).environment(\.colorScheme, .dark).ignoresSafeArea(), size, "window-record-picture", out)
        try await picture(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(small)).environment(\.colorScheme, .dark).ignoresSafeArea(), small, "window-record-picture-small", out)
        model.closeScript()
    }

    private func picture(_ view: some View, _ size: CGSize, _ name: String, _ out: String) async throws {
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
