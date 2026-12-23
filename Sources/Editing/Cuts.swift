import Document
import Foundation

package extension Timeline {
    mutating func addCut(_ a: Double, _ b: Double, why: String, in length: Double) -> UUID? {
        let start = max(0, min(a, b)), end = min(length, max(a, b))
        guard end - start >= Self.shortest else { return nil }
        let cut = Cut(start: start, end: end, why: why)
        cuts.append(cut)
        cuts.sort { $0.start < $1.start }
        return cut.id
    }

    mutating func moveEdge(of id: UUID, start: Bool, to t: Double, in length: Double) {
        guard let i = cuts.firstIndex(where: { $0.id == id }) else { return }
        if cuts[i].isInsert {
            cuts[i].start = min(max(0, t), length)
            cuts[i].end = cuts[i].start
        } else if start {
            cuts[i].start = max(0, min(t, cuts[i].end - Self.shortest))
        } else {
            cuts[i].end = min(length, max(t, cuts[i].start + Self.shortest))
        }
    }

    /// Silences, or unsilences when the range is silent already.
    mutating func toggleQuiet(_ r: Range, in length: Double) {
        let now = Self.merged(quiet, in: length)
        if now.contains(where: { $0.start <= r.start + 0.001 && $0.end >= r.end - 0.001 }) {
            quiet = Self.subtract([r], from: now)
        } else {
            quiet = Self.merged(now + [r], in: length)
        }
    }

    mutating func toggleStar(at t: Double) {
        if let i = stars.firstIndex(where: { abs($0 - t) < 0.25 }) { stars.remove(at: i) } else { stars = (stars + [t]).sorted() }
    }

    /// Long gaps in speech, with a little air left on both sides. `peaks` are 0 to 1, `rate` a second.
    static func pauses(in peaks: [Float], rate: Double, atLeast: Double, air: Double = 0.15) -> [Range] {
        // Quiet is measured against the loudest speech in the take, so a soft mic works too.
        let sorted = peaks.sorted()
        guard let loud = sorted.isEmpty ? nil : sorted[Int(Double(sorted.count - 1) * 0.95)], loud > 0 else { return [] }
        let floor = max(loud * 0.06, 0.002)
        var out: [Range] = []
        var start: Int?
        for i in 0...peaks.count {
            if i < peaks.count, peaks[i] < floor {
                if start == nil { start = i }
            } else if let s = start {
                let from = Double(s) / rate, to = Double(i) / rate
                if to - from >= atLeast { out.append(.init(start: from + (s == 0 ? 0 : air), end: to - (i == peaks.count ? 0 : air))) }
                start = nil
            }
        }
        return out
    }

    mutating func delete(_ r: Range, in length: Double) {
        // Marks inside it mean nothing now. Added parts go with it.
        cuts.removeAll { $0.start >= r.start - 0.001 && $0.end <= r.end + 0.001 && (!$0.isInsert || ($0.start > r.start + 0.001 && $0.start < r.end - 0.001)) }
        stars.removeAll { r.contains($0) }
        guard let id = addCut(r.start, r.end, why: "Deleted", in: length), let i = cuts.firstIndex(where: { $0.id == id }) else { return }
        cuts[i].gone = true
    }

    /// A part that was recorded in, and what it replaced.
    mutating func deletePart(_ id: UUID, in length: Double) {
        guard let cut = cuts.first(where: { $0.id == id }) else { return }
        cuts.removeAll { $0.id == id }
        if !cut.isInsert { delete(.init(start: cut.start, end: cut.end), in: length) }
    }

    /// Puts `fill` over a part. Replaces whatever was recorded over inside it before.
    mutating func recordOver(_ r: Range, with fill: Fill, in length: Double) {
        cuts.removeAll { cut in
            let inside = cut.start >= r.start - 0.001 && cut.end <= r.end + 0.001
            let same = abs(cut.start - r.start) < 0.001 && abs(cut.end - r.end) < 0.001
            return inside && (cut.fill != nil || same)
        }
        guard let id = addCut(r.start, r.end, why: "Recorded over", in: length),
              let i = cuts.firstIndex(where: { $0.id == id }) else { return }
        cuts[i].fill = fill
    }

    /// How much of the recording doesn't play, from 0 to 1, and which stretches. The longest first.
    package func leftOut(in length: Double, files: Set<String>) -> (share: Double, parts: [(range: Range, why: String)]) {
        guard length > 0 else { return (0, []) }
        let pieces = pieces(in: length, files: files)
        // Parts that were moved still play.
        let moved = pieces.compactMap(\.fill).filter(\.isHere).flatMap(\.parts)
        let playing = Self.merged(pieces.filter { $0.fill == nil }.map(\.span) + moved, in: length)
        let out = cuts.filter { cut in
            cut.on && cut.end > cut.start && !playing.contains { $0.start <= cut.start + 0.01 && $0.end >= cut.end - 0.01 }
        }
        return (1 - playing.reduce(0) { $0 + $1.length } / length,
                out.map { (Range(start: max(0, $0.start), end: min($0.end, length)), $0.why) }.sorted { $0.0.length > $1.0.length })
    }

    /// Puts `fill` in place of as much as it is long, from `place` seconds into the cut video. Also over parts that were put in.
    @discardableResult mutating func recordOver(at place: Double, with fill: Fill, in length: Double, files: Set<String>) -> UUID {
        let pieces = pieces(in: length, files: files)
        var new = Cut(start: length, end: length, why: "Recorded over", fill: fill), at = 0.0
        var before: UUID?, after: (id: UUID, seconds: Double)?
        for p in pieces {
            let into = max(0, place - at)
            at += p.length
            guard place < at - 0.0005 else { continue }
            if let id = p.cut, into < Self.shortest { before = id; new.start = p.span.start }
            else if let id = p.cut { after = (id, into); new.start = p.span.end }
            else { new.start = p.span.start + into }
            break
        }
        // What it replaces: a stretch of the recording, and parts that were put in.
        new.end = new.start
        var eaten: [(id: UUID, seconds: Double)] = []
        at = 0
        for p in pieces {
            let from = max(0, place - at), to = min(p.length, place + fill.length - at)
            at += p.length
            guard to - from > 0.0005 else { continue }
            guard let id = p.cut else { new.end = max(new.end, p.span.start + to); continue }
            eaten.append((id, to - from))
            if to > p.length - Self.shortest { new.end = max(new.end, p.span.end) }
        }
        if new.end - new.start < Self.shortest { new.end = new.start }

        if let after, let i = cuts.firstIndex(where: { $0.id == after.id }) {
            let second = splitPart(after.id, at: after.seconds)
            cuts.insert(new, at: i + 1)
            // Its end is what is replaced, if there is any.
            eaten = eaten.compactMap { $0.id != after.id ? $0 : second.map { ($0, eaten.first { $0.id == after.id }?.seconds ?? 0) } }
        } else if let i = cuts.firstIndex(where: { $0.id == before }) {
            cuts.insert(new, at: i)
        } else {
            cuts.append(new)
        }
        for (id, seconds) in eaten {
            guard let i = cuts.firstIndex(where: { $0.id == id }), let old = cuts[i].fill else { continue }
            if seconds > old.length - Self.shortest { cuts.remove(at: i) } else { cuts[i].fill = old.trimmed(start: true, by: seconds, least: Self.shortest, room: .infinity) }
        }
        cuts = cuts.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
        return new.id
    }

    /// The marks made in a recording that starts at `offset`.
    mutating func append(_ marks: [Mark], splits: [Double] = [], removed: [Mark] = [], at offset: Double) {
        let new = Timeline(marks: marks, splits: splits, removed: removed)
        for var cut in new.cuts {
            cut.start += offset
            cut.end += offset
            cuts.append(cut)
        }
        cuts.sort { $0.start < $1.start }
        stars += new.stars.map { $0 + offset }
        self.splits += new.splits.map { $0 + offset }
        self.splits.sort()
    }

    /// Adds `fill` at a point, cutting nothing.
    mutating func insert(_ fill: Fill, at t: Double) {
        cuts.append(Cut(start: t, end: t, why: "Added", fill: fill))
        cuts.sort { $0.start < $1.start }
    }

    /// What to use of a new recording: without its marked cuts, or the silence before and after the talking.
    static func fillParts(marks: [Mark], peaks: [Float], rate: Double, length: Double) -> [Range] {
        var t = Timeline(marks: marks)
        let heard = Double(peaks.count) / rate
        for r in pauses(in: peaks, rate: rate, atLeast: 0.3) where r.start == 0 || r.end >= heard {
            _ = t.addCut(r.start, r.end >= heard ? length : r.end, why: "", in: length)
        }
        return t.kept(in: length)
    }
}
