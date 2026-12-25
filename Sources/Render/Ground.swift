import CoreGraphics
import CoreImage
import Document
import Foundation
import ImageIO

/// The picture behind the tiles, made exactly as large as the frame: it fills it, and what sticks out is cut off evenly.
/// The Stage, the editor, exports and stills all get it from here.
package enum Ground {
    private struct Key: Hashable { let path: String, changed: Date?, bytes: Int?, width: Int, height: Int }
    private static let lock = NSLock()
    /// The last few, newest last. Read once, not for every frame.
    nonisolated(unsafe) private static var made: [(key: Key, image: CGImage)] = []

    /// nil: there is no picture there that can be read.
    package static func image(_ url: URL, size: CGSize) -> CGImage? {
        let w = Int(size.width.rounded()), h = Int(size.height.rounded())
        guard w > 0, h > 0, let facts = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let key = Key(path: url.path, changed: facts[.modificationDate] as? Date, bytes: facts[.size] as? Int, width: w, height: h)
        if let there = lock.withLock({ made.first { $0.key == key }?.image }) { return there }
        guard let image = read(url, w, h) else { return nil }
        lock.withLock {
            made.removeAll { $0.key == key }
            made.append((key, image))
            if made.count > 4 { made.removeFirst() }
        }
        return image
    }

    private static func read(_ url: URL, _ w: Int, _ h: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let a = facts[kCGImagePropertyPixelWidth] as? Double, let b = facts[kCGImagePropertyPixelHeight] as? Double, a > 0, b > 0 else { return nil }
        // Turned the way it was held: 5 to 8 lie on their side.
        let turned = (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5, across = turned ? b : a, down = turned ? a : b
        let k = min(1, max(Double(w) / across, Double(h) / down))
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Int((max(a, b) * k).rounded(.up))]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // In its own colors.
        let own = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: own, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        // Where the picture is see-through, the plain color shows.
        let plain = SceneLayout.backdrop, whole = CGSize(width: w, height: h)
        c.setFillColor(CGColor(srgbRed: plain.0, green: plain.1, blue: plain.2, alpha: 1))
        c.fill(CGRect(origin: .zero, size: whole))
        c.interpolationQuality = .high
        let fill = max(whole.width / CGFloat(image.width), whole.height / CGFloat(image.height)), iw = CGFloat(image.width) * fill, ih = CGFloat(image.height) * fill
        c.draw(image, in: CGRect(x: (whole.width - iw) / 2, y: (whole.height - ih) / 2, width: iw, height: ih))
        return c.makeImage()
    }
}

extension EditMedia {
    /// The pictures behind the tiles in these layouts, by file name. One that is gone is left out: the plain color shows, and nothing fails.
    func grounds(_ scenes: [SceneFile.Change], size: CGSize) -> [String: CIImage] {
        Set(scenes.compactMap(\.scene.behind)).reduce(into: [:]) { out, file in
            out[file] = Layer.find(.init(job: Layer.you, file: file), near: movie).flatMap { Ground.image($0, size: size) }.map { CIImage(cgImage: $0) }
        }
    }
}
