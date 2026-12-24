import Document
import Foundation

/// How Scrap finds the start of the sentence, in seconds.
package struct ScrapRule: Equatable {
    /// How far back to look for a pause in speech.
    package var window = 30.0
    /// How much to cut when there is none.
    package var fallback = 10.0
    /// The shortest silence that counts.
    package var gap = 0.5

    package init(window: Double = 30.0, fallback: Double = 10.0, gap: Double = 0.5) {
        self.window = window
        self.fallback = fallback
        self.gap = gap
    }
}

/// A mark that can be adjusted: a finished one, or the cut that is still open.
package enum MarkRef: Equatable { case mark(Int), open }

/// The part of a mark being moved.
package enum MarkPart { case start, end, whole }

/// The take in progress: pauses, mutes, marks and script lines. Pure model, no clock of its own.
/// Every `at` / `now` is file-timeline seconds. Use from one thread.
package final class TakeSession {
    /// Recording facts. Best guess while recording, replaced by the engine's measurements at the end.
    package struct Info: Equatable {
        package var startedAt: Date
        var movieFile: String, wavFile: String
        package var width: Int, height: Int
        var fps: Double
        var codec: String
        package var droppedFrames: Int
        var camera: String, mic: String
        var sampleRate: Int

        package init(startedAt: Date, movieFile: String, wavFile: String, width: Int, height: Int, fps: Double, codec: String, droppedFrames: Int, camera: String, mic: String, sampleRate: Int) {
            self.startedAt = startedAt
            self.movieFile = movieFile
            self.wavFile = wavFile
            self.width = width
            self.height = height
            self.fps = fps
            self.codec = codec
            self.droppedFrames = droppedFrames
            self.camera = camera
            self.mic = mic
            self.sampleRate = sampleRate
        }
    }

    static let silenceDB: Float = -45
    /// A gap followed by less sound than this is still "now": the click of the X key is not a sentence.
    static let minSpeech = 0.2

    package var info: Info
    /// Every line the script has had in this take. An edited line is added at the end, so what was said stays as it was.
    package private(set) var script: Take.Script?
    /// The script on screen now, and each line's numbers in `script`, newest last.
    private var shown: [String] = []
    private var numbers: [[Int]] = []
    package private(set) var marks: [Mark] = []
    /// Points the take was split at, sorted.
    package private(set) var splits: [Double] = []
    /// Cuts and keepers taken away: kept, switched off, never thrown away.
    package private(set) var removed: [Mark] = []
    package private(set) var removedSplits: [Double] = []
    /// Recorded in the Studio, and the moments marked there, sorted.
    package var podcast = false
    package private(set) var markers: [Double] = []
    package private(set) var reactions: [Reaction] = []
    /// Shown over the picture and taken away again, and what is there now, by its item.
    private var layers: [Layer] = [], up: [String: Layer] = [:]
    private(set) var lineTimes: [Take.LineTime] = []
    package private(set) var cutIn: Double?

    private var segments: [Take.Segment] = []
    private var segmentStart: Double?
    private var segmentFirstLine: Int?
    private var mutes: [Take.Span] = []
    private var muteStart: Double?
    private var currentLine: Int?
    private var marksWhenCutOpened = 0
    private var levels: [(t: Double, db: Float)] = []

    package init(info: Info, script: Take.Script?, line: Int = 0, muted: Bool = false) {
        self.info = info
        self.script = script
        shown = script?.lines ?? []
        numbers = shown.indices.map { [$0] }
        currentLine = numbers.indices.contains(line) ? line : nil
        segmentStart = 0
        segmentFirstLine = currentLine
        if let currentLine { lineTimes.append(.init(line: currentLine, at: 0)) }
        if muted { muteStart = 0 }
    }

    // MARK: Transport

    package func pause(at t: Double) {
        guard let start = segmentStart else { return }
        if t > start {
            segments.append(.init(start: start, end: t, firstLine: segmentFirstLine, lastLine: currentLine))
        }
        segmentStart = nil
    }

    package func resume(at t: Double) {
        guard segmentStart == nil else { return }
        segmentStart = t
        segmentFirstLine = currentLine
        // Lines stepped through while paused were not said; only the one we resume on is.
        if let currentLine, lineTimes.last?.line != currentLine {
            lineTimes.append(.init(line: currentLine, at: t))
        }
    }

    package func setMuted(_ muted: Bool, at t: Double) {
        if muted {
            if muteStart == nil { muteStart = t }
        } else if let start = muteStart {
            if t > start { mutes.append(.init(start: start, end: t)) }
            muteStart = nil
        }
    }

    // MARK: Script

    /// The prompter moved. Moves while paused only change which line the next segment starts on.
    package func moved(to line: Int, at t: Double) {
        guard numbers.indices.contains(line), let number = numbers[line].last else { return }
        currentLine = number
        if segmentStart != nil { lineTimes.append(.init(line: number, at: t)) }
    }

    /// The script was edited. `line` is where the reader is now.
    package func edited(_ new: Take.Script, line: Int, at t: Double) {
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in new.lines.difference(from: shown) {
            switch change {
            case let .remove(offset, _, _): removed.insert(offset)
            case let .insert(offset, _, _): inserted.insert(offset)
            }
        }
        var all = script?.lines ?? [], next: [[Int]] = [], i = 0, j = 0
        while j < new.lines.count || i < shown.count {
            var was: [[Int]] = []
            while removed.contains(i) { was.append(numbers[i]); i += 1 }
            var k = 0
            while inserted.contains(j) {
                // A reworded line is still the same line to go back to.
                all.append(new.lines[j])
                next.append((k < was.count ? was[k] : []) + [all.count - 1])
                j += 1
                k += 1
            }
            guard i < shown.count, j < new.lines.count else { break }
            next.append(numbers[i])
            i += 1
            j += 1
        }
        shown = new.lines
        numbers = next
        var kept = new
        kept.lines = all
        script = kept
        let now = numbers.indices.contains(line) ? numbers[line].last : nil
        if let now, now != currentLine, segmentStart != nil { lineTimes.append(.init(line: now, at: t)) }
        currentLine = now
    }

    // MARK: Marks

    /// Mic level, fed only while the take is rolling.
    package func addLevel(_ rmsDB: Float, at t: Double) {
        levels.append((t, rmsDB))
    }

    /// What Scrap would cut now. `again` is the cut it makes longer: pressing it again, however long after, goes back another sentence until something new is said.
    /// It always reaches something not cut yet. With nothing left to cut, `start` stays where it is: at `now`, or at the start of `again`.
    package func scrapSpan(at now: Double, rule: ScrapRule, words: [Word] = []) -> (start: Double, end: Double, again: Int?) {
        if let i = marks.indices.last, case let .cut(start, end, .scrap, _) = marks[i], now >= end, !saidMore(since: end, now, words) {
            return (uncut(before: start, rule, words) ?? start, now, i)
        }
        return (uncut(before: now, rule, words) ?? now, now, nil)
    }

    /// False when there is nothing left to cut.
    @discardableResult
    package func scrap(at now: Double, rule: ScrapRule = .init(), words: [Word] = []) -> Bool {
        let span = scrapSpan(at: now, rule: rule, words: words)
        if let i = span.again {
            guard case let .cut(start, _, _, _) = marks[i], span.start < start else { return false }
            marks[i] = .cut(start: span.start, end: span.end, reason: .scrap, lines: nil)
            return true
        }
        return addCut(from: span.start, to: span.end, .scrap)
    }

    /// Something new was said after the last Scrap. Never within a second of it: that is the end of a word, a click or a sigh, not another try.
    /// With words, speech in the last moment counts too: its words may not be written yet. In a room that is never quiet, only words tell.
    private func saidMore(since end: Double, _ now: Double, _ words: [Word]) -> Bool {
        if now - end < 1 { return false }
        if words.isEmpty { return sound(from: end, to: now) >= 0.5 }
        if words.contains(where: { $0.start >= end - 0.05 }) { return true }
        return sound(from: max(end, now - 1.5), to: now) >= 0.5 && levels.reversed().prefix { $0.t > now - 30 }.contains { $0.db < Self.silenceDB }
    }

    /// The start of the last sentence before `t` that is not cut yet, going past every cut on the way. nil when all of it is cut.
    private func uncut(before t: Double, _ rule: ScrapRule, _ words: [Word]) -> Double? {
        let cuts = marks.compactMap { mark -> (start: Double, end: Double)? in
            if case let .cut(start, end, _, _) = mark { return (start, end) } else { return nil }
        }
        var edge = t
        while edge > 0.05 {
            if let on = cuts.first(where: { $0.start < edge && $0.end >= edge }) { edge = on.start; continue }
            let from = sentence(before: edge, rule, words) ?? back(edge, rule, words)
            guard let last = cuts.filter({ $0.end < edge }).max(by: { $0.end < $1.end }), from < last.end else { return from }
            // The sentence runs into a cut: what was said after that cut, if anything was, or on to before it.
            if sound(from: last.end, to: edge) >= 0.5 || words.contains(where: { $0.start >= last.end - 0.05 && $0.end <= edge + 0.05 }) { return last.end }
            edge = last.start
        }
        return nil
    }

    /// Any part of it.
    package func cut(_ span: ClosedRange<Double>) -> Bool { span.upperBound - span.lowerBound >= Self.shortestCut && addCut(from: span.lowerBound, to: span.upperBound, .manual) }

    /// The sentences from `start` to `now`, as Scrap would cut them. They touch each other.
    package func sentences(from start: Double, to now: Double, rule: ScrapRule, words: [Word]) -> [ClosedRange<Double>] {
        var out: [ClosedRange<Double>] = [], end = now
        while end > start, out.count < 60 {
            let from = sentence(before: end, rule, words) ?? 0
            out.append(from...end)
            end = from
        }
        return out.reversed()
    }

    /// Mic levels since `start`.
    package func sound(since start: Double) -> [(t: Double, db: Float)] { Array(levels.drop { $0.t < start }) }

    private func sound(from start: Double, to end: Double) -> Double {
        levels.reversed().prefix { $0.t > start }.reduce(0) { $0 + ($1.t <= end && $1.db >= Self.silenceDB ? 0.05 : 0) }
    }

    /// Pressing In again moves the in point.
    package func markIn(at t: Double) {
        cutIn = t
        marksWhenCutOpened = marks.count
    }

    @discardableResult
    package func markOut(at t: Double) -> Bool {
        guard let start = cutIn else { return false }
        cutIn = nil
        return addCut(from: start, to: t, .manual)
    }

    /// Going back to say `target` again: cuts everything since it was first said.
    @discardableResult
    package func retake(from line: Int, to target: Int, at now: Double) -> Bool {
        guard target < line, numbers.indices.contains(target), numbers.indices.contains(line),
              let first = lineTimes.first(where: { numbers[target].contains($0.line) }) else { return false }
        return addCut(from: first.at, to: now, .retake, lines: [first.line, numbers[line].last ?? line])
    }

    /// A moment to come back to. False right beside another one.
    package func marker(at t: Double) -> Bool {
        guard t.isFinite, t >= 0, !markers.contains(where: { abs($0 - t) < 0.3 }) else { return false }
        markers.append(t)
        markers.sort()
        return true
    }

    /// Not a step to undo: guests send them too. It is taken away in the editor.
    package func react(_ emoji: String, from: String?, at t: Double) {
        guard t.isFinite, t >= 0, Reaction.all.contains(emoji), reactions.count < 500 else { return }
        reactions.append(.init(at: t, emoji: emoji, from: from))
    }

    /// Something came on over the picture.
    package func show(_ item: String, _ layer: Layer, at t: Double) {
        guard t.isFinite, t >= 0 else { return }
        hide(item, at: t)
        var l = layer
        l.start = t
        up[item] = l
    }

    package func hide(_ item: String, at t: Double) {
        guard var l = up.removeValue(forKey: item) else { return }
        l.end = t
        layers.append(l)
    }

    package func keeper(at t: Double) { marks.append(.keeper(at: t)) }

    /// Everything undo can change.
    package struct Marks: Equatable {
        var marks: [Mark], cutIn: Double?, count: Int
        var splits: [Double] = [], removed: [Mark] = [], removedSplits: [Double] = [], markers: [Double] = []
    }

    package var saved: Marks {
        get { .init(marks: marks, cutIn: cutIn, count: marksWhenCutOpened, splits: splits, removed: removed, removedSplits: removedSplits, markers: markers) }
        set {
            marks = newValue.marks; cutIn = newValue.cutIn; marksWhenCutOpened = newValue.count
            splits = newValue.splits; removed = newValue.removed; removedSplits = newValue.removedSplits; markers = newValue.markers
        }
    }

    /// Splits the take at `t`. False at 0 or before, or within 0.1 s of another split. A split at the end of the take is dropped when it is saved.
    @discardableResult
    package func split(at t: Double) -> Bool {
        guard t.isFinite, t > 0, !splits.contains(where: { abs($0 - t) < 0.1 }) else { return false }
        splits.append(t)
        splits.sort()
        return true
    }

    /// Takes away the split within 0.15 s of `t`. It moves to `removedSplits`.
    @discardableResult
    package func removeSplit(near t: Double) -> Bool {
        guard let i = splits.indices.min(by: { abs(splits[$0] - t) < abs(splits[$1] - t) }), abs(splits[i] - t) <= 0.15 else { return false }
        removedSplits.append(splits.remove(at: i))
        return true
    }

    /// Takes a cut or keeper away. It moves to `removed`, switched off, not thrown away. An open In is only cancelled.
    @discardableResult
    package func remove(_ ref: MarkRef) -> Bool {
        switch ref {
        case .open:
            guard cutIn != nil else { return false }
            cutIn = nil
            return true
        case let .mark(i):
            guard marks.indices.contains(i) else { return false }
            removed.append(marks.remove(at: i))
            if marksWhenCutOpened > i { marksWhenCutOpened -= 1 }
            return true
        }
    }

    /// Removes the latest mark, or cancels an open In if that came last.
    @discardableResult
    func undo() -> Bool {
        if cutIn != nil, marks.count <= marksWhenCutOpened {
            cutIn = nil
            return true
        }
        return marks.popLast() != nil
    }

    // MARK: Adjusting marks

    static let shortestCut = 0.1

    /// nil when there is no such mark. A star starts and ends at the same time.
    package func span(of ref: MarkRef, now: Double) -> ClosedRange<Double>? {
        switch ref {
        case .open:
            return cutIn.map { $0...max($0, now) }
        case let .mark(i):
            guard marks.indices.contains(i) else { return nil }
            switch marks[i] {
            case let .cut(start, end, _, _): return start...max(start, end)
            case let .keeper(at): return at...at
            }
        }
    }

    /// Moves part of a mark to `time`. For `.whole` that is where it starts; its length stays the same.
    package func move(_ ref: MarkRef, _ part: MarkPart, to time: Double, now: Double) {
        guard let span = span(of: ref, now: now) else { return }
        switch ref {
        case .open:
            if part != .end { cutIn = min(max(time, 0), now) }
        case let .mark(i):
            switch marks[i] {
            case .keeper:
                marks[i] = .keeper(at: min(max(time, 0), now))
            case let .cut(_, _, reason, lines):
                var start = span.lowerBound, end = span.upperBound
                switch part {
                case .start: start = max(0, min(time, end - Self.shortestCut))
                case .end: end = max(start + Self.shortestCut, min(time, now))
                case .whole:
                    let length = end - start
                    start = max(0, min(time, now - length))
                    end = start + length
                }
                marks[i] = .cut(start: start, end: end, reason: reason, lines: lines)
            }
        }
    }

    /// What is under the pointer. The selected mark wins, then the newest.
    package func hit(at time: Double, tolerance: Double, selected: MarkRef?, now: Double) -> (ref: MarkRef, part: MarkPart)? {
        var refs: [MarkRef] = marks.indices.reversed().map { .mark($0) }
        refs.insert(.open, at: 0)
        if let selected { refs.insert(selected, at: 0) }
        for ref in refs {
            guard let span = span(of: ref, now: now),
                  time >= span.lowerBound - tolerance, time <= span.upperBound + tolerance else { continue }
            if span.upperBound - span.lowerBound < tolerance * 3 { return (ref, .whole) }
            if abs(time - span.lowerBound) <= tolerance { return (ref, .start) }
            if abs(time - span.upperBound) <= tolerance { return (ref, .end) }
            return (ref, .whole)
        }
        return nil
    }

    private func addCut(from start: Double, to end: Double, _ reason: Mark.Reason, lines: [Int]? = nil) -> Bool {
        guard end > start else { return false }
        marks.append(.cut(start: start, end: end, reason: reason, lines: lines))
        return true
    }

    /// The start of the last sentence: after a pause in the sound, or after the end of one in the words. Whichever is later.
    private func sentence(before now: Double, _ rule: ScrapRule, _ words: [Word]) -> Double? {
        let said = words.prefix { $0.middle < now }.suffix(200)
        var full: Double?
        for (word, next) in zip(said, said.dropFirst()) where next.start >= now - rule.window {
            if let last = word.text.last, ".?!".contains(last) { full = next.start }
        }
        // A word's time can run a little past the pause that follows it, so it must leave something to cut.
        let found = [pause(before: now, rule), full].compactMap { $0 }.filter { $0 < now - 0.05 }
        return found.max()
    }

    /// With no sentence to find, a fixed time. Never half a word.
    private func back(_ now: Double, _ rule: ScrapRule, _ words: [Word]) -> Double {
        let start = max(0, now - rule.fallback)
        return words.first { $0.start < start && $0.end > start }?.start ?? start
    }

    /// End of the last finished silence, walking back from now.
    private func pause(before now: Double, _ rule: ScrapRule) -> Double? {
        var i = levels.count - 1
        while i >= 0, levels[i].t >= now { i -= 1 }
        var next = now  // time of the sample after i
        var sound = 0.0  // seconds of sound since i
        while i >= 0, levels[i].t >= now - rule.window {
            if levels[i].db >= Self.silenceDB {
                sound += max(0, next - levels[i].t)
                next = levels[i].t
                i -= 1
                continue
            }
            var j = i
            while j > 0, levels[j - 1].db < Self.silenceDB { j -= 1 }
            if next - levels[j].t >= rule.gap - 1e-6, sound >= Self.minSpeech - 1e-6 { return levels[i].t }
            next = levels[j].t
            i = j - 1
        }
        return nil
    }

    // MARK: Record

    /// The take as it stands at `now`, with everything still open closed there. Does not change the session.
    package func take(at now: Double) -> Take {
        func r(_ t: Double) -> Double {  // whole milliseconds inside the file
            t.isFinite ? (min(max(t, 0), now) * 1000).rounded() / 1000 : 0
        }
        var segs = segments
        if let start = segmentStart {
            segs.append(.init(start: start, end: now, firstLine: segmentFirstLine, lastLine: currentLine))
        }
        var quiet = mutes
        if let start = muteStart { quiet.append(.init(start: start, end: now)) }
        var all = marks
        if let start = cutIn { all.append(.cut(start: start, end: now, reason: .manual, lines: nil)) }

        var take = Take(
            id: nil, startedAt: info.startedAt, duration: r(now),
            video: .init(
                file: info.movieFile, width: info.width, height: info.height,
                fps: info.fps.isFinite ? (info.fps * 1000).rounded() / 1000 : 0,
                codec: info.codec, droppedFrames: info.droppedFrames),
            audio: .init(file: info.wavFile, device: info.mic, sampleRate: info.sampleRate),
            camera: info.camera, script: script,
            segments: segs.map { .init(start: r($0.start), end: r($0.end), firstLine: $0.firstLine, lastLine: $0.lastLine) }
                .filter { $0.end > $0.start },
            mutes: quiet.map { .init(start: r($0.start), end: r($0.end)) }.filter { $0.end > $0.start },
            marks: all.compactMap { mark in
                switch mark {
                case let .cut(start, end, reason, lines):
                    return r(end) > r(start) ? .cut(start: r(start), end: r(end), reason: reason, lines: lines) : nil
                case let .keeper(at): return .keeper(at: r(at))
                }
            },
            lineTimes: lineTimes.map { .init(line: $0.line, at: r($0.at)) },
            splits: splits.map(r).filter { $0 > 0 && $0 < r(now) },
            removed: removed.compactMap { mark in
                switch mark {
                case let .cut(start, end, reason, lines):
                    return r(end) > r(start) ? .cut(start: r(start), end: r(end), reason: reason, lines: lines) : nil
                case let .keeper(at): return .keeper(at: r(at))
                }
            },
            removedSplits: removedSplits.map(r))
        take.podcast = podcast
        take.markers = markers.map(r)
        take.shown = (layers + up.values.map { var l = $0; l.end = now; return l }).map { var l = $0; (l.start, l.end) = (r(l.start), r(l.end)); return l }
            .filter { $0.length >= Layer.shortest }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        take.reactions = reactions.map { .init(at: r($0.at), emoji: $0.emoji, from: $0.from) }
        return take
    }
}

