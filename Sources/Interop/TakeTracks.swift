import AVFoundation
import Document
import Editing
import Render

/// What a take is made of: the finished video, each camera, the screen, each sound with a file of its own, and the transcript.
/// Reads only. It says what is really on the disk, so what has no file of its own is never called a recording.
package struct TakeTracks: Equatable, Sendable {
    package enum Kind: String, Sendable { case everyone, camera, screen, sound, transcript }

    /// Where a track is from.
    package enum Origin: String, Sendable {
        case recorded
        /// The file from a camera's own card, which plays in place of the picture that was recorded.
        case card
        /// The sound of a video that was brought in, written out as a file.
        case video
    }

    package enum State: Equatable, Sendable { case ready, recording, missing, damaged }

    /// One file.
    package struct Piece: Equatable, Sendable {
        package let url: URL
        /// Where it starts in everything that was recorded, in seconds.
        package var start: Double
        package var length = 0.0
        /// Turned upright. Zero for sound.
        package var size = CGSize.zero
        package var bytes: Int64 = 0
        package var hasSound = false
        /// It is the sound inside this video, which has no file of its own.
        package var inside = false
        package var state = State.ready
    }

    package struct Track: Equatable, Identifiable, Sendable {
        package var kind: Kind
        /// Which camera it is, or whose sound: 1, 2 and so on.
        package var number = 1
        package var origin = Origin.recorded
        /// Whose it is. nil: whoever made the take.
        package var person: String?
        /// The camera or mic it was recorded with, when that is known.
        package var device: String?
        /// In order. None for what is made when it is saved.
        package var pieces: [Piece] = []
        package var length = 0.0
        package var size = CGSize.zero
        package var state = State.ready
        /// What is written for the transcript.
        package var text: String?

        package var id: String { [person ?? "", kind.rawValue, origin.rawValue, "\(number)"].joined(separator: "-") }
        package var ready: [Piece] { pieces.filter { $0.state == .ready } }
        package var bytes: Int64 { text.map { Int64($0.utf8.count) } ?? ready.reduce(0) { $0 + $1.bytes } }
        package var canSave: Bool { kind == .everyone || kind == .transcript ? state == .ready : !ready.isEmpty }

        /// In plain words. It is in the name of what is saved too.
        package var name: String {
            let plain: String
            switch (kind, origin) {
            case (.everyone, _): return "Everyone together"
            case (.transcript, _): return "Transcript"
            case (.screen, _): plain = "Screen"
            case (.camera, .card): plain = "Camera file"
            case (.camera, _): plain = number == 1 ? "Camera" : "Camera \(number)"
            case (.sound, .card): plain = "Camera file sound"
            case (.sound, .recorded) where number == 1: plain = "Microphone"
            case (.sound, _): plain = number == 1 ? "Sound" : "Camera \(number) sound"
            }
            return person.map { "\($0), \(plain.prefix(1).lowercased() + plain.dropFirst())" } ?? plain
        }
    }

    package let movie: URL
    package var tracks: [Track]

    /// The ones to save as they were recorded, and the transcript.
    package var separate: [Track] { tracks.filter { $0.kind != .everyone && $0.canSave } }

    // MARK: Reading

    /// `words`: the saved transcript of a sound file. nil: none yet.
    package static func of(_ movie: URL, size: ExportSize = .camera, words: (URL) -> [Word]? = { _ in nil }) async throws -> TakeTracks {
        let edit = try Edit.load(for: movie), take = Take.load(for: movie)
        let t = edit.timeline ?? Timeline(marks: take?.marks ?? [], splits: take?.splits ?? [], removed: take?.removed ?? [])
        var out = Building()
        let own = await out.add(movie, at: 0)
        var length = own.length, recordings = [(url: movie, start: 0.0)], voices = [(url: movie, start: 0.0, length: own.length)]
        for more in edit.more ?? [] {
            let url = place(more.file, near: movie)
            await out.add(url, at: length, length: more.length)
            recordings.append((url, length))
            voices.append((url, length, more.length))
            length += more.length
        }
        // Recorded over a part, or added to it. Footage from somewhere else is not a recording of this take.
        var parts: [URL] = []
        for cut in t.cuts {
            guard let fill = cut.fill, !fill.isHere, !fill.isFootage else { continue }
            let url = place(fill.file, near: movie)
            guard !parts.contains(url) else { continue }
            parts.append(url)
            await out.add(url, at: cut.start)
            recordings.append((url, cut.start))
        }
        for (url, start) in recordings {
            for (list, number, origin) in [(t.pictures, 1, Origin.card), (t.angles, 2, .recorded)] {
                for p in list?[url.lastPathComponent] ?? [] {
                    await out.add(place(p.file, near: movie), at: start - p.offset, length: p.length ?? 0, camera: number, origin)
                }
            }
        }
        var tracks = out.tracks.map { track -> Track in
            var track = track
            track.length = track.ready.reduce(0) { $0 + $1.length }
            track.size = track.ready.first?.size ?? .zero
            track.state = track.pieces.first { $0.state != .ready }?.state ?? .ready
            return track
        }
        let order: [Kind] = [.camera, .screen, .sound]
        tracks = order.flatMap { kind in tracks.filter { $0.kind == kind } }

        let there = Set(parts.filter { exists($0) }.map(\.lastPathComponent)).union(t.cuts.compactMap { $0.fill?.isFootage == true ? $0.fill?.file : nil })
        let pieces = t.pieces(in: length, files: there)
        var everyone = Track(kind: .everyone)
        everyone.state = own.state
        if own.state == .ready {
            everyone.length = pieces.reduce(0) { $0 + $1.length }
            everyone.size = size.size(of: await frame(t, movie, own))
        }
        tracks.insert(everyone, at: 0)
        if own.state != .recording, let text = said(t, pieces, voices: voices, parts: parts, movie: movie, words: words) {
            var transcript = Track(kind: .transcript)
            transcript.text = text
            transcript.length = everyone.length
            tracks.append(transcript)
        }
        return TakeTracks(movie: movie, tracks: tracks)
    }

    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Where a file of the take is, or where it should be.
    private static func place(_ file: String, near movie: URL) -> URL {
        EditMedia.find(file, near: movie) ?? movie.deletingLastPathComponent().appendingPathComponent(file)
    }

    /// The finished picture's size.
    private static func frame(_ t: Timeline, _ movie: URL, _ own: Piece) async -> CGSize {
        if let room = t.room.flatMap({ Rooms.find($0.id) }) { return RoomCanvas.size(tall: room.room.isTall) }
        guard var media = try? await EditMedia.open(movie: movie, wav: nil) else { return own.size }
        for p in t.pictures?[movie.lastPathComponent] ?? [] {
            if let url = EditMedia.find(p.file, near: movie), let other = try? await EditMedia.open(movie: url, wav: nil) { media.fills[p.file] = other }
        }
        return media.frameSize(t)
    }

    /// What is said in the finished video. nil unless every sound in it has a transcript.
    private static func said(_ t: Timeline, _ pieces: [Timeline.Piece], voices: [(url: URL, start: Double, length: Double)], parts: [URL], movie: URL, words: (URL) -> [Word]?) -> String? {
        func settled(_ url: URL) -> [Word]?? {
            guard let wav = EditMedia.wav(of: url) else { return .some(nil) }
            guard let found = words(wav) else { return nil }
            return .some(WordTimes.settled(found, peaks: (try? EditMedia.peaks(of: wav)) ?? [], rate: EditMedia.peakRate))
        }
        var main: [Word] = [], added: [String: [Word]] = [:], any = false
        for v in voices {
            guard let found = settled(v.url) else { return nil }
            any = any || found != nil
            main += (found ?? []).filter { $0.start < v.length }.map { Word(text: $0.text, start: $0.start + v.start, end: min($0.end, v.length) + v.start) }
        }
        for url in parts {
            guard let found = settled(url) else { return nil }
            any = any || found != nil
            added[url.lastPathComponent] = found
        }
        guard any else { return nil }
        let package = FinishedPackage(name: "", title: "", timeline: t, pieces: pieces, words: t.transcript(main, parts: added), notes: [])
        let text = FinishedPackage.readable(package.spoken)
        return text.isEmpty ? nil : text
    }

    // MARK: The files of each recording

    private struct Building {
        var tracks: [Track] = []

        private mutating func put(_ piece: Piece, _ kind: Kind, _ number: Int, _ origin: Origin, _ device: String?) {
            var track = Track(kind: kind, number: number, origin: origin)
            let i = tracks.firstIndex { $0.id == track.id }
            guard let i else {
                track.device = device
                track.pieces = [piece]
                return tracks.append(track)
            }
            // A camera's one long file can go with several recordings.
            guard !tracks[i].pieces.contains(where: { $0.url == piece.url }) else { return }
            tracks[i].pieces.append(piece)
        }

        /// A recording's camera, screens and sound. `length` is used if its file is gone.
        @discardableResult
        mutating func add(_ movie: URL, at start: Double, length: Double = 0, camera number: Int = 1, _ origin: Origin = .recorded) async -> Piece {
            let take = Take.load(for: movie), noted = (try? TakeStore.read(movie))?.media ?? [], live = TakeTracks.isLive(movie)
            func read(_ url: URL, sound: Bool = false) async -> Piece {
                await TakeTracks.read(url, at: start, sound: sound, live: live, noted: noted.first { $0.file == url.lastPathComponent }?.bytes)
            }
            var picture = await read(movie)
            if picture.length <= 0 { picture.length = take.map(\.duration) ?? length }
            put(picture, .camera, number, origin, take?.camera == "Imported" ? nil : take?.camera)

            // Those that were recorded, also if one of them is gone.
            var screens = SceneFile.screenURLs(for: movie)
            for file in noted where file.role == .screen { screens.append(movie.deletingLastPathComponent().appendingPathComponent(file.file)) }
            for (i, url) in screens.enumerated() where !screens[..<i].contains(url) { put(await read(url), .screen, number, origin, nil) }

            let wav = movie.deletingPathExtension().appendingPathExtension("WAV")
            let device = take?.audio.device, own = device == Take.ownSound
            let from: Origin = origin == .card ? .card : own ? .video : .recorded
            if TakeTracks.exists(wav) {
                put(await read(wav, sound: true), .sound, number, from, own ? nil : device)
            } else if picture.state == .ready, await TakeTracks.canTakeOut(movie) {
                var piece = picture
                (piece.inside, piece.size, piece.bytes) = (true, .zero, 0)
                put(piece, .sound, number, origin == .card ? .card : .video, nil)
            } else if noted.contains(where: { $0.role == .mic }) || take?.audio.file.isEmpty == false {
                var piece = Piece(url: wav, start: start, length: picture.length)
                piece.state = live ? .recording : .missing
                put(piece, .sound, number, from, own ? nil : device)
            }
            return picture
        }
    }

    /// `noted`: its size when it was recorded. A file that is shorter now was cut off.
    private static func read(_ url: URL, at start: Double, sound: Bool, live: Bool, noted: Int64?) async -> Piece {
        var piece = Piece(url: url, start: start)
        guard let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int64 else {
            piece.state = live ? .recording : .missing
            return piece
        }
        piece.bytes = bytes
        guard !live else { piece.state = .recording; return piece }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard bytes > 0, bytes >= noted ?? 0, let track = try? await asset.loadTracks(withMediaType: sound ? .audio : .video).first,
              let range = try? await track.load(.timeRange), range.duration.seconds > 0 else {
            piece.state = .damaged
            return piece
        }
        piece.length = range.end.seconds
        guard !sound else { return piece }
        if let (size, turn) = try? await track.load(.naturalSize, .preferredTransform) {
            let upright = size.applying(turn)
            piece.size = CGSize(width: abs(upright.width), height: abs(upright.height))
        }
        piece.hasSound = (try? await asset.loadTracks(withMediaType: .audio).isEmpty) == false
        return piece
    }

    /// Whether the sound inside a video can be taken out as it is, without making it again.
    private static func canTakeOut(_ movie: URL) async -> Bool {
        guard let track = try? await AVURLAsset(url: movie).loadTracks(withMediaType: .audio).first, let format = try? await track.load(.formatDescriptions).first else { return false }
        return [kAudioFormatMPEG4AAC, kAudioFormatAppleLossless].contains(CMFormatDescriptionGetMediaSubType(format))
    }

    /// There while a take is being recorded, and until everything about it is saved. `LiveNote` in Capture writes it.
    private static func isLive(_ movie: URL) -> Bool {
        let root = (Package.of(movie) ?? movie.deletingLastPathComponent()).deletingLastPathComponent()
        return exists(root.appendingPathComponent(".recording_\(movie.deletingPathExtension().lastPathComponent).json"))
    }
}
