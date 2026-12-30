import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import Agents
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

/// Hiding a row of the timeline, or one piece of it. Nothing is heard and no window is shown.
final class HideLayerTests: XCTestCase {
    private static let size = CGSize(width: 1280, height: 720)
    private static let ground: [Double] = [60, 90, 140]

    private var dir: URL!
    private var movie: URL { dir.appendingPathComponent("REC_1.mov") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("hide-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func layer(_ kind: Layer.Kind, _ a: Double, _ b: Double, id: String, words: String? = nil, by: String = Layer.you) -> Layer {
        var l = Layer(kind, start: a, end: b, by: by, id: id)
        l.words = words
        return l
    }

    private func sample() -> Timeline {
        var t = Timeline()
        t.layers = [
            layer(.caption, 1, 5, id: "words", words: "hello there my friend"), layer(.caption, 0, 6, id: "banner", words: "Ana Example"),
            layer(.picture, 1, 5, id: "logo"), layer(.zoom, 2, 4, id: "zoom"), layer(.sound, 1, 2, id: "pop"),
        ]
        return t
    }

    func testARowAndOnePiece() {
        var t = sample()
        let captions = Set(t.layers(.caption).map(\.id))
        t.hideLayers(captions, true)
        XCTAssertEqual(t.layers?.filter(\.isHidden).map(\.id), ["words", "banner"])
        XCTAssertEqual(t.layers?.count, 5, "nothing is deleted")
        t.hideLayers(["banner"], false)
        XCTAssertEqual(t.layers?.filter(\.isHidden).map(\.id), ["words"])
        XCTAssertNil(t.layer("banner")?.fields["hidden"], "shown again leaves no trace")
        t.hideLayers(["pop"], true)
        XCTAssertFalse(t.layer("pop")!.isHidden, "a sound has no picture")
        XCTAssertFalse(t.paintOrder(at: 2.5).contains { $0.id == "words" }, "not on the editor's picture")
        t.hideLayers(["zoom"], true)
        let outer = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(LayerOnPicture.zoomed(outer, t, at: 3), outer)
    }

    func testSplitAndCopyKeepIt() {
        var t = sample()
        t.hideLayers(["logo", "words"], true)
        let pieces = [Timeline.Piece(.init(start: 0, end: 6))]
        let half = t.splitLayer("logo", at: 3, pieces: pieces, times: { _ in [] })
        XCTAssertEqual(half.flatMap { t.layer($0)?.isHidden }, true)
        XCTAssertEqual(t.layer("logo")?.isHidden, true)
        XCTAssertEqual(t.joinedLayers.filter { $0.kind == .picture }.count, 1, "both hidden, they are still one")
        t.hideLayers([half!], false)
        XCTAssertEqual(t.joinedLayers.filter { $0.kind == .picture }.count, 2, "one hidden and one not are two")
        let second = t.splitCaption("words", before: 2, at: 3)!.second
        XCTAssertEqual(t.layer(second)?.isHidden, true)
        let copy = t.duplicateLayer("words", in: 6)!
        XCTAssertEqual(t.layer(copy)?.isHidden, true)
        let other = t.duplicateLayer("banner", in: 6)!
        XCTAssertEqual(t.layer(other)?.isHidden, false)
    }

    /// Saved with the take, in the file beside it, and back after an older version dropped the layers. A take without the field opens as before.
    func testSavedAndOlderFiles() throws {
        var t = sample()
        t.hideLayers(["banner"], true)
        try Data([0]).write(to: movie)
        try Edit(timeline: t).save(for: movie)
        XCTAssertEqual(try Edit.load(for: movie).timeline?.layers, t.layers)
        XCTAssertEqual(LayersFile.read(for: movie)?.layers.filter(\.isHidden).map(\.id), ["banner"])
        let old = #"{"kind":"caption","id":"a","start":1,"end":2,"text":"x","shine":3}"#
        var l = try JSONDecoder().decode(Layer.self, from: Data(old.utf8))
        XCTAssertFalse(l.isHidden)
        l.isHidden = true
        let back = try JSONDecoder().decode(Layer.self, from: JSONEncoder().encode(l))
        XCTAssertTrue(back.isHidden)
        XCTAssertEqual(back.fields["shine"], .number(3), "what it doesn't know stays")
    }

    func testAgentToolsSeeItSetItAndKeepIt() throws {
        var t = sample()
        t.layers = [layer(.caption, 1, 2, id: "c", words: "one", by: "job-1")]
        t.hideLayers(["c"], true)
        let listed = try LayerReader.list(t, length: 6)
        XCTAssertEqual((listed["layers"] as? [[String: Any]])?.first?["hidden"] as? Bool, true)
        func read(_ more: [String: Any], kind: String = "caption") throws -> [Layer] {
            var one: [String: Any] = ["id": "c", "kind": kind, "start": 1, "end": 2, "text": "one"]
            for (k, v) in more { one[k] = v }
            return try LayerReader.layers([one], job: "job-1", length: 6, near: movie)
        }
        func put(_ layers: [Layer]) -> Bool? {
            var now = t
            _ = AgentNote.LayerChange(job: "job-1", layers: layers).put(in: &now, length: 6)
            return now.layer("c")?.isHidden
        }
        XCTAssertEqual(put(try read([:])), true, "sent again without saying, it stays hidden")
        XCTAssertEqual(put(try read(["hidden": false])), false)
        t.hideLayers(["c"], false)
        XCTAssertEqual(put(try read(["hidden": true])), true)
        XCTAssertThrowsError(try read(["hidden": 1]))
        XCTAssertThrowsError(try read(["hidden": "yes"]))
    }

    @MainActor
    func testTheEditorOneUndoEach() async throws {
        let item = try await take(), e = try await open(item)
        defer { e.close() }
        let was = e.timeline.layers
        e.hideRow(.caption, true)
        XCTAssertTrue(e.timeline.layers(.caption).allSatisfy(\.isHidden))
        XCTAssertFalse(e.timeline.layers(.picture).contains(where: \.isHidden))
        XCTAssertEqual(try Edit.load(for: item.movie).timeline?.layers(.caption).filter(\.isHidden).count, 3, "saved")
        XCTAssertEqual(e.undo(), "Hide Captions")
        XCTAssertEqual(e.timeline.layers, was)
        let one = try XCTUnwrap(e.timeline.layers(.picture).first).id
        e.hideLayer(one, true)
        e.selectLayer(one)
        XCTAssertEqual(e.selection, .layer(one), "a hidden one can still be selected")
        e.moveLayer(one, to: 2)
        XCTAssertEqual(e.timeline.layer(one)?.start, 2, "and moved")
        XCTAssertEqual(e.timeline.layer(one)?.isHidden, true)
        XCTAssertEqual(e.undo(), "Move Picture")
        XCTAssertEqual(e.undo(), "Hide Picture")
        XCTAssertEqual(e.timeline.layers, was)
        let chips = LayerChips.plan([layer(.caption, 1, 2, id: "x", words: "a")], [Word(text: "a", start: 1, end: 2)], selected: nil)
        XCTAssertEqual(chips[0]?.first?.off, false)
    }

    /// An exported video, made up: a banner and a caption that are really gone when hidden, and back when shown.
    func testTheExportedVideo() async throws {
        let g = Self.ground.map { UInt8($0) }, flat = LayerRenderTests.buffer(Self.size) { _, _ in (g[0], g[1], g[2], 255) }
        try await LayerRenderTests.movie(movie, size: Self.size, codec: .hevc, seconds: 3) { _ in flat }
        try LayerRenderTests.tone(dir.appendingPathComponent("REC_1.WAV"), seconds: 3, level: 0.001)
        var caption = layer(.caption, 0.2, 2.8, id: "caption", words: "MMMMMMMM"), banner = layer(.caption, 0.2, 2.8, id: "banner", words: "WWWWWWWW")
        caption.box = .init(x: 0.05, y: 0.05, width: 0.9, height: 0.25)
        banner.box = .init(x: 0.05, y: 0.7, width: 0.9, height: 0.25)
        caption.style = "Clean"
        banner.style = "Big"
        var t = Timeline()
        t.layers = [caption, banner]

        /// How many pixels of a band of the exported frame at 1.5s are not the flat ground.
        func written(_ t: Timeline) async throws -> (top: Int, bottom: Int) {
            var media = try await EditMedia.open(movie: movie, wav: dir.appendingPathComponent("REC_1.WAV"))
            await media.openLayers(t, original: true)
            let session = try ExportKind.hevc.session(media, t)
            await session.export()
            XCTAssertEqual(session.status, .completed, String(describing: session.error))
            let url = try XCTUnwrap(session.outputURL)
            defer { try? FileManager.default.removeItem(at: url) }
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
            let image = try await maker.image(at: EditMedia.time(1.5)).image
            if let to = ProcessInfo.processInfo.environment["HIDE_FRAMES"] {
                let name = (t.layers ?? []).filter(\.isHidden).map(\.id).joined(separator: "-")
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: to).appendingPathComponent("frame-\(name.isEmpty ? "shown" : "no-" + name).png"))
            }
            let rep = NSBitmapImageRep(cgImage: image)
            func off(_ rows: Range<Double>) -> Int {
                var n = 0
                for y in stride(from: Int(rows.lowerBound * Double(rep.pixelsHigh)), to: Int(rows.upperBound * Double(rep.pixelsHigh)), by: 4) {
                    for x in stride(from: 0, to: rep.pixelsWide, by: 4) {
                        guard let c = rep.colorAt(x: x, y: y) else { continue }
                        if c.redComponent > 0.85, c.greenComponent > 0.85, c.blueComponent > 0.85 { n += 1 }
                    }
                }
                return n
            }
            return (off(0.05..<0.3), off(0.7..<0.95))
        }

