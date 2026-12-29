import AppKit
import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
@testable import Transcription
import XCTest

/// Layers in the editor: the model behind them, the chips in the words, and pictures of the window.
final class LayerEditorTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("layers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    /// A drawn take with one of everything, as a job would leave it.
    @MainActor
    private func take(_ n: Int = 1, wide: Bool = false, extra: Int = 0, broll: Bool = true) async throws -> TakeItem {
        let movie = try await DrawnTakes.make(dir, n, title: "The wrong first camera", wide: wide)
        // The app looks for its sound as .WAV.
        let wav = movie.deletingPathExtension().appendingPathExtension("WAV"), small = movie.deletingPathExtension().appendingPathExtension("wav")
        let said = Transcript.saved(for: small) ?? []
        XCTAssertFalse(said.isEmpty)
        try FileManager.default.moveItem(at: small, to: wav)
        Transcript.save(said, for: wav)
        for url in [small, wav] { let cache = Transcript.cache(for: url); addTeardownBlock { try? FileManager.default.removeItem(at: cache) } }
        let assets = try XCTUnwrap(Layer.assets(job: "short-1", near: movie))
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        func png(_ name: String, _ size: CGSize, _ color: NSColor) throws {
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            color.setFill()
            NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 30, yRadius: 30).fill()
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using: .png, properties: [:])?.write(to: assets.appendingPathComponent(name))
        }
        try png("chart.png", .init(width: 600, height: 400), .init(srgbRed: 0.95, green: 0.95, blue: 0.9, alpha: 0.95))
        try png("list.png", .init(width: 600, height: 300), .init(srgbRed: 0.1, green: 0.1, blue: 0.3, alpha: 0.8))
        let pop = try SoundFixture.wav((0..<24000).map { Float(0.3 * sin(Double($0) / 10)) }, in: assets, name: "pop.wav")
        XCTAssertEqual(pop.lastPathComponent, "pop.wav")
        func l(_ kind: Layer.Kind, _ a: Double, _ b: Double, _ name: String? = nil, file: String? = nil) -> Layer {
            var l = Layer(kind, start: a, end: b, by: "short-1", id: "\(kind.rawValue)-\(a)")
            l.name = name
            l.asset = file.map { .init(job: "short-1", file: $0) }
            return l
        }
        var zoom = l(.zoom, 2, 5), zoom2 = l(.zoom, 15, 18), one = l(.caption, 3, 5.5), two = l(.caption, 8, 11), three = l(.caption, 14, 17)
        zoom2.amount = 1.4
        zoom.x = 0.5; zoom.y = 0.4
        (one.words, two.words, three.words) = ("the wrong one", "the light matters more", "turn around")
        for c in [\Layer.box] { one[keyPath: c] = .init(x: 0.08, y: 0.66, width: 0.84, height: 0.1); two[keyPath: c] = one.box; three[keyPath: c] = one.box }
        (one.style, two.style, three.style) = ("Glow serif", "Glow serif", "Glow serif")
        var chart = l(.picture, 6, 7.8, "Chart", file: "chart.png"), list = l(.graphic, 18, 21, "Three things list", file: "list.png"), road = l(.broll, 11.5, 13.5, "Dirt road")
        chart.box = .init(x: 0.2, y: 0.08, width: 0.6, height: 0.25)
        list.box = .init(x: 0.1, y: 0.1, width: 0.8, height: 0.25)
        road.clip = "clip-1"
        var all = [zoom, zoom2, one, two, three, chart, list, l(.sound, 6, 6.5, "Pop", file: "pop.wav")] + (broll ? [road] : [])
        for i in 0..<extra { var c = l(.caption, Double(i) * 0.9 + 0.2, Double(i) * 0.9 + 1); c.words = "word \(i)"; c.id = "x\(i)"; all.append(c) }
        var edit = try Edit.load(for: movie)
        edit.timeline = Timeline()
        edit.timeline?.layers = all
        try edit.save(for: movie)
        return await TakeLibrary.item(movie)
    }

    @MainActor
    private func open(_ item: TakeItem) async throws -> EditorModel {
        let e = EditorModel(item)
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    @MainActor
    func testFineTuning() async throws {
        let item = try await take(), e = try await open(item)
        defer { e.close() }
        let was = e.timeline.layers
        XCTAssertEqual(e.media?.layers.count, 4, "chart, list, sound and B-roll are looked up as the take opens")
        XCTAssertNotNil(e.missing(try XCTUnwrap(e.timeline.layer("broll-11.5"))), "no library here yet, so it says so")
        XCTAssertNil(e.missing(try XCTUnwrap(e.timeline.layer("picture-6.0"))))

        e.inspector = nil
        e.selectLayer("caption-8.0")
        XCTAssertEqual(e.selection, .layer("caption-8.0"))
        XCTAssertEqual(e.head.recorded, 8, accuracy: 0.05)
        XCTAssertTrue(e.showsInspector)
        // A drag is one undo, however many steps it took.
        for t in [8.2, 8.9, 9.4] { e.dragLayer("caption-8.0") { $0.moveLayer("caption-8.0", to: t, in: e.length) } }
        e.endDrag("Move Caption")
        XCTAssertEqual(e.timeline.layer("caption-8.0")?.start, 9.4)
        XCTAssertEqual(try Edit.load(for: item.movie).timeline?.layer("caption-8.0")?.start, 9.4, "saved")
        XCTAssertEqual(e.undo(), "Move Caption")
        XCTAssertEqual(e.timeline.layers, was)

        e.trimLayer("caption-8.0", start: false, to: 9)
        XCTAssertEqual(e.timeline.layer("caption-8.0")?.end, 9)
        e.changeLayer("caption-8.0", "Change Words") { $0.words = "light first" }
        e.duplicateLayer("caption-8.0")
        XCTAssertEqual(e.selectedLayer?.words, "light first")
        XCTAssertEqual(e.selectedLayer?.by, Layer.you)
        XCTAssertEqual(LayerOwner.all(e.timeline).map(\.name), ["Added by you", "Added by Claude"])

        // All of the job's go at once, and the copy stays.
        e.takeBack(job: "short-1")
        XCTAssertEqual(e.timeline.layers?.map(\.words), ["light first"])
        XCTAssertEqual(e.undo(), "Take Back 9 Layers")
        XCTAssertEqual(e.timeline.layers?.count, 10)
        e.selectLayer("zoom-2.0")
        e.deleteSelection()
        XCTAssertNil(e.timeline.layer("zoom-2.0"))
        XCTAssertNil(e.selection)
        XCTAssertEqual(e.undo(), "Delete Zoom")

        // An undo that brings back a layer whose file isn't open opens it.
        e.setLayers([:])
        e.changeLayer("picture-6.0") { $0.enter = .fade }
        for _ in 0..<100 where e.media?.layers.isEmpty == true { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(e.media?.layers.count, 4)
    }

    /// What the Split, Delete Word and Order menus do, with undo, and that it is saved.
    @MainActor
    func testSplitACaptionTakeAWordOutAndOrderLayers() async throws {
        let item = try await take(), e = try await open(item)
        defer { e.close() }
        let was = e.timeline.layers
        e.splitCaption("caption-8.0", before: 2)
        let parts = (e.timeline.layers ?? []).filter { $0.kind == .caption && $0.start >= 8 && $0.start < 11 }
        XCTAssertEqual(parts.map(\.words), ["the light", "matters more"])
        XCTAssertEqual(parts.first?.end, parts.last?.start)
        e.deleteLayer(try XCTUnwrap(parts.last).id)
        XCTAssertEqual(e.timeline.layer("caption-8.0")?.words, "the light", "the rest stays")
        XCTAssertEqual(try Edit.load(for: item.movie).timeline?.layer("caption-8.0")?.words, "the light", "saved")
        XCTAssertEqual(e.undo(), "Delete Caption")
        XCTAssertEqual(e.undo(), "Split Caption")
        XCTAssertEqual(e.timeline.layers, was)

        e.removeCaptionWord("caption-8.0", word: 1)
        XCTAssertEqual(e.timeline.layer("caption-8.0")?.words, "the matters more")
        XCTAssertEqual(e.undo(), "Delete Word")
        XCTAssertEqual(e.timeline.layers, was)

        e.selectLayer("caption-8.0")
        XCTAssertFalse(e.canSplitLayer("caption-8.0", at: e.head.recorded), "the playhead is at its start")

        e.restackLayer("picture-6.0", .front)
        XCTAssertEqual(e.timeline.stack().last?.id, "picture-6.0")
        XCTAssertEqual(e.undo(), "Bring to Front")
        XCTAssertEqual(e.timeline.layers, was)
    }

    /// The app never exports what it only shows.
    @MainActor
    func testExportOpensTheRealFiles() async throws {
        let item = try await take(), e = try await open(item)
        defer { e.close() }
        XCTAssertFalse(e.hasOriginals)
        await withCheckedContinuation { done in e.openOriginals { done.resume() } }
        XCTAssertTrue(e.hasOriginals)
        let media = try XCTUnwrap(e.takeOriginals())
        XCTAssertFalse(e.hasOriginals, "opened again for the next one")
        XCTAssertThrowsError(try ExportKind.hevc.session(media, e.timeline)) { XCTAssertTrue($0.localizedDescription.contains("Dirt road"), $0.localizedDescription) }
        var without = e.timeline
        without.removeLayers(["broll-11.5"])
        XCTAssertNoThrow(try ExportKind.hevc.session(media, without))
    }

    @MainActor
    func testChips() {
        let words = (0..<40).map { Word(text: "w\($0)", start: Double($0), end: Double($0) + 0.8) }
        func caption(_ id: String, _ t: Double, _ text: String = "hello") -> Layer { var l = Layer(.caption, start: t, end: t + 1, id: id); l.words = text; return l }
        var plan = LayerChips.plan([caption("a", 3.1), caption("b", 3.9), caption("late", 70)], words, selected: nil)
        XCTAssertEqual(plan.mapValues { $0.map(\.id) }, [3: ["a"], 4: ["b"], 40: ["late"]], "before the word being said, or the next one")
        XCTAssertEqual(LayerChips.plan([caption("a", 3, String(repeating: "long ", count: 12))], words, selected: nil)[3]?.first?.text, "long long long long...")
        // More than the words can carry: dots, and only the selected one is written out.
        let many = (0..<20).map { caption("c\($0)", Double($0) * 2) }
        plan = LayerChips.plan(many, words, selected: "c4")
        XCTAssertEqual(plan.values.flatMap { $0 }.filter { !$0.dot }.map(\.id), ["c4"])
        let restarted = [words[0], words[4], words[1], words[7]]
        let layers = [caption("last", 6), caption("middle", 3), caption("first", 0.75)]
        XCTAssertEqual(LayerChips.plan(layers, restarted, selected: nil).mapValues { $0.map(\.id) },
                       [1: ["first", "middle"], 3: ["last"]])
        // Three at one word: the third is a dot.
        XCTAssertEqual(LayerChips.plan([caption("a", 3), caption("b", 3), caption("c", 3)], words, selected: nil)[3]?.map(\.dot), [false, false, true])
    }

    func testBoxes() {
        let b = Layer.Box(x: 0.2, y: 0.4, width: 0.4, height: 0.2)
        func same(_ a: Layer.Box, _ c: (Double, Double, Double, Double), line: UInt = #line) {
            for (x, y) in zip([a.x, a.y, a.width, a.height], [c.0, c.1, c.2, c.3]) { XCTAssertEqual(x, y, accuracy: 1e-9, line: line) }
        }
        same(b.moved(0.1, -0.1), (0.3, 0.3, 0.4, 0.2))
        same(b.moved(9, 0), (0.8, 0.4, 0.4, 0.2))
        same(b.scaled(to: 0.8), (0, 0.3, 0.8, 0.4))
        same(b.resized(corner: 1, 1, to: 0.8, 0.5), (0.2, 0.4, 0.6, 0.3))
        same(b.resized(corner: 0, 0, to: 0.4, 0.5), (0.4, 0.5, 0.2, 0.1))
        XCTAssertGreaterThan(b.resized(corner: 0, 0, to: 2, 2).height, 0.039)
        // What is drawn on the picture stays on it while it is zoomed.
        var t = Timeline(), z = Layer(.zoom, start: 1, end: 2)
        (z.amount, z.x, z.y) = (2, 1, 0.5)
        t.addLayer(z)
        let v = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(LayerOnPicture.zoomed(v, t, at: 1.5), CGRect(x: -100, y: -50, width: 200, height: 200))
        XCTAssertEqual(LayerOnPicture.zoomed(v, t, at: 3), v)
    }

    /// Pictures of the Cutting room with layers when LAYER_UI names a folder.
    @MainActor
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["LAYER_UI"] else { throw XCTSkip("no LAYER_UI") }
        _ = NSApplication.shared
        let model = AppModel.shared
        UserDefaults.standard.set("transcript", forKey: "editPanel")
        defer { UserDefaults.standard.removeObject(forKey: "editPanel"); model.edit = nil; model.room = .record }
        let tall = try await take(1), wide = try await take(2, wide: true), many = try await take(3, extra: 22)
        for (name, item, size, pick, tab) in [
            ("tall-caption", tall, CGSize(width: 1440, height: 900), "caption-8.0", "transcript"), ("tall-none", tall, CGSize(width: 1440, height: 900), "", "cuts"),
            ("tall-zoom", tall, CGSize(width: 1180, height: 760), "zoom-2.0", "transcript"), ("wide-graphic", wide, CGSize(width: 1440, height: 900), "graphic-18.0", "transcript"),
            ("missing", tall, CGSize(width: 1440, height: 900), "broll-11.5", "transcript"), ("many", many, CGSize(width: 1440, height: 900), "x9", "transcript"), ("small", tall, Fit.smallest, "caption-8.0", "transcript"), ("small-none", tall, Fit.smallest, "", "transcript"),
        ] as [(String, TakeItem, CGSize, String, String)] {
            let e = try await open(item)
            UserDefaults.standard.set(tab, forKey: "editPanel")
            for _ in 0..<60 { if case .ready = e.words { break }; try await Task.sleep(for: .milliseconds(50)) }
            e.seek(8.5)
            if !pick.isEmpty { e.selectLayer(pick) }
            model.edit = e
            model.room = .cutting
            let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
            let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
            XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, name)
            XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, name)
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("ui-\(name).png"))
            window.close()
            model.edit = nil
            e.close()
        }
    }
}
