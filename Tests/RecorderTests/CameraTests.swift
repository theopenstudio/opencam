import AVFoundation
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder
@testable import Render

final class CameraTests: XCTestCase {
    /// A camera nobody has seen before is used by itself, when the chosen one isn't there (ARI-1228).
    func testANewCameraIsUsedByItself() {
        let osmo = CameraFacts(id: "usb-2", name: "OsmoPocket3", kind: .external)
        let phone = CameraFacts(id: "phone", name: "iPhone Camera", kind: .iPhone)
        let mac = CameraFacts(id: "mac", name: "FaceTime HD Camera", kind: .builtIn)
        XCTAssertEqual(CameraFacts.pick([phone], saved: "usb-1", hidden: [])?.id, "phone")
        XCTAssertEqual(CameraFacts.pick([phone], saved: nil, hidden: [])?.id, "phone")
        // The chosen one comes first when it is there.
        XCTAssertEqual(CameraFacts.pick([osmo, phone, mac], saved: "phone", hidden: [])?.id, "phone")
        // An Osmo at another USB port has another id (ARI-982).
        XCTAssertEqual(CameraFacts.pick([mac, phone, osmo], saved: "usb-1", hidden: [])?.id, "usb-2")
        // One the person hid is never picked.
        XCTAssertNil(CameraFacts.pick([phone], saved: "phone", hidden: ["phone"]))
        XCTAssertEqual(CameraFacts.pick([osmo, mac], saved: "usb-2", hidden: ["usb-2"])?.id, "mac")
        XCTAssertNil(CameraFacts.pick([], saved: "usb-1", hidden: []))
    }

    func testUnavailableCamerasAreExcluded() {
        XCTAssertFalse(CaptureEngine.cameraAvailable(connected: true, suspended: false, builtIn: true, lidClosed: true))
        XCTAssertFalse(CaptureEngine.cameraAvailable(connected: true, suspended: true, builtIn: false, lidClosed: false))
        XCTAssertFalse(CaptureEngine.cameraAvailable(connected: false, suspended: false, builtIn: false, lidClosed: false))
        XCTAssertTrue(CaptureEngine.cameraAvailable(connected: true, suspended: false, builtIn: false, lidClosed: true))
    }
    func testRest() {
        func rest(_ editing: Bool = false, _ hidden: Bool = false, _ following: Bool = false, _ idle: Double = 0) -> Bool {
            AppModel.shouldRest(editing: editing, hidden: hidden, following: following, idle: idle)
        }
        XCTAssertFalse(rest())
        XCTAssertTrue(rest(true))
        XCTAssertTrue(rest(false, true, true))
        XCTAssertTrue(rest(false, false, false, 121))
        XCTAssertFalse(rest(false, false, true, 500))
    }

    /// Nothing turns on before the app has asked for access.
    /// HEVC is 25 Mb/s at 4K 30, by pixels and frames. Most detail keeps the old 60. Both are written as hevc.
    func testHEVCRate() {
        typealias C = VideoCodecChoice
        XCTAssertEqual(C.hevcRate(width: 3840, height: 2160, fps: 30), 25_000_000)
        XCTAssertEqual(C.hevcRate(width: 3840, height: 2160, fps: 60), 50_000_000)
        XCTAssertEqual(C.hevcRate(width: 2160, height: 3840, fps: 30), 25_000_000, "tall is the same")
        XCTAssertEqual(C.hevcRate(width: 1920, height: 1080, fps: 30), 8_000_000, "never under 8")
        XCTAssertEqual(C.hevcRate(width: 3840, height: 2160, fps: 30, mostDetail: true), 60_000_000)
        XCTAssertEqual(C.hevcRate(width: 1920, height: 1080, fps: 30, mostDetail: true), 16_000_000)
        XCTAssertEqual(C.hevcMostDetail.jsonName, "hevc")
        XCTAssertEqual(C(rawValue: "hevc"), .hevc, "a saved HEVC setting gets the smaller files")
    }

    func testStaysOff() {
        let engine = CaptureEngine()
        engine.turnOn()
        XCTAssertFalse(engine.isOn)
        XCTAssertFalse(engine.isReady)
    }

    func testReferenceSize() {
        func size(_ w: Int, _ h: Int) -> [Int] { let s = TakeWriter.reference(w, h); return [s.w, s.h] }
        XCTAssertEqual(size(1920, 1080), [1280, 720])
        XCTAssertEqual(size(1080, 1920), [720, 1280])
        XCTAssertEqual(size(1760, 1328), [954, 720])
        XCTAssertEqual(size(1280, 720), [1280, 720])
        XCTAssertEqual(size(641, 481), [641, 481])
    }

    func testFlipBlurs() throws {
        var t = Timeline()
        t.blurs = [Blur(.box, box: .init(x: 0.1, y: 0.2, width: 0.3, height: 0.4), from: 0, to: 1)]
        let before = t
        t.flip(blurs: true)
        XCTAssertEqual(t.flipped, true)
        XCTAssertEqual(try XCTUnwrap(t.blurs?.first?.keys.first?.box.x), 0.6, accuracy: 1e-9)
        t.flip(blurs: true)
        XCTAssertNil(t.flipped)
        XCTAssertEqual(try XCTUnwrap(t.blurs?.first?.keys.first?.box.x), 0.1, accuracy: 1e-9)
        XCTAssertEqual(t.blurs?.first?.id, before.blurs?.first?.id)
    }

    /// Left half white, saved by the writer at reference size, then flipped.
    func testSmallAndFlipped() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let writer = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1, small: true)
        var problems: [String] = []
        writer.onProblem = { problems.append($0) }
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 1920, 1080, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = CVPixelBufferGetBaseAddress(buffer)!, row = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<1080 { memset(base + y * row, 255, 960 * 4); memset(base + y * row + 960 * 4, 0, 960 * 4) }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        let begin = CMClockGetHostTimeClock().time
        for i in 0..<45 {
            let pts = begin + CMTime(value: CMTimeValue(i), timescale: 30)
            var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: pts, decodeTimeStamp: .invalid), sample: CMSampleBuffer?
            CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &sample)
            writer.appendVideo(sample!)
            writer.appendAudio([Float](repeating: 0.01, count: 1600), channels: 1, pts: pts)
            try await Task.sleep(for: .milliseconds(20))
        }
        writer.pause(at: CMClockGetHostTimeClock().time)
        await withCheckedContinuation { done in writer.finish { _ in done.resume() } }
        XCTAssertEqual(problems, [])

        let media = try await EditMedia.open(movie: files.movie, wav: files.wav)
        XCTAssertEqual(media.size, CGSize(width: 1280, height: 720))
        var t = Timeline()
        for flipped in [false, true] {
            if flipped { t.flip(blurs: true) }
            let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
            let maker = AVAssetImageGenerator(asset: built.asset)
            maker.videoComposition = built.video
            let image = try await maker.image(at: EditMedia.time(0.4)).image
            XCTAssertEqual([image.width, image.height], [1280, 720])
            var p = [UInt8](repeating: 0, count: 8)
            let c = CGContext(data: &p, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(image, in: CGRect(x: 0, y: 0, width: 2, height: 1))
            XCTAssertEqual(p[0] > 128, !flipped, "\(p)")
            XCTAssertEqual(p[4] > 128, flipped, "\(p)")
        }
        // It's saved, and older files open.
        XCTAssertEqual(try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t)).flipped, true)
    }
}