        let shown = try await written(t)
        XCTAssertGreaterThan(shown.top, 50)
        XCTAssertGreaterThan(shown.bottom, 50)
        t.hideLayers(["caption"], true)
        let noCaption = try await written(t)
        XCTAssertEqual(noCaption.top, 0, "the hidden caption is really gone")
        XCTAssertGreaterThan(noCaption.bottom, 50)
        t.hideLayers(["banner"], true)
        // The raw package keeps both, and says they are hidden.
        let media = try await EditMedia.open(movie: movie, wav: dir.appendingPathComponent("REC_1.WAV"))
        let folder = try XCTUnwrap(media.raw(t, name: "REC_1", title: "REC_1", fileTitle: nil, words: nil, kit: .standard)).write(in: dir.appendingPathComponent("raw"))
        let list = try JSONDecoder().decode(RawPackage.CutList.self, from: Data(contentsOf: folder.appendingPathComponent("cuts.json")))
        XCTAssertEqual(list.edit.layers?.map(\.isHidden), [true, true])
        let none = try await written(t)
        XCTAssertEqual(none.top + none.bottom, 0, "and the banner")
        t.hideLayers(["caption", "banner"], false)
        let back = try await written(t)
        XCTAssertGreaterThan(back.top, 50, "and both come back")
        XCTAssertGreaterThan(back.bottom, 50)
    }

    /// A hidden layer whose file is gone and gives no sound doesn't hold an export up.
    func testAHiddenMissingFileDoesNotStopAnExport() async throws {
        let flat = LayerRenderTests.buffer(Self.size) { _, _ in (10, 10, 10, 255) }
        try await LayerRenderTests.movie(movie, size: Self.size, codec: .hevc, seconds: 2) { _ in flat }
        var gone = layer(.picture, 0, 1, id: "gone")
        gone.asset = .init(job: "j1", file: "gone.png")
        var t = Timeline()
        t.layers = [gone]
        var media = try await EditMedia.open(movie: movie, wav: nil)
        await media.openLayers(t, original: true)
        XCTAssertEqual(media.layerProblems(t).count, 1)
        t.hideLayers(["gone"], true)
        XCTAssertEqual(media.layerProblems(t), [])
        XCTAssertNoThrow(try ExportKind.hevc.session(media, t))
    }

    // MARK: A made-up take from a call

    /// Captions, a banner and a name shown live, a logo and a sound.
    @MainActor
    private func take() async throws -> TakeItem {
        let movie = try await DrawnTakes.make(dir, 1, title: "Call with a made-up guest", wide: true)
        let wav = movie.deletingPathExtension().appendingPathExtension("WAV"), small = movie.deletingPathExtension().appendingPathExtension("wav")
        let said = Transcript.saved(for: small) ?? []
        try FileManager.default.moveItem(at: small, to: wav)
        Transcript.save(said, for: wav)
        for url in [small, wav] { let cache = Transcript.cache(for: url); addTeardownBlock { try? FileManager.default.removeItem(at: cache) } }
        var banner = layer(.caption, 1, 9, id: "banner", words: "Ana Example, made-up guest"), one = layer(.caption, 9.5, 13, id: "one", words: "the wrong one"), two = layer(.caption, 14, 18, id: "two", words: "the light matters more")
        (banner.style, one.style, two.style) = ("Clean", "Big", "Big")
        banner.box = .init(x: 0.05, y: 0.78, width: 0.6, height: 0.14)
        (one.box, two.box) = (.init(x: 0.08, y: 0.62, width: 0.84, height: 0.12), .init(x: 0.08, y: 0.62, width: 0.84, height: 0.12))
        var logo = layer(.picture, 3, 16, id: "logo")
        logo.name = "Logo"
        logo.box = .init(x: 0.82, y: 0.06, width: 0.12, height: 0.12)
        let assets = try XCTUnwrap(Layer.assets(job: Layer.you, near: movie))
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let drawn = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try drawn.representation(using: .png, properties: [:])?.write(to: assets.appendingPathComponent("logo.png"))
        _ = try SoundFixture.wav((0..<24000).map { Float(0.3 * sin(Double($0) / 10)) }, in: assets, name: "pop.wav")
        logo.asset = .init(job: Layer.you, file: "logo.png")
        var pop = layer(.sound, 4, 5, id: "pop")
        pop.asset = .init(job: Layer.you, file: "pop.wav")
        pop.name = "Pop"
        var t = Timeline()
        t.layers = [banner, one, two, logo, layer(.zoom, 11, 14, id: "zoom"), pop]
        var edit = try Edit.load(for: movie)
        edit.timeline = t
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

    /// Pictures of the Cutting room with things hidden when HIDE_UI names a folder. Drawn off screen.
    @MainActor
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["HIDE_UI"] else { throw XCTSkip("no HIDE_UI") }
        _ = NSApplication.shared
        let model = AppModel.shared
        UserDefaults.standard.set("transcript", forKey: "editPanel")
        defer { UserDefaults.standard.removeObject(forKey: "editPanel"); model.edit = nil; model.room = .record }
        let item = try await take()
        func picture(_ view: some View, _ size: CGSize, _ name: String) async throws {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
            window.close()
        }
        for (name, size, pick, rows, pieces) in [
            ("1.142-1-everything-shown", CGSize(width: 1440, height: 900), "", [], []),
            ("1.142-2-captions-row-hidden", CGSize(width: 1440, height: 900), "", [Layer.Kind.caption], []),
            ("1.142-3-one-hidden-piece-selected", CGSize(width: 1440, height: 900), "banner", [], ["banner", "logo"]),
            ("1.142-4-small-window-rows-hidden", Fit.smallest, "", [Layer.Kind.caption, .picture], []),
        ] as [(String, CGSize, String, [Layer.Kind], [String])] {
            let e = try await open(item)
            for _ in 0..<60 { if case .ready = e.words { break }; try await Task.sleep(for: .milliseconds(50)) }
            for kind in rows { e.hideRow(kind, true) }
            for id in pieces { e.hideLayer(id, true) }
            e.seek(4)
            if !pick.isEmpty { e.selectLayer(pick); e.seek(4) }
            model.edit = e
            model.room = .cutting
            try await picture(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)), size, name)
            while e.undo() != nil {}
            model.edit = nil
            e.close()
        }
        // The names of the rows as they look under the mouse, at full width and as dots.
        let e = try await open(item)
        defer { e.close() }
        e.hideRow(.picture, true)
        let names = HStack(alignment: .top, spacing: 30) {
            ForEach([false, true], id: \.self) { slim in
                VStack(alignment: .leading, spacing: 3) {
                    LayerRowName(edit: e, kind: .caption, slim: slim, size: 12, height: 22, hovered: true)
                    LayerRowName(edit: e, kind: .picture, slim: slim, size: 12, height: 22)
                    LayerRowName(edit: e, kind: .zoom, slim: slim, size: 12, height: 22)
                }
                .frame(width: slim ? EditTimeline.iconsWidth : 140)
            }
        }
        .padding(16)
        try await picture(names.scaleEffect(2.5).frame(width: 620, height: 260).background(Color.black.opacity(0.85)), CGSize(width: 620, height: 260), "1.142-5-row-names-under-the-mouse")
    }
}
