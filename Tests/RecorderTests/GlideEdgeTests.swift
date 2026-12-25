import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import XCTest

/// The edges of smooth moves: masks on what comes, goes and moves by itself, other recordings, and cuts right next to a change.
/// What a mask hides is a checkerboard, so what shows of it can be counted.
@MainActor
final class GlideEdgeTests: XCTestCase {
    static let has: [CardSource] = [.me, .screen(0)]
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private func lay(_ a: Arrangement) -> SceneLayout { SceneLayout().arranged(a, has: Self.has, main: a == .solo ? .screen(0) : nil, .wide) }
    nonisolated static func checks(_ c: CGContext, _ s: CGSize, _ r: CGRect) {
        let b = CGRect(x: r.minX * s.width, y: (1 - r.maxY) * s.height, width: r.width * s.width, height: r.height * s.height)
        c.saveGState(); c.clip(to: b)
        for i in 0...Int(b.width / 24) { for j in 0...Int(b.height / 24) {
            c.setFillColor((i + j) % 2 == 0 ? CGColor(red: 1, green: 0, blue: 1, alpha: 1) : CGColor(red: 0, green: 1, blue: 0, alpha: 1)); c.fill(CGRect(x: b.minX + Double(i) * 24, y: b.minY + Double(j) * 24, width: 24, height: 24))
        } }
        c.restoreGState()
    }
    /// 30 pictures a second.
    private func film(_ url: URL, _ seconds: Double, _ gray: Double, _ secret: @escaping (Double) -> CGRect?) async throws {
        let size = CGSize(width: 1280, height: 720), w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1280, AVVideoHeightKey: 720])
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 1280, kCVPixelBufferHeightKey as String: 720])
        w.add(v); w.startWriting(); w.startSession(atSourceTime: .zero)
        for i in 0..<Int(seconds * 30) {
            while !v.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            var out: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, a.pixelBufferPool!, &out)
            CVPixelBufferLockBaseAddress(out!, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(out!), width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(out!), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.setFillColor(CGColor(gray: gray, alpha: 1)); c.fill(CGRect(origin: .zero, size: size))
            if let r = secret(Double(i) / 30) { Self.checks(c, size, r) }
            CVPixelBufferUnlockBaseAddress(out!, [])
            a.append(out!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        }
        v.markAsFinished(); w.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600)); await w.finishWriting()
    }
    private func take(_ name: String, seconds: Double = 6, scene: Bool = true, smooth: Bool? = true, camera: @escaping (Double) -> CGRect? = { _ in nil }, screen: ((Double) -> CGRect?)? = { _ in nil }, _ changes: [SceneFile.Change]) async throws -> EditMedia {
        let movie = dir.appendingPathComponent("\(name).mov")
        try await film(movie, seconds, 0.55, camera)
        if let screen { try await film(SceneFile.screenURL(for: movie), seconds, 0.95, screen) }
        if scene { try JSONEncoder().encode(SceneFile(frame: .wide, changes: changes, smooth: smooth)).write(to: SceneFile.url(for: movie)) }
        return try await EditMedia.open(movie: movie, wav: nil)
    }
    private func pics(_ m: EditMedia, _ t: Timeline, _ times: [Double]) async throws -> [CGImage] {
        let b = try m.build(t, pieces: m.pieces(t), picture: true, voice: false), g = AVAssetImageGenerator(asset: b.asset)
        g.videoComposition = b.video; (g.requestedTimeToleranceBefore, g.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [CGImage] = []
        for x in times { out.append(try await g.image(at: CMTime(seconds: x, preferredTimescale: 48000)).image) }
        return out
    }
    private func bytes(_ i: CGImage) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 960 * 540 * 4)
        let c = CGContext(data: &p, width: 960, height: 540, bitsPerComponent: 8, bytesPerRow: 960 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(i, in: CGRect(x: 0, y: 0, width: 960, height: 540)); return p
    }
    /// Pixels of the secret that show, with a lower bar for faded ones.
    private func seen(_ i: CGImage) -> Int { let p = bytes(i); var n = 0; for k in stride(from: 0, to: p.count, by: 4) where abs(Int(p[k]) - Int(p[k + 1])) > 40 { n += 1 }; return n }
    private func diff(_ a: CGImage, _ b: CGImage) -> Double { zip(bytes(a), bytes(b)).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(960 * 540 * 4) }
    private func box(_ s: SceneLayout, _ source: CardSource, _ r: CGRect, _ size: CGSize = CGSize(width: 1920, height: 1080), room: RoomLook? = nil) -> Blur.Box {
        let cam = CGSize(width: 1280, height: 720), sp = SceneCompositor.space(s, size: size, camera: cam, screen: cam, room: room, flipped: false), p = sp.places.first { $0.source == source }!.picture, q = r.insetBy(dx: -0.02, dy: -0.02)
        return .init(x: (p.minX + q.minX * p.width) / sp.size.width, y: (p.minY + q.minY * p.height) / sp.size.height, width: q.width * p.width / sp.size.width, height: q.height * p.height / sp.size.height)
    }
    private let moments = [2.95, 3.0, 3.05, 3.1, 3.15, 3.2, 3.25, 3.3, 3.35, 3.45]
    private func check(_ name: String, _ m: EditMedia, _ t: Timeline) async throws {
        var bare = t; bare.blurs = nil
        var cut = t; cut.smooth = false
        let a = try await pics(m, t, moments).map(seen), b = try await pics(m, cut, moments).map(seen), c = try await pics(m, bare, moments).map(seen)
        XCTAssertGreaterThan(c.max() ?? 0, 300, "\(name): there is something to hide")
        XCTAssertEqual(a, b.map { _ in 0 }, "\(name), smooth"); XCTAssertEqual(b, a.map { _ in 0 }, "\(name), cut")
    }

    /// The secret comes up at the change, and has a mask from then on. In a room, old and new layouts dissolve.
    func testMaskThatStartsAtTheChange() async throws {
        let r = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
        for source in Self.has { for roomy in [true, false] {
            let over = SceneLayout().inMode(.overlay, .wide), behind = SceneLayout().inMode(.background, .wide)
            var m = try await take("r\(source.word)\(roomy)", camera: { source == .me && $0 >= 2.99 ? r : nil }, screen: { source != .me && $0 >= 2.99 ? r : nil }, [.init(at: 0, scene: over), .init(at: 3, scene: behind)])
            var t = Timeline(), look: RoomLook?
            if roomy { look = SizedTakes.room(); m.room = look; t.room = .init(id: look!.id, name: "x", at: 0) }
            let size = m.frameSize(t)
            t.blurs = [Blur(.box, box: box(behind, source, r, size, room: look), from: 3, to: 6)]
            try await check("starts at change, \(source.word), room \(roomy), over to behind", m, t)
        } }
    }
    /// One moving mask that follows a moving secret.
    func testMovingMask() async throws {
        let speed = 0.3, at = { (t: Double) in CGRect(x: 0.1 + (t - 2) * speed, y: 0.4, width: 0.15, height: 0.2) }
        for (name, a, b, roomy) in [("side to me", lay(.side), SceneLayout(), false), ("side to beside", lay(.side), lay(.beside), false), ("over to behind in a room", SceneLayout().inMode(.overlay, .wide), SceneLayout().inMode(.background, .wide), true)] {
            var m = try await take(name.replacingOccurrences(of: " ", with: ""), screen: { at($0) }, [.init(at: 0, scene: a), .init(at: 3, scene: b)])
            var t = Timeline(), look: RoomLook?
            if roomy { look = SizedTakes.room(); m.room = look; t.room = .init(id: look!.id, name: "x", at: 0) }
            let size = m.frameSize(t)
            // One before and one after, each as it was drawn in its layout.
            func mask(_ s: SceneLayout, _ from: Double, _ to: Double, _ until: Double) -> Blur { var x = Blur(.box, box: box(s, .screen(0), at(from), size, room: look), from: from, to: to); x.moves = true; x.keys = [.init(at: from, box: box(s, .screen(0), at(from), size, room: look)), .init(at: until, box: box(s, .screen(0), at(until), size, room: look))]; return x }
            t.blurs = b.isJustMe ? [mask(a, 0, 6, 6)] : [mask(a, 0, 3, 6), mask(b, 3, 6, 6)]
            try await check("moving secret, \(name)", m, t)
        }
    }

    private func say(_ s: [Glide.Step]) -> String { s.map { "\(String(format: "%.4f", $0.at)) \($0.scene.arrangement?.rawValue ?? $0.scene.mode.rawValue) \($0.kind)" }.joined(separator: " | ") }

    /// Footage, or another recording, right after a change.
    func testIntoAnother() async throws {
        let one = try await take("one", [.init(at: 0, scene: lay(.side)), .init(at: 2.9, scene: SceneLayout())])
        var clip = try await take("clip", seconds: 3, scene: false, camera: { _ in CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9) }, screen: nil, [])
        clip.isFootage = true
        var m = one; m.fills = ["library/x": clip]
        var t = Timeline(); t.cuts = [.init(start: 3, end: 3, why: "Added", fill: .init(file: "library/x", parts: [.init(start: 0, end: 2)]))]
        var cut = t; cut.smooth = false
        XCTAssertEqual(Glide.stops(m.glides(t, m.pieces(t)), at: 3.1).count, 1, say(m.glides(t, m.pieces(t))))
        let times = [3.02, 3.1, 3.2, 3.28, 3.35], a = try await pics(m, t, times), b = try await pics(m, cut, times)
        for (x, y) in zip(a, b) { XCTAssertEqual(diff(x, y), 0, "footage is there at once") }
        let next = try await take("next", seconds: 3, camera: { _ in CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9) }, [.init(at: 0, scene: SceneLayout())])
        var j = try await take("first", seconds: 3, [.init(at: 0, scene: lay(.side)), .init(at: 2.9, scene: SceneLayout())])
        j.more = [(next.length, next)]
        var c = Timeline(); c.smooth = false
        let x = try await pics(j, Timeline(), times), y = try await pics(j, c, times)
        for (x, y) in zip(x, y) { XCTAssertEqual(diff(x, y), 0, "so is another recording") }
    }

    /// A part played from another recording, divided a hair before a change in it.
    func testDividedNearAChange() async throws {
        let main = try await take("main", [.init(at: 0, scene: SceneLayout())]), other = try await take("other", [.init(at: 0, scene: lay(.side)), .init(at: 3, scene: lay(.round)), .init(at: 4, scene: SceneLayout())])
        var m = main; m.fills = ["other.mov": other]
        for gap in [0, 1e-12, 0.0005, 0.0015] {
            var t = Timeline(); t.cuts = [.init(start: 0, end: 6, why: "Part", fill: .init(file: "other.mov", parts: [.init(start: 1, end: 3 - gap), .init(start: 3 - gap, end: 6)]))]
            var cut = t; cut.smooth = false
            let s = m.glides(t, m.pieces(t)), times = [2.2, 2.38, 2.42, 2.9, 3.02, 3.1], a = try await pics(m, t, times), b = try await pics(m, cut, times)
            XCTAssertEqual(s.map(\.kind), [.cut, .move, .move], say(s)); XCTAssertGreaterThan(diff(a[0], b[0]), 1)
            for i in [2, 3] { XCTAssertEqual(diff(a[i], b[i]), 0, "\(gap) \(times[i])") }
        }
        // In a joined recording, a cut that ends exactly at a change.
        // The change is where the cut ends, as the timeline has it: 6 + x, and x in the file.
        var x = 2.0
        while true { x += 0.1; let back: Double = (6.0 + x) - 6.0; if back < x { break } }
        let tail = try await take("tail", [.init(at: 0, scene: lay(.beside)), .init(at: 1.1, scene: lay(.side)), .init(at: x, scene: lay(.round))])
        var j = try await take("head", [.init(at: 0, scene: SceneLayout())])
        j.more = [(tail.length, tail)]
        var t = Timeline(); t.cuts = [.init(start: 5, end: 6 + x, why: "Cut")]
        var cut = t; cut.smooth = false
        let times = [4.9, 5.02, 5.1, 5.2, 5.3, 5.45], p = try await pics(j, t, times), q = try await pics(j, cut, times)
        for (i, (x, y)) in zip(p, q).enumerated() { XCTAssertEqual(diff(x, y), 0, "\(times[i]) \(say(j.glides(t, j.pieces(t))))") }
    }


    /// What is hidden at 3 shows nothing from after that, and what comes at 3 nothing from before, in the editor and in the export. Also with a cut in the middle of the move.
    func testNothingFromAfterItLeft() async throws {
        let r = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), g = CardSource.guest("g")
        let after: (Double) -> CGRect? = { $0 >= 3 ? r : nil }, before: (Double) -> CGRect? = { $0 < 3 ? r : nil }
        let guest = dir.appendingPathComponent("g.mov")
        try await film(guest, 6, 0.95, after)
        let me = SceneLayout().arranged(.solo, has: [.me], main: .me, .wide), three = SceneLayout().arranged(.stage, has: [.me, .screen(0), g], .wide), two = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide)
        let all: [(String, EditMedia, Timeline)] = [
            ("screen", try await take("a", screen: after, [.init(at: 0, scene: lay(.side)), .init(at: 3, scene: me)]), Timeline()),
            ("screen, whole", try await take("b", screen: after, [.init(at: 0, scene: lay(.round)), .init(at: 3, scene: SceneLayout())]), Timeline()),
            ("me", try await take("c", camera: after, [.init(at: 0, scene: lay(.side)), .init(at: 3, scene: lay(.solo))]), Timeline()),
            ("a screen that comes", try await take("d", screen: before, [.init(at: 0, scene: SceneLayout()), .init(at: 3, scene: lay(.side))]), Timeline()),
            ("guest", try await take("e", [.init(at: 0, scene: three), .init(at: 3, scene: two)]), {
                var t = Timeline(); t.guests = [Guest(id: "g", name: "g", pictures: ["e.mov": [.init(file: "g.mov", offset: 0, length: 6)]])]; return t
            }()),
        ]
        let times = [2.9, 2.967, 3.0, 3.034, 3.067, 3.1, 3.2, 3.3, 3.367, 3.4]
        for (name, m, t) in all {
            for cut in [false, true] {
                var t = t
                if cut { t.cuts = [.init(start: 3.1, end: 3.6, why: "Cut")] }
                XCTAssertTrue(m.glides(t, m.pieces(t)).contains { $0.kind == .move }, name)
                let shown = try await pics(m, t, times).map(seen)
                XCTAssertEqual(shown, times.map { _ in 0 }, "\(name), cut \(cut)")
            }
            let session = try ExportKind.mp4.session(m, t); await session.export()
            XCTAssertEqual(session.status, .completed)
            let url = try XCTUnwrap(session.outputURL), maker = AVAssetImageGenerator(asset: AVURLAsset(url: url)); defer { try? FileManager.default.removeItem(at: url) }
            (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
            var out: [Int] = []
            for x in times { out.append(seen(try await maker.image(at: CMTime(seconds: x + 0.01, preferredTimescale: 600)).image)) }
            XCTAssertEqual(out, times.map { _ in 0 }, "\(name), export")
        }
        // It does fade, and isn't gone at once.
        let p = try await pics(all[0].1, Timeline(), [2.967, 3.0, 3.1, 3.45])
        XCTAssertLessThan(diff(p[0], p[1]), 1)
        // Only the screen is this light.
        let light = p.map { let b = bytes($0); return stride(from: 0, to: b.count, by: 4).filter { b[$0] > 190 }.count }
        XCTAssertGreaterThan(light[2], 5000); XCTAssertEqual(light[3], 0)
    }

    /// The guest's recording ended before the layout without them: nothing changes at that moment.
    func testGuestWhoHadStopped() async throws {
        let guest = dir.appendingPathComponent("g.mov"), g = CardSource.guest("g"), three: [CardSource] = [.me, .screen(0), g]
        try await film(guest, 2.5, 0.2) { _ in nil }
        for way in [Arrangement.stage, .side] {
            let m = try await take("s-\(way.rawValue)", [.init(at: 0, scene: SceneLayout().arranged(way, has: three, .wide)), .init(at: 3, scene: SceneLayout().arranged(way, has: Self.has, .wide))])
            var t = Timeline(); t.guests = [Guest(id: "g", name: "g", pictures: ["s-\(way.rawValue).mov": [.init(file: "g.mov", offset: 0, length: 2.5)]])]
            let p = try await pics(m, t, [2.9, 3.0, 3.03])
            XCTAssertLessThan(diff(p[0], p[1]), 1, "\(way)"); XCTAssertLessThan(diff(p[1], p[2]), 4, "\(way)")
        }
    }

    /// At the start and the end of a move, against the still layouts.
    func testEnds() throws {
        let ctx = CIContext(options: [.cacheIntermediates: false])
        func px(_ i: CIImage, _ s: CGSize) -> [UInt8] { var p = [UInt8](repeating: 0, count: Int(s.width * s.height) * 4); ctx.render(i, toBitmap: &p, rowBytes: Int(s.width) * 4, bounds: CGRect(origin: .zero, size: s), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!); return p }
        func board(_ s: CGSize, _ c: CIColor) -> CIImage { CIFilter(name: "CICheckerboardGenerator", parameters: ["inputColor0": c, "inputColor1": CIColor.white, "inputWidth": 47, "inputSharpness": 1])!.outputImage!.cropped(to: CGRect(origin: .zero, size: s)) }
        let camera = board(CGSize(width: 1440, height: 1080), .red), screen = board(CGSize(width: 1800, height: 1130), .blue)
        var worst: [(Double, String)] = [], n = 0
        for (shape, f) in OldLayoutTests.frames { let all = OldLayoutTests.scenes(shape)
            for i in stride(from: 0, to: all.count, by: 7) { for flipped in [false, true] {
                let (an, a) = all[i], (bn, b) = all[(i * 5 + 11) % all.count]
                if Glide.kinds([.init(at: 0, scene: a), .init(at: 3, scene: b)])[1] != .move { continue }
                let steps: [Glide.Step] = [.init(at: 0, scene: a, kind: .cut), .init(at: 3, scene: b, kind: .move)]
                for (t, still) in [(3.0, a), (3.3999, b)] {
                    // The crop of the old one is the new one's while both show the screen: not looked at here.
                    if a.crop != b.crop { continue }
                    n += 1
                    let x = px(SceneCompositor.gliding(Glide.stops(steps, at: t), size: f, [.me: camera, .screen(0): screen], flipped: flipped, chosen: false), f), y = px(SceneCompositor.draw(still, size: f, camera: camera, screen: screen, flipped: flipped), f)
                    var sum = 0; x.withUnsafeBufferPointer { x in y.withUnsafeBufferPointer { y in for k in stride(from: 0, to: x.count, by: 4) { sum += abs(Int(x[k]) - Int(y[k])) + abs(Int(x[k + 1]) - Int(y[k + 1])) + abs(Int(x[k + 2]) - Int(y[k + 2])) } } }
                    worst.append((Double(sum) / Double(x.count) , "\(shape) \(an) -> \(bn) at \(t) flipped \(flipped)"))
                }
            } }
        }
        XCTAssertGreaterThan(n, 80)
        for w in worst where w.0 > 0.1 { XCTFail("\(w.1): \(w.0)") }
    }


    /// The layout picked at the playhead, after the part was split there.
    func testPickingALayout() async throws {
        let movie = try await DrawnTakes.make(dir, 1, title: "", wide: true, seconds: 6) { c, s, _ in DrawnTakes.face(c, s, chin: CGPoint(x: 0.42, y: 0.68), tall: 0.36) }
        let made = try await DrawnTakes.make(dir.appendingPathComponent("screens"), 1, title: "", wide: true, seconds: 6) { TakeTracksTests.desktop($0, $1, $2) }
        try FileManager.default.moveItem(at: made, to: SceneFile.screenURL(for: movie))
        try TakeStore.register(movie)
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: [.init(at: 0, scene: self.lay(.side))], smooth: true) }
        for smooth in [true, false] {
            let e = EditorModel(await TakeLibrary.item(movie)); defer { e.close() }
            XCTAssertTrue(e.player.isMuted)
            for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
            if !smooth { e.setSmooth(false) }
            func shot() async throws -> CGImage { let i = e.player.currentItem!, g = AVAssetImageGenerator(asset: i.asset); g.videoComposition = i.videoComposition; (g.requestedTimeToleranceBefore, g.requestedTimeToleranceAfter) = (.zero, .zero); return try await g.image(at: CMTime(seconds: e.place, preferredTimescale: 48000)).image }
            e.seek(3); try await Task.sleep(for: .milliseconds(300))
            let before = try await shot()
            e.splitScreen(); try await Task.sleep(for: .milliseconds(300))
            e.lay(SceneLayout().inMode(.background, .wide), at: e.head.recorded, all: true)
            try await Task.sleep(for: .milliseconds(600))
            let after = try await shot()
            XCTAssertGreaterThan(diff(before, after), 20, "the picked layout is seen at once"); XCTAssertEqual(e.place, smooth ? 3.401 : 3, accuracy: 0.002)
            _ = e.settled()
            try TakeStore.update(movie) { $0.edit = nil }
        }
    }
}
