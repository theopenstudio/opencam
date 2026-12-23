import Assist
import AVFoundation
import Capture
import Jobs
import Render
import Transcription

extension SoundFinder {
    /// The real ones: short sounds from Myinstants, and the sound of videos on YouTube and other places. No account, cookie or history is used or kept.
    static func web() -> SoundFinder {
        SoundFinder(find: { words in
            async let short = SoundWeb.short(words)
            async let videos = SoundWeb.videos(words)
            let (a, b) = await (short, videos)
            let all = ((try? a.get()) ?? []).prefix(12) + ((try? b.get()) ?? []).prefix(8)
            if all.isEmpty { _ = try a.get(); _ = try b.get() }
            return Array(all)
        }, fetch: { url, part in
            let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("ftc-sound-" + UUID().uuidString)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: dir) }
            return try await SoundWeb.ready(try await SoundWeb.get(url, in: dir), part, in: dir)
        })
    }
}

enum SoundWeb {
    static let most = 100_000_000

    static func short(_ words: String) async -> Result<[SoundFinder.Sound], Error> {
        guard let url = SoundFinder.search(words) else { return .success([]) }
        do { return .success(SoundFinder.list(String(decoding: try await GifWeb.get(url, most: 8_000_000).data, as: UTF8.self))) } catch { return .failure(error) }
    }

    /// Videos on YouTube. Without yt-dlp there are none, and the short ones are still found.
    static func videos(_ words: String) async -> Result<[SoundFinder.Sound], Error> {
        guard let program = ReelWords.program else { return .success([]) }
        do {
            let ran = try await ClaudeCode.output(of: program, ["--ignore-config", "--no-warnings", "--no-cache-dir", "--flat-playlist", "--print", "%(webpage_url)s\t%(duration)s\t%(title)s", "--", "ytsearch8:" + words], limit: 40)
            return .success(String(decoding: ran.data, as: UTF8.self).split(separator: "\n").compactMap { line in
                let p = line.split(separator: "\t", maxSplits: 2).map(String.init)
                guard p.count == 3, (try? GifFinder.place(p[0])) != nil, let long = Double(p[1]), long < 2400 else { return nil }
                return .init(title: String(p[2].prefix(90)), url: p[0], seconds: long)
            })
        } catch { return .failure(error) }
    }

    /// The whole sound or video, as a file that can be opened.
    static func get(_ url: URL, in dir: URL) async throws -> URL {
        if SoundFinder.isVideoSite(url) { return try await video(url, in: dir) }
        var got = try await GifWeb.get(url, most: most)
        if type(got.data) == nil {
            guard got.type.contains("html") else { throw JobTrouble("That isn't a sound OpenCam can open.") }
            guard let next = SoundFinder.onPage(String(decoding: got.data, as: UTF8.self), at: url).first else { throw JobTrouble("There is no sound on that page.") }
            got = try await GifWeb.get(next, most: most)
        }
        guard let type = type(got.data) else { throw JobTrouble("That isn't a sound OpenCam can open.") }
        let file = dir.appendingPathComponent("whole." + type)
        try got.data.write(to: file)
        return file
    }

