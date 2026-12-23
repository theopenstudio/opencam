import AVFoundation
import CoreImage
import CoreText
import Document

/// One layer to draw over the picture, for one stretch of the edited video.
package struct LayerDraw {
    enum Source { case track(CMPersistentTrackID, CGAffineTransform), still(CIImage), words(CIImage), spoken(SpokenCaption), missing(CIImage), zoom, transition }
    let layer: Layer, source: Source
    let start: Double, end: Double
    /// How much of it played before `start`: it only comes in once.
    let played: Double
    /// How long it plays in all, so a transition is open at its end also when a part of it was cut.
    var total = 0.0

    static let enterLength = 0.25

    /// 0 to 1: how far it has come in. Slows down as it arrives.
    func arrived(at t: Double) -> Double {
        guard layer.enter != .cut else { return 1 }
        let x = min(max((t - start + played) / Self.enterLength, 0), 1)
        return 1 - pow(1 - x, 3)
    }
}

extension LayerDraw {
    /// The picture with `draws` on it at `t`: the zooms first, then B-roll, pictures, graphics and captions, each over the ones before. A transition is over all of it, up to the edges of the frame.
    static func draw(_ draws: [LayerDraw], on picture: CIImage, size: CGSize, at t: Double, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let whole = CGRect(origin: .zero, size: size)
        var out = picture, encoded = false
        // Layers are laid over the way a browser does it, on the color as it is written, so a glow or a shadow looks as it did where it was made.
        func encode(_ on: Bool) {
            if encoded != on { out = out.applyingFilter(on ? "CILinearToSRGBToneCurve" : "CISRGBToneCurveToLinear") }
            encoded = on
        }
        for d in draws where t >= d.start - 0.0005 && t < d.end - 0.0005 {
            let l = d.layer, box = l.box
            let target = CGRect(x: box.x * size.width, y: (1 - box.y - box.height) * size.height, width: box.width * size.width, height: box.height * size.height)
            var image: CIImage
            switch d.source {
            case .zoom:
                // In over a moment and out again, or at once.
                var k = l.amount
                if l.enter != .cut { k = 1 + (k - 1) * min(d.arrived(at: t), LayerDraw.smooth((d.end - t) / enterLength)) }
                out = zoomed(out, k, x: l.x, y: l.y, size: size)
                continue
            case .transition:
                encode(false)
                out = opened(out, l.transition, (t - d.start + d.played) / max(d.total, 0.001), size: size)
                continue
            case let .track(id, turn):
                guard let buffer = frame(id) else { continue }
                // A see-through file keeps its color as it is or already dimmed, and says which. Core Image reads that, so nothing is dimmed here: twice is what makes dark edges.
                image = SceneCompositor.upright(CIImage(cvPixelBuffer: buffer), turn)
                image = placed(image, in: target, fill: l.kind == .broll)
            case let .still(still): image = placed(still, in: target, fill: l.kind == .broll)
            case let .spoken(caption):
                guard let made = caption.image(at: t - d.start + d.played) else { continue }
                image = made.transformed(by: .init(translationX: target.minX, y: target.minY))
            case let .words(made), let .missing(made): image = made.transformed(by: .init(translationX: target.minX, y: target.minY))
            }
            let k = d.arrived(at: t)
            if k < 1 {
                switch l.enter {
                case .cut: break
                case .fade: image = faded(image, k)
                case .pop:
                    let s = 0.8 + 0.2 * k
                    image = faded(image.transformed(by: CGAffineTransform(translationX: -target.midX, y: -target.midY).concatenating(.init(scaleX: s, y: s)).concatenating(.init(translationX: target.midX, y: target.midY))), k)
                case .slide: image = faded(image.transformed(by: .init(translationX: 0, y: -(1 - k) * size.height * 0.06)), k)
                }
            }
            encode(true)
            out = image.applyingFilter("CILinearToSRGBToneCurve").composited(over: out)
        }
        encode(false)
        return out.cropped(to: whole)
    }

