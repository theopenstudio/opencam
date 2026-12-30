import AppKit
import Document
import Transcription

/// The layers in the words: a chip before the word where each one starts.
@MainActor
enum LayerChips {
    struct Chip: Equatable {
        let id: String, kind: Layer.Kind, text: String
        /// Only a dot of its color. The words come first.
        var dot: Bool
        /// Hidden: not in the video, so it is faded.
        var off = false
    }

    /// For each word, what comes before it. After the last word: `words.count`.
    static func plan(_ layers: [Layer], _ words: [Word], selected: String?) -> [Int: [Chip]] {
        let shown = layers.filter { $0.kind != nil && $0.isUsable }.sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
        // More than one for every eight words would be a page of chips with some words between.
        let many = shown.count * 8 > words.count && shown.count > 3
        var out: [Int: [Chip]] = [:]
        // Layers are in start order. A word skipped for one can never match a
        // later layer, even when the word times restart inside an added part.
        var at = 0
        for l in shown {
            while at < words.count, words[at].end <= l.start + 0.05 { at += 1 }
            out[at, default: []].append(Chip(id: l.id, kind: l.kind!, text: cut(l.chip), dot: many || out[at, default: []].count >= 2, off: l.isHidden))
        }
        // The selected one always says what it is.
        if let selected {
            for (at, chips) in out { out[at] = chips.map { var c = $0; if c.id == selected { c.dot = false }; return c } }
        }
        return out
    }

    private static func cut(_ text: String) -> String { text.count > 22 ? text.prefix(20).trimmingCharacters(in: .whitespaces) + "..." : text }

    static func attachment(_ chip: Chip, on: Bool, size: Double) -> NSAttributedString {
        let image = picture(chip, on: on, size: size), a = NSTextAttachment()
        a.image = image
        let font = NSFont.systemFont(ofSize: size)
        a.bounds = CGRect(x: 0, y: (font.capHeight - image.size.height) / 2, width: image.size.width, height: image.size.height)
        return NSAttributedString(attachment: a)
    }

    static func picture(_ chip: Chip, on: Bool, size: Double) -> NSImage {
        let color = chip.kind.nsColor, fade = chip.off ? 0.4 : 1
        if chip.dot {
            let d = max(9, size * 0.6)
            return NSImage(size: NSSize(width: d, height: d), flipped: false) { r in
                color.withAlphaComponent(0.85 * fade).setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
                return true
            }
        }
        let font = NSFont.systemFont(ofSize: max(9, size * 0.68), weight: .semibold)
        let words = NSAttributedString(string: chip.text, attributes: [.font: font, .foregroundColor: on ? Layer.Kind.ink : NSColor.white.withAlphaComponent(chip.off ? 0.55 : 1)]), w = words.size()
        let full = NSSize(width: (w.width + size).rounded(.up), height: (w.height + size * 0.24).rounded(.up))
        let image = NSImage(size: full, flipped: false) { r in
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: r.height / 2, yRadius: r.height / 2)
            color.withAlphaComponent((on ? 0.95 : 0.24) * fade).setFill()
            path.fill()
            color.withAlphaComponent((on ? 1 : 0.75) * fade).setStroke()
            path.stroke()
            words.draw(at: NSPoint(x: (r.width - w.width) / 2, y: (r.height - w.height) / 2))
            return true
        }
        image.accessibilityDescription = "\(chip.kind.title), \(chip.text)\(chip.off ? ", hidden" : "")"
        return image
    }
}
