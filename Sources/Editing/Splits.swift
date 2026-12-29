import Document
import Foundation

/// Splitting one thing, or everything under a moment. A split changes nothing in how the video looks or sounds: it only makes two of one, each to change on its own.
/// Times are seconds in the recording.
package extension Timeline {
    /// The voice and the picture can each be split and worked on alone.
    enum Track { case voice, picture }

    /// The splits of one of them alone.
    func splits(of track: Track) -> [Double] { (track == .voice ? voiceSplits : pictureSplits) ?? [] }

    private mutating func set(splits: [Double], of track: Track) {
        let all = splits.isEmpty ? nil : splits.sorted()
        if track == .voice { voiceSplits = all } else { pictureSplits = all }
    }

    /// Not at an end of `bounds`, the stretches of the recording that play: nothing would be on one side.
    private func room(at t: Double, in bounds: [Range]) -> Bool { bounds.contains { t > $0.start + Self.shortest && t < $0.end - Self.shortest } }

    /// The voice and the picture together, as C does. false: nothing to split there.
    @discardableResult mutating func splitBoth(at t: Double, in bounds: [Range]) -> Bool {
        guard room(at: t, in: bounds), !splits.contains(where: { abs($0 - t) < Self.shortest }) else { return false }
        splits.append(t)
        for track in [Track.voice, .picture] { set(splits: splits(of: track).filter { abs($0 - t) >= Self.shortest }, of: track) }
        return true
    }

    func canSplit(_ track: Track, at t: Double, in bounds: [Range]) -> Bool {
        room(at: t, in: bounds) && !(splits + splits(of: track)).contains { abs($0 - t) < Self.shortest }
    }

    @discardableResult mutating func split(_ track: Track, at t: Double, in bounds: [Range]) -> Bool {
        guard canSplit(track, at: t, in: bounds) else { return false }
        set(splits: splits(of: track) + [t], of: track)
        return true
    }

    /// Takes away the split of one row where `r` starts. It becomes what is before it: heard or silent, seen or hidden.
    mutating func join(_ track: Track, _ r: Range, in length: Double) {
        let all = splits(of: track)
        guard let at = all.first(where: { abs($0 - r.start) < 0.001 }) else { return }
        set(splits: all.filter { $0 != at }, of: track)
        let off = track == .voice ? quiet : dark ?? [], before = at - 0.01
        let rest = Self.subtract([r], from: Self.merged(off, in: length))
        let new = off.contains { $0.contains(before) } ? Self.merged(rest + [r], in: length) : rest
        if track == .voice { quiet = new } else { dark = new.isEmpty ? nil : new }
    }

    /// Hides the picture of `r`, or brings it back.
    mutating func toggleDark(_ r: Range, in length: Double) {
        var t = Timeline()
        t.quiet = dark ?? []
        t.toggleQuiet(r, in: length)
        dark = t.quiet.isEmpty ? nil : t.quiet
    }

    // MARK: What lies over the take

    private static func inside(_ t: Double, _ start: Double, _ end: Double) -> Bool { t >= start + Layer.shortest - 0.0001 && t <= end - Layer.shortest + 0.0001 }

    /// The word of a caption a split at `t` goes before. `times`: when each word is said.
    private func word(_ l: Layer, at t: Double, _ times: (Layer) -> [Double]) -> Int? {
        guard l.length >= 2 * Layer.shortest, let words = l.words, let n = CaptionSplit.word(at: t, times: times(l)), CaptionSplit.split(words, before: n) != nil else { return nil }
        return n
    }

    func canSplitLayer(_ id: String, at t: Double, times: (Layer) -> [Double]) -> Bool {
        guard let l = layer(id), l.isUsable, l.kind != .transition, Self.inside(t, l.start, l.end) else { return false }
        return l.kind != .caption || word(l, at: t, times) != nil
    }

    /// Two of layer `id`, meeting at `t`. The second goes on where the first stops: in its file, without coming in again, and it remembers which one it goes on from.
    /// `pieces`: the take as it plays, for how far into its file that is. Returns the second's id.
    @discardableResult mutating func splitLayer(_ id: String, at t: Double, pieces: [Piece], times: (Layer) -> [Double]) -> String? {
        guard canSplitLayer(id, at: t, times: times), let l = layer(id), let i = layers?.firstIndex(where: { $0.id == id }) else { return nil }
        let played = Timeline.clock(pieces)(l, [t]).first ?? 0
        var second: Layer
        if l.kind == .caption {
            guard let n = word(l, at: t, times), let made = splitCaption(id, before: n, at: t), let new = layer(made.second) else { return nil }
            second = new
            second.whole = l.words
        } else {
            second = l
            second.id = UUID().uuidString
            second.start = t
            second.enter = .cut
            (second.answered, second.note) = (nil, nil)
            layers?[i].end = t
            layers?.insert(second, at: i + 1)
        }
        // A clip or a sound plays on from there.
        if (l.asset != nil || l.clip != nil || l.kind == .broll || l.kind == .sound), played > 0 { second.from = l.from + played }
        second.goesOn = id
        for k in layers!.indices where layers![k].goesOn == id && layers![k].id != second.id { layers![k].goesOn = second.id }
        layers![i + 1] = second
        return second.id
    }

    func canSplitBlur(_ id: UUID, at t: Double) -> Bool {
        guard let b = blur(id) else { return false }
        return Self.inside(t, b.start, b.end)
    }

    /// Two of mask `id`. A mask that moves keeps its path: both have a place at the meeting. Returns the second's id.
    @discardableResult mutating func splitBlur(_ id: UUID, at t: Double) -> UUID? {
        guard canSplitBlur(id, at: t), let i = blurs?.firstIndex(where: { $0.id == id }), let b = blurs?[i] else { return nil }
        var first = b, second = b
        second.id = UUID()
        second.start = t
        // A mask also covers a thousandth of a second past each end, so this is where the two meet without both covering one frame.
        first.end = t - 0.002
        if b.moves {
            let now = Blur.Key(at: t, box: b.box(at: t))
            first.keys = b.keys.filter { $0.at < t } + [now]
            second.keys = [now] + b.keys.filter { $0.at > t }
        }
        blurs?[i] = first
        blurs?.insert(second, at: i + 1)
        return second.id
    }

    func canSplitNote(_ id: UUID, at t: Double) -> Bool {
        guard let n = notes?.first(where: { $0.id == id }), let end = n.end, !n.isTransition else { return false }
        return Self.inside(t, n.start, end)
    }

    @discardableResult mutating func splitNote(_ id: UUID, at t: Double) -> UUID? {
        guard canSplitNote(id, at: t), let i = notes?.firstIndex(where: { $0.id == id }), let n = notes?[i] else { return nil }
        var second = n
        second.id = UUID()
        second.start = t
        notes?[i].end = t
        notes?.insert(second, at: i + 1)
        return second.id
    }

    /// Every layer, mask and note that `t` is inside. What can't be split there stays as it is.
    mutating func splitOverlays(at t: Double, pieces: [Piece], times: (Layer) -> [Double]) {
        for l in layers ?? [] { splitLayer(l.id, at: t, pieces: pieces, times: times) }
        for b in blurs ?? [] { splitBlur(b.id, at: t) }
        for n in notes ?? [] { splitNote(n.id, at: t) }
    }
}