    /// The whole frame, `x` of the way through a transition. Nothing here knows about a box or the take's own shape: it is the finished frame, edge to edge.
    static func opened(_ image: CIImage, _ kind: FilmTransition, _ x: Double, size: CGSize) -> CIImage {
        let whole = CGRect(origin: .zero, size: size), k = smooth(x), black = CIImage(color: .black).cropped(to: whole)
        switch kind {
        case .barDoor:
            let open = k * size.height / 2
            let up = black.cropped(to: CGRect(x: 0, y: size.height / 2 + open, width: size.width, height: size.height))
            let down = black.cropped(to: CGRect(x: 0, y: 0, width: size.width, height: size.height / 2 - open))
            return up.composited(over: down.composited(over: image))
        case .fade: return faded(image.cropped(to: whole), k).composited(over: black)
        case .blur:
            let r = (1 - k) * min(size.width, size.height) * 0.06
            return r < 0.3 ? image : image.clampedToExtent().applyingGaussianBlur(sigma: r).cropped(to: whole)
        case .push:
            let s = 0.4 + 0.6 * k
            let small = image.cropped(to: whole).transformed(by: CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2).concatenating(.init(scaleX: s, y: s)).concatenating(.init(translationX: size.width / 2, y: size.height / 2)), highQualityDownsample: true)
            return faded(small, min(1, k * 3)).composited(over: black)
        }
    }

    static func smooth(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }

    private static func faded(_ image: CIImage, _ k: Double) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 1, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: k),
        ])
    }

    /// Kept to its shape. `fill`: no empty space in `target`, so its longer side is cut. Otherwise all of it, in the middle.
    static func placed(_ image: CIImage, in target: CGRect, fill: Bool) -> CIImage {
        let e = image.extent
        guard e.width > 0, e.height > 0, target.width > 0, target.height > 0 else { return image }
        let kx = target.width / e.width, ky = target.height / e.height, k = fill ? max(kx, ky) : min(kx, ky)
        // Small pictures made large, and large ones made small, keep their own edges.
        let moved = image.transformed(by: CGAffineTransform(translationX: -e.midX, y: -e.midY).concatenating(.init(scaleX: k, y: k)).concatenating(.init(translationX: target.midX, y: target.midY)), highQualityDownsample: true)
        return fill ? moved.cropped(to: target) : moved
    }

    /// `k` times as large around `x`, `y`, and never past the picture's own edge.
    static func zoomed(_ image: CIImage, _ k: Double, x: Double, y: Double, size: CGSize) -> CIImage {
        guard k > 1.0005 else { return image }
        let w = size.width / k, h = size.height / k
        let left = min(max(x * size.width - w / 2, 0), size.width - w), bottom = min(max((1 - y) * size.height - h / 2, 0), size.height - h)
        return image.clampedToExtent().transformed(by: CGAffineTransform(translationX: -left, y: -bottom).concatenating(.init(scaleX: k, y: k))).cropped(to: CGRect(origin: .zero, size: size))
    }

    // MARK: Words

    /// A caption the app writes itself, because it has no clip or its clip says something else.
    /// `t`: seconds into it, for which words show. nil: as it looks standing still.
    package static func words(_ l: Layer, size: CGSize, at t: Double? = nil) -> CIImage? {
        if let spoken = SpokenCaption(l, size: size) { return spoken.image(at: t) }
        let box = CGSize(width: l.box.width * size.width, height: l.box.height * size.height)
        let style = CaptionStyle(l.style)
        return text(l.words ?? "", in: box, font: style.font, glow: style.glow, color: style.color(l.textColor), accent: style.accent(l.accentColor), markup: true)
    }

    /// What shows in the editor where a file is missing.
    static func missing(_ l: Layer, size: CGSize) -> CIImage? {
        let box = CGSize(width: max(1, l.box.width * size.width), height: max(1, l.box.height * size.height))
        let back = CIImage(color: CIColor(red: 0.16, green: 0.17, blue: 0.2, alpha: 0.82)).cropped(to: CGRect(origin: .zero, size: box))
        let room = CGSize(width: box.width * 0.8, height: min(box.height * 0.5, size.height * 0.12))
        guard let words = text("Missing: \(l.label)", in: room, font: "HelveticaNeue-Medium", glow: false, color: .init(red: 1, green: 0.77, blue: 0.42, alpha: 1)) else { return back }
        return words.transformed(by: .init(translationX: (box.width - room.width) / 2, y: (box.height - room.height) / 2)).composited(over: back)
    }

    /// `string` with its `*accent*` stars taken out, and where the accents are: the starred words, and in a kit every word with a digit in it.
    static func accents(in string: String, numbers: Bool = true) -> (plain: String, ranges: [NSRange]) {
        var out: [UInt16] = [], open: Int?
        var mask: [Bool] = []
        for c in string.utf16 {
            if c == 42 {
                if let o = open { for i in o..<out.count { mask[i] = true }; open = nil } else { open = out.count }
            } else { out.append(c); mask.append(false) }
        }
        if numbers {
            var i = 0
            while i < out.count {
                guard ![9, 10, 32].contains(out[i]) else { i += 1; continue }
                var j = i
                while j < out.count, ![9, 10, 32].contains(out[j]) { j += 1 }
                // Quotes and punctuation around a number are not part of it.
                var from = i, to = j
                let edge = Set("\"'()[],.;:!?".utf16)
                while from < to, edge.contains(out[from]) { from += 1 }
                while to > from, edge.contains(out[to - 1]) { to -= 1 }
                if (from..<to).contains(where: { (48...57).contains(out[$0]) }) { for k in from..<to { mask[k] = true } }
                i = j
            }
        }
        var ranges: [NSRange] = [], i = 0
        while i < mask.count {
            guard mask[i] else { i += 1; continue }
            var j = i
            while j < mask.count, mask[j] { j += 1 }
            ranges.append(NSRange(location: i, length: j - i))
            i = j
        }
        return (String(decoding: out, as: UTF16.self), ranges)
    }

    /// As large as fits in `box`, in the middle. `markup`: `*stars*` mark accents, and are never drawn. Without an `accent` look they are plain.
    private static func text(_ string: String, in box: CGSize, font: String, glow: Bool, color: CGColor, accent: CaptionStyle.Accent? = nil, markup: Bool = false) -> CIImage? {
        CaptionFonts.register()
        var plain = string, marks: [NSRange] = []
        if markup { (plain, marks) = accents(in: string, numbers: accent != nil) }
        if accent == nil { marks = [] }
        let w = Int(box.width.rounded(.up)), h = Int(box.height.rounded(.up))
        guard !plain.isEmpty, w > 4, h > 4, w < 10000, h < 10000,
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var align = CTTextAlignment.center
        let style = withUnsafePointer(to: &align) { p in
            withUnsafePointer(to: CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: p)) { CTParagraphStyleCreate($0, 1) }
        }
        let room = CGSize(width: Double(w) * 0.94, height: Double(h) * 0.9)
        func setter(_ size: Double) -> CTFramesetter {
            let made = NSMutableAttributedString(string: plain, attributes: [
                .init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil), .init(kCTForegroundColorAttributeName as String): color,
                .init(kCTParagraphStyleAttributeName as String): style,
            ])
            if let accent {
                let look: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): CTFontCreateWithName(accent.font as CFString, size * accent.scale, nil), .init(kCTForegroundColorAttributeName as String): accent.color]
                for r in marks { made.addAttributes(look, range: r) }
                // Room for the pill's sides, so it never touches the words beside it.
                if accent.pill != nil {
                    for r in marks { for i in [r.location - 1, r.location + r.length - 1] where i >= 0 { made.addAttribute(.init(kCTKernAttributeName as String), value: size * pillPad, range: NSRange(location: i, length: 1)) } }
                }
            }
            return CTFramesetterCreateWithAttributedString(made)
        }
        func fits(_ size: Double) -> Bool {
            let s = setter(size), all = CFRange(location: 0, length: 0)
            let need = CTFramesetterSuggestFrameSizeWithConstraints(s, all, nil, CGSize(width: room.width, height: .greatestFiniteMagnitude), nil)
            guard need.height <= room.height else { return false }
            // A word is never broken in two.
            let lines = CTFrameGetLines(CTFramesetterCreateFrame(s, all, CGPath(rect: CGRect(x: 0, y: 0, width: room.width, height: 100_000), transform: nil), nil)) as! [CTLine]
            let text = Array(plain.utf16)
            return lines.dropLast().allSatisfy { let r = CTLineGetStringRange($0), i = r.location + r.length; return i <= 0 || i >= text.count || text[i - 1] == 32 || text[i - 1] == 10 || text[i - 1] == 45 }
        }
        var low = 4.0, high = Double(h)
        for _ in 0..<12 { let mid = (low + high) / 2; if fits(mid) { low = mid } else { high = mid } }
        let s = setter(low), need = CTFramesetterSuggestFrameSizeWithConstraints(s, CFRange(location: 0, length: 0), nil, CGSize(width: room.width, height: .greatestFiniteMagnitude), nil)
        let place = CGRect(x: (Double(w) - room.width) / 2, y: (Double(h) - need.height) / 2, width: room.width, height: need.height + 1)
        let frame = CTFramesetterCreateFrame(s, CFRange(location: 0, length: 0), CGPath(rect: place, transform: nil), nil)
        // A soft shadow keeps it readable on a bright picture, and the glow is a second, light one.
        c.setShadow(offset: .init(width: 0, height: -low * 0.03), blur: low * 0.18, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.75))
        CTFrameDraw(frame, c)
        if glow {
            c.setShadow(offset: .zero, blur: low * 0.3, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
            CTFrameDraw(frame, c)
        }
        if let pill = accent?.pill { onPills(pills(marks, in: frame, at: place.origin, size: low), color: pill, on: c) { CTFrameDraw(frame, c) } }
        return c.makeImage().map { CIImage(cgImage: $0) }
    }

    /// How far a pill goes past its word on each side, in shares of the text's size.
    static let pillPad = 0.2

    /// Fills `rects` as pills over the words already drawn, then `words` again only inside them: dark words on a pill have no shadow.
    static func onPills(_ rects: [CGRect], color: CGColor, on c: CGContext, words: () -> Void) {
        guard !rects.isEmpty else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.setFillColor(color)
        let path = CGMutablePath()
        for r in rects { path.addPath(CGPath(roundedRect: r, cornerWidth: min(r.height * 0.3, r.width / 2), cornerHeight: r.height * 0.3, transform: nil)) }
        c.addPath(path)
        c.fillPath()
        c.addPath(path)
        c.clip()
        words()
    }

    /// Where the letters of `range` start and end in `line`, without the room added around them. CTLine's own offsets land in the middle of that room.
    private static func letters(_ range: NSRange, in line: CTLine) -> ClosedRange<Double>? {
        var from = Double.infinity, to = -Double.infinity
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: 0)
            guard n > 0, let value = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: n), places = [CGPoint](repeating: .zero, count: n), index = [CFIndex](repeating: 0, count: n), wide = [CGSize](repeating: .zero, count: n)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &places)
            CTRunGetStringIndices(run, all, &index)
            CTFontGetAdvancesForGlyphs(value as! CTFont, .horizontal, glyphs, &wide, n)
            for i in 0..<n where NSLocationInRange(index[i], range) {
                from = min(from, places[i].x)
                to = max(to, places[i].x + wide[i].width)
            }
        }
        return from < to ? from...to : nil
    }

    /// The rectangle behind each accent.
    private static func pills(_ accents: [NSRange], in frame: CTFrame, at origin: CGPoint, size: Double) -> [CGRect] {
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        var out: [CGRect] = []
        for (line, at) in zip(lines, origins) {
            let span = CTLineGetStringRange(line), whole = NSRange(location: span.location, length: span.length)
            var ascent: CGFloat = 0, descent: CGFloat = 0, gap: CGFloat = 0
            _ = CTLineGetTypographicBounds(line, &ascent, &descent, &gap)
            for r in accents {
                let part = NSIntersectionRange(r, whole)
                guard part.length > 0 else { continue }
                guard let span = letters(part, in: line) else { continue }
                let padX = size * pillPad, padY = size * 0.02
                out.append(CGRect(x: origin.x + at.x + span.lowerBound - padX, y: origin.y + at.y - descent - padY, width: span.upperBound - span.lowerBound + padX * 2, height: ascent + descent + padY * 2))
            }
        }
        return out
    }
}

