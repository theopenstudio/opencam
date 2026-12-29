import AppKit
import AVFoundation
@testable import Document
@testable import Recorder
@testable import Render
import SwiftUI
import Vision
import XCTest

/// Makes the How to film "Cover keys and passwords". Only `scripts/film/cover-keys.sh` runs it.
/// A made-up screen recording goes through the real look and the real export. Nothing is opened on screen and there is no sound.
@MainActor
final class KeysFilm: XCTestCase {
    private nonisolated static let size = CGSize(width: 1280, height: 720), screen = CGSize(width: 1440, height: 810), fps = 30, seconds = 7.0
    /// Where the recording is in the film, from the top left.
    private nonisolated static let video = CGRect(x: 28, y: 136, width: 896, height: 504)

    // Made up, and put together from parts so that no whole one is written here.
    private nonisolated static let stripe = "sk_" + "live_" + "MADEUP4eC39HqLyjWZ12a8", database = "MADEUP-" + "Tr0ub4dor92xQ"
    private nonisolated static let api = "9f8a7b6c5d4e" + "MADEUP" + "3f2a1b0c9d8e"
    private nonisolated static let backup = ["made1-k7f2q", "made2-t9d5h", "made3-n2w8j", "made4-h6v4s"]
    private nonisolated static var secrets: [String] { [stripe, database, api] + backup }

