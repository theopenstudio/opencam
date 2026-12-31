import AppKit
import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
import SwiftUI
import XCTest

/// Pictures of the editor's layouts, for a person to look at. Only when TILE_SHOTS names a folder. The window is never on the screen.
@MainActor
final class TileShots: XCTestCase {
    private var dir: URL!
    private var out: URL!
    private var edits: [String: EditorModel] = [:]

    override func setUp() async throws {
        guard let folder = ProcessInfo.processInfo.environment["TILE_SHOTS"] else { throw XCTSkip("no TILE_SHOTS") }
        out = URL(fileURLWithPath: folder)
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("tiles-\(UUID().uuidString)")
        for (n, name) in [(1, "wide"), (2, "tall")] {
            let edit = EditorModel(await TakeLibrary.item(try await DrawnTakes.make(dir, n, title: "Light before lens", wide: name == "wide")))
            for _ in 0..<200 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
            edit.seek(1); edit.markIn(); edit.seek(2.4); edit.markOut()
            edit.seek(9)
            edits[name] = edit
        }
        let library = LibraryModel(find: { FakeFootage.made() }, old: { [] }, patience: 5)
        library.reload()
        await library.settle()
        kept = AppModel.shared.footageRoom
        AppModel.shared.footageRoom = library
        AppModel.shared.room = .cutting
        UserDefaults.standard.set("transcript", forKey: "editTab")
    }
    private var kept: LibraryModel?

    override func tearDown() async throws {
        guard dir != nil else { return }
        let model = AppModel.shared
        model.edit = nil
        model.room = .record
        if let kept { model.footageRoom = kept }
        edits.values.forEach { $0.close() }
        EditorModel.footageStays = false
        UserDefaults.standard.removeObject(forKey: "editTab")
        try? FileManager.default.removeItem(at: dir)
    }

