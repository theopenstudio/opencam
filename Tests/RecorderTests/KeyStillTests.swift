import AppKit
import ImageIO
@testable import Render
import Vision
import XCTest

/// Made-up screens as still pictures, covered for the `footage` tool, and then read again. No windows.
final class KeyStillTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("still-keys-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // Put together from parts, so that no whole one is written here.
    private let key = "sk_" + "live_" + "4eC39HqLyj" + "WZpkXM12a8Rt"
    /// Nothing says what it is, it only looks made by a machine.
    private let maybe = "Qx7mK2vR9t" + "Lp4WnB8sHd" + "3YcF6gJ1aE"

    private let plain = ["# notes about the setup", "PORT=3000", "REGION=eu-west-1", "Nothing else to see here"]

    // MARK: Pictures

    private func picture(_ lines: [String], _ width: Int = 1280, _ height: Int = 720) -> CGImage {
        let c = context(width, height)
        c.setFillColor(CGColor(gray: 0.97, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = NSFont.monospacedSystemFont(ofSize: 24, weight: .regular)
        for (i, text) in lines.enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.1, alpha: 1)]))
            c.textPosition = CGPoint(x: 80, y: CGFloat(height - 100 - i * 60))
            CTLineDraw(line, c)
        }
        return c.makeImage()!
    }

    private func context(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    }

    private func save(_ image: CGImage, _ name: String, orientation: Int? = nil) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let kind = (name.hasSuffix("jpg") ? "public.jpeg" : "public.png") as CFString
        let to = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, kind, 1, nil))
        CGImageDestinationAddImage(to, image, orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary })
        XCTAssertTrue(CGImageDestinationFinalize(to))
        return url
    }

    private func load(_ url: URL) throws -> CGImage {
        let from = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(from, 0, nil))
    }

    /// The picture's pixels, four to each, from the top left.
    private func pixels(_ image: CGImage) -> [UInt8] {
        let c = context(image.width, image.height)
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
    }

    private func read(_ image: CGImage) -> [String] {
        let ask = VNRecognizeTextRequest()
        ask.recognitionLevel = .accurate
        ask.usesLanguageCorrection = false
        ask.minimumTextHeight = 0
        try? VNImageRequestHandler(cgImage: image).perform([ask])
        return (ask.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    /// Six letters of it in a row, however they were misread. What every key of its kind starts with is no secret.
    private func shows(_ secret: String, in text: [String]) -> Bool {
        let s = KeyRules.fold(secret).filter { $0 != " " && $0 != "-" }, all = text.map { String(KeyRules.fold($0).filter { $0 != " " && $0 != "-" }) }
        return stride(from: secret.contains("_") ? 7 : 0, through: s.count - 6, by: 1).contains { i in all.contains { $0.contains(String(s[i..<i + 6])) } }
    }

    /// The box in the middle of where the secret was is black, and nothing outside its line changed.
    private func assertBoxOnly(_ before: CGImage, _ after: CGImage, line: Int, slack: Int = 0, file: StaticString = #filePath, at: UInt = #line) {
        let a = pixels(before), b = pixels(after), w = before.width
        // Line `line` has its baseline 100 + 60 * line from the top.
        let mine = (100 + 60 * line - 44)...(100 + 60 * line + 24)
        var black = 0, outside = 0
        for y in 0..<before.height {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if mine.contains(y) {
                    if b[i] == 0, b[i + 1] == 0, b[i + 2] == 0 { black += 1 }
                } else if (0..<3).contains(where: { abs(Int(a[i + $0]) - Int(b[i + $0])) > slack }) { outside += 1 }
            }
        }
        XCTAssertGreaterThan(black, 5000, "no solid black box", file: file, line: at)
        XCTAssertEqual(outside, 0, "changed outside the line of the secret", file: file, line: at)
    }

    // MARK: Covering

    func testASureKeyIsCovered() throws {
        let image = picture([plain[0], "STRIPE_SECRET_KEY=" + key, "", plain[2]])
        XCTAssertTrue(shows(key, in: read(image)), "not readable without a cover: the test would say nothing")
        let out = dir.appendingPathComponent("out.png")
        XCTAssertGreaterThanOrEqual(try KeyScan.cover([(save(image, "in.png"), out)]), 1)
        let after = try load(out)
        XCTAssertEqual([after.width, after.height], [1280, 720])
        XCTAssertFalse(shows(key, in: read(after)))
        XCTAssertTrue(read(after).contains { $0.contains("REGION") })
        assertBoxOnly(image, after, line: 1)
    }

    func testAHalfSureOneIsCoveredToo() throws {
        let image = picture([plain[0], plain[1], maybe, plain[3]])
        let hits = KeyRules.hits(in: read(image).map { KeyRules.Line($0, box: CGRect(x: 0, y: 0, width: 1, height: 0.05)) })
        XCTAssertEqual(hits.map(\.sure), [false], "the made-up one is meant to be half sure")
        let out = dir.appendingPathComponent("out.png")
        XCTAssertEqual(try KeyScan.cover([(save(image, "in.png"), out)]), 1)
        let after = try load(out)
        XCTAssertFalse(shows(maybe, in: read(after)))
        assertBoxOnly(image, after, line: 2)
    }

    func testAPictureWithNothingIsNotChanged() throws {
        let image = picture(plain, 900, 500)
        let out = dir.appendingPathComponent("out.png")
        XCTAssertEqual(try KeyScan.cover([(save(image, "in.png"), out)]), 0)
        let after = try load(out)
        XCTAssertEqual([after.width, after.height], [900, 500])
        XCTAssertEqual(pixels(after), pixels(image))
    }

    func testAJpgThatIsStoredTurnedIsCoveredUpright() throws {
        let image = picture([plain[0], "STRIPE_SECRET_KEY=" + key, "", plain[2]])
        // Stored a quarter turn to the left, and said to be shown turned back (orientation 6).
        let c = context(720, 1280)
        c.translateBy(x: 720, y: 0)
        c.rotate(by: .pi / 2)
        c.draw(image, in: CGRect(x: 0, y: 0, width: 1280, height: 720))
        let out = dir.appendingPathComponent("out.jpg")
        XCTAssertGreaterThanOrEqual(try KeyScan.cover([(save(c.makeImage()!, "in.jpg", orientation: 6), out)]), 1)
        let from = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(from) as String?, "public.jpeg")
        let after = try load(out)
        XCTAssertEqual([after.width, after.height], [1280, 720])
        XCTAssertFalse(shows(key, in: read(after)))
        XCTAssertTrue(read(after).contains { $0.contains("REGION") }, "not upright")
        assertBoxOnly(image, after, line: 1, slack: 60)
    }

    // MARK: Not done

    func testAnUnreadablePictureLeavesNothing() throws {
        let bad = dir.appendingPathComponent("bad.png"), good = try save(picture(plain), "good.png")
        try Data("not a picture".utf8).write(to: bad)
        let one = dir.appendingPathComponent("one.png"), two = dir.appendingPathComponent("two.png")
        XCTAssertThrowsError(try KeyScan.cover([(bad, one)]))
        XCTAssertThrowsError(try KeyScan.cover([(good, one), (bad, two)]))
        XCTAssertThrowsError(try KeyScan.cover([(good, one), (dir.appendingPathComponent("gone.png"), two)]))
        XCTAssertThrowsError(try KeyScan.cover([(good, one), (good, dir.appendingPathComponent("no/such/folder.png"))]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(), ["bad.png", "good.png"])
    }

    func testNeverWritesOverAPictureItReads() throws {
        let a = try save(picture(plain), "a.png"), b = try save(picture(plain), "b.png"), out = dir.appendingPathComponent("out.png")
        let link = dir.appendingPathComponent("link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: a)
        let before = try Data(contentsOf: a)
        for pairs in [[(a, a)], [(a, link)], [(a, out), (b, a)], [(a, out), (b, out)], [(a, dir.appendingPathComponent("out.gif"))], [(a, dir)]] {
            XCTAssertThrowsError(try KeyScan.cover(pairs.map { (from: $0.0, to: $0.1) })) { XCTAssertEqual(($0 as? KeyScan.NotCovered)?.badArguments, true) }
        }
        XCTAssertEqual(try Data(contentsOf: a), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: out.path))
    }

    // MARK: The program

    func testTheProgram() throws {
        let program = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("Recorder")
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: program.path), "No app beside the tests")
        func run(_ args: [String]) throws -> (code: Int32, out: String, err: String) {
            let p = Process(), out = Pipe(), err = Pipe()
            (p.executableURL, p.arguments, p.standardOutput, p.standardError) = (program, ["--cover-keys"] + args, out, err)
            try p.run()
            let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
        }
        let a = try save(picture(["STRIPE_SECRET_KEY=" + key]), "a.png"), b = try save(picture(plain), "b.jpg")
        let one = dir.appendingPathComponent("one.jpg"), two = dir.appendingPathComponent("two.png")
        let done = try run([a.path, one.path, b.path, two.path])
        XCTAssertEqual(done.code, 0, done.err)
        XCTAssertEqual(done.out, "{\"covered\": 1}\n")
        XCTAssertFalse(shows(key, in: read(try load(one))))
        XCTAssertEqual(try load(two).width, 1280)

        for args in [[], [a.path], [a.path, one.path, b.path], [a.path, a.path]] { XCTAssertEqual(try run(args).code, 2, "\(args.count)") }

        let three = dir.appendingPathComponent("three.png")
        let failed = try run([a.path, three.path, dir.appendingPathComponent("gone.png").path, dir.appendingPathComponent("four.png").path])
        XCTAssertEqual(failed.code, 1)
        XCTAssertEqual(failed.out, "")
        XCTAssertFalse(failed.err.isEmpty)
        XCTAssertFalse(shows(key, in: [failed.err]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: three.path))
    }
}