    func testMake() async throws {
        guard ProcessInfo.processInfo.environment["KEYS_FILM"] == "1" else { throw XCTSkip("no KEYS_FILM") }
        let look = ProcessInfo.processInfo.environment["FILM_LOOK"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keys-film-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let movie = try await record(dir)
        let finder = KeyFinder(isOn: { true }, mayLook: { true }, editor: { _ in nil }, place: { $0 })
        let found = await finder.check(movie)
        let keys = found?.files[movie.lastPathComponent]?.found ?? []
        print("film: found \(keys.map { "\($0.name)\($0.isCovered ? "" : " (asked)")" })")
        XCTAssertGreaterThanOrEqual(keys.filter(\.isCovered).count, 4)

        let (media, timeline) = try await EditorModel.opened(await TakeLibrary.item(movie))
        let session = try ExportKind.mp4.session(media, timeline)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        let export = try XCTUnwrap(session.outputURL)
        defer { try? FileManager.default.removeItem(at: export) }
        try await proves(movie, export)

        let panel = try await panel(movie)
        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/HowTo/Films/cover-keys.mp4")
        try await compose(movie, export, panel, to: out, look: look)
        print("film: \(out.path)")
    }

    // MARK: The made-up recording

    private func record(_ dir: URL) async throws -> URL {
        let package = Package.url("Inbox", in: dir)
        try Package.create(package)
        let movie = package.appendingPathComponent("media/REC_20261228_091200.mov")
        try await LayerRenderTests.movie(movie, size: Self.screen, codec: .h264, seconds: Self.seconds, fps: Self.fps) { i in
            Self.buffer(Self.screen) { c in Self.page(c, Double(i) / Double(Self.fps)) }
        }
        try LayerRenderTests.tone(movie.deletingPathExtension().appendingPathExtension("WAV"), seconds: Self.seconds, level: 0)
        try TakeStore.register(movie)
        let take = Take(startedAt: Date(), duration: Self.seconds, video: .init(file: movie.lastPathComponent, width: Int(Self.screen.width), height: Int(Self.screen.height), fps: Double(Self.fps), codec: "h264", droppedFrames: 0),
                        audio: .init(file: movie.deletingPathExtension().lastPathComponent + ".WAV", device: "Mic", sampleRate: 48000),
                        camera: Take.ofScreen, segments: [.init(start: 0, end: Self.seconds, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: [])
        try TakeStore.update(movie) { $0.recording = take }
        return movie
    }

    private nonisolated static func buffer(_ size: CGSize, _ draw: (CGContext) -> Void) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let b = made!
        CVPixelBufferLockBaseAddress(b, [])
        draw(CGContext(data: CVPixelBufferGetBaseAddress(b), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b),
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!)
        CVPixelBufferUnlockBaseAddress(b, [])
        return b
    }

    /// From the top left.
    private nonisolated static func fill(_ c: CGContext, _ r: CGRect, _ color: Int, _ round: CGFloat = 0) {
        c.setFillColor(rgb(color))
        let flipped = CGRect(x: r.minX, y: CGFloat(c.height) - r.maxY, width: r.width, height: r.height)
        c.addPath(CGPath(roundedRect: flipped, cornerWidth: round, cornerHeight: round, transform: nil))
        c.fillPath()
    }

    private nonisolated static func rgb(_ v: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    /// `y` is the middle of the line, from the top.
    private nonisolated static func say(_ c: CGContext, _ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Int, mono: Bool = false, bold: Bool = false) {
        let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .semibold : .regular) : NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(color)]))
        c.textPosition = CGPoint(x: x, y: CGFloat(c.height) - y - size * 0.35)
        CTLineDraw(line, c)
    }

    /// An .env file that scrolls, a settings page with an API key, then recovery codes.
    private nonisolated static func page(_ c: CGContext, _ t: Double) {
        let all = CGRect(origin: .zero, size: screen)
        let title: String
        if t < 3.4 {
            title = ".env"
            fill(c, all, 0x1b1e24)
            let lines = ["# Settings for the shop", "NODE_ENV=production", "PORT=3000", "", "STRIPE_SECRET_KEY=" + stripe, "DATABASE_PASSWORD=" + database,
                         "", "LOG_LEVEL=info", "REGION=eu-west-1", "", "# Mail", "SUPPORT_NAME=Orchard Shop", "REPLY_HOURS=24", "", "# Shop", "CURRENCY=EUR", "OPEN_ON_SUNDAY=no", "", "# Notes", "THEME=green"]
            let p = min(max((t - 0.9) / 2.2, 0), 1), scroll = CGFloat(p * p * (3 - 2 * p)) * 230
            for (i, text) in lines.enumerated() {
                say(c, text, 56, 170 + CGFloat(i) * 76 - scroll, 42, text.hasPrefix("#") ? 0x8b93a3 : 0xe8ecf2, mono: true)
            }
        } else if t < 5.2 {
            title = "Developer settings"
            fill(c, all, 0xf4f5f7)
            say(c, "Developer settings", 80, 190, 58, 0x16181d, bold: true)
            fill(c, CGRect(x: 60, y: 270, width: 1320, height: 410), 0xffffff, 24)
            say(c, "API key", 110, 350, 42, 0x555c68)
            say(c, api, 110, 430, 44, 0x16181d, mono: true)
            say(c, "Webhooks", 110, 550, 42, 0x555c68)
            say(c, "3 active", 110, 625, 44, 0x16181d)
        } else {
            title = "Recovery codes"
            fill(c, all, 0xf4f5f7)
            say(c, "Recovery codes", 80, 190, 58, 0x16181d, bold: true)
            say(c, "Keep these somewhere safe", 80, 270, 40, 0x555c68)
            fill(c, CGRect(x: 60, y: 330, width: 820, height: 430), 0xffffff, 24)
            for (i, code) in backup.enumerated() { say(c, code, 120, 400 + CGFloat(i) * 96, 48, 0x16181d, mono: true) }
        }
        fill(c, CGRect(x: 0, y: 0, width: screen.width, height: 92), 0x2c3039)
        for (i, color) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() { fill(c, CGRect(x: 34 + CGFloat(i) * 46, y: 33, width: 26, height: 26), color, 13) }
        say(c, title, 200, 46, 34, 0xd5d9e0)
    }

    // MARK: That it does what the film says

    private func pictures(_ movie: URL) -> AVAssetImageGenerator {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        (g.requestedTimeToleranceBefore, g.requestedTimeToleranceAfter) = (.zero, .zero)
        return g
    }

    private func picture(_ g: AVAssetImageGenerator, _ t: Double) async throws -> CGImage {
        try await g.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
    }

    /// Every one can be read in the recording, and none in the export.
    private func proves(_ recording: URL, _ export: URL) async throws {
        func read(_ image: CGImage) -> [String] {
            let ask = VNRecognizeTextRequest()
            ask.recognitionLevel = .accurate
            ask.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: image).perform([ask])
            return (ask.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }
        /// Six letters of it in a row. What they all start with is no secret.
        func shows(_ n: Int, _ text: [String]) -> Bool {
            func plain(_ s: String) -> String { String(KeyRules.fold(s).filter { $0 != " " && $0 != "-" }) }
            let s = Array(plain(Self.secrets[n])), from = [13, 6, 12, 5, 5, 5, 5][n], all = text.map(plain)
            return stride(from: from, through: s.count - 4, by: 1).contains { i in all.contains { $0.contains(String(s[i..<min(i + 6, s.count)])) } }
        }
        let a = pictures(recording), b = pictures(export)
        var seen: Set<Int> = []
        for i in 0..<Int(Self.seconds * 5) {
            let t = Double(i) / 5 + 0.01, before = read(try await picture(a, t)), after = read(try await picture(b, t))
            for n in Self.secrets.indices {
                if shows(n, before) { seen.insert(n) }
                XCTAssertFalse(shows(n, after), "secret \(n) can be read at \(t)")
            }
        }
        XCTAssertEqual(seen.count, Self.secrets.count, "readable in the recording: \(seen.sorted())")
        guard testRun?.failureCount == 0 else { throw XCTSkip("not right") }
    }

    /// The app's own list of what was found, drawn off screen.
    private func panel(_ movie: URL) async throws -> CGImage {
        let e = EditorModel(await TakeLibrary.item(movie))
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        defer { e.close() }
        let part = CGSize(width: 206, height: 370), scale: CGFloat = 1.5
        let host = NSHostingView(rootView: KeysSection(edit: e).buttonStyle(.pill).padding(8).frame(width: part.width, height: part.height, alignment: .top)
            .clipped().background(Color(white: 0.11)).preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: part)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(700))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(part.width * scale), pixelsHigh: Int(part.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = part
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.cgImage)
    }

    // MARK: The film

    /// First the recording as it is, then the same seconds of the export.
    private func compose(_ recording: URL, _ export: URL, _ panel: CGImage, to out: URL, look: URL?) async throws {
        try? FileManager.default.removeItem(at: out)
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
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
        let a = pictures(recording), b = pictures(export), part = Int(Self.seconds * Double(Self.fps))
        for i in 0..<part * 2 {
            let after = i >= part, t = Double(i % part) / Double(Self.fps)
            let image = try await picture(after ? b : a, t)
            let buffer = Self.buffer(Self.size) { c in
                Self.fill(c, CGRect(origin: .zero, size: Self.size), 0x14161b)
                Self.say(c, after ? "What you export" : "Your recording", 28, 54, 52, after ? 0x57d98a : 0xffffff, bold: true)
                Self.say(c, after ? "Keys and codes are covered. Check before you post." : "OpenCam covers its keys before you share it.", 28, 106, 30, 0xc3c9d4)
                let v = Self.video, at = AVMakeRect(aspectRatio: CGSize(width: image.width, height: image.height), insideRect: v)
                c.draw(image, in: CGRect(x: at.minX, y: Self.size.height - at.maxY, width: at.width, height: at.height))
                let side = CGRect(x: 944, y: v.minY, width: CGFloat(panel.width), height: CGFloat(panel.height))
                if after {
                    c.draw(panel, in: CGRect(x: side.minX, y: Self.size.height - side.maxY, width: side.width, height: side.height))
                } else {
                    Self.fill(c, side, 0x1c1f26, 16)
                    for (n, words) in ["Every key", "and code", "can be read."].enumerated() { Self.say(c, words, side.minX + 28, side.midY - 52 + CGFloat(n) * 52, 38, 0xffb454, bold: true) }
                }
            }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(Self.fps))))
            if let look, i % 30 == 0 {
                try FileManager.default.createDirectory(at: look, withIntermediateDirectories: true)
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                let shot = CIContext().createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(origin: .zero, size: Self.size))!
                CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
                try NSBitmapImageRep(cgImage: shot).representation(using: .png, properties: [:])?.write(to: look.appendingPathComponent(String(format: "film-%04.1f.png", Double(i) / Double(Self.fps))))
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
}
