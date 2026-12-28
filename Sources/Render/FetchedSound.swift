import AVFoundation
import Document

/// Makes a sound from somewhere else ready to lay over a video: the part that is wanted, without silence around it, at an even loudness.
package enum FetchedSound {
    package static let loudness = -16.0
    struct Nothing: Error {}

    /// A wav with that part of another, and where in it it begins. Throws when there is nothing to hear.
    package static func cut(_ wav: URL, _ part: ClosedRange<Double>? = nil, to out: URL) throws -> (seconds: Double, from: Double) {
        let file = try AVAudioFile(forReading: wav), rate = file.processingFormat.sampleRate, channels = Int(file.processingFormat.channelCount)
        let from = AVAudioFramePosition(max(0, part?.lowerBound ?? 0) * rate), to = min(file.length, part.map { AVAudioFramePosition($0.upperBound * rate) } ?? file.length)
        guard to > from, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(to - from)) else { throw Nothing() }
        file.framePosition = from
        try file.read(into: buffer, frameCount: AVAudioFrameCount(to - from))
        guard let data = buffer.floatChannelData else { throw Nothing() }
        var all = (0..<channels).map { Array(UnsafeBufferPointer(start: data[$0], count: Int(buffer.frameLength))) }
        let mono = all.count == 1 ? all[0] : all[0].indices.map { i in all.reduce(Float(0)) { $0 + $1[i] } / Float(all.count) }
        let peak = mono.reduce(Float(0)) { max($0, abs($1)) }
        // 46 dB under its loudest is silence, whatever the sound is.
        guard peak > 0.0005, let first = mono.firstIndex(where: { abs($0) > peak * 0.005 }), let last = mono.lastIndex(where: { abs($0) > peak * 0.005 }) else { throw Nothing() }
        let a = max(0, first - Int(rate * 0.02)), b = min(mono.count, last + Int(rate * 0.06))
        let kept = Array(mono[a..<b]), now = VoiceCleaner.loudness(kept, rate), gain = now.map { Float(pow(10, min(36, loudness - $0) / 20)) } ?? Float(0.5) / peak
        let up = max(1, Int(rate * 0.005)), down = max(1, Int(rate * 0.03))
        for c in all.indices {
            var x = Array(all[c][a..<b])
            VoiceCleaner.limit(&x, gain: gain, ceiling: 0.89, rate)
            for i in 0..<min(up, x.count) { x[i] *= Float(i) / Float(up) }
            for i in 0..<min(down, x.count) { x[x.count - 1 - i] *= Float(i) / Float(down) }
            all[c] = x
        }
        guard let ready = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(b - a)), let to = ready.floatChannelData else { throw Nothing() }
        ready.frameLength = AVAudioFrameCount(b - a)
        for c in all.indices { for i in all[c].indices { to[c][i] = all[c][i] } }
        let writer = try AVAudioFile(forWriting: out, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
        try writer.write(from: ready)
        return (Double(b - a) / rate, Double(from) / rate + Double(a) / rate)
    }
}

package extension LayerCheck {
    /// How a sound sits against everything else that is heard there, in dB: 0 is as loud. nil: nothing of it is heard.
    struct Level: Sendable {
        package var sound: Double
        /// nil: it's silent there without it.
        package var against: Double?
    }

    static func level(_ id: String, _ t: Timeline, _ media: EditMedia) async throws -> Level? {
        var without = t
        without.layers = t.layers?.filter { $0.id != id }
        let pieces = media.pieces(t)
        guard let run = t.layerRuns(pieces).first(where: { $0.layer.id == id }) else { return nil }
        let a = try await samples(t, media, run.start, run.end), b = try await samples(without, media, run.start, run.end), n = min(a.count, b.count)
        guard !a.isEmpty else { return nil }
        // What is different is the sound itself.
        var own = 0.0, rest = 0.0
        for i in a.indices {
            let o = i < n ? Double(b[i]) : 0, d = Double(a[i]) - o
            own += d * d
            rest += o * o
        }
        func db(_ x: Double) -> Double { 10 * log10(x / Double(a.count)) }
        guard own / Double(a.count) > 1e-8 else { return nil }
        return .init(sound: db(own), against: rest / Double(a.count) > 1e-8 ? db(own) - db(rest) : nil)
    }

    private static func samples(_ t: Timeline, _ media: EditMedia, _ start: Double, _ end: Double) async throws -> [Float] {
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: true), tracks = try await built.asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { return [] }
        return try await BlockingRead.run { _ in
            let reader = try AVAssetReader(asset: built.asset)
            let out = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48000])
            out.audioMix = built.mix
            reader.add(out)
            reader.timeRange = CMTimeRange(start: EditMedia.time(start), end: EditMedia.time(end))
            guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
            var all: [Float] = []
            while let s = out.copyNextSampleBuffer() {
                guard let d = CMSampleBufferGetDataBuffer(s) else { continue }
                var x = [Float](repeating: 0, count: CMBlockBufferGetDataLength(d) / 4)
                x.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
                all += x
            }
            return all
        }
    }
}
