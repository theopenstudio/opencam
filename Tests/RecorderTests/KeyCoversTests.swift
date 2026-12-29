import AVFoundation
import AppKit
@testable import Document
@testable import Recorder
@testable import Render
import XCTest

/// Made-up takes with a "key" in the screen's picture: a magenta and green checkerboard. Covered, not one of its pixels is in the video.
enum KeyTakes {
    /// Where the key is in the screen's picture, from the top left.
    static let spot = CGRect(x: 0.55, y: 0.3, width: 0.2, height: 0.08)

    static func box(_ dx: Double = 0) -> Blur.Box { .init(x: spot.minX + dx, y: spot.minY, width: spot.width, height: spot.height) }

    static func key(_ start: Double = 0, _ end: Double = 6, sure: Bool = true, places: [Blur.Key]? = nil) -> FoundKey {
        FoundKey(kind: .key, name: "Made-up key", sure: sure, spans: [.init(start: start, end: end, places: places ?? [.init(at: start, box: box())])])
    }

    static func screen(_ c: CGContext, _ s: CGSize, _ dx: Double = 0) {
        c.setFillColor(CGColor(gray: 0.92, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
        c.setFillColor(CGColor(gray: 0.6, alpha: 1))
        for i in stride(from: 0.0, to: 1, by: 0.1) { c.fill(CGRect(x: s.width * i, y: s.height * i, width: s.width * 0.05, height: s.height * 0.05)) }
        let r = spot.offsetBy(dx: dx, dy: 0)
        let box = CGRect(x: r.minX * s.width, y: (1 - r.maxY) * s.height, width: r.width * s.width, height: r.height * s.height), cell = 16.0
        c.saveGState(); c.clip(to: box)
        for i in 0...Int(box.width / cell) { for j in 0...Int(box.height / cell) {
            c.setFillColor((i + j) % 2 == 0 ? CGColor(red: 1, green: 0, blue: 1, alpha: 1) : CGColor(red: 0, green: 1, blue: 0, alpha: 1))
            c.fill(CGRect(x: box.minX + Double(i) * cell, y: box.minY + Double(j) * cell, width: cell, height: cell))
        } }
        c.restoreGState()
    }

    /// Said to be a screen recording, as a quick one is.
    @MainActor static func isScreen(_ movie: URL) throws {
        let take = Take(startedAt: Date(), duration: 6, video: .init(file: movie.lastPathComponent, width: 1280, height: 720, fps: 30, codec: "hevc", droppedFrames: 0),
                        audio: .init(file: movie.deletingPathExtension().lastPathComponent + ".WAV", device: "Mic", sampleRate: 48000),
                        camera: Take.ofScreen, segments: [.init(start: 0, end: 6, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: [])
        try TakeStore.update(movie) { $0.recording = take }
    }

    /// A quick screen recording: its own movie is the screen.
    @MainActor static func quick(_ dir: URL, _ n: Int, seconds: Double = 6) async throws -> URL {
        let movie = try await DrawnTakes.make(dir, n, title: "", wide: true, seconds: seconds) { c, s, _ in screen(c, s) }
        try TakeStore.register(movie)
        try isScreen(movie)
        return movie
    }

    static func found(_ movie: URL, _ file: String, _ keys: [FoundKey]) throws {
        var edit = try Edit.load(for: movie), all = edit.keys ?? KeysFound()
        all.files[file] = .init(keys)
        edit.keys = all
        try edit.save(for: movie)
    }
}

@MainActor
final class KeyCoversTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func video(_ movie: URL, covered: Bool, _ times: [Double], _ with: (inout Timeline) -> Void) async throws -> [CGImage] {
        var (media, t) = try await EditorModel.opened(await TakeLibrary.item(movie))
        if !covered { media.keys = [:] }
        with(&t)
        let session = try ExportKind.mp4.session(media, t)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        let url = try XCTUnwrap(session.outputURL), maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        defer { try? FileManager.default.removeItem(at: url) }
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [CGImage] = []
        for time in times { out.append(try await maker.image(at: CMTime(seconds: time, preferredTimescale: 600)).image) }
        return out
    }

    private func pixels(_ image: CGImage) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: image.width * image.height * 4)
        p.withUnsafeMutableBytes { bytes in
            let c = CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return p
    }

    /// How much of the key can be seen, how much differs from the video with no cover, and how much of that is away from the cover.
    private func look(_ covered: CGImage, _ bare: CGImage) -> (seen: Int, was: Int, changed: Int, other: Int) {
        XCTAssertEqual(covered.width, bare.width); XCTAssertEqual(covered.height, bare.height)
        let a = pixels(covered), b = pixels(bare)
        var seen = 0, was = 0, changed = 0, rest: [(x: Int, y: Int)] = []
        var cover = (left: Int.max, top: Int.max, right: -1, bottom: -1)
        for i in stride(from: 0, to: min(a.count, b.count), by: 4) {
            let r = Int(a[i]), g = Int(a[i + 1]), l = Int(a[i + 2])
            if abs(r - g) > 70 { seen += 1 }
            if abs(Int(b[i]) - Int(b[i + 1])) > 70 { was += 1 }
            if abs(r - Int(b[i])) > 45 || abs(g - Int(b[i + 1])) > 45 || abs(l - Int(b[i + 2])) > 45 {
                changed += 1
                let at = (x: (i / 4) % covered.width, y: (i / 4) / covered.width)
                if abs(r - 41) > 30 || abs(g - 41) > 30 || abs(l - 43) > 30 { rest.append(at) } else {
                    cover = (min(cover.left, at.x), min(cover.top, at.y), max(cover.right, at.x), max(cover.bottom, at.y))
                }
            }
        }
        // Around the cover its edge blends into what is beside it.
        // A line of one pixel at a card's edge comes and goes from one render to the next: only what is wider counts.
        let all = Set(rest.map { $0.y * covered.width + $0.x }), w = covered.width
        let wide = rest.filter { p in [1, -1, w, -w].allSatisfy { all.contains(p.y * w + p.x + $0) } }
        let other = wide.filter { $0.x < cover.left - 4 || $0.x > cover.right + 4 || $0.y < cover.top - 4 || $0.y > cover.bottom + 4 }.count
        return (seen, was, changed, other)
    }

    /// `covered`: at that time the key is in the picture and must be covered. false: it isn't covered, and nothing differs.
    private func check(_ movie: URL, _ name: String, _ times: [(t: Double, covered: Bool)], line: UInt = #line, _ with: (inout Timeline) -> Void = { _ in }) async throws {
        let a = try await video(movie, covered: true, times.map(\.t), with), b = try await video(movie, covered: false, times.map(\.t), with)
        for (i, at) in times.enumerated() {
            let got = look(a[i], b[i])
            if let out = ProcessInfo.processInfo.environment["KEY_FRAMES"] {
                try NSBitmapImageRep(cgImage: a[i]).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name)-\(at.t).png"))
            }
            if at.covered {
                XCTAssertGreaterThan(got.was, 150, "\(name) \(at.t): the key is there without the cover", line: line)
                XCTAssertLessThan(got.seen, 5, "\(name) \(at.t): the key shows", line: line)
                XCTAssertLessThan(got.other, 20, "\(name) \(at.t): something but the cover changed", line: line)
            } else {
                XCTAssertLessThan(got.changed, 40, "\(name) \(at.t): nothing is covered now", line: line)
            }
        }
    }

    /// The movie is the screen, nothing else is edited, and the cover is there only for its time. Show it gives the picture back.
    func testQuickRecording() async throws {
        let movie = try await KeyTakes.quick(dir, 1)
        try KeyTakes.found(movie, movie.lastPathComponent, [KeyTakes.key(1, 3)])
        try await check(movie, "quick", [(0.5, false), (1.1, true), (2, true), (2.9, true), (4.5, false)])
        var shown = KeyTakes.key(1, 3)
        shown.choice = .show
        try KeyTakes.found(movie, movie.lastPathComponent, [shown])
        let back = try await video(movie, covered: true, [2]) { _ in }
        XCTAssertGreaterThan(look(back[0], back[0]).seen, 150)
    }

    /// A screen beside the camera: layouts that change midway, smoothly, with a crop, then the frame made tall.
    func testBesideTheCamera() async throws {
        let movie = try await DrawnTakes.make(dir, 2, title: "", wide: true, seconds: 6) { c, s, _ in
            c.setFillColor(CGColor(gray: 0.5, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
        }
        let screen = try await DrawnTakes.make(dir.appendingPathComponent("screens"), 2, title: "", wide: true, seconds: 6) { c, s, _ in KeyTakes.screen(c, s) }
        try FileManager.default.moveItem(at: screen, to: SceneFile.screenURL(for: movie))
        try TakeStore.register(movie)
        let has: [CardSource] = [.me, .screen(0)]
        func lay(_ a: Arrangement, _ f: FrameShape = .wide) -> SceneLayout { SceneLayout().arranged(a, has: has, main: .screen(0), f) }
        let close = lay(.solo).with(.screen(0)) { $0.crop = .init(x: 0.65, y: 0.34, zoom: 2.5) }
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: [.init(at: 0, scene: lay(.side)), .init(at: 2, scene: close), .init(at: 4, scene: lay(.round))]) }
        try KeyTakes.found(movie, SceneFile.screenURL(for: movie).lastPathComponent, [KeyTakes.key()])
        try await check(movie, "beside", [(1, true), (1.93, true), (2.07, true), (2.2, true), (3, true), (4.1, true), (5, true)]) { $0.smooth = true }
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .tall, changes: [.init(at: 0, scene: lay(.stack, .tall)), .init(at: 3, scene: SceneLayout().inMode(.overlay, .tall))]) }
        try await check(movie, "tall", [(1, true), (3.1, true), (5, true)]) { $0.smooth = true }
    }

    /// A part cut out before the key shows: the cover moves with the picture. And a recording added after has its own.
    func testCutAndAdded() async throws {
        let movie = try await KeyTakes.quick(dir, 3)
        try KeyTakes.found(movie, movie.lastPathComponent, [KeyTakes.key(3, 5)])
        // 1 to 2 is out: what was at 3 to 5 is at 2 to 4.
        try await check(movie, "cut", [(1.5, false), (2.2, true), (3.8, true), (4.5, false)]) { $0.cuts.append(.init(start: 1, end: 2, why: "Test")) }
        let added = try await KeyTakes.quick(dir, 4)
        var edit = try Edit.load(for: movie)
        edit.more = [.init(file: added.lastPathComponent, length: 6)]
        try edit.save(for: movie)
        try KeyTakes.found(movie, added.lastPathComponent, [KeyTakes.key(1, 2)])
        try await check(movie, "added", [(2, false), (4, true), (6.5, false), (7.5, true), (9, false)])
    }

    /// A key that moves across the screen is covered where it is.
    func testMovingCover() async throws {
        let speed = 0.05
        let movie = try await DrawnTakes.make(dir, 5, title: "", wide: true, seconds: 6) { c, s, t in KeyTakes.screen(c, s, (t - 3) * speed) }
        try TakeStore.register(movie)
        try KeyTakes.isScreen(movie)
        let places = [0.0, 6].map { Blur.Key(at: $0, box: KeyTakes.box(($0 - 3) * speed)) }
        try KeyTakes.found(movie, movie.lastPathComponent, [KeyTakes.key(places: places)])
        // At the moments a new picture comes: between them the picture is held.
        try await check(movie, "moving", [(0, true), (1.5, true), (3, true), (5, true)])
    }

    /// Two monitors, the key only on the second: it is covered when that one shows, also on the still it leaves behind in a smooth move.
    func testSecondMonitor() async throws {
        let movie = try await DrawnTakes.make(dir, 7, title: "", wide: true, seconds: 6) { c, s, _ in
            c.setFillColor(CGColor(gray: 0.5, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
        }
        for n in 0...1 {
            let made = try await DrawnTakes.make(dir.appendingPathComponent("screens\(n)"), 7, title: "", wide: true, seconds: 6) { c, s, _ in
                if n == 1 { KeyTakes.screen(c, s) } else { c.setFillColor(CGColor(gray: 0.8, alpha: 1)); c.fill(CGRect(origin: .zero, size: s)) }
            }
            try FileManager.default.moveItem(at: made, to: SceneFile.monitorURL(for: movie, n))
        }
        try TakeStore.register(movie)
        let has: [CardSource] = [.me, .screen(0), .screen(1)]
        let one = SceneLayout().arranged(.side, has: has, main: .screen(0), .wide), other = one.turned(to: .screen(1))
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: [.init(at: 0, scene: one), .init(at: 2, scene: other), .init(at: 4, scene: one)]) }
        try KeyTakes.found(movie, SceneFile.monitorURL(for: movie, 1).lastPathComponent, [KeyTakes.key()])
        try await check(movie, "monitor", [(1, false), (2.5, true), (3.5, true), (5.5, false)]) { $0.smooth = true }
        // While it leaves, whatever still shows of it is covered.
        let times = [1.95, 2.05, 2.15, 2.3, 3.95, 4.03, 4.08, 4.15, 4.25, 4.4]
        for (i, image) in try await video(movie, covered: true, times, { $0.smooth = true }).enumerated() {
            XCTAssertLessThan(look(image, image).seen, 5, "\(times[i])")
        }
    }

    /// A part of another take put in: what is covered there is covered here.
    func testInserted() async throws {
        let movie = try await KeyTakes.quick(dir, 8), other = try await KeyTakes.quick(dir, 9)
        try KeyTakes.found(movie, movie.lastPathComponent, [KeyTakes.key(0, 1)])
        try KeyTakes.found(movie, other.lastPathComponent, [KeyTakes.key(3, 5)])
        var edit = try Edit.load(for: movie)
        var t = Timeline()
        t.cuts = [.init(start: 2, end: 2, why: "Added", fill: .init(file: other.lastPathComponent, parts: [.init(start: 2, end: 5)]))]
        edit.timeline = t
        try edit.save(for: movie)
        // 2 to 5 of the other one is put in at 2: its 3 to 5 is at 3 to 5 here.
        try await check(movie, "inserted", [(0.5, true), (1.5, false), (2.5, false), (3.2, true), (4.8, true), (5.5, false)])
    }

    /// Still pictures read straight from a screen file, for thumbnails, are covered too.
    func testThumbnails() async throws {
        let movie = try await KeyTakes.quick(dir, 6)
        try KeyTakes.found(movie, movie.lastPathComponent, [KeyTakes.key()])
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        let raw = try await maker.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
        let home = await HomeStills.load(await TakeLibrary.item(movie))
        let small = await Thumbs.shared.picture(movie, 640)
        let (media, t) = try await EditorModel.opened(await TakeLibrary.item(movie))
        let camera = await media.cameraFrame(t, file: movie.lastPathComponent, at: 1, camera: 1, maxWidth: 1280)
        XCTAssertGreaterThan(look(raw, raw).seen, 150)
        for (name, image) in [("Home", home?.cgImage(forProposedRect: nil, context: nil, hints: nil)), ("Library", small), ("card and AI", camera)] {
            let image = try XCTUnwrap(image, name)
            XCTAssertLessThan(look(image, image).seen, 5, name)
        }
    }
}