/// The looks the app can write a caption in. Any other style name is Claude's, and is written plainly until its clip is made.
/// The kits (Editorial, Magazine, Soft pill, Warm serif, Fun) set the `*accent*` words and numbers in a second font. The other three are older, and have accents only when the person gave them a color.
package enum CaptionStyle: String, CaseIterable {
    case editorial = "Editorial", magazine = "Magazine", softPill = "Soft pill", warmSerif = "Warm serif", fun = "Fun"
    case glowSerif = "Glow serif", clean = "Clean", big = "Big"

    /// A saved caption with no style stays Clean, so nothing made before the kits changes its look. New ones are given Editorial where they are made.
    package init(_ name: String?) { self = name.flatMap(CaptionStyle.init(rawValue:)) ?? .clean }

    /// How the accent words look in a kit.
    package struct Accent {
        let font: String, color: CGColor, scale: Double
        /// A rounded rectangle behind the accent.
        var pill: CGColor?
    }

    var font: String {
        switch self {
        case .editorial: "Inter-SemiBold"
        case .magazine: "PlusJakartaSans-SemiBold"
        case .softPill: "Manrope-Bold"
        case .warmSerif: "DMSans-SemiBold"
        // The bold in the one file with every weight. "Caveat-Bold" is not a name macOS finds.
        case .fun: "CaveatRoman-Bold"
        case .glowSerif: "Georgia-Bold"
        case .clean: "HelveticaNeue-Medium"
        case .big: "HelveticaNeue-CondensedBlack"
        }
    }
    /// This font file draws its letters that much smaller for its size than the others.
    var fontScale: Double { self == .fun ? 1.25 : 1 }
    /// The room under an ordinary word in rows, as a share of its size. Handwriting hangs lower.
    var drop: Double { self == .fun ? 0.34 : 0.24 }
    var glow: Bool { self == .glowSerif }

    /// What most words are in. `own`: the color the person picked.
    package func color(_ own: String? = nil) -> CGColor { Self.exact(HexColor.read(own) ?? 0xFFFFFF) }

    /// What the color for the words that matter changes: the pill where there is one, or else the letters.
    package func accentColor(_ own: String? = nil) -> CGColor { HexColor.read(own).map(Self.exact) ?? accent.map { $0.pill ?? $0.color } ?? color() }

    /// The accent in the color the person picked. On a pill the words stay dark, and turn white only on one too dark to read them on.
    func accent(_ own: String?) -> Accent? {
        guard let hex = HexColor.read(own) else { return accent }
        guard let a = accent else { return Accent(font: font, color: Self.exact(hex), scale: 1) }
        guard a.pill != nil else { return Accent(font: a.font, color: Self.exact(hex), scale: a.scale) }
        return Accent(font: a.font, color: Self.light(hex) < 0.125 ? Self.exact(0xFFFFFF) : a.color, scale: a.scale, pill: Self.exact(hex))
    }

    /// How light it looks, 0 to 1.
    private static func light(_ hex: Int) -> Double {
        func part(_ shift: Int) -> Double { let c = Double(hex >> shift & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
    }

    /// Exactly the color that is written. `rgb` is in the Mac's older general space, which comes out a little lighter: the first kits were made and liked that way, so they keep it.
    private static func exact(_ hex: Int) -> CGColor {
        CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
    }

    private static func rgb(_ hex: Int) -> CGColor {
        CGColor(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
    }

    package var accent: Accent? {
        switch self {
        case .editorial: Accent(font: "InstrumentSerif-Italic", color: Self.rgb(0xE8C27A), scale: 1.15)
        // 1.05, times 1.24: this font file draws its letters that much smaller for its size than the others.
        case .magazine: Accent(font: "PlayfairDisplay-Italic", color: Self.rgb(0xFFFFFF), scale: 1.302)
        case .softPill: Accent(font: "Manrope-Bold", color: Self.rgb(0x16161A), scale: 1, pill: Self.rgb(0xFFD43B))
        case .warmSerif: Accent(font: "Fraunces-Italic", color: Self.rgb(0xFFB38A), scale: 1.05)
        case .fun: Accent(font: "PermanentMarker-Regular", color: Self.exact(0xE8C27A), scale: 1)
        case .glowSerif, .clean, .big: nil
        }
    }
}
