import AVFoundation
import Document
import Foundation

/// Writes 24-bit PCM with a header that is refreshed as it goes, so a crash leaves a playable file.
package final class WavFile {
    private let handle: FileHandle
    let channels: Int
    private(set) var frames = 0
    private var headerFrames = 0
    /// How often the header is refreshed. Well under a piece of the movie, so what plays in one plays in the other.
    static let refresh = 12_000

    init(url: URL, channels: Int) throws {
        guard !FileManager.default.fileExists(atPath: url.path),
              FileManager.default.createFile(atPath: url.path, contents: nil)
        else { throw RecorderError("Could not create \(url.lastPathComponent)") }
        handle = try FileHandle(forUpdating: url)
        self.channels = channels
        try handle.write(contentsOf: header())
    }

    /// After a crash the header can say a little less than was written. Puts in the real length. The sound itself isn't touched.
    static func mend(_ url: URL) {
        guard let file = try? FileHandle(forUpdating: url) else { return }
        defer { try? file.close() }
        guard let head = try? file.read(upToCount: 44), head.count == 44, head[0..<4] == Data("RIFF".utf8), head[36..<40] == Data("data".utf8),
              let end = try? file.seekToEnd() else { return }
        func u32(_ i: Int) -> UInt64 { (0..<4).reduce(0) { $0 | UInt64(head[i + $1]) << UInt64(8 * $1) } }
        let frame = UInt64(head[32]) | UInt64(head[33]) << 8
        guard frame > 0 else { return }
        let bytes = (end - 44) / frame * frame
        guard bytes > u32(40), bytes + 36 <= UInt64(UInt32.max) else { return }
        for (at, value) in [(UInt64(4), UInt32(bytes + 36)), (40, UInt32(bytes))] {
            try? file.seek(toOffset: at)
            try? file.write(contentsOf: withUnsafeBytes(of: value.littleEndian) { Data($0) })
        }
    }

    private func header() -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(clamping: frames * channels * 3)
        d.append(contentsOf: "RIFF".utf8); u32(bytes &+ 36); d.append(contentsOf: "WAVEfmt ".utf8)
        u32(16); u16(1); u16(UInt16(channels)); u32(48000)
        u32(UInt32(48000 * channels * 3)); u16(UInt16(channels * 3)); u16(24)
        d.append(contentsOf: "data".utf8); u32(bytes)
        return d
    }

    func append(_ samples: UnsafeBufferPointer<Float>) throws {
        var out = [UInt8](repeating: 0, count: samples.count * 3)
        for i in 0..<samples.count {
            let v = Int32(max(-1, min(1, samples[i])) * 8_388_607)
            out[i * 3] = UInt8(truncatingIfNeeded: v)
            out[i * 3 + 1] = UInt8(truncatingIfNeeded: v >> 8)
            out[i * 3 + 2] = UInt8(truncatingIfNeeded: v >> 16)
        }
        try handle.write(contentsOf: out)
        frames += samples.count / channels
        if frames - headerFrames >= Self.refresh { try refreshHeader() }
    }

    private func refreshHeader() throws {
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: header())
        try handle.seekToEnd()
        headerFrames = frames
    }

    func close() throws {
        try refreshHeader()
        try handle.close()
    }
}

