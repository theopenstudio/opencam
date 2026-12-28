import AppKit
import AVFoundation
import Call
import Metal
import QuartzCore
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import XCTest

/// Pictures of Present, when RECORDER_SHOTS names a folder. Drawn in memory: no window is on the screen, and the desktop is made up.
@MainActor
final class PresentShots: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    private func picture(_ view: some View, _ size: CGSize? = nil) async throws -> CGImage {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size ?? host.fittingSize)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.cgImage)
    }

    private func save(_ image: CGImage, _ name: String, _ folder: URL) throws {
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// Layers as macOS draws them, masks and wheels of color too, into memory.
    private func draw(_ root: CALayer, scale: CGFloat, at time: CFTimeInterval = CACurrentMediaTime()) throws -> CGImage {
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice()), w = Int(root.bounds.width * scale), h = Int(root.bounds.height * scale)
        let kind = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        kind.usage = [.renderTarget, .shaderRead]
        kind.storageMode = .shared
        let texture = try XCTUnwrap(gpu.makeTexture(descriptor: kind)), queue = try XCTUnwrap(gpu.makeCommandQueue())
        let top = CALayer()
        top.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        top.position = CGPoint(x: w / 2, y: h / 2)
        root.anchorPoint = .zero
        root.position = .zero
        root.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        top.addSublayer(root)
        let r = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        r.layer = top
        r.bounds = top.bounds
        CATransaction.flush()
        r.beginFrame(atTime: time, timeStamp: nil)
        r.addUpdate(top.bounds)
        r.render()
        r.endFrame()
        // The last work on this queue is done when an empty one after it is.
        let end = queue.makeCommandBuffer()
        end?.commit()
        end?.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        // It counts its rows from the bottom.
        bytes = (0..<h).reversed().flatMap { bytes[$0 * w * 4..<($0 + 1) * w * 4] }
        let c = try XCTUnwrap(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        return try XCTUnwrap(c.makeImage())
    }

    /// A made-up desktop with a page of text open. `light`: the page is white from edge to edge.
    private func desktop(light: Bool = false) -> some View {
        ZStack {
            LinearGradient(colors: light ? [.white, Color(white: 0.94)] : [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(0..<16) { i in RoundedRectangle(cornerRadius: 4).fill(i % 5 == 0 ? Color.blue.opacity(0.6) : .gray.opacity(0.35)).frame(width: 900 * [0.8, 0.6, 0.7, 0.5][i % 4], height: 14) }
            }
            .padding(50).frame(width: 1000, height: 640, alignment: .topLeading).background(.white, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func person() throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        DrawnTakes.person(c, CGSize(width: 1280, height: 720), hue: 0.58, sway: 0)
        return try XCTUnwrap(c.makeImage())
    }

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), model = AppModel(engine: PretendEngine()), size = CGSize(width: 1600, height: 1000)
        for (name, width) in [("present-bar", 940.0), ("present-bar-small", 420.0)] {
            try save(try await picture(CameraControls(model: model, scene: model.scene).frame(width: width).padding(12).background(Color(hex: 0x3b4654))), name, folder)
        }

        let all = [Monitor(id: 91, name: "Built-in Retina Display", frame: CGRect(origin: .zero, size: size), room: CGRect(origin: .zero, size: size)),
                   Monitor(id: 92, name: "Studio Display", frame: CGRect(x: 1600, y: 0, width: 2560, height: 1440), room: CGRect(x: 1600, y: 0, width: 2560, height: 1440)),
                   Monitor(id: 93, name: "A Television With A Long Name", frame: CGRect(x: 4160, y: 0, width: 1920, height: 1080), room: CGRect(x: 4160, y: 0, width: 1920, height: 1080))]
        let dark = try await picture(desktop(), size), light = try await picture(desktop(light: true), size)
        for count in [2, 3] {
            model.present.there = { Array(all.prefix(count)) }
            model.present.isAllowed = { true }
            model.present.still = { $0.id == 91 ? dark : $0.id == 92 ? light : nil }
            model.present.press()
            try await Task.sleep(for: .milliseconds(100))
            try save(try await picture(PresentChoices(present: model.present).background(Color(hex: 0x2a2d33), in: RoundedRectangle(cornerRadius: 12))), "present-choices-\(count)", folder)
            model.present.choosing = false
        }

        for (name, back, still, hover) in [("present-screen", dark, false, false), ("present-screen-light", light, true, true)] {
            let root = CALayer(), rim = PresentRim(still: still)
            root.bounds = CGRect(origin: .zero, size: size)
            root.contents = back
            rim.frame = root.bounds
            rim.layout()
            root.addSublayer(try XCTUnwrap(rim.layer))
            let layer = AVSampleBufferDisplayLayer(), face = SnippetFaceView(layer)
            // A frame of a camera isn't drawn in memory, so a picture stands in for it.
            let stand = CALayer()
            stand.contents = try person()
            stand.contentsGravity = .resizeAspectFill
            face.frame = SnippetPlaces.faceStart(on: CGRect(origin: .zero, size: size), right: true)
            face.layout()
            stand.frame = face.bounds
            stand.masksToBounds = true
            layer.superlayer?.insertSublayer(stand, above: layer)
            if hover {
                let buttons = try await picture(PresentControls(app: model)), on = CALayer(), w = Double(buttons.width) / 2, h = Double(buttons.height) / 2
                on.contents = buttons
                on.frame = CGRect(x: (face.bounds.width - w) / 2, y: face.bounds.height * 0.1, width: w, height: h)
                face.layer?.addSublayer(on)
            }
            root.addSublayer(try XCTUnwrap(face.layer))
            face.layer?.frame = face.frame
            let image = try draw(root, scale: 2)
            try save(image, name, folder)
            try save(try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: 700, height: 440))), name + "-corner", folder)
            try save(try XCTUnwrap(image.cropping(to: CGRect(x: 2500, y: 1300, width: 700, height: 700))), name + "-face", folder)
        }
    }

    // MARK: With people in it

    private func person(hue: Double) throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        DrawnTakes.person(c, CGSize(width: 1280, height: 720), hue: hue, sway: 0)
        return try XCTUnwrap(c.makeImage())
    }

    private func canvas(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(c)
        return try XCTUnwrap(c.makeImage())
    }

    /// Fills `r` with the middle of the picture.
    private func cover(_ c: CGContext, _ image: CGImage, _ r: CGRect) {
        let k = max(r.width / Double(image.width), r.height / Double(image.height)), w = Double(image.width) * k, h = Double(image.height) * k
        c.draw(image, in: CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
    }

    private static let hues = [0.08, 0.33, 0.86, 0.14]
    private static let names = ["Sam", "Dana", "Alexandra Montgomery-Whitfield", "Lee"]

    /// The desktop as you see it while you present: your face, your guests and the card at the door.
    private func scene(_ name: String, _ size: CGSize, _ guests: Int, face d: Double, door: PresentModel.Door?, faces: NSImage? = nil, hover: Int? = nil, _ folder: URL) async throws {
        let screen = CGRect(origin: .zero, size: size), room = CGRect(x: 0, y: 60, width: size.width, height: size.height - 85)
        let root = CALayer()
        root.bounds = screen
        root.contents = try await picture(desktop(), size)
        let rim = PresentRim(still: true)
        rim.frame = screen
        rim.layout()
        root.addSublayer(try XCTUnwrap(rim.layer))
        let mine = SnippetPlaces.faceStart(on: room, right: true, size: d)
        let layer = AVSampleBufferDisplayLayer(), face = SnippetFaceView(layer), stand = CALayer()
        stand.contents = try person()
        stand.contentsGravity = .resizeAspectFill
        stand.masksToBounds = true
        face.frame = mine
        face.layout()
        stand.frame = face.bounds
        layer.superlayer?.insertSublayer(stand, above: layer)
        if hover != nil {
            let buttons = try await picture(PresentControls(app: AppModel(engine: PretendEngine()))), on = CALayer(), w = Double(buttons.width) / 2, h = Double(buttons.height) / 2
            on.contents = buttons
            on.frame = CGRect(x: (d - w) / 2, y: d * 0.1, width: w, height: h)
            face.layer?.addSublayer(on)
        }
        root.addSublayer(try XCTUnwrap(face.layer))
        face.layer?.frame = mine
        var circles: [CGRect] = [], keep: [NSWindow] = []
        defer { keep.forEach { $0.close() } }
        let view = PresentGuestView(), page = NSView()
        if guests > 0 {
            let row = PresentPlaces.row(guests, size: PresentPlaces.guest(guests, face: d, in: screen), at: nil, beside: mine, in: screen), all = row.rect
            circles = row.circles
            // What the page draws: each guest in their place, and nothing between.
            let pictures = try Self.hues.prefix(guests).map { try person(hue: $0) }
            page.wantsLayer = true
            page.layer?.contents = try canvas(CGSize(width: all.width * 2, height: all.height * 2)) { c in
                for (circle, image) in zip(row.circles, pictures) {
                    let r = CGRect(x: (circle.minX - all.minX) * 2, y: (circle.minY - all.minY) * 2, width: circle.width * 2, height: circle.height * 2)
                    c.saveGState()
                    c.addEllipse(in: r)
                    c.clip()
                    cover(c, image, r)
                    c.restoreGState()
                }
            }
            // A view's layers are only put together inside a window. This one is never shown.
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: all.size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            keep.append(window)
            view.hold(page)
            view.show(row.circles.enumerated().map { i, c in (Self.names[i], CGRect(x: (c.minX - all.minX) / all.width, y: (all.maxY - c.maxY) / all.height, width: c.width / all.width, height: c.height / all.height)) })
            view.layout()
            view.grip.reveal(hover)
            view.displayIfNeeded()
            CATransaction.flush()
            root.addSublayer(try XCTUnwrap(view.layer))
            view.layer?.frame = all
        }
        if let door {
            let card = try await picture(PresentDoor(says: door, face: faces)), on = CALayer(), pad = PresentDoor.room
            let inner = CGSize(width: Double(card.width) / 2 - pad * 2, height: Double(card.height) / 2 - pad * 2)
            on.contents = card
            on.frame = PresentPlaces.card(inner, near: mine, over: [mine] + circles, in: room).insetBy(dx: -pad, dy: -pad)
            root.addSublayer(on)
        }
        let image = try draw(root, scale: 1)
        try save(image, name, folder)
    }

    func testDesktopWithPeople() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), big = CGSize(width: 1600, height: 1000), small = CGSize(width: 1440, height: 900)
        let sam = CallKnock(id: "visitor-a", name: "Sam", proof: "", visit: "1"), long = CallKnock(id: "visitor-b", name: "Alexandra Montgomery-Whitfield", proof: "", visit: "2")
        let face = NSImage(cgImage: try person(hue: 0.08), size: CGSize(width: 160, height: 90))
        try await scene("people-1-door", big, 1, face: 270, door: .knock(sam, more: 0, letting: false), faces: face, hover: 0, folder)
        try await scene("people-0-cant", big, 0, face: 270, door: .cant("Add a call server in Settings before people can join."), folder)
        try await scene("people-0-copied", big, 0, face: 270, door: .copied, folder)
        try await scene("people-2-letting", big, 2, face: 270, door: .knock(long, more: 2, letting: true), folder)
        try await scene("people-4-small-large", small, 4, face: 378, door: .knock(sam, more: 1, letting: false), faces: face, folder)
        try await scene("people-4", big, 4, face: 270, door: nil, hover: 2, folder)
    }

    /// The five views with one, two and four guests, placed as the take places them.
    func testViewsWithPeople() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), keys = ["presentView", "presentGuestPlace", "presentFacePlace", "presentFaceSize", "presentMonitors", "frame", "recordingsFolder"]
        let was = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shots-\(UUID().uuidString)")
        defer { for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }; try? FileManager.default.removeItem(at: dir) }
        let engine = PretendEngine(), model = AppModel(engine: engine), present = model.present
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        let monitor = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
        var ids: [String] = []
        model.scene.podcast = true
        present.there = { [monitor] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.cards = { ids }
        present.share = { _ in model.scene.screen.onChange?(monitor.frame.size, nil) }
        present.unshare = { model.scene.screen.onChange?(nil, nil) }
        model.record()
        present.press()
        for _ in 0..<300 where !present.isOn { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(present.isOn)
        let screen = try await picture(desktop(), CGSize(width: 960, height: 540)), me = try person(), others = try Self.hues.map { try person(hue: $0) }
        let size = CGSize(width: 960, height: 540), all = ["guest-a", "guest-b", "guest-c", "guest-d"]
        for n in [1, 2, 4] {
            ids = Array(all.prefix(n))
            model.scene.linkedChanged(ids)
            present.guestsChanged()
            try await Task.sleep(for: .milliseconds(50))
            for view in PresentView.allCases {
                present.setView(view)
                engine.currentTime += 1
                let places = model.scene.scene.places(in: size) { $0.isScreen ? monitor.frame.size : CGSize(width: 1280, height: 720) }
                let image = try canvas(size) { c in
                    c.setFillColor(CGColor(red: 0.09, green: 0.09, blue: 0.1, alpha: 1))
                    c.fill(CGRect(origin: .zero, size: size))
                    for p in places {
                        func up(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height) }
                        let image: CGImage = switch p.source { case .screen: screen; case .guest(let id): others[all.firstIndex(of: id)!]; default: me }
                        c.saveGState()
                        let radius = min(p.radius, p.box.width / 2, p.box.height / 2)
                        c.addPath(CGPath(roundedRect: up(p.box), cornerWidth: radius, cornerHeight: radius, transform: nil))
                        c.clip()
                        cover(c, image, up(p.picture))
                        c.restoreGState()
                    }
                }
                try save(image, "view-\(n)-\(view.rawValue)", folder)
            }
        }
        model.cancelTake()
        try await Task.sleep(for: .milliseconds(100))
        present.menu.present = nil
    }
}
