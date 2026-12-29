import AppKit
import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// A mask stays on what it covers when your face or the screen is moved after recording.
/// What must never show is a checkerboard: magenta and green on the screen, yellow and blue on the camera. Covered, each turns gray.
/// So a picture is checked by its colors alone, not with the sums that place the mask.
@MainActor
final class MasksFollowTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("masks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Made-up takes

    /// Where the secrets are in their own pictures, from the top left. The moving one goes right by `speed` a second.
    nonisolated private static let onScreen = CGRect(x: 0.55, y: 0.3, width: 0.2, height: 0.16), onMe = CGRect(x: 0.4, y: 0.42, width: 0.16, height: 0.2)
    nonisolated private static let speed = 0.05

    nonisolated private static func checks(_ c: CGContext, _ s: CGSize, _ r: CGRect, _ a: CGColor, _ b: CGColor) {
        let box = CGRect(x: r.minX * s.width, y: (1 - r.maxY) * s.height, width: r.width * s.width, height: r.height * s.height), cell = 24.0
        c.saveGState(); c.clip(to: box)
        for i in 0...Int(box.width / cell) { for j in 0...Int(box.height / cell) {
            c.setFillColor((i + j) % 2 == 0 ? a : b); c.fill(CGRect(x: box.minX + Double(i) * cell, y: box.minY + Double(j) * cell, width: cell, height: cell))
        } }
        c.restoreGState()
    }
    nonisolated private static func plain(_ c: CGContext, _ s: CGSize, _ light: Double) {
        c.setFillColor(CGColor(gray: light, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
        c.setFillColor(CGColor(gray: light * 0.7, alpha: 1))
        for i in stride(from: 0.0, to: 1, by: 0.1) { c.fill(CGRect(x: s.width * i, y: s.height * i, width: s.width * 0.05, height: s.height * 0.05)) }
    }

    private func take(_ n: Int = 1, frame: FrameShape = .wide, wideScreen: Bool = true, moving: Bool = false, changes: [SceneFile.Change]) async throws -> TakeItem {
        let movie = try await DrawnTakes.make(dir, n, title: "", wide: true, seconds: 6) { c, s, _ in
            Self.plain(c, s, 0.75)
            Self.checks(c, s, Self.onMe, CGColor(red: 1, green: 1, blue: 0, alpha: 1), CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        }
        let made = try await DrawnTakes.make(dir.appendingPathComponent("screens"), n, title: "", wide: wideScreen, seconds: 6) { c, s, t in
            Self.plain(c, s, 0.95)
            Self.checks(c, s, Self.onScreen.offsetBy(dx: moving ? (t - 3) * Self.speed : 0, dy: 0), CGColor(red: 1, green: 0, blue: 1, alpha: 1), CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        }
        try FileManager.default.moveItem(at: made, to: SceneFile.screenURL(for: movie))
        try TakeStore.register(movie)
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: frame, changes: changes) }
        return await TakeLibrary.item(movie)
    }

    private func open(_ item: TakeItem) async throws -> EditorModel {
        let e = EditorModel(item)
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    /// The mask's box over a secret, where it shows at the playhead, a little bigger than it.
    private func over(_ source: CardSource, _ e: EditorModel, dx: Double = 0) throws -> Blur.Box {
        let stage = try XCTUnwrap(e.cardStage), p = try XCTUnwrap(stage.places.first { $0.source == source }).picture, r = (source == .me ? Self.onMe : Self.onScreen).offsetBy(dx: dx, dy: 0).insetBy(dx: -0.02, dy: -0.02)
        return .init(x: (p.minX + r.minX * p.width) / stage.frame.width, y: (p.minY + r.minY * p.height) / stage.frame.height, width: r.width * p.width / stage.frame.width, height: r.height * p.height / stage.frame.height)
    }
    private func mask(_ e: EditorModel, _ box: Blur.Box, _ start: Double = 0, _ end: Double = 6) -> UUID {
        let b = Blur(.box, box: box, from: start, to: end)
        e.change("Masking") { $0.blurs = $0.hidden + [b] }
        return b.id
    }

    // MARK: Looking

    /// How many pixels of each secret can be seen.
    private func seen(_ image: CGImage) -> (screen: Int, me: Int) {
        let w = 960, h = w * image.height / image.width
        var p = [UInt8](repeating: 0, count: w * h * 4)
        let c = CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Tests are built without optimizing, and this runs on half a million pixels for every picture looked at:
        // a plain walk over the bytes is several times as fast as `stride` and `abs` there.
        return p.withUnsafeBufferPointer { p in
            let q = p.baseAddress!, end = p.count
            var a = 0, b = 0, i = 0
            while i < end {
                let r = Int(q[i]), g = r &- Int(q[i &+ 1]), l = r &- Int(q[i &+ 2])
                if g > 70 || g < -70 { a &+= 1 } else if l > 70 || l < -70 { b &+= 1 }
                i &+= 4
            }
            return (a, b)
        }
    }

    private func picture(_ e: EditorModel, _ t: Double) async throws -> CGImage {
        let item = try XCTUnwrap(e.player.currentItem), maker = AVAssetImageGenerator(asset: item.asset)
        maker.videoComposition = item.videoComposition
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
    }
    /// The same edit without its masks.
    private func bare(_ item: TakeItem, _ times: [Double]) async throws -> [CGImage] {
        var (media, t) = try await EditorModel.opened(item)
        t.blurs = nil
        return try await video(media, t, times)
    }
    private func exported(_ item: TakeItem, _ times: [Double]) async throws -> [CGImage] {
        let (media, t) = try await EditorModel.opened(item)
        return try await video(media, t, times)
    }
    private func video(_ media: EditMedia, _ t: Timeline, _ times: [Double]) async throws -> [CGImage] {
        let session = try ExportKind.mp4.session(media, t)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        let url = try XCTUnwrap(session.outputURL), maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        defer { try? FileManager.default.removeItem(at: url) }
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [CGImage] = []
        for t in times { out.append(try await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image) }
        return out
    }
    private func write(_ image: CGImage, _ name: String) throws {
        guard let out = ProcessInfo.processInfo.environment["MASK_SHOTS"] else { return }
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    /// At each time, what was covered is covered in the editor's picture and in the exported video, and shows without the mask.
    /// `shows`: whether each secret is in the picture at all. nil: it isn't looked at.
    private func check(_ e: EditorModel, _ item: TakeItem, _ name: String, _ shows: [(t: Double, screen: Bool?, me: Bool?)], line: UInt = #line) async throws {
        try await Task.sleep(for: .milliseconds(150))
        let times = shows.map(\.t)
        XCTAssertNotNil(e.settled())
        let video = try await exported(item, times), open = try await bare(item, times)
        for (i, s) in shows.enumerated() {
            let editor = try await picture(e, s.t), a = seen(editor), b = seen(video[i]), was = seen(open[i])
            try write(editor, "\(name)-\(s.t)-editor"); try write(video[i], "\(name)-\(s.t)-export"); try write(open[i], "\(name)-\(s.t)-no-mask")
            for (what, shown, x, y, z) in [("screen", s.screen, a.screen, b.screen, was.screen), ("me", s.me, a.me, b.me, was.me)] {
                guard let shown else { continue }
                if shown { XCTAssertGreaterThan(z, 150, "\(name) \(s.t): the \(what) secret is there without the mask", line: line) } else { XCTAssertLessThan(z, 5, "\(name) \(s.t) \(what)", line: line) }
                XCTAssertLessThan(x, 5, "\(name) \(s.t): the \(what) secret shows in the editor", line: line)
                XCTAssertLessThan(y, 5, "\(name) \(s.t): the \(what) secret shows in the video", line: line)
            }
        }
    }

    private func moved(_ s: CardSource, _ x: Double, _ y: Double, _ w: Double) -> (SceneLayout) -> SceneLayout { { $0.with(s) { $0.box = .init(x: x, y: y, width: w) } } }
    private static func overlay(_ f: FrameShape) -> SceneLayout { SceneLayout().inMode(.overlay, f) }

    // MARK: Cases

    /// Over the screen, and over both: moved, bigger, smaller, cropped closer, in front, filled, and every layout of the row.
    func testEveryChangeOfALayout() async throws {
        let has: [CardSource] = [.me, .screen(0)]
        for (n, frame, wideScreen) in [(1, FrameShape.wide, true), (2, .tall, true), (3, .wide, false)] {
            let start = SceneLayout().arranged(frame == .tall ? .stack : .side, has: has, frame), item = try await take(n, frame: frame, wideScreen: wideScreen, changes: [.init(at: 0, scene: start)]), e = try await open(item)
            defer { e.close() }
            e.seek(3)
            _ = mask(e, try over(.screen(0), e)); _ = mask(e, try over(.me, e))
            let masked = e.timeline
            XCTAssertNil(masked.hidden[0].follows)
            var ways: [(String, (SceneLayout) -> SceneLayout)] = [
                ("moved", { self.moved(.screen(0), 0.4, 0.6, 0.45)(self.moved(.me, 0.75, 0.3, 0.4)($0)) }),
                ("bigger", moved(.screen(0), 0.35, 0.55, 1.6)), ("smaller", moved(.screen(0), 0.8, 0.8, 0.2)),
                ("closer", { $0.with(.screen(0)) { $0.crop = .init(x: 0.62, y: 0.38, zoom: 5) }.with(.me) { $0.crop = .init(x: 0.45, y: 0.5, zoom: 3) } }),
                ("in-front", { self.moved(.me, 0.6, 0.5, 0.3)(self.moved(.screen(0), 0.5, 0.5, 0.9)($0)).putting(.screen(0), front: true) }),
                ("over-me", { $0.inMode(.overlay, frame) }), ("behind-me", { $0.inMode(.background, frame) }), ("filled", { var s = $0.inMode(.background, frame); s.fill = true; return s }),
            ]
            for a in Arrangement.allCases { ways.append((a.rawValue, { $0.arranged(a, has: has, main: .screen(0), frame) })) }
            for (name, way) in ways {
                e.changeCards(done: nil, way)
                try await Task.sleep(for: .milliseconds(120))
                let during = seen(try await picture(e, 3))
                XCTAssertLessThan(during.screen + during.me, 5, "\(frame) \(name) while dragging")
                e.changeCards(done: "Layout", nil)
                // A secret can be behind the other card, or cropped away. Then there is nothing to look for, and nothing may show.
                try await check(e, item, "\(n)-\(name)", [(3, nil, nil), (3, name == "in-front" ? true : nil, name == "moved" ? true : nil)])
                XCTAssertEqual(e.undo(), "Layout")
                XCTAssertEqual(e.timeline, masked, "one step takes back the move and what the masks remember")
            }
        }
    }

    /// While one layout glides into the next, nothing a mask hides shows for a moment: drawn before or after the layouts were changed, or one for each layout.
    func testSmoothMovesWide() async throws { try await smoothMoves(11, .wide) }
    func testSmoothMovesTall() async throws { try await smoothMoves(12, .tall) }
    private func smoothMoves(_ n: Int, _ frame: FrameShape) async throws {
        let has: [CardSource] = [.me, .screen(0)], moments = [2.96, 3.0, 3.04, 3.1, 3.2, 3.3, 3.38, 3.5]
        do {
            func lay(_ a: Arrangement) -> SceneLayout { SceneLayout().arranged(a, has: has, main: .screen(0), frame) }
            let ways: [(String, SceneLayout, SceneLayout)] = [
                ("side-beside", lay(.side), lay(.beside)), ("over-side", Self.overlay(frame), lay(.stack)), ("behind-over", SceneLayout().inMode(.background, frame), Self.overlay(frame)),
                ("side-me", lay(.side), SceneLayout()), ("round-screen", lay(.round), lay(.solo)), ("me-wider", SceneLayout(), lay(.wider)),
            ]
            for (i, (name, a, b)) in ways.enumerated() {
                let item = try await take(n * 10 + i, frame: frame, changes: [.init(at: 0, scene: a), .init(at: 3, scene: b)]), e = try await open(item)
                defer { e.close() }
                e.setSmooth(true)
                // One for each layout, on whatever shows in it.
                for (t, start, end) in [(1.0, 0.0, 3.0), (5, 3, 6)] {
                    e.seek(t)
                    for source in has where e.cardStage?.places.contains(where: { $0.source == source }) == true { _ = mask(e, try over(source, e), start, end) }
                }
                try await check(e, item, "\(n)-\(name)", moments.map { ($0, name == "side-beside" ? true : nil, nil) })
                // Laid out another way after that: the masks go along.
                e.seek(5)
                e.changeCards(done: "Move") { $0.with(b.shows(.screen(0)) ? .screen(0) : .me) { $0.box = .init(x: 0.4, y: 0.45, width: 0.5) } }
                try await check(e, item, "\(n)-\(name)-moved", moments.map { ($0, nil, nil) })
            }
        }
    }

    /// Guests glide like you do. One who leaves still plays while they fade, one who comes back fades in, and what is masked on them stays masked.
    func testGuestsInSmoothMoves() async throws {
        let movie = try await DrawnTakes.make(dir, 1, title: "", wide: true, seconds: 6) { c, s, _ in Self.plain(c, s, 0.75) }
        var files: [URL] = []
        for n in [2, 3] { files.append(try await DrawnTakes.make(dir, n, title: "", wide: true, seconds: 6) { c, s, _ in
            Self.plain(c, s, 0.95)
            Self.checks(c, s, Self.onScreen, CGColor(red: 1, green: 0, blue: 1, alpha: 1), CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        }) }
        let a = CardSource.guest("a"), b = CardSource.guest("b"), has: [CardSource] = [.me, a, b], file = movie.lastPathComponent
        let ways = [SceneLayout().arranged(.stage, has: has, .wide), SceneLayout().arranged(.speaker, has: has, main: a, .wide), SceneLayout().arranged(.side, has: [.me, a], .wide), SceneLayout().arranged(.stage, has: has, .wide)]
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: zip([0, 2, 3, 4], ways).map { .init(at: $0, scene: $1) }, smooth: true) }
        var edit = try Edit.load(for: movie), t = Timeline()
        t.guests = zip(["a", "b"], files).map { id, f in Guest(id: id, name: id, pictures: [file: [.init(file: f.lastPathComponent, offset: 0, length: 6)]]) }
        edit.timeline = t
        try edit.save(for: movie)
        var item = await TakeLibrary.item(movie)
        item.podcast = true
        let e = try await open(item)
        defer { e.close() }
        XCTAssertTrue(e.smooth)
        // Without a mask: the guest who leaves at 3 is there until they are gone.
        try await Task.sleep(for: .milliseconds(150))
        var shows: [Int] = []
        for t in [2.9, 3.1, 3.2, 3.45, 4.3] { let one = try await picture(e, t); try write(one, "guests-\(t)"); shows.append(seen(one).screen) }
        let one = try await picture(e, 3.1)
        XCTAssertGreaterThan(shows[1], 150); XCTAssertNotEqual(shows[1], shows[3]); XCTAssertGreaterThan(shows[4], 150)
        e.setSmooth(false)
        try await Task.sleep(for: .milliseconds(150))
        let still = try await picture(e, 3.1)
        try write(one, "guests-3.1-smooth"); try write(still, "guests-3.1-cut")
        e.setSmooth(true)
        for (t, start, end) in [(1.0, 0.0, 2.0), (2.6, 2, 3), (3.6, 3, 4), (5, 4, 6)] {
            e.seek(t)
            for source in [a, b] where e.cardStage?.places.contains(where: { $0.source == source }) == true { _ = mask(e, try over(source, e), start, end) }
        }
        XCTAssertEqual(e.timeline.hidden.count, 7)
        let moments: [(t: Double, screen: Bool?, me: Bool?)] = [1.0, 1.96, 2.04, 2.1, 2.2, 2.3, 2.38, 2.96, 3.0, 3.04, 3.1, 3.2, 3.3, 3.38, 3.5, 4.04, 4.1, 4.2, 4.3, 4.5].map { ($0, true, nil) }
        try await check(e, item, "guests", moments)
        // Laid out another way after that: the masks go along.
        for at in [2.6, 3.6, 5] { e.seek(at); e.changeCards(done: "Move") { $0.with(a) { $0.box = .init(x: 0.4, y: 0.45, width: 0.5) } } }
        try await check(e, item, "guests-moved", moments.map { ($0.t, nil, nil) })
    }

    /// A guest's picture is a card like any other: moved, resized, cropped, hidden, and what is masked on it stays masked, in the editor and the export.
    func testAGuestsCard() async throws {
        let movie = try await DrawnTakes.make(dir, 1, title: "", wide: true, seconds: 6) { c, s, _ in
            Self.plain(c, s, 0.75)
            Self.checks(c, s, Self.onMe, CGColor(red: 1, green: 1, blue: 0, alpha: 1), CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        }
        let theirs = try await DrawnTakes.make(dir, 2, title: "", wide: true, seconds: 6) { c, s, _ in
            Self.plain(c, s, 0.95)
            Self.checks(c, s, Self.onScreen, CGColor(red: 1, green: 0, blue: 1, alpha: 1), CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        }
        let guest = CardSource.guest("g"), has: [CardSource] = [.me, guest], start = SceneLayout().arranged(.side, has: has, .wide), file = movie.lastPathComponent
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: [.init(at: 0, scene: start)]) }
        var edit = try Edit.load(for: movie), t = Timeline()
        t.guests = [Guest(id: "g", name: "Sam", pictures: [file: [.init(file: theirs.lastPathComponent, offset: 0, length: 6)]])]
        edit.timeline = t
        try edit.save(for: movie)
        var item = await TakeLibrary.item(movie)
        item.podcast = true
        let e = try await open(item)
        defer { e.close() }
        e.seek(3)
        let stage = try XCTUnwrap(e.cardStage)
        XCTAssertEqual(Set(stage.places.map(\.source)), Set(has))
        XCTAssertEqual(stage.sizes[guest], CGSize(width: 1280, height: 720))
        let whole = await e.cardPicture(guest)
        XCTAssertGreaterThan(seen(try XCTUnwrap(whole)).screen, 150, "a crop shows all of the guest, not you")
        _ = mask(e, try over(guest, e)); _ = mask(e, try over(.me, e))
        for (name, way) in [("guest-moved", { self.moved(guest, 0.6, 0.6, 0.45)(self.moved(.me, 0.25, 0.3, 0.4)($0)) }), ("guest-bigger", moved(guest, 0.5, 0.5, 1.0)),
                            ("guest-closer", { $0.with(guest) { $0.crop = .init(x: 0.62, y: 0.38, zoom: 3) } }), ("guest-speaker", { $0.arranged(.speaker, has: has, main: guest, .wide) }),
                            ("guest-stacked", { $0.arranged(.stack, has: has, .wide) })] as [(String, (SceneLayout) -> SceneLayout)] {
            e.changeCards(done: "Layout", way)
            try await check(e, item, name, [(3, true, nil)])
            XCTAssertEqual(e.undo(), "Layout")
        }
        e.hideCard(guest)
        XCTAssertEqual(e.cardStage?.places.map(\.source), [.me])
        try await check(e, item, "guest-hidden", [(3, false, true)])
    }

    /// Turned on for a take from before there was space between the tiles, and off again: a mask stays on what it covers.
    func testMarginsOnAndOff() async throws {
        var flat = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide)
        flat.gaps = nil
        let item = try await take(changes: [.init(at: 0, scene: flat)]), e = try await open(item)
        defer { e.close() }
        e.seek(3)
        _ = mask(e, try over(.screen(0), e)); _ = mask(e, try over(.me, e))
        let masked = e.timeline
        XCTAssertEqual(e.gaps(at: 3), false)
        e.toggleGaps(at: 3)
        XCTAssertEqual(e.gaps(at: 3), true)
        try await check(e, item, "margins-on", [(3, true, true)])
        e.toggleGaps(at: 3)
        XCTAssertEqual(e.gaps(at: 3), false)
        try await check(e, item, "margins-off", [(3, true, true)])
        XCTAssertEqual(e.undo(), "Margins")
        XCTAssertEqual(e.undo(), "Margins")
        XCTAssertEqual(e.timeline, masked)
    }

    /// One mask over a bit of both. Each part goes with its own.
    func testOneMaskOverBoth() async throws {
        let item = try await take(changes: [.init(at: 0, scene: Self.overlay(.wide))]), e = try await open(item)
        defer { e.close() }
        e.seek(3)
        // Put the two secrets beside each other first, as they'd be in a recording.
        e.changeCards(done: "x", moved(.screen(0), 0.72, 0.5, 0.5))
        let a = try over(.me, e), b = try over(.screen(0), e), x = min(a.x, b.x), y = min(a.y, b.y)
        let id = mask(e, .init(x: x, y: y, width: max(a.x + a.width, b.x + b.width) - x, height: max(a.y + a.height, b.y + b.height) - y))
        e.changeCards(done: "Side", { $0.arranged(.side, has: [.me, .screen(0)], .wide) })
        XCTAssertEqual(e.maskParts(try XCTUnwrap(e.timeline.blur(id)))?.map(\.source), [.me, .screen(0)])
        try await check(e, item, "both-side", [(3, true, true)])
        e.changeCards(done: "Move", { self.moved(.me, 0.2, 0.8, 0.3)(self.moved(.screen(0), 0.6, 0.35, 0.8)($0)) })
        try await check(e, item, "both-moved", [(3, true, true)])
        // One of them by hand: it is on its own now, and the other is still covered, also after another move.
        let part = try XCTUnwrap(e.maskParts(try XCTUnwrap(e.timeline.blur(id)))?.first { $0.source == .me })
        e.drag { t in e.ownMask(id, .me, in: &t); t.changeBlur(id) { $0.place(.init(x: part.box.x - 0.01, y: part.box.y, width: part.box.width + 0.02, height: part.box.height), at: 3) } }
        e.endMaskDrag()
        XCTAssertEqual(e.timeline.hidden.count, 2); XCTAssertNil(e.timeline.blur(id)?.follows)
        try await check(e, item, "both-own", [(3, true, true)])
        e.changeCards(done: "Move", { self.moved(.me, 0.7, 0.8, 0.25)(self.moved(.screen(0), 0.4, 0.4, 0.6)($0)) })
        try await check(e, item, "both-own-moved", [(3, true, true)])
        XCTAssertEqual(e.undo(), "Move"); XCTAssertEqual(e.undo(), "Move Masking"); XCTAssertEqual(e.timeline.hidden.count, 1)
    }

    /// Over nothing but what is behind the cards: it stays where it is.
    func testOverTheBackground() async throws {
        let side = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide), item = try await take(changes: [.init(at: 0, scene: side)]), e = try await open(item)
        defer { e.close() }
        e.seek(3)
        let box = Blur.Box(x: 0.7, y: 0.02, width: 0.2, height: 0.08), id = mask(e, box)
        e.changeCards(done: "Move", moved(.me, 0.2, 0.5, 0.3))
        let parts = try XCTUnwrap(e.maskParts(try XCTUnwrap(e.timeline.blur(id))))
        XCTAssertEqual(parts.count, 1); XCTAssertNil(parts[0].source); XCTAssertEqual(parts[0].box, box)
        XCTAssertEqual(parts[0].path.boundingBox.minX, 0.7, accuracy: 0.001); XCTAssertEqual(parts[0].path.boundingBox.maxY, 0.1, accuracy: 0.001)
    }

    /// It glides along with something that moves on the screen.
    func testAMovingMask() async throws {
        let item = try await take(moving: true, changes: [.init(at: 0, scene: Self.overlay(.wide))]), e = try await open(item)
        defer { e.close() }
        e.seek(3)
        let id = mask(e, try over(.screen(0), e, dx: -3 * Self.speed))
        let end = try over(.screen(0), e, dx: 3 * Self.speed)
        e.change("x") { $0.changeBlur(id) { $0.setMoves(true, at: 0); $0.place(end, at: 6) } }
        try await check(e, item, "moving-before", [(0.5, true, nil), (3, true, nil), (5.5, true, nil)])
        e.changeCards(done: "Move", moved(.screen(0), 0.35, 0.6, 0.6))
        try await check(e, item, "moving", [(0.5, true, nil), (3, true, nil), (5.5, true, nil)])
        // Changed by hand at one moment, it still goes along.
        let b = try XCTUnwrap(e.maskParts(try XCTUnwrap(e.timeline.blur(id)))?.first).box
        e.drag { t in e.ownMask(id, .screen(0), in: &t); t.changeBlur(id) { $0.place(b, at: 3) } }
        e.endMaskDrag()
        XCTAssertEqual(e.timeline.hidden.count, 1); XCTAssertEqual(e.timeline.hidden[0].keys.count, 3)
        try await check(e, item, "moving-own", [(0.5, true, nil), (3, true, nil), (5.5, true, nil)])
    }

    /// Stretches with layouts of their own, one of them without the screen, then all laid out as one. With a cut, so the video's time is not the take's.
    func testSeveralStretchesAndTheWholeTake() async throws {
        let side = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide)
        let item = try await take(changes: [.init(at: 0, scene: Self.overlay(.wide)), .init(at: 2, scene: SceneLayout()), .init(at: 4, scene: side)]), e = try await open(item)
        defer { e.close() }
        // One mask from start to end, over the screen's secret in the first stretch. One over it in the last.
        e.seek(1); let id = mask(e, try over(.screen(0), e))
        e.seek(5); _ = mask(e, try over(.screen(0), e), 4, 6)
        let before = e.timeline
        for t in [1.0, 5] {
            e.seek(t); e.layoutForAll()
            // The middle stretch showed no screen. Now it does, and the mask knows what it covered before it.
            try await check(e, item, "whole-take-\(Int(t))", [(0.1, true, nil), (1, true, nil), (1.95, true, nil), (2.05, true, nil), (3, true, nil), (3.95, true, nil), (5, true, nil)])
            e.undo(); XCTAssertEqual(e.timeline, before)
        }
        // Only the first, moved. The others are exactly as they were.
        let was = [try await picture(e, 3), try await picture(e, 5)]
        e.seek(1); e.changeCards(done: "Move", moved(.screen(0), 0.3, 0.6, 0.5))
        try await check(e, item, "first-only", [(1, true, nil), (5, true, nil)])
        for (i, t) in [3.0, 5].enumerated() {
            let now = try await picture(e, t)
            XCTAssertEqual(now.dataProvider?.data as Data?, was[i].dataProvider?.data as Data?, "\(t): not a pixel different")
        }
        // By hand in the first stretch: only there. The rest of the mask is still there.
        let box = try XCTUnwrap(e.maskParts(try XCTUnwrap(e.timeline.blur(id)))?.first { $0.source == .screen(0) }).box
        e.drag { t in e.ownMask(id, .screen(0), in: &t); t.changeBlur(id) { $0.place(.init(x: box.x, y: box.y - 0.01, width: box.width, height: box.height + 0.02), at: 1) } }
        e.endMaskDrag()
        XCTAssertEqual(e.timeline.blur(id)?.end ?? 0, 2, accuracy: 0.001); XCTAssertGreaterThanOrEqual(e.timeline.hidden.count, 3)
        e.seek(1); e.layoutForAll()
        try await check(e, item, "own-then-whole", [(1, true, nil), (1.95, true, nil), (2.05, true, nil), (3, true, nil), (5, true, nil)])
        e.undo()
        e.change("Cut") { $0.cuts.append(.init(start: 0.5, end: 1.5, why: "Cut", on: true)) }
        e.seek(0.25); e.layoutForAll()
        try await check(e, item, "with-a-cut", [(0.25, true, nil), (0.75, true, nil), (1.05, true, nil), (2, true, nil), (2.95, true, nil), (4, true, nil)])
    }

    /// The screen is hidden, other things change, and it is shown again.
    func testHiddenAndShownAgain() async throws {
        let item = try await take(changes: [.init(at: 0, scene: Self.overlay(.wide))]), e = try await open(item)
        defer { e.close() }
        e.seek(3)
        let id = mask(e, try over(.screen(0), e))
        e.hideCard(.screen(0)); XCTAssertTrue(try XCTUnwrap(e.cardStage).scene.isJustMe)
        XCTAssertEqual(e.maskParts(try XCTUnwrap(e.timeline.blur(id)))?.count, 0, "nothing of it shows, and nothing else is blurred")
        try await check(e, item, "hidden", [(3, false, nil)])
        e.changeCards(done: "Move", moved(.me, 0.3, 0.3, 0.5))
        // Saved and opened again while it's hidden.
        XCTAssertNotNil(e.settled())
        let again = try await open(item)
        defer { again.close() }
        XCTAssertEqual(again.timeline, e.timeline)
        again.seek(3)
        again.changeCards(done: "Show", { $0.arranged(.beside, has: [.me, .screen(0)], .wide) })
        try await check(again, item, "shown-again", [(3, true, nil)])
        again.changeCards(done: "Move", moved(.screen(0), 0.5, 0.5, 0.9))
        try await check(again, item, "shown-again-moved", [(3, true, nil)])
    }

    /// Its edges dragged and split at the Screen row, and the shapes of a mask.
    func testShapesAndTheRowOfTheScreen() async throws {
        let item = try await take(changes: [.init(at: 0, scene: Self.overlay(.wide)), .init(at: 3, scene: SceneLayout())]), e = try await open(item)
        defer { e.close() }
        e.seek(1)
        let b = try over(.screen(0), e), r = CGRect(x: b.x, y: b.y, width: b.width, height: b.height)
        let wide = r.insetBy(dx: -r.width * 0.25, dy: -r.height * 0.25), start = e.timeline
        for shape in Blur.Shape.allCases {
            e.change("Masking") {
                let box = Blur.Box(x: wide.minX, y: wide.minY, width: wide.width, height: wide.height)
                $0.blurs = [shape == .drawn ? Blur(drawn: [.init(x: wide.minX, y: wide.minY), .init(x: wide.maxX, y: wide.minY), .init(x: wide.maxX, y: wide.maxY), .init(x: wide.minX, y: wide.maxY)], from: 0, to: 6) : Blur(shape, box: box, from: 0, to: 6)]
            }
            e.dragLayout(try XCTUnwrap(e.layoutParts.first), start: false, to: 5); e.endDrag("Row")
            try await check(e, item, "row-\(shape.rawValue)", [(1, true, nil), (4, true, nil)])
            e.seek(4); e.changeCards(done: "Move", moved(.screen(0), 0.4, 0.5, 1.2)); e.seek(1)
            try await check(e, item, "shape-\(shape.rawValue)", [(1, true, nil), (4, true, nil)])
            e.change("x") { $0 = start }
        }
    }

    /// Nothing recorded in many small steps slows the picture down, and a mask's squares grow with what they cover.
    func testQuickAndStrong() async throws {
        let size = CGSize(width: 3840, height: 2160)
        func space(_ s: SceneLayout) -> MaskSpace { SceneCompositor.space(s, size: size, camera: CGSize(width: 3840, height: 2160), screen: CGSize(width: 3000, height: 1900), room: nil, flipped: false) }
        // The screen dragged around for ten seconds while recording, then only you, changed now.
        let old = (0..<300).map { i in SceneFile.Change(at: Double(i) / 30, scene: { var s = Self.overlay(.wide); s.box.x = 0.3 + Double(i) / 1000; return s }()) } + [.init(at: 10, scene: SceneLayout())]
        var b = Blur(.box, box: .init(x: 0.4, y: 0.3, width: 0.1, height: 0.1), from: 0, to: 20)
        b.follows = .init(layouts: ["a": old], start: 0, end: 20)
        let now = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide), start = Date()
        for _ in 0..<20 { XCTAssertGreaterThan(b.parts(at: 15, was: SceneLayout(), now: now, all: old, space: space)?.count ?? 0, 1) }
        let hard = Date().timeIntervalSince(start) / 20
        let again = Date()
        var count = 0
        for _ in 0..<200 { count += b.parts(at: 5, was: old[150].scene, now: now, all: old, space: space)?.count ?? 0 }
        XCTAssertEqual(count, 400, "the screen, and you as in the part with only you")
        let usual = Date().timeIntervalSince(again) / 200
        print("MASK TIME usual \(usual * 1000) ms, hard \(hard * 1000) ms")
        XCTAssertLessThan(usual, 0.004)
        b.pixels = true
        let big = try XCTUnwrap(b.parts(at: 5, was: old[150].scene, now: Self.overlay(.wide).with(.screen(0)) { $0.box = .init(x: 0.5, y: 0.5, width: 1.38) }, all: old, space: space)?.first)
        XCTAssertEqual(big.grown, 3, accuracy: 0.01)
    }

    /// The real mouse on a mask that followed its screen, in a window nobody sees.
    func testWithTheMouse() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared
        defer { model.edit = nil; model.room = .record }
        for (n, name, frame, size) in [(1, "large", FrameShape.wide, CGSize(width: 1440, height: 900)), (2, "small", .wide, Fit.smallest), (3, "tall", .tall, CGSize(width: 1440, height: 900))] {
            let item = try await take(n, frame: frame, changes: [.init(at: 0, scene: Self.overlay(frame)), .init(at: 3, scene: SceneLayout())]), e = try await open(item)
            defer { e.close() }
            model.edit = e; model.room = .cutting
            e.seek(1)
            let id = mask(e, try over(.screen(0), e))
            e.changeCards(done: "Move", moved(.screen(0), 0.45, 0.6, 0.7))
            e.selection = .blur(id)
            let host = FirstMouse(rootView: MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: .darkAqua); window.contentView = host; window.alphaValue = 0
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000)); window.orderFrontRegardless()
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(1))
            func player(_ v: NSView) -> NSView? { v.layer is AVPlayerLayer ? v : v.subviews.lazy.compactMap(player).first }
            let screenView = try XCTUnwrap(player(host)), b = screenView.convert(screenView.bounds, to: host)
            let v = LayerOnPicture.video(e.frameSize, in: b.size).offsetBy(dx: b.minX, dy: host.isFlipped ? b.minY : size.height - b.maxY)
            func mouse(_ type: NSEvent.EventType, _ p: CGPoint) async throws {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: p.x, y: size.height - p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(50))
            }
            func shoot(_ what: String) async throws {
                guard let out = ProcessInfo.processInfo.environment["MASK_SHOTS"] else { return }
                try await Task.sleep(for: .milliseconds(500))
                let layer = CALayer()
                layer.contents = try await picture(e, 1); layer.contentsGravity = .resizeAspect; layer.frame = screenView.bounds
                screenView.layer?.addSublayer(layer)
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                layer.removeFromSuperlayer()
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("window-\(name)-\(what).png"))
            }
            try await shoot("1-followed")
            let was = try XCTUnwrap(e.maskParts(try XCTUnwrap(e.timeline.blur(id)))?.first).box, before = e.timeline
            let by = v.width * 0.035, up = by * 0.8, from = CGPoint(x: v.minX + (was.x + was.width / 2) * v.width, y: v.minY + (was.y + was.height / 2) * v.height)
            try await mouse(.leftMouseDown, from)
            for i in 1...4 { try await mouse(.leftMouseDragged, CGPoint(x: from.x + Double(i) / 4 * by, y: from.y - Double(i) / 4 * up)) }
            // While it moves, the mask is under the mouse.
            let now = try XCTUnwrap(e.timeline.blur(id))
            XCTAssertNil(e.maskParts(now), name); XCTAssertEqual(now.box(at: 1).x, was.x + by / v.width, accuracy: 0.002, name); XCTAssertEqual(now.box(at: 1).y, was.y - up / v.height, accuracy: 0.002, name)
            try await mouse(.leftMouseUp, CGPoint(x: from.x + by, y: from.y - up))
            XCTAssertEqual(e.undoName, "Move Masking", name)
            XCTAssertGreaterThan(e.timeline.hidden.count, 1, "\(name): after 3 seconds it is as it was")
            XCTAssertEqual(e.timeline.blur(id)?.end ?? 0, 3, accuracy: 0.001)
            try await shoot("2-dragged")
            e.undo(); XCTAssertEqual(e.timeline, before)
            e.hideCard(.screen(0)); e.selection = .blur(id)
            try await shoot("3-hidden")
        }
    }

    /// Inside a frame expansion, masks are on the camera's own picture. Going in and out of it with a layout keeps them on what they cover.
    func testInsideAFrameExpansion() throws {
        let size = CGSize(width: 1920, height: 1080), camera = CGSize(width: 1440, height: 1080), screen = CGSize(width: 1600, height: 1000)
        func image(_ size: CGSize, _ secret: CGRect, _ a: CIColor, _ b: CIColor) -> CIImage {
            let r = CGRect(x: secret.minX * size.width, y: (1 - secret.maxY) * size.height, width: secret.width * size.width, height: secret.height * size.height)
            let checks = CIFilter(name: "CICheckerboardGenerator", parameters: ["inputColor0": a, "inputColor1": b, "inputWidth": 24, "inputSharpness": 1])!.outputImage!.cropped(to: r)
            return checks.composited(over: CIImage(color: CIColor(red: 0.8, green: 0.8, blue: 0.8)).cropped(to: CGRect(origin: .zero, size: size)))
        }
        let me = image(camera, Self.onMe, CIColor(red: 1, green: 1, blue: 0), CIColor(red: 0, green: 0, blue: 1)), shared = image(screen, Self.onScreen, CIColor(red: 1, green: 0, blue: 1), CIColor(red: 0, green: 1, blue: 0))
        let context = CIContext(), over = SceneLayout().inMode(.overlay, .wide), behind = SceneLayout().inMode(.background, .wide)
        let flat = context.createCGImage(CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 3840, height: 2160)), from: CGRect(x: 0, y: 0, width: 3840, height: 2160))!
        let look = RoomLook(id: UUID(), room: flat, desk: nil, place: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), match: nil)
        let layouts = [over, over.with(.screen(0)) { $0.box = .init(x: 0.3, y: 0.7, width: 0.5) }, behind, behind.with(.me) { $0.box = .init(x: 0.3, y: 0.3, width: 0.4) }, SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide)]
        func space(_ s: SceneLayout) -> MaskSpace { SceneCompositor.space(s, size: size, camera: camera, screen: screen, room: look, flipped: false) }
        for (i, was) in layouts.enumerated() { for (j, now) in layouts.enumerated() {
            let home = space(was)
            let masks = try [CardSource.me, .screen(0)].map { source -> Blur in
                let p = try XCTUnwrap(home.places.first { $0.source == source }).picture, r = (source == .me ? Self.onMe : Self.onScreen).insetBy(dx: -0.02, dy: -0.02)
                var b = Blur(.box, box: .init(x: (p.minX + r.minX * p.width) / home.size.width, y: (p.minY + r.minY * p.height) / home.size.height, width: r.width * p.width / home.size.width, height: r.height * p.height / home.size.height), from: 0, to: 6)
                b.follows = .init(layouts: ["x": [.init(at: 0, scene: was)]], start: 0, end: 6)
                return b
            }
            var parts: [UUID: [MaskPart]] = [:]
            for b in masks { parts[b.id] = b.parts(at: 1, was: was, now: now, all: [.init(at: 0, scene: was)], space: space) }
            func draw(_ blurs: [Blur]) -> CGImage {
                context.createCGImage(SceneCompositor.frame(now, size: size, camera: me, screen: shared, cube: nil, blurs: blurs, parts: parts, at: 1, room: SceneCompositor.gradedRoom(look, cube: nil)), from: CGRect(origin: .zero, size: size))!
            }
            let open = seen(draw([])), closed = seen(draw(masks))
            XCTAssertGreaterThan(open.screen + open.me, 150, "\(i) \(j)")
            XCTAssertLessThan(closed.screen + closed.me, 5, "\(i) to \(j)")
        } }
    }

    /// The copy of your picture that leaves the Mac for a frame expansion has the mask on your face, wherever your face is in the layout.
    func testTheCopyForAnExpansion() async throws {
        let item = try await take(changes: [.init(at: 0, scene: Self.overlay(.wide))]), e = try await open(item)
        defer { e.close() }
        e.seek(3)
        _ = mask(e, try over(.me, e))
        for way in [moved(.me, 0.7, 0.7, 0.3), { $0.arranged(.side, has: [.me, .screen(0)], .wide) }, { $0.arranged(.solo, has: [.me, .screen(0)], main: .screen(0), .wide) }, { $0.inMode(.background, .wide) }] as [(SceneLayout) -> SceneLayout] {
            e.changeCards(done: "Way", way)
            let sent = await e.roomFrame(), f = try XCTUnwrap(sent)
            XCTAssertGreaterThan(seen(f.real).me, 150); XCTAssertLessThan(seen(f.sent).me, 5)
            e.undo()
        }
    }

    /// Nothing is written until a layout changes, and an edit from before opens as it was.
    func testSaved() async throws {
        var t = Timeline(), b = Blur(.box, box: .init(x: 0.1, y: 0.2, width: 0.3, height: 0.4), from: 1, to: 4)
        t.blurs = [b]
        let text = String(decoding: try JSONEncoder().encode(t), as: UTF8.self)
        XCTAssertFalse(text.contains("follows")); XCTAssertFalse(text.contains("grown"))
        let was = SceneFile(changes: [.init(at: 0, scene: Self.overlay(.wide))])
        t.scenes = ["a": was.changes]
        t.tieMasks("a", to: was, from: 0, to: 6); XCTAssertNil(t.blurs?[0].follows, "the same layouts")
        t.scenes = ["a": [.init(at: 0, scene: SceneLayout())]]
        t.tieMasks("a", to: was, from: 4, to: 6); XCTAssertNil(t.blurs?[0].follows, "it isn't on that recording")
        t.tieMasks("a", to: was, from: 0, to: 6); XCTAssertEqual(t.blurs?[0].follows?.layouts, ["a": was.changes])
        // The first layouts count, not the ones in between.
        let next = SceneFile(changes: t.scenes!["a"]!)
        t.scenes = ["a": [.init(at: 0, scene: SceneLayout().inMode(.background, .wide))]]
        t.tieMasks("a", to: next, from: 0, to: 6); XCTAssertEqual(t.blurs?[0].follows?.layouts, ["a": was.changes])
        XCTAssertEqual(try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t)), t)
        b.follows = nil
        XCTAssertNil(b.parts(at: 2, was: SceneLayout(), now: Self.overlay(.wide), all: []) { _ in .init(size: .zero, places: []) })
    }
}
