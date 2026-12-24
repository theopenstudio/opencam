import AVFoundation
import CoreImage
import CoreText
@testable import Document
@testable import Render
import XCTest

/// Made-up takes with a camera and a screen of any size, to compare exports of the same edit. Nothing in them is real, and nothing is heard.
enum SizedTakes {
    static let magenta = CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1), green = CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
    static let yellow = CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1), blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    /// Checkerboards that a mask hides, as shares of their own picture from the top left.
    static let onScreen = CGRect(x: 0.6, y: 0.62, width: 0.2, height: 0.2), onMe = CGRect(x: 0.42, y: 0.42, width: 0.14, height: 0.16)

    static func picture(_ size: CGSize, _ draw: (CGContext, CGSize) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(c, size)
        return c.makeImage()!
    }

    static func checks(_ c: CGContext, _ s: CGSize, _ r: CGRect, _ a: CGColor, _ b: CGColor) {
        let box = CGRect(x: r.minX * s.width, y: (1 - r.maxY) * s.height, width: r.width * s.width, height: r.height * s.height), cell = box.height / 8
        for i in 0..<Int((box.width / cell).rounded(.up)) { for j in 0..<8 {
            c.setFillColor((i + j) % 2 == 0 ? a : b)
            c.fill(CGRect(x: box.minX + Double(i) * cell, y: box.minY + Double(j) * cell, width: cell, height: cell).intersection(box))
        } }
    }

    static func write(_ c: CGContext, _ text: String, _ font: String, _ size: Double, _ at: CGPoint, _ color: CGColor) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil), .init(kCTForegroundColorAttributeName as String): color]))
        c.textPosition = at
        CTLineDraw(line, c)
    }

    /// A drawn person before a wall.
    static func me(_ size: CGSize) -> CGImage {
        picture(size) { c, s in
            DrawnTakes.face(c, s, chin: CGPoint(x: 0.5, y: 0.72), tall: 0.42)
            checks(c, s, onMe, yellow, blue)
        }
    }

    /// A page of small code, as on a laptop's own screen.
    static func screen(_ size: CGSize) -> CGImage {
        picture(size) { c, s in
            c.setFillColor(CGColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
            c.setFillColor(CGColor(srgbRed: 0.2, green: 0.23, blue: 0.3, alpha: 1)); c.fill(CGRect(x: 0, y: s.height - 56, width: s.width, height: 56))
            let ink = CGColor(srgbRed: 0.1, green: 0.1, blue: 0.14, alpha: 1), words = ["let", "total", "=", "items.map(\\.price)", "return", "if", "count > 128", "{", "}", "// keep this readable", "illi1lI|", "for row in 0..<rows"]
            var y = s.height - 56 - 34.0, n = 0
            while y > 20 {
                var x = 40.0
                while x < s.width - 260 { write(c, words[n % words.count], "Menlo-Regular", 20, CGPoint(x: x, y: y), ink); x += 250; n += 5 }
                y -= 30; n += 1
            }
            checks(c, s, onScreen, magenta, green)
        }
    }

    static func buffer(_ image: CGImage) -> CVPixelBuffer {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        CVPixelBufferLockBaseAddress(out!, [])
        let c = CGContext(data: CVPixelBufferGetBaseAddress(out!), width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(out!), space: image.colorSpace!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        CVPixelBufferUnlockBaseAddress(out!, [])
        return out!
    }

    /// `REC_1.mov` in `dir`, its mic file, and its screen file.
    static func make(_ dir: URL, camera: CGSize, screen: CGSize?, seconds: Double, fps: Int = 10, codec: AVVideoCodecType = .proRes422) async throws -> URL {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let movie = dir.appendingPathComponent("REC_1.mov"), a = buffer(me(camera))
        try await LayerRenderTests.movie(movie, size: camera, codec: codec, seconds: seconds, fps: fps) { _ in a }
        if let screen {
            let b = buffer(Self.screen(screen))
            try await LayerRenderTests.movie(SceneFile.screenURL(for: movie), size: screen, codec: codec, seconds: seconds, fps: fps) { _ in b }
        }
        try LayerRenderTests.tone(dir.appendingPathComponent("REC_1.WAV"), seconds: seconds, level: 0.001)
        return movie
    }

    /// The edits that a size could change: captions of three kinds, a picture, B-roll, masks, a zoom and a transition.
    static func layers() -> [Layer] {
        func layer(_ kind: Layer.Kind, _ start: Double, _ end: Double, _ box: Layer.Box) -> Layer { var l = Layer(kind, start: start, end: end, by: "j1"); l.box = box; return l }
        var title = layer(.caption, 0, 2, .init(x: 0.05, y: 0.03, width: 0.9, height: 0.12))
        title.words = "Every *size* looks the same"; title.style = "Editorial"; title.enter = .cut
        var pill = layer(.caption, 0, 2, .init(x: 0.05, y: 0.86, width: 0.9, height: 0.1))
        pill.words = "A *pill* and 42 more"; pill.style = "Soft pill"; pill.enter = .cut
        var said = layer(.caption, 0, 2, .init(x: 0.62, y: 0.3, width: 0.35, height: 0.3))
        said.words = "small words *big* ones here"; said.style = "Magazine"; said.show = .rows; said.enter = .cut
        var logo = layer(.picture, 0, 2, .init(x: 0.03, y: 0.4, width: 0.12, height: 0.12))
        logo.asset = .init(job: "j1", file: "logo.png"); logo.enter = .cut
        var zoom = Layer(.zoom, start: 2, end: 3, by: "j1")
        zoom.amount = 1.6; zoom.enter = .cut
        var door = Layer(.transition, start: 3, end: 4, by: "j1")
        door.transition = .barDoor
        return [title, pill, said, logo, zoom, door]
    }

    static func logo(_ dir: URL) throws {
        let folder = dir.appendingPathComponent("jobs/j1/assets"), image = picture(CGSize(width: 300, height: 300)) { c, s in
            c.setFillColor(CGColor(srgbRed: 0.9, green: 0.35, blue: 0.2, alpha: 1)); c.fillEllipse(in: CGRect(x: 10, y: 10, width: 280, height: 280))
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let d = CGImageDestinationCreateWithURL(folder.appendingPathComponent("logo.png") as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(d))
    }

    static func open(_ movie: URL, _ t: Timeline, room: RoomLook? = nil) async throws -> (EditMedia, Timeline) {
        var media = try await EditMedia.open(movie: movie, wav: EditMedia.wav(of: movie)), t = t
        if let room { media.room = room; t.room = .init(id: room.id, name: "Grid", at: 0) }
        await media.openLayers(t, original: true, assets: NoLayerAssets())
        return (media, t)
    }

    /// A frame expansion's picture: walls with a grid, so a change of scale would show.
    static func room(tall: Bool = false) -> RoomLook {
        let size = tall ? RoomCanvas.tallSize : RoomCanvas.size
        let image = picture(size) { c, s in
            c.setFillColor(CGColor(srgbRed: 0.35, green: 0.42, blue: 0.4, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
            c.setFillColor(CGColor(srgbRed: 0.6, green: 0.65, blue: 0.6, alpha: 1))
            for i in 0..<20 { c.fill(CGRect(x: Double(i) * 200, y: 0, width: 24, height: s.height)); c.fill(CGRect(x: 0, y: Double(i) * 200, width: s.width, height: 24)) }
        }
        return RoomLook(id: UUID(), room: image, desk: nil, place: tall ? CGRect(x: 0, y: 0.3, width: 1, height: 0.4) : CGRect(x: 0.2, y: 0.17, width: 0.6, height: 0.6), match: nil)
    }

    static func frame(_ url: URL, _ at: Double) async throws -> CGImage {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await maker.image(at: EditMedia.time(at)).image
    }

    /// RGBA bytes, stretched to `w` x `h`.
    static func bytes(_ image: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: w * h * 4)
        let c = CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return p
    }
}
