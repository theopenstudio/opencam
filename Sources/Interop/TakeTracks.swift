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
        /// How somebody came through a call, kept in case their own recording doesn't arrive.
        case call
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

        /// Desk or Whiteboard, where a camera filmed the screen.
        package var called: String?
        /// Tells two people with the same name apart.
        package var who: String?
        package var id: String { [who ?? person ?? "", kind.rawValue, origin.rawValue, "\(number)"].joined(separator: "-") }
        package var ready: [Piece] { pieces.filter { $0.state == .ready } }
        package var bytes: Int64 { text.map { Int64($0.utf8.count) } ?? ready.reduce(0) { $0 + $1.bytes } }
        package var canSave: Bool { kind == .everyone || kind == .transcript ? state == .ready : !ready.isEmpty }

        /// In plain words. It is in the name of what is saved too.
        package var name: String {
            let plain: String
            switch (kind, origin) {
            case (.everyone, _): return "Everyone together"
            case (.transcript, _): return "Transcript"
            case (.screen, _): plain = called ?? (number == 1 ? "Screen" : "Screen \(number)")
            case (.camera, .card): plain = "Camera file"
            case (.camera, .call): plain = "Call copy"
            case (.camera, _): plain = number == 1 ? "Camera" : "Camera \(number)"
            case (.sound, .card): plain = "Camera file sound"
            case (.sound, .recorded) where number == 1: plain = "Microphone"
            case (.sound, .call): plain = "Voice in the call"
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
        for guest in t.guests ?? [] {
            for (url, start) in recordings {
                let file = url.lastPathComponent, pictures = guest.pictures?[file] ?? []
                for p in pictures { await out.add(place(p.file, near: movie), at: start - p.offset, length: p.length ?? 0, of: guest) }
                // A voice that is in the same recording as their picture is there already.
                for p in guest.voices[file] ?? [] where !pictures.contains(where: { $0.file == p.file }) {
                    await out.voice(place(p.file, near: movie), at: start - p.offset, length: p.length ?? 0, of: guest)
                }
            }
        }
        for copy in callCopies(near: movie, recordings) { await out.copy(copy.url, at: copy.start, id: copy.id, name: t.guest(copy.id)?.name ?? copy.name) }
        var tracks = out.tracks.map { track -> Track in
            var track = track
            track.length = track.ready.reduce(0) { $0 + $1.length }
            track.size = track.ready.first?.size ?? .zero
            track.state = track.pieces.first { $0.state != .ready }?.state ?? .ready
            return track
        }
        let order: [Kind] = [.camera, .screen, .sound]
        // Yours first, then each person's together.
        let people = tracks.map(\.who).reduce(into: [String?]()) { if !$0.contains($1) { $0.append($1) } }.sorted { a, _ in a == nil }
        tracks = people.flatMap { who in order.flatMap { kind in tracks.filter { $0.who == who && $0.kind == kind } } }

        let there = Set(parts.filter { exists($0) }.map(\.lastPathComponent)).union(t.cuts.compactMap { $0.fill?.isFootage == true ? $0.fill?.file : nil })
        let pieces = t.pieces(in: length, files: there)
        var everyone = Track(kind: .everyone)
        everyone.state = own.state
        if own.state == .ready {
            everyone.length = pieces.reduce(0) { $0 + $1.length }
            everyone.size = size.size(of: await frame(t, movie, own))
        }
        tracks.insert(everyone, at: 0)
        if own.state != .recording, let text = await said(t, pieces, voices: voices, parts: parts, movie: movie, words: words) {
            var transcript = Track(kind: .transcript)
            transcript.text = text
            transcript.length = everyone.length
            tracks.append(transcript)
        }
        return TakeTracks(movie: movie, tracks: tracks)
    }

    /// `guest.json`, as much of it as is needed here. `GuestRecord` in Call writes it.
    private struct CallNote: Decodable {
        struct Part: Decodable { var part: Int, start: Double, clock: Double? }
        struct Segment: Decodable { var part: Int, segment: Int, backup: String?, backupAt: Double? }
        var guest: String, name: String, movie: String?, parts: [Part], segments: [Segment]
    }

    /// What was kept of how each guest came through the call: `guests/<take>/<guest>/backup-p1-s0.mp4`.
    private static func callCopies(near movie: URL, _ recordings: [(url: URL, start: Double)]) -> [(url: URL, start: Double, id: String, name: String)] {
        let fm = FileManager.default, root = (Package.of(movie) ?? movie.deletingLastPathComponent()).appendingPathComponent("guests", isDirectory: true)
        func inside(_ dir: URL) -> [URL] { ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path } }
        return inside(root).flatMap(inside).flatMap { dir -> [(url: URL, start: Double, id: String, name: String)] in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("guest.json")), let note = try? JSONDecoder().decode(CallNote.self, from: data),
                  let start = recordings.first(where: { $0.url.lastPathComponent == note.movie })?.start else { return [] }
            return note.segments.compactMap { s in
                // Only a file in that folder, whatever the note says.
                guard let file = s.backup, file == (file as NSString).lastPathComponent, !file.hasPrefix(".") else { return nil }
                let part = note.parts.first { $0.part == s.part }, at = s.backupAt.flatMap { at in part?.clock.map { at - $0 } } ?? part?.start ?? 0
                return (dir.appendingPathComponent(file), start + at, note.guest, note.name.isEmpty ? Guest.unnamed : note.name)
            }
        }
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
    private static func said(_ t: Timeline, _ pieces: [Timeline.Piece], voices: [(url: URL, start: Double, length: Double)], parts: [URL], movie: URL, words: (URL) -> [Word]?) async -> String? {
        func settled(_ url: URL) async -> [Word]?? {
            guard let wav = EditMedia.wav(of: url) else { return .some(nil) }
            guard let found = words(wav) else { return nil }
            let peaks = try? await BlockingRead.run { _ in try EditMedia.peaks(of: wav) }
            return .some(WordTimes.settled(found, peaks: peaks ?? [], rate: EditMedia.peakRate))
        }
        var main: [Word] = [], added: [String: [Word]] = [:], any = false
        for v in voices {
            guard let found = await settled(v.url) else { return nil }
            any = any || found != nil
            main += (found ?? []).filter { $0.start < v.length }.map { Word(text: $0.text, start: $0.start + v.start, end: min($0.end, v.length) + v.start) }
        }
        for url in parts {
            guard let found = await settled(url) else { return nil }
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

        private mutating func put(_ piece: Piece, _ kind: Kind, _ number: Int, _ origin: Origin, _ device: String?, _ guest: (id: String, name: String)? = nil, called: String? = nil) {
            var track = Track(kind: kind, number: number, origin: origin)
            track.called = called
            (track.who, track.person) = (guest?.id, guest?.name)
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
        mutating func add(_ movie: URL, at start: Double, length: Double = 0, camera number: Int = 1, _ origin: Origin = .recorded, of guest: Guest? = nil) async -> Piece {
            let guest = guest.map { (id: $0.id, name: $0.name) }
            let take = Take.load(for: movie), noted = (try? TakeStore.read(movie))?.media ?? [], live = TakeTracks.isLive(movie)
            func read(_ url: URL, sound: Bool = false) async -> Piece {
                await TakeTracks.read(url, at: start, sound: sound, live: live, noted: noted.first { $0.file == url.lastPathComponent }?.bytes)
            }
            var picture = await read(movie)
            if picture.length <= 0 { picture.length = take.map(\.duration) ?? length }
            put(picture, .camera, number, origin, take?.camera == "Imported" ? nil : take?.camera, guest)

            // Those that were recorded, also if one of them is gone.
            var screens = SceneFile.allScreenURLs(for: movie)
            for file in noted where file.role == .screen { screens.append(movie.deletingLastPathComponent().appendingPathComponent(file.file)) }
            let names = SceneFile.load(for: movie)?.names ?? [:]
            for (i, url) in screens.enumerated() where !screens[..<i].contains(url) {
                // Each monitor is a track of its own. The first screen goes by the camera's number, as it always did.
                let monitor = SceneFile.screenNumber(ofFile: url.lastPathComponent) ?? 0
                put(await read(url), .screen, monitor == 0 ? number : monitor + 1, origin, nil, guest, called: names[.screen(monitor)])
            }

            let wav = movie.deletingPathExtension().appendingPathExtension("WAV")
            let device = take?.audio.device, own = device == Take.ownSound
            let from: Origin = origin == .card ? .card : own ? .video : .recorded
            if TakeTracks.exists(wav) {
                put(await read(wav, sound: true), .sound, number, from, own ? nil : device, guest)
            } else if picture.state == .ready, await TakeTracks.canTakeOut(movie) {
                var piece = picture
                (piece.inside, piece.size, piece.bytes) = (true, .zero, 0)
                put(piece, .sound, number, origin == .card ? .card : .video, nil, guest)
            } else if noted.contains(where: { $0.role == .mic }) || take?.audio.file.isEmpty == false {
                var piece = Piece(url: wav, start: start, length: picture.length)
                piece.state = live ? .recording : .missing
                put(piece, .sound, number, from, own ? nil : device, guest)
            }
            return picture
        }

        /// A guest's voice in a file of its own, as a call's sound is.
        mutating func voice(_ url: URL, at start: Double, length: Double, of guest: Guest) async {
            var piece = await TakeTracks.read(url, at: start, sound: true, live: false, noted: nil)
            if piece.length <= 0 { piece.length = length }
            put(piece, .sound, 1, .recorded, nil, (guest.id, guest.name))
        }

        mutating func copy(_ url: URL, at start: Double, id: String, name: String) async {
            put(await TakeTracks.read(url, at: start, sound: false, live: false, noted: nil), .camera, 1, .call, nil, (id, name))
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