/// Writes one take's JSON, atomically, over and over. Never replaces a file it did not create.
package final class TakeFileWriter {
    private let wanted: URL
    private var owned: URL?
    private let queue = DispatchQueue(label: "recorder.take-json")

    private let movie: URL?

    init(url: URL) {
        wanted = url
        movie = nil
    }

    /// `goingOn`: the file there is this take's own, from a recording that was cut short.
    package init(_ files: TakeFiles, goingOn: Bool = false) {
        movie = Package.of(files.movie) == nil ? nil : files.movie
        // In a project the take's document is what counts. This copy is for other programs.
        wanted = Package.of(files.movie)?.appendingPathComponent("cache/\(files.baseName).take.json") ?? files.takeJSON
        if goingOn { owned = wanted }
    }

    /// Autosave; a failure here is retried by the next one.
    package func saveSoon(_ take: Take) {
        queue.async {
            if let movie = self.movie {
                try? TakeStore.update(movie) { $0.recording = take }
            } else {
                _ = try? self.write(take)
            }
        }
    }

    /// Waits for the write. Returns where it went.
    package func save(_ take: Take) throws -> URL {
        try queue.sync {
            if let movie { try TakeStore.update(movie) { $0.recording = take } }
            return try write(take)
        }
    }

    private func write(_ take: Take) throws -> URL {
        let data = try take.jsonData()
        if let owned {
            try data.write(to: owned, options: .atomic)
            return owned
        }
        let temp = wanted.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        try data.write(to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }
        let name = wanted.lastPathComponent.replacingOccurrences(of: ".take.json", with: "")
        for n in 1...100 {
            let url = n == 1 ? wanted
                : wanted.deletingLastPathComponent().appendingPathComponent("\(name)-\(n).take.json")
            // moveItem refuses an existing name, so this cannot overwrite.
            if FileManager.default.fileExists(atPath: url.path) { continue }
            do { try FileManager.default.moveItem(at: temp, to: url) } catch CocoaError.fileWriteFileExists { continue }
            owned = url
            return url
        }
        throw CocoaError(.fileWriteFileExists)
    }
}
