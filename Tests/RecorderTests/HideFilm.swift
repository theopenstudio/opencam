import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI
import XCTest
@testable import Capture
@testable import Recorder

/// Makes the How to film "Hide apps and windows". Only `scripts/film/hide-from-screen.sh` runs it: it opens the made-up apps first.
/// Both pictures are real recordings by OpenCam of the same part of this monitor. Every app that is not made up is on the hidden list.
@MainActor
final class HideFilm: XCTestCase {
    private static let size = CGSize(width: 1280, height: 720), fps = 30, seconds = 12.6
    /// How big the made-up desk is, and when Chat is hidden.
    private static let desk = CGSize(width: 800, height: 500), hidesAt = 5.7
    /// From the bottom left, as in the script.
    private static let corner = CGPoint(x: 980, y: 420)

    func testMake() async throws {
        guard let work = ProcessInfo.processInfo.environment["FILM_WORK"], !work.isEmpty else { throw XCTSkip("no FILM_WORK") }
        let folder = URL(fileURLWithPath: work), look = ProcessInfo.processInfo.environment["FILM_LOOK"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        let (yours, theirs) = try await record(folder)
        try await safe(yours.0)
        try await safe(theirs.0)
        try await proves(yours, theirs)
        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/HowTo/Films/hide-from-screen.mp4")
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await compose(yours, theirs, to: out, look: look)
        print("film: \(out.path)")
    }

    // MARK: The two recordings

    private func record(_ folder: URL) async throws -> ((URL, Double), (URL, Double)) {
        let screen = NSScreen.screens[Int(ProcessInfo.processInfo.environment["FILM_SCREEN"] ?? "") ?? 0]
        let monitor = try XCTUnwrap(screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID), bounds = CGDisplayBounds(monitor)
        let part = CGRect(x: Self.corner.x, y: bounds.height - Self.corner.y - Self.desk.height, width: Self.desk.width, height: Self.desk.height)
        let over = part.offsetBy(dx: bounds.minX, dy: bounds.minY)
        let all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        XCTAssertEqual(all.applications.filter { $0.bundleIdentifier.hasPrefix("film.demo.") }.count, 3, "The made-up apps are not open")
        // Every app with a window there. Not all apps: macOS takes two seconds to leave out hundreds, and a quarter of a second for a few.
        let others = Set(all.windows.filter { $0.isOnScreen && $0.frame.intersects(over) }.compactMap { $0.owningApplication?.bundleIdentifier }.filter { !$0.isEmpty && !$0.hasPrefix("film.demo.") })
        // Those are left out. Any other window over the desk would be in the film, so then there is none. The mouse is one of Window Server's.
        let known = Set(all.applications.filter { others.contains($0.bundleIdentifier) || $0.bundleIdentifier.hasPrefix("film.demo.") }.map(\.processID))
        func strangers() -> Set<String> {
            guard let now = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return ["unknown"] }
            return Set(now.filter { w in
                guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let layer = w[kCGWindowLayer as String] as? Int, let box = w[kCGWindowBounds as String] as? NSDictionary,
                      let frame = CGRect(dictionaryRepresentation: box) else { return true }
                return !known.contains(pid) && layer > Int(CGWindowLevelForKey(.desktopWindow)) - 2 && frame.intersects(over)
            }.map { $0[kCGWindowOwnerName as String] as? String ?? "unknown" })
        }
        guard strangers().isEmpty else { XCTFail("A window of an unknown app (\(strangers().sorted().joined(separator: ", "))) is where the film is made. Try again later, or move the desk."); throw XCTSkip("not safe to film") }

        func recorder(_ name: String) async throws -> (SnippetRecorder, HideBoard, URL, Double) {
            let one = SnippetRecorder(), board = HideBoard(), movie = folder.appendingPathComponent(name + ".mov")
            board.isApp = { NSRunningApplication(processIdentifier: $0) != nil }
            board.list = HideList(apps: others)
            one.board = board
            one.onTrouble = { print("film: \(name): \($0)") }
            let files = TakeFiles(movie: movie, wav: folder.appendingPathComponent(name + ".wav"), folder: folder, baseName: name)
            try await one.start(.area(monitor, part), files: files, face: nil, sound: false, hide: [])
            for _ in 0..<100 where one.state != .recording { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(one.state, .recording, name)
            return (one, board, movie, Date().timeIntervalSince1970)
        }
        let a = try await recorder("yours"), b = try await recorder("theirs")
        try await Task.sleep(for: .milliseconds(700))
        let start = Date().timeIntervalSince1970
        try String(start).write(to: folder.appendingPathComponent("go"), atomically: true, encoding: .utf8)
        var seen = Set<String>()
        func wait(until t: Double) async throws { while Date().timeIntervalSince1970 < start + t { seen.formUnion(strangers()); try await Task.sleep(for: .milliseconds(50)) } }
        try await wait(until: Self.hidesAt)
        b.1.list.apps.insert("film.demo.chat")
        try await wait(until: Self.seconds + 0.6)
        for one in [a.0, b.0] {
            let done = expectation(description: "closed")
            one.onFinish = { _ in done.fulfill() }
            one.stop()
            await fulfillment(of: [done], timeout: 20)
        }
        guard seen.isEmpty else { XCTFail("Another window (\(seen.sorted().joined(separator: ", "))) came where the film is made. Nothing was kept. Try again."); throw XCTSkip("not safe to film") }
        return ((a.2, start - a.3), (b.2, start - b.3))
    }

    private func pictures(_ movie: URL) -> AVAssetImageGenerator {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        (g.requestedTimeToleranceBefore, g.requestedTimeToleranceAfter) = (.zero, .zero)
        return g
    }

    /// The bare edge of the desk is the same in every picture, so nothing else was ever in it.
    private func safe(_ movie: URL) async throws {
        let g = pictures(movie), length = try await AVURLAsset(url: movie).load(.duration).seconds
        func edge(_ image: CGImage) throws -> [UInt8] {
            let w = 80, h = 50
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let c = try XCTUnwrap(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return (0..<h).flatMap { y in (0..<w).filter { $0 < 2 || $0 > w - 3 || y < 2 || y > h - 3 }.flatMap { x in (0..<3).map { bytes[(y * w + x) * 4 + $0] } } }
        }
        var first: [UInt8]?
        for i in 0..<Int((length - 0.1) * 10) {
            let now = try edge(try await g.image(at: CMTime(value: CMTimeValue(i), timescale: 10)).image)
            if let first { XCTAssertLessThan(zip(first, now).map { abs(Int($0) - Int($1)) }.max() ?? 0, 24, "Something else was in the picture at \(Double(i) / 10)") }
            first = first ?? now
        }
    }

    /// Both recordings show the same until Chat is hidden. Then only the part with Chat differs, and there theirs has what is behind it.
    private func proves(_ yours: (URL, Double), _ theirs: (URL, Double)) async throws {
        let left = pictures(yours.0), right = pictures(theirs.0), chat = CGRect(x: 456, y: 96, width: 308, height: 338)
        func apart(_ t: Double) async throws -> (inside: Double, outside: Double, light: Double) {
            func bytes(_ g: AVAssetImageGenerator, _ from: Double) async throws -> [UInt8] {
                let image = try await g.image(at: CMTime(seconds: t + from, preferredTimescale: 600)).image
                var all = [UInt8](repeating: 0, count: 800 * 500)
                try XCTUnwrap(CGContext(data: &all, width: 800, height: 500, bitsPerComponent: 8, bytesPerRow: 800, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)).draw(image, in: CGRect(x: 0, y: 0, width: 800, height: 500))
                return all
            }
            let a = try await bytes(left, yours.1), b = try await bytes(right, theirs.1)
            var inside = 0, outside = 0, light = 0
            for y in 0..<500 { for x in 0..<800 {
                let d = abs(Int(a[y * 800 + x]) - Int(b[y * 800 + x])) > 30 ? 1 : 0
                // The window's shadow is near it.
                if chat.insetBy(dx: -40, dy: -50).contains(CGPoint(x: x, y: y)) { inside += d } else { outside += d }
                light += Int(b[y * 800 + x])
            } }
            return (Double(inside) / 400_000, Double(outside) / 400_000, Double(light) / 400_000)
        }
        for t in [0.5, 3, 5] {
            let now = try await apart(t)
            XCTAssertGreaterThan(now.light, 60, "The recording is black at \(t)")
            XCTAssertLessThan(now.inside + now.outside, 0.005, "They should be the same at \(t)")
        }
        // How long the old picture stays: it stands still until macOS has the new list.
        var gone = Self.hidesAt
        while gone < 8, try await apart(gone).inside < 0.05 { gone += 1 / 30 }
        print(String(format: "film: gone %.2f seconds after it was hidden", gone - Self.hidesAt))
        XCTAssertLessThan(gone - Self.hidesAt, 1.4, "Hiding took too long for the film. Try when this Mac is less busy.")
        for t in [7.2, 8.5, 11, 12.4] {
            let now = try await apart(t)
            XCTAssertGreaterThan(now.inside, 0.05, "Chat still shows at \(t)")
            XCTAssertLessThan(now.outside, 0.005, "Something else is gone at \(t)")
            print(String(format: "film: at %.1f, %.1f%% of the picture differs where Chat is, %.2f%% anywhere else", t, now.inside * 100, now.outside * 100))
        }
        guard testRun?.failureCount == 0 else { throw XCTSkip("the recordings are not right") }
    }

    // MARK: The film

    private func compose(_ yours: (URL, Double), _ theirs: (URL, Double), to out: URL, look: URL?) async throws {
        let store = UserDefaults(suiteName: "film-" + UUID().uuidString)!, board = HideBoard()
        var system = HideSystem()
        system.apps = { [OpenApp(pid: 10, id: "film.demo.chat", name: "Chat"), OpenApp(pid: 11, id: "film.demo.plan", name: "Launch plan")] }
        system.windows = { [] }
        system.there = { [] }
        system.watch = { _ in NSObject() }
        system.allowed = { true }
        let hidden = HiddenFromScreen(store: store, board: board, system: system, defaults: [], own: 99)
        hidden.look()

        let host = NSHostingView(rootView: FilmPicture(t: 0, yours: nil, theirs: nil, hidden: hidden).preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: Self.size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }

        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.size.width, AVVideoHeightKey: Self.size.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_800_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let left = pictures(yours.0), right = pictures(theirs.0)
        var gone = false
        for i in 0..<Int(Self.seconds * Double(Self.fps)) {
            let t = Double(i) / Double(Self.fps)
            func at(_ from: Double) -> CMTime { CMTime(seconds: t + from, preferredTimescale: 600) }
            let l = try await left.image(at: at(yours.1)).image, r = try await right.image(at: at(theirs.1)).image
            if t >= Self.hidesAt, !gone { hidden.hide(app: HiddenApp(id: "film.demo.chat", name: "Chat")); gone = true }
            host.rootView = FilmPicture(t: t, yours: l, theirs: r, hidden: hidden).preferredColorScheme(.dark)
            host.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(Self.size.width), pixelsHigh: Int(Self.size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = Self.size
            host.cacheDisplay(in: host.bounds, to: rep)
            let image = try XCTUnwrap(rep.cgImage)
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adaptor.pixelBufferPool), &made)
            let buffer = try XCTUnwrap(made)
            CVPixelBufferLockBaseAddress(buffer, [])
            CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(Self.size.width), height: Int(Self.size.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.draw(image, in: CGRect(origin: .zero, size: Self.size))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(Self.fps))))
            if let look, i % 20 == 0 {
                try FileManager.default.createDirectory(at: look, withIntermediateDirectories: true)
                try rep.representation(using: .png, properties: [:])?.write(to: look.appendingPathComponent(String(format: "film-%04.1f.png", t)))
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
}

/// One picture of the film. The menu's words come from the app's own menu.
private struct FilmPicture: View {
    let t: Double
    let yours: CGImage?, theirs: CGImage?
    let hidden: HiddenFromScreen

    private static let line = CGPoint(x: 640, y: 520)
    private var menu: Bool { t > 3.5 && t < 5.7 }
    private var inside: Bool { t > 4.4 && menu }
    private var words: String {
        t < 2.6 ? "You share your screen, and everyone sees your chat too."
            : t < 6.6 ? "Click the screen's name, then Hide an App, then Chat."
            : t < 9.2 ? "Chat is gone for everyone else. You still see it."
            : "New messages stay with you, and are not in the recording."
    }
    private var mouse: CGPoint {
        let stops: [(Double, CGPoint)] = [(2.7, .init(x: 760, y: 690)), (3.4, .init(x: 600, y: 522)), (3.8, .init(x: 600, y: 522)), (4.3, .init(x: 585, y: 566)), (4.7, .init(x: 585, y: 566)),
                                          (5.2, .init(x: 790, y: 566)), (5.8, .init(x: 790, y: 566)), (6.6, .init(x: 880, y: 700))]
        guard let next = stops.firstIndex(where: { $0.0 > t }) else { return stops.last!.1 }
        guard next > 0 else { return stops[0].1 }
        let (a, b) = (stops[next - 1], stops[next]), x = (t - a.0) / (b.0 - a.0), s = x * x * (3 - 2 * x)
        return CGPoint(x: a.1.x + (b.1.x - a.1.x) * s, y: a.1.y + (b.1.y - a.1.y) * s)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom)
            HStack(spacing: 24) { pane("What you see", yours); pane("What everyone else sees", theirs) }
                .padding(.horizontal, 28).padding(.top, 26)
            HideLine(name: "Main monitor", recording: true, said: hidden.said(HideScreen()), items: hidden.items(HideScreen()), hidden: hidden)
                .frame(width: 330).scaleEffect(1.25).position(Self.line)
            Text(words).font(.system(size: 27, weight: .medium)).frame(width: 1280).position(x: 640, y: 662).opacity(menu ? 0 : 1)
            if menu { list(hidden.items(HideScreen()), on: "Hide an App").frame(width: 270).offset(x: 440, y: 548) }
            if inside, case let .menu(_, items)? = hidden.items(HideScreen()).first { list(items, on: t > 5.1 ? "Chat" : nil).frame(width: 250).offset(x: 714, y: 548) }
            if t > 2.7, t < 6.6 { Image(nsImage: NSCursor.arrow.image).resizable().scaledToFit().frame(height: 34).position(x: mouse.x + 8, y: mouse.y + 14) }
        }
        .foregroundStyle(.white).frame(width: 1280, height: 720)
    }

    private func pane(_ title: String, _ image: CGImage?) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 21, weight: .semibold))
            Group { if let image { Image(decorative: image, scale: 1).resizable() } else { Color.black } }
                .frame(width: 600, height: 375).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)))
        }
    }

    private func list(_ items: [HideItem], on: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                switch item {
                case let .action(title, _, _): row(title, false, title == on)
                case let .menu(title, _): row(title, true, title == on)
                case let .note(title): row(title, false, false).opacity(0.5)
                case .line: Rectangle().fill(.white.opacity(0.18)).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 3)
                }
            }
        }
        .padding(6).background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 11)).overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.2)))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
    }

    private func row(_ title: String, _ more: Bool, _ on: Bool) -> some View {
        HStack { Text(title); Spacer(); if more { Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).opacity(0.7) } }
            .font(.system(size: 17)).padding(.horizontal, 10).frame(height: 29)
            .background(on ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
}
