import AppKit
import Call
@testable import Capture
@testable import Recorder
import SwiftUI
import XCTest

/// Two pictures of the Studio for posts about it, with nobody real in them, when RECORDER_SHOTS names a folder. Never on screen.
/// Beside each: the same with the people's places in one flat color, and where the places are.
@MainActor
final class StudioPictureTests: XCTestCase {
    /// Drawn for a sharp display, whatever this Mac has.
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }
    private struct Tile: Encodable { var name: String, x: Double, y: Double, width: Double, height: Double, radius: Double }

    private func drawn(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(c)
        return try XCTUnwrap(c.makeImage())
    }

    private func slide(_ c: CGContext, _ s: CGSize) {
        func color(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        c.setFillColor(color(0.97, 0.96, 0.93)); c.fill(CGRect(origin: .zero, size: s))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        func text(_ t: String, _ size: Double, _ weight: NSFont.Weight, _ x: Double, _ y: Double, _ gray: Double) {
            (t as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(white: gray, alpha: 1)])
        }
        text("Light before lens", 150, .bold, 180, 1120, 0.1)
        text("What changed the picture most", 64, .regular, 186, 1030, 0.4)
        for (i, (name, share)) in [("Desk by a window", 0.92), ("Mic close to you", 0.7), ("A better lens", 0.34), ("A new camera", 0.2)].enumerated() {
            let y = 800 - Double(i) * 190
            text(name, 56, .medium, 186, y + 6, 0.15)
            c.setFillColor(color(0.88, 0.86, 0.81)); c.addPath(CGPath(roundedRect: CGRect(x: 780, y: y, width: 1560, height: 84), cornerWidth: 42, cornerHeight: 42, transform: nil)); c.fillPath()
            c.setFillColor(i == 0 ? color(0.9, 0.42, 0.24) : color(0.16, 0.38, 0.46)); c.addPath(CGPath(roundedRect: CGRect(x: 780, y: y, width: 1560 * share, height: 84), cornerWidth: 42, cornerHeight: 42, transform: nil)); c.fillPath()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    func testStudioPictures() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let people = CGSize(width: 1920, height: 1080), screenSize = CGSize(width: 2560, height: 1440)
        let me = try drawn(people) { DrawnTakes.face($0, people, chin: CGPoint(x: 0.5, y: 0.7), tall: 0.4) }
        let maya = try drawn(people) { DrawnTakes.face($0, people, chin: CGPoint(x: 0.5, y: 0.7), tall: 0.38, as: .second) }
        // What the call's page does with a camera in a square place.
        let square = try XCTUnwrap(maya.cropping(to: CGRect(x: 420, y: 0, width: 1080, height: 1080)))
        let shared = try drawn(screenSize) { slide($0, screenSize) }
        let flat = try drawn(people) { $0.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)); $0.fill(CGRect(origin: .zero, size: people)) }

        let model = AppModel.shared, scene = model.scene, d = UserDefaults.standard
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let was = [StudioPanel.tabKey, StudioPanel.hiddenKey].map { ($0, d.object(forKey: $0)) }, had = (model.room, model.prompter.layout, scene.frame)
        // This would be the test tool's.
        let version = Sidebar.version
        Sidebar.version = ""
        defer {
            Sidebar.version = version
            model.full.leave(); model.engine(didChangeState: .idle); model.clock.time = 0
            model.engine(didUpdateVideoStats: 0, dropped: 0, width: 0, height: 0)
            (model.clock.freeSpace, model.clock.fileSize) = (nil, 0)
            model.call.leave(); scene.screen.onChange?(nil, nil); model.pretend(nil)
            for (key, value) in was { d.set(value, forKey: key) }
            (model.room, model.prompter.layout, scene.frame) = had
            try? FileManager.default.removeItem(at: folder)
        }
        d.set("people", forKey: StudioPanel.tabKey)
        d.set(false, forKey: StudioPanel.hiddenKey)
        model.room = .podcast
        scene.frame = .wide
        let made = (camera: DeviceInfo(id: "made-up", name: "Desk camera"), format: FormatInfo(id: "4k", width: 3840, height: 2160, fps: 30), mic: DeviceInfo(id: "made-up-mic", name: "Desk mic"))
        model.pretend(made)
        model.call.open(try XCTUnwrap(CallPage(files: folder)))
        model.call.admit("maya")
        model.call.page?.onMessage?(.state(CallState(room: .connected, guests: [CallGuest(id: "maya", name: "Maya", quality: "excellent")], mic: true, camera: true)))
        scene.screen.onChange?(screenSize, nil)
        XCTAssertEqual(scene.arrangement, .beside)

        var tiles: [String: [Tile]] = [:]
        for (name, size, full) in [("studio-room", CGSize(width: 1600, height: 900), false), ("studio-full", CGSize(width: 1920, height: 1080), true)] {
            model.engine(didChangeState: full ? .recording : .idle)
            model.clock.time = full ? 754 : 0
            model.pretend(made)
            model.engine(didUpdateAudioLevel: -9, rmsDB: -18)
            model.engine(didUpdateVideoStats: 30, dropped: 0, width: 3840, height: 2160)
            (model.clock.freeSpace, model.clock.fileSize) = (812_000_000_000, full ? 5_600_000_000 : 0)
            let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
            let window = Sharp(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(0.5))
            if full { model.full.enter() }
            try await Task.sleep(for: .seconds(0.8))
            model.meter.update(peak: -9, rms: -18)
            let clips = try XCTUnwrap(model.preview.layer?.sublayers?.first?.sublayers), page = try XCTUnwrap(model.call.page?.view)
            let guest = NSImageView(frame: page.bounds)
            guest.imageScaling = .scaleAxesIndependently
            page.addSubview(guest)
            defer { guest.removeFromSuperview() }
            clips[1].sublayers?.first?.contents = shared
            for (suffix, mine, theirs) in [("", me, square), ("-key", flat, flat)] {
                clips[0].sublayers?.first?.contents = mine
                guest.image = NSImage(cgImage: theirs, size: page.bounds.size)
                try await Task.sleep(for: .seconds(0.3))
                let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB))
                rep.size = size
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name)\(suffix).png"))
            }
            // In pixels, from the top left.
            let holder = try XCTUnwrap(model.preview.superview), stage = try XCTUnwrap(model.preview.layer)
            func tile(_ name: String, _ r: CGRect, _ radius: Double) -> Tile {
                let y = host.isFlipped ? r.minY : size.height - r.maxY
                return Tile(name: name, x: r.minX * 2, y: y * 2, width: r.width * 2, height: r.height * 2, radius: radius * 2)
            }
            func placed(_ layer: CALayer) -> CGRect { host.convert(stage.convert(layer.frame, from: layer.superlayer), from: model.preview) }
            tiles[name] = [tile("You", placed(clips[0]), clips[0].cornerRadius), tile("Maya", host.convert(page.frame, from: holder), Double(page.layer?.cornerRadius ?? 0)),
                           tile("Shared screen", placed(clips[1]), clips[1].cornerRadius)]
            XCTAssertFalse(window.isVisible)
            model.full.leave()
        }
        let json = JSONEncoder()
        json.outputFormatting = [.prettyPrinted, .sortedKeys]
        try json.encode(tiles).write(to: URL(fileURLWithPath: out).appendingPathComponent("tiles.json"))
    }
}
