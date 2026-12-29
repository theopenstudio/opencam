import AVFoundation
import AppKit
import Document
@testable import Render
import Vision
import XCTest

/// Small made-up screen recordings, looked at, and then checked picture by picture: where the secret is drawn, it is covered. No windows.
final class KeyScanTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")

    /// The first reading after a restart is slow: once for all of them.
    override class func setUp() {
        let c = CGContext(data: nil, width: 200, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let ask = VNRecognizeTextRequest()
        ask.recognitionLevel = .accurate
        try? VNImageRequestHandler(cgImage: c.makeImage()!).perform([ask])
    }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ftc-keys-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Made-up screens

    private let key = "sk_" + "live_" + "4eC39HqLyj" + "WZpkXM12a8Rt"
    private let token = "gh" + "p_" + "Zq81LmP0xY7qW3eR5tY9uI2oA4sD6fG8hJ1k"

    /// Places are from the top left, in pixels.
    private enum Item {
        case text(String, CGFloat, CGFloat, secret: String? = nil)
        case fill(CGRect, CGFloat)
        case cursor(CGFloat, CGFloat)
    }

    /// The boxes of the secrets as drawn, by their name.
    private typealias Drawn = [(name: String, box: CGRect)]

    private func draw(_ items: [Item], in c: CGContext, size: CGSize, font: NSFont, dark: Bool) -> Drawn {
        var drawn: Drawn = []
        c.setFillColor(CGColor(gray: dark ? 0.11 : 0.97, alpha: 1))
        c.fill(CGRect(origin: .zero, size: size))
        for item in items {
            switch item {
            case .text(let s, let x, let y, let secret):
                let attributes: [NSAttributedString.Key: Any] = [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: dark ? 0.86 : 0.1, alpha: 1)]
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes))
                let base = size.height - y - font.ascender
                c.textPosition = CGPoint(x: x, y: base)
                CTLineDraw(line, c)
                if let secret, let r = s.range(of: secret, options: .backwards) {
                    let part = CTLineCreateWithAttributedString(NSAttributedString(string: secret, attributes: attributes))
                    let before = CTLineGetOffsetForStringIndex(line, NSRange(r, in: s).location, nil)
                    c.textPosition = .zero
                    let ink = CTLineGetImageBounds(part, c)
                    let box = CGRect(x: x + before + ink.minX, y: size.height - base - ink.maxY, width: ink.width, height: ink.height)
                    // Only what is in the picture can be read.
                    let seen = box.intersection(CGRect(origin: .zero, size: size))
                    if !seen.isNull, seen.height > box.height * 0.6 { drawn.append((secret, seen)) }
                }
            case .fill(let r, let gray):
                c.setFillColor(CGColor(gray: gray, alpha: 1))
                c.fill(CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height))
            case .cursor(let x, let y):
                let p = CGMutablePath(), top = size.height - y
                p.addLines(between: [CGPoint(x: x, y: top), CGPoint(x: x, y: top - 22), CGPoint(x: x + 6, y: top - 17), CGPoint(x: x + 16, y: top - 16)])
                p.closeSubpath()
                c.addPath(p)
                c.setFillColor(CGColor(gray: 0, alpha: 1))
                c.setStrokeColor(CGColor(gray: 1, alpha: 1))
                c.drawPath(using: .fillStroke)
            }
        }
        return drawn
    }

    /// A movie of these screens, and what of the secrets is where in each picture.
    private func movie(_ width: Int, _ height: Int, fps: Int = 30, seconds: Double, font: CGFloat = 16, dark: Bool = false, _ screen: (Double) -> [Item]) async throws -> (URL, [(at: Double, drawn: Drawn)]) {
        let url = dir.appendingPathComponent(UUID().uuidString + ".mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                                                                          AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: width * height * 8]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let face = NSFont.monospacedSystemFont(ofSize: font, weight: .regular)
        var truth: [(Double, Drawn)] = []
        for n in 0..<Int((seconds * Double(fps)).rounded()) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &made)
            let buffer = try XCTUnwrap(made)
            CVPixelBufferLockBaseAddress(buffer, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            let at = Double(n) / Double(fps)
            truth.append((at, draw(screen(at), in: c, size: CGSize(width: width, height: height), font: face, dark: dark)))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue((seconds * Double(fps)).rounded()), timescale: CMTimeScale(fps)))
        await writer.finishWriting()
        return (url, truth)
    }

    /// At every picture where a secret is drawn, one of what was found holds all of it.
    private func assertCovered(_ found: [FoundKey], _ truth: [(at: Double, drawn: Drawn)], _ size: CGSize, from: (Double, String) -> Bool = { _, _ in true }, file: StaticString = #filePath, line: UInt = #line) {
        var missed: [String] = [], checked = 0
        for (at, drawn) in truth {
            for d in drawn where from(at, d.name) {
                checked += 1
                let t = at + 0.001
                let held = found.contains { f in
                    f.spans.contains { s in
                        guard s.covers(t), let b = s.box(at: t) else { return false }
                        return CGRect(x: b.x * size.width, y: b.y * size.height, width: b.width * size.width, height: b.height * size.height).insetBy(dx: -1, dy: -1).contains(d.box)
                    }
                }
                if !held {
                    let near = found.compactMap { $0.box(at: t) }.map { "\(Int($0.x * size.width)),\(Int($0.y * size.height)) \(Int($0.width * size.width))x\(Int($0.height * size.height))" }
                    missed.append(String(format: "%.3f: drawn %d,%d %dx%d, found ", at, Int(d.box.minX), Int(d.box.minY), Int(d.box.width), Int(d.box.height)) + near.joined(separator: " | "))
                }
            }
        }
        XCTAssertGreaterThan(checked, 0, file: file, line: line)
        XCTAssertTrue(missed.isEmpty, "\(missed.count) of \(checked) pictures not covered. " + missed.prefix(6).joined(separator: "; "), file: file, line: line)
    }

    private func look(_ url: URL) async throws -> [FoundKey] {
        let started = Date()
        let found = try await KeyScan.look(at: url) { _ in }
        print("KeyScan took \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        return found
    }

    private func list(_ found: [FoundKey]) -> String { found.map { "\($0.name) \($0.spans.map { String(format: "%.2f-%.2f", $0.start, $0.end) })" }.joined(separator: ", ") }

    private let words = ["The quick brown fox jumps over the lazy dog", "Meeting notes for the design review", "Open the settings panel and pick a theme", "Build finished without any warnings",
                         "Deploy to staging after lunch", "Twelve files changed, three were removed", "Remember to water the plants on Friday", "Shipping costs are shown at checkout"]

    private func page(_ lines: Int, x: CGFloat = 80, top: CGFloat = 60, step: CGFloat = 34, from: Int = 0) -> [Item] {
        (0..<lines).map { .text(words[($0 + from) % words.count], x, top + step * CGFloat($0)) }
    }

    // MARK: The cases

    func testStandsStillThenGoes() async throws {
        let (url, truth) = try await movie(1280, 720, seconds: 2) { t in
            t < 1.2 ? page(4) + [.text("STRIPE_KEY=" + key, 80, 300, secret: key)] : page(10, from: 3)
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 1280, height: 720))
        XCTAssertEqual(found.count, 1, list(found))
        XCTAssertEqual(found.first?.name, "Stripe key")
        XCTAssertLessThan(found.first?.spans.last?.end ?? 9, 1.6, "not long after it has gone")
    }

    func testFastUnevenScroll() async throws {
        // Steps in pixels, a new one each picture at 60 a second.
        let steps: [CGFloat] = [0, 3, 9, 17, 31, 44, 57, 61, 38, 12, 1, 0, 0, 5, 23, 49, 71, 65, 40, 27, 15, 7, 2, 1]
        var offsets: [CGFloat] = [0]
        for i in 1..<90 { offsets.append(offsets[i - 1] + (steps[i % steps.count] * 0.6).rounded()) }
        let (url, truth) = try await movie(2560, 1440, fps: 60, seconds: 1.5, font: 26) { t in
            let y = offsets[min(89, Int((t * 60).rounded()))]
            return (0..<60).map { i in
                i == 22 ? .text("export API_TOKEN=" + token, 160, 120 + CGFloat(i) * 52 - y, secret: token) : .text(words[i % words.count], 160, 120 + CGFloat(i) * 52 - y)
            }
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 2560, height: 1440))
        XCTAssertEqual(found.count, 1, list(found))
    }

    func testShowsForAMomentBetweenTwoPages() async throws {
        let (url, truth) = try await movie(1280, 720, seconds: 1.5) { t in
            if t < 0.7 { return page(10) }
            if t < 0.95 { return page(3, from: 2) + [.text("token " + token, 80, 400, secret: token), .text("Settings for this account", 80, 460)] }
            return page(10, from: 5)
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 1280, height: 720))
        XCTAssertEqual(found.count, 1, list(found))
    }

    func testDraggedWindow() async throws {
        let (url, truth) = try await movie(1280, 720, seconds: 2) { t in
            let k = CGFloat(max(0, min(1, (t - 0.6) / 0.9)))
            // A window moves by whole pixels.
            let x = (60 + 520 * k + (k > 0 && k < 1 ? 7 * CGFloat(sin(t * 40)) : 0)).rounded(), y = (80 + 300 * k * k).rounded()
            return page(3, x: 700, top: 30) + [.fill(CGRect(x: x, y: y, width: 620, height: 200), 1), .fill(CGRect(x: x, y: y, width: 620, height: 30), 0.82),
                                               .text("Environment", x + 20, y + 60), .text("KEY=" + key, x + 20, y + 110, secret: key)]
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 1280, height: 720))
        XCTAssertEqual(found.count, 1, list(found))
    }

    func testTypedLetterByLetter() async throws {
        let (url, truth) = try await movie(1280, 720, seconds: 3) { t in
            let n = max(0, min(key.count, Int((t - 0.3) / 0.06)))
            let typed = String(key.prefix(n))
            return page(3) + [.text("$ export STRIPE_KEY=" + typed, 80, 300, secret: n >= 10 ? typed : nil)]
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 1280, height: 720))
        XCTAssertEqual(found.count, 1, list(found))
    }

    func testShownTwice() async throws {
        let (url, truth) = try await movie(1280, 720, seconds: 2.6) { t in
            if t < 0.7 { return page(3) + [.text("STRIPE_KEY=" + key, 80, 300, secret: key)] }
            if t < 1.8 { return page(10, from: 4) }
            return page(2) + [.text("Your key is " + key, 300, 500, secret: key)]
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 1280, height: 720))
        XCTAssertEqual(found.count, 1, list(found))
        XCTAssertEqual(found.first?.spans.count, 2, list(found))
    }

    func testOrdinaryTextGivesNothing() async throws {
        let (url, _) = try await movie(1280, 720, seconds: 1.2) { t in
            page(8, top: t < 0.6 ? 60 : 110) + [.text("Forgot password?", 80, 500), .text("commit 9fceb02d0ae598e95dc970b74767f19372d61af8", 80, 540), .text("Total: $1,299.00 due 12/28/2026", 80, 580)]
        }
        let found = try await look(url)
        XCTAssertTrue(found.isEmpty, list(found))
    }

    func testCursorMovesOverIt() async throws {
        let (url, truth) = try await movie(1280, 720, seconds: 2) { t in
            page(4) + [.text("STRIPE_KEY=" + key, 80, 300, secret: key), .cursor(60 + CGFloat(t) * 250, 296 + CGFloat(sin(t * 6)) * 6)]
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 1280, height: 720))
        XCTAssertEqual(found.count, 1, list(found))
    }

    func testSmallTextOnADarkScreen() async throws {
        let (url, truth) = try await movie(1280, 720, seconds: 1.6, font: 13, dark: true) { t in
            let y: CGFloat = t < 0.8 ? 0 : CGFloat(Int((t - 0.8) * 30) * 9)
            return page(4, top: 40 - y + 9 * 0, step: 20) + [.text("OPENAI_API_KEY=" + key, 80, 320 - y, secret: key), .text("Password: Xk9#mP2vL7", 80, 360 - y, secret: "Xk9#mP2vL7")]
        }
        let found = try await look(url)
        assertCovered(found, truth, CGSize(width: 1280, height: 720))
        XCTAssertEqual(found.count, 2, list(found))
    }

    /// Lists of codes of every usual shape, as they are read from a picture: all of each list is covered.
    func testListsOfCodes() async throws {
        var seed: UInt64 = 7
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let letters = Array("abcdefghijkmnpqrstuvwxyz23456789"), hex = Array("0123456789abcdef"), digits = Array("0123456789")
        func some(_ a: [Character], _ n: Int) -> String { String((0..<n).map { _ in a[next(a.count)] }) }
        let made = ["m4d3u-p7k2q", "m4d3u-p9x5r", "m4d3u-t2w8z", "m4d3u-h8j4c"]
        let lists: [[String]] = [made] + (0..<11).map { n in
            (0..<8).map { _ in
                switch n % 5 {
                case 0: some(letters, 5) + "-" + some(letters, 5)
                case 1: some(hex, 5) + "-" + some(hex, 5)
                case 2: some(digits, 4) + " " + some(digits, 4)
                case 3: some(letters, 4) + "-" + some(letters, 4) + "-" + some(letters, 4)
                default: some(digits, 8)
                }
            }
        }
        for size in [18.0, 26, 40] {
            let (url, truth) = try await movie(1280, 720, fps: 10, seconds: Double(lists.count), font: size) { t in
                let list = lists[min(Int(t + 0.001), lists.count - 1)]
                return [.text("Recovery codes", 80, 40)] + list.enumerated().map { .text($1, 80, 40 + size * 1.8 * Double($0 + 1), secret: $1) }
            }
            assertCovered(try await look(url), truth, CGSize(width: 1280, height: 720))
        }
    }

    func testStopsWhenCancelled() async throws {
        let (url, _) = try await movie(640, 360, seconds: 1) { _ in page(3) }
        let task = Task { try await KeyScan.look(at: url) { _ in } }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("it went on")
        } catch is CancellationError {}
    }
}
