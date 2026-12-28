import AppKit
import AVFoundation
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
}
