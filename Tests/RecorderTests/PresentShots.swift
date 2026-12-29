import AppKit
import AVFoundation
import Call
import Metal
import QuartzCore
@testable import Capture
@testable import Document
@testable import Recorder
import CoreImage
import SwiftUI
import XCTest

/// Pictures of Present, when RECORDER_SHOTS names a folder. Drawn in memory: no window is on the screen, and the desktop is made up.
@MainActor
final class PresentShots: XCTestCase {
    final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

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

    func save(_ image: CGImage, _ name: String, _ folder: URL) throws {
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// Layers as macOS draws them, masks and wheels of color too, into memory.
    func draw(_ root: CALayer, scale: CGFloat, at time: CFTimeInterval = CACurrentMediaTime()) throws -> CGImage {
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

        for (name, back, still) in [("present-screen", dark, false), ("present-screen-light", light, true)] {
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
            root.addSublayer(try XCTUnwrap(face.layer))
            face.layer?.frame = face.frame
            let image = try draw(root, scale: 2)
            try save(image, name, folder)
            try save(try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: 700, height: 440))), name + "-corner", folder)
            try save(try XCTUnwrap(image.cropping(to: CGRect(x: 2500, y: 1300, width: 700, height: 700))), name + "-face", folder)
        }
    }

    // MARK: With people in it

    func person(hue: Double) throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        DrawnTakes.person(c, CGSize(width: 1280, height: 720), hue: hue, sway: 0)
        return try XCTUnwrap(c.makeImage())
    }

    func canvas(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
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

    /// The desktop as you see it while you present: your face and your guests.
    private func scene(_ name: String, _ size: CGSize, _ guests: Int, face d: Double, hover: Int? = nil, _ folder: URL) async throws {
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
        let image = try draw(root, scale: 1)
        try save(image, name, folder)
    }

    func testDesktopWithPeople() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), big = CGSize(width: 1600, height: 1000), small = CGSize(width: 1440, height: 900)
        try await scene("people-1", big, 1, face: 270, hover: 0, folder)
        try await scene("people-4-small-large", small, 4, face: 378, folder)
        try await scene("people-4", big, 4, face: 270, hover: 2, folder)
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

    // MARK: The pill, what opens from it and its notices

    enum Desk: String, CaseIterable { case dark, busy, white }

    private static let room = CGSize(width: 1100, height: 760)

    func desk(_ kind: Desk, _ size: CGSize) throws -> CGImage {
        try canvas(CGSize(width: size.width * 2, height: size.height * 2)) { c in
            c.scaleBy(x: 2, y: 2)
            c.setFillColor(kind == .dark ? NSColor(white: 0.07, alpha: 1).cgColor : .white)
            c.fill(CGRect(origin: .zero, size: size))
            if kind == .busy {
                var seed: UInt64 = 7
                func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
                for _ in 0..<420 {
                    c.setFillColor(NSColor(hue: Double(next(100)) / 100, saturation: Double(next(90)) / 100, brightness: 0.25 + Double(next(75)) / 100, alpha: 1).cgColor)
                    let r = CGRect(x: next(Int(size.width)) - 80, y: next(Int(size.height)) - 40, width: 30 + next(240), height: 10 + next(next(3) == 0 ? 160 : 30))
                    if next(4) == 0 { c.fillEllipse(in: r) } else { c.fill(r) }
                }
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            let words: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: kind == .dark ? NSColor(white: 0.75, alpha: 1) : .black]
            for i in 0..<Int(size.height / 30) { (String(repeating: "A page of words behind the glass, as any app has them. ", count: 4) as NSString).draw(at: CGPoint(x: 30, y: size.height - 30 - CGFloat(i) * 30), withAttributes: words) }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// What is behind, as the window's blur shows it. A real blur of what is behind a window can't be drawn in memory, so this does what
    /// `.hudWindow` in vibrant dark is made of, read from its layers on macOS 27: a blur of 30 points, colors 1.6 times as strong,
    /// a 0.157 grey at 40 percent over it, and nothing darker than 0.08. `Icy.tint` then goes on top, as in the app.
    func behind(_ desk: CGImage) throws -> CGImage {
        let all = CIImage(cgImage: desk), flat = CIContext(options: [.workingColorSpace: NSNull()])
        let soft = all.clampedToExtent().applyingGaussianBlur(sigma: 60).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.6]).cropped(to: all.extent)
        let blurred = try XCTUnwrap(flat.createCGImage(soft, from: all.extent))
        return try canvas(CGSize(width: desk.width, height: desk.height)) { c in
            let r = CGRect(x: 0, y: 0, width: desk.width, height: desk.height)
            c.draw(blurred, in: r)
            c.setFillColor(NSColor(srgbRed: 0.157, green: 0.157, blue: 0.157, alpha: 0.4).cgColor)
            c.fill(r)
            c.setBlendMode(.lighten)
            c.setFillColor(NSColor(srgbRed: 0.08, green: 0.08, blue: 0.08, alpha: 1).cgColor)
            c.fill(r)
        }
    }

    /// A picture as Core Animation puts it on a screen. `cacheDisplay` adds thin straight lines beside capsules and circles that aren't there.
    func screen(_ view: some View, _ size: CGSize) async throws -> CGImage {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        CATransaction.flush()
        let layer = try XCTUnwrap(host.layer)
        window.contentView = nil
        return try draw(layer, scale: 2)
    }

    /// White words must be readable on the glass over a pure white page.
    func testGlassContrast() async throws {
        _ = NSApplication.shared
        let size = CGSize(width: 320, height: 200)
        let white = try canvas(CGSize(width: size.width * 2, height: size.height * 2)) { c in
            c.setFillColor(.white)
            c.fill(CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2))
        }
        let view = ZStack(alignment: .topLeading) {
            Image(decorative: white, scale: 2)
            VStack(alignment: .leading, spacing: 20) {
                Color.clear.frame(width: 200, height: 40)
                // A button with no words, so its fill can be measured.
                Button {} label: { Color.clear.frame(width: 80) }.buttonStyle(.pill)
            }
            .frame(width: 260, height: 140, alignment: .topLeading).padding(.leading, 0)
            .icy(18).padding(30)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(name: Icy.desk)
        .environment(\.icyStandIn, try behind(white))
        // Read as raw sRGB: `NSBitmapImageRep.colorAt` shifts the gamma.
        let image = try await screen(view, size), w = image.width
        var bytes = [UInt8](repeating: 0, count: w * image.height * 4)
        let into = try XCTUnwrap(CGContext(data: &bytes, width: w, height: image.height, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        into.draw(image, in: CGRect(x: 0, y: 0, width: w, height: image.height))
        func contrast(_ x: Double, _ y: Double) -> Double {
            let at = (Int(y * 2) * w + Int(x * 2)) * 4
            func linear(_ byte: UInt8) -> Double { let v = Double(byte) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 1.05 / (0.2126 * linear(bytes[at]) + 0.7152 * linear(bytes[at + 1]) + 0.0722 * linear(bytes[at + 2]) + 0.05)
        }
        // Plain glass, the highest place words are, and inside a button.
        let plain = contrast(230, 110), top = contrast(230, 41), button = contrast(50, 104)
        print("contrast of white: plain \(plain), 11 points under the top \(top), in a button \(button)")
        XCTAssertEqual(plain, 4.8, accuracy: 0.3)
        XCTAssertGreaterThan(top, 4.4)
        XCTAssertGreaterThan(button, 4.5)
    }

    /// The desktop with your face, the pill where it goes and what opens from it, as the windows place them.
    private func glass(_ name: String, _ kind: Desk, face d: Double = 200, high: Bool = false, shape: FaceShape = .circle,
                       chat: Bool = true, new: Int = 0, paused: Bool = false, door: PresentModel.Door? = nil, open: PresentDrop.Open = .none,
                       lines: ChatModel? = nil, corner: PillPlaces.Place? = nil, noCamera: Bool = false, size screen: CGSize = PresentShots.room, _ folder: URL) async throws {
        let room = CGRect(origin: .zero, size: screen), back = try desk(kind, screen)
        let start = CGRect(x: screen.width - d * shape.ratio - 90, y: high ? screen.height - d - 30 : 40, width: d * shape.ratio, height: d)
        let face = corner == nil ? PillPlaces.over(start, in: room, of: room) : start
        let size = PillPlaces.size(chat: chat), pill = corner.map { PillPlaces.placed($0, size, in: room) } ?? PillPlaces.pill(size, face: face, guests: [], in: room)
        // As `PresentWindows.side` has it.
        let above = corner == nil ? PillPlaces.above(pill, face: face) : pill.midY < room.midY, near = corner == nil ? face : pill
        let clock = ClockModel()
        clock.time = 134
        let pic = try XCTUnwrap(door.map { if case .knock = $0 { try person(hue: 0.08) } else { try person(hue: 0.6) } } ?? person(hue: 0.6))
        var opened = open
        var drop = PresentDrop(door: door, above: above, chat: lines)
        if case .knock? = door { drop.face = NSImage(cgImage: pic, size: CGSize(width: 160, height: 90)) }
        if case .message? = door { drop.tint = ChatTint.guests[1] }
        let notice = door == nil ? 0 : NSHostingController(rootView: drop).sizeThatFits(in: screen).height - Icy.shadow * 2 + PillPlaces.apart
        func most(_ width: Double, _ height: Double) -> Double {
            PillPlaces.most(CGSize(width: width, height: height + notice), pill: pill, above: above, face: near, in: room) - notice
        }
        if case let .all(state, _, _) = open {
            let natural = NSHostingController(rootView: PresentControlsList(state: state)).sizeThatFits(in: CGSize(width: PillPlaces.all, height: 20000)).height
            let shown = min(natural, max(120, most(PillPlaces.all, natural)))
            opened = .all(state, height: shown, scrolls: shown < natural)
        }
        if case .chat = open { opened = .chat(CGSize(width: PillPlaces.chat.width, height: min(PillPlaces.chat.height, max(160, most(PillPlaces.chat.width, PillPlaces.chat.height))))) }
        drop.open = opened
        var dropAt = CGRect.zero
        if door != nil || opened != .none {
            let size = NSHostingController(rootView: drop).sizeThatFits(in: CGSize(width: 4000, height: 20000))
            dropAt = PillPlaces.drop(CGSize(width: size.width - Icy.shadow * 2, height: size.height - Icy.shadow * 2), pill: pill, above: above, face: near, in: room)
            XCTAssertTrue(room.contains(dropAt), name)
        }
        func put(_ view: some View, _ r: CGRect) -> some View {
            view.padding(.leading, r.minX).padding(.top, screen.height - r.maxY).frame(width: screen.width, height: screen.height, alignment: .topLeading)
        }
        let me = try person(hue: 0.58)
        let whole = ZStack(alignment: .topLeading) {
            Image(decorative: back, scale: 2)
            put(Image(decorative: me, scale: 1).resizable().scaledToFill().frame(width: face.width, height: face.height)
                .clipShape(RoundedRectangle(cornerRadius: shape.radius(d), style: .circular))
                .overlay(RoundedRectangle(cornerRadius: shape.radius(d), style: .circular).strokeBorder(.white.opacity(0.7), lineWidth: 2)), face)
            put(PresentPill(still: noCamera ? nil : me, noCamera: noCamera, paused: paused, chat: chat, new: new, open: { if case .all = open { .all } else if case .chat = open { .chat } else { .none } }(), clock: clock).padding(Icy.shadow), pill.insetBy(dx: -Icy.shadow, dy: -Icy.shadow))
            if dropAt != .zero { put(drop, dropAt.insetBy(dx: -Icy.shadow, dy: -Icy.shadow)) }
        }
        .frame(width: screen.width, height: screen.height)
        .coordinateSpace(name: Icy.desk)
        .environment(\.icyStandIn, try behind(back))
        let image = try await self.screen(whole, screen)
        // What is around the pill and what opened, twice the size. An image counts from the top.
        let around = pill.union(dropAt == .zero ? pill : dropAt).insetBy(dx: -40, dy: -40).intersection(room)
        let scale = Double(image.width) / screen.width
        try save(try XCTUnwrap(image.cropping(to: CGRect(x: around.minX * scale, y: (screen.height - around.maxY) * scale, width: around.width * scale, height: around.height * scale))), name, folder)
        if name.hasPrefix("whole") { try save(image, name, folder) }
    }

    private func talk() -> ChatModel {
        let chat = ChatModel()
        chat.there = { ["a", "b"] }
        let start = Calendar.current.date(bySettingHour: 16, minute: 17, second: 0, of: Date())!
        let said: [(String?, String, String)] = [
            ("a", "Sam", "can you hear me ok?"), (nil, "You", "loud and clear"),
            ("b", "Alexandra Montgomery-Whitfield", "here is the deck: https://example.com/decks/quarterly-numbers-v2 and **not bold** stays as it is"),
            (nil, "You", "thanks, opening it now"), ("a", "Sam", "page 4 is the one, see www.example.org")]
        chat.show(said.enumerated().map { i, l in ChatLine(at: start.addingTimeInterval(Double(i) * 60), from: l.0, to: nil, name: l.1, text: l.2, only: false) })
        return chat
    }

    func testPill() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let desk = Monitor(id: 91, name: "Built-in Retina Display", frame: .zero, room: .zero), tv = Monitor(id: 92, name: "A Television With A Long Name", frame: .zero, room: .zero)
        var state = ControlsState(streaming: true, faces: .circle, size: .medium, view: .over, screens: [.init(monitor: desk, on: true, fixed: true), .init(monitor: tv)])
        state.people = [.init(id: "a", name: "Sam"), .init(id: "b", name: "Alexandra Montgomery-Whitfield")]
        var full = state
        (full.mailOpen, full.copied, full.faces, full.way, full.guest, full.muted) = (true, true, .wide, .follow, true, true)
        full.mailNote = "\"sam@example\" isn't an email address."
        full.screens = [.init(monitor: desk, on: true), .init(monitor: tv, on: true)]
        let alone = ControlsState(faces: .square, size: .large, view: .beside)
        let sam = CallKnock(id: "a", name: "Sam", proof: "", visit: "1")
        for kind in Desk.allCases {
            let k = kind.rawValue
            try await glass("pill-\(k)", kind, new: 3, folder)
            try await glass("whole-all-\(k)", kind, open: .all(state, height: 0), folder)
            try await glass("chat-\(k)", kind, open: .chat(PillPlaces.chat), lines: talk(), folder)
            try await glass("notice-copied-\(k)", kind, door: .copied, folder)
            try await glass("notice-knock-\(k)", kind, door: .knock(sam, more: 2, letting: false), folder)
            try await glass("notice-message-\(k)", kind, new: 1, door: .message(from: "b", name: "Dana", text: "the numbers on this slide look different from the deck you sent yesterday, which one is right? https://example.com"), folder)
        }
        try await glass("notice-cant", .white, chat: false, door: .cant("Add a call server in Settings before people can join."), folder)
        try await glass("pill-alone-paused", .white, chat: false, paused: true, folder)
        try await glass("pill-wide-face", .busy, shape: .wide, new: 120, folder)
        try await glass("all-everything", .white, face: 150, open: .all(full, height: 0), size: CGSize(width: 1100, height: 1000), folder)
        try await glass("all-alone", .white, chat: false, open: .all(alone, height: 0), folder)
        try await glass("all-below", .white, high: true, open: .all(state, height: 0), folder)
        try await glass("chat-empty", .white, open: .chat(PillPlaces.chat), lines: ChatModel(), folder)
        try await glass("knock-over-chat", .busy, door: .knock(sam, more: 0, letting: true), open: .chat(PillPlaces.chat), lines: talk(), folder)
        try await glass("whole-under", .white, chat: false, folder)
        try await glass("whole-top-right", .white, chat: false, corner: .init(x: 1, y: 1), folder)
        try await glass("whole-bottom-left-open", .white, chat: false, open: .all(alone, height: 0), corner: .init(x: 0, y: 0), folder)
        try await glass("whole-tip", .busy, chat: false, door: .tip, folder)
        try await glass("pill-no-camera", .white, chat: false, noCamera: true, folder)
        try await glass("whole-small-monitor", .white, face: 170, open: .all(full, height: 0), size: CGSize(width: 800, height: 520), folder)
    }
}
