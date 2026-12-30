import AVFoundation
import Foundation

/// Command-line checks: `Recorder --selftest synthetic <dir>` (no camera needed), add `hold` to record until killed, `hold paused` to be paused after four seconds until then,
/// and `--selftest recover <dir>` to finish what that left, as the app does when it opens,
/// or `Recorder --selftest live <dir>` (real camera and mic: record 20, pause 5, record 20 with a 5 s mute).
/// `Recorder --selftest nocamera <dir>` records four seconds with the real recorder, no camera and a muted mic, as presenter mode does.
/// `Recorder --selftest monitors <dir>` records a camera and two monitors at once and counts what was lost: `MonitorCheck`.
/// `Recorder --selftest mics` lists the mics, what each is, and the one OpenCam would record with. It opens none.
package enum SelfTest {
    package static func run(_ args: [String]) -> Never {
        let i = args.firstIndex(of: "--selftest")!
        let rest = Array(args[(i + 1)...])
        let mode = rest.first ?? "synthetic"
        if mode == "mics" {
            // The app's own choices, which a command line doesn't read by itself.
            say(CaptureEngine.micReport(Bundle.main.bundleIdentifier == "local.recorder" ? UserDefaults.standard : UserDefaults(suiteName: "local.recorder") ?? .standard))
            exit(0)
        }
        let root = URL(fileURLWithPath: rest.count > 1 ? rest[1] : NSTemporaryDirectory())
        if mode == "live" { live(root) }
        if mode == "nocamera" { noCamera(root) }
        if mode == "recover" { recover(root) }
        if mode == "monitors" { MonitorCheck.run(root, Array(rest.dropFirst(2))) }
        synthetic(root, hold: rest.contains("hold"), paused: rest.contains("paused"))
    }

    private static func say(_ s: String) { FileHandle.standardOutput.write((s + "\n").data(using: .utf8)!) }

    private static func recover(_ root: URL) -> Never {
        Task {
            let found = await CutShort.find(in: root)
            for one in found {
                say("RECOVERED \(one.name) \(one.take.duration) s, \(one.take.segments.count) part(s), \(one.json?.lastPathComponent ?? "no take file")")
                one.note.done()
            }
            if found.isEmpty { say("NOTHING") }
            exit(0)
        }
        dispatchMain()
    }

    private static func synthetic(_ root: URL, hold: Bool, paused: Bool = false) -> Never {
        let files = try! CaptureEngine.newFiles(root: root, date: Date())
        let take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        take.onProblem = { say("PROBLEM \($0)") }
        let q = DispatchQueue(label: "selftest")
        let clock = CMClockGetHostTimeClock()
        let begin = clock.time
        let v = DispatchSource.makeTimerSource(queue: q), a = DispatchSource.makeTimerSource(queue: q)
        v.schedule(deadline: .now() + 0.1, repeating: 1.0 / 30)
        v.setEventHandler { if let sb = frame(clock.time) { take.appendVideo(sb) } }
        var sent = 0
        a.schedule(deadline: .now(), repeating: 0.02)
        a.setEventHandler {
            let due = Int((clock.time - begin).seconds * 48000)
            while sent + 512 <= due {
                let tone = (0..<512).map { Float(sin(Double(sent + $0) * 2 * .pi * 440 / 48000) * 0.25) }
                take.appendAudio(tone, channels: 1, pts: begin + CMTime(value: CMTimeValue(sent), timescale: 48000))
                sent += 512
            }
        }
        v.resume(); a.resume()
        say("FILE \(files.movie.path)")
        if hold {
            let note = try! LiveNote(LiveFacts(movie: "", startedAt: Date(), camera: "Made up", mic: "Made up", codec: "hevc", fps: 30), movie: files.movie, in: root)
            let session = TakeSession(
                info: .init(startedAt: Date(), movieFile: files.movie.lastPathComponent, wavFile: files.wav.lastPathComponent, width: 1280, height: 720, fps: 30,
                            codec: "hevc", droppedFrames: 0, camera: "Made up", mic: "Made up", sampleRate: 48000),
                script: nil, line: 0, muted: false)
            let writer = TakeFileWriter(files)
            if paused {
                Thread.sleep(forTimeInterval: 4.3)
                take.pause(at: clock.time)
                session.pause(at: take.seconds(at: clock.time))
                say("PAUSED at \(take.seconds(at: clock.time))")
            }
            while true {
                sleep(paused ? 1 : 5)
                writer.saveSoon(session.take(at: take.seconds(at: clock.time)))
                Disk.flush([files.movie, files.wav, note.url])
            }
        }
        func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }
        wait(4); take.pause(at: clock.time); say("paused at \(take.seconds(at: clock.time))")
        wait(2); take.resume(at: clock.time)
        wait(1.5); take.setMuted(true, at: clock.time); say("mute at \(take.seconds(at: clock.time))")
        wait(1); take.setMuted(false, at: clock.time); say("unmute at \(take.seconds(at: clock.time))")
        wait(1.5); take.pause(at: clock.time); wait(0.4)
        q.async {
            v.cancel(); a.cancel()
            take.finish { s in say("DONE duration=\(s.duration) dropped=\(s.dropped) problem=\(s.problem ?? "none")"); exit(s.problem == nil ? 0 : 1) }
        }
        dispatchMain()
    }

    private static var tick: UInt8 = 0
    private static func frame(_ pts: CMTime) -> CMSampleBuffer? {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, 3840, 2160, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        guard let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        tick &+= 3
        for p in 0..<2 {
            memset(CVPixelBufferGetBaseAddressOfPlane(pb, p), p == 0 ? Int32(tick) : 128,
                   CVPixelBufferGetBytesPerRowOfPlane(pb, p) * CVPixelBufferGetHeightOfPlane(pb, p))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])
        return sample(pb, pts)
    }

    static func sample(_ pb: CVPixelBuffer, _ pts: CMTime) -> CMSampleBuffer? {
        var fmt: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &fmt)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: fmt!, sampleTiming: &timing, sampleBufferOut: &sb)
        return sb
    }

    private final class Live: CaptureEngineDelegate {
        let engine = CaptureEngine()
        var log: FileHandle?
        func note(_ s: String) { say(s); log?.write((s + "\n").data(using: .utf8)!) }
        func engine(didUpdateAudioLevel peakDB: Float, rmsDB: Float) {}
        func engine(didUpdateVideoStats fps: Double, dropped: Int, width: Int, height: Int) { note("video \(width)x\(height) fps=\(fps) dropped=\(dropped)") }
        func engine(didChangeState state: EngineState) { note("state \(state) t=\(engine.currentTime)") }
        func engineDevicesChanged() { note("camera=\(engine.selectedVideoID ?? "-") of \(engine.videoDevices.map(\.name)) mic of \(engine.audioDevices.map(\.name)) format=\(engine.activeFormat?.label ?? "-") all=\(engine.formats.map(\.label))") }
        func engine(didTrySmaller from: FormatInfo, to: FormatInfo) { note("smaller \(to.label)") }
        func engine(didFinishTake r: TakeResult) { note("DONE \(r)"); exit(r.problem == nil ? 0 : 1) }
        func engine(didFail error: Error) { note("FAIL \(error.localizedDescription)") }
    }

    private static func live(_ root: URL) -> Never {
        let l = Live()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let logURL = root.appendingPathComponent("live.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        l.log = try? FileHandle(forWritingTo: logURL)
        l.engine.root = root
        l.engine.delegate = l
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        l.engine.prepare { cam, mic in
            l.note("permission camera=\(cam) mic=\(mic)")
            guard cam, mic else { exit(2) }
            l.engine.turnOn()
            after(5) {
                do { try l.engine.start(codec: .hevc) } catch { l.note("FAIL \(error.localizedDescription)"); exit(3) }
                after(8) { l.engine.setMuted(true); l.note("mute t=\(l.engine.currentTime)") }
                after(13) { l.engine.setMuted(false); l.note("unmute t=\(l.engine.currentTime)") }
                after(20) { l.engine.pause() }
                after(25) { l.engine.resume() }
                after(45) { l.engine.stop() }
            }
        }
        RunLoop.main.run()
        exit(0)
    }

    /// Only with no camera connected. The mic is muted from the start, so nothing that is said is saved.
    private static func noCamera(_ root: URL) -> Never {
        let l = Live()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        l.engine.root = root
        l.engine.delegate = l
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        l.engine.prepare { _, mic in
            guard mic else { l.note("No mic allowed"); exit(2) }
            guard l.engine.selectedVideoID == nil else { l.note("A camera is connected"); exit(4) }
            l.engine.setMuted(true)
            l.engine.turnOn()
            l.engine.goWithoutCamera(CGSize(width: 1920, height: 1080))
            after(3) {
                l.note("ready \(l.engine.isReady)")
                do { try l.engine.start(codec: .hevc) } catch { l.note("FAIL \(error.localizedDescription)"); exit(3) }
                after(4) { l.engine.stop() }
            }
        }
        RunLoop.main.run()
        exit(0)
    }
}