    private static func video(_ url: URL, in dir: URL) async throws -> URL {
        guard let program = ReelWords.program else { throw JobTrouble("The sound of a video needs yt-dlp, which isn't on this Mac. The person can install it with: brew install yt-dlp. Short sounds, like those of myinstants.com, work without it.") }
        // Only what it knows of those places, never any page it is sent to. As in ReelWords: the link is its own argument, after the end of the options, and never goes through a shell.
        let ran = try await ClaudeCode.output(of: program, ["--ignore-config", "--no-warnings", "--no-cache-dir", "--no-playlist", "--ies", "all,-generic", "--max-filesize", "\(most)", "--match-filter", "!is_live", "-f", "bestaudio[ext=m4a]/best[ext=mp4]/best", "-o", dir.appendingPathComponent("whole.%(ext)s").path, "--", url.absoluteString], limit: 180)
        let file = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).first { $0.lastPathComponent.hasPrefix("whole.") && $0.pathExtension != "part" }
        guard ran.status == 0, let file else {
            let why = String(decoding: ran.errors, as: UTF8.self).split(separator: "\n").last { $0.hasPrefix("ERROR:") }.map { " It said: \($0.dropFirst(6).prefix(200))" } ?? ""
            throw JobTrouble("\(url.host ?? "The site") didn't give the sound of that video.\(why)")
        }
        return file
    }

    /// By what is in it, whatever the site calls it.
    static func type(_ d: Data) -> String? {
        guard d.count > 12 else { return nil }
        func has(_ s: String, _ at: Int = 0) -> Bool { d.subdata(in: at..<at + s.utf8.count) == Data(s.utf8) }
        if has("ftyp", 4) { return has("M4A", 8) ? "m4a" : GifWeb.type(d) }
        if has("RIFF"), has("WAVE", 8) { return "wav" }
        if has("fLaC") { return "flac" }
        if has("FORM"), has("AIF", 8) { return "aiff" }
        if has("ID3") { return "mp3" }
        // A frame of mp3 or of aac.
        guard d[d.startIndex] == 0xFF, d[d.startIndex + 1] & 0xE0 == 0xE0 else { return nil }
        return d[d.startIndex + 1] & 0xF6 == 0xF0 ? "aac" : "mp3"
    }

    /// Cuts out what is wanted and listens to it again, so a job never lays something nobody heard.
    static func ready(_ file: URL, _ part: SoundFinder.Part, in dir: URL, hear: ((URL) async throws -> [SoundFinder.Heard])? = nil) async throws -> SoundFinder.File {
        let whole = dir.appendingPathComponent("whole-sound.wav"), asset = AVURLAsset(url: file)
        guard (try? await Importer.sound(of: asset, to: whole)) == true else { throw JobTrouble("There is no sound in that one, or it can't be opened.") }
        let length = try await AVURLAsset(url: whole).load(.duration).seconds
        var listen = hear
        if listen == nil, await Transcriber.ready() == .yes { listen = { try await Transcriber.words(of: $0, process: "Sound search transcript").map { .init($0.text, $0.start, $0.end) } } }
        let from = max(0, part.start ?? 0), to = min(length, part.end ?? length)
        guard to - from > 0.05 else { throw JobTrouble(String(format: "It is only %.1f seconds long.", length)) }
        var keep = from...to, others: [Double] = []
        if let says = part.says?.trimmingCharacters(in: .whitespacesAndNewlines), !says.isEmpty {
            if let listen {
                // Only the stretch that was asked for, so a long video isn't listened to whole for one line.
                let some = dir.appendingPathComponent("some.wav"), cut = from > 0 || to < length
                if cut { try copy(whole, from...to, to: some) }
                let words = try await listen(cut ? some : whole).map { SoundFinder.Heard($0.text, $0.start + (cut ? from : 0), $0.end + (cut ? from : 0)) }
                let places = SoundFinder.places(of: says, in: words)
                guard let first = places.first else {
                    throw JobTrouble("\u{201C}\(says)\u{201D} isn't said in it. " + (words.isEmpty ? "No words are heard in it." : "What OpenCam hears, with the seconds:\n\(SoundFinder.script(words).prefix(3000))"))
                }
                keep = SoundFinder.room(first, in: words, of: length)
                others = places.dropFirst().map(\.lowerBound)
            }
        }
        guard keep.upperBound - keep.lowerBound <= SoundFinder.longest else { throw JobTrouble(String(format: "That is %.0f seconds long. Say which part you want, with says, or with start and end.", keep.upperBound - keep.lowerBound)) }
        let out = dir.appendingPathComponent("ready.wav"), made: (seconds: Double, from: Double)
        do { made = try FetchedSound.cut(whole, keep, to: out) } catch { throw JobTrouble("There is nothing to hear in that part.") }
        let words = try await listen?(out).map(\.text).joined(separator: " ")
        return .init(data: try Data(contentsOf: out), type: "wav", seconds: made.seconds, from: made.from, words: words, others: others)
    }

    private static func copy(_ wav: URL, _ r: ClosedRange<Double>, to out: URL) throws {
        let file = try AVAudioFile(forReading: wav), rate = file.processingFormat.sampleRate, count = AVAudioFrameCount((r.upperBound - r.lowerBound) * rate)
        guard let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else { throw JobTrouble("That part can't be opened.") }
        file.framePosition = AVAudioFramePosition(r.lowerBound * rate)
        try file.read(into: b, frameCount: count)
        try AVAudioFile(forWriting: out, settings: file.fileFormat.settings).write(from: b)
    }
}
