import AVFoundation
import CoreImage
import Document
import ImageIO
import UniformTypeIdentifiers

/// Looks at layers as they really are in the finished frame: pictures for whoever made them, and what the app can tell by itself.
package struct LayerCheck {
    package struct Sheet {
        package let layer: Layer
        /// In the edited video.
        package let seconds: [Double]
        /// The middle moment large, the first and the last small.
        package let jpeg: Data
    }

    package var sheets: [Sheet] = []
    package var frame = CGSize.zero
    /// The ones whose frames couldn't be drawn, in words.
    package var failed: [String] = []

    /// Sharp enough for a phone video, a 4K one and zooming in: at least twice the pixels it is drawn at, with the short side of the video counted as 1080.
    package static let sharp = 2.0

    /// The size a layer's file is drawn at in a frame, whole inside its box.
    package static func drawn(_ size: CGSize, in box: Layer.Box, frame: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let k = min(frame.width * box.width / size.width, frame.height * box.height / size.height)
        return CGSize(width: size.width * k, height: size.height * k)
    }

    /// What is wrong with one file in one place, in words that say what to do. nil: nothing.
    package static func problem(_ l: Layer, file size: CGSize, moves: Bool, frame: CGSize) -> String? {
        guard l.kind == .picture || l.kind == .graphic || l.kind == .caption, size.width > 0, frame.width > 0 else { return nil }
        let name = "\u{201C}\(l.label)\u{201D}", at = drawn(size, in: l.box, frame: frame)
        if l.box.x <= 0.01, l.box.y <= 0.01, l.box.x + l.box.width >= 0.99, l.box.y + l.box.height >= 0.99, at.width < frame.width * 0.98 || at.height < frame.height * 0.98 {
            return "\(name) is meant for the whole frame, but its shape is another one, so \(at.width < frame.width * 0.98 ? "the sides stay" : "the top and bottom stay") open. The frame is \(Int(frame.width)) by \(Int(frame.height)). Make it in that shape."
        }
        // One from the internet is as large as it was ever made. Asking for more only leaves it out.
        if l.asset?.file.split(separator: "/").last?.hasPrefix("gif-") == true { return nil }
        // A moving one can't be shown larger than the video it's in, so it needs what the video has. A still one is often looked at, zoomed and reused.
        // Pictures are opened at most 3840 long, so more than that can't be asked.
        let k = min(moves ? 1 : sharp * min(1, 1080 / min(frame.width, frame.height)), 3840 / max(at.width, at.height)), need = CGSize(width: at.width * k, height: at.height * k)
        guard size.width < need.width * 0.97 else { return nil }
        return "\(name) is too small to be sharp: it is \(Int(size.width)) by \(Int(size.height)) pixels, and where it is it needs \(Int(need.width.rounded(.up))) by \(Int(need.height.rounded(.up))). Make or fetch it larger."
    }

    /// What the app can tell by itself about these layers of an opened take.
    package static func problems(_ ids: Set<String>, _ t: Timeline, _ media: EditMedia) -> [String] {
        let frame = media.frameSize(t), runs = t.layerRuns(media.pieces(t))
        var out: [String] = []
        for l in (t.layers ?? []) where ids.contains(l.id) && l.isUsable && !l.isHidden {
            let name = "\u{201C}\(l.label)\u{201D}"
            guard runs.contains(where: { $0.layer.id == l.id }) else { out.append("\(name) never shows: that part of the take is cut."); continue }
            let file = media.layerMedia(l)
            if let why = file?.missing { out.append("\(name) doesn't show. \(why)"); continue }
            if let file, let size = file.size, let p = problem(l, file: size, moves: file.length != nil, frame: frame) { out.append(p) }
            guard l.kind?.isPlaced == true else { continue }
            for n in t.notes ?? [] where !n.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && n.start < l.end && (n.end ?? .infinity) > l.start {
                let a = CGRect(x: n.x, y: n.y, width: n.width, height: n.height), b = CGRect(x: l.box.x, y: l.box.y, width: l.box.width, height: l.box.height), both = a.intersection(b)
                if !both.isNull, both.width * both.height > 0.02 * b.width * b.height { out.append("\(name) is under the note \u{201C}\(n.text.prefix(60))\u{201D}, which is still there and hides it while editing. If it was made for that note, give the note's id. If not, place it beside it.") }
            }
        }
        return out
    }

    /// The pictures, for these layers in order. One that never shows has none.
    package static func sheets(_ ids: [String], _ t: Timeline, _ media: EditMedia) async throws -> LayerCheck {
        var out = LayerCheck()
        out.frame = media.frameSize(t)
        let pieces = media.pieces(t), runs = t.layerRuns(pieces)
        guard media.hasPicture, !runs.isEmpty else { return out }
        let built = try media.build(t, pieces: pieces, picture: true, voice: false)
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        let k = min(1, 1280 / max(out.frame.width, out.frame.height))
        maker.maximumSize = CGSize(width: out.frame.width * k, height: out.frame.height * k)
        for id in ids {
            let own = runs.filter { $0.layer.id == id }
            guard let first = own.first, let last = own.last, let long = own.max(by: { $0.length < $1.length }) else { continue }
            // It may still be coming in at its very start. A transition has to be right from there.
            let lead = first.layer.kind == .transition ? 0 : min(0.35, first.length * 0.2)
            let times = [first.start + lead, (long.start + long.end) / 2, max(last.start, last.end - 0.05)]
            var images: [CGImage] = []
            do { for s in times { images.append(try await maker.image(at: EditMedia.time(s)).image) } } catch is CancellationError { throw CancellationError() } catch { images = [] }
            guard let jpeg = sheet(images) else { out.failed.append("\u{201C}\(first.layer.label)\u{201D} couldn't be drawn. Its file may be damaged. Make it again."); continue }
            out.sheets.append(.init(layer: first.layer, seconds: times, jpeg: jpeg))
        }
        return out
    }

    private static func sheet(_ images: [CGImage]) -> Data? {
        guard images.count == 3 else { return nil }
        let w = images[1].width, h = images[1].height, tall = h > w, gap = 8
        // Small ones under a wide frame, beside a tall one.
        let size = tall ? (w + gap + (w - gap) / 2, h) : (w, h + gap + (h - gap) / 2)
        guard let c = CGContext(data: nil, width: size.0, height: size.1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: size.0, height: size.1))
        c.interpolationQuality = .high
        let (sw, sh) = tall ? ((w - gap) / 2, (h - gap) / 2) : ((w - gap) / 2, (h - gap) / 2)
        if tall {
            c.draw(images[1], in: CGRect(x: 0, y: 0, width: w, height: h))
            c.draw(images[0], in: CGRect(x: w + gap, y: h - sh, width: sw, height: sh))
            c.draw(images[2], in: CGRect(x: w + gap, y: 0, width: sw, height: sh))
        } else {
            c.draw(images[1], in: CGRect(x: 0, y: size.1 - h, width: w, height: h))
            c.draw(images[0], in: CGRect(x: 0, y: 0, width: sw, height: sh))
            c.draw(images[2], in: CGRect(x: w - sw, y: 0, width: sw, height: sh))
        }
        let data = NSMutableData()
        guard let image = c.makeImage(), let to = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(to) ? data as Data : nil
    }
}
