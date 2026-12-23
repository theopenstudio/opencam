import Document
import Foundation

package extension Timeline {
    /// A cut that isn't made until it's turned on.
    struct Suggestion: Equatable {
        package let range: Range, hint: Hint

        package init(range: Range, hint: Hint) {
            self.range = range
            self.hint = hint
        }
    }

    /// Takes the place of earlier suggestions of this kind, from the same program. What is cut already isn't suggested. Returns how many there are.
    @discardableResult mutating func suggest(_ all: [Suggestion], why: String, in length: Double, by: String? = nil, replace: Bool = true, on: Bool = false) -> Int {
        if replace { cuts.removeAll { $0.isSuggestion && $0.why == why && $0.hint?.by == by } }
        let there = cuts.filter(\.isSuggestion)
        let made = Self.merged(cuts.filter(\.on).map { .init(start: $0.start, end: $0.end) }, in: length)
        let new = all.compactMap { s -> Cut? in
            let start = max(0, s.range.start), end = min(length, s.range.end)
            guard end - start >= Self.shortest, Self.subtract(made, from: [.init(start: start, end: end)]).reduce(0, { $0 + $1.length }) > (end - start) * 0.2 else { return nil }
            if !on, !replace, there.contains(where: { abs($0.start - start) < 0.05 && abs($0.end - end) < 0.05 }) { return nil }
            return Cut(start: start, end: end, why: why, on: on, hint: s.hint)
        }
        cuts += new
        cuts.sort { $0.start < $1.start }
        return new.count
    }

    /// Plays this stretch again. Parts recorded over stay as they are.
    mutating func keep(_ r: Range) {
        cuts = cuts.flatMap { cut -> [Cut] in
            guard cut.on, cut.gone != true, cut.settled != true, cut.fill == nil, cut.start < r.end, cut.end > r.start else { return [cut] }
            return Self.subtract([r], from: [.init(start: cut.start, end: cut.end)]).filter { $0.length >= 0.16 }.map { Cut(start: $0.start, end: $0.end, why: cut.why, hint: cut.hint) }
        }
    }

    /// Of several tries, this one stays, and the one that would have is cut instead. All the tries of that line follow.
    mutating func keepInstead(_ id: UUID) { Retakes.keep(id, in: &cuts) }

    /// What was said more than once, without what is cut already.
    func repeats(in words: [Word], _ rule: Repeats.Rule) -> [Suggestion] {
        let isCut = wordCuts()
        let left = words.filter { $0.cut == nil && !isCut($0) }
        func range(_ r: Swift.Range<Int>) -> Range {
            let end = left[r.upperBound - 1].end
            return .init(start: left[r.lowerBound].start, end: r.upperBound < left.count ? max(end, min(left[r.upperBound].start, end + 0.15)) : end)
        }
        return Repeats.find(in: left, rule).flatMap { found in
            let group = UUID(), keep = range(found.tries[found.keep])
            return found.tries.indices.filter { $0 != found.keep }.map {
                Suggestion(range: range(found.tries[$0]), hint: .init(reason: "Said again at " + Self.clock(keep.start), keep: keep, group: group))
            }
        }
    }

    static func clock(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
}
