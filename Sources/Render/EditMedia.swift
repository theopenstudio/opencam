import AVFoundation
import Document

/// The files behind an edit, opened once.
package struct EditMedia {
    package let movie: URL
    /// The separate mic file when there is one, otherwise the movie.
    package let voiceURL: URL
    package let ownLength: Double
    /// What was recorded after it. nil media: the file is missing, and its time stays empty.
    package var more: [(length: Double, media: EditMedia?)] = []
    package var length: Double { more.reduce(ownLength) { $0 + $1.length } }
    fileprivate let video: AVAssetTrack?
    fileprivate let voice: AVAssetTrack?
    fileprivate let videoRange: CMTimeRange
    fileprivate let voiceRange: CMTimeRange
    package let transform: CGAffineTransform
    package let size: CGSize
    package let fps: Float
    package let scenes: SceneFile?
    package struct Screen {
        package let url: URL
        let track: AVAssetTrack
        package let range: CMTimeRange
        package let size: CGSize
    }
    /// nil: that file can't be opened.
    package let screens: [Screen?]
    /// The files of the monitors recorded beside the first screen: `monitors[0]` is `screen:1`.
    package let monitors: [[Screen?]]
    package var hasScreen: Bool { !screenSources.isEmpty }
    /// The screens recorded at the same time that have a picture: `screen:0`, then the other monitors.
    package var screenSources: [CardSource] { (0...monitors.count).filter { n in files(of: n).contains { $0 != nil } }.map { .screen($0) } }
    /// The files of a screen, by number.
    package func files(of screen: Int) -> [Screen?] { screen == 0 ? screens : monitors.indices.contains(screen - 1) ? monitors[screen - 1] : [] }
    /// The file of a screen that plays in `scene`. nil: there's none, or it can't be opened.
    package func file(of screen: Int, in scene: SceneLayout) -> Screen? {
        let all = files(of: screen), n = scene.file(of: screen)
        return all.indices.contains(n) ? all[n] : nil
    }
    // Tracks do not keep their assets alive.
    private let assets: [AVAsset]
    /// The takes recorded over parts of this one, by movie file name.
    package var fills: [String: EditMedia] = [:]
    /// The files with guests' voices and pictures, by file name. Apart from `fills`, so nothing that changes your voice touches theirs.
    package var guests: [String: EditMedia] = [:]
    /// The main recording's transcript, so captions come when their words are said. Empty: they come by the length of the words.
    package var said: [Word] = []
    /// The room made ready for this take. Drawn only while the timeline names it.
    package var room: RoomLook?
    /// Footage that was put in, not a recording: drawn as it is, with no room, color or mirroring, and nobody's voice is looked for in it.
    package var isFootage = false
    /// A light copy of the real file. Never exported.
    package var isSmall = false
    /// Its own mic file.
    package var wav: URL? { isFootage ? nil : Self.wav(of: movie) }
    /// What is covered in each screen file, by its name. Read from the take's edit by `open`, and set by `cover`.
    package var keys: [String: [FoundKey]] = [:]
    /// The files of the layers, by `LayerMedia.key`. See `openLayers`.
    package var layers: [String: LayerMedia] = [:]

    /// The room to draw for `t`, if it names the one made ready.
    package func room(_ t: Timeline) -> RoomLook? { room.flatMap { t.room?.id == $0.id ? $0 : nil } }

    package func pieces(_ t: Timeline) -> [Timeline.Piece] { t.pieces(in: length, files: Set(fills.keys)) }

    /// A part can only be recorded over at the same picture size.
    package func matches(_ other: EditMedia) -> Bool { hasPicture == other.hasPicture && size == other.size && transform == other.transform }

    /// Finds a take by file name: beside this one, or in another project if it was moved.
    package static func find(_ file: String, near movie: URL) -> URL? {
        let fm = FileManager.default, folder = movie.deletingLastPathComponent()
        let root = (Package.of(movie) ?? folder).deletingLastPathComponent()
        let others = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return ([folder] + others.flatMap { [$0, $0.appendingPathComponent("media")] }).map { $0.appendingPathComponent(file) }.first { fm.fileExists(atPath: $0.path) }
    }

    package static func wav(of movie: URL) -> URL? {
        let url = movie.deletingPathExtension().appendingPathExtension("WAV")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// When each frame of the camera file shows, in its own time, in order. Reads no pictures, and takes as long as the file has frames.
    package func frameTimes() async -> [Double] {
        guard let video else { return [] }
        return await Task.detached(priority: .utility) {
            guard let cursor = video.makeSampleCursor(presentationTimeStamp: .zero) ?? video.makeSampleCursor(presentationTimeStamp: video.timeRange.start) else { return [] }
            var out: [Double] = [cursor.presentationTimeStamp.seconds]
            while !Task.isCancelled, cursor.stepInPresentationOrder(byCount: 1) == 1 { out.append(cursor.presentationTimeStamp.seconds) }
            return out
        }.value
    }

    package var hasPicture: Bool { video != nil }
    package var hasVoice: Bool { voice != nil }

    /// The voice of each recording in it that has one: its own, then its fills' by file name, then the parts recorded after it.
    package var voiceFiles: [URL] {
        ([self] + fills.keys.sorted().compactMap { fills[$0] } + more.compactMap(\.media)).filter(\.hasVoice).map(\.voiceURL)
    }

    package static func open(movie: URL, wav: URL?, voice replacement: URL? = nil) async throws -> EditMedia {
        let asset = AVURLAsset(url: movie, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let video = try await asset.loadTracks(withMediaType: .video).first
        var sound: (URL, AVAsset, AVAssetTrack)?
        for url in [replacement, wav].compactMap({ $0 }) where sound == nil {
            let a = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            if let track = try? await a.loadTracks(withMediaType: .audio).first { sound = (url, a, track) }
        }
        if sound == nil, let track = try await asset.loadTracks(withMediaType: .audio).first { sound = (movie, asset, track) }
        let videoRange = try await video?.load(.timeRange) ?? .zero
        let voiceRange = try await sound?.2.load(.timeRange) ?? .zero
        let length = max(videoRange.end.seconds, video == nil ? voiceRange.end.seconds : 0)
        guard length > 0 else { throw CocoaError(.fileReadCorruptFile) }
        var screenAssets: [AVAsset] = []
        func opened(_ url: URL) async -> Screen? {
            let a = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            if let track = try? await a.loadTracks(withMediaType: .video).first, let range = try? await track.load(.timeRange), let size = try? await track.load(.naturalSize) {
                screenAssets.append(a)
                return Screen(url: url, track: track, range: range, size: size)
            }
            return nil
        }
        var screens: [Screen?] = [], monitors: [[Screen?]] = []
        for url in SceneFile.screenURLs(for: movie) { screens.append(await opened(url)) }
        for urls in SceneFile.monitorURLs(for: movie) {
            var one: [Screen?] = []
            for url in urls { one.append(await opened(url)) }
            monitors.append(one)
        }
        var out = EditMedia(
            movie: movie, voiceURL: sound?.0 ?? movie, ownLength: length, video: video, voice: sound?.2,
            videoRange: videoRange, voiceRange: voiceRange, transform: try await video?.load(.preferredTransform) ?? .identity,
            size: try await video?.load(.naturalSize) ?? .zero,
            fps: try await video?.load(.nominalFrameRate) ?? 30, scenes: SceneFile.load(for: movie), screens: screens, monitors: monitors,
            assets: [asset] + screenAssets + (sound.map { [$0.1] } ?? []))
        // Every picture of it is covered from the start, so no place that opens a take can forget.
        out.cover((try? Edit.load(for: movie))?.keys)
        return out
    }

    /// Which file plays during `r`, in order. Times are in each file.
    package func files(in r: Timeline.Range) -> [(media: EditMedia?, range: Timeline.Range)] {
        var out: [(EditMedia?, Timeline.Range)] = []
        var start = 0.0
        for (length, media) in [(ownLength, Optional(self))] + more.map({ ($0.length, $0.media) }) {
            let from = max(r.start, start), to = min(r.end, start + length)
            if to > from { out.append((media, .init(start: from - start, end: to - start))) }
            start += length
        }
        return out
    }

    /// The voice of everything, for the timeline.
    package func allPeaks() throws -> [Float] {
        guard !more.isEmpty else { return hasVoice ? try Self.peaks(of: voiceURL) : [] }
        var out: [Float] = [], end = 0.0
        for (length, media) in [(ownLength, Optional(self))] + more.map({ ($0.length, $0.media) }) {
            if let media, media.hasVoice { out += try Self.peaks(of: media.voiceURL) }
            end += length
            let count = Int(end * Self.peakRate)
            out = Array(out.prefix(count)) + [Float](repeating: 0, count: max(0, count - out.count))
        }
        return out
    }

    package struct Built {
        package let asset: AVMutableComposition
        package let mix: AVAudioMix?
        /// nil: the camera as it is.
        package var video: AVVideoComposition?
        /// Where each stretch of the voice comes from: `wav` counts in `wavs`, the recordings with a mic file of their own.
        package var voiceMap: [LiveVoice.Segment] = []
        package var wavs: [URL] = []
    }

    /// The finished picture, in pixels.
    /// The edited picture's size. `room: false`: the camera's frame as without a room, which is what the raw package describes, since it carries the recordings, not the room's picture.
    package func frameSize(_ t: Timeline, room withRoom: Bool = true) -> CGSize {
        if withRoom, let look = room(t) { return look.size }
        return frame(t).size(camera: uprightSize(t))
    }

    /// The camera's picture turned upright, as recorded, before any shape fix.
    package func uprightSize(_ t: Timeline) -> CGSize {
        let base = base(t), turned = base.size.applying(base.transform)
        return CGSize(width: abs(turned.width), height: abs(turned.height))
    }

    /// How big the pictures of camera 2, the guests and the monitors beside the first screen are from `start` to `end` of the recording `file`, shown or not. A mask can be on one that is hidden now.
    package func cardSizes(_ t: Timeline, file: String, from start: Double, to end: Double) -> [CardSource: CGSize] {
        func one(_ all: [Timeline.Picture]?, _ media: [String: EditMedia], _ t: Timeline) -> CGSize? {
            (all ?? []).first { ($0.end ?? .infinity) > start && ($0.start ?? 0) < end }.flatMap { media[$0.file] }.map { $0.uprightSize(t) }
        }
        var out: [CardSource: CGSize] = [:]
        out[.camera2] = one(t.angles?[file], fills, t)
        for g in t.guests ?? [] { out[.guest(g.id)] = one(g.pictures?[file], guests, Timeline()) }
        if let m = recording(named: file), !m.monitors.isEmpty {
            let plan = m.layouts(t), scene = plan.scene(at: start)
            for n in 1...m.monitors.count {
                guard let screen = m.file(of: n, in: scene), screen.range.start.seconds < end else { continue }
                let stops = screen.range.end.seconds
                guard stops + (stops > m.ownLength - Self.held ? Self.held : 0) > start else { continue }
                out[.screen(n)] = plan.filmed(n)?.size(of: screen.size) ?? screen.size
            }
        }
        return out
    }

    /// This one, one recorded over a part of it, or one recorded after it.
    private func recording(named file: String) -> EditMedia? {
        movie.lastPathComponent == file ? self : fills[file] ?? more.compactMap(\.media).first { $0.movie.lastPathComponent == file }
    }

    /// `r` cut where a monitor's picture ends or is another file, so its size is right in every part. Only `r` without monitors.
    private func monitorParts(_ plan: SceneFile, in r: Timeline.Range) -> [Timeline.Range] {
        var marks: Set<Double> = [r.start, r.end]
        for (i, files) in monitors.enumerated() {
            marks.formUnion(plan.sources(in: r, of: i + 1).map(\.range.start))
            marks.formUnion(files.compactMap { $0 }.flatMap { [$0.range.start.seconds, $0.range.end.seconds] }.filter { $0 > r.start && $0 < r.end - Self.held })
        }
        let all = marks.sorted()
        return zip(all, all.dropFirst()).map { .init(start: $0, end: $1) }
    }

    /// The files of the monitors stop a moment apart. A gap at the end this short holds the last picture.
    package static let held = 0.5

    /// What a screen's file has of `run` (in its own time), on `track` from `at`. nil: it has nothing of it. `hold`: one of several monitors.
    private static func put(_ screen: Screen, _ run: Timeline.Range, on track: () -> AVMutableCompositionTrack?, at: CMTime, hold: Bool) throws -> (at: CMTime, part: CMTimeRange, filled: CMTimeRange)? {
        let wanted = CMTimeRange(start: time(run.start), end: time(run.end)), part = wanted.intersection(screen.range)
        guard part.isValid, !part.isEmpty, let track = track() else { return nil }
        let start = at + (part.start - wanted.start)
        try track.insertTimeRange(part, of: screen.track, at: start)
        var filled = CMTimeRange(start: start, duration: part.duration)
        let gap = wanted.end - part.end, moment = CMTimeMinimum(time(0.001), part.duration)
        if hold, gap > .zero, gap.seconds < held {
            try track.insertTimeRange(CMTimeRange(start: part.end - moment, duration: moment), of: screen.track, at: filled.end)
            track.scaleTimeRange(CMTimeRange(start: filled.end, duration: moment), toDuration: gap)
            filled.duration = filled.duration + gap
        }
        return (start, part, filled)
    }

    /// Where a monitor shows during `r`, with a moment on both sides, so no frame at a change is without its picture.
    private func shownRanges(_ screen: Int, _ plan: SceneFile, in r: Timeline.Range) -> [Timeline.Range] {
        var out: [Timeline.Range] = []
        for one in plan.ranges(with: .screen(screen), in: r) {
            let a = max(r.start, one.start - 0.02), b = min(r.end, one.end + 0.02)
            if let last = out.last, a <= last.end { out[out.count - 1].end = max(last.end, b) } else { out.append(.init(start: a, end: b)) }
        }
        return out
    }

    /// Its layouts, as recorded or as changed since.
    package func layouts(_ t: Timeline) -> SceneFile {
        var file = scenes ?? SceneFile()
        if let new = t.scenes?[movie.lastPathComponent] { file.changes = new }
        if let new = t.filmed?[movie.lastPathComponent] { file.filmed = new }
        file.frame = frame(t)
        return file
    }

    /// Every layout a mask was drawn over, in the take's time. The layouts as they are, for a recording where nothing changed since.
    package func layouts(_ t: Timeline, before mask: Blur) -> [SceneFile.Change] {
        var out: [SceneFile.Change] = [], start = 0.0
        for part in files(in: .init(start: 0, end: length)) {
            let all = part.media.map { m in mask.follows?.layouts[m.movie.lastPathComponent] ?? m.layouts(t).changes } ?? []
            for (i, c) in all.enumerated() where i == 0 || c.at < part.range.length {
                let at = start + (i == 0 ? 0 : c.at)
                if out.last?.scene != c.scene { out.append(.init(at: at, scene: c.scene)) }
            }
            start += part.range.length
        }
        return out
    }

    package func frame(_ t: Timeline) -> FrameShape { t.frame ?? scenes?.frame ?? .native }

    /// A stretch that one camera filmed.
    package struct Shot {
        /// In the recording's time. In the camera file, `shift` later.
        package let range: Timeline.Range
        package let media: EditMedia, shift: Double
        package let sound: Bool
    }

    /// Whose picture shows during `r` of `from`, which is this or one of its parts. Where camera 2 has a card of its own, this is the first camera.
    package func shots(_ t: Timeline, of from: EditMedia, in r: Timeline.Range) -> [Shot] {
        let file = from.movie.lastPathComponent
        func main(_ pictures: [Timeline.Picture], _ r: Timeline.Range) -> [Shot] { shots(pictures, in: r, else: Shot(range: r, media: from, shift: 0, sound: false)) }
        guard t.angleRanges?[file]?.isEmpty == false else { return main(t.playing(file), r) }
        var out: [Shot] = [], at = r.start
        for both in from.layouts(t).ranges(with: .camera2, in: r) {
            if both.start > at { out += main(t.playing(file), .init(start: at, end: both.start)) }
            out += main(t.pictures?[file] ?? [], both)
            at = both.end
        }
        return r.end > at ? out + main(t.playing(file), .init(start: at, end: r.end)) : out
    }

    /// Camera 2's picture where its card shows, during `r` of `from`.
    package func secondShots(_ t: Timeline, of from: EditMedia, in r: Timeline.Range) -> [Shot] {
        guard let two = t.angles?[from.movie.lastPathComponent], !two.isEmpty else { return [] }
        return from.layouts(t).ranges(with: .camera2, in: r).flatMap { shots(two, in: $0, else: nil) }
    }

    /// A guest's own picture where their card shows, during `r` of `from`.
    package func guestShots(_ g: Guest, _ t: Timeline, of from: EditMedia, in r: Timeline.Range) -> [Shot] {
        guard let all = g.pictures?[from.movie.lastPathComponent], !all.isEmpty else { return [] }
        return from.layouts(t).ranges(with: .guest(g.id), in: r).flatMap { shots(all, in: $0, else: nil, from: guests) }
    }

    /// The files a guest's voice comes from during `r` of `from`.
    package func guestVoice(_ g: Guest, of from: EditMedia, in r: Timeline.Range) -> [Shot] {
        shots(g.voices[from.movie.lastPathComponent] ?? [], in: r, else: nil, from: guests, voice: true)
    }

    /// Where a guest is heard, as times in the cut video.
    package func audible(_ g: Guest, _ t: Timeline, _ pieces: [Timeline.Piece]) -> [Timeline.Range] {
        guard g.muted != true else { return [] }
        var t = t
        t.quiet = g.quiet ?? []
        return t.audible(pieces, in: length)
    }

    /// The last of `pictures` that covers each moment of `r`, and `other` where none does.
    private func shots(_ pictures: [Timeline.Picture], in r: Timeline.Range, else other: Shot?, from files: [String: EditMedia]? = nil, voice: Bool = false) -> [Shot] {
        let files = files ?? fills
        let all = pictures.reversed().compactMap { p -> Shot? in
            guard let m = files[p.file], voice ? m.hasVoice : m.hasPicture else { return nil }
            let has = voice ? m.voiceRange : m.videoRange
            let a = max(r.start, p.start ?? 0, has.start.seconds - p.offset), b = min(r.end, p.end ?? .infinity, has.end.seconds - p.offset)
            return b - a > 0.001 ? Shot(range: .init(start: a, end: b), media: m, shift: p.offset, sound: p.sound && m.hasVoice) : nil
        }
        guard !all.isEmpty else { return other.map { [$0] } ?? [] }
        let points = ([r.start, r.end] + all.flatMap { [$0.range.start, $0.range.end] }).sorted()
        var out: [Shot] = []
        for (a, b) in zip(points, points.dropFirst()) where b > a {
            guard let one = all.first(where: { $0.range.start <= a && $0.range.end >= b }) ?? other else { continue }
            if let last = out.last, last.range.end == a, last.media.movie == one.media.movie, last.shift == one.shift, last.sound == one.sound {
                out[out.count - 1] = Shot(range: .init(start: last.range.start, end: b), media: one.media, shift: one.shift, sound: one.sound)
            } else {
                out.append(Shot(range: .init(start: a, end: b), media: one.media, shift: one.shift, sound: one.sound))
            }
        }
        return out
    }

    /// The one that sets the size: this, or the camera file in its place.
    package func base(_ t: Timeline) -> EditMedia {
        (t.pictures?[movie.lastPathComponent] ?? []).last.flatMap { fills[$0.file] }.flatMap { $0.hasPicture ? $0 : nil } ?? self
    }

    /// The edited take, ready to play or export. `pieces` says what is in it.
    /// `live`: the editor's playback, which changes the voice as it plays (see `LiveVoice`). Never for an export.
    /// `size`: for an export of another size than the camera's. Everything is laid out and drawn at that size, from the files themselves.
    package func build(_ t: Timeline, pieces: [Timeline.Piece], picture: Bool, voice wantsVoice: Bool, live: LiveVoice? = nil, size: ExportSize = .camera) throws -> Built {
        let out = AVMutableComposition()
        let videoOut = picture && video != nil ? out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
        let glides = videoOut == nil ? [] : glides(t, pieces)
        let voiceOut = wantsVoice && (voice != nil || pieces.contains { $0.fill.flatMap { fills[$0.file] }.map { $0.isFootage && $0.hasVoice } ?? false }) ? out.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
        let base = base(t)
        videoOut?.preferredTransform = base.transform
        var turns: [(at: Double, transform: CGAffineTransform)] = [], mixed = false
        let shape = frame(t)
        let everything = [self] + Array(fills.values) + more.compactMap(\.media)
        let hasScreen = everything.contains(where: \.hasScreen)
        let screenOut = videoOut != nil && everything.contains(where: { $0.screens.contains { $0 != nil } }) ? out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
        /// Camera 2 and each guest with a picture, on a track of their own where their card shows.
        struct Own { let source: CardSource, track: AVMutableCompositionTrack; var turns: [(at: Double, transform: CGAffineTransform)] = [], colors: [(at: Double, grade: Grade?)] = [], has: [CMTimeRange] = [], films: [(at: Double, look: FilmedScreen?)] = [] }
        var owns: [Own] = []
        let people = t.guests ?? []
        /// What each picture is made of, for the stills of those that leave in a smooth move.
        var puts: [CardSource: [(at: CMTime, track: AVAssetTrack, part: CMTimeRange, file: URL)]] = [:]
        /// What is covered on each track, and when.
        var covers: [CMPersistentTrackID: [CoverRun]] = [:]
        func cover(_ track: AVMutableCompositionTrack, _ file: URL, at: CMTime, part: CMTimeRange, filled: CMTimeRange? = nil) {
            guard let all = keys[file.lastPathComponent] else { return }
            let run = CoverRun(at: at.seconds, end: (filled?.end ?? at + part.duration).seconds, fileStart: part.start.seconds, fileEnd: part.end.seconds - 0.001, keys: all)
            if run.covers { covers[track.trackID, default: []].append(run) }
        }
        /// Each guest's voice, on a track of its own.
        var voices: [String: AVMutableCompositionTrack] = [:]
        func turned(_ m: EditMedia) -> CGAffineTransform { t.flipped == true && !m.isFootage ? m.transform.concatenating(CGAffineTransform(scaleX: -1, y: 1)) : m.transform }
        var scenes: [SceneFile.Change] = []
        let following = t.hidden.filter { $0.follows != nil }
        var before = Dictionary(following.map { ($0.id, MasksBefore(take: layouts(t, before: $0))) }) { $1 }
        var colors: [(at: Double, grade: Grade?)] = []
        var stretched: [ShapeRun] = []
        var voiceMap: [LiveVoice.Segment] = [], wavs: [URL] = []
        // With several monitors, one that has no picture just now is left out: an export would hold its last frame.
        let several = everything.contains { !$0.monitors.isEmpty }
        var screenHas: [CMTimeRange] = []
        func samples(_ t: CMTime) -> Int { Int(CMTimeConvertScale(t, timescale: 48000, method: .roundHalfAwayFromZero).value) }
        var second: [(at: Double, end: Double)] = []
        // Placed by running total, so picture and voice cannot drift apart.
        var total = 0.0
        for piece in pieces {
            let from = piece.fill.flatMap { fills[$0.file] } ?? self
            for (from, r) in (piece.fill?.parts ?? [piece.span]).flatMap({ from.files(in: $0) }) {
                let at = Self.time(total)
                let range = CMTimeRange(start: Self.time(r.start), end: Self.time(r.end))
                for shot in from.map({ shots(t, of: $0, in: r) }) ?? [] {
                    let own = CMTimeRange(start: Self.time(shot.range.start), end: Self.time(shot.range.end)), m = shot.media, voice = shot.sound ? m : from!
                    for (track, source, has, shift) in [(videoOut, m.video, m.videoRange, shot.shift), (voiceOut, voice.voice, voice.voiceRange, shot.sound ? shot.shift : 0)] {
                        guard let track, let source else { continue }
                        let moved = Self.time(shift)
                        let part = CMTimeRange(start: own.start + moved, duration: own.duration).intersection(has)
                        guard part.isValid, !part.isEmpty else { continue }
                        try track.insertTimeRange(part, of: source, at: at + (part.start - moved - range.start))
                        if track === videoOut {
                            puts[.me, default: []].append((at + (part.start - moved - range.start), source, part, m.movie))
                            cover(track, m.movie, at: at + (part.start - moved - range.start), part: part)
                        }
                        if track === voiceOut, live != nil {
                            var wav = -1
                            if let url = voice.wav {
                                if let i = wavs.firstIndex(of: url) { wav = i } else { wavs.append(url); wav = wavs.count - 1 }
                            }
                            let begin = samples(at + (part.start - moved - range.start))
                            voiceMap.append(.init(out: begin, count: samples(part.start + part.duration) - samples(part.start), wav: wav, source: samples(part.start)))
                        }
                    }
                    if m.hasPicture {
                        let begin = total + shot.range.start - r.start
                        // Camera 2: graded with its own color, and drawn without a room.
                        let two = from.map { t.angles?[$0.movie.lastPathComponent]?.contains { $0.file == m.movie.lastPathComponent } == true } ?? false
                        if two || m.isFootage { second.append((begin, begin + shot.range.length)) }
                        turns.append((begin, turned(m)))
                        if t.flipped == true || m.size != base.size || m.transform != base.transform { mixed = true }
                        // Only the recording's own frames: they are in its file's time. Another camera's file is not stretched.
                        if let from, m.movie == from.movie, let fixes = t.shapes?[from.movie.lastPathComponent], !fixes.isEmpty {
                            stretched.append(ShapeRun(at: begin, end: begin + shot.range.length, fileStart: shot.range.start, fixes: fixes))
                        }
                        if t.hasColor, m.isFootage { colors.append((begin, nil)) } else if t.hasColor, let from { colors += Self.colorRuns(t, file: from.movie.lastPathComponent, camera2: two, in: shot.range, at: begin) }
                    }
                }
                let plan = from?.layouts(t) ?? SceneFile()
                if wantsVoice, let from {
                    for g in people where g.muted != true {
                        for shot in guestVoice(g, of: from, in: r) {
                            guard let track = shot.media.voice else { continue }
                            let moved = Self.time(shot.shift)
                            let part = CMTimeRange(start: Self.time(shot.range.start) + moved, end: Self.time(shot.range.end) + moved).intersection(shot.media.voiceRange)
                            guard part.isValid, !part.isEmpty else { continue }
                            if voices[g.id] == nil { voices[g.id] = out.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) }
                            try voices[g.id]?.insertTimeRange(part, of: track, at: at + (part.start - moved - range.start))
                        }
                    }
                }
                // Each monitor beside the first screen has a track of its own, filled only where it shows, so a hidden one is not decoded.
                if videoOut != nil, let from, !from.monitors.isEmpty {
                    for n in 1...from.monitors.count {
                        let files = from.files(of: n)
                        for run in from.shownRanges(n, plan, in: r).flatMap({ plan.sources(in: $0, of: n) }) where files.indices.contains(run.source) {
                            guard let screen = files[run.source] else { continue }
                            var i = owns.firstIndex { $0.source == .screen(n) }
                            // The track is made with its first picture: an empty one can stop an export.
                            let track = { () -> AVMutableCompositionTrack? in
                                if i == nil, let new = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                                    owns.append(Own(source: .screen(n), track: new))
                                    i = owns.count - 1
                                }
                                return i.map { owns[$0].track }
                            }
                            guard let put = try Self.put(screen, run.range, on: track, at: at + (Self.time(run.range.start) - range.start), hold: true), let i else { continue }
                            owns[i].has.append(put.filled)
                            owns[i].films.append((total + run.range.start - r.start, plan.filmed(n)))
                            puts[.screen(n), default: []].append((put.at, screen.track, put.part, screen.url))
                            cover(owns[i].track, screen.url, at: put.at, part: put.part, filled: put.filled)
                        }
                    }
                }
                if videoOut != nil, let from {
                    let all: [(CardSource, [Shot])] = [(.camera2, secondShots(t, of: from, in: r))] + people.map { (.guest($0.id), guestShots($0, t, of: from, in: r)) }
                    for (source, shot) in all.flatMap({ s, shots in shots.map { (s, $0) } }) {
                        guard let track = shot.media.video else { continue }
                        if !owns.contains(where: { $0.source == source }), let new = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                            owns.append(Own(source: source, track: new))
                        }
                        guard let i = owns.firstIndex(where: { $0.source == source }) else { continue }
                        let moved = Self.time(shot.shift), start = Self.time(shot.range.start)
                        let part = CMTimeRange(start: start + moved, end: Self.time(shot.range.end) + moved).intersection(shot.media.videoRange)
                        guard part.isValid, !part.isEmpty else { continue }
                        try owns[i].track.insertTimeRange(part, of: track, at: at + (part.start - moved - range.start))
                        puts[source, default: []].append((at + (part.start - moved - range.start), track, part, shot.media.movie))
                        cover(owns[i].track, shot.media.movie, at: at + (part.start - moved - range.start), part: part)
                        let begin = total + shot.range.start - r.start
                        // A guest is never turned around or graded: that is about your own cameras.
                        owns[i].turns.append((begin, source == .camera2 ? turned(shot.media) : shot.media.transform))
                        if source == .camera2 { owns[i].colors += Self.colorRuns(t, file: from.movie.lastPathComponent, camera2: true, in: shot.range, at: begin) }
                    }
                }
                if let screenOut, let from {
                    for run in plan.sources(in: r) where from.screens.indices.contains(run.source) {
                        guard let screen = from.screens[run.source], let put = try Self.put(screen, run.range, on: { screenOut }, at: at + (Self.time(run.range.start) - range.start), hold: several) else { continue }
                        screenHas.append(put.filled)
                        puts[.screen(0), default: []].append((put.at, screen.track, put.part, screen.url))
                        cover(screenOut, screen.url, at: put.at, part: put.part, filled: put.filled)
                    }
                }
                func changes(_ plan: SceneFile) -> [SceneFile.Change] {
                    [.init(at: total, scene: plan.scene(at: r.start))] + plan.changes.filter { $0.at > r.start && $0.at < r.end }.map { .init(at: total + $0.at - r.start, scene: $0.scene) }
                }
                scenes += changes(plan)
                for b in following {
                    let was = from.flatMap { b.follows?.layouts[$0.movie.lastPathComponent] }
                    for part in from?.monitorParts(plan, in: r) ?? [] {
                        before[b.id]?.sizes.append((total + part.start - r.start, cardSizes(t, file: from!.movie.lastPathComponent, from: part.start, to: part.end)))
                    }
                    before[b.id]?.edited += changes(was.map { SceneFile(changes: $0) } ?? plan)
                }
                total += r.length
            }
        }
        // One that leaves in a smooth move is a still from right before it left: nothing filmed after that shows.
        var stills: [CardSource: AVMutableCompositionTrack] = [:]
        for one in Glide.left(glides) {
            let at = Self.time(one.at), end = Self.time(min(one.end, total)), a = Self.time(one.at - 0.004), b = Self.time(one.at - 0.001)
            guard end > at, let put = puts[one.source]?.last(where: { $0.at <= b && $0.at + $0.part.duration >= b }) else { continue }
            let from = max(a, put.at), part = CMTimeRange(start: put.part.start + (from - put.at), duration: b - from)
            guard part.duration > .zero else { continue }
            if stills[one.source] == nil { stills[one.source] = out.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) }
            try stills[one.source]?.insertTimeRange(part, of: put.track, at: at)
            stills[one.source]?.scaleTimeRange(CMTimeRange(start: at, duration: part.duration), toDuration: end - at)
            // What was covered when it left, and a moment before, stays covered on its still.
            if let track = stills[one.source], let all = keys[put.file.lastPathComponent] {
                let t = part.start.seconds
                let run = CoverRun(at: at.seconds, end: end.seconds, fileStart: t, fileEnd: t, keys: all, still: [t - 0.25, t - 0.1, t, (part.start + part.duration).seconds])
                if run.covers { covers[track.trackID, default: []].append(run) }
            }
        }
        var video: AVMutableVideoComposition?
        let colored = colors.contains { $0.grade != nil }
        let room = room(t)
        stretched = stretched.filter { r in r.fixes.contains { $0.ratio != nil } }
        let zoomed = scenes.contains { $0.scene.isZoomed }, arranged = scenes.contains { $0.scene.arrangement != nil || $0.scene.isPlaced }
        let cards = owns.map { CardTrack(source: $0.source, track: $0.track.trackID, turns: $0.turns, cubes: $0.colors.map { ($0.at, $0.grade.flatMap { GradeTools.cube($0) }) }, has: $0.source.isScreen ? $0.has : nil, films: $0.films.contains { $0.look != nil } ? $0.films : []) }
        let whole = videoSize(t, size), resized = whole != frameSize(t)
        let laid = videoOut == nil ? LaidLayers() : try layLayers(t, pieces: pieces, in: out, size: whole)
        let dark = videoOut == nil ? [] : t.blacked(pieces, in: length)
        if let videoOut, !dark.isEmpty || !covers.isEmpty || !laid.draws.isEmpty || hasScreen || zoomed || arranged || shape != .native || !t.hidden.isEmpty || mixed || colored || !stretched.isEmpty || room != nil || resized {
            let v = AVMutableVideoComposition()
            v.customVideoCompositorClass = SceneCompositor.self
            v.renderSize = whole
            v.frameDuration = CMTime(value: 1, timescale: CMTimeScale(min(max(base.fps.rounded(), 24), 60)))
            let end = max(out.duration, Self.time(total)), grounds = grounds(scenes, size: whole)
            func instruction(_ range: CMTimeRange, passthrough: Bool = false, layers: [LayerDraw] = []) -> SceneInstruction {
                SceneInstruction(range, camera: videoOut.trackID, screen: screenOut?.trackID, screenHas: several ? screenHas : nil, turns: turns, scenes: scenes, blurs: t.hidden, before: before, pieces: pieces,
                                 colors: colored ? colors : [], shapes: stretched, room: room, second: room == nil ? [] : second, passthrough: passthrough ? videoOut.trackID : nil, layers: layers,
                                 cards: cards, flipped: t.flipped == true, chosen: size != .camera, glides: glides, stills: stills.mapValues(\.trackID), grounds: grounds, covers: covers, dark: dark)
            }
            // When the fix is all there is to draw, the frames it does not touch are passed through as they are.
            let plain = dark.isEmpty && !hasScreen && !zoomed && !arranged && shape == .native && t.hidden.isEmpty && !mixed && !colored && room == nil && base.transform == .identity && !resized
            // With covers, every picture is composed: a passed-through one is only there when its file has a new one.
            if plain, covers.isEmpty, !stretched.isEmpty || !laid.draws.isEmpty {
                var parts = laid.draws.map { CMTimeRange(start: Self.time($0.start), end: Self.time($0.end)) }
                for run in stretched {
                    for fix in run.fixes where fix.ratio != nil {
                        let a = max(run.at, run.at + fix.from - Timeline.ShapeFix.slack - run.fileStart), b = min(run.end, fix.to.map { run.at + $0 - Timeline.ShapeFix.slack - run.fileStart } ?? run.end)
                        if b > a { parts.append(CMTimeRange(start: Self.time(a), end: Self.time(b))) }
                    }
                }
                parts.sort { $0.start < $1.start }
                var merged: [CMTimeRange] = []
                for p in parts { if let last = merged.last, p.start <= last.end { merged[merged.count - 1] = last.union(p) } else { merged.append(p) } }
                var at = CMTime.zero, list: [SceneInstruction] = []
                for p in merged {
                    let start = max(p.start, at), stop = min(p.end, end)
                    guard stop > start else { continue }
                    if start > at { list.append(instruction(CMTimeRange(start: at, end: start), passthrough: true)) }
                    list.append(instruction(CMTimeRange(start: start, end: stop)))
                    at = stop
                }
                if at < end { list.append(instruction(CMTimeRange(start: at, end: end), passthrough: true)) }
                v.instructions = list
            } else {
                v.instructions = [instruction(CMTimeRange(start: .zero, end: end))]
            }
            if !laid.draws.isEmpty { v.instructions = v.instructions.flatMap { one in laid.split(one as! SceneInstruction) { instruction($0, layers: $1) } } }
            v.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            v.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            v.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
            video = v
        }
        var inputs = laid.sounds
        func input(_ track: AVAssetTrack, _ volume: Float, _ heard: [Timeline.Range]) -> AVMutableAudioMixInputParameters {
            let fade = Self.time(0.008)
            let input = AVMutableAudioMixInputParameters(track: track)
            let heard = heard.filter { $0.length > 0.03 }
            if heard.first.map({ $0.start > 0 }) ?? true { input.setVolume(0, at: .zero) }
            for r in heard {  // short fades, so a cut does not click
                let start = Self.time(r.start), end = Self.time(r.end)
                input.setVolumeRamp(fromStartVolume: 0, toEndVolume: volume, timeRange: CMTimeRange(start: start, duration: fade))
                input.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: end - fade, duration: fade))
            }
            return input
        }
        inputs += people.compactMap { g in voices[g.id].map { input($0, Float(g.gain), audible(g, t, pieces)) } }
        if let voiceOut {
            let input = input(voiceOut, Float(t.volume), t.audible(pieces, in: length))
            // Before the volume, so the fades at the cuts still apply to what the tap plays.
            if let live { input.audioTapProcessor = live.makeTap() }
            inputs.insert(input, at: 0)
        }
        guard !inputs.isEmpty else { return Built(asset: out, mix: nil, video: video) }
        let mix = AVMutableAudioMix()
        mix.inputParameters = inputs
        return Built(asset: out, mix: mix, video: video, voiceMap: voiceMap, wavs: wavs)
    }

    /// The color of a stretch of a recording, split wherever it changes. `at` is where the stretch starts in the edited video.
    static func colorRuns(_ t: Timeline, file: String, camera2: Bool, in r: Timeline.Range, at: Double) -> [(at: Double, grade: Grade?)] {
        let parts = t.gradeParts?[file] ?? []
        let marks = Set([r.start, r.end] + parts.flatMap { [$0.range.start, $0.range.end] }.filter { $0 > r.start && $0 < r.end }).sorted()
        var out: [(at: Double, grade: Grade?)] = []
        for (a, b) in zip(marks, marks.dropFirst()) where b > a {
            let g = parts.last { $0.range.contains((a + b) / 2) }?.grade ?? (camera2 ? t.grade2 : t.grade)
            let used = g?.isNone == false ? g : nil
            if let last = out.last, last.grade == used { continue }
            out.append((at + a - r.start, used))
        }
        return out
    }

    package static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48000) }

    package static let peakRate = 100.0

    /// The loudest sample in every hundredth of a second, 0 to 1.
    package static func peaks(of url: URL) throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48000,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        let block = Int(48000 / peakRate)
        var out: [Float] = [], count = 0, top = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let data = CMSampleBufferGetDataBuffer(sample) else { continue }
            var values = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(data) / 2)
            values.withUnsafeMutableBytes { bytes in
                _ = CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: bytes.count, destination: bytes.baseAddress!)
            }
            for v in values {
                top = max(top, abs(Int(v)))
                count += 1
                if count == block { out.append(Float(top) / 32768); count = 0; top = 0 }
            }
        }
        return out
    }
}

