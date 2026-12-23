import AVFoundation
import Document
import Speech

/// Where what was listened to is in the recording. Nothing is listened to while paused, so the two drift apart.
struct HeardTimes {
    private var anchors: [(heard: Double, file: Double)] = []
    private(set) var heard = 0.0

    /// The next `seconds` of sound start at `file` in the recording.
    mutating func add(_ seconds: Double, at file: Double) {
        if abs(inFile(heard) - file) > 0.15 || anchors.isEmpty { anchors.append((heard, max(0, file))) }
        heard += seconds
    }

    func inFile(_ t: Double) -> Double {
        guard let a = anchors.last(where: { $0.heard <= t + 0.001 }) ?? anchors.first else { return t }
        return max(0, a.file + t - a.heard)
    }
}

/// Words as they are said, on this Mac. Does nothing where Apple's speech model is missing: it never downloads it.
package final class LiveWords: @unchecked Sendable {
    /// The time in the recording now, or nil while nothing is being recorded. Any thread.
    private let time: () -> Double?
    private let lock = NSLock()
    private var feed: ((AVAudioPCMBuffer) -> Void)?
    private var end: (() -> Void)?
    private var times = HeardTimes()
    private var number = 0

    package init(time: @escaping () -> Double?) { self.time = time }

    /// A new take. `words` gets everything heard in it so far, on the main thread.
    package func start(_ words: @escaping ([Word]) -> Void) {
        stop()
        let mine = lock.withLock { times = HeardTimes(); return number }
        guard #available(macOS 26, *) else { return }
        Task { await self.listen(mine, words) }
    }

    package func stop() {
        let old = lock.withLock { () -> (() -> Void)? in
            number += 1
            defer { (feed, end) = (nil, nil) }
            return end
        }
        old?()
    }

    /// Mic sound, 32-bit float. Any thread.
    package func append(_ sample: CMSampleBuffer) {
        guard lock.withLock({ feed != nil }), let now = time(), let buffer = Self.mono(sample) else { return }
        append(buffer, at: now - Double(buffer.frameLength) / buffer.format.sampleRate)
    }

    func append(_ buffer: AVAudioPCMBuffer, at file: Double) {
        lock.withLock {
            guard let feed else { return }
            times.add(Double(buffer.frameLength) / buffer.format.sampleRate, at: file)
            feed(buffer)
        }
    }

    var listening: Bool { lock.withLock { feed != nil } }

    @available(macOS 26, *)
    private func listen(_ mine: Int, _ show: @escaping ([Word]) -> Void) async {
        guard await Transcriber.ready(.apple) == .yes,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { return }
        let module = SpeechTranscriber(
            locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.audioTimeRange])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else { return }
        let analyzer = SpeechAnalyzer(modules: [module])
        await WordsToGetRight.give(analyzer)
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let job = AIActivity("Live words", tool: "Apple Speech")
        do { try await analyzer.start(inputSequence: stream) } catch { job.finish(error.localizedDescription, failed: true); return }

        var converter: AVAudioConverter?
        let current = lock.withLock { () -> Bool in
            guard number == mine else { return false }
            feed = { buffer in
                if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
                if let converter, let out = Self.convert(buffer, converter) { input.yield(AnalyzerInput(buffer: out)) }
            }
            end = {
                job.finish()
                input.finish()
                Task { await analyzer.cancelAndFinishNow() }
            }
            return true
        }
        guard current else { return await analyzer.cancelAndFinishNow() }

        var sure: [Word] = []
        do {
            for try await result in module.results {
                var words: [Word] = []
                for run in result.text.runs {
                    guard let range = run.audioTimeRange else { continue }
                    words += Transcript.split(String(result.text[run.range].characters), start: range.start.seconds, end: range.end.seconds)
                }
                let heard = lock.withLock { words.map { Word(text: $0.text, start: times.inFile($0.start), end: times.inFile($0.end)) } }
                let all = sure + heard
                if result.isFinal { sure = all }
                let tidy = Transcript.tidy(all)
                DispatchQueue.main.async { if self.lock.withLock({ self.number == mine }) { show(tidy) } }
            }
        } catch { job.finish(error.localizedDescription, failed: true) }
        job.finish()
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, _ converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let room = Double(buffer.frameLength) * converter.outputFormat.sampleRate / buffer.format.sampleRate + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: AVAudioFrameCount(room)) else { return nil }
        var given = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        return error == nil && out.frameLength > 0 ? out : nil
    }

    private static func mono(_ sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let description = CMSampleBufferGetFormatDescription(sample),
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              basic.mFormatID == kAudioFormatLinearPCM, basic.mBitsPerChannel == 32, basic.mChannelsPerFrame > 0,
              let block = CMSampleBufferGetDataBuffer(sample),
              let format = AVAudioFormat(standardFormatWithSampleRate: basic.mSampleRate, channels: 1) else { return nil }
        let channels = Int(basic.mChannelsPerFrame), count = CMBlockBufferGetDataLength(block) / 4
        var samples = [Float](repeating: 0, count: count)
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 4, destination: &samples)
        let frames = count / channels
        guard frames > 0, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let to = out.floatChannelData?[0] else { return nil }
        out.frameLength = AVAudioFrameCount(frames)
        for f in 0..<frames {
            var sum: Float = 0
            for c in 0..<channels { sum += samples[f * channels + c] }
            to[f] = sum / Float(channels)
        }
        return out
    }
}
