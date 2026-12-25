import AVFoundation
import Foundation

/// Someone else's voice in a take: a WAV of its own, on the take's timeline. What is said in a pause is left out, and anything missing is silence,
/// so it's as long as the take and lines up with the mic to the sample. Call from one queue. The file is there once there is sound.
package final class VoiceWriter {
    package let url: URL
    private let take: TakeWriter
    /// From the clock the sound came with to the take's.
    private let clock: (CMTime) -> CMTime
    private var file: WavFile?
    private var waiting: [(pts: CMTime, samples: [Float])] = []
    private(set) var problem: String?
    private var closed = false

    init(url: URL, take: TakeWriter, clock: @escaping (CMTime) -> CMTime = { $0 }) {
        self.url = url
        self.take = take
        self.clock = clock
    }

    /// Mono, 48 kHz.
    package func append(_ samples: [Float], pts: CMTime) {
        guard problem == nil, !closed, !samples.isEmpty else { return }
        let pts = clock(pts)
        guard take.hasStarted else {
            waiting.append((pts, samples))
            if waiting.count > 400 { waiting.removeFirst(100) }
            return
        }
        let held = waiting
        waiting = []
        for (pts, samples) in held + [(pts, samples)] { place(samples, pts) }
    }

    private func place(_ samples: [Float], _ pts: CMTime) {
        for part in take.kept(samples.count, from: pts) {
            do {
                let file = try file ?? WavFile(url: url, channels: 1)
                self.file = file
                var chunk = samples[part.from..<part.to]
                let gap = part.at - file.frames
                if gap > TakeWriter.slack { try silence(gap, in: file) } else if gap < -TakeWriter.slack { chunk = chunk.dropFirst(-gap) }
                if !chunk.isEmpty { try Array(chunk).withUnsafeBufferPointer { try file.append($0) } }
            } catch {
                problem = "Could not write the call's sound: \(error.localizedDescription)"
                return
            }
        }
    }

    private func silence(_ frames: Int, in file: WavFile) throws {
        var left = frames
        while left > 0 {
            let n = min(left, 48_000)
            try [Float](repeating: 0, count: n).withUnsafeBufferPointer { try file.append($0) }
            left -= n
        }
    }

    /// Closes it, as long as the take. What went wrong, if anything. Nothing recorded is no file.
    package func finish(at end: Double) -> String? {
        guard !closed else { return problem }
        closed = true
        guard let file else { return problem }
        do {
            if problem == nil { try silence(Int((end * TakeWriter.rate).rounded()) - file.frames, in: file) }
            try file.close()
        } catch { problem = problem ?? "The call's sound did not close: \(error.localizedDescription)" }
        return problem
    }

    /// One channel of 48 kHz floats from any sound macOS hands over in that rate. nil: it's something else.
    package static func mono(_ sb: CMSampleBuffer) -> [Float]? {
        guard let fmt = CMSampleBufferGetFormatDescription(sb), let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee,
              asbd.mFormatID == kAudioFormatLinearPCM, asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0, asbd.mBitsPerChannel == 32,
              asbd.mSampleRate == TakeWriter.rate else { return nil }
        return try? sb.withAudioBufferList { list, _ in
            let frames = CMSampleBufferGetNumSamples(sb), apart = asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
            var out = [Float](repeating: 0, count: frames), channels = 0
            for buffer in list {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let n = apart ? 1 : max(1, Int(buffer.mNumberChannels))
                guard Int(buffer.mDataByteSize) >= frames * n * 4 else { continue }
                for c in 0..<n { for i in 0..<frames { out[i] += data[i * n + c] } }
                channels += n
            }
            return channels > 1 ? out.map { $0 / Float(channels) } : out
        }
    }
}
