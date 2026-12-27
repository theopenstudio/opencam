import AppKit
@testable import Capture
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
        let picture = NSImage(size: CGSize(width: 1280, height: 720), flipped: false) { r in NSColor.systemTeal.setFill(); r.fill(); return true }
        var saved = SnippetModel.Saved(movie: URL(fileURLWithPath: "/x.mov"), title: "Safari 10:42", length: 72, picture: picture)
        saved.progress = 0.4
        var ready = saved
        ready.share = URL(fileURLWithPath: "/x.mp4")
        for (i, card) in [SnippetModel.Card.saved(saved), .saved(ready), .permission, .message("OpenCam is recording a take. Stop it first, then record your screen."), .cancelled].enumerated() {
            model.pose(.idle, card: card)
            let v = NSView(), card = host(SnippetCard(model: model))
            v.frame = card.frame
            v.addSubview(card)
            try await shoot(v, v.frame.size, folder.appendingPathComponent("card-\(i).png"))
        }
    }
}