package enum ExportKind: CaseIterable {
    case mp4, hevc, voice

    package var label: String {
        switch self {
        case .mp4: return "Video for posting (MP4)"
        case .hevc: return "Best quality video (MOV)"
        case .voice: return "Voice only (M4A)"
        }
    }

    var preset: String {
        switch self {
        case .mp4: return AVAssetExportPresetHighestQuality
        case .hevc: return AVAssetExportPresetHEVCHighestQuality
        case .voice: return AVAssetExportPresetAppleM4A
        }
    }

    var type: AVFileType {
        switch self {
        case .mp4: return .mp4
        case .hevc: return .mov
        case .voice: return .m4a
        }
    }

    var suffix: String {
        switch self {
        case .mp4: return "mp4"
        case .hevc: return "mov"
        case .voice: return "m4a"
        }
    }

    /// In the project's exports, or beside the take. The next number nobody has used, then the title if the take has one.
    package func target(for movie: URL) -> URL {
        let base = (Package.of(movie)?.appendingPathComponent("exports/\(movie.lastPathComponent)") ?? movie).deletingPathExtension()
        let take = base.lastPathComponent, folder = base.deletingLastPathComponent()
        let title = ExportName.safe(ExportName.title(of: movie), take: take)
        let n = ExportName.next("\(take)_edit_v", in: folder)
        // Not twice, if the name already starts with it.
        let words = title.map { take.lowercased().hasPrefix($0.lowercased()) ? "" : " - \($0)" } ?? ""
        return folder.appendingPathComponent("\(take)_edit_v\(n)\(words).\(suffix)")
    }

    /// The presets give a bigger picture more bits by themselves. `size` does nothing to voice only.
    package func session(_ media: EditMedia, _ t: Timeline, size: ExportSize = .camera) throws -> AVAssetExportSession {
        let pieces = media.pieces(t)
        if let first = media.footageProblems(t).first { throw first }
        if self != .voice, t.pictureOn, let first = media.layerProblems(t).first { throw first }
        let built = try media.build(t, pieces: pieces, picture: self != .voice && t.pictureOn, voice: self == .voice || t.voiceOn, size: size)
        guard !pieces.isEmpty, !built.asset.tracks.isEmpty, let session = AVAssetExportSession(asset: built.asset, presetName: preset) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "There is nothing left to export."])
        }
        session.audioMix = built.mix
        session.videoComposition = built.video
        session.outputURL = target(for: media.movie)
        session.outputFileType = type
        return session
    }
}
