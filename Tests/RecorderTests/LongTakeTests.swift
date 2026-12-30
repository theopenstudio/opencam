import AVFoundation
import XCTest
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder

/// What keeps a recording whole when nobody touches it: a long pause, a device that goes away, another clock, sleep, a full disk and a crash.
/// Real files, made-up times. No camera is opened and nothing is played.
final class LongTakeTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")
    private let base = CMTime(seconds: 1000, preferredTimescale: 48_000)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("long-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func at(_ s: Double) -> CMTime { base + CMTime(seconds: s, preferredTimescale: 48_000) }

    private func frame(_ s: Double) -> CMSampleBuffer {
        var pb: CVPixelBuffer?, fmt: CMVideoFormatDescription?, sb: CMSampleBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb!, formatDescriptionOut: &fmt)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: at(s), decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb!, formatDescription: fmt!, sampleTiming: &timing, sampleBufferOut: &sb)
        return sb!
    }

    /// A burst at 0.25 of each second, the same for everybody who hears it.
    private func sound(_ from: Int, _ n: Int) -> [Float] {
        (from..<from + n).map { i in
            let at = i % 48_000
            return at >= 12_000 && at < 21_600 ? 0.5 * Float(sin(Double(i) * 0.0654)) : 0
        }
    }

    private func samples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    private func starts(_ x: [Float], _ second: Int) -> Int? {
        let from = second * 48_000, to = min(x.count, from + 48_000)
        return from < to ? x[from..<to].firstIndex { abs($0) > 0.05 } : nil
    }

    private func finish(_ take: TakeWriter) async -> TakeWriter.Summary { await withCheckedContinuation { c in take.finish { c.resume(returning: $0) } } }

    // MARK: A long pause

    /// Three hours of pause after 3 seconds. Ana is there all the time, Ben leaves in the pause and Cleo comes in it.
    func testALongPauseWithGuestsComingAndGoingKeepsEveryVoiceInPlace() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date()), pause = 3 * 3600
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let ana = VoiceWriter(url: Guest.voiceURL(for: files.movie, 1), take: main), ben = VoiceWriter(url: Guest.voiceURL(for: files.movie, 2), take: main)
        let cleo = VoiceWriter(url: Guest.voiceURL(for: files.movie, 3), take: main)
        /// One picture and its sound, `i` thirtieths from the start, on the clock that runs on through the pause.
        func one(_ i: Int, _ who: [VoiceWriter]) {
            let from = i * 1600, pts = base + CMTime(value: CMTimeValue(from), timescale: 48_000)
            main.appendVideo(frame(Double(i) / 30))
            main.appendAudio(sound(from, 1600), channels: 1, pts: pts)
            for voice in who { voice.append(sound(from, 1600), pts: pts) }
            usleep(5000)
        }
        for i in 0..<90 { one(i, [ana, ben]) }
        main.pause(at: at(3))
        // They talk on in the pause, and people come and go. None of it is recorded.
        for i in 90..<120 { one(i, [ana, ben]) }
        for i in (30 * pause)..<(30 * pause + 60) { one(i, [ana, cleo]) }
        let on = pause + 2
        main.resume(at: at(Double(on)))
        for i in (30 * on)..<(30 * on + 120) { one(i, [ana, cleo]) }
        main.pause(at: at(Double(on + 4)))
        let done = await finish(main)
        XCTAssertNil(done.problem)
        XCTAssertEqual(done.duration, 7, accuracy: 0.1, "Three hours are not in it")
        for voice in [ana, ben, cleo] { XCTAssertNil(voice.finish(at: done.duration)) }
        let mine = try samples(files.wav), theirs = try (1...3).map { try samples(Guest.voiceURL(for: files.movie, $0)) }
        for second in 0..<7 {
            let me = try XCTUnwrap(starts(mine, second), "Second \(second)")
            XCTAssertEqual(me, second * 48_000 + 12_000, accuracy: 1600)
            for (n, voice) in theirs.enumerated() {
                let there = n == 0 || (n == 1) == (second < 3), here = starts(voice, second)
                if there { XCTAssertEqual(try XCTUnwrap(here, "\(n) in second \(second)"), me, accuracy: 240, "Within 5 ms, voice \(n), second \(second)") } else {
                    XCTAssertNil(here, "Voice \(n) was not there in second \(second)")
                }
            }
        }
    }

    /// The guests' own recordings. Each part is lined up by the Mac's clock as it reads after the pause, so clocks that run apart in it don't matter.
    @MainActor func testTheirOwnRecordingsLineUpAfterALongPause() throws {
        let folder = dir.appendingPathComponent("page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let call = CallModel(), take = "REC_20261229_205951", movie = dir.appendingPathComponent(take + ".mov"), pause = 3 * 3600.0
        call.onStarted = { call.join(take, movie: movie, recordingAt: 0) }
        call.open(try XCTUnwrap(CallPage(files: folder)))
        call.tick((host: 5000.5, file: 0.5))
        call.partEnded(at: 60)
        // In the pause the camera's clock ran 0.4 s behind the Mac's.
        call.partStarted(take, at: 60)
        call.tick((host: 5061.4 + pause, file: 61))
        call.takeFinished(take, length: 100, thrown: false)
        let parts = call.parts(of: take)
        XCTAssertEqual(parts, [PartClock(part: 0, start: 0, end: 60, clock: 5000), PartClock(part: 1, start: 60, end: 100, clock: 5000.4 + pause)])
        /// The moment at take time 70 in somebody's second part, as their own file has it.
        func there(_ at: Double, _ part: Int) throws -> Double {
            let place = try XCTUnwrap(GuestLineUp.places(parts, [(part, 0, at, 50)]).first)
            XCTAssertLessThanOrEqual(place.start, 70)
            return at + 70 + place.offset
        }
        // Ana was there before it, Cleo came in the pause, and Dan 5 seconds after it. The same moment, whenever each began.
        for began in [5060.4, 5060.55, 5065.4] { XCTAssertEqual(try there(began + pause, 1), 5070.4 + pause, accuracy: 1e-6) }
        // Ben left in the pause: only the first part.
        XCTAssertEqual(GuestLineUp.places(parts, [(0, 0, 5000.2, 59)]).map(\.part), [0])
        call.leave()
    }

    // MARK: A crash

    /// Killed in a pause, with guests: the take, and the voice of the call, are put together the next time.
    @MainActor func testATakeOfARoomThatWasCutShortIsFinishedLater() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1), ana = VoiceWriter(url: Guest.voiceURL(for: files.movie), take: main)
        for i in 0..<120 {
            let pts = base + CMTime(value: CMTimeValue(i * 1600), timescale: 48_000)
            main.appendVideo(frame(Double(i) / 30))
            main.appendAudio(sound(i * 1600, 1600), channels: 1, pts: pts)
            ana.append(sound(i * 1600, 1600), pts: pts)
            usleep(8000)
        }
        main.pause(at: at(4))
        // Nothing closes them. What is on the disk now is all there is.
        try await Task.sleep(for: .milliseconds(700))
        let copy = dir.appendingPathComponent("after")
        try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        for name in try FileManager.default.contentsOfDirectory(atPath: files.folder.path) where !name.hasPrefix("after") {
            try FileManager.default.copyItem(at: files.folder.appendingPathComponent(name), to: copy.appendingPathComponent(name))
        }
        let movie = copy.appendingPathComponent(files.movie.lastPathComponent), voice = Guest.voiceURL(for: movie)
        WavFile.mend(voice)
        let length = try await AVURLAsset(url: movie).load(.duration).seconds
        XCTAssertGreaterThan(length, 3, "All but the last piece")
        XCTAssertGreaterThan(Double(try samples(voice).count) / 48_000, length - 0.5)
        XCTAssertTrue(try Guest.attach(to: movie, length: length, marks: []))
        XCTAssertEqual(try Edit.load(for: movie).timeline?.guests?.count, 1)
        _ = await finish(main)
        _ = ana.finish(at: 4)
    }

    // MARK: Nothing comes any more

    /// Neither picture nor sound from 2 to 6 seconds, and then both again: one file, everything where it belongs.
    func testATakeGoesOnWithNothingComing() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date()), take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        for i in 0..<240 {
            let t = Double(i) / 30
            if t < 2 || t >= 6 {
                take.appendVideo(frame(t))
                take.appendAudio(sound(i * 1600, 1600), channels: 1, pts: at(t))
            } else if i % 6 == 0 { take.carry(to: at(t)) }
            usleep(4000)
        }
        take.pause(at: at(8))
        let done = await finish(take)
        XCTAssertNil(done.problem)
        XCTAssertEqual(done.duration, 8, accuracy: 0.1)
        let mine = try samples(files.wav)
        for second in [0, 1, 6, 7] { XCTAssertEqual(try XCTUnwrap(starts(mine, second)), second * 48_000 + 12_000, accuracy: 1600, "Second \(second)") }
        for second in 2..<6 { XCTAssertNil(starts(mine, second), "Silence in second \(second)") }
        let asset = AVURLAsset(url: files.movie)
        for type in [AVMediaType.video, .audio] {
            let track = try await asset.loadTracks(withMediaType: type).first
            let range = try await XCTUnwrap(track).load(.timeRange)
            XCTAssertEqual(range.end.seconds, 8, accuracy: 0.1, type.rawValue)
        }
    }

    // MARK: The clock

    private final class Hand { var t: Double; let id = NSObject(); init(_ t: Double) { self.t = t } }
    private func source(_ h: Hand) -> TakeClock.Source {
        .init(id: h.id, now: { CMTime(seconds: h.t, preferredTimescale: 1_000_000) }, convert: { t, _ in t })
    }

    func testTheClockIsLeftAloneWhileItIsTheSame() {
        let host = Hand(100), mic = Hand(5000), clock = TakeClock(host: source(host)) { self.source(mic) }
        XCTAssertEqual(clock.now.seconds, 5000, "Between takes it is the session's")
        clock.begin()
        for _ in 0..<50 { host.t += 0.4; mic.t += 0.4001 }
        XCTAssertEqual(clock.now.seconds, mic.t, accuracy: 1e-6)
        XCTAssertEqual(clock.take(CMTime(seconds: mic.t - 0.03, preferredTimescale: 1_000_000)).seconds, mic.t - 0.03, accuracy: 1e-6)
        XCTAssertFalse(clock.isBridged)
    }

    func testAnotherClockGoesOnWhereTheFirstOneWas() {
        let host = Hand(100), mic = Hand(5000), other = Hand(17)
        var now = mic
        let clock = TakeClock(host: source(host)) { self.source(now) }
        clock.begin()
        for _ in 0..<10 { host.t += 1; mic.t += 1; _ = clock.now }
        now = other
        host.t += 1
        other.t += 1
        XCTAssertEqual(clock.now.seconds, 5011, accuracy: 0.001)
        XCTAssertTrue(clock.isBridged)
        host.t += 2
        other.t += 2
        XCTAssertEqual(clock.now.seconds, 5013, accuracy: 0.001)
        XCTAssertEqual(clock.take(CMTime(seconds: other.t - 0.05, preferredTimescale: 1_000_000)).seconds, 5012.95, accuracy: 0.001)
    }

    func testAClockThatStandsStillIsReplacedByTheMacs() {
        let host = Hand(100), mic = Hand(5000), clock = TakeClock(host: source(host)) { self.source(mic) }
        clock.begin()
        for _ in 0..<5 { host.t += 1; mic.t += 1; _ = clock.now }
        for n in 1...5 {
            host.t += 1
            XCTAssertEqual(clock.now.seconds, 5005 + Double(n), accuracy: 0.001, "It goes on")
        }
    }

    // MARK: The devices

    private let cam = DeviceInfo(id: "c1", name: "Desk Camera"), mic = DeviceInfo(id: "m1", name: "Desk Mic"), laptop = DeviceInfo(id: "m2", name: "MacBook Mic")

    func testTheCameraGoesAndComesBack() {
        var d = TakeDevices(camera: cam, mic: mic, connected: [cam, mic, laptop])
        func now(_ cameras: [DeviceInfo], gone: String? = nil) -> [TakeDevices.Step] { d.update(cameras: cameras, mics: [mic, laptop], gone: gone) { $0.first?.id } }
        XCTAssertEqual(now([cam]), [])
        XCTAssertNil(d.words)
        XCTAssertEqual(now([cam], gone: "c1"), [.cameraAway], "macOS can still list it")
        XCTAssertEqual(now([]), [], "Once")
        XCTAssertEqual(d.words, "The camera was unplugged. The recording goes on with its last picture. Plug it in again, and it comes back by itself.")
        // Another camera doesn't take its place.
        XCTAssertEqual(now([DeviceInfo(id: "c9", name: "Phone")]), [])
        // At another plug it has another id.
        XCTAssertEqual(now([DeviceInfo(id: "c2", name: "Desk Camera")]), [.cameraBack("c2")])
        XCTAssertNil(d.words)
    }

    func testTheMicGoesAnotherOneHelpsAndItComesBack() {
        var d = TakeDevices(camera: cam, mic: mic, connected: [cam, mic, laptop])
        func now(_ mics: [DeviceInfo]) -> [TakeDevices.Step] { d.update(cameras: [cam], mics: mics) { $0.first?.id } }
        XCTAssertEqual(now([laptop]), [.micAway(to: "m2")])
        XCTAssertEqual(d.words, "The mic was unplugged. The recording goes on with MacBook Mic. Plug it in again, and it comes back by itself.")
        XCTAssertEqual(now([]), [.micAway(to: nil)], "That one too")
        XCTAssertTrue(d.words?.contains("without your voice") == true)
        XCTAssertEqual(now([]), [])
        XCTAssertEqual(now([mic, laptop]), [.micBack("m1")])
        XCTAssertNil(d.words)
    }

    func testTwoOfTheSameKindAreNotMixedUp() {
        let twin = DeviceInfo(id: "m9", name: "Desk Mic")
        var d = TakeDevices(camera: nil, mic: mic, connected: [mic, twin])
        XCTAssertEqual(d.update(cameras: [], mics: [twin]) { $0.first?.id }, [.micAway(to: "m9")], "The other one helps out, and it is said")
        XCTAssertTrue(d.micAway)
    }

    // MARK: Sleep and the disk

    func testAfterSleep() {
        let began = Date()
        func next(_ minutes: Double, waited: Double = 0, ready: Bool = true, locked: Bool = false, paused: Bool = false, room: Bool = false, there: Bool = true) -> AfterSleep.Next {
            AfterSleep(at: began, camera: cam, mic: mic, paused: paused, inRoom: room)
                .next(now: began.addingTimeInterval(minutes * 60), waited: waited, ready: ready, locked: locked, cameras: there ? [cam] : [], mics: [mic])
        }
        XCTAssertEqual(next(1), .goOn)
        XCTAssertEqual(next(1, ready: false), .wait, "Not saved yet")
        XCTAssertEqual(next(1, locked: true), .wait, "Nobody could see that it records")
        XCTAssertEqual(next(1, there: false), .wait, "The camera can take some seconds")
        XCTAssertEqual(next(1, waited: 21, there: false), .ask)
        XCTAssertEqual(next(31), .ask, "Long gone")
        XCTAssertEqual(next(1, paused: true), .ask)
        XCTAssertEqual(next(1, room: true), .ask)
    }

    func testTheDiskWarnsEarly() {
        let gb: Int64 = 1_000_000_000
        // 6 GB in 10 minutes, and 11 GB free: 9 until the 2 GB that are kept.
        XCTAssertEqual(AppModel.minutesLeft(free: 11 * gb, size: 6 * gb, seconds: 600), 15)
        XCTAssertNil(AppModel.minutesLeft(free: 11 * gb, size: 6 * gb, seconds: 5), "Too early to know")
        XCTAssertEqual(AppModel.minutesLeft(free: gb, size: 6 * gb, seconds: 600), 0)
        XCTAssertEqual(AppModel.diskWords(12), "The disk is almost full. About 12 minutes of recording left, then it is saved and stopped. Free some space now, and it goes on.")
        XCTAssertTrue(AppModel.diskWords(1).contains("About 1 minute of"))
        XCTAssertTrue(AppModel.diskWords(0).contains("Less than a minute"))
        XCTAssertTrue(AppModel.diskWords(nil).hasPrefix("Less than 10 GB free."))
    }
}
