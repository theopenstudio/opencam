import AppKit
import AVFoundation
@testable import Recorder
import SwiftUI
import XCTest

/// Moving the parts of the editor with made-up mouse moves, in a window that is never on the screen.
@MainActor
final class TileUITests: XCTestCase {
    private var dir: URL!
    private var edit: EditorModel!
    private var window: NSWindow!
    private var host: NSView!
    private let size = CGSize(width: 1440, height: 900)
    private let keys = [EditorColumns.words, EditorColumns.tall, EditorColumns.panel, "timelineSize", "editTab", EditorTileStore.key(tall: false), EditorTileStore.key(tall: true)]
    private var was: [Any?] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("tile-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        was = keys.map { UserDefaults.standard.object(forKey: $0) }
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        edit = EditorModel(await TakeLibrary.item(try await DrawnTakes.make(dir, 1, title: "Parts", wide: true)))
        for _ in 0..<200 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
        edit.inspector = nil
        AppModel.shared.room = .cutting
        AppModel.shared.edit = edit
        try await open(size)
    }

    override func tearDown() async throws {
        window.close()
        AppModel.shared.edit = nil
        AppModel.shared.room = .record
        edit.close()
        for (k, v) in zip(keys, was) { UserDefaults.standard.set(v, forKey: k) }
        try? FileManager.default.removeItem(at: dir)
    }

