import AppKit
import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
import SwiftUI
import XCTest

/// Makes the How to film "Split one thing". Only `scripts/film/split.sh` runs it.
/// The app's own timeline, with a made-up take, is drawn off screen after each step. Nothing is opened on screen and there is no sound.
@MainActor
final class SplitFilm: XCTestCase {
    private static let size = CGSize(width: 1280, height: 720), fps = 30, scale: CGFloat = 1.5, wide: CGFloat = 816

    private struct Scene { var title: String, words: String, image: CGImage, seconds: Double }

    func testMake() async throws {
        guard ProcessInfo.processInfo.environment["SPLIT_FILM"] == "1" else { throw XCTSkip("no SPLIT_FILM") }
        let look = ProcessInfo.processInfo.environment["FILM_LOOK"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("split-film-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let e = try await take(dir)
        defer { e.close() }

        var scenes: [Scene] = []
        func add(_ title: String, _ words: String, _ seconds: Double) async throws { scenes.append(.init(title: title, words: words, image: try await picture(e), seconds: seconds)) }
        e.seek(6)
        let before = e.timeline
        try await add("Split everything", "Put the white line where you want it, then press C.", 2.4)
        e.split()
        XCTAssertEqual(e.timeline.splits.count, 1)
        XCTAssertEqual(e.timeline.layers?.count, 4)
        XCTAssertEqual(e.timeline.blurs?.count, 2)
        XCTAssertEqual(e.timeline.notes?.count, 2)
        try await add("Split everything", "Picture, voice, view, captions, masks and notes, in one go.", 3)
        e.undo()
        XCTAssertEqual(e.timeline, before)
        e.selection = nil
        e.seek(4)
        try await add("Split one thing", "Right-click only the voice, then Split Voice Here.", 2.2)
        e.splitRow(.voice)
        e.seek(8)
        e.splitRow(.voice)
        e.seek(6)
        e.select(view: 6, row: .voice)
        XCTAssertEqual(e.timeline.voiceSplits?.count, 2)
        XCTAssertNil(e.timeline.pictureSplits)
        XCTAssertEqual(e.timeline.layers, before.layers)
        try await add("Split one thing", "The voice is in pieces. All the rest is whole.", 2.4)
        guard case let .voice(piece)? = e.selection else { return XCTFail("no piece picked") }
        e.deleteSelection()
        XCTAssertTrue(e.isSilent(piece))
        try await add("Silence that piece", "Press Delete. The picture goes on.", 2.4)
        e.undo()
        e.togglePictureHidden(piece)
        XCTAssertTrue(e.isPictureHidden(piece))
        try await add("Or hide the picture", "Right-click it, then Hide Picture. The voice goes on.", 2.6)
        guard testRun?.failureCount == 0 else { return }

        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/HowTo/Films/split.mp4")
        try await compose(scenes, to: out, look: look)
        print("film: \(out.path)")
    }

    private func take(_ dir: URL) async throws -> EditorModel {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 1280, height: 720), screen: CGSize(width: 1280, height: 720), seconds: 12, codec: .h264)
        let face = SizedTakes.buffer(SizedTakes.picture(CGSize(width: 1280, height: 720)) { c, s in DrawnTakes.face(c, s, chin: CGPoint(x: 0.5, y: 0.72), tall: 0.42) })
        try FileManager.default.removeItem(at: movie)
        try await LayerRenderTests.movie(movie, size: CGSize(width: 1280, height: 720), codec: .h264, seconds: 12, fps: 10) { _ in face }
        var voice: [Float] = []
        for i in 0..<12 * 48000 {
            let t = Double(i) / 48000
            voice.append(Float(0.3 * sin(t * 900) * max(0, sin(t * 2.6)) * abs(sin(t * 9))))
        }
        _ = try SoundFixture.wav(voice, in: dir, name: "REC_1.WAV")
        var words = Layer(.caption, start: 2, end: 10, by: "you"), zoom = Layer(.zoom, start: 3, end: 9, by: "you")
        (words.words, words.show, words.style) = ("turn your desk to face a window and film ten takes there", .rows, "Editorial")
        words.box = .init(x: 0.1, y: 0.6, width: 0.8, height: 0.3)
        zoom.amount = 1.4
        var note = Note("Logo here", start: 2.5, x: 0.2, y: 0.2)
        note.end = 9.5
        var saved = try Edit.load(for: movie)
        var t = Timeline()
        t.layers = [words, zoom]
        t.blurs = [Blur(.box, box: .init(x: 0.7, y: 0.1, width: 0.2, height: 0.2), from: 3.5, to: 10)]
        t.notes = [note]
        saved.timeline = t
        try saved.save(for: movie)
        let e = EditorModel(await TakeLibrary.item(movie))
        XCTAssertTrue(e.player.isMuted)
        for _ in 0..<400 where !e.ready || e.peaks.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func picture(_ e: EditorModel) async throws -> CGImage {
        let host = NSHostingView(rootView: EditTimeline(edit: e).padding(8).frame(width: Self.wide, height: 370, alignment: .top).background(Color(white: 0.11)).preferredColorScheme(.dark))
        host.frame = CGRect(x: 0, y: 0, width: Self.wide, height: 370)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(1200))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(Self.wide * Self.scale), pixelsHigh: Int(370 * Self.scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.cgImage)
    }

    private func compose(_ scenes: [Scene], to out: URL, look: URL?) async throws {
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.size.width, AVVideoHeightKey: Self.size.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_500_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var at = 0
        for (n, scene) in scenes.enumerated() {
            let buffer = KeysFilm.buffer(Self.size) { c in
                KeysFilm.fill(c, CGRect(origin: .zero, size: Self.size), 0x14161b)
                KeysFilm.say(c, scene.title, 28, 54, 52, 0xffffff, bold: true)
                KeysFilm.say(c, scene.words, 28, 108, 32, 0xffd166)
                c.draw(scene.image, in: CGRect(x: 28, y: Self.size.height - 150 - CGFloat(scene.image.height), width: CGFloat(scene.image.width), height: CGFloat(scene.image.height)))
            }
            for _ in 0..<Int(scene.seconds * Double(Self.fps)) {
                while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
                XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(at), timescale: CMTimeScale(Self.fps))))
                at += 1
            }
            if let look {
                try FileManager.default.createDirectory(at: look, withIntermediateDirectories: true)
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                let shot = try XCTUnwrap(CIContext().createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(origin: .zero, size: Self.size)))
                CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
                try NSBitmapImageRep(cgImage: shot).representation(using: .png, properties: [:])?.write(to: look.appendingPathComponent("split-\(n + 1).png"))
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
}
