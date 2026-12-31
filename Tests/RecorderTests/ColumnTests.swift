import AppKit
@testable import Recorder
import SwiftUI
import XCTest

/// The handles between the words, the video and the panel.
@MainActor
final class ColumnTests: XCTestCase {
    private var dir: URL!
    private let keys = [EditorColumns.words, EditorColumns.tall, EditorColumns.panel, "timelineSize"]
    private var was: [Any?] = []

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("columns-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        was = keys.map { UserDefaults.standard.object(forKey: $0) }
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    override func tearDown() async throws {
        for (k, v) in zip(keys, was) { UserDefaults.standard.set(v, forKey: k) }
        EditorModel.footageStays = false
        try? FileManager.default.removeItem(at: dir)
    }

    func testThePanelStaysWithinTheWindow() {
        XCTAssertEqual(ColumnGrip.dragged(from: 300, by: 50, edge: .trailing), 350)
        XCTAssertEqual(ColumnGrip.dragged(from: 300, by: 50, edge: .leading), 250)
        XCTAssertEqual(ColumnGrip.dragged(from: 300, by: 500, edge: .leading), 240)
        XCTAssertNil(EditorColumns.picked(EditorColumns.words))
    }

    /// Made-up mouse moves in a window that is never on the screen.
    func testDraggingTheHandles() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, size = CGSize(width: 1440, height: 900), out = ProcessInfo.processInfo.environment["BROLL_UI"], kept = model.footageRoom
        let library = LibraryModel(find: { FakeFootage.made() }, old: { [] }, patience: 5)
        library.reload()
        await library.settle()
        model.footageRoom = library
        model.room = .cutting
        defer { model.edit = nil; model.room = .record; model.footageRoom = kept }
        for (n, wide) in [(1, true), (2, false)] {
            let movie = try await DrawnTakes.make(dir, n, title: "Sizes", wide: wide), e = EditorModel(await TakeLibrary.item(movie))
            for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
            e.inspector = .footage
            model.edit = e
            defer { e.close() }
            let host = FirstMouse(rootView: EditorView(model: model, edit: e).frame(width: size.width, height: size.height).background(.black).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.alphaValue = 0
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.orderFrontRegardless()
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(1))

            func mouse(_ type: NSEvent.EventType, _ x: Double, y: Double = 300, clicks: Int = 1) async throws {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: size.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)))
                try await Task.sleep(for: .milliseconds(40))
            }
            func drag(_ x: Double, by d: Double) async throws {
                try await mouse(.leftMouseDown, x)
                for i in 1...4 { try await mouse(.leftMouseDragged, x + d * Double(i) / 4) }
                try await mouse(.leftMouseUp, x + d)
                try await Task.sleep(for: .milliseconds(200))
            }
            func shoot(_ name: String) throws {
                guard let out else { return }
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/columns-\(wide ? "wide" : "tall")-\(name).png"))
            }
            func saved(_ key: String) -> Double { EditorColumns.picked(key) ?? 0 }
            UserDefaults.standard.removeObject(forKey: EditorColumns.panel)
            try await Task.sleep(for: .milliseconds(200))
            try shoot("before")
            if wide {
                // 380 of words, then the gap to the picture.
                try await drag(386, by: 100)
                XCTAssertEqual(saved(EditorColumns.words), 480, accuracy: 2)
                // The words tile is the unified side panel. Its handle still resizes it.
                // The old inspector edge is gone and must not save a second width.
                try await drag(size.width - 320 - 6, by: -80)
                XCTAssertEqual(saved(EditorColumns.panel), 0, "there is no separate inspector handle")
                XCTAssertEqual(saved(EditorColumns.words), 480, accuracy: 2, "the unified panel keeps its resized width")
                try shoot("after")
                try await drag(486, by: -400)
                XCTAssertEqual(saved(EditorColumns.words), EditorColumns.least, "not too narrow to use")
                try await mouse(.leftMouseDown, 246)
                try await mouse(.leftMouseUp, 246)
                try await mouse(.leftMouseDown, 246, clicks: 2)
                try await mouse(.leftMouseUp, 246, clicks: 2)
                XCTAssertEqual(saved(EditorColumns.words), 0, "the usual width again")
                // The gap over the timeline.
                let lane = laneTop(model, e, size), y = lane - 6
                try await mouse(.leftMouseDown, 700, y: y)
                for i in 1...4 { try await mouse(.leftMouseDragged, 700, y: y - 15 * Double(i)) }
                try await mouse(.leftMouseUp, 700, y: y - 60)
                try await Task.sleep(for: .milliseconds(200))
                XCTAssertEqual(UserDefaults.standard.double(forKey: "timelineSize"), 1 + 60.0 / 124, accuracy: 0.02, "a taller timeline")
                XCTAssertEqual(laneTop(model, e, size), lane - 60, accuracy: 3, "and the video gives up that much")
                try shoot("timeline")
            } else {
                let usual = 400.0, big = min(max(usual, (size.height - 62 - 56) * 9 / 16), size.width * 0.4)
                try await drag(size.width - big - 6, by: 100)
                XCTAssertEqual(saved(EditorColumns.tall), big - 100, accuracy: 3)
                XCTAssertEqual(saved(EditorColumns.panel), 0, "the tall layout has no separate inspector handle")
                try shoot("after")
            }
            model.edit = nil
        }
    }

    /// Where the timeline starts, from the top of the window: the timeline, a gap and the tools are at its bottom.
    private func laneTop(_ model: AppModel, _ e: EditorModel, _ size: CGSize) -> Double {
        func height(_ view: some View) -> Double { NSHostingView(rootView: view.frame(width: size.width).fixedSize(horizontal: false, vertical: true)).fittingSize.height }
        return size.height - height(EditorBar(model: model, edit: e)) - Kit.gap - height(EditTimeline(edit: e))
    }

    /// The whole editor with Footage open, at the sizes a window has. Pictures when BROLL_UI names a folder.
    func testHandlesAtEverySize() async throws {
        guard let out = ProcessInfo.processInfo.environment["BROLL_UI"] else { throw XCTSkip("no BROLL_UI") }
        _ = NSApplication.shared
        let model = AppModel.shared, kept = model.footageRoom
        let library = LibraryModel(find: { FakeFootage.made() }, old: { [] }, patience: 5)
        library.reload()
        await library.settle()
        model.footageRoom = library
        model.room = .cutting
        defer { model.edit = nil; model.room = .record; model.footageRoom = kept }
        for (n, wide) in [(1, true), (2, false)] {
            let movie = try await DrawnTakes.make(dir, n, title: "Sizes", wide: wide), e = EditorModel(await TakeLibrary.item(movie))
            for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
            e.inspector = .footage
            model.edit = e
            defer { e.close() }
            for size in [CGSize(width: 1728, height: 1080), CGSize(width: 1280, height: 800), CGSize(width: 900, height: 640)] {
                let host = FirstMouse(rootView: EditorView(model: model, edit: e).padding(Kit.edge).frame(width: size.width, height: size.height)
                    .background(WallpaperView(quiet: false)).environment(\.fit, Fit.of(size)).preferredColorScheme(.dark))
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                window.alphaValue = 0
                window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
                window.orderFrontRegardless()
                defer { window.close() }
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(1))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(out)/handles-\(wide ? "wide" : "tall")-\(Int(size.width)).png"))
            }
            model.edit = nil
        }
    }
}
