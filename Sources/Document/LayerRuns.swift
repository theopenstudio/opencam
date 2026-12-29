import Foundation

/// One stretch of the edited video where a layer shows. A layer on a part that was moved away or copied has more than one.
package struct LayerRun: Equatable, Sendable {
    package var layer: Layer
    /// In the edited video's time.
    package var start: Double, end: Double
    /// How much of the layer already played before this.
    package var played: Double
    package var length: Double { end - start }

    package init(layer: Layer, start: Double, end: Double, played: Double) { self.layer = layer; self.start = start; self.end = end; self.played = played }
}

/// A stretch of the edited video, and what it stands for in the recording.
private struct Stretch { var at: Double, length: Double, from: Double, to: Double }

private extension Timeline {
    static func stretches(_ pieces: [Piece]) -> (all: [Stretch], once: [Stretch]) {
        var stretches: [Stretch] = [], at = 0.0
        for p in pieces {
            if let fill = p.fill, fill.isHere {
                for part in fill.parts { stretches.append(.init(at: at, length: part.length, from: part.start, to: part.end)); at += part.length }
            } else {
                stretches.append(.init(at: at, length: p.length, from: p.span.start, to: p.span.end))
                at += p.length
            }
        }
        // What plays of the recording at all, once each, to tell how much of a layer came before a moment.
        var once: [Stretch] = []
        for s in stretches.sorted(by: { ($0.from, $0.to) < ($1.from, $1.to) }) {
            let from = max(s.from, once.map(\.to).max() ?? -1)
            if s.to > s.from {
                guard s.to > from else { continue }
                once.append(.init(at: 0, length: s.length * (s.to - from) / (s.to - s.from), from: from, to: s.to))
            } else if !once.contains(where: { $0.from < s.from && $0.to > s.from }) {
                once.append(s)
            }
        }
        return (stretches, once)
    }

    /// `after`: what was put in at exactly `t` is counted too.
    static func played(_ l: Layer, before t: Double, after: Bool, _ once: [Stretch]) -> Double {
        once.reduce(0) { sum, s in
                if s.to <= s.from { return s.from > l.start && (after ? s.from <= t : s.from < t) ? sum + s.length : sum }
                let a = max(s.from, l.start), b = min(s.to, t)
                return b > a ? sum + s.length * (b - a) / (s.to - s.from) : sum
            }
    }
}

package extension Timeline {
    /// Tells how much of a layer has played when each of some times, in the recording, comes. Made once for all the layers.
    static func clock(_ pieces: [Piece]) -> (Layer, [Double]) -> [Double] {
        let once = stretches(pieces).once
        return { l, times in times.map { played(l, before: $0, after: true, once) } }
    }

    /// Every stretch where a layer shows, by start. Like blurs, a layer stays on what it was put on: it goes along with a part that was moved or copied,
    /// and a layer whose part was cut has none.
    func layerRuns(_ pieces: [Piece]) -> [LayerRun] {
        let all = joinedLayers.filter(\.isUsable)
        guard !all.isEmpty else { return [] }
        let (stretches, once) = Self.stretches(pieces)
        func played(_ l: Layer, before t: Double, after: Bool) -> Double { Self.played(l, before: t, after: after, once) }
        var out: [LayerRun] = []
        for l in all {
            var runs: [LayerRun] = []
            for s in stretches {
                let a: Double, b: Double, done: Double
                if s.to <= s.from {
                    // Something put in at one moment: shown there only if the layer is on both sides of it.
                    guard s.from > l.start, s.from < l.end else { continue }
                    (a, b, done) = (s.at, s.at + s.length, played(l, before: s.from, after: false))
                } else {
                    let from = max(s.from, l.start), to = min(s.to, l.end), k = s.length / (s.to - s.from)
                    guard to > from else { continue }
                    (a, b, done) = (s.at + (from - s.from) * k, s.at + (to - s.from) * k, played(l, before: from, after: true))
                }
                // Goes on from where the last stretch stopped. Anything else is a jump, or a copy starting over.
                if let last = runs.last, abs(last.end - a) < 0.0005, abs(last.played + last.length - done) < 0.002 {
                    runs[runs.count - 1].end = b
                } else {
                    runs.append(.init(layer: l, start: a, end: b, played: done))
                }
            }
            out += runs.filter { $0.length > 0.001 }
        }
        return out.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }
}
