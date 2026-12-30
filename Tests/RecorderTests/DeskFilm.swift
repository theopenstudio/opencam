import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// Makes the How to film "Your iPhone as a second camera". Only `scripts/film/desk.sh` runs it.
/// Drawn pictures stand in for the cameras. The recorder, the number keys, the finding of the board, the export and the panel are the app's own.
@MainActor
final class DeskFilm: XCTestCase {
    private static let size = CGSize(width: 1280, height: 720), fps = 30, video = CGRect(x: 28, y: 150, width: 800, height: 450), side = CGRect(x: 852, y: 150, width: 400, height: 450)
    private struct Part { var title: String, words: String, movie: URL, from: Double, seconds: Double, panel: CGImage }

    private final class Now: @unchecked Sendable {
        private let lock = NSLock()
        private var _at: Double?
        var at: Double? { get { lock.withLock { _at } } set { lock.withLock { _at = newValue } } }
        var time: CMTime? { at.map { CMTime(seconds: $0, preferredTimescale: 6000) } }
    }

    private var dir: URL!, model: AppModel!

    func testMake() async throws {
        guard ProcessInfo.processInfo.environment["DESK_FILM"] == "1" else { throw XCTSkip("no DESK_FILM") }
        let look = ProcessInfo.processInfo.environment["FILM_LOOK"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("desk-film-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let keys = ["filmed.desk", "filmed.board", "secondJob"]
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        model = DeskShots.make()
        defer {
            model.scene.film(nil)
            for key in keys { UserDefaults.standard.removeObject(forKey: key) }
            try? FileManager.default.removeItem(at: dir)
        }

        pretend(nil)
        let there = try await panel()
        let desk = try await record("DESK", .desk, seconds: 9, start: 1, keys: [2.4: 2, 5.8: 1, 7.4: 7]) { DrawnDesk.desk(CGSize(width: 1280, height: 960), hand: min(1, max(0.05, ($0 - 2.4) / 5.6))) }
        let shown = try XCTUnwrap(SceneFile.load(for: desk.movie)).changes.map(\.scene)
        XCTAssertEqual(shown.map { $0.shows(.screen(1)) }, [false, true, false, true])
        XCTAssertEqual(shown.map { $0.shows(.me) }, [true, true, true, false])
        let deskOut = try await export(desk.movie) { $0 }

        let filmed = DrawnDesk.filmedBoard(CGSize(width: 1280, height: 960))
        let board = try await record("BOARD", .board, seconds: 4.6, start: 2, keys: [:]) { _ in filmed }
        let found = try XCTUnwrap(SceneFile.load(for: board.movie)?.filmed?.first)
        XCTAssertNotNil(found.usable, "The board was found by itself")
        XCTAssertEqual(found.clear, true)
        // The straight one first: what is changed in the editor stays with the take.
        let straight = try await export(board.movie) { $0 }, raw = try await export(board.movie) { var one = $0; (one.corners, one.clear) = (nil, nil); return one }
        let (dull, white) = (try await corner(raw), try await corner(straight))
        XCTAssertLessThan(dull, 150, "Filmed: the wall is at the edge")
        XCTAssertGreaterThan(white, 190, "Straight: the board is, and it is light")
        guard testRun?.failureCount == 0 else { return }

        let title = "Show your desk or a whiteboard"
        let parts = [
            Part(title: title, words: "Your iPhone is there. Click Picture, then Desk from above.", movie: deskOut, from: 0, seconds: 2.4, panel: there),
            Part(title: title, words: "It fills the picture, with your face over it.", movie: deskOut, from: 2.4, seconds: 3.4, panel: desk.panel),
            Part(title: "Press 1", words: "Only you, also while you record.", movie: deskOut, from: 5.8, seconds: 1.6, panel: desk.panel),
            Part(title: "Press 7", words: "Only the desk.", movie: deskOut, from: 7.4, seconds: 1.6, panel: desk.panel),
            Part(title: "Whiteboard", words: "Filmed at a slant, in dull light.", movie: raw, from: 0.5, seconds: 1.8, panel: board.panel),
            Part(title: "Whiteboard", words: "Made straight and easier to read by itself.", movie: straight, from: 0.5, seconds: 3, panel: board.panel),
        ]
        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/HowTo/Films/desk.mp4")
        try await compose(parts, to: out, look: look)
        print("film: \(out.path)")
    }

    private func pretend(_ job: CameraJob?) { model.pretend(second: DeskShots.phone, job, as: DeviceInfo(id: "phone", name: "iPhone Camera")) }

    /// A take of you and of what the second camera films, with the number keys pressed on the way.
    private func record(_ name: String, _ job: CameraJob, seconds: Double, start: Int, keys: [Double: Int], _ picture: (Double) -> CGImage) async throws -> (movie: URL, panel: CGImage) {
        let scene = model.scene, now = Now(), rate = 15.0, movie = dir.appendingPathComponent("REC_\(name).mov"), wide = CGSize(width: 1280, height: 720)
        let faces: [CVPixelBuffer] = (0..<30).map { i in
            // A head that moves a little.
            let turn: Double = Double(i) / 30 * 2 * Double.pi, chin = CGPoint(x: 0.5 + 0.006 * sin(turn), y: 0.72 + 0.008 * sin(2 * turn))
            return SizedTakes.buffer(SizedTakes.picture(wide) { c, s in DrawnTakes.face(c, s, chin: chin, tall: 0.42) })
        }
        try await LayerRenderTests.movie(movie, size: wide, codec: .h264, seconds: seconds, fps: 15) { faces[$0 % 30] }
        try LayerRenderTests.tone(dir.appendingPathComponent("REC_\(name).WAV"), seconds: seconds, level: 0)
        pretend(job)
        let capture = try XCTUnwrap(scene.film(job.kind))
        capture.film(SizedTakes.buffer(picture(0)), at: nil)
        for _ in 0..<400 where scene.filmSize == nil || job == .board && scene.search != .found { try await Task.sleep(for: .milliseconds(20)) }
        let panel = try await panel()
        scene.quick(start)
        now.at = 0
        scene.begin()
        scene.time = { now.at ?? 0 }
        scene.beginMonitors(movie, time: { now.time })
        var todo = keys.sorted { $0.key < $1.key }
        for i in 0..<Int(seconds * rate) {
            let t = Double(i) / rate
            now.at = t
            while let next = todo.first, next.key <= t { scene.quick(next.value); todo.removeFirst() }
            capture.film(SizedTakes.buffer(picture(t)), at: now.time)
            try await Task.sleep(for: .milliseconds(14))
        }
        now.at = seconds
        let problems: [String?] = await withCheckedContinuation { c in scene.finish(at: seconds) { c.resume(returning: [$0, $1, $2]) } }
        XCTAssertEqual(problems, [nil, nil, nil])
        scene.time = nil
        try scene.file.save(for: movie)
        return (movie, panel)
    }

    private func export(_ movie: URL, _ look: (FilmedScreen) -> FilmedScreen) async throws -> URL {
        let e = EditorModel(await TakeLibrary.item(movie))
        defer { e.close() }
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        e.setFilmed(look(try XCTUnwrap(e.filmed(at: 1))), "Straighten", at: 1)
        let session = try ExportKind.mp4.session(try XCTUnwrap(e.media), e.timeline, size: .camera)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        let out = dir.appendingPathComponent(UUID().uuidString + ".mp4")
        try FileManager.default.moveItem(at: try XCTUnwrap(session.outputURL), to: out)
        return out
    }

    /// How light it is at the top left of the board or of the wall around it.
    private func corner(_ movie: URL) async throws -> Int {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: movie)), image = try await g.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
        let bytes = SizedTakes.bytes(image, 160, 90)
        return Int(bytes[(8 * 160 + 26) * 4 + 1])
    }