    private func shoot(_ name: String, _ kind: String, _ size: CGSize, footage: Bool = false, wait: Double = 0.8, then: () throws -> Void = {}) async throws {
        let model = AppModel.shared, edit = try XCTUnwrap(edits[kind])
        edit.inspector = footage ? .footage : nil
        model.edit = edit
        let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(wait))
        try then()
        try await Task.sleep(for: .milliseconds(150))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
        window.close()
    }

    static let sizes = [CGSize(width: 1500, height: 920), CGSize(width: 1100, height: 720), Fit.smallest]

    private typealias Row = EditorTiles.Row
    /// Every part at full width, half, a third and small, in as few layouts as it takes.
    static let layouts: [(String, EditorTiles)] = [
        ("halves", EditorTiles(rows: [Row(tiles: [.picture, .words], even: true), Row(tiles: [.inspector, .timeline], even: true), Row(tiles: [.tools])])),
        ("halves2", EditorTiles(rows: [Row(tiles: [.picture, .inspector], even: true), Row(tiles: [.timeline, .tools], even: true), Row(tiles: [.words])])),
        ("thirds", EditorTiles(rows: [Row(tiles: [.words, .picture, .timeline], even: true), Row(tiles: [.inspector, .tools], even: true)])),
        ("thirds2", EditorTiles(rows: [Row(tiles: [.picture, .inspector], even: true), Row(tiles: [.words, .timeline, .tools], even: true)])),
        ("full", EditorTiles(rows: [Row(tiles: [.picture]), Row(tiles: [.words, .inspector], even: true), Row(tiles: [.timeline, .tools])], sizes: [.tools: .small])),
        ("full2", EditorTiles(rows: [Row(tiles: [.inspector]), Row(tiles: [.picture, .tools], even: true), Row(tiles: [.words, .timeline], even: true)])),
        ("small", EditorTiles(rows: [Row(tiles: [.picture, .inspector], even: true), Row(tiles: [.words, .timeline, .tools])], sizes: [.words: .small, .tools: .small, .inspector: .small])),
        ("small2", EditorTiles(rows: [Row(tiles: [.words, .timeline], even: true), Row(tiles: [.picture, .inspector], even: true), Row(tiles: [.tools])], sizes: [.timeline: .small, .picture: .small, .tools: .small])),
        ("low", EditorTiles(rows: [Row(tiles: [.picture, .tools], even: true), Row(tiles: [.timeline, .inspector], even: true), Row(tiles: [.words])], sizes: [.words: .small])),
        ("beside", EditorTiles(rows: [Row(tiles: [.picture, .inspector], even: true), Row(tiles: [.words])], beside: .init(tile: .timeline, leading: true, first: 0, last: 1)).with(.tools)),
        ("beside2", EditorTiles(rows: [Row(tiles: [.words, .inspector]), Row(tiles: [.timeline]), Row(tiles: [.tools])], beside: .init(tile: .picture, leading: true, first: 0, last: 1))),
    ]

    private func with(_ tiles: EditorTiles, _ body: () async throws -> Void) async throws {
        for tall in [false, true] { EditorTileStore.save(tiles, tall: tall) }
        try await body()
        for tall in [false, true] { EditorTileStore.reset(tall: tall) }
    }

    func testEverySize() async throws {
        for (name, tiles) in Self.layouts {
            XCTAssertTrue(tiles.isWhole, name)
            try await with(tiles) {
                try await shoot("\(name)-1400", name.hasSuffix("2") ? "tall" : "wide", CGSize(width: 1400, height: 880), footage: true, wait: 0.4)
                try await shoot("\(name)-800", name.hasSuffix("2") ? "tall" : "wide", Fit.smallest, footage: true, wait: 0.4)
            }
        }
    }

    /// The grips, and a drag that is about to land.
    func testDragging() async throws {
        let size = Self.sizes[0]
        TileGrip.shown = true
        for kind in ["wide", "tall"] { try await shoot("grips-\(kind)", kind, size, footage: true) }
        TileGrip.shown = false
        let edit = try XCTUnwrap(edits["wide"]), tall = try XCTUnwrap(edits["tall"])
        try await shoot("drag-beside", "wide", size) { edit.tiling.move(.timeline, from: .zero, to: CGPoint(x: 40, y: 700), drop: .beside(.tools, leading: true)) }
        _ = edit.tiling.end()
        try await shoot("drag-row", "wide", size) { edit.tiling.move(.words, from: .zero, to: CGPoint(x: 700, y: 560), drop: .beside(.timeline, leading: false)) }
        _ = edit.tiling.end()
        try await shoot("drag-edge", "wide", size) { edit.tiling.move(.picture, from: .zero, to: CGPoint(x: 1170, y: 300), drop: .edge(leading: false, first: 0, last: 2)) }
        _ = edit.tiling.end()
        try await shoot("drag-stays", "tall", size) { tall.tiling.move(.picture, from: .zero, to: CGPoint(x: 200, y: 300), drop: nil) }
        _ = tall.tiling.end()
        try await shoot("drag-small", "wide", Fit.smallest, footage: true) { edit.tiling.move(.words, from: .zero, to: CGPoint(x: 420, y: 330), drop: .beside(.timeline, leading: false)) }
        _ = edit.tiling.end()
    }

    /// The other tabs, a selected layer's settings, and the rows of notes and layers, in a third and small.
    func testTheOtherTabs() async throws {
        let edit = try XCTUnwrap(edits["wide"])
        edit.change("Add") { t in
            var c = Layer(.caption, start: 3, end: 6)
            c.words = "the wrong one"
            t.addLayers([c, Layer(.zoom, start: 7, end: 9)])
            t.addNote(.new(at: 2, x: 0.3, y: 0.3, beside: []))
        }
        let caption = try XCTUnwrap(edit.timeline.layers?.first { $0.kind == .caption })
        let thirds = EditorTiles(rows: [Row(tiles: [.words, .picture, .inspector], even: true), Row(tiles: [.timeline, .tools], even: true)])
        let small = EditorTiles(rows: [Row(tiles: [.picture, .timeline], even: true), Row(tiles: [.words, .inspector], even: true), Row(tiles: [.tools])], sizes: [.words: .small, .inspector: .small])
        for (name, tiles) in [("thirds", thirds), ("small", small)] { for tab in ["cuts", "color", "sound", "room"] {
            UserDefaults.standard.set(tab, forKey: "editTab")
            try await with(tiles) {
                try await shoot("tab-\(tab)-\(name)", "wide", tab == "cuts" ? CGSize(width: 1400, height: 880) : Fit.smallest, wait: 0.4) { edit.selectLayer(caption.id) }
            }
        } }
        UserDefaults.standard.set("transcript", forKey: "editTab")
    }

    func testEditorPanelGuide() async throws {
        let edit = try XCTUnwrap(edits["wide"])
        let size = CGSize(width: 1280, height: 720)
        for (i, tab) in ["transcript", "overlays", "assistant", "recut", "history"].enumerated() {
            edit.openEditorTool(tab)
            try await shoot("panel-\(i)", "wide", size, wait: 0.35)
            let tips = ["Choose an editor tool by name or icon.", "Pick Edit style and timing, then Suggest Notes.", "Describe an edit and approve each action in chat.", "Preview another storyline before applying it.", "Open History to review changes or ungroup repeated edits."]
            let file = out.appendingPathComponent("panel-\(i).png")
            let image = try XCTUnwrap(NSImage(contentsOf: file))
            let canvas = NSImage(size: size)
            canvas.lockFocus()
            image.draw(in: NSRect(x: 50, y: 56, width: 1180, height: 664), from: .zero, operation: .copy, fraction: 1, respectFlipped: false, hints: nil)
            NSColor.black.setFill()
            NSRect(x: 0, y: 0, width: 1280, height: 56).fill()
            let text = NSAttributedString(string: tips[i], attributes: [.font: NSFont.boldSystemFont(ofSize: 24), .foregroundColor: NSColor.white])
            text.draw(at: NSPoint(x: (1280 - text.size().width) / 2, y: 14))
            canvas.unlockFocus()
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(canvas.tiffRepresentation)))
            try bitmap.representation(using: .png, properties: [:])?.write(to: file)
            try await shoot("small-\(i)", "wide", Fit.smallest, wait: 0.25)
        }
    }

    func testAIOverlaysDock() async throws {
        let edit = try XCTUnwrap(edits["wide"])
        let tall = try XCTUnwrap(edits["tall"])
        defer { edit.showOverlays = false; tall.showOverlays = false }
        for take in [edit, tall] {
            take.change("Add note") { $0.addNote(.new(at: 2, x: 0.3, y: 0.3, beside: [])) }
            take.showOverlays = true
        }
        try await shoot("ai-overlays-dock", "wide", Self.sizes[0], footage: true)
        try await shoot("ai-overlays-tall-dock", "tall", Self.sizes[0], footage: true)
        try await shoot("ai-overlays-compact", "wide", Fit.smallest, footage: true)
        try await shoot("ai-overlays-tall-compact", "tall", Fit.smallest, footage: true)
    }

    /// A new take's bar is over the parts, and they share what is left.
    func testUnderTheSavedBar() async throws {
        let model = AppModel.shared, three = EditorTiles(rows: [Row(tiles: [.picture, .words], even: true), Row(tiles: [.inspector, .timeline], even: true), Row(tiles: [.tools])])
        func bar() throws { let t = try XCTUnwrap(edits["wide"]).take; model.savedTake = SavedTake(movie: t.movie, title: t.title, length: 24) }
        defer { model.savedTake = nil }
        for size in [CGSize(width: 1400, height: 880), Fit.smallest] {
            for footage in [false, true] { try bar(); try await shoot("saved-\(Int(size.width))\(footage ? "-footage" : "")", "wide", size, footage: footage) }
            try await with(three) { try bar(); try await shoot("saved-\(Int(size.width))-three", "wide", size, footage: true) }
        }
    }

    func testDefaults() async throws {
        for size in Self.sizes { for kind in ["wide", "tall"] { for footage in [false, true] {
            try await shoot("default-\(kind)-\(Int(size.width))\(footage ? "-footage" : "")", kind, size, footage: footage)
        } } }
    }
}

private extension EditorTiles {
    /// In the last row, last.
    func with(_ part: EditorPart) -> EditorTiles {
        var t = self
        t.rows[t.rows.count - 1].tiles.append(part)
        return t
    }
}
