import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Recorder
@testable import Render
import XCTest

/// macOS's real screen recording, for two seconds, only when RECORDER_REAL_SCREEN is set and the terminal may record the screen. Nothing is shown or kept.
@MainActor
final class SnippetRealTests: XCTestCase {
    func testAnotherAreaInTheMiddle() async throws {
        guard ProcessInfo.processInfo.environment["RECORDER_REAL_SCREEN"] != nil, CGPreflightScreenCaptureAccess() else { throw XCTSkip("no RECORDER_REAL_SCREEN") }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snippet-real-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let r = SnippetRecorder(), files = try SnippetRecorder.newFiles(in: dir), id = CGMainDisplayID()
        var result: SnippetResult?
        r.onFinish = { result = $0 }
        func until(_ what: String, _ body: () -> Bool) async throws {
            let end = Date().addingTimeInterval(8)
            while !body() { guard Date() < end else { return XCTFail("Waited too long: \(what)") }; try await Task.sleep(for: .milliseconds(20)) }
        }
        let began = Date()
        try await r.start(.area(id, CGRect(x: 200, y: 200, width: 640, height: 360)), files: files, face: nil, sound: false, hide: [])
        try await until("the first picture") { r.state == .recording }
        print("REAL first picture after \(Date().timeIntervalSince(began))")
        try await Task.sleep(for: .milliseconds(900))
        r.pause()
        let changing = Date()
        // Square: bars at the sides.
        try await r.change(to: .area(id, CGRect(x: 100, y: 100, width: 400, height: 400)), hide: [])
        print("REAL changed after \(Date().timeIntervalSince(changing))")
        r.resume()
        try await Task.sleep(for: .milliseconds(900))
        // One that isn't there: it goes on with what it had.
        r.pause()
        do { try await r.change(to: .window(4_000_000_000), hide: []); XCTFail("That window doesn't exist") } catch {}
        XCTAssertEqual(r.state, .paused)
        r.resume()
        try await Task.sleep(for: .milliseconds(300))
        r.stop()
        try await until("the end") { result != nil }
        let done = try XCTUnwrap(result)
        XCTAssertNil(done.problem)
        XCTAssertEqual(Double(done.width) / Double(done.height), 16.0 / 9, accuracy: 0.01)
        XCTAssertEqual(done.duration, 2.1, accuracy: 0.6)
        let still = AVAssetImageGenerator(asset: AVURLAsset(url: files.movie))
        still.requestedTimeToleranceBefore = .zero
        still.requestedTimeToleranceAfter = .zero
        let image = NSBitmapImageRep(cgImage: try await still.image(at: CMTime(seconds: done.duration - 0.4, preferredTimescale: 600)).image)
        func bright(_ x: Double) -> Double { (1..<20).map { image.colorAt(x: Int(x * Double(image.pixelsWide)), y: $0 * image.pixelsHigh / 20)?.brightnessComponent ?? 0 }.max() ?? 0 }
        XCTAssertLessThan(bright(0.05), 0.06, "A black bar on the left")
        XCTAssertLessThan(bright(0.95), 0.06, "and on the right, so it's in the middle")
        XCTAssertGreaterThan((25...75).map { bright(Double($0) / 100) }.max() ?? 0, 0.06, "The picture between them")
    }

    /// Getting it ready, on the card: how long after Stop the video can be sent.
    func testHowLongUntilItCanBeSent() async throws {
        guard ProcessInfo.processInfo.environment["RECORDER_REAL_SCREEN"] != nil, CGPreflightScreenCaptureAccess() else { throw XCTSkip("no RECORDER_REAL_SCREEN") }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snippet-real-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let r = SnippetRecorder(), files = try SnippetRecorder.newFiles(in: dir)
        var result: SnippetResult?
        r.onFinish = { result = $0 }
        try await r.start(.display(CGMainDisplayID()), files: files, face: nil, sound: false, hide: [])
        for _ in 0..<400 where r.state != .recording { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .seconds(10))
        let stopped = Date()
        r.stop()
        for _ in 0..<400 where result == nil { try await Task.sleep(for: .milliseconds(20)) }
        let done = try XCTUnwrap(result)
        print("REAL saved after \(Date().timeIntervalSince(stopped)), \(done.width) x \(done.height), \(done.duration) s")
        let (media, timeline) = try await EditorModel.opened(await TakeLibrary.item(files.movie))
        let job = ExportJob(try ExportKind.mp4.session(media, timeline), name: files.baseName)
        var ended = false
        job.onEnd = { ended = true }
        for _ in 0..<3000 where !ended { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(job.done, job.problem ?? "")
        print("REAL ready to send after \(Date().timeIntervalSince(stopped))")
    }
}