    /// The part of the Picture panel this is about.
    private func panel() async throws -> CGImage {
        let size = CGSize(width: 340, height: 382)
        let view = VStack(alignment: .leading, spacing: 12) { SecondCameraRows(model: model, scene: model.scene) }
            .font(.kit(.body)).padding(14).frame(width: size.width, height: size.height, alignment: .top).background(Color(white: 0.16)).foregroundStyle(.white)
        let rep = try await DeskShots.picture(view, size, wait: 0.5)
        return try XCTUnwrap(rep.cgImage)
    }

    private func compose(_ parts: [Part], to out: URL, look: URL?) async throws {
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.size.width, AVVideoHeightKey: Self.size.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_800_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var at = 0
        for (n, part) in parts.enumerated() {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: part.movie))
            (g.requestedTimeToleranceBefore, g.requestedTimeToleranceAfter) = (.zero, .zero)
            let count = Int(part.seconds * Double(Self.fps))
            for i in 0..<count {
                // A little in, so a layout that glides to the next one is not cut in half.
                let image = try await g.image(at: CMTime(seconds: part.from + Double(i) / Double(Self.fps) + 0.02, preferredTimescale: 600)).image
                let buffer = KeysFilm.buffer(Self.size) { c in
                    KeysFilm.fill(c, CGRect(origin: .zero, size: Self.size), 0x14161b)
                    KeysFilm.say(c, part.title, 28, 54, 52, 0xffffff, bold: true)
                    KeysFilm.say(c, part.words, 28, 108, 32, 0xffd166)
                    for (image, box) in [(image, Self.video), (part.panel, Self.side)] {
                        c.draw(image, in: CGRect(x: box.minX, y: Self.size.height - box.maxY, width: box.width, height: box.height))
                    }
                    KeysFilm.say(c, "Made with drawn pictures", 28, 640, 22, 0x8b93a3)
                }
                while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
                XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(at), timescale: CMTimeScale(Self.fps))))
                if let look, i == count / 2 {
                    try FileManager.default.createDirectory(at: look, withIntermediateDirectories: true)
                    CVPixelBufferLockBaseAddress(buffer, .readOnly)
                    let shot = try XCTUnwrap(CIContext().createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(origin: .zero, size: Self.size)))
                    CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
                    try NSBitmapImageRep(cgImage: shot).representation(using: .png, properties: [:])?.write(to: look.appendingPathComponent("desk-\(n + 1).png"))
                }
                at += 1
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
}
