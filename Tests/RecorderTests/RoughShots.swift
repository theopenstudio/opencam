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
        let library = TakeLibrary(root: root.appendingPathComponent("takes")), content = ContentModel(defaults: defaults), a = ContentActions()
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
