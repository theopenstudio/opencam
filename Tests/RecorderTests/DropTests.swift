import AppKit
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
import SwiftUI
@testable import Transcription
import XCTest

/// Files dropped beside, on and under the picture, and the project's assets.
@MainActor
final class DropTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        EditorModel.footageStays = false
    }

    override func tearDown() async throws {
        EditorModel.footageStays = false
        try? FileManager.default.removeItem(at: dir)
    }

    private func open(wide: Bool = true) async throws -> EditorModel {
        let movie = try await DrawnTakes.make(dir, 1, title: "Drop", wide: wide)
        let cache = Transcript.cache(for: movie.deletingPathExtension().appendingPathExtension("WAV"))
        addTeardownBlock { try? FileManager.default.removeItem(at: cache) }
        let e = EditorModel(await TakeLibrary.item(movie))
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func png(_ name: String, _ w: Int = 400, _ h: Int = 200, _ color: NSColor = .systemTeal) throws -> URL {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        NSGraphicsContext.restoreGraphicsState()
        let url = dir.appendingPathComponent(name)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    // MARK: The folder

    func testTheSameFileIsKeptOnce() throws {
        let movie = dir.appendingPathComponent("P.ftc/media/REC_1.mov"), a = try png("Logo.png"), b = try png("Other name.png"), c = try png("sub.png", 400, 200, .red)
        let first = try ProjectAssets.add(a, for: movie)
        XCTAssertEqual(first.url.deletingLastPathComponent().path, dir.appendingPathComponent("P.ftc/assets").path)
        XCTAssertEqual(first.name, "Logo")
        XCTAssertEqual(try ProjectAssets.add(a, for: movie), first)
        XCTAssertEqual(try ProjectAssets.add(b, for: movie).file, first.file, "the same picture under another name")
        XCTAssertEqual(try ProjectAssets.add(first.url, for: movie).file, first.file, "dragged out of the panel")
        // Another picture with a name that is taken.
        let again = dir.appendingPathComponent("more"), twin = again.appendingPathComponent("Logo.png")
        try FileManager.default.createDirectory(at: again, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: c, to: twin)
        XCTAssertNotEqual(try ProjectAssets.add(twin, for: movie).file, first.file)
        XCTAssertEqual(ProjectAssets.list(for: movie).count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path), "the original stays")
        XCTAssertNotNil(Layer.find(first.asset, near: movie))
        XCTAssertNotNil(Layer.find(first.asset, near: dir.appendingPathComponent("Q.ftc/media/REC_1.mov")), "the take was moved to another project")
        XCTAssertNil(ProjectAssets.kind(URL(fileURLWithPath: "/a.pdf")))
    }

    func testTenSecondsShowWhateverIsCut() {
        var t = Timeline()
        let whole = [Timeline.Piece(.init(start: 0, end: 60))]
        XCTAssertEqual(t.place(for: 10, from: 5, whole), .init(start: 5, end: 15))
        XCTAssertEqual(t.place(for: 10, from: 55, whole), .init(start: 55, end: 60), "up to the end")
        XCTAssertEqual(t.place(for: 10, from: 60, whole), .init(start: 50, end: 60), "at the end it would not show at all")
        let cut = [Timeline.Piece(.init(start: 0, end: 10)), .init(.init(start: 20, end: 40))]
        XCTAssertEqual(t.place(for: 10, from: 5, cut), .init(start: 5, end: 25))
        XCTAssertEqual(t.place(for: 10, from: 15, cut), .init(start: 20, end: 30), "dropped on a cut")
        XCTAssertEqual(t.place(for: 25, from: 50, cut), .init(start: 5, end: 40), "the end of the take was cut")
        t.layers = [Layer(.picture, start: 5, end: 25)]
        XCTAssertEqual(t.layerRuns(cut).reduce(0) { $0 + $1.length }, 10, accuracy: 0.001)
    }

    // MARK: The editor

    func testAPictureDroppedOnThePicture() async throws {
        let e = try await open()
        defer { e.close() }
        e.seek(3)
        let at = e.head.recorded
        await e.drop([try png("Logo.png")], at: .picture(x: 0.9, y: 0.5))
        let l = try XCTUnwrap(e.timeline.layers?.first)
        XCTAssertEqual(l.kind, .picture)
        XCTAssertEqual(l.start, at, accuracy: 0.05)
        XCTAssertEqual(l.length, 10, accuracy: 0.01)
        XCTAssertEqual(l.box.x + l.box.width, 1, accuracy: 0.001, "whole inside the picture")
        XCTAssertEqual(l.box.y + l.box.height / 2, 0.5, accuracy: 0.001)
        XCTAssertEqual(l.box.width * e.frameSize.width / (l.box.height * e.frameSize.height), 2, accuracy: 0.01, "in its own shape")
        XCTAssertEqual(e.selection, .layer(l.id), "its handles show")
        XCTAssertEqual(e.assets.map(\.item.name), ["Logo"])
        for _ in 0..<100 where e.media?.layerMedia(l) == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(e.missing(l))
        XCTAssertNotNil(e.media?.layerMedia(l))
        XCTAssertEqual(try Edit.load(for: e.take.movie).timeline?.layers?.count, 1, "saved")
        XCTAssertEqual(e.undo(), "Add Picture")
        XCTAssertTrue((e.timeline.layers ?? []).isEmpty)
        XCTAssertEqual(e.assets.count, 1, "it stays in the assets")
    }

    func testAVideoAndSeveralFilesOnTheTimeline() async throws {
        let e = try await open()
        defer { e.close() }
        var told: [String] = []
        e.onSay = { told.append($0) }
        let clips = dir.appendingPathComponent("clips"), clip = try await DrawnTakes.make(clips, 2, title: "Clip", wide: false, seconds: 4)
        await e.drop([clip], at: .time(6))
        let l = try XCTUnwrap(e.timeline.layers?.first)
        XCTAssertEqual([l.kind, .broll], [.broll, l.kind])
        XCTAssertEqual(l.start, 6, accuracy: 0.001)
        XCTAssertEqual(l.length, 4, accuracy: 0.1)
        XCTAssertEqual(l.box, .whole)
        XCTAssertEqual(l.volume, 0, "the voice goes on alone")
        e.undo()
        let text = dir.appendingPathComponent("notes.txt")
        try Data("x".utf8).write(to: text)
        await e.drop([try png("A.png"), try png("B.png", 100, 300, .red), text], at: .time(2))
        XCTAssertEqual(e.timeline.layers?.map { $0.start.rounded() }, [2, 12])
        XCTAssertTrue(told.contains { $0.contains("left out") })
        XCTAssertEqual(e.undo(), "Add 2 Layers")
        XCTAssertTrue((e.timeline.layers ?? []).isEmpty)
        await e.drop([text], at: .playhead)
        XCTAssertTrue((e.timeline.layers ?? []).isEmpty)
        XCTAssertTrue(told.last?.contains("OpenCam takes") == true)
        XCTAssertEqual(e.assets.count, 3)
    }

    func testAClipFromTheLibraryKeepsItsId() async throws {
        let e = try await open()
        defer { e.close() }
        await e.lay(Cover(.library("clip-1"), name: "Road", length: 5), at: .picture(x: 0.5, y: 0.5))
        XCTAssertEqual(e.timeline.layers?.map(\.clip), ["clip-1"])
        XCTAssertEqual(e.timeline.layers?.first?.length ?? 0, 5, accuracy: 0.01)
        XCTAssertTrue(e.assets.isEmpty, "nothing is copied")
    }

    func testThePanelStaysOpen() async throws {
        let e = try await open()
        e.toggleFootage()
        XCTAssertEqual(e.inspector, .footage)
        await e.drop([try png("A.png")], at: .playhead)
        XCTAssertEqual(e.inspector, .footage, "for the next one")
        e.selection = nil
        e.selectLayer(try XCTUnwrap(e.timeline.layers?.first).id)
        XCTAssertEqual(e.inspector, .layers, "a click shows its settings")
        e.clearSelection()
        XCTAssertEqual(e.inspector, .footage, "and it comes back")
        e.close()
        let next = EditorModel(e.take)
        XCTAssertEqual(next.inspector, .footage, "remembered")
        next.toggleFootage()
        next.close()
        XCTAssertFalse(EditorModel.footageStays)
    }

    // MARK: A made-up drag over the editor, in a window that is never on the screen.
    // Not the whole window: that starts the camera, which a test can't do.

    func testADragReachesThePictureTheTimelineAndThePanel() async throws {
        _ = NSApplication.shared
        let e = try await open(), model = AppModel.shared, size = CGSize(width: 1440, height: 900), out = ProcessInfo.processInfo.environment["BROLL_UI"]
        e.toggleFootage()
        model.edit = e
        model.room = .cutting
        defer { model.edit = nil; model.room = .record; e.close() }
        let host = NSHostingView(rootView: EditorView(model: model, edit: e).padding(Kit.edge).frame(width: size.width, height: size.height)
            .background(.black).dropDestination(for: URL.self) { urls, _ in model.dropped(urls); return true }.preferredColorScheme(.dark))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))

        func drop(_ url: URL, x: Double, y: Double) async throws {
            let board = NSPasteboard(name: .init("drop-\(UUID().uuidString)"))
            defer { board.releaseGlobally() }
            board.clearContents()
            board.writeObjects([url as NSURL])
            let drag = MadeUpDrag(board, NSPoint(x: x, y: size.height - y), window)
            // The topmost view there that takes files. SwiftUI puts one of its own over each place, which a click never finds.
            func takers(_ v: NSView) -> [NSView] {
                (v.registeredDraggedTypes.contains(.init("public.data")) && v.convert(v.bounds, to: nil).contains(drag.draggingLocation) ? [v] : []) + v.subviews.flatMap(takers)
            }
            let view = takers(host).last
            let target = try XCTUnwrap(view, "nothing takes a file at \(x), \(y)")
            _ = target.draggingEntered(drag)
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertEqual(target.draggingUpdated(drag), .copy, "at \(x), \(y)")
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertTrue(target.prepareForDragOperation(drag))
            XCTAssertTrue(target.performDragOperation(drag))
            target.concludeDragOperation(drag)
            let before = (e.assets.count, e.timeline.layers?.count ?? 0)
            for _ in 0..<60 where (e.assets.count, e.timeline.layers?.count ?? 0) == before || e.copying > 0 { try await Task.sleep(for: .milliseconds(50)) }
        }
        func shoot(_ name: String) throws {
            guard let out else { return }
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/drop-\(name).png"))
        }
        try shoot("before")
        try await drop(try png("On the picture.png"), x: 800, y: 300)
        let one = try XCTUnwrap(e.timeline.layers?.first)
        XCTAssertLessThan(one.box.x, 1)
        XCTAssertNotEqual(one.box, .whole)
        try await Task.sleep(for: .seconds(1))
        try shoot("picture")
        try await drop(try png("On the timeline.png", 200, 200, .orange), x: 800, y: 700)
        XCTAssertEqual(e.timeline.layers?.count, 2)
        XCTAssertGreaterThan(e.timeline.layers?.last?.start ?? 0, 3, "where it was dropped")
        e.openFootage()
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        try await drop(try png("In the panel.png", 300, 300, .purple), x: 200, y: 400)
        XCTAssertEqual(e.timeline.layers?.count, 2, "only kept")
        XCTAssertEqual(e.assets.count, 3)
        XCTAssertFalse(model.showTakes, "the window didn't make a take of it")
        try await Task.sleep(for: .seconds(1))
        try shoot("all")
    }

    // MARK: Room for all of it

    func testTheSidePanelFolds() async throws {
        _ = NSApplication.shared
        let key = Sidebar.foldedKey, was = UserDefaults.standard.object(forKey: key), model = AppModel.shared
        defer { UserDefaults.standard.set(was, forKey: key) }
        func width(_ tight: Bool, _ tip: SideTip? = nil, _ name: String? = nil) async throws -> Double {
            let side = Sidebar(model: model, library: model.library, footage: model.footageRoom, jobs: model.jobs, content: model.content, tight: tight, tip: tip)
            let host = NSHostingView(rootView: side.frame(height: 800).foregroundStyle(.white).preferredColorScheme(.dark))
            let wide = host.fittingSize.width
            if let name, let out = ProcessInfo.processInfo.environment["BROLL_UI"] {
                let view = NSHostingView(rootView: side.frame(width: 340, height: 800, alignment: .leading).foregroundStyle(.white).background(.gray).preferredColorScheme(.dark))
                view.frame = NSRect(x: 0, y: 0, width: 340, height: 800)
                let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = view
                defer { window.close() }
                try await Task.sleep(for: .milliseconds(400))
                let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/side-\(name).png"))
            }
            return wide
        }
        UserDefaults.standard.set(false, forKey: key)
        let open = try await width(false, nil, "open"), small = try await width(true, nil, "tight")
        XCTAssertEqual(open, 226)
        XCTAssertEqual(small, 76, "a small window")
        UserDefaults.standard.set(true, forKey: key)
        let folded = try await width(false, SideTip(name: "Cutting room", count: 12, y: 190), "folded")
        XCTAssertEqual(folded, 76, "the name beside it takes no room")
    }
}

final class MadeUpDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard, draggingLocation: NSPoint
    weak var draggingDestinationWindow: NSWindow?
    init(_ board: NSPasteboard, _ at: NSPoint, _ window: NSWindow) { (draggingPasteboard, draggingLocation, draggingDestinationWindow) = (board, at, window) }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    let draggingSequenceNumber = Int.random(in: 1...1_000_000)
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
