import AppKit
import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import XCTest

/// Smooth moves: everything glides from its old place to its new one when the layout changes.
@MainActor
final class GlideTests: XCTestCase {
    private var dir: URL!
    private let context = CIContext(options: [.cacheIntermediates: false])
    nonisolated private static let has: [CardSource] = [.me, .screen(0)]

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("glide-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    nonisolated private static func lay(_ a: Arrangement, _ f: FrameShape = .wide) -> SceneLayout { SceneLayout().arranged(a, has: has, main: a == .solo ? .screen(0) : nil, f) }

    /// 6 seconds, with a screen all the time.
    private func take(_ n: Int = 1, frame: FrameShape = .wide, smooth: Bool? = true, _ changes: [SceneFile.Change]) async throws -> TakeItem {
        let movie = try await DrawnTakes.make(dir, n, title: "", wide: true, seconds: 6) { c, s, _ in DrawnTakes.face(c, s, chin: CGPoint(x: 0.42, y: 0.68), tall: 0.36) }
        let made = try await DrawnTakes.make(dir.appendingPathComponent("screens"), n, title: "", wide: true, seconds: 6) { TakeTracksTests.desktop($0, $1, $2) }
        try FileManager.default.moveItem(at: made, to: SceneFile.screenURL(for: movie))
        try TakeStore.register(movie)
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: frame, changes: changes, smooth: smooth) }
        return await TakeLibrary.item(movie)
    }
    private func pictures(_ media: EditMedia, _ t: Timeline, _ times: [Double]) async throws -> [CGImage] {
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false), maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [CGImage] = []
        for t in times { out.append(try await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image) }
        return out
    }
    private func bytes(_ i: CGImage, width: Int? = nil) -> [UInt8] {
        let w = width ?? i.width, h = w * i.height / i.width
        var out = [UInt8](repeating: 0, count: w * h * 4)
        let c = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        return out
    }
    private func average(_ a: CGImage, _ b: CGImage) -> Double {
        let x = bytes(a, width: 320), y = bytes(b, width: 320)
        return zip(x, y).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(x.count)
    }
    private func write(_ image: CGImage, _ name: String) throws {
        guard let out = ProcessInfo.processInfo.environment["GLIDE_SHOTS"] else { return }
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    // MARK: What moves

    func testWhatIsAMove() {
        func kinds(_ all: [(Double, SceneLayout)]) -> [Glide.Kind] { Glide.kinds(all.map { .init(at: $0.0, scene: $0.1) }) }
        func box(_ x: Double) -> SceneLayout { SceneLayout(mode: .overlay, box: .init(x: x, y: 0.4, width: 0.4)) }
        XCTAssertEqual(kinds([(0, SceneLayout()), (1, Self.lay(.side)), (2, Self.lay(.beside)), (3, SceneLayout())]), [.cut, .move, .move, .move])
        var flat = Self.lay(.side); flat.gaps = false
        var filled = Self.lay(.side); filled.fill = true
        XCTAssertEqual(kinds([(0, Self.lay(.side)), (1, flat), (2, Self.lay(.side)), (3, filled), (4, filled.with(.me) { $0.box = .init(x: 0.5, y: 0.5, width: 0.3) })]), [.cut, .move, .move, .move, .move])
        // Dragged while recording: as it was dragged. Put somewhere else in one go: a move.
        XCTAssertEqual(kinds([(0, box(0.3)), (1, box(0.31)), (1.04, box(0.33)), (1.08, box(0.36)), (3, box(0.7))]), [.cut, .same, .same, .same, .move])
        // The camera's zoom, the screen's file and where a face is change nothing about the places.
        var zoomed = Self.lay(.side); (zoomed.zoom, zoomed.panX) = (1.5, 0.3)
        var other = zoomed; (other.source, other.crop) = (1, CGRect(x: 0, y: 0, width: 0.5, height: 1))
        XCTAssertEqual(kinds([(0, Self.lay(.side)), (1, zoomed), (2, other), (3, other.knowing(CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), in: .me))]), [.cut, .same, .same, .same])
        XCTAssertEqual(kinds([]), [])
    }

    /// From every layout to every other, also with a third right after: it starts where it was, ends where it goes, and nothing jumps on the way.
    func testNothingJumps() {
        let sizes: [CardSource: CGSize] = [.me: CGSize(width: 1920, height: 1080), .screen(0): CGSize(width: 2880, height: 1800), .guest("a"): CGSize(width: 1280, height: 720), .guest("b"): CGSize(width: 720, height: 1280)]
        for (shape, frame) in [(FrameShape.wide, CGSize(width: 1920, height: 1080)), (.tall, CGSize(width: 1080, height: 1920))] {
            var all = SceneLayout.Mode.allCases.map { SceneLayout().inMode($0, shape) } + Arrangement.allCases.map { Self.lay($0, shape) }
            all.append(Self.lay(.side, shape).with(.me) { $0.box = .init(x: 0.7, y: 0.6, width: 0.3); $0.level = 3 })
            // Any number of people.
            all += [Arrangement.side, .stage, .round].map { SceneLayout().arranged($0, has: [.me, .guest("a"), .guest("b"), .screen(0)], shape) }
            func places(_ s: SceneLayout) -> [SceneLayout.Place] { s.places(in: frame) { sizes[$0] } }
            for a in all { for (i, b) in all.enumerated() where a != b {
                let c = all[(i + 4) % all.count], steps: [Glide.Step] = [.init(at: 0, scene: a, kind: .cut), .init(at: 1, scene: b, kind: .move), .init(at: 1.2, scene: c, kind: .move)]
                func at(_ t: Double, _ n: Int) -> Glide.Picture { Glide.picture(Glide.stops(Array(steps.prefix(n)), at: t)) { places($0.scene) } }
                XCTAssertEqual(Glide.stops(steps, at: 0.99).count, 1); XCTAssertEqual(Glide.stops(steps, at: 1.61).count, 1)
                let first = at(1, 2), last = at(1.3999, 2)
                for p in places(a) { XCTAssertEqual(first.tiles[p.source]?.place, p); XCTAssertEqual(first.tiles[p.source]?.seen, 1) }
                for p in places(b) {
                    XCTAssertEqual(last.tiles[p.source]!.place.box.minX, p.box.minX, accuracy: 0.1); XCTAssertEqual(last.tiles[p.source]!.place.box.width, p.box.width, accuracy: 0.1)
                    XCTAssertEqual(last.tiles[p.source]!.place.radius, p.radius, accuracy: 0.1); XCTAssertEqual(last.tiles[p.source]!.seen, 1, accuracy: 0.001)
                }
                var before = at(0.999, 3)
                for n in 0...130 {
                    let t = 1 + Double(n) * 0.005, now = at(t, 3)
                    XCTAssertEqual(now.orders.reduce(0) { $0 + $1.share }, 1, accuracy: 0.0001)
                    for (source, tile) in now.tiles {
                        let p = tile.place
                        XCTAssertTrue(p.picture.insetBy(dx: -0.01, dy: -0.01).contains(p.box) || a.mode == .overlay && a.arrangement == nil || [a, b, c].contains { $0.arrangement == nil }, "no hole")
                        XCTAssertLessThanOrEqual(p.radius, min(p.box.width, p.box.height) / 2 + 0.01)
                        guard let was = before.tiles[source] else { XCTAssertLessThan(tile.seen, 0.02, "it fades in"); continue }
                        XCTAssertLessThan(abs(tile.seen - was.seen), 0.05)
                        // The whole frame in 0.4 seconds is at most 4 hundredths of it in 5 milliseconds.
                        // What can hardly be seen may go faster.
                        let much = min(was.seen, tile.seen)
                        XCTAssertLessThan(much * max(abs(p.box.minX - was.place.box.minX), abs(p.box.maxX - was.place.box.maxX)), frame.width * 0.045, "\(shape) \(a.look) \(b.look) \(c.look) \(source.word) \(t)")
                        XCTAssertLessThan(much * max(abs(p.box.minY - was.place.box.minY), abs(p.box.maxY - was.place.box.maxY)), frame.height * 0.045)
                    }
                    for (source, was) in before.tiles where now.tiles[source] == nil { XCTAssertLessThan(was.seen, 0.02, "it fades out") }
                    before = now
                }
            } }
        }
    }

    // MARK: Pictures

    /// Where nothing moves, a smooth take is the same as one that cuts, to the last byte. In a move it isn't, and an old take always cuts.
    func testOnlyTheMoveIsDifferent() async throws {
        for (n, frame) in [(1, FrameShape.wide), (2, .tall)] {
            let changes: [SceneFile.Change] = [.init(at: 0, scene: SceneLayout().inMode(.overlay, frame)), .init(at: 2, scene: Self.lay(frame == .tall ? .round : .side, frame)), .init(at: 4, scene: SceneLayout())]
            let item = try await take(n, frame: frame, changes), (media, t) = try await EditorModel.opened(item)
            var cut = t, old = t
            cut.smooth = false
            XCTAssertTrue(media.isSmooth(t)); XCTAssertFalse(media.isSmooth(cut))
            let still = [0.5, 1.95, 2.45, 3.9, 4.45, 5.5], moving = [2.1, 2.2, 2.3, 4.1, 4.2, 4.3]
            let a = try await pictures(media, t, still + moving), b = try await pictures(media, cut, still + moving)
            for i in still.indices { XCTAssertEqual(bytes(a[i]), bytes(b[i]), "\(frame) \(still[i])") }
            for (i, at) in moving.enumerated() { XCTAssertGreaterThan(average(a[still.count + i], b[still.count + i]), 0.5, "\(frame) \(at)") }
            // Saved before there was a choice.
            try TakeStore.update(item.movie) { $0.scene?.smooth = nil }
            let (was, w) = try await EditorModel.opened(item)
            old = w
            XCTAssertFalse(was.isSmooth(old)); XCTAssertTrue(was.glides(old, was.pieces(old)).isEmpty)
            let c = try await pictures(was, old, moving)
            for i in moving.indices { XCTAssertEqual(bytes(c[i]), bytes(b[still.count + i])) }
        }
    }

    /// The exported video has the same moves as the editor's picture. Pictures of several moments, tall and wide: GLIDE_SHOTS names a folder.
    func testTheExportIsThePreview() async throws {
        for (n, frame) in [(3, FrameShape.wide), (4, .tall)] {
            let ways: [SceneLayout] = frame == .wide ? [SceneLayout(), Self.lay(.side), Self.lay(.beside), Self.lay(.round), SceneLayout().inMode(.overlay, .wide)]
                : [SceneLayout(), SceneLayout().inMode(.overlay, .tall), SceneLayout().inMode(.background, .tall), Self.lay(.round, .tall), Self.lay(.solo, .tall)]
            let item = try await take(n, frame: frame, ways.enumerated().map { .init(at: Double($0.offset), scene: $0.element) }), (media, t) = try await EditorModel.opened(item)
            let times = (1..<ways.count).flatMap { i in [0.0, 2, 4, 5, 6, 8, 10].map { Double(i) + $0 / 24 } }, a = try await pictures(media, t, times)
            let session = try ExportKind.mp4.session(media, t)
            await session.export()
            XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
            let url = try XCTUnwrap(session.outputURL), maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            defer { try? FileManager.default.removeItem(at: url) }
            (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
            for (i, at) in times.enumerated() {
                let b = try await maker.image(at: CMTime(seconds: at + 0.01, preferredTimescale: 600)).image
                XCTAssertLessThan(average(a[i], b), 2, "\(frame) \(at)")
                try write(a[i], String(format: "%@-%.3f", frame.rawValue, at))
            }
        }
    }

    // MARK: Cuts

    /// What was cut away makes no move. A split does nothing, and a move that has begun goes on over a cut.
    func testCutsMakeNoMove() async throws {
        let item = try await take(5, [.init(at: 0, scene: SceneLayout()), .init(at: 3, scene: Self.lay(.side))]), (media, t) = try await EditorModel.opened(item)
        func glides(_ body: (inout Timeline) -> Void) -> [Glide.Step] { var one = t; body(&one); return media.glides(one, media.pieces(one)) }
        func moves(_ steps: [Glide.Step]) -> [Double] { steps.filter { $0.kind == .move }.map { ($0.at * 1000).rounded() / 1000 } }
        XCTAssertEqual(moves(glides { _ in }), [3])
        XCTAssertEqual(moves(glides { $0.cuts = [.init(start: 2.5, end: 3.5, why: "Cut")] }), [], "the change was cut away")
        XCTAssertEqual(moves(glides { $0.cuts = [.init(start: 2.5, end: 3, why: "Cut")] }), [], "it changes at the cut")
        XCTAssertEqual(moves(glides { $0.cuts = [.init(start: 1, end: 2, why: "Cut")] }), [2], "earlier in the video now")
        XCTAssertEqual(moves(glides { $0.splits = [3] }), [3], "only split there")
        let over = glides { $0.cuts = [.init(start: 3.1, end: 4, why: "Cut")] }
        XCTAssertEqual(moves(over), [3])
        XCTAssertEqual(Glide.stops(over, at: 3.2).count, 2, "it goes on after the cut")
        XCTAssertEqual(Glide.stops(over, at: 3.45).count, 1)
        // The pictures too: at the cut it is there at once.
        var one = t, still = t
        one.cuts = [.init(start: 2.5, end: 3.5, why: "Cut")]; still.cuts = one.cuts; still.smooth = false
        let a = try await pictures(media, one, [2.45, 2.51, 2.7]), b = try await pictures(media, still, [2.45, 2.51, 2.7])
        for i in a.indices { XCTAssertEqual(bytes(a[i]), bytes(b[i])) }
    }

    // MARK: Saving, and the editor

    func testSaving() throws {
        var file = SceneFile(changes: [.init(at: 0, scene: SceneLayout())])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(file), as: UTF8.self).contains("smooth"), "an old take is written as before")
        file.smooth = true
        XCTAssertEqual(try JSONDecoder().decode(SceneFile.self, from: JSONEncoder().encode(file)).smooth, true)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(Timeline()), as: UTF8.self).contains("smooth"))
        let scene = SceneModel()
        scene.begin()
        XCTAssertEqual(scene.file.smooth, true, "a new take starts on Smooth")
    }

    /// A take from before stays on Cut when something new is recorded into it, also one that only showed you and so had no layouts saved.
    func testRecordedIntoAnOldTake() async throws {
        let ways: [SceneFile.Change] = [.init(at: 0, scene: Self.lay(.side)), .init(at: 3, scene: Self.lay(.beside))]
        let old = try await take(8, ways), new = try await take(9, ways)
        try TakeStore.update(old.movie) { $0.scene = nil }
        var (media, t) = try await EditorModel.opened(old)
        let (added, _) = try await EditorModel.opened(new)
        XCTAssertNil(media.scenes); XCTAssertTrue(added.isSmooth(t))
        media.more = [(added.ownLength, added)]
        XCTAssertFalse(media.isSmooth(t)); XCTAssertTrue(media.glides(t, media.pieces(t)).isEmpty)
        t.smooth = true
        XCTAssertEqual(media.glides(t, media.pieces(t)).filter { $0.kind == .move }.map { ($0.at * 1000).rounded() / 1000 }, [9], "where they meet is a cut")
    }

    func testTheChoiceInTheEditor() async throws {
        let item = try await take(6, smooth: nil, [.init(at: 0, scene: Self.lay(.side)), .init(at: 3, scene: Self.lay(.beside))]), e = EditorModel(item)
        defer { e.close() }
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready); XCTAssertFalse(e.smooth, "a take from before cuts")
        e.seek(3.2)
        XCTAssertNil(e.moveEnd)
        e.setSmooth(true)
        XCTAssertTrue(e.smooth)
        XCTAssertNotNil(e.moveEnd)
        let plan = try XCTUnwrap(e.player.currentItem?.videoComposition?.instructions.first as? SceneInstruction)
        XCTAssertEqual(plan.glides.filter { $0.kind == .move }.count, 1, "the player has it")
        // Picked on the way: the playhead goes to where it has arrived, and what is dragged is where it shows.
        e.pickCard(.me)
        XCTAssertEqual(e.head.recorded, 3.401, accuracy: 0.002); XCTAssertEqual(e.pickedCard, .me); XCTAssertNil(e.moveEnd)
        e.seek(3.1)
        XCTAssertNil(e.pickedCard, "no frame around a place it isn't at")
        e.startBlur(.box)
        XCTAssertEqual(e.head.recorded, 3.401, accuracy: 0.002)
        XCTAssertEqual(e.undo(), "Layout Changes")
        XCTAssertFalse(e.smooth); XCTAssertNil(e.timeline.smooth)
        XCTAssertNotNil(e.settled())
    }

    // MARK: Speed

    /// A move costs little: a take that changes its layout every second exports about as fast. Best of three each, in turn.
    func testExportSpeed() async throws {
        let ways = [Self.lay(.side), Self.lay(.beside), Self.lay(.round), SceneLayout().inMode(.background, .wide), Self.lay(.edge), SceneLayout()]
        let item = try await take(7, ways.enumerated().map { .init(at: Double($0.offset), scene: $0.element) }), (media, t) = try await EditorModel.opened(item)
        var cut = t, best = [Double.infinity, .infinity]
        cut.smooth = false
        for _ in 0..<3 { for (i, one) in [cut, t].enumerated() {
            let session = try ExportKind.mp4.session(media, one), start = ContinuousClock.now
            await session.export()
            XCTAssertEqual(session.status, .completed)
            let took = ContinuousClock.now - start
            best[i] = min(best[i], Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18)
            if let url = session.outputURL { try? FileManager.default.removeItem(at: url) }
        } }
        print("export cut \(best[0]) smooth \(best[1])")
        XCTAssertLessThan(best[1], best[0] * 1.6 + 0.3)
    }
}
