import CryptoKit
import Foundation

/// Puts new lines in the place of old ones in a script, and back. Everything else in the script stays as it is.
package enum ScriptChange {
    package static let gone = Trouble("These lines are not in the script any more, so nothing was changed.")
    package static let twice = Trouble("These lines are in the script more than once, so nothing was changed. Ask for this one again, and say which.")
    package static let cantUndo = Trouble("The script has changed since, so this can't be undone here. Nothing was changed. The version from before is kept: see Older versions in the chat's menu.")

    package struct Done: Equatable, Sendable {
        package var text: String
        /// What was taken out, and what is there now, exactly.
        package var found: String
        package var put: String
    }

    /// Tells one text from another.
    package static func mark(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// How many times the lines are in the script, one after the other. Spaces, empty lines and the kind of quote mark don't count.
    /// `from`: where the script starts, after what is at the top of the file.
    package static func count(_ lines: [String], in text: String, from: Int = 0) -> Int { places(lines, in: text, from: from).count }

    package static func swap(_ old: [String], for new: [String], in text: String, from: Int = 0) throws -> Done {
        let all = text as NSString, places = places(old, in: text, from: from)
        guard let first = places.first else { throw gone }
        guard places.count == 1 else { throw twice }
        let place = new.isEmpty ? toRemove(first, in: all) : first
        let put = new.joined(separator: separator(first, in: all, from: from))
        return Done(text: all.replacingCharacters(in: place, with: put), found: all.substring(with: place), put: put)
    }

    /// The script before a change. When it was changed again since, only that change is taken back, if its lines are still there once.
    package static func back(_ swap: ScriptChat.Swap, in text: String, before: String?) throws -> String {
        if let before, mark(text) == swap.after { return before }
        guard !swap.put.isEmpty else { throw cantUndo }
        let places = ranges(edged(NSRegularExpression.escapedPattern(for: swap.put), swap.put), in: text, from: 0)
        guard places.count == 1 else { throw cantUndo }
        return (text as NSString).replacingCharacters(in: places[0], with: swap.found)
    }

    // MARK: Finding

    private static func places(_ lines: [String], in text: String, from: Int) -> [NSRange] {
        let words = lines.joined(separator: " ").split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        return ranges(edged(words.map(pattern).joined(separator: "\\s+"), words.joined(separator: " ")), in: text, from: from)
    }

    private static func ranges(_ pattern: String, in text: String, from: Int) -> [NSRange] {
        guard let find = try? NSRegularExpression(pattern: pattern) else { return [] }
        let start = text.index(text.startIndex, offsetBy: from, limitedBy: text.endIndex) ?? text.endIndex
        return find.matches(in: text, options: .withTransparentBounds, range: NSRange(start..., in: text)).map(\.range)
    }

    /// Not in the middle of a word.
    private static func edged(_ pattern: String, _ text: String) -> String {
        func letter(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber } ?? false }
        return (letter(text.first) ? "(?<![\\p{L}\\p{N}])" : "") + pattern + (letter(text.last) ? "(?![\\p{L}\\p{N}])" : "")
    }

    /// An AI often gives a straight mark for a curly one, or the other way round.
    private static func pattern(_ word: String) -> String {
        word.replacingOccurrences(of: "\u{2026}", with: "...").replacingOccurrences(of: "...", with: "\u{2026}").map { c -> String in
            switch c {
            case "'", "\u{2018}", "\u{2019}": "['\u{2018}\u{2019}]"
            case "\"", "\u{201C}", "\u{201D}": "[\"\u{201C}\u{201D}]"
            case "-", "\u{2010}", "\u{2011}", "\u{2013}", "\u{2014}": "[-\u{2010}\u{2011}\u{2013}\u{2014}]"
            case "\u{2026}": "(?:\u{2026}|\\.\\.\\.)"
            default: NSRegularExpression.escapedPattern(for: String(c))
            }
        }.joined()
    }

    // MARK: Its way of breaking lines

    private static let space = CharacterSet.whitespaces, breaks = CharacterSet.newlines

    private static func isIn(_ set: CharacterSet, _ all: NSString, _ i: Int) -> Bool { UnicodeScalar(all.character(at: i)).map(set.contains) ?? false }

    /// The place with the spaces around it on its lines, and whether nothing else is on them.
    private static func wide(_ place: NSRange, in all: NSString) -> (range: NSRange, wholeLines: Bool) {
        var start = place.location, end = NSMaxRange(place)
        while start > 0, isIn(space, all, start - 1) { start -= 1 }
        while end < all.length, isIn(space, all, end) { end += 1 }
        return (NSRange(location: start, length: end - start), (start == 0 || isIn(breaks, all, start - 1)) && (end == all.length || isIn(breaks, all, end)))
    }

    private static func separator(_ place: NSRange, in all: NSString, from: Int) -> String {
        let found = all.substring(with: place), text = all as String
        if let own = found.range(of: "\\s*\\R\\s*", options: .regularExpression) { return String(found[own]) }
        guard wide(place, in: all).wholeLines else { return " " }
        let line = text.contains("\r\n") ? "\r\n" : "\n"
        let spaced = text.dropFirst(from).trimmingCharacters(in: .whitespacesAndNewlines).range(of: "\\R[ \\t]*\\R", options: .regularExpression) != nil
        return spaced ? line + line : line
    }

    /// What goes with lines that are taken out: the break after them, or the one before when they are last.
    private static func toRemove(_ place: NSRange, in all: NSString) -> NSRange {
        let (range, whole) = wide(place, in: all)
        var start = range.location, end = NSMaxRange(range)
        if whole {
            while end < all.length, isIn(breaks, all, end) || isIn(space, all, end) { end += 1 }
            if end == all.length {
                end = NSMaxRange(range)
                while start > 0, isIn(breaks, all, start - 1) || isIn(space, all, start - 1) { start -= 1 }
            } else {
                // The next line keeps its indent.
                while end > NSMaxRange(range), !isIn(breaks, all, end - 1) { end -= 1 }
            }
            return NSRange(location: start, length: end - start)
        }
        // One space stays between the words around it.
        let before = start > 0 && !isIn(breaks, all, start - 1), after = end < all.length && !isIn(breaks, all, end)
        if before, after, end > NSMaxRange(place) || start < place.location { if start < place.location { start = place.location } else { end = NSMaxRange(place) } }
        return NSRange(location: start, length: end - start)
    }
}
