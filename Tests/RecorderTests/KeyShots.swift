import AppKit
@testable import Document
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// Pictures of what finding keys shows, drawn off screen. Only with RECORDER_SHOTS set to a folder.
@MainActor
final class KeyShots: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    private func shoot(_ view: NSView, _ size: CGSize, _ url: URL) async throws {
        let window = Sharp(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let page = NSView(frame: CGRect(origin: .zero, size: size))
        window.contentView = page
        page.addSubview(view)
        try await Task.sleep(for: .milliseconds(700))
        page.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(page.bitmapImageRepForCachingDisplay(in: page.bounds))
        page.cacheDisplay(in: page.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: url)
        window.contentView = nil
    }

    private func host(_ v: some View, _ size: CGSize? = nil) -> NSView {
        let h = NSHostingView(rootView: v.background(Color(white: 0.1)).preferredColorScheme(.dark))
        h.frame = CGRect(origin: .zero, size: size ?? h.fittingSize)
        return h
    }

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), model = AppModel(engine: PretendEngine())
        defer { try? FileManager.default.removeItem(at: dir) }
        // A made-up settings page with made-up keys on it.
        let lines: [(String, CGFloat)] = [("Developer settings", 0.14), ("API key   " + "sk_" + "live_" + "4eC39made0up", 0.34), ("Login     hunter2-made-up", 0.52), ("Code      000000", 0.7)]
        let movie = try await DrawnTakes.make(dir, 1, title: "Screen area 10:42", wide: true) { c, s, _ in
            c.setFillColor(CGColor(gray: 0.93, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            for (text, y) in lines {
                (text as NSString).draw(at: CGPoint(x: 80, y: s.height * (1 - y) - 20), withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 34, weight: .medium), .foregroundColor: NSColor.black])
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        try TakeStore.register(movie)
        try KeyTakes.isScreen(movie)
        func key(_ name: String, _ kind: FoundKey.Kind, _ y: Double, _ from: Double, _ to: Double, sure: Bool = true, choice: FoundKey.Choice? = nil) -> FoundKey {
            var k = FoundKey(kind: kind, name: name, sure: sure, spans: [.init(start: from, end: to, places: [.init(at: from, box: .init(x: 0.19, y: y - 0.035, width: 0.42, height: 0.07))])])
            k.choice = choice
            return k
        }
        let found = [key("Stripe key", .key, 0.34, 2, 14), key("Sign in code", .code, 0.7, 16, 20), key("Password", .password, 0.52, 6, 11, sure: false), key("Link with a password in it", .link, 0.14, 19, 23, choice: .show)]
        try KeyTakes.found(movie, movie.lastPathComponent, found)
        let e = EditorModel(await TakeLibrary.item(movie))
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        model.edit = e
        defer { e.close() }
        UserDefaults.standard.set("cuts", forKey: "editTab")
        defer { UserDefaults.standard.removeObject(forKey: "editTab") }
        e.pickKey(found[0].id)
        for (name, width) in [("items", 420.0), ("items-narrow", 260.0)] {
            let size = CGSize(width: width, height: 900)
            try await shoot(host(ItemsPanel(model: model, edit: e).frame(width: width, height: size.height), size), size, folder.appendingPathComponent("\(name).png"))
        }
        let part = CGSize(width: 360, height: 640)
        try await shoot(host(KeysSection(edit: e, shownOpen: true).buttonStyle(.pill).padding(12).frame(width: part.width, height: part.height, alignment: .top), part), part, folder.appendingPathComponent("section.png"))
        for size in [CGSize(width: 1440, height: 860)] {
            try await shoot(host(EditorView(model: model, edit: e).padding(Kit.edge).frame(width: size.width, height: size.height).environment(\.fit, Fit.of(size)), size), size, folder.appendingPathComponent("editor.png"))
        }
        let snippet = SnippetModel()
        for (name, saved) in [("card-covered", (2, 0, false, nil as Double?)), ("card-asked", (1, 1, false, nil)), ("card-looking", (0, 0, false, 0.4)), ("card-unchecked", (0, 0, true, nil))] {
            var s = SnippetModel.Saved(movie: movie, title: "Screen area 10:42", length: 24)
            (s.covered, s.asked, s.unchecked, s.looking) = saved
            if s.looking == nil { s.share = movie }
            // As the card has it: nothing before the look is done, and covered after.
            s.picture = s.looking == nil ? e.pictures.first { $0.time > 3 }.map { NSImage(cgImage: $0.image, size: .zero) } : nil
            snippet.pose(.idle, card: .saved(s))
            let v = host(SnippetCard(model: snippet))
            try await shoot(v, v.frame.size, folder.appendingPathComponent("\(name).png"))
        }
        let settings = host(FindKeysSetting().padding(20).frame(width: 640))
        try await shoot(settings, settings.frame.size, folder.appendingPathComponent("setting.png"))
        let all = host(SettingsView(model: model, library: model.library, scripts: model.scripts).general.frame(width: 640))
        try await shoot(all, all.frame.size, folder.appendingPathComponent("settings.png"))
    }
}
