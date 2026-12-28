import Foundation

/// A script cut into short lines that are easy to read off the prompter.
struct PrompterScript {
    let url: URL?
    let title: String
    let lines: [String]
    /// As it was written, with its formatting.
    let text: String

    static let maxWords = 12

    /// Read aloud.
    var words: Int { lines.reduce(0) { $0 + $1.split(separator: " ").count } }

    init(text: String, title: String, url: URL?) {
        self.url = url
        self.title = title
        self.text = text
        self.lines = Self.blocks(in: text).flatMap(Self.sentences(in:)).flatMap(Self.wrap)
    }

    static func load(_ url: URL) throws -> PrompterScript {
        let text = try ScriptFile(url).text
        return PrompterScript(text: text, title: url.deletingPathExtension().lastPathComponent, url: url)
    }

    // MARK: Markdown to plain blocks of text

    static func blocks(in raw: String) -> [String] {
        // Swift treats "\r\n" as one Character, so normalise before anything else.
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        text = stripFrontMatter(text)

        // Fences go first, so a comment marker inside code cannot swallow the script.
        var kept: [String] = []
        var fence: String?
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if t.hasPrefix(open) { fence = nil }
                continue
            }
            if t.hasPrefix("```") || t.hasPrefix("~~~") { fence = String(t.prefix(3)); kept.append(""); continue }
            kept.append(line)
        }
        text = kept.joined(separator: "\n")
        text = sub(text, "(?s)<!--.*?-->", "")
        text = sub(text, "(?s)%%.*?%%", "")

        var out: [String] = []
        var paragraph = ""
        var lastRaw = ""
        var inNav = false

        func flush() {
            let clean = inline(paragraph)
            if clean.contains(where: { $0.isLetter || $0.isNumber }) { out.append(clean) }
            paragraph = ""
            lastRaw = ""
        }

        for line in text.components(separatedBy: "\n") {
            var t = line.trimmingCharacters(in: .whitespaces)
            let quoted = t.hasPrefix(">")
            if quoted {
                t = sub(t, "^(>\\s*)+", "")
                if matches(t, "^(?i)\\[!nav\\]") { flush(); inNav = true }
                if inNav { continue }
                if matches(t, "^\\[![^\\]]+\\]") { flush(); t = sub(t, "^\\[![^\\]]+\\][+-]?\\s*", "") }
            } else {
                inNav = false
            }
            if t.isEmpty || t.hasPrefix("|") || matches(t, "^([-*_=]\\s*){3,}$")
                || matches(t, "^\\[[^\\]]+\\]:\\s") {
                flush()
                continue
            }
            if matches(t, "^#{1,6}\\s") {
                flush()
                paragraph = sub(sub(t, "^#{1,6}\\s+", ""), "\\s+#+$", "")
                flush()
                continue
            }
            if matches(t, "^([-*+]|\\d{1,3}[.)])\\s+") {
                flush()
                t = sub(t, "^([-*+]|\\d{1,3}[.)])\\s+(\\[[ xX]\\]\\s+)?", "")
                paragraph = t
                lastRaw = t
                continue
            }
            // Wrapped prose is joined back together. Short lines that begin a new
            // thought were typed as separate lines on purpose, so they stay separate.
            if !paragraph.isEmpty {
                let startsFresh = t.first.map { $0.isUppercase || $0.isNumber } ?? false
                if startsFresh && lastRaw.count < 55 { flush() }
            }
            paragraph += paragraph.isEmpty ? t : " " + t
            lastRaw = t
        }
        flush()
        return out
    }

    /// How many characters are before the script itself: what is at the top of the file isn't read.
    static func start(of raw: String) -> Int {
        // One line break is one Character, whichever kind it is.
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let all = text.count
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return all - stripFrontMatter(text).count
    }

    private static func stripFrontMatter(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: {
                  let t = $0.trimmingCharacters(in: .whitespaces)
                  return t == "---" || t == "..."
              }) else { return text }
        // A script may simply open with a horizontal rule.
        let first = lines[1..<end].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if let first, !matches(first, "^\\s*(#|[\\w -]+:)") { return text }
        return lines[(end + 1)...].joined(separator: "\n")
    }

    private static func inline(_ text: String) -> String {
        var s = text
        s = sub(s, "!\\[\\[[^\\]]*\\]\\]", "")
        s = sub(s, "!\\[[^\\]]*\\]\\((?:[^()]|\\([^()]*\\))*\\)", "")
        s = sub(s, "\\[\\[(?:[^\\]|]*\\|)([^\\]]*)\\]\\]", "$1")
        s = sub(s, "\\[\\[(?:[^\\]]*/)?([^\\]/]*)\\]\\]", "$1")
        s = sub(s, "\\[\\^[^\\]]+\\]", "")
        s = sub(s, "\\[([^\\]]*)\\]\\((?:[^()]|\\([^()]*\\))*\\)", "$1")
        s = sub(s, "\\[([^\\]]+)\\]\\[[^\\]]*\\]", "$1")
        s = sub(s, "</?[A-Za-z][^<>]*>", " ")
        s = s.replacingOccurrences(of: "<!--", with: "").replacingOccurrences(of: "-->", with: "")
        s = sub(s, "`+([^`]*)`+", "$1")
        for _ in 0..<2 {
            s = sub(s, "(?<!\\\\)(\\*{1,3})(?=\\S)(.+?)(?<=[^\\s\\\\])\\1", "$2")
        }
        s = sub(s, "(?<![\\w\\\\])(_{1,3})(?=\\S)(.+?)(?<=\\S)\\1(?!\\w)", "$2")
        s = sub(s, "~~(.+?)~~", "$1")
        s = sub(s, "==(.+?)==", "$1")
        s = sub(s, "\\\\([\\\\`*_{}\\[\\]()#+.!|<>~-])", "$1")
        for (entity, plain) in [("&nbsp;", " "), ("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'")] {
            s = s.replacingOccurrences(of: entity, with: plain)
        }
        s = sub(s, "\\s+", " ")
        s = sub(s, " ([,.;:!?])(?=\\s|$)", "$1")
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func sub(_ s: String, _ pattern: String, _ template: String) -> String {
        s.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    // MARK: Sentences

    /// Never end a sentence.
    private static let neverEnds: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "st", "vs", "e.g", "eg", "i.e", "ie", "u.s", "u.k", "gen", "sgt",
        "lt", "col", "capt", "approx", "fig", "cf",
    ]
    /// End a sentence only when a capital follows.
    private static let sometimesEnds: Set<String> = [
        "a.m", "p.m", "etc", "inc", "ltd", "corp", "co", "jr", "sr", "dept", "est", "min", "max", "ph.d",
    ]
    private static let closers: Set<Character> = ["\"", "'", "\u{201D}", "\u{2019}", ")", "]", "\u{00BB}"]
    private static let openers = CharacterSet(charactersIn: "\"'(\u{201C}\u{2018}[")

    static func sentences(in block: String) -> [String] {
        let words = block.split(whereSeparator: \.isWhitespace).map(String.init)
        var out: [String] = []
        var current: [String] = []
        for (i, word) in words.enumerated() {
            current.append(word)
            if i + 1 < words.count, endsSentence(word, next: words[i + 1], isFirst: current.count == 1) {
                out.append(current.joined(separator: " "))
                current = []
            }
        }
        if !current.isEmpty { out.append(current.joined(separator: " ")) }
        return out
    }

    private static func endsSentence(_ word: String, next: String, isFirst: Bool) -> Bool {
        var body = word
        var closed = false
        while let last = body.last, closers.contains(last) { body.removeLast(); closed = true }
        guard let mark = body.last, ".!?\u{2026}".contains(mark) else { return false }

        let nextBody = next.trimmingCharacters(in: openers)
        guard let start = nextBody.first else { return false }
        let capital = start.isUppercase || start.isNumber

        if body.hasSuffix("...") || mark == "\u{2026}" || body.hasSuffix("..") {
            // Trailing off mid-thought: "I... I mean".
            let saysI = nextBody == "I" || nextBody.hasPrefix("I'") || nextBody.hasPrefix("I\u{2019}")
            return capital && !(saysI && isFirst)
        }
        // "Why?" he asked.
        if closed && start.isLowercase { return false }
        if mark != "." { return true }

        body.removeLast()
        let bare = body.trimmingCharacters(in: openers)
        let key = bare.lowercased()
        if neverEnds.contains(key) { return false }
        if sometimesEnds.contains(key) { return start.isUppercase }
        if key == "no" { return !start.isNumber }
        // Initials: "J. Smith".
        if bare.count == 1, let c = bare.first, c.isUppercase, c != "I" { return false }
        return true
    }

    // MARK: Splitting long lines

    private static let conjunctions: Set<String> = [
        "and", "but", "or", "so", "because", "when", "which", "who", "that", "if", "while", "where", "until",
        "unless", "although", "though", "before", "after", "since", "than", "whether", "then", "nor", "yet",
    ]
    private static let prepositions: Set<String> = [
        "in", "on", "at", "for", "with", "from", "to", "of", "by", "into", "about", "as", "like", "without",
        "through", "over", "under", "between", "toward", "towards",
    ]

    /// Picks the break points with the lowest total cost, so pieces end at natural
    /// places and no piece is a tiny orphan.
    static func wrap(_ sentence: String) -> [String] {
        let words = sentence.split(separator: " ").map(String.init)
        let n = words.count
        guard n > maxWords else { return n == 0 ? [] : [sentence] }

        let pieces = Int((Double(n) / Double(maxWords)).rounded(.up))
        let ideal = Double(n) / Double(pieces)
        var best = [Double](repeating: .infinity, count: n + 1)
        var from = [Int](repeating: 0, count: n + 1)
        best[0] = 0
        for end in 1...n {
            let breakCost = end == n ? 0 : cost(ofBreaking: words, at: end)
            for start in max(0, end - maxWords)..<end {
                let length = end - start
                var c = best[start] + breakCost + 10 + 0.5 * pow(Double(length) - ideal, 2)
                if length < 3 { c += 60 } else if length < 4 { c += 15 }
                if c < best[end] { best[end] = c; from[end] = start }
            }
        }
        var out: [String] = []
        var end = n
        while end > 0 {
            out.insert(words[from[end]..<end].joined(separator: " "), at: 0)
            end = from[end]
        }
        return out
    }

    private static func cost(ofBreaking words: [String], at i: Int) -> Double {
        var before = words[i - 1]
        while let last = before.last, closers.contains(last) { before.removeLast() }
        if let last = before.last, ",;:.!?\u{2026}\u{2014}\u{2013}".contains(last) || before == "-" { return 0 }
        let next = words[i].lowercased()
        if next.hasPrefix("(") || next == "-" || next == "\u{2014}" || next == "\u{2013}" { return 0 }
        let prev = before.lowercased()
        // Do not strand "and", "to" or "the" at the end of a line.
        if conjunctions.contains(prev) || prepositions.contains(prev) || ["the", "a", "an", "my", "your", "i", "not"].contains(prev) {
            return 60
        }
        if conjunctions.contains(next) { return 8 }
        if prepositions.contains(next) { return 18 }
        return 40
    }
}
