import Foundation

package extension Array {
    /// Binary search. The predicate must be true up to a single boundary, then false.
    func prefixCount(while matches: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = low + (high - low) / 2
            if matches(self[mid]) { low = mid + 1 } else { high = mid }
        }
        return low
    }
}

/// The edit of one take. Every time is seconds in the recording.
package struct Timeline: Codable, Equatable {
    package struct Cut: Codable, Equatable, Identifiable {
        package var id = UUID()
        package var start: Double, end: Double
        package var why: String
        /// false: kept in the list, but not cut.
        package var on = true
        /// Plays in place of what was cut. With nothing cut, it is added at `start`.
        package var fill: Fill?
        /// Deleted: not on the timeline or in the list any more. Only undo brings it back.
        package var gone: Bool?
        /// With a fill: what it replaced is deleted.
        package var settled: Bool?
        /// Found for you. While the cut is off, it is only a suggestion.
        package var hint: Hint?
        /// What cuts that were found in silence are called.
        package static let pause = "Pause"
        /// Cut out of a silence, measured from sound. It holds no speech, so it never strikes a word.
        package var isPause: Bool { why == Self.pause && fill == nil }
        package var isInsert: Bool { fill != nil && start == end }
        package var isSuggestion: Bool { hint != nil && !on && gone != true }

        package init(id: UUID = UUID(), start: Double, end: Double, why: String, on: Bool = true, fill: Fill? = nil, gone: Bool? = nil, settled: Bool? = nil, hint: Hint? = nil) {
            self.hint = hint
            self.id = id
            self.start = start
            self.end = end
            self.why = why
            self.on = on
            self.fill = fill
            self.gone = gone
            self.settled = settled
        }
    }

    /// Why a cut was suggested. New in 1.11.
    package struct Hint: Codable, Equatable {
        package var reason: String
        /// The try that stays, if this is one of several. They share a group.
        package var keep: Range?
        package var group: UUID?
        /// The program outside the app that suggested it.
        package var by: String?
        /// That program cut it itself. New in 1.15.
        package var done: Bool?
        /// The AI thinks an earlier try was better, and says why in a few words. It changes nothing. New in 1.36.
        package var better: String?
        /// Found where a part that was added meets the recording. Looking again replaces these and nothing else. New in 1.36.
        package var join: Bool?

        package init(reason: String, keep: Range? = nil, group: UUID? = nil, by: String? = nil, done: Bool? = nil, better: String? = nil, join: Bool? = nil) {
            self.better = better
            self.join = join
            self.done = done
            self.by = by
            self.reason = reason
            self.keep = keep
            self.group = group
        }
    }

    /// Part of another take, recorded over this one. Or part of this take, moved or copied.
    package struct Fill: Codable, Equatable {
        /// Stands for this take. Not a name a file can have, so versions from before this leave the part out.
        package static let here = "."
        package var isHere: Bool { file == Self.here }
        /// The other take's movie file name.
        package var file: String
        /// What plays, in that take's own time.
        package var parts: [Range]
        /// Footage that was put in, not a recording of this take: a clip from the library, or a file in the project. Its `file` names where to look.
        /// No file can have such a name, so versions from before this leave the part out.
        package var isFootage: Bool { Self.isFootage(file) }
        package static func isFootage(_ file: String) -> Bool { file.hasPrefix(library) || file.hasPrefix(made) }
        private static let library = "library/", made = "made/"
        package static func name(clip id: String) -> String { library + id }
        package static func name(_ asset: Layer.Asset) -> String { "\(made)\(asset.job)/\(asset.file)" }
        /// The library's clip it names, or the project's file.
        package static func footage(_ file: String) -> (clip: String?, asset: Layer.Asset?) {
            if file.hasPrefix(library) { return (String(file.dropFirst(library.count)), nil) }
            let parts = file.split(separator: "/", maxSplits: 2).map(String.init)
            return parts.count == 3 && file.hasPrefix(made) ? (nil, .init(job: parts[1], file: parts[2])) : (nil, nil)
        }
        /// Only words said in here belong to it. nil: all of them.
        package var whole: Range?
        package var length: Double { parts.reduce(0) { $0 + $1.length } }

        /// In that take, what plays this many seconds in.
        package func time(_ seconds: Double) -> Double {
            var left = seconds
            for p in parts {
                if left < p.length { return p.start + left }
                left -= p.length
            }
            return parts.last?.end ?? 0
        }

        package init(file: String, parts: [Range], whole: Range? = nil) {
            self.file = file
            self.parts = parts
            self.whole = whole
        }
    }

    /// The same moments, filmed by another camera.
    package struct Picture: Codable, Equatable {
        /// Its movie file name.
        package var file: String
        /// Its time is the recording's time plus this, in seconds.
        package var offset: Double
        /// Its sound plays too, in place of the mic.
        package var sound: Bool
        /// How long it is, and what it was called before it was copied here. nil before 1.8.
        package var length: Double?
        package var from: String?
        /// The only part of the recording it is for, if the recording was paused and the camera wasn't. New in 1.10.
        package var start: Double?, end: Double?

        package init(file: String, offset: Double, sound: Bool = false, length: Double? = nil, from: String? = nil, start: Double? = nil, end: Double? = nil) {
            self.start = start
            self.end = end
            self.length = length
            self.from = from
            self.file = file
            self.offset = offset
            self.sound = sound
        }
    }

    /// One stretch of the edited video.
    package struct Piece: Equatable {
        /// What it stands for in the recording.
        package var span: Range
        /// How long it plays. The same as the span, unless it is a fill.
        package var length: Double
        package var fill: Fill?
        /// The cut it fills.
        package var cut: UUID?

        package init(_ span: Range, fill: Fill? = nil, cut: UUID? = nil) {
            self.span = span
            self.fill = fill
            self.cut = cut
            length = fill?.length ?? span.length
        }
    }

    package struct Range: Codable, Equatable, Hashable {
        package var start: Double, end: Double
        package var length: Double { end - start }
        package func contains(_ t: Double) -> Bool { t >= start && t < end }

        package init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    /// A stretch the person said not to cut, of one kind of find.
    package struct Declined: Codable, Equatable {
        package var start: Double, end: Double
        package var why: String

        package init(start: Double, end: Double, why: String) {
            self.start = start
            self.end = end
            self.why = why
        }

        /// Does a find of this kind, at this place, count as the same one. Mostly the same stretch.
        package func covers(_ start: Double, _ end: Double, _ why: String) -> Bool {
            guard why == self.why else { return false }
            let both = min(end, self.end) - max(start, self.start), mine = max(end - start, 0.001)
            return both >= mine * 0.5 || both >= max(self.end - self.start, 0.001) * 0.5
        }
    }

    /// Pieces shorter than this are not worth a cut.
    package static let shortest = 0.04

    package var cuts: [Cut] = []
    package var splits: [Double] = []
    /// Where the voice is silent and the picture plays on.
    package var quiet: [Range] = []
    /// Splits of the voice alone and of the picture alone, and where the picture is hidden while the voice plays on. Recording time, as `splits` and `quiet`. nil: none.
    package var voiceSplits: [Double]?
    package var pictureSplits: [Double]?
    package var dark: [Range]?
    package var stars: [Double] = []
    package var voiceOn = true
    package var pictureOn = true
    package var volume = 1.0
    package var clean = false
    /// nil: as it was recorded.
    package var frame: FrameShape?
    /// Layouts changed after recording, for each video file. The others are as they were recorded.
    package var scenes: [String: [SceneFile.Change]]?
    /// Whether one layout glides into the next. nil: as it was recorded.
    package var smooth: Bool?
    /// Camera files that play in place of a recording's own picture, for each recording. The last one that covers a moment is used.
    package var pictures: [String: [Picture]]?
    /// A second camera's files, for each recording. They play only in `angleRanges`. See `playing`. New in 1.27.
    package var angles: [String: [Picture]]?
    /// Where, in each recording's own time, camera 2 plays. Everywhere else, camera 1 does. New in 1.27.
    package var angleRanges: [String: [Range]]?
    /// The camera's picture is flipped left to right. New in 1.14.
    package var flipped: Bool?
    /// Parts of the picture that are hidden. See `hidden`.
    package var blurs: [Blur]?
    /// New in 1.26.
    package var notes: [Note]?
    /// Free text about editing the whole video, for whoever edits it next. nil: the template's text, in settings. "" is none. New in 1.32.
    package var generalNotes: String?
    /// The color of the take's picture, and of the second camera's. nil: as recorded. New in 1.29.
    package var grade: Grade?
    package var grade2: Grade?
    /// How the voice sounds. nil: as recorded. New in 1.38.
    package var sound: Sound?
    /// The noise is taken out from under the words too. It counts only while `clean` is on. nil: no. New in 1.99.29.
    package var clearVoice: Bool?
    /// Finds the person said no to, so they are not found again. `why` is the kind, as in a cut's `why`. In undo, like any edit. New in 1.35.
    package var declined: [Declined]?
    /// Parts with a color of their own, for each recording's file, in its time. New in 1.29.
    package var gradeParts: [String: [Grade.Part]]?
    /// Stretches of a recording's file whose frames were stretched to its size, for each recording, in the file's own time. New in 1.31.
    package var shapes: [String: [ShapeFix]]?
    /// How the desk or whiteboard a camera filmed is looked at, where that was changed after the take, for each recording's file. nil: as in the take's own layouts. New in 1.138.
    package var filmed: [String: [FilmedScreen]]?
    /// The room the take sits in. nil: none. New in 1.38.
    package var room: RoomRef?
    /// Zooms, captions, B-roll, pictures, graphics and sounds laid over the take. See `Layer`. New in 1.65.
    package var layers: [Layer]?
    /// Other people in the take, each with a voice of their own. New in 1.100.
    package var guests: [Guest]?

    package init() {}

    package init(marks: [Mark], splits: [Double] = [], removed: [Mark] = []) {
        self.splits = splits.sorted()
        for mark in marks {
            switch mark {
            case let .cut(start, end, reason, _):
                let why: String
                switch reason {
                case .scrap: why = "Scrap"
                case .manual: why = "Cut"
                case .retake: why = "Redone line"
                }
                cuts.append(.init(start: start, end: end, why: why))
            case let .keeper(at): stars.append(at)
            }
        }
        // Taken away while recording: still there, switched off, so it can be turned back on.
        for mark in removed {
            if case let .cut(start, end, reason, _) = mark {
                let why: String
                switch reason {
                case .scrap: why = "Scrap"
                case .manual: why = "Cut"
                case .retake: why = "Redone line"
                }
                cuts.append(.init(start: start, end: end, why: why, on: false))
            }
        }
        cuts.sort { $0.start < $1.start }
        stars.sort()
    }

    /// With `blurs`, they go along, to stay on what they hide.
    package mutating func flip(blurs move: Bool) {
        flipped = flipped == true ? nil : true
        if move { blurs = blurs?.map(\.flipped) }
    }

    // MARK: What was deleted

    package func gone(in length: Double) -> [Range] { Self.merged(cuts.filter { $0.gone == true && $0.on }.map { .init(start: $0.start, end: $0.end) }, in: length) }

    /// The other takes it uses.
    package var files: [String] { parts + (pictures ?? [:]).values.joined().map(\.file) + (angles ?? [:]).values.joined().map(\.file) }
    /// The ones that were recorded into it.
    package var parts: [String] { cuts.compactMap { $0.fill.flatMap { $0.isHere ? nil : $0.file } } }

    /// What plays there, if it can.
    private func fill(_ cut: Cut, in length: Double, files: Set<String>) -> Fill? {
        guard cut.on, var fill = cut.fill, fill.isHere || files.contains(fill.file) else { return nil }
        if fill.isHere {  // the take can get shorter
            fill.parts = fill.parts.map { .init(start: $0.start, end: min($0.end, length)) }.filter { $0.length > 0 }
        }
        return fill.length >= Self.shortest ? fill : nil
    }

    /// With `hide`, cuts take no room either. What was recorded over takes none: the new part is there in its place, as long as it is.
    package func axis(in length: Double, files: Set<String> = [], hide: Bool = false) -> Axis {
        let filled = cuts.compactMap { c in c.gone == true ? nil : fill(c, in: length, files: files).map { (cut: c, length: $0.length) } }
        var none = gone(in: length) + filled.map { .init(start: $0.cut.start, end: $0.cut.end) }
        if hide { none += cuts.filter { $0.on && $0.fill == nil }.map { .init(start: $0.start, end: $0.end) } }
        // What was added at a point plays before what was recorded over from there.
        let order = filled.filter(\.cut.isInsert) + filled.filter { !$0.cut.isInsert }
        return .init(gone: Self.merged(none, in: length), length: length, inserts: order.map { ($0.cut.id, min(max($0.cut.start, 0), length), $0.length) })
    }

    /// The recording's time, with what was deleted taken out.
    package struct Axis: Equatable {
        package let gone: [Range]
        package let total: Double
        /// The view position of each removed range before inserts. Both directions
        /// can find the last seam in logarithmic time, even for each waveform pixel.
        private let seams: [Double]

        /// A part that was added: one point in the recording, but it takes up room.
        package struct Insert: Equatable {
            package let id: UUID
            package let at: Double, length: Double
            /// Where it starts.
            package let view: Double
            /// Total inserted through the end of this part.
            fileprivate let accumulated: Double
        }

        /// In order.
        package let inserts: [Insert]

        private static func plain(_ t: Double, _ gone: [Range], _ seams: [Double]) -> Double {
            let n = gone.prefixCount { $0.start <= t }
            guard n > 0 else { return t }
            return seams[n - 1] + max(0, t - gone[n - 1].end)
        }

        /// At an added part, its start.
        package func view(_ t: Double) -> Double {
            let n = inserts.prefixCount { $0.at < t }
            return Self.plain(t, gone, seams) + (n == 0 ? 0 : inserts[n - 1].accumulated)
        }

        /// How much was added at exactly this point.
        package func added(at t: Double) -> Double {
            let first = inserts.prefixCount { $0.at < t }
            return inserts[first...].prefix { $0.at == t }.reduce(0) { $0 + $1.length }
        }

        /// At a seam, after it. In an added part, where that was added.
        package func time(_ v: Double) -> Double {
            var plain = v
            let n = inserts.prefixCount { $0.view <= v }
            if n > 0 {
                let part = inserts[n - 1]
                let end = part.view + part.length
                if v < end { return part.at }
                // Subtracting a long insert can round a seam back into the previous clip.
                plain = v == end ? Self.plain(part.at, gone, seams) : v - part.accumulated
            }
            let count = seams.prefixCount { $0 <= plain }
            guard count > 0 else { return plain }
            return gone[count - 1].end + (plain - seams[count - 1])
        }

        /// The added part there, and how far into what was added at that point.
        package func inside(_ v: Double) -> (part: Insert, seconds: Double)? {
            let n = inserts.prefixCount { $0.view <= v }
            guard n > 0 else { return nil }
            let part = inserts[n - 1]
            guard v < part.view + part.length else { return nil }
            return (part, v - view(part.at))
        }

        /// The removed ranges are sorted and merged by axis(in:files:hide:).
        package init(gone: [Range], length: Double, inserts: [(id: UUID, at: Double, length: Double)] = []) {
            self.gone = gone
            var end = 0.0, view = 0.0
            let seams = gone.map { range in
                view += range.start - end
                end = range.end
                return view
            }
            self.seams = seams
            var out: [Insert] = [], extra = 0.0
            for i in inserts.sorted(by: { $0.at < $1.at }) {
                let start = Self.plain(i.at, gone, seams) + extra
                extra += i.length
                out.append(.init(id: i.id, at: i.at, length: i.length, view: start, accumulated: extra))
            }
            self.inserts = out
            total = Self.plain(length, gone, seams) + extra
        }
    }

    // MARK: What is left

    package static func merged(_ ranges: [Range], in length: Double, from minimum: Double = 0) -> [Range] {
        var out: [Range] = []
        for r in ranges.sorted(by: { $0.start < $1.start }) {
            let start = max(minimum, r.start), end = min(length, r.end)
            guard end > start else { continue }
            if let last = out.last, start <= last.end {
                out[out.count - 1].end = max(last.end, end)
            } else {
                out.append(.init(start: start, end: end))
            }
        }
        return out
    }

    /// `ranges` with `holes` taken out. Both sorted and merged.
    package static func subtract(_ holes: [Range], from ranges: [Range]) -> [Range] {
        var out: [Range] = []
        for r in ranges {
            var at = r.start
            for h in holes where h.end > at && h.start < r.end {
                if h.start > at { out.append(.init(start: at, end: h.start)) }
                at = max(at, h.end)
            }
            if r.end > at { out.append(.init(start: at, end: r.end)) }
        }
        return out
    }

    package func removed(in length: Double) -> [Range] {
        Self.merged(cuts.filter(\.on).map { .init(start: $0.start, end: $0.end) }, in: length)
    }

    package func kept(in length: Double) -> [Range] {
        guard length > 0 else { return [] }
        return Self.subtract(removed(in: length), from: [.init(start: 0, end: length)]).filter { $0.length >= Self.shortest }
    }

    /// The kept parts, also divided at the splits.
    package func clips(in length: Double) -> [Range] {
        kept(in: length).flatMap { r -> [Range] in
            let points = [r.start] + splits.filter { $0 > r.start && $0 < r.end }.sorted() + [r.end]
            return zip(points, points.dropFirst()).map { Range(start: $0, end: $1) }
        }
    }

    /// Everything that plays, in order. Fills whose file is not in `files` are left out.
    package func pieces(in length: Double, files: Set<String> = []) -> [Piece] {
        var fills: [Piece] = []
        var end = 0.0
        for cut in cuts.sorted(by: { $0.start < $1.start }) where cut.on {
            guard let fill = fill(cut, in: length, files: files) else { continue }
            if cut.isInsert {
                let at = min(max(cut.start, 0), length)
                fills.append(Piece(.init(start: at, end: at), fill: fill, cut: cut.id))
                continue
            }
            let span = Range(start: max(cut.start, end), end: min(cut.end, length))
            guard span.length >= Self.shortest else { continue }
            fills.append(Piece(span, fill: fill, cut: cut.id))
            end = span.end
        }
        // An added part divides what it is added to.
        let points = fills.filter { $0.span.length == 0 }.map(\.span.start)
        let main = kept(in: length).flatMap { r -> [Piece] in
            let at = [r.start] + Set(points).filter { $0 > r.start && $0 < r.end }.sorted() + [r.end]
            return zip(at, at.dropFirst()).map { Piece(.init(start: $0, end: $1)) }
        }
        return (fills + main).sorted { ($0.span.start, $0.span.end) < ($1.span.start, $1.span.end) }
    }

    /// Where the voice is heard, as times in the cut video.
    package func audible(_ pieces: [Piece], in length: Double) -> [Range] {
        let quiet = Self.merged(quiet, in: length)
        var at = 0.0
        return pieces.flatMap { piece -> [Range] in
            defer { at += piece.length }
            if let fill = piece.fill {
                var from = at
                return fill.parts.flatMap { part -> [Range] in
                    defer { from += part.length }
                    return Self.subtract(fill.isHere ? quiet : [], from: [part]).map { .init(start: from + $0.start - part.start, end: from + $0.end - part.start) }
                }
            }
            return Self.subtract(quiet, from: [piece.span]).map {
                Range(start: at + $0.start - piece.span.start, end: at + $0.end - piece.span.start)
            }
        }
    }

    /// Where the picture is hidden, as times in the cut video. A moved or copied part of this recording takes it along, as it does `quiet`.
    package func blacked(_ pieces: [Piece], in length: Double) -> [Range] {
        let dark = Self.merged(dark ?? [], in: length)
        guard !dark.isEmpty else { return [] }
        var t = Timeline()
        t.quiet = dark
        // Hidden is what a silence there would leave out.
        let end = pieces.reduce(0) { $0 + $1.length }
        return Self.subtract(t.audible(pieces, in: length), from: [.init(start: 0, end: end)]).filter { $0.length > 0.0005 }
    }

    /// Recording time to cut-video time. Inside a cut it is where the cut closes.
    /// On a seam, `atEnd` picks the end of the part before it; both are the same cut-video time.
    package static func output(_ t: Double, _ pieces: [Piece], atEnd: Bool = false) -> Double {
        var before = 0.0
        for p in pieces {
            let r = p.span
            // At an added part, its start.
            if t < r.start || (r.length == 0 && t == r.start) { return before }
            if r.length > 0, t < r.end || (atEnd && t == r.end) { return before + (t - r.start) * (p.fill == nil ? 1 : p.length / r.length) }
            before += p.length
        }
        return before
    }

    /// Like `source`, but in a part that was moved or copied, the time it was recorded.
    package static func recorded(_ t: Double, _ pieces: [Piece]) -> Double {
        var left = max(0, t)
        for p in pieces {
            if left < p.length, let fill = p.fill, fill.isHere { return fill.time(left) }
            if left < p.length { break }
            left -= p.length
        }
        return source(t, pieces)
    }

    /// Cut-video time to recording time.
    package static func source(_ t: Double, _ pieces: [Piece]) -> Double {
        var left = max(0, t)
        for p in pieces {
            if left < p.length { return p.span.start + left * (p.fill == nil ? 1 : p.span.length / p.length) }
            left -= p.length
        }
        return pieces.last?.span.end ?? 0
    }
}