    private func open(_ size: CGSize) async throws {
        window?.close()
        let view = FirstMouse(rootView: EditorView(model: .shared, edit: edit).frame(width: size.width, height: size.height).background(.black).environment(\.fit, Fit.of(size)).preferredColorScheme(.dark))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        host = view
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(700))
    }

    private func mouse(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1) async throws {
        window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: p.x, y: size.height - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)))
        try await Task.sleep(for: .milliseconds(40))
    }

    private func drag(_ from: CGPoint, _ to: CGPoint, before drop: () throws -> Void = {}) async throws {
        try await mouse(.leftMouseDown, from)
        for i in 1...4 { try await mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * Double(i) / 4, y: from.y + (to.y - from.y) * Double(i) / 4)) }
        try drop()
        try await mouse(.leftMouseUp, to)
        try await Task.sleep(for: .milliseconds(250))
    }

    private func all<V: NSView>(_ type: V.Type, in view: NSView? = nil) -> [V] {
        let view = view ?? host!
        return ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
    }
    private func player() throws -> NSView { try XCTUnwrap(all(NSView.self).first { $0.layer is AVPlayerLayer }) }
    private func words() throws -> WordsView { try XCTUnwrap(all(WordsView.self).first) }
    /// From the window's top left.
    private func frame(_ v: NSView) -> CGRect { let f = v.convert(v.bounds, to: nil); return CGRect(x: f.minX, y: size.height - f.maxY, width: f.width, height: f.height) }
    private var saved: EditorTiles { EditorTileStore.load(tall: false) }

    /// The tools are at the bottom, the timeline over them: its grip is in the timeline's top edge.
    private func timelineTop() -> Double {
        func height(_ view: some View) -> Double { NSHostingView(rootView: view.frame(width: size.width).fixedSize(horizontal: false, vertical: true)).fittingSize.height }
        return size.height - height(EditorBar(model: .shared, edit: edit)) - Kit.gap - height(EditTimeline(edit: edit))
    }

    func testDraggingAPartMovesItAndNothingStartsAgain() async throws {
        let video = try player(), text = try words(), item = edit.player.currentItem, before = frame(video), storage = text.enclosingScrollView
        edit.seek(3)
        // Typed, and not sent anywhere.
        let field = try XCTUnwrap(all(NSTextField.self).first { $0.placeholderString == "Search" || $0.accessibilityPlaceholderValue() == "Search" } ?? all(NSTextField.self).first)
        window.makeFirstResponder(field)
        (window.firstResponder as? NSTextView)?.insertText("wrong", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(field.stringValue, "wrong")
        edit.player.rate = 1
        let y = timelineTop()
        // Onto the left end of the tools.
        try await drag(CGPoint(x: 41, y: y + 6), CGPoint(x: 60, y: size.height - 40)) {
            XCTAssertEqual(edit.tiling.held?.part, .timeline)
            XCTAssertEqual(edit.tiling.held?.drop, .beside(.tools, leading: true))
        }
        XCTAssertEqual(saved.rows.map(\.tiles), [[.words, .picture, .inspector], [.timeline, .tools]])
        XCTAssertNil(edit.tiling.held)
        XCTAssertTrue(try player() === video, "the same player's view")
        XCTAssertTrue(edit.player.currentItem === item)
        XCTAssertEqual(edit.player.rate, 1, "it plays on")
        edit.player.rate = 0
        XCTAssertGreaterThan(frame(video).height, before.height, "one row less, so the video got bigger")
        XCTAssertTrue(try words() === text)
        XCTAssertTrue(text.enclosingScrollView === storage)
        XCTAssertEqual(field.stringValue, "wrong")
        XCTAssertNotNil(field.window)

        // The words to the right of the picture, by the menu's way.
        let moved = try XCTUnwrap(saved.doing(.right, .words, shown: [.words, .picture, .timeline, .tools]))
        EditorTileStore.save(moved, tall: false)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertGreaterThan(frame(text).minX, frame(video).maxX)
        XCTAssertTrue(try words() === text)
        XCTAssertTrue(try player() === video)
        // And back to how it was.
        EditorTileStore.reset(tall: false)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(frame(video), before)
        XCTAssertTrue(try player() === video)
        XCTAssertEqual(field.stringValue, "wrong")
    }

    func testEscPutsItBack() async throws {
        let y = timelineTop()
        try await drag(CGPoint(x: 41, y: y + 6), CGPoint(x: 60, y: size.height - 40)) {
            XCTAssertNotNil(edit.tiling.held)
            XCTAssertTrue(edit.tiling.cancel())
            XCTAssertFalse(edit.tiling.cancel(), "once")
        }
        XCTAssertNil(edit.tiling.held)
        XCTAssertEqual(saved, .usual(tall: false))
        // The next drag works again.
        try await drag(CGPoint(x: 41, y: y + 6), CGPoint(x: 60, y: size.height - 40))
        XCTAssertNotEqual(saved, .usual(tall: false))
    }

    func testAHandleBetweenRowsAndItsDoubleClick() async throws {
        // Two rows that share the height.
        EditorTileStore.save(EditorTiles(rows: [.init(tiles: [.words, .timeline], even: true), .init(tiles: [.picture, .inspector]), .init(tiles: [.tools])]), tall: false)
        try await Task.sleep(for: .milliseconds(300))
        let video = try player(), top = frame(video).minY, usual = saved
        try await drag(CGPoint(x: size.width / 2, y: top - 6), CGPoint(x: size.width / 2, y: top + 44))
        XCTAssertEqual(frame(video).minY, top + 50, accuracy: 2)
        for n in [1, 2] {
            try await mouse(.leftMouseDown, CGPoint(x: size.width / 2, y: top + 44), clicks: n)
            try await mouse(.leftMouseUp, CGPoint(x: size.width / 2, y: top + 44), clicks: n)
        }
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(saved, usual)
        XCTAssertEqual(frame(video).minY, top, accuracy: 1)
    }

    /// In every layout the menu can make from the usual one, down to the smallest window.
    func testTheVideoKeepsItsShape() async throws {
        let shape = edit.frameSize == .zero ? CGSize(width: 16, height: 9) : edit.frameSize
        edit.inspector = .footage
        for size in [size, Fit.smallest] {
            try await open(size)
            for act in EditorTiles.Act.allCases {
                for part in [EditorPart.picture, .words, .timeline] {
                    guard let t = EditorTiles.usual(tall: false).doing(act, part, shown: Set(EditorPart.allCases)) else { continue }
                    EditorTileStore.save(t, tall: false)
                    try await Task.sleep(for: .milliseconds(60))
                    host.layoutSubtreeIfNeeded()
                    let view = try player(), layer = try XCTUnwrap(view.layer as? AVPlayerLayer), rect = layer.videoRect, why = "\(act) \(part) \(size)"
                    XCTAssertGreaterThan(view.bounds.height, 60, why)
                    XCTAssertGreaterThan(view.bounds.width, 170, why)
                    XCTAssertTrue(view.bounds.insetBy(dx: -1, dy: -1).contains(rect), why)
                    XCTAssertEqual(rect.width / max(rect.height, 1), shape.width / shape.height, accuracy: 0.03, why)
                    let f = view.convert(view.bounds, to: nil)
                    XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1).contains(f), why)
                }
            }
        }
    }

    /// VoiceOver finds every grip, also while none shows, and can do what the menu does.
    func testVoiceOverFindsTheGrips() async throws {
        // SwiftUI makes them once something asks, as VoiceOver does.
        NSApp.perform(Selector(("accessibilitySetValue:forAttribute:")), with: true as NSNumber, with: "AXEnhancedUserInterface")
        defer { NSApp.perform(Selector(("accessibilitySetValue:forAttribute:")), with: false as NSNumber, with: "AXEnhancedUserInterface") }
        try await open(size)
        func find(_ o: NSObject, _ deep: Int = 0) -> [NSObject] {
            guard deep < 40 else { return [] }
            let kids = o.responds(to: Selector(("accessibilityChildren"))) ? o.perform(Selector(("accessibilityChildren")))?.takeUnretainedValue() as? [NSObject] ?? [] : []
            return [o] + kids.flatMap { find($0, deep + 1) }
        }
        func label(_ o: NSObject) -> String? { o.responds(to: Selector(("accessibilityLabel"))) ? o.perform(Selector(("accessibilityLabel")))?.takeUnretainedValue() as? String : nil }
        let found = find(host), labels = found.compactMap(label).filter { $0.hasPrefix("Move ") && $0 != "Move this take to the Trash" }
        XCTAssertGreaterThan(found.count, 20, "SwiftUI gave its elements")
        XCTAssertEqual(Set(labels), ["Move Words", "Move Picture", "Move Timeline", "Move Tools"])
        let grip = try XCTUnwrap(found.first { label($0) == "Move Timeline" })
        let actions = grip.perform(Selector(("accessibilityCustomActions")))?.takeUnretainedValue() as? [NSAccessibilityCustomAction] ?? []
        XCTAssertTrue(Set(["Move Up", "Move Down", "Half", "Small", "Reset Layout"]).isSubset(of: Set(actions.map(\.name))), "\(actions.map(\.name))")
        let down = try XCTUnwrap(actions.first { $0.name == "Move Down" })
        if let handler = down.handler { _ = handler() } else if let target = down.target as? NSObject, let selector = down.selector { target.perform(selector, with: down) }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(saved.rows.map(\.tiles), [[.words, .picture, .inspector], [.tools], [.timeline]])
    }

    func testTheMenusResetPutsItBack() {
        let k = EditorTileStore.key(tall: false)
        EditorTileStore.save(EditorTiles.usual(tall: false).doing(.up, .tools, shown: Set(EditorPart.allCases))!, tall: false)
        UserDefaults.standard.set(1.7, forKey: "timelineSize")
        XCTAssertNotNil(UserDefaults.standard.string(forKey: k))
        EditorTileStore.reset(tall: false)
        XCTAssertNil(UserDefaults.standard.string(forKey: k))
        XCTAssertEqual(UserDefaults.standard.double(forKey: "timelineSize"), 0)
        XCTAssertEqual(saved, .usual(tall: false))
    }
}
