import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render

/// A note's box: how big it gets, making it smaller, and dragging it, with real mouse events. No window is seen and nothing is played.
@MainActor
final class NoteBoxTests: XCTestCase {
    private static let long = "Here go find some meme from a movie, from somewhere, of a guy: a short clip you could take from YouTube. I don't care where, I don't know, one of those actors that's freaking out over going to see a girl, freaking out over talking to her: \"What do I say? What do I do?\" One of those: a guy freaking out over talking to a girl. Think about all your sitcoms, process them, all the options, and think of the one that expresses it the best in like 5 seconds. LAST"
    private let size = CGSize(width: 960, height: 540)
    private var v: CGRect { CGRect(origin: .zero, size: size) }

    private func open() async throws -> (EditorModel, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), url = dir.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        let w = ScreenWriter(url: url)
        for i in 0..<90 {
            w.append(out!, at: CMTime(seconds: Double(i) / 30, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(5))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: 3) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
        try Package.create(dir.appendingPathComponent("Test.ftc"))
        let edit = EditorModel(await TakeLibrary.item(url))
        try await Task.sleep(for: .seconds(2))
        edit.seek(1)
        return (edit, dir)
    }

    private func window(_ view: some View) async throws -> NSWindow {
        let host = FirstMouse(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
        host.frame = v
        let window = KeyWindow(contentRect: v, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(600))
        return window
    }

    private func mouse(_ window: NSWindow, _ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1) async throws {
        NSApp.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: p.x, y: size.height - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)))
        try await Task.sleep(for: .milliseconds(40))
    }

    func testNoteBarContextMenus() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(edit.player.isMuted)
        edit.addNote()
        edit.finishNote("Map")
        let first = try XCTUnwrap(edit.selectedNote)
        edit.addNote()
        edit.finishNote("Trail")
        let second = try XCTUnwrap(edit.selectedNote)
        let timeline = EditTimeline(edit: edit)
        let w = try await window(timeline.background(Color.black))
        defer { w.close() }
        func surface(_ view: NSView) -> NSView? {
            if view is MenuSurface.Plane { return view }
            for child in view.subviews {
                if let found = surface(child) { return found }
            }
            return nil
        }
        let host = try XCTUnwrap(w.contentView)
        let plane = try XCTUnwrap(surface(host))
        func menu(_ fraction: Double, _ y: CGFloat) async throws -> NSMenu {
            let at = plane.convert(CGPoint(x: plane.bounds.width * fraction, y: y), to: nil)
            (w as? KeyWindow)?.simulated = at
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            timeline.hover(CGPoint(x: plane.bounds.width * fraction, y: plane.bounds.height - y), plane.bounds.width, keys: [])
            try await Task.sleep(for: .milliseconds(100))
            let m = try XCTUnwrap(host.menu(for: event))
            return m
        }
        try shot(w, "notes-timeline")
        let empty = try await menu(0.1, 10)
        XCTAssertNil(empty.item(withTitle: "Edit Text"))
        try await Task.sleep(for: .milliseconds(250))
        for (y, n) in [(30.0, first), (10.0, second)] {
            let m = try await menu(0.7, y)
            XCTAssertEqual(m.items.first?.title, "Add Another Note Here")
            let i = try XCTUnwrap(m.items.firstIndex { $0.title == "Edit Text" })
            m.performActionForItem(at: i)
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertEqual(edit.typing?.id, n.id)
            edit.cancelNote()
            try await Task.sleep(for: .milliseconds(150))
        }
        let add = try await menu(0.7, 30)
        (w as? KeyWindow)?.simulated = .zero
        add.performActionForItem(at: 0)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(try XCTUnwrap(edit.typing).start, edit.length * 0.7, accuracy: 0.01)
        XCTAssertTrue(edit.typingNew)
        edit.cancelNote()
        XCTAssertEqual(edit.timeline.notes, [first, second])
    }

    func testOverlappingPreviewClicks() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(edit.player.isMuted)
        edit.addNote(x: 0.25, y: 0.35)
        edit.finishNote("Show the map")
        let first = try XCTUnwrap(edit.selectedNote)
        let caption = Caption()
        let location = MenuLocation()
        let preview = LinearGradient(colors: [Color(hex: 0x183954), Color(hex: 0x573656)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { NoteClicks(edit: edit) }
            .overlay { NoteLayer(edit: edit) }
            .background(MenuSurface(location: location).allowsHitTesting(false))
            .contextMenu { PictureNoteAction() }
            .environment(\.pictureNote, (edit, location))
            .overlay(alignment: .bottom) { CaptionLine(caption: caption).allowsHitTesting(false) }
        let w = try await window(preview)
        defer { w.close() }
        XCTAssertEqual(location.surface?.bounds.size, size)
        func click(_ p: CGPoint, count: Int = 1) async throws {
            for i in 1...count {
                try await mouse(w, .leftMouseDown, p, clicks: i)
                try await mouse(w, .leftMouseUp, p, clicks: i)
            }
            try await Task.sleep(for: .milliseconds(380))
        }
        func frame(_ i: Int, _ words: String, _ p: CGPoint) async throws {
            guard ProcessInfo.processInfo.environment["RECORDER_SHOTS"] != nil else { return }
            caption.words = words
            caption.point = p
            try await Task.sleep(for: .milliseconds(180))
            try shot(w, "frame\(i)")
        }
        let a = CGPoint(x: 240, y: 189), b = CGPoint(x: 720, y: 189)
        for p in [a, b] {
            let at = CGPoint(x: p.x, y: size.height - p.y)
            (w as? KeyWindow)?.simulated = at
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let menu = try XCTUnwrap(w.contentView?.menu(for: event))
            XCTAssertEqual(menu.items.first?.title, "Add Another Note Here")
            XCTAssertEqual(menu.item(withTitle: "Edit Text") != nil, p == a)
            if p == a {
                (w as? KeyWindow)?.simulated = .zero
                menu.performActionForItem(at: 0)
                try await Task.sleep(for: .milliseconds(200))
                let draft = try XCTUnwrap(edit.typing)
                XCTAssertNotEqual(draft.id, first.id)
                XCTAssertEqual(draft.x, first.x + 0.03, accuracy: 0.001)
                edit.cancelNote()
                edit.selection = .note(first.id)
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        try await frame(0, "Double-click an empty spot to add a second note at the same time.", b)
        try await click(b, count: 2)
        XCTAssertTrue(edit.typingNew)
        let second = try XCTUnwrap(edit.typing)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(second.start, first.start, accuracy: 0.05)
        XCTAssertEqual(second.x, 0.6, accuracy: 0.002)
        XCTAssertEqual(second.y, 0.29, accuracy: 0.002)
        let field = try XCTUnwrap(w.firstResponder as? NSTextView)
        field.insertText("Label the trail", replacementRange: NSRange(location: 0, length: 0))
        try await frame(1, "Type the second instruction, then click outside the box to keep it.", CGPoint(x: 800, y: 410))
        try await click(CGPoint(x: 800, y: 410))
        XCTAssertEqual(edit.note(second.id)?.text, "Label the trail")
        XCTAssertEqual(edit.note(first.id), first)
        try await click(a)
        XCTAssertEqual(edit.selectedNote?.id, first.id)
        try await frame(2, "Click either note to select it. Each has its own End here button.", a)
        try await click(b)
        XCTAssertEqual(edit.selectedNote?.id, second.id)
        try await frame(3, "Right-click a note or its timeline bar and choose Add Another Note Here.", b)
        try await click(CGPoint(x: 65, y: 430))
        XCTAssertNil(edit.selectedNote)
        try await click(a, count: 2)
        XCTAssertEqual(edit.typing?.id, first.id)
        edit.cancelNote()
        XCTAssertEqual(edit.note(first.id), first)
    }

    private final class Caption: ObservableObject {
        @Published var words = ""
        @Published var point = CGPoint.zero
    }

    private struct CaptionLine: View {
        @ObservedObject var caption: Caption
        var body: some View {
            ZStack(alignment: .bottom) {
                Image(systemName: "cursorarrow").font(.system(size: 24)).foregroundStyle(.white)
                    .shadow(radius: 2).position(x: caption.point.x + 7, y: caption.point.y + 10)
                Text(caption.words).font(.system(size: 21, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 62).background(.black.opacity(0.55))
            }
        }
    }

    private func drag(_ window: NSWindow, _ a: CGPoint, _ b: CGPoint) async throws {
        try await mouse(window, .leftMouseDown, a)
        for i in 1...8 { try await mouse(window, .leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * Double(i) / 8, y: a.y + (b.y - a.y) * Double(i) / 8)) }
        try await mouse(window, .leftMouseUp, b)
        try await Task.sleep(for: .milliseconds(200))
    }

    private func shot(_ window: NSWindow, _ name: String) throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"], let host = window.contentView else { return }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
    }

    private func picture(_ window: NSWindow) throws -> Data {
        let host = try XCTUnwrap(window.contentView), rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    /// The wheel is a note's only over it, when it has more words than fit, and it stops at both ends.
    func testWheel() {
        let w = NoteWheel()
        w.place = CGRect(x: 100, y: 100, width: 120, height: 60)
        XCTAssertFalse(w.scroll(-10, at: CGPoint(x: 150, y: 120)), "all its words show")
        w.most = 50
        XCTAssertFalse(w.scroll(-10, at: CGPoint(x: 10, y: 120)))
        XCTAssertTrue(w.scroll(-10, at: CGPoint(x: 150, y: 120)))
        XCTAssertEqual(w.at, 10)
        XCTAssertTrue(w.scroll(-100, at: CGPoint(x: 150, y: 120)))
        XCTAssertEqual(w.at, 50)
        w.most = 20
        XCTAssertEqual(w.at, 20, "made larger")
        XCTAssertTrue(w.scroll(100, at: CGPoint(x: 150, y: 120)))
        XCTAssertEqual(w.at, 0)
    }

    func testHowBigItGets() {
        let w = 0.3 * 1000.0, n = Note("x", start: 0, x: 0, y: 0)
        XCTAssertGreaterThan(NoteText.height(Self.long, width: w, picture: 560), 0.45 * 560)
        XCTAssertEqual(NoteText.box(n, Self.long, width: w, picture: 560), 0.45 * 560, accuracy: 0.01, "it scrolls from here")
        XCTAssertEqual(NoteText.box(n, "Logo", width: w, picture: 560), 0.12 * 560, accuracy: 0.01)
        // One saved over the whole picture, before sizes were kept.
        var old = n
        old.height = 1
        XCTAssertEqual(NoteText.box(old, Self.long, width: w, picture: 560), 0.45 * 560, accuracy: 0.01)
        XCTAssertEqual(NoteText.box(old, "Logo", width: w, picture: 560), 560, "few words in a big box: the person made it")
        // The person's size holds, smaller or larger.
        old.sized = true
        XCTAssertEqual(NoteText.box(old, Self.long, width: w, picture: 560), 560)
        old.height = 0.11
        XCTAssertEqual(NoteText.box(old, Self.long, width: w, picture: 560), 0.11 * 560, accuracy: 0.01)
        old.fit(height: 0.4)
        XCTAssertEqual(old.height, 0.11)
    }

    func testSizeIsSaved() throws {
        var n = Note("x", start: 0, x: 0.1, y: 0.1)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(n), as: UTF8.self).contains("sized"))
        XCTAssertFalse(try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(n)).sized, "one from before")
        let least = CGSize(width: 0.12, height: 0.1)
        n.resize(corner: 1, 1, to: .zero, least: least)
        XCTAssertEqual([n.width, n.height], [0.12, 0.1])
        XCTAssertEqual(try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(n)), n)
        // A side moves only its own way.
        n.resize(corner: 1, 0.5, to: CGPoint(x: 0.6, y: 0.9), least: least)
        XCTAssertEqual([n.x, n.y, n.width, n.height].map { ($0 * 100).rounded() }, [10, 10, 50, 10])
        n.resize(corner: 0.5, 1, to: CGPoint(x: 0.9, y: 0.5), least: least)
        XCTAssertEqual([n.x, n.y, n.width, n.height].map { ($0 * 100).rounded() }, [10, 10, 50, 40])
    }

    /// A long note: made small with its corner, scrolled, and parked at the side.
    func testLongNoteMadeSmallAndMoved() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.addNote(x: 0.5, y: 0.4)
        edit.finishNote(Self.long, height: 1)  // as one saved by an older version
        let id = try XCTUnwrap(edit.selectedNote?.id), w = try await window(NoteLayer(edit: edit).background(Color(white: 0.3)))
        defer { w.close() }
        try shot(w, "box-long")
        // It is 243 high on this picture, at the top.
        try await drag(w, CGPoint(x: 480, y: 120), CGPoint(x: 480, y: 220))
        var n = try XCTUnwrap(edit.note(id))
        XCTAssertEqual(n.y * 540, 100, accuracy: 3, "it was as tall as the picture, and couldn't move down")
        XCTAssertEqual(n.height, 0.45, accuracy: 0.001)
        XCTAssertFalse(n.sized)
        let corner = CGPoint(x: (n.x + n.width) * 960, y: (n.y + n.height) * 540)
        try await drag(w, corner, CGPoint(x: corner.x - 100, y: corner.y - 160))
        n = try XCTUnwrap(edit.note(id))
        XCTAssertTrue(n.sized)
        XCTAssertEqual([n.width * 960, n.height * 540], [188, 83], accuracy: 3)
        // Far past the smallest.
        try await drag(w, CGPoint(x: (n.x + n.width) * 960, y: (n.y + n.height) * 540), .zero)
        n = try XCTUnwrap(edit.note(id))
        XCTAssertEqual([n.width * 960, n.height * 540], [120, 60], accuracy: 1)
        // Its words scroll, and it still moves by its middle.
        try await drag(w, CGPoint(x: (n.x + n.width / 2) * 960, y: (n.y + n.height / 2) * 540), CGPoint(x: 70, y: 400))
        n = try XCTUnwrap(edit.note(id))
        XCTAssertEqual([n.x * 960, n.y * 540], [10, 370], accuracy: 3)
        try shot(w, "box-small")
        // A click selects it, and a double-click opens it.
        edit.clearSelection()
        let middle = CGPoint(x: (n.x + n.width / 2) * 960, y: (n.y + n.height / 2) * 540)
        try await mouse(w, .leftMouseDown, middle); try await mouse(w, .leftMouseUp, middle)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(edit.selection, .note(id))
        for clicks in [1, 2] { try await mouse(w, .leftMouseDown, middle, clicks: clicks); try await mouse(w, .leftMouseUp, middle, clicks: clicks) }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(edit.typing?.id, id)
        edit.cancelNote()
        // The wheel scrolls it.
        try await Task.sleep(for: .milliseconds(300))
        let before = try picture(w), turned = Wheel()
        turned.over = w
        turned.at = CGPoint(x: middle.x, y: 540 - middle.y)
        NSApp.sendEvent(turned)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotEqual(try picture(w), before, "other words show")
        try shot(w, "box-small-scrolled")
        // Typing in it again keeps its size, and the caret at the end is in view.
        edit.editNote(id)
        try await Task.sleep(for: .milliseconds(500))
        let field = try XCTUnwrap(w.firstResponder as? NSTextView)
        field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
        field.insertText(" more", replacementRange: field.selectedRange())
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(field.frame.width, 120 - NoteText.padding.width * 2 + 4, accuracy: 1, "with the field's own 2 at each side, the words wrap as in the finished note")
        let layout = try XCTUnwrap(field.layoutManager)
        let last = layout.lineFragmentRect(forGlyphAt: layout.numberOfGlyphs - 1, effectiveRange: nil)
        XCTAssertTrue(field.visibleRect.insetBy(dx: -20, dy: -1).contains(CGPoint(x: field.visibleRect.midX, y: last.midY)), "the last line, \(last), is in view: \(field.visibleRect)")
        try shot(w, "box-small-typing")
        edit.finishNote(field.string, height: 1)
        XCTAssertEqual(edit.note(id)?.height, n.height)
        XCTAssertTrue(edit.note(id)?.text.hasSuffix("LAST more") == true)
        XCTAssertEqual(try TakeStore.read(dir.appendingPathComponent("Test.ftc/media/REC_1.mov")).edit?.timeline?.notes?.first, edit.note(id), "saved")
    }

    /// Right after it is placed, while its words are being typed.
    func testNewNoteMovesWhileTyping() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.addNote(x: 0.5, y: 0.5)
        let n = try XCTUnwrap(edit.typing), w = try await window(NoteLayer(edit: edit).background(Color(white: 0.3)))
        defer { w.close() }
        try shot(w, "box-new")
        (w.firstResponder as? NSTextView)?.insertText("Meme", replacementRange: NSRange(location: 0, length: 0))
        // By the grip at its top.
        try await drag(w, CGPoint(x: 480, y: n.y * 540 - 3), CGPoint(x: 280, y: n.y * 540 + 97))
        var now = try XCTUnwrap(edit.typing, "still typing")
        XCTAssertEqual([(now.x - n.x) * 960, (now.y - n.y) * 540], [-200, 100], accuracy: 3)
        // By its left edge, away from the dots.
        let a = CGPoint(x: now.x * 960 - 5, y: now.y * 540 + 17)
        try await drag(w, a, CGPoint(x: a.x + 50, y: a.y - 50))
        now = try XCTUnwrap(edit.typing, "still typing")
        XCTAssertEqual([(now.x - n.x) * 960, (now.y - n.y) * 540], [-150, 50], accuracy: 4)
        // Its corner resizes it meanwhile.
        let c = CGPoint(x: (now.x + now.width) * 960, y: (now.y + now.height) * 540)
        try await drag(w, c, CGPoint(x: c.x - 60, y: c.y + 40))
        now = try XCTUnwrap(edit.typing, "still typing")
        XCTAssertEqual(now.width * 960, 228, accuracy: 3)
        // A click away keeps the words where the box is, as one step.
        try await mouse(w, .leftMouseDown, CGPoint(x: 900, y: 30))
        try await mouse(w, .leftMouseUp, CGPoint(x: 900, y: 30))
        let kept = try XCTUnwrap(edit.timeline.notes?.first)
        XCTAssertEqual(kept.text, "Meme")
        XCTAssertEqual([kept.x, kept.y, kept.width], [now.x, now.y, now.width])
        // And now by its middle.
        try await drag(w, CGPoint(x: (kept.x + kept.width / 2) * 960, y: (kept.y + kept.height / 2) * 540), CGPoint(x: (kept.x + kept.width / 2) * 960 + 80, y: (kept.y + kept.height / 2) * 540))
        XCTAssertEqual((try XCTUnwrap(edit.timeline.notes?.first).x - kept.x) * 960, 80, accuracy: 3)
        edit.undo(); edit.undo()
        XCTAssertNil(edit.timeline.notes)
    }

    /// The same while a take is recorded: the box being typed in, and the label of one that is still on.
    func testWhileRecording() async throws {
        let draft = TakeNoteDraft(.new(at: 0, x: 0.5, y: 0.5, beside: []))
        draft.text = Self.long
        var kept = 0, ended = 0, to: (CGPoint, Bool)?
        let w = try await window(ZStack {
            Color.gray
            TakeNoteChip(note: Note("Photo", start: 0, x: 0.1, y: 0.1), v: v, move: { to = ($0, $1) }) { ended += 1 }
            TakeNoteBox(draft: draft, kits: .shared, v: v) { kept += 1 } drop: {} end: {}
        }.coordinateSpace(name: "notes"))
        defer { w.close() }
        let r = draft.rect(in: v)
        XCTAssertEqual(r.height, 243, accuracy: 1)
        try await drag(w, CGPoint(x: r.midX, y: r.minY - 3), CGPoint(x: r.midX - 100, y: r.minY - 53))
        XCTAssertEqual([draft.rect(in: v).minX - r.minX, draft.rect(in: v).minY - r.minY], [-100, -50], accuracy: 3)
        try await drag(w, CGPoint(x: 115, y: 67), CGPoint(x: 215, y: 97))
        XCTAssertEqual([(to?.0.x ?? 0) * 960, (to?.0.y ?? 0) * 540], [196, 84], accuracy: 3)
        XCTAssertEqual(to?.1, true)
        XCTAssertEqual(ended, 0)
        try shot(w, "box-recording")
    }
}

/// A turn of the wheel over a window. The system makes none for a window that isn't seen.
private final class Wheel: NSEvent {
    var over: NSWindow?, at = CGPoint.zero
    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { over }
    override var windowNumber: Int { over?.windowNumber ?? 0 }
    override var locationInWindow: NSPoint { at }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var scrollingDeltaY: CGFloat { -60 }
}

private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    var simulated: CGPoint?
    override var mouseLocationOutsideOfEventStream: NSPoint { simulated ?? super.mouseLocationOutsideOfEventStream }
}

private func XCTAssertEqual(_ a: [Double], _ b: [Double], accuracy: Double, _ why: String = "", file: StaticString = #filePath, line: UInt = #line) {
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, "\(why) \(a) is not \(b)", file: file, line: line) }
}