/// One take: a fragmented movie plus a WAV on one shared timeline.
///
/// Time zero is the first video frame. Pauses are intervals on the capture clock: anything captured
/// inside one is left out, anything later shifts back by its length. Both files get the very same
/// audio samples, laid end to end, so they cannot drift apart.
/// `append*` and `finish` run on the engine's work queue. The rest is thread safe.
package final class TakeWriter {
    package struct Summary { let duration: Double, dropped: Int, width: Int, height: Int, problem: String? }
    static let rate = 48000.0
    /// A movie is written in pieces this long. If the app goes away, all but the last piece plays.
    static let piece = CMTime(value: 300, timescale: 600)
    /// With no new picture for this long while sound arrives, the last one is held, so the sound stays in the video.
    static let frozen = 1.0
    /// Sound up to this many samples early or late (30 ms) is laid end to end.
    static let slack = 1440
    /// With no sound for this long while pictures arrive, silence is written up to a second ago. The movie waits for its sound:
    /// without it nothing more gets onto the disk. A second of room is left for sound that is only late.
    static let quiet = 2.0

    let files: TakeFiles
    private let codec: VideoCodecChoice
    private let fps: Double
    private let channels: Int
    private let small: Bool

    private let lock = NSLock()
    private var _t0: CMTime?
    private var pauses: [(start: CMTime, end: CMTime?)] = []
    private var mutes: [(start: CMTime, end: CMTime?)] = []
    private var _dropped = 0

    private var writer: AVAssetWriter?
    private var videoIn: AVAssetWriterInput?
    private var audioIn: AVAssetWriterInput?
    private var wav: WavFile?
    private var waitingAudio: [(pts: CMTime, samples: [Float])] = []
    private var audioBacklog: [CMSampleBuffer] = []
    private var framesOut = 0
    private var lastVideo = CMTime.invalid
    private var lastFrame: CMSampleBuffer?
    private var size = (w: 0, h: 0)
    private(set) var problem: String?
    /// Called once on the work queue if writing breaks.
    var onProblem: ((String) -> Void)?

    init(files: TakeFiles, codec: VideoCodecChoice, fps: Double, channels: Int, small: Bool = false) {
        self.small = small
        self.files = files
        self.codec = codec
        self.fps = fps > 1 ? fps : 30
        self.channels = max(1, channels)
    }

    /// A picture for reference fits in 720p.
    package static func reference(_ w: Int, _ h: Int) -> (w: Int, h: Int) {
        let k = min(1, 1280 / Double(max(w, h, 1)), 720 / Double(max(min(w, h), 1)))
        func even(_ x: Int) -> Int { k < 1 ? Int((Double(x) * k / 2).rounded()) * 2 : x }
        return (even(w), even(h))
    }

    // MARK: timeline

    func pause(at t: CMTime) {
        lock.withLock { if pauses.last.map({ $0.end != nil }) ?? true { pauses.append((t, nil)) } }
    }

    func resume(at t: CMTime) {
        lock.withLock { if let l = pauses.last, l.end == nil { pauses[pauses.count - 1].end = t } }
    }

    func setMuted(_ on: Bool, at t: CMTime) {
        lock.withLock {
            let open = mutes.last.map { $0.end == nil } ?? false
            if on && !open { mutes.append((t, nil)) }
            if !on && open { mutes[mutes.count - 1].end = t }
        }
    }

    func countDrop() { lock.withLock { if pauses.last.map({ $0.end != nil }) ?? true { _dropped += 1 } } }
    var dropped: Int { lock.withLock { _dropped } }
    let videoActivity = VideoActivity()
    var hasStarted: Bool { lock.withLock { _t0 != nil } }

    /// File time for a capture time, or nil when it falls inside a pause or before the start.
    func map(_ t: CMTime) -> CMTime? {
        lock.withLock {
            guard let t0 = _t0, t >= t0 else { return nil }
            var out = t - t0
            for p in pauses {
                let start = max(p.start, t0)
                if t < start { break }
                guard let end = p.end, t >= end else { return nil }
                if end > start { out = out - (end - start) }
            }
            return out
        }
    }

    /// File seconds right now; holds still while paused.
    func seconds(at t: CMTime) -> Double {
        lock.withLock {
            guard let t0 = _t0 else { return 0 }
            var out = (t - t0).seconds
            for p in pauses {
                let start = max(p.start, t0)
                out -= max(0, (min(p.end ?? t, t) - start).seconds)
            }
            return max(0, out)
        }
    }

    // MARK: video

    /// `time`: when it was taken, on the take's clock. nil: as it says itself.
    func appendVideo(_ sb: CMSampleBuffer, at time: CMTime? = nil) {
        guard problem == nil, CMSampleBufferDataIsReady(sb) else { return }
        let pts = time ?? CMSampleBufferGetPresentationTimeStamp(sb)
        if writer == nil {
            let inPause = lock.withLock { pauses.last.map { $0.end == nil } ?? false }
            if inPause { return }
            do { try open(first: sb) } catch { return fail(error.localizedDescription) }
            lock.withLock { _t0 = pts }
            let held = waitingAudio
            waitingAudio = []
            for a in held { place(a.samples, pts: a.pts) }
        }
        guard let videoIn, let t = map(pts) else { return }
        if lastVideo.isValid, t <= lastVideo { return }
        guard videoIn.isReadyForMoreMediaData else { return countDrop() }
        put(sb, at: t, in: videoIn)
    }

    /// The camera sends nothing, but the person talks on.
    private func hold(at t: CMTime) {
        guard let lastFrame, let videoIn, problem == nil, t > lastVideo, videoIn.isReadyForMoreMediaData else { return }
        put(lastFrame, at: t, in: videoIn)
    }

    /// Neither a picture nor sound comes. The take goes on all the same, with silence and its last picture, so what comes later is where it belongs.
    /// Does nothing while anything comes, and nothing in a pause.
    func carry(to now: CMTime) {
        guard problem == nil, lastVideo.isValid, let t = map(now) else { return }
        let sound = Double(framesOut) / Self.rate
        guard t.seconds - sound > Self.quiet, (t - lastVideo).seconds > Self.quiet else { return }
        silence(Int((t.seconds - 1 - sound) * Self.rate))
    }

    private func put(_ sb: CMSampleBuffer, at t: CMTime, in videoIn: AVAssetWriterInput) {
        var timing = CMSampleTimingInfo(
            duration: CMSampleBufferGetDuration(sb), presentationTimeStamp: t, decodeTimeStamp: .invalid)
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: nil, sampleBuffer: sb, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleBufferOut: &copy)
        guard let copy, videoIn.append(copy) else {
            return fail(writer?.error?.localizedDescription ?? "The video file stopped accepting frames")
        }
        if sb !== lastFrame { videoActivity.accept() }
        lastVideo = t
        lastFrame = sb
        let sound = Double(framesOut) / Self.rate
        if t.seconds - sound > Self.quiet { silence(Int((t.seconds - 1 - sound) * Self.rate)) }
    }

    private func open(first sb: CMSampleBuffer) throws {
        guard let fmt = CMSampleBufferGetFormatDescription(sb) else { throw RecorderError("Unreadable video frame") }
        let dim = CMVideoFormatDescriptionGetDimensions(fmt)
        size = (Int(dim.width), Int(dim.height))
        if small { size = Self.reference(size.w, size.h) }
        guard !FileManager.default.fileExists(atPath: files.movie.path) else {
            throw RecorderError("\(files.movie.lastPathComponent) already exists")
        }
        let w = try AVAssetWriter(outputURL: files.movie, fileType: .mov)
        w.movieFragmentInterval = Self.piece

        var settings: [String: Any] = [
            AVVideoWidthKey: size.w, AVVideoHeightKey: size.h,
            // A frame of another size (another app changed the camera) is fitted into the file's size with bars, never stretched.
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
        ]
        switch codec {
        case .hevc, .hevcMostDetail:
            settings[AVVideoCodecKey] = AVVideoCodecType.hevc
            settings[AVVideoCompressionPropertiesKey] = [
                AVVideoAverageBitRateKey: small ? 2_500_000 : VideoCodecChoice.hevcRate(width: size.w, height: size.h, fps: fps, mostDetail: codec == .hevcMostDetail),
                AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()),
                AVVideoMaxKeyFrameIntervalDurationKey: 1,
            ] as [String: Any]
        case .proRes422HQ:
            settings[AVVideoCodecKey] = AVVideoCodecType.proRes422HQ
        }
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: settings, sourceFormatHint: fmt)
        v.expectsMediaDataInRealTime = true
        let movieCh = min(channels, 2)
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.rate,
            AVNumberOfChannelsKey: movieCh, AVEncoderBitRateKey: 128_000 * movieCh,
        ])
        a.expectsMediaDataInRealTime = true
        guard w.canAdd(v) else { throw RecorderError("This Mac cannot encode \(size.w)x\(size.h) \(codec.label)") }
        w.add(v)
        guard w.canAdd(a) else { throw RecorderError("Could not add the audio track") }
        w.add(a)
        let wavFile = try WavFile(url: files.wav, channels: channels)
        guard w.startWriting() else { throw w.error ?? RecorderError("Could not start the movie file") }
        w.startSession(atSourceTime: .zero)
        (writer, videoIn, audioIn, wav) = (w, v, a, wavFile)
    }

    // MARK: audio

    /// Interleaved Float32 at 48 kHz.
    func appendAudio(_ samples: [Float], channels ch: Int, pts: CMTime) {
        guard problem == nil, ch > 0 else { return }
        let fixed = ch == channels ? samples : Self.rechannel(samples, from: ch, to: channels)
        if !hasStarted {
            waitingAudio.append((pts, fixed))
            if waitingAudio.count > 400 { waitingAudio.removeFirst(100) }
            return
        }
        place(fixed, pts: pts)
    }

    static func rechannel(_ s: [Float], from: Int, to: Int) -> [Float] {
        let n = s.count / from
        var out = [Float](repeating: 0, count: n * to)
        for i in 0..<n { for c in 0..<to { out[i * to + c] = s[i * from + min(c, from - 1)] } }
        return out
    }

    /// Cut away paused frames, silence muted ones, and lay the rest on the file timeline.
    private func place(_ input: [Float], pts: CMTime) {
        var samples = input
        let n = samples.count / channels
        let ms = lock.withLock { mutes }
        func frame(_ t: CMTime?) -> Int {
            guard let t else { return n }
            return min(n, max(0, Int(((t - pts).seconds * Self.rate).rounded())))
        }
        for m in ms {
            let (a, b) = (frame(m.start), frame(m.end))
            if a < b { for i in (a * channels)..<(b * channels) { samples[i] = 0 } }
        }
        for part in kept(n, from: pts) { emit(Array(samples[(part.from * channels)..<(part.to * channels)]), at: part.at) }
    }

    /// The parts of `n` samples captured from `pts` on that are in the take, and where each goes in its files. None before the start. Any thread.
    func kept(_ n: Int, from pts: CMTime) -> [(from: Int, to: Int, at: Int)] {
        let (start, ps) = lock.withLock { (_t0, pauses) }
        guard let start else { return [] }
        func frame(_ t: CMTime?) -> Int {
            guard let t else { return n }
            return min(n, max(0, Int(((t - pts).seconds * Self.rate).rounded())))
        }
        var edges = [(frame(start), n)]
        for p in ps {
            let (a, b) = (frame(p.start), frame(p.end))
            if a >= b { continue }
            edges = edges.flatMap { r in [(r.0, min(r.1, a)), (max(r.0, b), r.1)] }
        }
        return edges.filter { $0.0 < $0.1 }.map { a, b in
            (a, b, Int((seconds(at: pts + CMTime(value: CMTimeValue(a), timescale: 48000)) * Self.rate).rounded()))
        }
    }

    private func emit(_ input: [Float], at pos: Int) {
        var chunk = input[...]
        let gap = pos - framesOut
        if gap > Self.slack {  // over 30 ms missing: fill with silence to stay in sync
            silence(gap)
        } else if gap < -Self.slack {
            chunk = chunk.dropFirst(min(chunk.count, -gap * channels))
        }
        if !chunk.isEmpty { write(Array(chunk)) }
    }

    private func silence(_ frames: Int) {
        var left = frames
        while left > 0, problem == nil {
            let n = min(left, 4800)
            write([Float](repeating: 0, count: n * channels))
            left -= n
        }
    }

    private func write(_ samples: [Float]) {
        do { try samples.withUnsafeBufferPointer { try wav?.append($0) } } catch {
            return fail("Could not write the audio file: \(error.localizedDescription)")
        }
        let n = samples.count / channels
        let ch = min(channels, 2)
        let movie = ch == channels ? samples : Self.rechannel(samples, from: channels, to: ch)
        if let sb = Self.pcmBuffer(movie, channels: ch, at: framesOut) { audioBacklog.append(sb) }
        framesOut += n
        let sound = CMTime(value: CMTimeValue(framesOut), timescale: 48000)
        if lastVideo.isValid, (sound - lastVideo).seconds > Self.frozen { hold(at: sound) }
        drainAudio()
    }

    private func drainAudio() {
        guard let audioIn else { return }
        while !audioBacklog.isEmpty, audioIn.isReadyForMoreMediaData {
            if !audioIn.append(audioBacklog.removeFirst()) {
                return fail(writer?.error?.localizedDescription ?? "The movie stopped accepting audio")
            }
        }
    }

    static func pcmBuffer(_ s: [Float], channels: Int, at frame: Int) -> CMSampleBuffer? {
        let bpf = UInt32(4 * channels)
        var asbd = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bpf, mFramesPerPacket: 1, mBytesPerFrame: bpf,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0)
        var fmt: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
            magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
        let bytes = s.count * 4
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
            customBlockSource: nil, offsetToData: 0, dataLength: bytes,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let fmt, let block else { return nil }
        s.withUnsafeBytes {
            _ = CMBlockBufferReplaceDataBytes(
                with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
        }
        var sb: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: fmt, sampleCount: s.count / channels,
            presentationTimeStamp: CMTime(value: CMTimeValue(frame), timescale: 48000),
            packetDescriptions: nil, sampleBufferOut: &sb)
        return sb
    }

    // MARK: finish

    private func fail(_ message: String) {
        guard problem == nil else { return }
        problem = message
        onProblem?(message)
    }

    /// Closes both files. Call on the work queue; `done` arrives on an arbitrary queue.
    func finish(done: @escaping (Summary) -> Void) {
        guard let writer, let videoIn, let audioIn, lastVideo.isValid else {
            try? wav?.close()
            return done(Summary(duration: 0, dropped: dropped, width: size.w, height: size.h,
                                problem: problem ?? "No video arrived from the camera"))
        }
        let frame = CMTime(seconds: 1 / fps, preferredTimescale: 600_000), sound = CMTime(value: CMTimeValue(framesOut), timescale: 48000)
        if (sound - lastVideo).seconds > 0.25 { hold(at: sound - frame) }
        let end = lastVideo + frame
        lastFrame = nil
        if problem == nil {
            silence(Int((end.seconds * Self.rate).rounded()) - framesOut)
            let deadline = Date().addingTimeInterval(3)
            while !audioBacklog.isEmpty, problem == nil, Date() < deadline { drainAudio(); usleep(3000) }
        }
        do { try wav?.close() } catch { if problem == nil { problem = "Audio file did not close: \(error.localizedDescription)" } }
        let summary = { [self] (extra: String?, length: Double) in
            Summary(duration: length, dropped: dropped, width: size.w, height: size.h, problem: problem ?? extra)
        }
        guard writer.status == .writing else {
            // A full or unplugged disk. The file plays up to its last whole piece.
            let why = writer.error?.localizedDescription, movie = files.movie
            Task { done(summary(why, min(end.seconds, await CutShort.measure(movie)?.seconds ?? 0))) }
            return
        }
        videoIn.markAsFinished()
        audioIn.markAsFinished()
        writer.endSession(atSourceTime: end)
        writer.finishWriting {
            if writer.status == .completed { return done(summary(nil, end.seconds)) }
            let why = writer.error?.localizedDescription ?? "The movie did not close cleanly", movie = self.files.movie
            Task { done(summary(why, min(end.seconds, await CutShort.measure(movie)?.seconds ?? 0))) }
        }
    }
}
