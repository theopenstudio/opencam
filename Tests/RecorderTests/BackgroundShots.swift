import AppKit
import AVFoundation
@testable import Call
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// The panel with both strips, the Stage with a watermark and a background, and the same in a finished video, when RECORDER_SHOTS names a folder.
/// Everybody and everything in them is drawn. Never on screen.
@MainActor
final class BackgroundShots: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    private func drawn(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(c)
        return try XCTUnwrap(c.makeImage())
    }
    private func save(_ image: CGImage, _ url: URL) throws { try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: url) }
    private func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    /// A soft wall in two colors with large round shapes.
    private func wall(_ a: CGColor, _ b: CGColor) throws -> CGImage {
        let s = CGSize(width: 2400, height: 1500)
        return try drawn(s) { c in
            c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [a, b] as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: s.width, y: s.height), options: [])
            c.setFillColor(color(1, 1, 1, 0.09))
            for (x, y, r) in [(200.0, 1300.0, 520.0), (1250, 120, 430), (2250, 1050, 620)] { c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        }
    }
    private func mark(_ word: String, _ tint: NSColor) throws -> CGImage {
        try drawn(CGSize(width: 600, height: 600)) { c in
            c.setFillColor(tint.cgColor); c.fillEllipse(in: CGRect(x: 40, y: 40, width: 520, height: 520))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            let text = NSAttributedString(string: word, attributes: [.font: NSFont.systemFont(ofSize: 300, weight: .heavy), .foregroundColor: NSColor.white]), size = text.size()
            text.draw(at: CGPoint(x: 300 - size.width / 2, y: 300 - size.height / 2))
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    private func shoot(_ view: some View, _ size: CGSize, _ url: URL, ready: (NSView) async throws -> Void = { _ in }) async throws {
        let window = Sharp(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1.2))
        try await ready(host)
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: url)
        XCTAssertFalse(window.isVisible)
    }

    func testShots() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let out = URL(fileURLWithPath: path), dir = FileManager.default.temporaryDirectory.appendingPathComponent("ground-shots-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // What someone has added to the Studio.
        let kit = OnScreenModel(folder: dir.appendingPathComponent("Studio"))
        kit.onProblem = { XCTFail($0) }
        var marks: [String] = [], walls: [String] = []
        for (word, tint) in [("N", NSColor.systemIndigo), ("K", .systemOrange), ("S", .systemTeal), ("A", .systemPink), ("M", .systemGreen)] {
            let url = dir.appendingPathComponent("Mark \(word).png")
            try save(mark(word, tint), url)
            marks.append(try XCTUnwrap(kit.add(.logo, file: url)))
        }
        for (name, a, b) in [("Sand", color(0.76, 0.6, 0.42), color(0.93, 0.83, 0.68)), ("Dusk", color(0.3, 0.16, 0.42), color(0.87, 0.45, 0.42)), ("Forest", color(0.06, 0.2, 0.17), color(0.3, 0.52, 0.38)), ("Sea", color(0.05, 0.2, 0.36), color(0.24, 0.62, 0.7))] {
            let url = dir.appendingPathComponent("\(name).png")
            try save(wall(a, b), url)
            walls.append(try XCTUnwrap(kit.addBackground(url)))
        }
        kit.show(marks[3])
        kit.useBackground(walls[3])
        let ground = SceneModel.Ground(id: walls[3], url: try XCTUnwrap(kit.background.flatMap(kit.url)))

        let alone = SceneModel()
        alone.podcast = true
        alone.start(ground: ground)
        try await shoot(OnScreenPanel(model: kit, scene: alone, open: true).padding(16).background(Color(white: 0.11)), CGSize(width: 340, height: 900), out.appendingPathComponent("background-panel.png"))

        // The Stage: two people, and a call that is made up.
        let people = CGSize(width: 1920, height: 1080)
        let me = try drawn(people) { DrawnTakes.face($0, people, chin: CGPoint(x: 0.5, y: 0.7), tall: 0.4) }, maya = try drawn(people) { DrawnTakes.face($0, people, chin: CGPoint(x: 0.5, y: 0.7), tall: 0.38, as: .second) }
        let model = AppModel.shared, scene = model.scene, d = UserDefaults.standard
        let was = [StudioPanel.tabKey, StudioPanel.hiddenKey].map { ($0, d.object(forKey: $0)) }, had = (model.room, scene.frame, scene.gaps, model.onScreen, scene.ground, scene.onGround, scene.arrangement), version = Sidebar.version
        let page = dir.appendingPathComponent("page")
        try FileManager.default.createDirectory(at: page, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: page.appendingPathComponent("index.html"))
        Sidebar.version = ""
        scene.onGround = nil
        defer {
            Sidebar.version = version
            model.call.leave(); model.pretend(nil)
            for (key, value) in was { d.set(value, forKey: key) }
            (model.room, scene.frame, scene.gaps, model.onScreen) = (had.0, had.1, had.2, had.3)
            scene.start(ground: had.4)
            scene.onGround = had.5
        }
        d.set("people", forKey: StudioPanel.tabKey)
        d.set(false, forKey: StudioPanel.hiddenKey)
        model.onScreen = kit
        model.room = .podcast
        (scene.frame, scene.gaps) = (.wide, true)
        model.pretend((camera: DeviceInfo(id: "made-up", name: "Desk camera"), format: FormatInfo(id: "4k", width: 3840, height: 2160, fps: 30), mic: DeviceInfo(id: "made-up-mic", name: "Desk mic")))
        model.call.open(try XCTUnwrap(CallPage(files: page)))
        model.call.admit("maya")
        model.call.page?.onMessage?(.state(CallState(room: .connected, guests: [CallGuest(id: "maya", name: "Maya", quality: "excellent")], mic: true, camera: true)))
        scene.start(ground: ground)
        scene.use(try XCTUnwrap(scene.choices.first { $0.title == "Side by side" }).scene)
        let size = CGSize(width: 1600, height: 900)
        try await shoot(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)), size, out.appendingPathComponent("background-stage.png")) { host in
            let clips = try XCTUnwrap(model.preview.layer?.sublayers?.first?.sublayers), view = try XCTUnwrap(model.call.page?.view)
            clips[0].sublayers?.first?.contents = me
            let guest = NSImageView(frame: view.bounds)
            guest.imageScaling = .scaleAxesIndependently
            // As the call's page does: the middle of the picture, in the shape of the place.
            let shape = view.bounds.size, w = min(people.width, people.height * shape.width / shape.height), h = w * shape.height / shape.width
            guest.image = NSImage(cgImage: try XCTUnwrap(maya.cropping(to: CGRect(x: (people.width - w) / 2, y: (people.height - h) / 2, width: w, height: h))), size: shape)
            view.addSubview(guest)
            try await Task.sleep(for: .seconds(0.4))
        }

        // The same, finished.
        func film(_ n: Int, _ who: DrawnTakes.Who) async throws -> URL {
            try await DrawnTakes.make(dir.appendingPathComponent("\(n)"), 1, title: "", wide: true, seconds: 2) { c, s, _ in DrawnTakes.face(c, s, chin: CGPoint(x: 0.5, y: 0.7), tall: 0.4, as: who) }
        }
        let movie = try await film(1, .first), second = movie.deletingLastPathComponent().appendingPathComponent("REC_2.mov")
        let other = try await film(2, .second)
        try FileManager.default.moveItem(at: other, to: second)
        try TakeStore.register(movie)
        let wallFile = try ProjectAssets.add(ground.url, for: movie).file, logo = try kit.layer(try XCTUnwrap(kit.showing.first { $0.kind == .logo }), for: movie, in: CGSize(width: 1920, height: 1080))
        var layout = SceneLayout().arranged(.side, has: [.me, .camera2], .wide)
        (layout.gaps, layout.behind) = (true, wallFile)
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: [.init(at: 0, scene: layout)]) }
        var file = try Edit.load(for: movie), t = Timeline()
        t.angles = [movie.lastPathComponent: [.init(file: "REC_2.mov", offset: 0)]]
        var shown = logo
        (shown.start, shown.end) = (0, 2)
        t.layers = [shown]
        file.timeline = t
        try file.save(for: movie)
        var item = await TakeLibrary.item(movie)
        item.podcast = true
        let (media, timeline) = try await EditorModel.opened(item), built = try media.build(timeline, pieces: media.pieces(timeline), picture: true, voice: false), maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        try save(try await maker.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image, out.appendingPathComponent("background-export.png"))
    }
}
