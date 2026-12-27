import AppKit
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import XCTest

/// The picker, the pill and the cards of a quick recording, when RECORDER_SHOTS names a folder. Drawn in a window that is never on the screen.
@MainActor
final class SnippetShots: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    /// `view` on a page with some text, as over somebody's work.
    private func shoot(_ view: NSView, _ size: CGSize, _ url: URL) async throws {
        let window = Sharp(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let page = NSHostingView(rootView: ZStack {
            Color(white: 0.96)
            VStack(alignment: .leading, spacing: 14) { ForEach(0..<14) { i in RoundedRectangle(cornerRadius: 4).fill(i % 4 == 0 ? Color.blue.opacity(0.6) : .gray.opacity(0.35)).frame(width: size.width * [0.8, 0.6, 0.7, 0.5][i % 4], height: 14) } }
        }.frame(width: size.width, height: size.height))
        page.frame = CGRect(origin: .zero, size: size)
        window.contentView = page
        page.addSubview(view)
        try await Task.sleep(for: .milliseconds(250))
        page.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(page.bitmapImageRepForCachingDisplay(in: page.bounds))
        page.cacheDisplay(in: page.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
        window.contentView = nil
        window.close()
    }

    private func host(_ v: some View) -> NSView {
        let h = NSHostingView(rootView: v)
        h.frame = CGRect(origin: .zero, size: h.fittingSize)
        return h
    }

    /// Straight on the page, a SwiftUI view isn't drawn.
    private func held(_ v: NSView) -> NSView {
        let all = NSView(frame: v.frame)
        all.addSubview(v)
        return all
    }

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out)
        let model = SnippetModel(), screen = try XCTUnwrap(NSScreen.screens.first), was = model.mode
        defer { model.mode = was }
        let f = screen.frame
        for (name, mode, area, window) in [("pick-area", SnippetModel.Mode.area, nil as CGRect?, nil as SnippetWindow?), ("pick-area-drawn", .area, CGRect(x: f.minX + 300, y: f.minY + 330, width: 640, height: 400), nil),
                                           ("pick-area-low", .area, CGRect(x: f.minX + 100, y: f.minY + 60, width: 1200, height: 300), nil),
                                           ("pick-window", .window, nil, SnippetWindow(id: 1, app: "Safari", rect: CGRect(x: f.minX + 200, y: f.minY + 260, width: 800, height: 520))), ("pick-screen", .screen, nil, nil)] {
            model.mode = mode
            model.pose(.picking)
            let v = SnippetOverlayView(screen, model, nil)
            v.show(area: area, window: window)
            try await shoot(v, f.size, folder.appendingPathComponent(name + ".png"))
        }
        let pick = SnippetModel.Pick(target: .display(1), label: "Safari", icon: "macwindow", rect: nil)
        var row: [NSView] = []
        for (phase, seconds, level, muted, trouble) in [(SnippetModel.Phase.recording, 72.0, Float(0.3), false, nil as String?), (.paused, 72, 0, false, nil), (.recording, 3725, 0, true, "Your camera isn't recorded: it is in use by another app."), (.saving, 0, 0, false, nil), (.starting, 0, 0, false, nil)] {
            model.pose(phase, pick, seconds: seconds, level: level, muted: muted, trouble: trouble, mic: "Mic")
            let v = host(SnippetPill(model: model)), all = NSView(frame: v.frame)
            all.addSubview(v)
            try await shoot(all, CGSize(width: v.frame.width, height: v.frame.height), folder.appendingPathComponent("pill-\(row.count).png"))
            row.append(all)
        }
        let long = SnippetModel.Pick(target: .display(1), label: "A Very Long Name Of An App For Writing", icon: "macwindow", rect: nil)
        for (name, asks, pick) in [("pill-asks", true, pick), ("pill-long", false, long)] {
            model.pose(asks ? .paused : .recording, pick, seconds: 72, mic: "Mic", asks: asks)
            let v = host(SnippetPill(model: model)), all = NSView(frame: v.frame)
            all.addSubview(v)
            try await shoot(all, v.frame.size, folder.appendingPathComponent(name + ".png"))
        }
        for (name, phase, changing, cameras) in [("bar-no-camera", SnippetModel.Phase.picking, false, []), ("bar-camera", .picking, false, [DeviceInfo(id: "a", name: "MacBook Pro Camera"), .init(id: "b", name: "iPhone")]), ("bar-camera-on", .picking, false, [DeviceInfo(id: "a", name: "Somebody's iPhone 19 Pro Max Camera"), .init(id: "b", name: "iPhone")]), ("bar-changing", .paused, true, [])] {
            model.pose(phase, pick, changing: changing, cameras: cameras)
            let face = model.usesFace
            defer { model.usesFace = face }
            model.usesFace = !cameras.isEmpty && name == "bar-camera-on"
            let v = host(SnippetBar(model: model)), all = NSView(frame: v.frame)
            all.addSubview(v)
            try await shoot(all, v.frame.size, folder.appendingPathComponent(name + ".png"))
        }
        let picture = NSImage(size: CGSize(width: 1280, height: 720), flipped: false) { r in NSColor.systemTeal.setFill(); r.fill(); return true }
        var saved = SnippetModel.Saved(movie: URL(fileURLWithPath: "/x.mov"), title: "Safari 10:42", length: 72, picture: picture)
        saved.progress = 0.4
        var ready = saved
        ready.share = URL(fileURLWithPath: "/x.mp4")
        ready.canGoOn = true
        for (i, card) in [SnippetModel.Card.saved(saved), .saved(ready), .permission, .message("OpenCam is recording a take. Stop it first, then record your screen."), .cancelled("It's in the Trash.")].enumerated() {
            model.pose(.idle, card: card)
            let v = NSView(), card = host(SnippetCard(model: model))
            v.frame = card.frame
            v.addSubview(card)
            try await shoot(v, v.frame.size, folder.appendingPathComponent("card-\(i).png"))
        }
    }

    /// Where a screen recording goes on, and where it is thrown away: its own page in the Cutting room.
    func testEditorShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), model = AppModel.shared
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = try await DrawnTakes.make(dir, 1, title: "Screen area 10:42", wide: true)
        let take = Take(startedAt: Date(), duration: 24, video: .init(file: movie.lastPathComponent, width: 1280, height: 720, fps: 30, codec: "hevc", droppedFrames: 0), audio: .init(file: "", device: SnippetModel.noMic, sampleRate: 48000),
                        camera: Take.ofScreen, segments: [.init(start: 0, end: 24, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: [])
        try TakeStore.update(movie) { $0.recording = take }
        let item = await TakeLibrary.item(movie)
        XCTAssertTrue(item.ofScreen)
        let e = EditorModel(item)
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        model.edit = e
        defer { model.closeEditor() }
        for size in [CGSize(width: 1440, height: 860), CGSize(width: 900, height: 640)] {
            let v = NSHostingView(rootView: EditorView(model: model, edit: e).padding(Kit.edge).frame(width: size.width, height: size.height).background(.black).environment(\.fit, Fit.of(size)).preferredColorScheme(.dark))
            v.frame = CGRect(origin: .zero, size: size)
            try await shoot(held(v), size, folder.appendingPathComponent("editor-\(Int(size.width)).png"))
        }
        let settings = host(SettingsView(model: model, library: model.library, scripts: model.scripts).general.frame(width: 640).background(Color(white: 0.12)).preferredColorScheme(.dark))
        try await shoot(held(settings), settings.frame.size, folder.appendingPathComponent("settings.png"))
    }
}
