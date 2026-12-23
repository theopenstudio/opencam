import Foundation

/// How a caption's words come. Never as a sentence.
package enum CaptionShow: String, CaseIterable, Sendable {
    case word, rows

    /// The most rows there are at once.
    package static let most = 5
    package var name: String { self == .word ? "One word" : "Rows" }

    /// How large an ordinary word is, as a share of the picture's shorter side.
    package func letter(_ s: CaptionSize) -> Double {
        switch (self, s) {
        case (.word, .small): 0.075
        case (.word, .medium): 0.115
        case (.word, .large): 0.17
        case (.rows, .small): 0.052
        case (.rows, .medium): 0.076
        case (.rows, .large): 0.105
        }
    }

    /// The place such a caption needs, around a middle, in a picture `aspect` times as wide as it is high. Kept inside the picture.
    package func box(_ s: CaptionSize, aspect: Double, x: Double = 0.5, y: Double? = nil, width w: Double = 0.9) -> Layer.Box {
        let side = min(aspect, 1), h = min(0.94, letter(s) * side * (self == .word ? 3 : 8.6))
        let mid = y ?? (self == .word ? 0.76 : 0.64)
        return .init(x: min(max(x - w / 2, 0.02), 0.98 - w), y: min(max(mid - h / 2, 0.03), 0.97 - h), width: w, height: h)
    }
}

package enum CaptionSize: String, CaseIterable, Sendable {
    case small, medium, large
    package var name: String { rawValue.capitalized }
}

/// What the person picked for captions. Remembered for the next ones.
package struct CaptionLook: Equatable, Sendable {
    package var show = CaptionShow.word, size = CaptionSize.medium, style = "Editorial"
    /// nil: the style's own.
    package var textColor: String?, accentColor: String?
    package init(show: CaptionShow = .word, size: CaptionSize = .medium, style: String = "Editorial", textColor: String? = nil, accentColor: String? = nil) {
        (self.show, self.size, self.style, self.textColor, self.accentColor) = (show, size, style, textColor, accentColor)
    }

    package func put(on l: inout Layer, aspect: Double, keepPlace: Bool = true) {
        let b = l.box, was = l.showsWords, sized = l.textSize
        l.show = show
        l.textSize = size
        l.style = style
        (l.textColor, l.accentColor) = (textColor, accentColor)
        guard keepPlace else { return l.box = show.box(size, aspect: aspect) }
        if was == show, sized == size { return }
        // One beside the person stays narrow, or it would move to the middle and cover them.
        let x = b.midX, y = b.midY, w = abs(x - 0.5) < 0.04 ? 0.9 : min(0.9, max(b.width, 0.2), max(0.2, 2 * min(x, 1 - x) - 0.04))
        var new = show.box(size, aspect: aspect, x: x, y: y, width: w)
        // Near an edge, or where it was made lower to stay off a face, it is lower too, and not somewhere else.
        var h = min(new.height, max(2 * min(y - 0.03, 0.97 - y), show.letter(size) * min(aspect, 1) * 1.2))
        if was == show, b.height < show.box(sized, aspect: aspect).height * 0.98 { h = min(h, b.height) }
        new.y = min(max(y - h / 2, 0), 1 - h)
        new.height = h
        l.box = new
    }
}

package extension Timeline {
    /// Captions for everything that is said and not cut: up to five words each, broken at the end of a sentence and at a pause. One stays until the next comes.
    func captions(from said: [Word], look: CaptionLook, aspect: Double, length: Double, isCut: (Word) -> Bool) -> [Layer] {
        let words = said.filter { $0.cut == nil && !isCut($0) && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.sorted { $0.start < $1.start }
        var groups: [[Word]] = []
        for w in words {
            if let last = groups.last?.last, groups[groups.count - 1].count < CaptionShow.most, w.start - last.end < 0.7, !".?!".contains(last.text.trimmingCharacters(in: .whitespacesAndNewlines).last ?? " ") {
                groups[groups.count - 1].append(w)
            } else { groups.append([w]) }
        }
        return groups.indices.compactMap { i in
            let g = groups[i], next = i + 1 < groups.count ? groups[i + 1][0].start : length, stop = g.last!.end
            var l = Layer(.caption, start: g[0].start, end: next - stop < 1.2 ? next : min(stop + 0.4, next))
            guard l.end - l.start >= 0.02 else { return nil }
            l.words = g.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
            look.put(on: &l, aspect: aspect, keepPlace: false)
            return l
        }
    }
}
