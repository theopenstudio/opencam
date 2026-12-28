import Document
import Accelerate
import AVFoundation

/// Finds where two recordings of the same sound meet, by how loud they are from moment to moment.
package enum LineUp {
    package static let rate = 1000.0

    /// How loud it is in every thousandth of a second. Reads the file, plays nothing.
    package static func loudness(of url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        return try await BlockingRead.run { check in
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: 8000,
            ])
            reader.add(output)
            guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
            var out: [Float] = [], sum: Float = 0, count = 0, last: Float = 0
            while let sample = output.copyNextSampleBuffer() {
                try check()
                guard let data = CMSampleBufferGetDataBuffer(sample) else { continue }
                let at = Int((CMSampleBufferGetPresentationTimeStamp(sample).seconds * rate).rounded())
                if at > out.count + 10 { out += [Float](repeating: 0, count: at - out.count) }  // starts late
                var values = [Float](repeating: 0, count: CMBlockBufferGetDataLength(data) / 4)
                values.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
                for v in values {
                    sum += (v - last * 0.9) * (v - last * 0.9)  // without the rumble
                    last = v
                    count += 1
                    if count == 8 { out.append((sum / 8).squareRoot()); sum = 0; count = 0 }
                }
            }
            if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
            return out
        }
    }

    /// Seconds to add to a time in `a` to get the same moment in `b`. nil: they don't sound like the same thing.
    package static func offset(_ a: [Float], _ b: [Float]) -> Double? {
        guard let m = match(a, b), m.sure > 12, m.alike > 0.2, m.sure > m.next * 1.2 else { return nil }
        return Double(fine(a, b, near: m.lag * step)) / rate
    }

    /// A stretch of `a` with no pause in it, and where it is in `b`.
    package struct Piece: Equatable {
        package let start: Double, end: Double
        /// Seconds to add to a time in `a`. nil: it wasn't found.
        package let offset: Double?
        /// Found by its own sound alone, and in order.
        package let sure: Bool

        package init(start: Double, end: Double, offset: Double?, sure: Bool) {
            self.start = start
            self.end = end
            self.offset = offset
            self.sure = sure
        }
    }

    /// `a` was paused at `pauses`, and `b` kept running. Each stretch is found by itself.
    package static func pieces(_ a: [Float], _ b: [Float], pauses: [Double]) -> [Piece] {
        let length = Double(a.count) / rate
        let points = [0] + pauses.filter { $0 > 0.05 && $0 < length - 0.05 }.sorted() + [length]
        let spans = zip(points, points.dropFirst()).map { (start: $0, end: $1, part: Array(a[min(a.count, Int($0 * rate))..<min(a.count, Int($1 * rate))])) }
        var found: [Double?] = spans.map { s in offset(s.part, b).map { $0 - s.start } }
        // A pause only ever moves what follows it later. One that breaks that needs a look.
        var sure = found.map { $0 != nil }
        for i in found.indices {
            guard let one = found[i] else { continue }
            let before = found[..<i].compactMap { $0 }.last, after = found[(i + 1)...].compactMap { $0 }.first
            if let before, let after, before <= after + 0.05, one < before - 0.05 || one > after + 0.05 { sure[i] = false }
        }
        // Too short to be sure about: between its neighbors.
        for i in found.indices where found[i] == nil {
            let s = spans[i]
            let before = found.indices.filter { $0 < i && sure[$0] }.last.flatMap { found[$0] }, after = found.indices.first { $0 > i && sure[$0] }.flatMap { found[$0] }
            if let before, let after {
                guard before <= after + 0.05 else { continue }
                if after - before < 0.05 { found[i] = before; continue }
            }
            guard before != nil || after != nil else { continue }
            let from = before.map { Int((($0 + s.start) * rate).rounded()) / step - 2 }, to = after.map { Int((($0 + s.start) * rate).rounded()) / step + 2 }
            guard let m = match(s.part, b, from: from, to: to), m.alike > 0.4, m.sure > 6, m.sure > m.next * 1.2 else { continue }
            found[i] = Double(fine(s.part, b, near: m.lag * step)) / rate - s.start
        }
        return spans.indices.map { Piece(start: spans[$0].start, end: spans[$0].end, offset: found[$0], sure: sure[$0]) }
    }

    /// When somebody clapped: the sharpest jump in loudness in the first two minutes of the stretch. nil: nothing is heard.
    package static func clap(_ v: [Float], from: Double = 0, to: Double = .infinity) -> Double? {
        let a = max(60, Int(from * rate)), b = min(v.count, Int(min(to, from + 120) * rate))
        guard b > a else { return nil }
        var best = (at: 0, jump: Float(0))
        for i in a..<b {
            let before = v[i - 60..<i - 5].max() ?? 0
            if v[i] - before > best.jump { best = (i, v[i] - before) }
        }
        return best.jump > 0.01 ? Double(best.at) / rate : nil
    }

    private static let step = 10

    /// The best lag, in steps, and how good the next best one is.
    private static func match(_ a: [Float], _ b: [Float], from: Int? = nil, to: Int? = nil) -> (lag: Int, sure: Double, alike: Double, next: Double)? {
        let x = shape(a, step), y = shape(b, step)
        let shorter = min(x.count, y.count)
        guard shorter >= 200 else { return nil }  // 2 seconds
        let n = vDSP_Length(Int(log2(Double(x.count + y.count)).rounded(.up))), size = 1 << Int(n)
        let both = correlate(x, y, log2: n)
        let ex = running(x), ey = running(y), least = min(500, shorter / 2)
        /// How sure, for y running `lag` ahead of x.
        func score(_ lag: Int) -> (sure: Double, alike: Double) {
            let from = max(0, -lag), to = min(x.count, y.count - lag), overlap = to - from
            guard overlap >= least else { return (0, 0) }
            let power = (ex[to] - ex[from]) * (ey[to + lag] - ey[from + lag])
            guard power > 0 else { return (0, 0) }
            let alike = Double(both[lag >= 0 ? lag : lag + size]) / power.squareRoot()
            return (alike * Double(overlap).squareRoot(), alike)
        }
        let low = max(-(x.count - least), from ?? .min), high = min(y.count - least, to ?? .max)
        guard low <= high else { return nil }
        var best = (lag: low, sure: 0.0)
        for lag in low...high {
            let s = score(lag).sure
            if s > best.sure { best = (lag, s) }
        }
        var next = 0.0
        for lag in low...high where abs(lag - best.lag) > 50 { next = max(next, score(lag).sure) }
        return (best.lag, best.sure, score(best.lag).alike, next)
    }

    /// To a thousandth of a second, from the minute in the middle of what they share.
    private static func fine(_ a: [Float], _ b: [Float], near lag: Int) -> Int {
        let from = max(0, -lag) + 40, to = min(a.count, b.count - lag) - 40
        guard to - from > 500 else { return lag }
        let length = min(60_000, to - from), start = from + (to - from - length) / 2
        func part(_ v: [Float], _ start: Int) -> [Float] {
            var p = v[start..<start + length].map { logf($0 + 0.0005) }
            let mean = vDSP.mean(p)
            p = p.map { $0 - mean }
            return p
        }
        let x = part(a, start)
        var best = (lag: lag, value: -Float.infinity)
        for l in lag - 30...lag + 30 {
            let y = part(b, start + l), power = (vDSP.sumOfSquares(x) * vDSP.sumOfSquares(y)).squareRoot()
            let v = vDSP.dot(x, y) / max(power, 1e-9)
            if v > best.value { best = (l, v) }
        }
        return best.lag
    }

    /// Louder or quieter than it was around then.
    private static func shape(_ v: [Float], _ step: Int) -> [Float] {
        let n = v.count / step
        guard n > 0 else { return [] }
        let peak = max(v.max() ?? 0, 1e-6)
        var logs = [Float](repeating: 0, count: n)
        for i in 0..<n {
            var sum: Float = 0
            for j in i * step..<(i + 1) * step { sum += v[j] * v[j] }
            logs[i] = logf((sum / Float(step)).squareRoot() / peak + 0.003)
        }
        var total: [Double] = [0]
        total.reserveCapacity(n + 1)
        for l in logs { total.append(total.last! + Double(l)) }
        return (0..<n).map { i in
            let a = max(0, i - 50), b = min(n, i + 51)
            return logs[i] - Float((total[b] - total[a]) / Double(b - a))
        }
    }

    private static func running(_ v: [Float]) -> [Double] {
        var out: [Double] = [0]
        out.reserveCapacity(v.count + 1)
        for x in v { out.append(out.last! + Double(x) * Double(x)) }
        return out
    }

    /// For each lag, the sum of x[i] * y[i + lag].
    private static func correlate(_ x: [Float], _ y: [Float], log2 n: vDSP_Length) -> [Float] {
        let size = 1 << Int(n)
        guard let setup = vDSP_create_fftsetup(n, FFTRadix(kFFTRadix2)) else { return [Float](repeating: 0, count: size) }
        defer { vDSP_destroy_fftsetup(setup) }
        func transform(_ v: [Float], _ i: [Float], _ way: FFTDirection) -> (re: [Float], im: [Float]) {
            var re = v + [Float](repeating: 0, count: size - v.count), im = i
            re.withUnsafeMutableBufferPointer { r in
                im.withUnsafeMutableBufferPointer { i in
                    var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    vDSP_fft_zip(setup, &s, 1, n, way)
                }
            }
            return (re, im)
        }
        let zero = [Float](repeating: 0, count: size)
        let a = transform(x, zero, FFTDirection(FFT_FORWARD)), b = transform(y, zero, FFTDirection(FFT_FORWARD))
        var re = zero, im = zero
        for i in 0..<size {
            re[i] = a.re[i] * b.re[i] + a.im[i] * b.im[i]
            im[i] = a.re[i] * b.im[i] - a.im[i] * b.re[i]
        }
        return transform(re, im, FFTDirection(FFT_INVERSE)).re.map { $0 / Float(size) }
    }
}
