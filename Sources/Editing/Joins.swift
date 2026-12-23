import Document
import Foundation

/// Where a part that was added meets the recording: an insert, a part recorded over, or a recording that went on from where an earlier one stopped. A few seconds on each side are read for what the added part says again, and for a sentence that was left unfinished. Words only, no model.
package enum Joins {
    /// How many seconds on each side of a join are read.
    package static let window = 8.0

    /// What was found, as cuts of the older recording. The added part is the newest, so it is never cut into.
    package struct Found: Equatable {
        /// The same words said again.
        package var repeats: [Timeline.Suggestion] = []
        /// A sentence that was left unfinished, or starts in the middle.
        package var slips: [Timeline.Suggestion] = []
        package var isEmpty: Bool { repeats.isEmpty && slips.isEmpty }
    }

    private enum How { case insert, recordedOver, continued }

    /// One place where two stretches meet, as word numbers in what plays.
    private struct Join {
        var left: Range<Int>, right: Range<Int>
        var how: How
        /// The older recording is on the left. Otherwise it is on the right.
        var originalLeft: Bool
    }

    /// Changes whenever what could be found there changes: the words, which parts they are in, and where recordings went on.
    package static func fingerprint(_ all: [Word], _ timeline: Timeline, continued: [Double] = []) -> String {
        let isCut = timeline.wordCuts()
        let play = all.filter { !isCut($0) }
        var items = play.map { ($0.cut.map { String($0.uuidString.prefix(8)) } ?? "") + ":" + String(Int(($0.start * 100).rounded())) + ":" + $0.text }
        items += continued.map { String(Int(($0 * 100).rounded())) }
        items += timeline.cuts.compactMap { $0.fill == nil || $0.on != true ? nil : String($0.id.uuidString.prefix(8)) + ($0.isInsert ? "i" : "r") }
        return Edit.Finds.fingerprint(items)
    }

    /// Looks at every join. `all` is everything said, in the order it plays, as the transcript holds it. `continued` is where in the recording each later recording begins.
    package static func find(in all: [Word], _ timeline: Timeline, continued: [Double] = []) -> Found {
        let isCut = timeline.wordCuts()
        let play = all.filter { !isCut($0) }
        guard play.count > 1 else { return .init() }
        let style = Style(play)
        // Stretches of one source: the recording, or one added part. A recording that went on starts a new one.
        var segments: [Range<Int>] = [], from = 0
        for i in play.indices.dropFirst() where play[i - 1].cut != play[i].cut || (play[i].cut == nil && continued.contains { play[i - 1].middle < $0 && $0 <= play[i].middle }) {
            segments.append(from..<i)
            from = i
        }
        segments.append(from..<play.count)
        var joins: [Join] = []
        for k in segments.indices.dropFirst() {
            let a = segments[k - 1], b = segments[k], left = play[a.lowerBound].cut, right = play[b.lowerBound].cut
            switch (left, right) {
            case (nil, nil): joins.append(.init(left: a, right: b, how: .continued, originalLeft: true))
            case let (nil, id?): joins.append(.init(left: a, right: b, how: how(id, timeline), originalLeft: true))
            case let (id?, nil): joins.append(.init(left: a, right: b, how: how(id, timeline), originalLeft: false))
            default: continue  // two added parts: neither is the recording
            }
        }
        var out = Found()
        for join in joins {
            let near = nearby(join, play)
            if let again = same(near, play, style) { out.repeats.append(suggestion(again, join, play)) }
            if let slip = unfinished(near, play, style) { out.slips.append(slip) }
        }
        // One find for one stretch: a repeat says more than a slip.
        out.repeats = distinct(out.repeats)
        out.slips = distinct(out.slips).filter { s in !out.repeats.contains { overlap($0.range, s.range) } }
        return out
    }

    private static func how(_ id: UUID, _ t: Timeline) -> How { t.cuts.first { $0.id == id }?.isInsert == true ? .insert : .recordedOver }

    // MARK: Around a join

    private struct Near {
        /// The words read on each side, as numbers in what plays.
        var left: Range<Int>, right: Range<Int>
        var join: Join
    }

    private static func nearby(_ join: Join, _ play: [Word]) -> Near {
        let edge = join.right.lowerBound
        var lo = join.left.upperBound
        while lo > join.left.lowerBound, play[edge - 1].end - play[lo - 1].start <= window { lo -= 1 }
        var hi = edge
        while hi < join.right.upperBound, play[hi].end - play[edge].start <= window { hi += 1 }
        return Near(left: lo..<edge, right: edge..<max(hi, edge + 1), join: join)
    }

    // MARK: Said again

    private struct Again {
        /// The run on each side, as numbers in what plays.
        var left: Range<Int>, right: Range<Int>
    }

    private static func same(_ near: Near, _ play: [Word], _ style: Style) -> Again? {
        let a = near.left.map { Repeats.plain(play[$0].text) }, b = near.right.map { Repeats.plain(play[$0].text) }
        guard a.count >= 2, b.count >= 2 else { return nil }
        struct Cell { var length = 0, match = 0, miss = 0, content = 0 }
        var grid = [[Cell]](repeating: [Cell](repeating: .init(), count: b.count + 1), count: a.count + 1)
        var best: (again: Again, score: Int)?
        for i in a.indices {
            for j in b.indices {
                let before = grid[i][j]
                if alike(a[i], b[j]) {
                    let cell = Cell(length: before.length + 1, match: before.match + 1, miss: before.miss, content: before.content + (isContent(a[i]) ? 1 : 0))
                    grid[i + 1][j + 1] = cell
                    // The run has to reach the join on both sides to be a restart right there.
                    let touches = i == a.count - 1 && j - cell.length + 1 == 0
                    guard accepted(cell.match, cell.content, cell.miss, touches) else { continue }
                    let score = cell.match * 10 + cell.content + (touches ? 5 : 0)
                    if score > (best?.score ?? 0) {
                        best = (Again(left: near.left.lowerBound + i + 1 - cell.length..<near.left.lowerBound + i + 1,
                                      right: near.right.lowerBound + j + 1 - cell.length..<near.right.lowerBound + j + 1), score)
                    }
                } else if before.match >= 2, before.miss == 0 {
                    // One word heard differently in the middle of the same words.
                    grid[i + 1][j + 1] = Cell(length: before.length + 1, match: before.match, miss: 1, content: before.content)
                }
            }
        }
        return best?.again
    }

    /// Enough to call it the same: not just "I think that".
    private static func accepted(_ match: Int, _ content: Int, _ miss: Int, _ touches: Bool) -> Bool {
        if match >= 3 && content >= 2 { return true }
        if match >= 3 && content >= 1 && touches { return true }
        // Two long words said again right at the join are a restart.
        return match == 2 && content == 2 && miss == 0 && touches
    }

    private static func suggestion(_ again: Again, _ join: Join, _ play: [Word]) -> Timeline.Suggestion {
        // The copy in the recording goes. The added part is the newest and stays.
        let run = join.originalLeft ? again.left : again.right
        let reason: String
        switch join.how {
        case .insert: reason = join.originalLeft ? "Said again after the insert" : "Already said in the insert"
        case .recordedOver: reason = join.originalLeft ? "Said again after the recorded over part" : "Already said in the recorded over part"
        case .continued: reason = "Said again after you went on"
        }
        return .init(range: range(run, play), hint: .init(reason: reason, join: true))
    }

    // MARK: Left unfinished

    private static func unfinished(_ near: Near, _ play: [Word], _ style: Style) -> Timeline.Suggestion? {
        // Without punctuation or capitals in the transcript there is no telling.
        guard style.punctuated, style.capitals else { return nil }
        let join = near.join, edge = join.right.lowerBound
        if join.originalLeft {
            // The sentence before the added part stops, and the added part starts a new one.
            guard !style.ends(play[edge - 1]), !style.continues(play[edge]) else { return nil }
            var from = edge - 1
            while from > near.left.lowerBound, !style.ends(play[from - 1]), play[from].start - play[from - 1].end <= 0.7 { from -= 1 }
            let run = from..<edge
            guard (2...14).contains(run.count) else { return nil }
            return .init(range: range(run, play), hint: .init(reason: reason(join, before: true), join: true))
        }
        // The added part ends a sentence, and the recording goes on in the middle of one.
        guard style.ends(play[edge - 1]), style.continues(play[edge]) else { return nil }
        var to = edge
        while to < near.right.upperBound, !style.ends(play[to]) { to += 1 }
        guard to < near.right.upperBound else { return nil }
        let run = edge..<to + 1
        guard (2...14).contains(run.count) else { return nil }
        return .init(range: range(run, play), hint: .init(reason: reason(join, before: false), join: true))
    }

    private static func reason(_ join: Join, before: Bool) -> String {
        switch join.how {
        case .insert: return before ? "Sentence cut off before the insert" : "Sentence starts mid-way after the insert"
        case .recordedOver: return before ? "Sentence cut off before the recorded over part" : "Sentence starts mid-way after the recorded over part"
        case .continued: return "Sentence cut off before you went on"
        }
    }

    // MARK: Words

    /// How the transcript writes: sentences end with a mark, and start with a capital.
    private struct Style {
        var punctuated = false, capitals = false

        init(_ words: [Word]) {
            let ends = words.filter { Self.mark($0) }.count, upper = words.filter { $0.text.first?.isUppercase == true }.count
            punctuated = ends >= 1 && ends * 30 >= words.count
            capitals = upper * 20 >= words.count
        }

        static func mark(_ w: Word) -> Bool { w.text.last.map { ".?!\u{2026}".contains($0) } ?? false }
        func ends(_ w: Word) -> Bool { Self.mark(w) }

        /// Starts in the middle of a sentence: a small first letter.
        func continues(_ w: Word) -> Bool {
            guard let c = w.text.first(where: { $0.isLetter }), c.isLowercase else { return false }
            // Repeats.plain drops apostrophes, so I'm is "im".
            return !["i", "im", "ill", "ive", "id"].contains(Repeats.plain(w.text))
        }
    }

    /// Small words, which are said again by chance.
    private static let common: Set<String> = [
        "that", "this", "with", "have", "from", "they", "what", "your", "just", "like", "there", "about", "would", "could", "should",
        "think", "know", "really", "going", "then", "than", "them", "their", "were", "been", "will", "when", "where", "which", "because",
        "thing", "things", "some", "very", "much", "more", "into", "over", "only", "even", "here", "also", "want", "well", "okay", "yeah",
        "right", "actually", "basically", "kind", "sort", "these", "those", "other", "being", "said", "does", "mean", "dont", "doesnt", "cant", "thats",
    ]

    private static func isContent(_ plain: String) -> Bool { plain.count >= 4 && !common.contains(plain) }

    /// The same word, or one the speech model heard a little differently.
    private static func alike(_ a: String, _ b: String) -> Bool {
        if a == b { return !a.isEmpty }
        guard min(a.count, b.count) >= 5 else { return false }
        return distance(Array(a), Array(b)) <= (min(a.count, b.count) >= 8 ? 2 : 1)
    }

    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        guard abs(a.count - b.count) <= 2 else { return 3 }
        var row = Array(0...b.count)
        for i in a.indices {
            var last = row[0]
            row[0] = i + 1
            for j in b.indices {
                let old = row[j + 1]
                row[j + 1] = min(row[j + 1] + 1, row[j] + 1, last + (a[i] == b[j] ? 0 : 1))
                last = old
            }
        }
        return row[b.count]
    }

    // MARK: Ranges

    /// From the first word to the last, up to the next word of the same source so no stray breath is left.
    private static func range(_ run: Range<Int>, _ play: [Word]) -> Timeline.Range {
        let end = play[run.upperBound - 1].end
        guard run.upperBound < play.count, play[run.upperBound].cut == play[run.upperBound - 1].cut else { return .init(start: play[run.lowerBound].start, end: end) }
        return .init(start: play[run.lowerBound].start, end: max(end, min(play[run.upperBound].start, end + 0.15)))
    }

    private static func overlap(_ a: Timeline.Range, _ b: Timeline.Range) -> Bool {
        max(0, min(a.end, b.end) - max(a.start, b.start)) >= min(a.length, b.length) * 0.5
    }

    private static func distinct(_ all: [Timeline.Suggestion]) -> [Timeline.Suggestion] {
        var out: [Timeline.Suggestion] = []
        for s in all.sorted(by: { $0.range.start < $1.range.start }) where !out.contains(where: { overlap($0.range, s.range) }) { out.append(s) }
        return out
    }
}

package extension Timeline.Cut {
    /// Found for a join, and the same stretch as another find of the same kind.
    func duplicates(_ other: Timeline.Cut) -> Bool {
        why == other.why && max(0, min(end, other.end) - max(start, other.start)) >= min(end - start, other.end - other.start) * 0.5
    }
}
