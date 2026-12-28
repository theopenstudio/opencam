import AVFoundation
import XCTest
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render

/// The take that is still being written, read back while it is open. Nothing is played.
final class PausedPlaybackTests: XCTestCase {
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

    /// Waits for the writer to take the picture. Live, a picture it has no room for is dropped, and these come
    /// far faster than a camera's: on a slow encoder most would be dropped and the movie would end early.
    private func append(_ picture: CMSampleBuffer, to writer: TakeWriter) {
        let end = Date().addingTimeInterval(10)
        while true {
            let before = writer.dropped
            writer.appendVideo(picture)
            guard writer.dropped > before else { return }
            guard Date() < end else { return XCTFail("The writer takes no more pictures") }
            usleep(2000)
        }
    }

    private func finish(_ main: TakeWriter) async -> TakeWriter.Summary {
        await withCheckedContinuation { c in main.finish { c.resume(returning: $0) } }
    }

    func testSkip() {
        XCTAssertNil(PausedPlayback.skip(1, [2...3]))
        XCTAssertEqual(PausedPlayback.skip(2.5, [2...3, 3...4, 6...7]), 4)
    }

    func testStepNeverJumpsTwiceToTheSameSpot() {
        let cuts = [2...3.1234]
        XCTAssertEqual(PausedPlayback.step(2.5, cuts, duration: 10), .jump(to: 3.1234))
        XCTAssertEqual(PausedPlayback.step(3.1234, cuts, duration: 10), .carryOn, "exactly at the end")
        // The seek lands on a 1/600 tick at or after the end, never below it.
        let landed = Double(Int64((3.1234 * 600).rounded(.up))) / 600
        XCTAssertGreaterThanOrEqual(landed, 3.1234)
        XCTAssertEqual(PausedPlayback.step(landed, cuts, duration: 10), .carryOn)
        XCTAssertEqual(PausedPlayback.step(1.9, cuts, duration: 10), .carryOn)
    }

    func testStepStopsAtTheEnd() {
        XCTAssertEqual(PausedPlayback.step(9.5, [9...10], duration: 10), .finish)
        XCTAssertEqual(PausedPlayback.step(2.5, [2...3, 3...4], duration: 10), .jump(to: 4))
    }

    func testPlayStartsFromThePlayhead() {
        XCTAssertEqual(PausedPlayback.start(at: 5, duration: 20, ranToEnd: false, lastSentence: 15), 5)
        XCTAssertEqual(PausedPlayback.start(at: 0, duration: 20, ranToEnd: false, lastSentence: 15), 0)
    }

    func testPlayPastWhatTheFileHoldsStartsJustBeforeItsEnd() {
        // The last second or two before the pause is not in the file yet, so the playhead is capped at its end.
        XCTAssertEqual(PausedPlayback.start(at: 20, duration: 20, ranToEnd: false, lastSentence: 15), 20 - PausedPlayback.lead)
        XCTAssertEqual(PausedPlayback.start(at: 21.5, duration: 20, ranToEnd: false, lastSentence: 15), 18)
        XCTAssertEqual(PausedPlayback.start(at: 19.97, duration: 20, ranToEnd: false, lastSentence: nil), 18)
        XCTAssertEqual(PausedPlayback.start(at: 3, duration: 1, ranToEnd: false, lastSentence: nil), 0, "never before the start")
    }

    func testPlayAfterTheEndGoesBackToTheLastSentence() {
        XCTAssertEqual(PausedPlayback.start(at: 20, duration: 20, ranToEnd: true, lastSentence: 15), 15)
        XCTAssertEqual(PausedPlayback.start(at: 20, duration: 20, ranToEnd: true, lastSentence: 20.5), 18, "a sentence not in the file yet")
        XCTAssertEqual(PausedPlayback.start(at: 20, duration: 20, ranToEnd: true, lastSentence: nil), 0)
    }

    func testANewPlaybackHasNotRunToTheEnd() async {
        let playback = await PausedPlayback()
        let ran = await playback.ranToEnd
        XCTAssertFalse(ran)
    }

    func testTickDoesNothingWhileNotPlaying() async {
        let playback = await PausedPlayback()
        await playback.tick(5)
        let t = await playback.time
        XCTAssertEqual(t, 0)
    }

    func testReadsTheMovieWhileItIsOpen() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let writer = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        for i in 0..<240 {
            append(frame(Double(i) / 30), to: writer)
            if i % 3 == 0 { writer.appendAudio([Float](repeating: 0.1, count: 4800), channels: 1, pts: at(Double(i) / 30)) }
            usleep(6000)
        }
        writer.pause(at: at(8))
        let asset = AVURLAsset(url: files.movie)
        let duration = try await asset.load(.duration).seconds
        XCTAssertGreaterThan(duration, 4, "fragments up to the pause can be read")
        let playback = await PausedPlayback()
        let loaded = await playback.load(files.movie)
        XCTAssertTrue(loaded)
        await playback.seek(to: 2)
        let t = await playback.time, playing = await playback.isPlaying
        XCTAssertEqual(t, 2, accuracy: 0.001)
        XCTAssertFalse(playing)
        _ = await finish(writer)
    }

    func testTooShortToReadIsNil() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let writer = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        writer.appendVideo(frame(0))
        let playback = await PausedPlayback()
        let loaded = await playback.load(files.movie)
        XCTAssertFalse(loaded)
        _ = await finish(writer)
    }

    /// A load that is no longer wanted (the take resumed, stopped, or paused again) never puts its item on the player.
    func testALoadNoLongerWantedLeavesThePlayerAlone() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let writer = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        for i in 0..<90 {
            append(frame(Double(i) / 30), to: writer)
            if i % 3 == 0 { writer.appendAudio([Float](repeating: 0.1, count: 4800), channels: 1, pts: at(Double(i) / 30)) }
        }
        let summary = await finish(writer)
        XCTAssertEqual(summary.duration, 3, accuracy: 0.1, "every picture is in the file")
        let playback = await PausedPlayback()
        let stale = await playback.load(files.movie, isCurrent: { false })
        XCTAssertFalse(stale)
        let none = await playback.player.currentItem
        XCTAssertNil(none, "nothing was there, and nothing is put there")
        let loaded = await playback.load(files.movie)
        XCTAssertTrue(loaded)
        let item = await playback.player.currentItem
        XCTAssertNotNil(item)
        await playback.seek(to: 1)
        let late = await playback.load(files.movie, isCurrent: { false })
        XCTAssertFalse(late)
        let still = await playback.player.currentItem, t = await playback.time, playing = await playback.isPlaying
        XCTAssertTrue(still === item, "the item already there stays")
        XCTAssertEqual(t, 1, accuracy: 0.001)
        XCTAssertFalse(playing)
    }
}
