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

    // MARK: The chat

    /// A desktop with much going on behind the chat.
    private func busy(_ size: CGSize) throws -> CGImage {
        try canvas(size) { c in
            var seed: UInt64 = 7
            func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
            c.setFillColor(NSColor(white: 0.5, alpha: 1).cgColor)
            c.fill(CGRect(origin: .zero, size: size))
            for _ in 0..<520 {
                c.setFillColor(NSColor(hue: Double(next(100)) / 100, saturation: Double(next(90)) / 100, brightness: 0.2 + Double(next(80)) / 100, alpha: 1).cgColor)
                let r = CGRect(x: next(Int(size.width)) - 80, y: next(Int(size.height)) - 40, width: 30 + next(260), height: 10 + next(next(3) == 0 ? 180 : 30))
                if next(4) == 0 { c.fillEllipse(in: r) } else { c.fill(r) }
            }
        }
    }

    /// The block as it is drawn, without its glass: a real blur of what is behind a window can't be drawn in memory.
    private func chatPicture(_ view: PresentChatView, _ size: CGSize) async throws -> CGImage {
        let window = Sharp(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        view.glass.isHidden = true
        window.contentView = view
        defer { window.contentView = nil; window.close() }
        view.frame = CGRect(origin: .zero, size: size)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        return try XCTUnwrap(rep.cgImage)
    }

    /// The glass, made up here with the block's own mask and tint: what is behind is blurred and darkened the way macOS's dark material does, then tinted.
    private func iced(_ back: CGImage, _ at: CGRect, scale: Double) throws -> CGImage {
        let px = CGRect(x: at.minX * scale, y: at.minY * scale, width: at.width * scale, height: at.height * scale)
        let all = CIImage(cgImage: back)
        let soft = all.clampedToExtent().applyingGaussianBlur(sigma: 24 * scale).cropped(to: all.extent)
        let ci = CIContext()
        let blurred = try XCTUnwrap(ci.createCGImage(soft, from: px))
        let mask = IcedGlass.mask()
        return try canvas(px.size) { c in
            c.draw(blurred, in: CGRect(origin: .zero, size: px.size))
            // The material, then the tint over it.
            c.setFillColor(NSColor(white: 0.13, alpha: 0.48).cgColor)
            c.fill(CGRect(origin: .zero, size: px.size))
            c.setFillColor(IcedGlass.tint.cgColor)
            c.fill(CGRect(origin: .zero, size: px.size))
            c.setBlendMode(.destinationIn)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            c.scaleBy(x: scale, y: scale)
            mask.draw(in: CGRect(origin: .zero, size: at.size), from: .zero, operation: .destinationIn, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    func testChat() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: out), screen = CGSize(width: 1440, height: 900), scale = 2.0
        let model = AppModel(engine: PretendEngine()), chat = model.call.chat
        chat.there = { ["a", "b", "c"] }
        let start = Calendar.current.date(bySettingHour: 16, minute: 17, second: 0, of: Date())!
        let said: [(String?, String, String, Bool, Int)] = [
            ("a", "Sam", "can you hear me ok?", false, 0),
            (nil, "You", "loud and clear", false, 0),
            ("b", "Dana", "the numbers on this slide look different from the deck you sent yesterday, which one is right?", false, 1),
            (nil, "You", "this one. I updated it this morning", false, 1),
            ("c", "Alexandra Montgomery-Whitfield", "**not bold** https://example.com stays as it is", false, 2),
            ("a", "Sam", "can we go back one?", true, 3),
            ("b", "Dana", "perfect, thank you", false, 3)]
        chat.show(said.map { ChatLine(at: start.addingTimeInterval(Double($0.4) * 60), from: $0.0, to: nil, name: $0.1, text: $0.2, only: $0.3) })

        let dark = try await picture(desktop(), screen)
        // A page that is white all over, a dark desktop, and much going on.
        let plain = try canvas(CGSize(width: screen.width * scale, height: screen.height * scale)) { c in
            c.setFillColor(.white)
            c.fill(CGRect(x: 0, y: 0, width: screen.width * scale, height: screen.height * scale))
            c.setFillColor(NSColor(white: 0.25, alpha: 1).cgColor)
            for i in 0..<48 { c.fill(CGRect(x: 90, y: screen.height * scale - 120 - Double(i) * 36, width: [1500.0, 1100, 1320, 900][i % 4], height: 14)) }
        }
        let black = try canvas(CGSize(width: screen.width * scale, height: screen.height * scale)) { c in
            c.draw(dark, in: CGRect(x: 0, y: 0, width: screen.width * scale, height: screen.height * scale))
            c.setFillColor(NSColor(white: 0.02, alpha: 0.75).cgColor)
            c.fill(CGRect(x: 0, y: 0, width: screen.width * scale, height: screen.height * scale))
        }
        let much = try busy(CGSize(width: screen.width * scale, height: screen.height * scale))

        let usual = CGRect(origin: CGPoint(x: 100, y: 90), size: ChatPlaces.usual)
        let shots: [(String, CGImage, CGRect, Bool)] = [
            ("chat-light", plain, usual, true), ("chat-dark", black, usual, false), ("chat-busy", much, usual, false),
            ("chat-small", plain, CGRect(origin: usual.origin, size: ChatPlaces.least), false),
            ("chat-large", much, CGRect(x: 60, y: 90, width: screen.width * ChatPlaces.most, height: screen.height * ChatPlaces.most), false)]
        for (name, back, at, over) in shots {
            let view = PresentChatView(model.present)
            view.close.isHidden = !over
            let words = try await chatPicture(view, at.size), glass = try iced(back, at, scale: scale)
            let whole = try canvas(CGSize(width: screen.width * scale, height: screen.height * scale)) { c in
                c.draw(back, in: CGRect(x: 0, y: 0, width: screen.width * scale, height: screen.height * scale))
                let px = CGRect(x: at.minX * scale, y: at.minY * scale, width: at.width * scale, height: at.height * scale)
                c.draw(glass, in: px)
                c.draw(words, in: px)
            }
            // What is around it too. An image counts from the top.
            let around = at.insetBy(dx: -50, dy: -50)
            let cut = name == "chat-large" ? whole : try XCTUnwrap(whole.cropping(to: CGRect(x: around.minX * scale, y: (screen.height - around.maxY) * scale, width: around.width * scale, height: around.height * scale)))
            try save(cut, name, folder)
        }

        // Hidden, with three new: the number on your face, and the face's buttons.
        model.present.inStream = { true }
        for (name, d) in [("chat-hidden-3-new", 270.0), ("chat-hidden-3-new-small-face", 175.0)] {
            let layer = AVSampleBufferDisplayLayer(), face = SnippetFaceView(layer), stand = CALayer(), root = CALayer()
            stand.contents = try person()
            stand.contentsGravity = .resizeAspectFill
            stand.masksToBounds = true
            face.controls = SnippetHost(rootView: PresentControls(app: model))
            face.badge = 3
            face.frame = CGRect(x: 30, y: 30, width: d, height: d)
            face.layout()
            let buttons = try XCTUnwrap(face.controls), image = try await picture(PresentControls(app: model)), on = CALayer()
            stand.frame = face.bounds
            layer.superlayer?.insertSublayer(stand, above: layer)
            on.contents = image
            on.frame = buttons.frame
            root.bounds = CGRect(x: 0, y: 0, width: d + 60, height: d + 60)
            root.contents = try canvas(CGSize(width: (d + 60) * 2, height: (d + 60) * 2)) { c in
                c.setFillColor(NSColor(white: 0.93, alpha: 1).cgColor)
                c.fill(CGRect(x: 0, y: 0, width: (d + 60) * 2, height: (d + 60) * 2))
            }
            let circle = try XCTUnwrap(face.layer)
            circle.addSublayer(on)
            // Its number is a view of its own: drawn here where the view has it.
            let badge = try XCTUnwrap(face.subviews.first { $0 !== buttons && $0.subviews.first is NSTextField })
            let pill = try await chatBadge(badge)
            let number = CALayer()
            number.contents = pill
            number.frame = badge.frame
            number.zPosition = 20
            circle.addSublayer(number)
            root.addSublayer(circle)
            circle.frame = CGRect(x: 30, y: 30, width: d, height: d)
            try save(try draw(root, scale: 3), name, folder)
        }
    }

    private func chatBadge(_ view: NSView) async throws -> CGImage {
        let window = Sharp(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        let copy = NSView(frame: view.bounds)
        copy.wantsLayer = true
        copy.layer?.backgroundColor = view.layer?.backgroundColor
        copy.layer?.cornerRadius = view.layer?.cornerRadius ?? 0
        copy.layer?.borderColor = view.layer?.borderColor
        copy.layer?.borderWidth = view.layer?.borderWidth ?? 0
        let text = try XCTUnwrap(view.subviews.first as? NSTextField), words = NSTextField(labelWithString: text.stringValue)
        (words.font, words.textColor, words.alignment, words.frame) = (text.font, text.textColor, .center, text.frame)
        copy.addSubview(words)
        window.contentView = copy
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(100))
        let rep = try XCTUnwrap(copy.bitmapImageRepForCachingDisplay(in: copy.bounds))
        copy.cacheDisplay(in: copy.bounds, to: rep)
        return try XCTUnwrap(rep.cgImage)
    }
}
