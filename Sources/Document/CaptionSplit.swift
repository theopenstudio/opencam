import Foundation

/// A caption's words, taken apart and put together again, so it can be split at a word and one word can be left out.
/// The words keep their `*stars*`: a starred stretch that is cut in two is closed in the first part and opened again in the second.
/// It only works on the text. Nothing here touches a recording.
package enum CaptionSplit {
    private static func pieces(_ text: String) -> [String] { text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init) }

    /// A piece is a word when it has a letter or a number in it, as the caption itself counts them.
    private static func isWord(_ piece: String) -> Bool { piece.contains { $0.isLetter || $0.isNumber } }

    /// The places of the words among the pieces.
    private static func spots(_ pieces: [String]) -> [Int] { pieces.indices.filter { isWord(pieces[$0]) } }

    /// The words as people read them: no stars, no spaces around.
    package static func words(_ text: String) -> [String] {
        let all = pieces(text)
        return spots(all).map { all[$0].replacingOccurrences(of: "*", with: "") }
    }

    /// The words, cut in two before word `n` (counted from 0). nil: it can't be cut there, because one part would have no word.
    package static func split(_ text: String, before n: Int) -> (first: String, second: String)? {
        let all = pieces(text), spot = spots(all)
        guard n > 0, n < spot.count else { return nil }
        let at = spot[n]
        var first = Array(all[..<at]), second = Array(all[at...])
        // A starred stretch that goes over the cut is closed here and opened there.
        let stars = first.reduce(0) { $0 + $1.filter { $0 == "*" }.count }
        if stars % 2 == 1, !first.isEmpty {
            first[first.count - 1] += "*"
            second[0] = "*" + second[0]
        }
        return (first.joined(separator: " "), second.joined(separator: " "))
    }

    /// The words without word `n`. nil: there is no such word, or it is the only one.
    package static func removing(_ text: String, word n: Int) -> String? {
        var all = pieces(text)
        let spot = spots(all)
        guard spot.count > 1, spot.indices.contains(n) else { return nil }
        let at = spot[n], gone = all.remove(at: at)
        // A star that opened or closed a stretch moves to the word beside it, so the other stars still pair up.
        let opens = gone.hasPrefix("*") && !gone.dropFirst().hasPrefix("*"), closes = gone.hasSuffix("*") && gone.count > 1
        let stars = gone.filter { $0 == "*" }.count
        if stars % 2 == 1 {
            if opens, at < all.count { all[at] = "*" + all[at] }
            else if closes, at > 0 { all[at - 1] += "*" }
        }
        return all.joined(separator: " ")
    }

    /// The word a cut at time `t` goes before: the first one said after it. nil: none, or it would be the first, so nothing would come before the cut.
    package static func word(at t: Double, times: [Double]) -> Int? {
        guard let i = times.firstIndex(where: { $0 > t }), i > 0 else { return nil }
        return i
    }
}
