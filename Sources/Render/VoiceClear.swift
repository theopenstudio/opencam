import AVFoundation
import Document

/// Clear voice: takes the noise out from under the words, not only between them. Clean and the sounds then start from its copy.
///
/// The work is done by `deep-filter`, the command line program of DeepFilterNet (MIT or Apache 2.0). It is the Clear voice add-on: see
/// `AddOn.clearVoice`. From the source folder, the copy `scripts/get-deep-filter.sh` gets works too. It reads a file and writes a file, on this Mac, and uses no network.
package enum VoiceClear {
    /// Why no copy could be made, so the caller can tell it from a fault in what comes after.
    package struct Failure: LocalizedError {
        package let message: String
        package var errorDescription: String? { message }
    }

    package static let missing = "Clear voice isn't added. Add it in Settings, Add-ons."

    /// For tests: another program, or `.some(nil)` for none.
    package nonisolated(unsafe) static var programForTests: URL??

    /// For `swift run` and `swift test` from the source folder.
    package nonisolated(unsafe) static var tools: URL? = {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/tools/deep-filter")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }()

    /// Looked up each time: it can be added and removed while OpenCam is open.
    package static var program: URL? { programForTests ?? AddOns.program(AddOn.deepFilterPath, of: .clearVoice) ?? tools }
    /// This Mac has the program.
    package static var isHere: Bool { program != nil }

    /// What the program works at.
    static let rate = 48000.0
    /// The most noise it takes away, in dB. All of it sounds hollow.
    static let limit = 24
    /// A long take is cut in pieces, a few made at once. Each starts `overlap` early, so the program has settled where the piece is
    /// used, and it fades in over the last `fade` of the piece before it. The program follows the level of what it heard before:
    /// on a real take, 2 s early left the sound after a join up to 2 dB off while there is talking and 9 dB between words,
    /// 6 s early up to 0.2 and 0.8 dB, and 10 s was no better.
    static let pieceSeconds = 60.0, overlap = 6.0, fade = 0.5
    /// Silence after the sound: the program's result ends 30 ms early.
    private static let tail = 0.1

    /// Makes `target`: the voice in `source` without its noise, one channel, 24 bit, at the same rate and exactly as long.
    /// `source` is only read. Once stopped, the program ends at once and nothing is left.
    package static func clear(_ source: URL, to target: URL, stop: VoiceSound.Stop? = nil, pieceSeconds: Double = pieceSeconds) throws {
        // Before it is looked up, so it isn't removed in between.
        let done = AddOns.use(.clearVoice)
        defer { done() }
        guard let program else { throw Failure(message: missing) }
        // With a `stop`, only that ends it: the work may be shared with someone whose own task was cancelled.
        let stopped = { stop?.isStopped ?? Task.isCancelled }
        do {
            // One array all the way: an hour of sound is about 690 MB.
            var (x, fileRate) = try mono(source, stopped)
            let count = x.count
            x = try convert(x, from: fileRate, to: rate)
            var peak: Float = 0
            for v in x { peak = max(peak, abs(v)) }
            if peak > 0 {
                let gain = 0.5 / peak
                for i in x.indices { x[i] *= gain }
                x = try run(program, x, pieceSeconds, stopped)
                for i in x.indices { x[i] /= gain }
            }
            x = try convert(x, from: rate, to: fileRate)
            x += [Float](repeating: 0, count: max(0, count - x.count))
            x.removeLast(x.count - count)
            if stopped() { throw CancellationError() }
            let temp = target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".wav")
            do {
                try write(x[...], to: temp, rate: fileRate, bits: 24)
                try VoiceCleaner.place(temp, at: target)
            } catch {
                try? FileManager.default.removeItem(at: temp)
                throw error
            }
        } catch let error where !(error is CancellationError) && !(error is Failure) {
            throw Failure(message: error.localizedDescription)
        }
    }

    // MARK: The program

    /// The pieces of `count` samples: where each is used from, and where it is made from.
    static func pieces(_ count: Int, seconds: Double = pieceSeconds) -> [(from: Int, use: Range<Int>)] {
        let length = Int(seconds * rate), early = Int(overlap * rate)
        // A short rest goes with the piece before it.
        let n = max(1, Int((Double(count) / Double(length)).rounded(.down)))
        return (0..<n).map { i in
            let start = i * length
            return (max(0, start - early), start..<(i == n - 1 ? count : start + length))
        }
    }

    private static func run(_ program: URL, _ x: [Float], _ pieceSeconds: Double, _ stopped: () -> Bool) throws -> [Float] {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("OpenCam-clear-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let pieces = pieces(x.count, seconds: pieceSeconds), most = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 2))
        var out = [Float](repeating: 0, count: x.count)
        var waiting = Array(pieces.indices), running: [(piece: Int, process: Process)] = []
        // However this ends, no program is left running and the folder goes after it.
        defer {
            for r in running where r.process.isRunning { kill(r.process.processIdentifier, SIGKILL) }
            for r in running { r.process.waitUntilExit() }
        }
        while !waiting.isEmpty || !running.isEmpty {
            if stopped() { throw CancellationError() }
            while running.count < most, let i = waiting.first {
                waiting.removeFirst()
                let p = pieces[i], input = work.appendingPathComponent("\(i).wav"), made = work.appendingPathComponent("\(i)")
                try fm.createDirectory(at: made, withIntermediateDirectories: true)
                // The sound that follows, then silence at the end of the take.
                let end = p.use.upperBound + Int(tail * rate)
                try write(x[p.from..<min(end, x.count)] + [Float](repeating: 0, count: max(0, end - x.count)), to: input, rate: rate, bits: 16)
                let process = Process()
                process.executableURL = program
                process.arguments = ["-D", "-a", "\(limit)", "-o", made.path, input.path]
                process.currentDirectoryURL = work
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                process.qualityOfService = .userInitiated
                try process.run()
                running.append((i, process))
            }
            guard let done = running.firstIndex(where: { !$0.process.isRunning }) else { usleep(10_000); continue }
            let (i, process) = running.remove(at: done)
            guard process.terminationReason == .exit, process.terminationStatus == 0 else {
                throw Failure(message: "The noise remover stopped with an error (\(process.terminationStatus)).")
            }
            let p = pieces[i], made = work.appendingPathComponent("\(i)")
            guard let file = try fm.contentsOfDirectory(at: made, includingPropertiesForKeys: nil).first else {
                throw Failure(message: "The noise remover made no file.")
            }
            let (y, madeRate) = try mono(file, stopped)
            guard madeRate == rate, y.count >= p.use.upperBound - p.from else { throw Failure(message: "The noise remover's file is too short.") }
            try fm.removeItem(at: made)
            try fm.removeItem(at: work.appendingPathComponent("\(i).wav"))
            // Each piece adds its own share, so the order they end in makes no difference.
            let ramp = Int(fade * rate), last = i == pieces.count - 1
            for t in (i == 0 ? 0 : p.use.lowerBound - ramp)..<p.use.upperBound {
                var share: Float = 1
                if i > 0, t < p.use.lowerBound { share = Float(t - p.use.lowerBound + ramp) / Float(ramp) }
                if !last, t >= p.use.upperBound - ramp { share = 1 - Float(t - p.use.upperBound + ramp) / Float(ramp) }
                out[t] += y[t - p.from] * share
            }
        }
        return out
    }

    // MARK: Files

    /// All of a file's samples, its channels averaged, at its own rate.
    static func mono(_ url: URL, _ stopped: () -> Bool = { false }) throws -> (samples: [Float], rate: Double) {
        let input = try AVAudioFile(forReading: url), format = input.processingFormat, channels = Int(format.channelCount)
        let piece: AVAudioFrameCount = 1 << 16
        guard input.length > 0, channels > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: piece) else { throw CocoaError(.fileReadCorruptFile) }
        var x: [Float] = []
        x.reserveCapacity(Int(input.length))
        while input.framePosition < input.length {
            if stopped() { throw CancellationError() }
            try input.read(into: buffer, frameCount: min(piece, AVAudioFrameCount(input.length - input.framePosition)))
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            if channels == 1 {
                x += UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
            } else {
                for i in 0..<Int(buffer.frameLength) {
                    var sum: Float = 0
                    for c in 0..<channels { sum += data[c][i] }
                    x.append(sum / Float(channels))
                }
            }
        }
        guard x.count == Int(input.length) else { throw CocoaError(.fileReadCorruptFile) }
        return (x, format.sampleRate)
    }

    private static func buffer(_ x: ArraySlice<Float>, rate: Double) throws -> AVAudioPCMBuffer {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, x.count))),
              let data = buffer.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = AVAudioFrameCount(x.count)
        x.withUnsafeBufferPointer { if let from = $0.baseAddress { data.update(from: from, count: x.count) } }
        return buffer
    }

    private static func write(_ x: ArraySlice<Float>, to url: URL, rate: Double, bits: Int) throws {
        let file = try AVAudioFile(
            forWriting: url,
            settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                       AVLinearPCMBitDepthKey: bits, AVLinearPCMIsFloatKey: false],
            commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer(x, rate: rate))
    }

    /// The same sound at another rate. Unchanged when it is the same rate.
    private static func convert(_ x: [Float], from: Double, to: Double) throws -> [Float] {
        guard from != to, !x.isEmpty else { return x }
        let input = try buffer(x[...], rate: from)
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: to, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input.format, to: format),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(x.count) * to / from) + 4096) else { throw CocoaError(.fileReadCorruptFile) }
        var given = false, problem: NSError?
        converter.convert(to: output, error: &problem) { _, status in
            status.pointee = given ? .endOfStream : .haveData
            defer { given = true }
            return given ? nil : input
        }
        if let problem { throw problem }
        guard let data = output.floatChannelData?[0] else { throw CocoaError(.fileReadCorruptFile) }
        return Array(UnsafeBufferPointer(start: data, count: Int(output.frameLength)))
    }
}
