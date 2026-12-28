import Document
import Foundation

/// Finds where words that were written were said, when they were written from what was said: reordered, and with some of them different.
package enum SaidIn {
    /// A script in the parts that can be heard one by one: its paragraphs.
    package static func parts(_ script: String) -> [String] {
        script.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// nil: nothing said is close enough, as with a note in brackets or something written new. `moments`: only in these stretches, in seconds. Empty: anywhere.
    package static func place(of text: String, in words: [Word], moments: [ClosedRange<Double>] = [], least: Double = 0.45) -> ClosedRange<Double>? {
        let wanted = plain(text.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression).split(whereSeparator: \.isWhitespace).map(String.init))
        let all = words.compactMap { w -> (text: String, word: Word)? in
            let p = plain([w.text])
            guard let first = p.first, moments.isEmpty || moments.contains(where: { w.end > $0.lowerBound - 0.3 && w.start < $0.upperBound + 0.3 }) else { return nil }
            return (first, w)
        }
        guard !wanted.isEmpty, !all.isEmpty else { return nil }
        // A word said all the time says little about where.
        var often: [String: Int] = [:]
        for w in all { often[w.text, default: 0] += 1 }
        func weight(_ w: String) -> Double { 1 / Double(often[w] ?? 1).squareRoot() }
        var left: [String: Int] = [:]
        for w in wanted { left[w, default: 0] += 1 }
        let total = wanted.reduce(0) { $0 + weight($1) }

        // Slides over what was said, and keeps the stretch with the most of its words.
        let size = min(all.count, wanted.count + wanted.count / 3)
        var here: [String: Int] = [:], sum = 0.0, best = (sum: 0.0, at: 0)
        for i in all.indices {
            let new = all[i].text
            here[new, default: 0] += 1
            if here[new]! <= left[new] ?? 0 { sum += weight(new) }
            if i >= size {
                let old = all[i - size].text
                if here[old]! <= left[old] ?? 0 { sum -= weight(old) }
                here[old]! -= 1
            }
            if sum > best.sum + 1e-9 { best = (sum, i) }
        }
        guard best.sum / total >= least else { return nil }
        let window = max(0, best.at - size + 1)...best.at
        guard let a = window.first(where: { left[all[$0].text] != nil }), let b = window.last(where: { left[all[$0].text] != nil }) else { return nil }
        // Two stretches that are far apart in the recording are not one: the one with more of the words.
        var runs: [ClosedRange<Int>] = [], from = a
        for i in a..<b where all[i + 1].word.start - all[i].word.end > 6 { runs.append(from...i); from = i + 1 }
        runs.append(from...b)
        let run = runs.max { x, y in x.reduce(0) { $0 + (left[all[$1].text] == nil ? 0 : weight(all[$1].text)) } < y.reduce(0) { $0 + (left[all[$1].text] == nil ? 0 : weight(all[$1].text)) } }!
        let start = max(0, all[run.lowerBound].word.start - 0.15), end = all[run.upperBound].word.end + 0.25
        return start...max(start, end)
    }

    private static func plain(_ words: [String]) -> [String] {
        words.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber } }.filter { !$0.isEmpty }
    }
}
