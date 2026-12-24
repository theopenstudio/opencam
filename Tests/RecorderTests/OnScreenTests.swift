import AppKit
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder
@testable import Render

/// Banners, a logo and pictures over the live picture: saved with the take as layers, never in a recording.
@MainActor final class OnScreenTests: XCTestCase {
    private func temp() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("onscreen-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func session() -> TakeSession {
        TakeSession(info: .init(startedAt: Date(timeIntervalSince1970: 0), movieFile: "a.mov", wavFile: "a.wav", width: 1920, height: 1080, fps: 30, codec: "hevc", droppedFrames: 0, camera: "C", mic: "M", sampleRate: 48000), script: nil)
    }

    private func png(_ url: URL) throws { try XCTUnwrap(ReactionModel.picture("🔥", side: 128)).write(to: url) }

    func testWhatWasShownIsOnTheTake() throws {
        let root = try temp(), movie = root.appendingPathComponent("a.mov"), logo = root.appendingPathComponent("My logo.png"), s = session()
        try Data([1, 2, 3]).write(to: movie)
        try png(logo)
        let model = OnScreenModel(folder: root.appendingPathComponent("Studio"))
        var now = 0.0, problems: [String] = []
        model.onProblem = { problems.append($0) }
        model.onChange = { item, on in if on { s.show(item.id, try! model.layer(item, for: movie), at: now) } else { s.hide(item.id, at: now) } }
        XCTAssertFalse(String(decoding: try s.take(at: 9).jsonData(), as: UTF8.self).contains("shown"), "Other takes are written as before")

        model.change { $0.items = [.init(.banner, text: "Sam, *host*"), .init(.banner, text: "Questions?")] }
        model.add(.logo, file: logo)
        let (a, b, l) = (model.kit.items[0].id, model.kit.items[1].id, model.kit.items[2].id)
        model.show(l)
        now = 2; model.show(a)
        now = 4; model.show(b)
        XCTAssertEqual(model.up, [l, b], "One banner at a time")
        now = 5; model.change { $0.textColor = "#FF0000" }
        XCTAssertEqual(model.up, [l, b], "A change of color leaves it up")
        now = 6; model.hide(b)
        now = 7; model.show(a); model.hide(a)

        let take = try JSONDecoder().decode(Take.self, from: s.take(at: 9).jsonData())
        XCTAssertEqual(take.shown.map(\.label), ["My logo", "Sam, *host*", "Questions?", "Questions?"])
        XCTAssertEqual(take.shown.map(\.start), [0, 2, 4, 5])
        XCTAssertEqual(take.shown.map(\.end), [9, 4, 5, 6], "What is still up ends with the take")
        XCTAssertEqual(take.shown.map(\.textColor), [nil, nil, nil, "#FF0000"])
        for _ in 0..<2 { try OnScreenModel.attach(to: movie, take) }
        let layers = try XCTUnwrap(Edit.load(for: movie).timeline?.layers)
        XCTAssertEqual(layers, take.shown)
        XCTAssertNotNil(Layer.find(try XCTUnwrap(layers[0].asset), near: movie))
        XCTAssertEqual(try Data(contentsOf: movie), Data([1, 2, 3]))
        XCTAssertEqual(problems, [])

        // Cut short at 3 seconds: only what was there by then.
        let short = take.ending(at: 3)
        XCTAssertEqual(short.shown.map(\.end), [3, 3])
    }

    /// Never makes a sound.
    private final class Silent: SoundPlaying {
        var volume = 0.0, position = 0.0, onEnd: () -> Void = {}, stopped = false
        func start() -> Bool { true }
        func stop() { stopped = true }
    }

