import AVFoundation
import CoreGraphics
import Document
import Foundation

/// `Recorder --selftest monitors <dir> [seconds] [monitors] [camera fps]`: a camera and several monitors recorded at once, and how many pictures were lost.
/// The camera is made up (4K, a new noisy picture each time, the hardest there is to write). The monitors are the real ones when macOS has them and lets this program
/// record the screen, else made up the same way. Nothing is shown, and the files are taken away again.
enum MonitorCheck {
    private static func say(_ s: String) { FileHandle.standardOutput.write((s + "\n").data(using: .utf8)!) }

    static func run(_ root: URL, _ rest: [String]) -> Never {
        let seconds = rest.first.flatMap(Double.init) ?? 20, count = rest.dropFirst().first.flatMap(Int.init) ?? 2, fps = rest.dropFirst(2).first.flatMap(Double.init) ?? 30
        Task { @MainActor in
            do { exit(try await check(root, seconds, count, fps) ? 0 : 1) } catch { say("FAIL \(error.localizedDescription)"); exit(2) }
        }
        RunLoop.main.run()
        exit(0)
    }

    @MainActor private static func check(_ root: URL, _ seconds: Double, _ count: Int, _ fps: Double) async throws -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), found: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &found)
        let real = CGPreflightScreenCaptureAccess() && Int(found) >= count
        say(real ? "MONITORS \(count) real" : "MONITORS \(count) made up, 1920x1080 at 30 (macOS has \(found) awake)")
        let files = try CaptureEngine.newFiles(root: root, date: Date())
        let take = TakeWriter(files: files, codec: .hevc, fps: fps, channels: 1)
        take.onProblem = { say("PROBLEM \($0)") }
        let clock = CMClockGetHostTimeClock(), camera = DispatchQueue(label: "check.camera", qos: .userInteractive)
        let film = pool(3840, 2160), glass = pool(1920, 1080)
        var fed = 0
        let c = DispatchSource.makeTimerSource(flags: .strict, queue: camera)
        c.schedule(deadline: .now(), repeating: 1 / fps, leeway: .nanoseconds(0))
        c.setEventHandler { if let sb = SelfTest.sample(film[fed % film.count], clock.time) { take.appendVideo(sb); fed += 1 } }

        let screens = (0..<count).map { _ in ScreenCapture() }
        var feeds: [DispatchSourceTimer] = []
        for (n, s) in screens.enumerated() {
            if real { try await s.share(ids[n]) } else {
                let feed = DispatchSource.makeTimerSource(flags: .strict, queue: DispatchQueue(label: "check.monitor.\(n)", qos: .userInteractive))
                var i = n
                feed.schedule(deadline: .now(), repeating: 1.0 / 30, leeway: .nanoseconds(0))
                feed.setEventHandler { i += 1; let one = glass[i % glass.count]; s.onQueue { s.got(one) } }
                feed.resume()
                feeds.append(feed)
            }
        }
        c.resume()
        try await Task.sleep(for: .milliseconds(300))
        let urls = (0..<count).map { n in files.movie.deletingPathExtension().appendingPathExtension("check\(n).mov") }
        for (n, s) in screens.enumerated() {
            s.begin({ _ in urls[n] }) { CMTime(seconds: take.seconds(at: clock.time), preferredTimescale: 48000) }
        }
        try await Task.sleep(for: .seconds(seconds))
        let end = take.seconds(at: clock.time)
        c.cancel()
        feeds.forEach { $0.cancel() }
        let summary = await withCheckedContinuation { go in camera.async { take.finish { go.resume(returning: $0) } } }
        var fine = summary.problem == nil && summary.dropped == 0
        say("CAMERA \(summary.width)x\(summary.height) sent=\(fed) dropped=\(summary.dropped) problem=\(summary.problem ?? "none")")
        for (n, s) in screens.enumerated() {
            let why = await withCheckedContinuation { go in s.finish(at: end) { why, _ in go.resume(returning: why) } }
            s.stop()
            let t = try await times(urls[n]), gaps = zip(t.dropFirst(), t).map { $0 - $1 }
            say(String(format: "MONITOR %d pictures=%d of %d lost=%d longest gap=%.0f ms problem=%@", n + 1, t.count, Int(end * 30), s.lost, (gaps.max() ?? 0) * 1000, why ?? "none"))
            if why != nil || s.lost > 0 { fine = false }
        }
        for url in [files.movie, files.wav] + urls { try? FileManager.default.removeItem(at: url) }
        say(fine ? "OK nothing lost in \(Int(end)) s" : "LOST pictures")
        return fine
    }

    /// When each picture in the file is.
    private static func times(_ url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return [] }
        return try await BlockingRead.run { _ in
            let reader = try AVAssetReader(asset: asset), out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(out)
            reader.startReading()
            var all: [Double] = []
            while let sb = out.copyNextSampleBuffer() { if CMSampleBufferGetNumSamples(sb) > 0 { all.append(CMSampleBufferGetPresentationTimeStamp(sb).seconds) } }
            return all.sorted()
        }
    }

    /// Eight different noisy pictures.
    private static func pool(_ w: Int, _ h: Int) -> [CVPixelBuffer] {
        (0..<8).compactMap { n in
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
            guard let pb else { return nil }
            CVPixelBufferLockBaseAddress(pb, [])
            defer { CVPixelBufferUnlockBaseAddress(pb, []) }
            for p in 0..<2 {
                let bytes = CVPixelBufferGetBytesPerRowOfPlane(pb, p) * CVPixelBufferGetHeightOfPlane(pb, p)
                let at = CVPixelBufferGetBaseAddressOfPlane(pb, p)!.assumingMemoryBound(to: UInt64.self)
                var x = UInt64(n + 1) &* 0x9E37_79B9_7F4A_7C15
                for i in 0..<bytes / 8 { x ^= x << 13; x ^= x >> 7; x ^= x << 17; at[i] = (x & 0x3F3F_3F3F_3F3F_3F3F) &+ 0x5050_5050_5050_5050 }
            }
            return pb
        }
    }
}
