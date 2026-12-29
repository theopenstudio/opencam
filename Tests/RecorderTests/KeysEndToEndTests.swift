import AppKit
import AVFoundation
@testable import Document
@testable import Recorder
@testable import Render
import Vision
import XCTest

/// A made-up screen recording with keys, codes and passwords all over it goes the whole way: looked at, covered, exported, and then the exported video is read. No windows, no sound.
@MainActor
final class KeysEndToEndTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // Put together from parts, so that no whole one is written here.
    private nonisolated static let stripe = "sk_" + "live_" + "4eC39HqLyj" + "WZpkXM12a8Rt", github = "gh" + "p_" + "Zq81LmP0xY7qW3eR5tY9uI2oA4sD6fG8hJ1k"
    private nonisolated static let hex = "9f8a7b6c5d4e3f2a" + "1b0c9d8e7f6a5b4c", database = "Tr0ub4dor" + "Mk92xQ", login = "vK7mQ2" + "xRt9Lp"
    private nonisolated static let backup = ["k3v9q-x7m2p", "t8r4w-n6j5h", "b2c7d-y9f3g", "m4p8s-q6v2z"], sms = "482 913", card = "4242 4242 " + "4242 4242"
    private nonisolated static var secrets: [String] { [stripe, github, hex, database, login, sms, card] + backup }

    /// The page there is at `t`: lines, and how far it is scrolled.
    private nonisolated static func page(_ t: Double) -> (lines: [String], scroll: CGFloat) {
        switch t {
        case ..<4:
            let env = ["# .env", "NODE_ENV=production", "PORT=3000", "STRIPE_SECRET_KEY=" + stripe, "LOG_LEVEL=info", "DATABASE_PASSWORD=" + database, "REGION=eu-west-1"]
            // Still for a second, then it scrolls, not evenly.
            return (env + (1...30).map { "# line \($0) of the notes about how this is set up" }, t < 1 ? 0 : CGFloat((t - 1) * (t - 1)) * 60)
        case ..<6: return (["Developer settings", "", "API key    " + hex, "", "Webhooks   3 active", "Version    2026-12-01"], 0)
        case ..<6.3: return (["Personal access tokens", "", "deploy", github], 0)
        case ..<8: return (["Wi-Fi", "", "Name       Studio", "Password   " + login, "", "Auto-join  on"], 0)
        case ..<10: return (["Recovery codes", "Keep these somewhere safe", ""] + backup + ["", "Download   Print"], 0)
        case ..<11: return (["Messages", "", "Your verification code is " + sms, "", "It works for ten minutes"], 0)
        default: return (["Payment", "", "Card number  " + card, "Expires      04/29"], 0)
        }
    }

    private nonisolated static func draw(_ c: CGContext, _ s: CGSize, _ t: Double) {
        c.setFillColor(CGColor(gray: 0.97, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
        let (lines, scroll) = page(t), k = s.width / 1920
        for (i, text) in lines.enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 22 * k, weight: .regular),
                                                                                                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.1, alpha: 1)]))
            c.textPosition = CGPoint(x: 120 * k, y: s.height - (120 + CGFloat(i) * 44 - scroll) * k)
            CTLineDraw(line, c)
        }
    }

    /// The take's movie as a screen recording is: 1920 wide, 30 pictures a second.
    private func film(_ movie: URL) async throws {
        try FileManager.default.removeItem(at: movie)
        let w = try AVAssetWriter(outputURL: movie, fileType: .mov), size = CGSize(width: 1920, height: 1080)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        let adapt = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
        w.add(input)
        guard w.startWriting() else { throw w.error ?? CocoaError(.fileWriteUnknown) }
        w.startSession(atSourceTime: .zero)
        for i in 0..<360 {
            while !input.isReadyForMoreMediaData { guard w.status == .writing else { throw w.error ?? CocoaError(.fileWriteUnknown) }; try await Task.sleep(for: .milliseconds(1)) }
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adapt.pixelBufferPool), &out)
            let frame = try XCTUnwrap(out)
            CVPixelBufferLockBaseAddress(frame, [])
            let c = try XCTUnwrap(CGContext(data: CVPixelBufferGetBaseAddress(frame), width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(frame), space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
            Self.draw(c, size, Double(i) / 30)
            CVPixelBufferUnlockBaseAddress(frame, [])
            guard adapt.append(frame, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)) else { throw w.error ?? CocoaError(.fileWriteUnknown) }
        }
        input.markAsFinished()
        await w.finishWriting()
    }

    private func read(_ image: CGImage) -> [String] {
        let ask = VNRecognizeTextRequest()
        ask.recognitionLevel = .accurate
        ask.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([ask])
        return (ask.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    /// Six letters of it in a row, however they were misread.
    private func shows(_ secret: String, in text: [String]) -> Bool {
        let s = KeyRules.fold(secret).filter { $0 != " " && $0 != "-" }, all = text.map { String(KeyRules.fold($0).filter { $0 != " " && $0 != "-" }) }
        // What every key of its kind starts with is no secret.
        let from = secret.contains("_") ? 7 : 0
        return stride(from: from, through: s.count - 6, by: 1).contains { i in all.contains { $0.contains(String(s[i..<i + 6])) } }
    }

    private func pictures(_ movie: URL) async throws -> [(Double, CGImage)] {
        let (media, t) = try await EditorModel.opened(await TakeLibrary.item(movie))
        let session = try ExportKind.mp4.session(media, t)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        let url = try XCTUnwrap(session.outputURL), maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        defer { try? FileManager.default.removeItem(at: url) }
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [(Double, CGImage)] = []
        for i in 0..<60 { out.append((Double(i) * 0.2 + 0.03, try await maker.image(at: CMTime(seconds: Double(i) * 0.2 + 0.03, preferredTimescale: 600)).image)) }
        return out
    }

    func testNothingCanBeReadInTheExport() async throws {
        let movie = try await DrawnTakes.make(dir, 1, title: "", wide: true, seconds: 12) { _, _, _ in }
        try await film(movie)
        try TakeStore.register(movie)
        try KeyTakes.isScreen(movie)
        let before = try SHA(movie)
        // As it is, all of it can be read. Else the test would say nothing.
        var seen: Set<String> = []
        for (_, image) in try await pictures(movie) { let text = read(image); for s in Self.secrets where shows(s, in: text) { seen.insert(s) } }
        XCTAssertEqual(seen.count, Self.secrets.count, "not readable without covers: \(Self.secrets.indices.filter { !seen.contains(Self.secrets[$0]) })")

        let finder = KeyFinder(isOn: { true }, mayLook: { true }, editor: { _ in nil }, place: { $0 })
        let found = await finder.check(movie)
        let keys = found?.files[movie.lastPathComponent]?.found ?? []
        XCTAssertGreaterThanOrEqual(keys.filter(\.isCovered).count, 8, "\(keys.map { "\($0.name) \($0.isCovered)" })")

        for (t, image) in try await pictures(movie) {
            let text = read(image)
            for (n, s) in Self.secrets.enumerated() where shows(s, in: text) { XCTFail("secret \(n) can be read at \(t)") }
        }
        // What is saved says nothing of what they are, and the recording is as it was.
        let saved = String(decoding: try JSONEncoder().encode(try Edit.load(for: movie)), as: UTF8.self)
        for (n, s) in Self.secrets.enumerated() { XCTAssertFalse(saved.contains(s), "secret \(n) is in the take's file") }
        XCTAssertEqual(try SHA(movie), before)
    }

    private func SHA(_ url: URL) throws -> Int { try Data(contentsOf: url).hashValue }
}