    func testASoundIsOnTheTakeFromWhereItWas() throws {
        let root = try temp(), movie = root.appendingPathComponent("a.mov"), song = root.appendingPathComponent("Song.wav"), s = session()
        try Data([1]).write(to: movie)
        try Data([1, 2, 3, 4]).write(to: song)
        let model = OnScreenModel(folder: root.appendingPathComponent("Studio"))
        var made: [Silent] = [], now = 1.0
        model.player = { _ in made.append(Silent()); return made.last! }
        model.onChange = { item, on in if on { s.show(item.id, try! model.layer(item, for: movie), at: now) } else { s.hide(item.id, at: now) } }
        model.onProblem = { XCTFail($0) }
        model.add(.sound, file: song)
        model.add(.sound, file: song)
        let (a, b) = (model.kit.items[0].id, model.kit.items[1].id)
        model.change { $0.items[0].repeats = true }
        model.show(a)
        now = 2; model.show(b)
        XCTAssertEqual(model.up, [a, b], "Sounds play together")
        now = 3; made[0].position = 2
        model.change { $0.items[0].volume = 0.4 }
        XCTAssertEqual(made[0].volume, 0.4)
        now = 4; made[1].onEnd()
        XCTAssertEqual(model.up, [a], "Over by itself")
        now = 5; made[0].onEnd()
        XCTAssertEqual(model.up, [a], "It repeats")
        XCTAssertEqual(made.count, 3)
        now = 6; model.stopSounds()
        XCTAssertEqual(model.up, [])
        XCTAssertTrue(made[2].stopped)
        let shown = s.take(at: 9).shown
        XCTAssertEqual(shown.map(\.kind), Array(repeating: .sound, count: 4))
        XCTAssertEqual(shown.map { [$0.start, $0.end, $0.from, $0.volume] }, [[1, 3, 0, 1], [2, 4, 0, 1], [3, 5, 2, 0.4], [5, 6, 0, 0.4]])
        XCTAssertNotNil(Layer.find(try XCTUnwrap(shown[0].asset), near: movie))
        XCTAssertEqual(ProjectAssets.list(for: movie).count, 0, "Not among the pictures and videos")
    }

    func testLeavingTheStudioStopsSounds() throws {
        let app = AppModel.shared, model = app.onScreen, was = app.room
        let mine = OnScreenModel(folder: try temp()), song = try temp().appendingPathComponent("Song.wav")
        try Data([1]).write(to: song)
        mine.player = { _ in Silent() }
        mine.add(.sound, file: song)
        app.onScreen = mine
        defer { app.onScreen = model; app.room = was }
        app.room = .podcast
        mine.show(mine.kit.items[0].id)
        XCTAssertEqual(mine.up.count, 1)
        app.room = .cutting
        XCTAssertEqual(mine.up, [])
    }

    func testTheListIsKept() throws {
        let root = try temp(), folder = root.appendingPathComponent("Studio"), model = OnScreenModel(folder: folder)
        model.change { $0.items = [.init(.banner, text: "Hello", seconds: 5)]; $0.style = "Big"; $0.corner = .bottomLeft }
        XCTAssertEqual(OnScreenModel(folder: folder).kit, model.kit)
        // A file that can't be read is kept, not written over.
        let file = folder.appendingPathComponent("studio.json")
        try Data("broken".utf8).write(to: file)
        let again = OnScreenModel(folder: folder)
        again.change { $0.style = "Clean"; $0.corner = .topLeft }
        let kept = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { (try? String(contentsOf: $0, encoding: .utf8)) == "broken" }
        XCTAssertEqual(kept.count, 1)
    }

    func testABannerHidesByItself() async throws {
        let model = OnScreenModel(folder: try temp())
        model.change { $0.items = [.init(.banner, text: "Hello", seconds: 0.1)] }
        model.show(model.kit.items[0].id)
        XCTAssertEqual(model.up.count, 1)
        for _ in 0..<50 where !model.up.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.up, [])
    }

    func testBannerPicture() throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        var kit = OnScreenKit()
        kit.accentColor = "#FFD43B"
        for style in ["Clean", "Big", "Glow serif"] {
            kit.style = style
            let image = try XCTUnwrap(OnScreenOnPicture.words(kit.layer(.init(.banner, text: "Sam Rivera, *host*")), CGSize(width: 800, height: 450)))
            let host = NSHostingView(rootView: Image(decorative: image, scale: 2).frame(width: 800, height: 120).background(Color(red: 0.45, green: 0.5, blue: 0.55)))
            host.frame = CGRect(x: 0, y: 0, width: 800, height: 120)
            host.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("banner-\(style).png"))
        }
    }

    /// The list with something in each part, and something showing.
    func testListPicture() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let root = try temp(), model = OnScreenModel(folder: root.appendingPathComponent("Studio")), file = root.appendingPathComponent("Launch chart.png"), size = CGSize(width: 340, height: 760)
        try png(file)
        model.change { $0.items = [.init(.banner, text: "Sam Rivera, *host*"), .init(.banner, text: "How we got our first hundred customers, and what we would do again")] }
        for kind in [OnScreenItem.Kind.logo, .picture] { model.add(kind, file: file) }
        let song = root.appendingPathComponent("Intro music.wav")
        try Data([1]).write(to: song)
        model.player = { _ in Silent() }
        model.add(.sound, file: song)
        model.show(model.kit.items[0].id)
        let host = NSHostingView(rootView: OnScreenPanel(model: model).frame(width: size.width, height: size.height).background(Color(red: 0.09, green: 0.21, blue: 0.28)).environment(\.colorScheme, .dark).foregroundStyle(.white))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent("show-list.png"))
    }
}
