import AVFoundation
import Document

/// The layers of one edited video, put on tracks of their own beside the camera's.
struct LaidLayers {
    /// In the order they are drawn.
    var draws: [LayerDraw] = []
    var sounds: [AVMutableAudioMixInputParameters] = []

    /// `whole` divided wherever a layer starts or stops, so a layer's file is only read while it shows. A part passed through as it is stays whole.
    func split(_ whole: SceneInstruction, make: (CMTimeRange, [LayerDraw]) -> SceneInstruction) -> [SceneInstruction] {
        guard whole.passthroughTrackID == kCMPersistentTrackID_Invalid else { return [whole] }
        let r = whole.timeRange
        let points = ([r.start, r.end] + draws.flatMap { [EditMedia.time($0.start), EditMedia.time($0.end)] }.filter { $0 > r.start && $0 < r.end }).sorted()
        return zip(points, points.dropFirst()).filter { $0 < $1 }.map { a, b in
            make(CMTimeRange(start: a, end: b), draws.filter { EditMedia.time($0.start) < b && EditMedia.time($0.end) > a })
        }
    }
}

extension EditMedia {
    func layLayers(_ t: Timeline, pieces: [Timeline.Piece], in out: AVMutableComposition, size: CGSize) throws -> LaidLayers {
        var laid = LaidLayers()
        let runs = t.layerRuns(pieces)
        guard !runs.isEmpty else { return laid }
        // Layers that don't overlap share a track: every track that plays at once is one more file being read.
        var lanes: [(track: AVMutableCompositionTrack, end: CMTime)] = [], heard: [(track: AVMutableCompositionTrack, end: CMTime, input: AVMutableAudioMixInputParameters)] = []
        func at(_ r: LayerRun) -> CMTimeRange { CMTimeRange(start: Self.time(r.start), end: Self.time(r.end)) }

        func hear(_ r: LayerRun, _ track: AVAssetTrack, _ has: CMTimeRange) throws {
            let volume = Float(r.layer.volume), place = at(r)
            let part = CMTimeRange(start: has.start + Self.time(r.layer.from + r.played), duration: place.duration).intersection(has)
            guard volume > 0, part.isValid, part.duration.seconds > 0.02 else { return }
            var i = heard.firstIndex { $0.end <= place.start } ?? heard.count
            if i == heard.count {
                guard let new = out.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return }
                let input = AVMutableAudioMixInputParameters(track: new)
                input.setVolume(0, at: .zero)
                heard.append((new, .zero, input))
                i = heard.count - 1
            }
            try heard[i].track.insertTimeRange(part, of: track, at: place.start)
            let end = place.start + part.duration, fade = Self.time(0.005)
            heard[i].end = end
            heard[i].input.setVolume(volume, at: place.start)
            // It only fades out, so the first hit of a sound is whole.
            heard[i].input.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: end - fade, duration: fade))
        }

        var spoken: [String: SpokenCaption] = [:]
        let clock = Timeline.clock(pieces)
        for r in runs {
            let l = r.layer
            func add(_ source: LayerDraw.Source) { laid.draws.append(.init(layer: l, source: source, start: r.start, end: r.end, played: r.played)) }
            // Hidden: nothing of it is drawn, here or in an export. A clip's sound goes on as its volume says.
            if l.isHidden {
                if case let .video(_, _, _, sound?, soundRange)? = layerMedia(l)?.content { try hear(r, sound, soundRange) }
                continue
            }
            if l.kind == .zoom { add(.zoom); continue }
            if l.kind == .transition {
                let total = runs.filter { $0.layer.id == l.id }.map { $0.played + $0.length }.max() ?? r.length
                laid.draws.append(.init(layer: l, source: .transition, start: r.start, end: r.end, played: r.played, total: total))
                continue
            }
            if LayerMedia.key(l) == nil {
                if l.showsWords != nil {
                    // The same caption in all its parts, with each word when it is said.
                    let one = spoken[l.id] ?? SpokenCaption(l, size: size, times: SpokenCaption.said(l, in: said).map { clock(l, $0) })
                    spoken[l.id] = one
                    if let one { add(.spoken(one)) }
                    continue
                }
                if let words = LayerDraw.words(l, size: size) { add(.words(words)) }
                continue
            }
            switch layerMedia(l)?.content {
            case let .still(image): add(.still(image))
            case let .sound(track, range): try hear(r, track, range)
            case let .video(track, range, transform, sound, soundRange):
                let place = at(r)
                var i = lanes.firstIndex { $0.end <= place.start } ?? lanes.count
                if i == lanes.count {
                    guard let new = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                    lanes.append((new, .zero))
                    i = lanes.count - 1
                }
                let frame = CMTime(seconds: 1 / Double(max(track.nominalFrameRate, 10)), preferredTimescale: 48000)
                let loops = layerMedia(l)?.loops == true
                var into = l.from + r.played
                if loops { into = into.truncatingRemainder(dividingBy: range.duration.seconds) }
                let from = min(range.start + Self.time(into), range.end - frame)
                let part = CMTimeRange(start: from, duration: min(place.duration, range.end - from))
                try lanes[i].track.insertTimeRange(part, of: track, at: place.start)
                var has = place.start + part.duration
                while loops, has < place.end {
                    let more = CMTimeRange(start: range.start, duration: min(range.duration, place.end - has))
                    try lanes[i].track.insertTimeRange(more, of: track, at: has)
                    has = has + more.duration
                }
                // Longer than its clip: the last frame stays.
                if !loops, part.duration < place.duration {
                    let rest = place.duration - part.duration, last = place.start + part.duration
                    try lanes[i].track.insertTimeRange(CMTimeRange(start: range.end - frame, duration: frame), of: track, at: last)
                    lanes[i].track.scaleTimeRange(CMTimeRange(start: last, duration: frame), toDuration: rest)
                }
                lanes[i].end = place.end
                add(.track(lanes[i].track.trackID, transform))
                if let sound { try hear(r, sound, soundRange) }
            case nil: continue  // still being opened
            case .missing:
                if l.kind != .sound, let image = LayerDraw.missing(l, size: size) { add(.missing(image)) }
            }
        }
        laid.sounds = heard.map(\.input)
        // Under to over: zooms, then B-roll, pictures, graphics and captions by their place in the stack (`Layer.depth`), then a transition. The preview and the export both draw in this order.
        laid.draws = laid.draws.enumerated().sorted { ($0.element.layer.depth, $0.offset) < ($1.element.layer.depth, $1.offset) }.map(\.element)
        return laid
    }
}
