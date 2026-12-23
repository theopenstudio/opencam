import CoreImage
import CoreText
import Document
import Foundation

/// A caption that follows the voice: one word at a time, or up to five rows of one word each. Never a sentence.
/// Words that matter are larger and in the style's accent. One image is kept for what shows now, not for every word of a long video.
final class SpokenCaption: @unchecked Sendable {
    struct Token: Equatable { let text: String; var strong = false, number = false
        var scale: Double { number ? 1.75 : strong ? 1.6 : 1 }
    }

    let words: [Token]
    private let show: CaptionShow, letter: Double, style: CaptionStyle, color: CGColor, accent: CaptionStyle.Accent, box: CGSize
    /// When each word comes, in seconds of the caption that have played.
    let times: [Double]
    private let lock = NSLock()
    private var made: [(shown: Range<Int>, image: CIImage)] = []

    /// `times`: one for each word, from the transcript. nil: by each word's share of the letters.
    init?(_ l: Layer, size: CGSize, times: [Double]? = nil) {
        guard l.kind == .caption, let show = l.showsWords else { return nil }
        let words = Self.tokens(l.words ?? "")
        guard !words.isEmpty else { return nil }
        let style = CaptionStyle(l.style)
        (self.words, self.show, self.style) = (words, show, style)
        // An older style has no accent, so its strong words are only larger.
        color = style.color(l.textColor)
        accent = style.accent(l.accentColor) ?? .init(font: style.font, color: color, scale: 1)
        letter = min(size.width, size.height) * show.letter(l.textSize)
        box = CGSize(width: l.box.width * size.width, height: l.box.height * size.height)
        self.times = times.flatMap { $0.count == words.count ? $0 : nil } ?? Self.guessed(words.map(\.text), length: l.length)
    }

    /// The last word is said by 85% of the caption.
    static func guessed(_ words: [String], length: Double) -> [Double] {
        let all = words.dropLast().reduce(0) { $0 + max($1.count, 1) }
        var said = 0
        return words.map { w in
            defer { said += max(w.count, 1) }
            return all > 0 ? 0.85 * length * Double(said) / Double(all) : 0
        }
    }

    /// Which words show `t` seconds in. nil: the most there is to see, for a picture that stands still.
    func shown(at t: Double?) -> Range<Int> {
        let now = t.map { t in max((times.lastIndex { $0 <= t + 0.0001 } ?? 0), 0) }
        switch show {
        case .word:
            let i = now ?? words.firstIndex(where: \.strong) ?? 0
            return i..<i + 1
        case .rows:
            guard let i = now else { return 0..<min(CaptionShow.most, words.count) }
            let first = i / CaptionShow.most * CaptionShow.most
            return first..<i + 1
        }
    }

    func image(at t: Double?) -> CIImage? {
        let range = shown(at: t)
        lock.lock()
        defer { lock.unlock() }
        if let have = made.first(where: { $0.shown == range }) { return have.image }
        guard let new = render(range) else { return nil }
        made = made.suffix(3) + [(range, new)]
        return new
    }

    // MARK: Which words matter

    /// A basic list. Claude, or the person, says better with stars.
    static let power: Set<String> = [
        "free", "money", "rich", "broke", "never", "always", "nothing", "everything", "nobody", "everyone", "secret", "truth", "lie", "lies", "stop", "start", "now", "today", "first", "last",
        "best", "worst", "biggest", "fastest", "new", "win", "winning", "lose", "losing", "fail", "failed", "love", "hate", "fear", "power", "million", "millions", "billion", "billions", "thousand",
        "dead", "dying", "kill", "killed", "impossible", "easy", "hard", "wrong", "right", "huge", "insane", "crazy", "wild", "mistake", "problem", "future", "freedom", "success", "growth", "ai",
    ]
    static let small: Set<String> = [
        "a", "an", "the", "of", "to", "and", "or", "but", "in", "on", "for", "than", "more", "is", "it", "that", "this", "these", "those", "with", "from", "about", "because", "really", "actually", "would", "could",
        "should", "there", "their", "they're", "which", "where", "when", "going", "gonna", "you're", "we're", "it's", "don't", "didn't", "doesn't", "just", "like", "have", "been", "being", "other", "every", "after", "before", "while", "through", "though", "something", "someone", "basically", "literally",
    ]

    /// The words, without the stars and the commas. Starred words and numbers are strong. With no stars, so are power words, and in each five without any, the longest real word.
    static func tokens(_ string: String) -> [Token] {
        let (plain, marks) = LayerDraw.accents(in: string)
        let starred = string.contains("*"), u = Array(plain.utf16)
        var out: [Token] = [], i = 0
        while i < u.count {
            guard ![9, 10, 32].contains(u[i]) else { i += 1; continue }
            var j = i
            while j < u.count, ![9, 10, 32].contains(u[j]) { j += 1 }
            let range = NSRange(location: i, length: j - i)
            let text = String(decoding: u[i..<j], as: UTF16.self).trimmingCharacters(in: .init(charactersIn: ",.;:\"()[]\u{201C}\u{201D}\u{2026}\u{2014}\u{2013}"))
            i = j
            guard text.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let number = text.contains(where: \.isNumber)
            out.append(.init(text: text, strong: number || marks.contains { NSIntersectionRange($0, range).length > 0 } || !starred && power.contains(bare(text)), number: number))
        }
        guard !starred else { return out }
        for from in stride(from: 0, to: out.count, by: CaptionShow.most) {
            let five = from..<min(from + CaptionShow.most, out.count)
            guard five.count > 1, !five.contains(where: { out[$0].strong }) else { continue }
            let best = five.filter { bare(out[$0].text).count >= 5 && !small.contains(bare(out[$0].text)) }.max { bare(out[$0].text).count < bare(out[$1].text).count }
            if let best { out[best].strong = true }
        }
        return out
    }

