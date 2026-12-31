import AVFoundation
import XCTest
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render

/// Two made-up cameras on one clock, written to files. No camera is opened and nothing is played.
final class SecondCameraTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")
    private let base = CMTime(seconds: 1000, preferredTimescale: 600)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func at(_ s: Double) -> CMTime { base + CMTime(seconds: s, preferredTimescale: 600) }

    /// Its brightness says which second of the host clock it was taken in.
    private func frame(_ s: Double, w: Int = 320, h: Int = 180) -> CMSampleBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CVPixelBufferLockBaseAddress(pb!, [])
        for p in 0..<2 {
            memset(CVPixelBufferGetBaseAddressOfPlane(pb!, p), p == 0 ? Int32(16 + 20 * Int(s)) : 128, CVPixelBufferGetBytesPerRowOfPlane(pb!, p) * CVPixelBufferGetHeightOfPlane(pb!, p))
        }
        CVPixelBufferUnlockBaseAddress(pb!, [])
        var fmt: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb!, formatDescriptionOut: &fmt)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: at(s), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb!, formatDescription: fmt!, sampleTiming: &timing, sampleBufferOut: &sb)
        return sb!
    }

    private func gray(_ url: URL, at t: Double) async throws -> Int {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        let image = try await maker.image(at: EditMedia.time(t)).image
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(p[1])
    }

    private func finish(_ main: TakeWriter) async -> TakeWriter.Summary {
        await withCheckedContinuation { c in main.finish { c.resume(returning: $0) } }
    }

    private func finish(_ second: SecondWriter) async -> SecondWriter.Summary {
        await withCheckedContinuation { c in second.finish { c.resume(returning: $0) } }
    }

    /// Both cameras, frame by frame in time order. `main` has a pause from 3 to 4 seconds. `second` starts late, and may stop early.
    private func record(_ main: TakeWriter, _ second: SecondWriter?, secondFrom: Double = 0.5, secondTo: Double = 8) {
        var events: [(Double, Int)] = []
        for i in 0..<240 { events.append((Double(i) / 30, 0)) }
        var s = secondFrom
        while s < secondTo { events.append((s, 1)); s += 1.0 / 25 }
        var began = false, ended = false
        for (t, who) in events.sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }) {
            if t >= 3, !began { main.pause(at: at(3)); began = true }
            if t >= 4, !ended { main.resume(at: at(4)); ended = true }
            who == 0 ? main.appendVideo(frame(t)) : second?.appendVideo(frame(t))
            usleep(6000)  // the files can't be written faster than that, and a real camera isn't faster
        }
        main.pause(at: at(8))
    }

    func testRecordingRequiresRecentAcceptedFrames() {
        let activity = VideoActivity()
        XCTAssertFalse(activity.recent(at: 1))
        activity.accept(at: 2)
        XCTAssertTrue(activity.recent(at: 3))
        XCTAssertFalse(activity.recent(at: 5))
        activity.accept(at: 6)
        activity.reset()
        XCTAssertFalse(activity.recent(at: 6))
    }

    @MainActor func testSoloAngleCanBeFocusedWithoutRemovingFirstCamera() {
        let scene = SceneModel()
        scene.soloAngle = true
        scene.secondChanged(CGSize(width: 1920, height: 1080))
        scene.focus(.camera2)
        XCTAssertEqual(scene.scene.shownCards, [.camera2])
        XCTAssertEqual(scene.sources, [.me, .camera2])
        scene.showAllSources()
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .camera2])
    }

    func testOffsetThroughPauses() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let two = SecondWriter(url: SecondResult.url(beside: files), fps: 25) { [main] in main.map($0) }
        record(main, two)
        let a = await finish(main), b = await finish(two)
        XCTAssertNil(a.problem)
        XCTAssertNil(b.problem)
        XCTAssertEqual(a.duration, 7, accuracy: 0.1)
        // It started half a second in, so its time is the recording's time minus a half.
        XCTAssertEqual(b.offset, -0.5, accuracy: 0.05)
        XCTAssertEqual(b.duration, 6.5, accuracy: 0.15)
        XCTAssertEqual(two.url.lastPathComponent, files.baseName + "_cam2.mov")
        // The same moments, before and after the pause: the same second of the clock in both files.
        for rec in [1.3, 2.3, 3.3, 5.3, 6.3] {
            let mine = try await gray(files.movie, at: rec), theirs = try await gray(two.url, at: rec + b.offset)
            XCTAssertEqual(mine, theirs, accuracy: 6, "\(rec)")
        }
        // The pause is not there.
        let before = try await gray(files.movie, at: 2.5), after = try await gray(files.movie, at: 3.5)
        XCTAssertNotEqual(before, after)
    }

    func testTheSecondCameraFailingLeavesTheTakeAlone() async throws {
        // Its file is already there: it is never written over, and the take goes on.
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let taken = dir.appendingPathComponent("taken.mov")
        try Data("mine".utf8).write(to: taken)
        var told: String?
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let two = SecondWriter(url: taken, fps: 25) { [main] in main.map($0) }
        two.onProblem = { told = $0 }
        record(main, two)
        let a = await finish(main), b = await finish(two)
        XCTAssertNil(a.problem)
        XCTAssertEqual(a.duration, 7, accuracy: 0.1)
        XCTAssertNotNil(told)
        XCTAssertEqual(b.duration, 0)
        XCTAssertNotNil(b.problem)
        XCTAssertEqual(try String(contentsOf: taken), "mine")
        _ = try await gray(files.movie, at: 5)
        // No frames at all.
        let silent = SecondWriter(url: dir.appendingPathComponent("none.mov"), fps: 25) { _ in nil }
        let c = await finish(silent)
        XCTAssertEqual(c.duration, 0)
        XCTAssertTrue(c.problem?.contains("No video") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("none.mov").path))
    }

    func testTheSecondCameraStoppingEarlyKeepsWhatItFilmed() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let two = SecondWriter(url: SecondResult.url(beside: files), fps: 25) { [main] in main.map($0) }
        record(main, two, secondFrom: 0.5, secondTo: 2.5)  // unplugged
        let a = await finish(main), b = await finish(two)
        XCTAssertNil(a.problem)
        XCTAssertEqual(a.duration, 7, accuracy: 0.1)
        XCTAssertNil(b.problem)
        XCTAssertEqual(b.duration, 2, accuracy: 0.15)
        XCTAssertEqual(b.offset, -0.5, accuracy: 0.05)
        let seen = try await gray(two.url, at: 1.0), mine = try await gray(files.movie, at: 1.5)
        XCTAssertEqual(seen, mine, accuracy: 6)
    }

    func testJoiningDuringPauseThenRemovingKeepsOnlyTheAngleCoverage() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let two = SecondWriter(url: SecondResult.url(beside: files), fps: 25) { [main] in main.map($0) }
        for i in 0..<240 {
            let t = Double(i) / 30
            if i == 90 { main.pause(at: at(3)) }
            if i == 120 { main.resume(at: at(4)) }
            if i == 165 { two.detach() }
            main.appendVideo(frame(t))
            if t >= 3.5 { two.appendVideo(frame(t, w: 480, h: 270)) }
            usleep(6000)
        }
        main.pause(at: at(8))
        let a = await finish(main), b = await finish(two)
        XCTAssertNil(a.problem)
        XCTAssertNil(b.problem)
        XCTAssertEqual(a.duration, 7, accuracy: 0.1)
        XCTAssertEqual(b.offset, -3, accuracy: 0.08)
        XCTAssertEqual(b.duration, 1.5, accuracy: 0.15)
        XCTAssertEqual(b.width, 480)
        XCTAssertEqual(b.height, 270)
        let mine = try await gray(files.movie, at: 4.3), theirs = try await gray(two.url, at: 4.3 + b.offset)
        XCTAssertEqual(mine, theirs, accuracy: 6)
    }

    /// The take gets camera 2 with the right offset, and its file is a part of the take.
    func testKeptAsCamera2() async throws {
        let folder = Package.url("P", in: dir).appendingPathComponent("media")
        let files = try CaptureEngine.newFiles(root: dir, date: Date(), folder: folder)
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let two = SecondWriter(url: SecondResult.url(beside: files), fps: 25) { [main] in main.map($0) }
        record(main, two)
        let a = await finish(main), b = await finish(two)
        let result = SecondResult(file: two.url, offset: b.offset, duration: b.duration, width: b.width, height: b.height, problem: nil)
        let take = Take(
            startedAt: Date(), duration: a.duration,
            video: .init(file: files.movie.lastPathComponent, width: 320, height: 180, fps: 30, codec: "hevc", droppedFrames: 0),
            audio: .init(file: files.wav.lastPathComponent, device: "Mic", sampleRate: 48000),
            camera: "Camera", segments: [.init(start: 0, end: a.duration, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: [])
        _ = try TakeFileWriter(files).save(take)
        try TakeStore.register(files.movie)
        try result.keep(partOf: files.baseName, startedAt: Date(), camera: "Second camera")
        try result.attach(to: files.movie, marks: [])
        let edit = try Edit.load(for: files.movie)
        let picture = try XCTUnwrap(edit.timeline?.angles?[files.movie.lastPathComponent]?.first)
        XCTAssertEqual(picture.file, two.url.lastPathComponent)
        XCTAssertEqual(picture.offset, -0.5, accuracy: 0.05)
        XCTAssertFalse(picture.sound)
        XCTAssertNil(edit.timeline?.angleRanges)  // nothing switches by itself
        let (takes, _) = await TakeLibrary.scan(dir)
        let main2 = try XCTUnwrap(takes.first { $0.movie.lastPathComponent == files.movie.lastPathComponent })
        XCTAssertEqual(main2.needs, [two.url.lastPathComponent])
        let part = try XCTUnwrap(takes.first { $0.movie.lastPathComponent == two.url.lastPathComponent })
        XCTAssertEqual(part.partOf, files.baseName)
        // It plays: camera 2 in the second half shows camera 2's moment.
        var t = try XCTUnwrap(edit.timeline)
        t.setCamera(2, files.movie.lastPathComponent, in: .init(start: 5, end: 6), length: a.duration)
        let (media, _) = try await EditorModel.opened(main2)
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
        let c = try await gray(built, at: 5.5)
        let there = try await gray(two.url, at: 5.5 + picture.offset)
        XCTAssertEqual(c, there, accuracy: 6)
    }

    private func gray(_ built: EditMedia.Built, at t: Double) async throws -> Int {
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        let image = try await maker.image(at: EditMedia.time(t)).image
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(p[1])
    }
}