    static func bare(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: .punctuationCharacters) }

    // MARK: When they are said

    /// When each of `l`'s words was said, in the recording, found in the transcript. A word that isn't there comes between the ones beside it. nil: too little of it was found.
    static func said(_ l: Layer, in all: [Word]) -> [Double]? {
        let want = tokens(l.words ?? "").map { bare($0.text) }
        let near = all.filter { $0.cut == nil && $0.middle > l.start - 0.2 && $0.middle < l.end + 0.2 }
        let have = near.map { bare($0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard !want.isEmpty, !have.isEmpty, want.count * have.count < 1_000_000 else { return nil }
        // The longest run of words both have, in order.
        var best = [[Int]](repeating: [Int](repeating: 0, count: have.count + 1), count: want.count + 1)
        for i in want.indices.reversed() { for j in have.indices.reversed() {
            best[i][j] = want[i] == have[j] ? best[i + 1][j + 1] + 1 : max(best[i + 1][j], best[i][j + 1])
        } }
        guard best[0][0] * 2 >= want.count else { return nil }
        var found = [Double?](repeating: nil, count: want.count), i = 0, j = 0
        while i < want.count, j < have.count {
            if want[i] == have[j] { found[i] = max(near[j].start, l.start); i += 1; j += 1 } else if best[i + 1][j] >= best[i][j + 1] { i += 1 } else { j += 1 }
        }
        var out: [Double] = [], k = 0
        while k < found.count {
            if let t = found[k] { out.append(t); k += 1; continue }
            let next = found[k...].firstIndex { $0 != nil } ?? found.count
            let from = out.last ?? l.start, to = next < found.count ? found[next]! : l.end, n = Double(next - k), lead = out.isEmpty ? 0.0 : 1.0
            for s in 0..<(next - k) { out.append(from + (to - from) * (Double(s) + lead) / (n + lead)) }
            k = next
        }
        return out
    }

    // MARK: Drawing

    private struct Row { let line: CTLine, ascent: Double, descent: Double, width: Double, over: Double, high: Double, strong: Bool }

    private func render(_ shown: Range<Int>) -> CIImage? {
        CaptionFonts.register()
        let w = Int(box.width.rounded(.up)), h = Int(box.height.rounded(.up))
        guard w > 4, h > 4, w < 10000, h < 10000,
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let pad = accent.pill == nil ? 0 : LayerDraw.pillPad
        func row(_ t: Token, _ size: Double) -> Row {
            let font = CTFontCreateWithName((t.strong ? accent.font : style.font) as CFString, size * t.scale * (t.strong ? accent.scale : style.fontScale), nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: t.text, attributes: [
                .init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): t.strong ? accent.color : color,
            ]))
            // Rows are as high as capitals and a little more, so a font with much air in it sits as close as the others.
            let cap = CTFontGetCapHeight(font), width = CTLineGetTypographicBounds(line, nil, nil, nil)
            // Handwriting and italics reach past their own width, and an accent on a capital past its height.
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds), over = ink.isNull ? 0 : max(0, -ink.minX, ink.maxX - width)
            let ascent = cap + size * 0.16 + (t.strong ? pad * size * 0.5 : 0), descent = size * (t.strong ? 0.24 : style.drop) * t.scale + (t.strong ? pad * size * 0.5 : 0)
            return Row(line: line, ascent: ascent, descent: descent, width: width + (t.strong ? pad * 2 * size : 0), over: over, high: ink.isNull ? 0 : max(0, ink.maxY - ascent, -ink.minY - descent), strong: t.strong)
        }
        /// Every row of these five, also the ones still to come, so nothing moves as they appear.
        let first = shown.lowerBound, all = show == .word ? shown : first..<min(first + CaptionShow.most, words.count)
        let natural = all.map { row(words[$0], letter) }
        let wide = natural.map { $0.width + $0.over * 2 }.max() ?? 1, tall = natural.reduce(0) { $0 + $1.ascent + $1.descent } + 2 * max(natural.first?.high ?? 0, natural.last?.high ?? 0)
        let size = letter * min(1, Double(w) * 0.96 / max(wide, 1), Double(h) * 0.96 / max(tall, 1))
        let rows = all.map { row(words[$0], size) }
        var top = (Double(h) + rows.reduce(0) { $0 + $1.ascent + $1.descent }) / 2
        var places: [(Row, CGPoint)] = []
        for (n, r) in rows.enumerated() {
            let inner = r.width - (r.strong ? pad * 2 * size : 0)
            if n < shown.count { places.append((r, CGPoint(x: (Double(w) - inner) / 2, y: top - r.ascent))) }
            top -= r.ascent + r.descent
        }
        // Only a soft shadow, to keep it readable on a bright picture.
        c.setShadow(offset: .init(width: 0, height: -size * 0.03), blur: size * 0.18, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.75))
        func draw() { for (r, at) in places { c.textPosition = at; CTLineDraw(r.line, c) } }
        draw()
        if style.glow {
            c.setShadow(offset: .zero, blur: size * 0.3, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
            draw()
        }
        if let pill = accent.pill {
            let rects = places.filter(\.0.strong).map { r, at in
                CGRect(x: at.x - pad * size, y: at.y - r.descent + size * 0.03, width: r.width, height: r.ascent + r.descent - size * 0.06)
            }
            LayerDraw.onPills(rects, color: pill, on: c, words: draw)
        }
        return c.makeImage().map { CIImage(cgImage: $0) }
    }
}
