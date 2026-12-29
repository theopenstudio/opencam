import AppKit
import AVFoundation
@testable import Document
@testable import Editing
import ImageIO
@testable import Recorder
@testable import Render
import SwiftUI
import UniformTypeIdentifiers
import XCTest

/// A picture behind the tiles: only where no tile is, the same everywhere, and nothing changes without one.
@MainActor
final class BackgroundTests: XCTestCase {
    private var dir: URL!
    private let context = CIContext(options: [.cacheIntermediates: false])
    private static let has: [CardSource] = [.me, .screen(0)], frame = CGSize(width: 1280, height: 720)
    private static let green = [30, 160, 60], purple = [150, 40, 170], plain = [23, 23, 26]

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ground-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Making things

    private func image(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        draw(c)
        return try XCTUnwrap(c.makeImage())
    }
    private func fill(_ c: CGContext, _ rgb: [Int], _ r: CGRect) {
        c.setFillColor(CGColor(srgbRed: Double(rgb[0]) / 255, green: Double(rgb[1]) / 255, blue: Double(rgb[2]) / 255, alpha: 1))
        c.fill(r)
    }
    @discardableResult private func save(_ image: CGImage, _ name: String, orientation: Int = 1) throws -> URL {
        let url = dir.appendingPathComponent(name), to = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, (name.hasSuffix("jpg") ? UTType.jpeg : .png).identifier as CFString, 1, nil))
        CGImageDestinationAddImage(to, image, [kCGImagePropertyOrientation: orientation, kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(to))
        return url
    }
    private func flat(_ rgb: [Int], _ name: String, _ size: CGSize = CGSize(width: 800, height: 600)) throws -> URL {
        try save(image(size) { fill($0, rgb, CGRect(origin: .zero, size: size)) }, name)
    }
    private static func lay(_ a: Arrangement, gaps: Bool = true, behind: String? = nil) -> SceneLayout {
        var s = SceneLayout().arranged(a, has: has, main: a == .solo ? .screen(0) : nil, .wide)
        (s.gaps, s.behind) = (gaps, behind)
        return s
    }

    // MARK: Looking

    /// Red, green and blue at a place from the top left, in pixels of the frame.
    private struct Pixels {
        let bytes: [UInt8], w: Int, h: Int
        func at(_ p: CGPoint) -> [Int] { let i = (min(max(Int(p.y), 0), h - 1) * w + min(max(Int(p.x), 0), w - 1)) * 4; return (0..<3).map { Int(bytes[i + $0]) } }
    }
    private func pixels(_ i: CGImage) -> Pixels {
        var out = [UInt8](repeating: 0, count: i.width * i.height * 4)
        CGContext(data: &out, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        return .init(bytes: out, w: i.width, h: i.height)
    }
    private func pixels(_ i: CIImage, _ size: CGSize = frame) -> Pixels { pixels(context.createCGImage(i, from: CGRect(origin: .zero, size: size), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!) }
    private func near(_ a: [Int], _ b: [Int], _ most: Int = 4, _ why: String = "", line: UInt = #line) { XCTAssertTrue(zip(a, b).allSatisfy { abs($0 - $1) <= most }, "\(a) is not \(b) \(why)", line: line) }

    /// Places well inside what no tile covers, and well inside each tile.
    private func spots(_ s: SceneLayout, _ sizes: [CardSource: CGSize]) -> (free: [CGPoint], inside: [CGPoint]) {
        let places = s.places(in: Self.frame) { sizes[$0] }
        var free: [CGPoint] = [], inside: [CGPoint] = []
        for x in stride(from: 6.0, to: Self.frame.width, by: 23) { for y in stride(from: 6.0, to: Self.frame.height, by: 19) {
            let p = CGPoint(x: x, y: y)
            if !places.contains(where: { $0.box.insetBy(dx: -4, dy: -4).contains(p) }) { free.append(p) }
            if places.contains(where: { $0.box.insetBy(dx: $0.radius + 4, dy: $0.radius + 4).contains(p) }) { inside.append(p) }
        } }
        return (free, inside)
    }

    // MARK: On disk

    func testSavedAndRead() throws {
        for one in [Self.lay(.side, behind: "Wall-0123456789ab.png"), SceneLayout(mode: .background, behind: "Wall-0123456789ab.png")] {
            let data = try JSONEncoder().encode(one)
            XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: data), one)
            XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("behind"))
        }
        // A layout without one is written as before, and one from before is read.
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(Self.lay(.side)), as: UTF8.self).contains("behind"))
        XCTAssertNil(try JSONDecoder().decode(SceneLayout.self, from: Data(#"{"mode":"camera","box":{"x":0.5,"y":0.5,"width":0.4}}"#.utf8)).behind)
        // Something odd there never keeps a take from opening.
        let odd = try JSONDecoder().decode(SceneLayout.self, from: Data(#"{"mode":"background","box":{"x":0.5,"y":0.5,"width":0.4},"behind":{"later":1}}"#.utf8))
        XCTAssertEqual([odd.mode], [.background])
        XCTAssertNil(odd.behind)
        // It stays when the layout changes.
        let s = Self.lay(.side, behind: "a.png")
        XCTAssertEqual(s.arranged(.beside, has: Self.has, .wide).behind, "a.png")
        XCTAssertEqual(s.inMode(.background, .wide).behind, "a.png")
    }

    func testWhereSomethingShowsBehind() {
        let camera = CGSize(width: 1920, height: 1080)
        func shows(_ s: SceneLayout, screen: CGSize = CGSize(width: 2560, height: 1440)) -> Bool { s.showsBehind(in: Self.frame) { $0.isScreen ? screen : $0 == .me ? camera : nil } }
        XCTAssertFalse(shows(SceneLayout()), "Only you")
        XCTAssertFalse(shows(SceneLayout(mode: .overlay)))
        XCTAssertFalse(shows(SceneLayout(mode: .background)), "The screen has the frame's shape")
        XCTAssertTrue(shows(SceneLayout(mode: .background), screen: CGSize(width: 1000, height: 1000)), "Bars beside it")
        XCTAssertFalse(shows(SceneLayout(mode: .background, fill: true), screen: CGSize(width: 1000, height: 1000)))
        XCTAssertFalse(shows(Self.lay(.solo)))
        XCTAssertTrue(shows(Self.lay(.side)))
        for a in [Arrangement.stage, .beside, .edge] { XCTAssertTrue(shows(Self.lay(a)), a.rawValue) }
    }

    // MARK: The picture itself

    func testItFillsTheFrameTheRightWayUp() throws {
        // Three bands from left to right. Wider than the frame: the same is cut off both ends.
        let wide = CGSize(width: 1200, height: 400), url = try save(image(wide) { c in
            for (i, rgb) in [Self.green, Self.purple, Self.green].enumerated() { fill(c, rgb, CGRect(x: [0, 300, 900][i], y: 0, width: [300, 600, 300][i], height: 400)) }
        }, "bands.png")
        let made = try XCTUnwrap(Ground.image(url, size: CGSize(width: 800, height: 400))), p = pixels(made)
        XCTAssertEqual([made.width, made.height], [800, 400])
        near(p.at(CGPoint(x: 40, y: 200)), Self.green); near(p.at(CGPoint(x: 150, y: 200)), Self.purple); near(p.at(CGPoint(x: 650, y: 200)), Self.purple); near(p.at(CGPoint(x: 760, y: 200)), Self.green)
        XCTAssertTrue(Ground.image(url, size: CGSize(width: 800, height: 400)) === made, "Read once")
        // Held on its side: 6 says the top is at the right.
        let turned = try save(image(CGSize(width: 400, height: 200)) { c in
            fill(c, Self.green, CGRect(x: 0, y: 0, width: 200, height: 200)); fill(c, Self.purple, CGRect(x: 200, y: 0, width: 200, height: 200))
        }, "turned.jpg", orientation: 6), t = pixels(try XCTUnwrap(Ground.image(turned, size: CGSize(width: 200, height: 400))))
        near(t.at(CGPoint(x: 100, y: 40)), Self.green, 8); near(t.at(CGPoint(x: 100, y: 360)), Self.purple, 8)
        // See-through: the plain color. Not a picture, or gone: none.
        let clear = try save(image(CGSize(width: 50, height: 50)) { _ in }, "clear.png")
        near(pixels(try XCTUnwrap(Ground.image(clear, size: CGSize(width: 60, height: 60)))).at(CGPoint(x: 30, y: 30)), Self.plain, 1)
        let words = dir.appendingPathComponent("words.png")
        try Data("not a picture".utf8).write(to: words)
        XCTAssertNil(Ground.image(words, size: Self.frame))
        XCTAssertNil(Ground.image(dir.appendingPathComponent("gone.png"), size: Self.frame))
    }

    // MARK: Drawing

    func testOnlyWhereNoTileIs() throws {
        let sizes: [CardSource: CGSize] = [.me: CGSize(width: 1920, height: 1080), .screen(0): CGSize(width: 1000, height: 900)]
        func one(_ rgb: [Int], _ size: CGSize) -> CIImage { CIImage(color: CIColor(red: Double(rgb[0]) / 255, green: Double(rgb[1]) / 255, blue: Double(rgb[2]) / 255, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!).cropped(to: CGRect(origin: .zero, size: size)) }
        let camera = one([200, 30, 30], sizes[.me]!), screen = one([30, 60, 210], sizes[.screen(0)]!)
        let grounds = ["wall": CIImage(cgImage: try XCTUnwrap(Ground.image(flat(Self.green, "wall.png"), size: Self.frame)))]
        var layouts = Arrangement.allCases.flatMap { [Self.lay($0), Self.lay($0, gaps: false)] } + [SceneLayout(mode: .background), SceneLayout(mode: .overlay), SceneLayout()]
        layouts.append(SceneLayout(mode: .background).with(.me) { $0.box = .init(x: 0.2, y: 0.2, width: 0.2) })
        for s in layouts {
            let name = "\(s.arrangement?.rawValue ?? s.mode.rawValue) \(s.gaps == true)"
            var with = s
            with.behind = "wall"
            let before = pixels(SceneCompositor.draw(s, size: Self.frame, camera: camera, screen: screen)), after = pixels(SceneCompositor.draw(with, size: Self.frame, camera: camera, screen: screen, grounds: grounds))
            let gone = pixels(SceneCompositor.draw(with, size: Self.frame, camera: camera, screen: screen))
            XCTAssertEqual(gone.bytes, before.bytes, "\(name): without its file it is as it was")
            let (free, inside) = spots(s, sizes)
            XCTAssertEqual(free.isEmpty, !s.showsBehind(in: Self.frame) { sizes[$0] }, name)
            for p in free { near(before.at(p), s.arrangement == nil ? [0, 0, 0] : Self.plain, 1, name); near(after.at(p), Self.green, 2, name) }
            for p in inside where before.at(p) != after.at(p) { XCTFail("\(name): a tile changed at \(p)"); break }
        }
    }

    /// 3 seconds side by side, then more, with a screen.
    private func take(_ changes: [SceneFile.Change], smooth: Bool? = nil) async throws -> TakeItem {
        let movie = try await DrawnTakes.make(dir, 1, title: "", wide: true, seconds: 4) { c, s, _ in c.setFillColor(CGColor(srgbRed: 0.8, green: 0.1, blue: 0.1, alpha: 1)); c.fill(CGRect(origin: .zero, size: s)) }
        let made = try await DrawnTakes.make(dir.appendingPathComponent("screens"), 1, title: "", wide: true, seconds: 4) { c, s, _ in c.setFillColor(CGColor(srgbRed: 0.1, green: 0.2, blue: 0.8, alpha: 1)); c.fill(CGRect(origin: .zero, size: s)) }
        try FileManager.default.moveItem(at: made, to: SceneFile.screenURL(for: movie))
        try TakeStore.register(movie)
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: changes, smooth: smooth) }
        return await TakeLibrary.item(movie)
    }
    private func shots(_ item: TakeItem, _ times: [Double], timeline: Timeline? = nil) async throws -> [Pixels] {
        let (media, own) = try await EditorModel.opened(item), t = timeline ?? own
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false), maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [Pixels] = []
        for t in times { out.append(pixels(try await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image)) }
        return out
    }
    private static let corner = CGPoint(x: 5, y: 5)

    func testInTheFinishedVideo() async throws {
        let item = try await take([.init(at: 0, scene: Self.lay(.side))]), movie = item.movie
        let a = try ProjectAssets.add(flat(Self.green, "a.png"), for: movie).file, b = try ProjectAssets.add(flat(Self.purple, "b.png"), for: movie).file
        try TakeStore.update(movie) { $0.scene?.changes = [.init(at: 0, scene: Self.lay(.side, behind: a)), .init(at: 1, scene: Self.lay(.side, behind: b)), .init(at: 2, scene: Self.lay(.side)), .init(at: 3, scene: Self.lay(.side, behind: "Gone-0123456789ab.png"))] }
        let all = try await shots(TakeLibrary.item(movie), [0.5, 1.5, 2.5, 3.5])
        for (p, want) in zip(all, [Self.green, Self.purple, Self.plain, Self.plain]) { near(p.at(Self.corner), want, 6) }
        // In the tiles, nothing is tinted.
        let mine = CGPoint(x: all[0].w / 4, y: all[0].h / 2), shared = CGPoint(x: all[0].w * 3 / 4, y: all[0].h / 2)
        // The encoder rounds a little differently from one picture to the next.
        for p in all { near(p.at(mine), all[2].at(mine), 3); near(p.at(shared), all[2].at(shared), 3) }
    }

    func testOneBecomesTheOther() async throws {
        let item = try await take([.init(at: 0, scene: Self.lay(.side))]), movie = item.movie
        let a = try ProjectAssets.add(flat(Self.green, "a.png"), for: movie).file, b = try ProjectAssets.add(flat(Self.purple, "b.png"), for: movie).file
        // Another picture, then none, then a layout change with the same one.
        try TakeStore.update(movie) { $0.scene = SceneFile(frame: .wide, changes: [.init(at: 0, scene: Self.lay(.side, behind: a)), .init(at: 1, scene: Self.lay(.side, behind: b)), .init(at: 2, scene: Self.lay(.side)), .init(at: 3, scene: Self.lay(.side, behind: a)), .init(at: 3.45, scene: Self.lay(.beside, behind: a))], smooth: true) }
        let p = try await shots(TakeLibrary.item(movie), [0.95, 1.2, 1.45, 2.2, 2.45, 3.65]).map { $0.at(Self.corner) }
        near(p[0], Self.green, 6); near(p[2], Self.purple, 6); near(p[4], Self.plain, 6); near(p[5], Self.green, 6, "the same one stays as it is")
        for i in 0..<3 {
            XCTAssertTrue((min(p[0][i], p[2][i]) - 6...max(p[0][i], p[2][i]) + 6).contains(p[1][i]), "\(p)")
            XCTAssertTrue((min(p[2][i], p[4][i]) - 6...max(p[2][i], p[4][i]) + 6).contains(p[3][i]), "\(p)")
        }
        XCTAssertGreaterThan(abs(p[1][1] - p[0][1]), 15, "Halfway, not a cut"); XCTAssertGreaterThan(abs(p[1][1] - p[2][1]), 15)
        XCTAssertGreaterThan(abs(p[3][0] - p[2][0]), 15); XCTAssertGreaterThan(abs(p[3][0] - p[4][0]), 15)
    }

    // MARK: Live

    func testPickedWhileRecording() throws {
        let gaps = UserDefaults.standard.object(forKey: "tileGaps")
        defer { UserDefaults.standard.set(gaps, forKey: "tileGaps") }
        let scene = SceneModel(), url = dir.appendingPathComponent("wall.png")
        var at: Double?, steps: [SceneModel.Saved] = [], told: [String?] = []
        scene.time = { at }
        scene.willChange = { _ in steps.append(scene.saved) }
        scene.onGround = { told.append($0) }
        scene.podcast = true
        scene.screen.onChange?(CGSize(width: 1600, height: 900), nil)
        scene.use(Self.lay(.side))
        scene.gaps = false
        steps = []
        at = 0
        scene.begin()
        at = 2
        scene.use(ground: .init(id: "1", url: url, file: "a.png"))
        XCTAssertEqual(steps.count, 1, "One step to undo")
        XCTAssertTrue(scene.gaps, "It needs the margins")
        at = 4
        scene.use(ground: .init(id: "2", url: url, file: "b.png"))
        at = 5
        scene.use(ground: nil)
        XCTAssertTrue(scene.gaps, "Taking it off leaves them")
        XCTAssertEqual(scene.file.changes.map(\.at), [0, 2, 4, 5])
        XCTAssertEqual(scene.file.changes.map(\.scene.behind), [nil, "a.png", "b.png", nil])
        XCTAssertEqual(scene.file.changes.map(\.scene.gaps), [false, true, true, true])
        scene.restore(steps[2])
        XCTAssertEqual(scene.ground?.id, "2")
        XCTAssertEqual(scene.file.changes.last?.scene.behind, "b.png")
        scene.restore(steps[0])
        XCTAssertNil(scene.ground)
        XCTAssertFalse(scene.gaps)
        XCTAssertEqual(scene.file.changes.map(\.scene.behind), [nil])
        XCTAssertEqual(told, ["1", "2", nil, "2", nil], "The Studio remembers the one there is")
    }

    func testRecordHasNone() {
        let scene = SceneModel(), url = dir.appendingPathComponent("wall.png")
        scene.podcast = true
        scene.start(ground: .init(id: "1", url: url, file: "a.png"))
        XCTAssertEqual(scene.scene.behind, "a.png")
        XCTAssertEqual(scene.liveGround, url)
        scene.podcast = false
        XCTAssertNil(scene.scene.behind)
        XCTAssertNil(scene.liveGround)
        scene.begin()
        XCTAssertTrue(scene.file.changes.allSatisfy { $0.scene.behind == nil })
        scene.podcast = true
        XCTAssertEqual(scene.liveGround, url, "It's there again in the Studio")
    }

    func testTheStudioRemembersIt() throws {
        let folder = dir.appendingPathComponent("Studio"), model = OnScreenModel(folder: folder)
        var picked: [String?] = []
        model.onBackground = { picked.append($0?.id) }
        let id = try XCTUnwrap(model.addBackground(flat(Self.green, "Wall.png")))
        XCTAssertNil(model.background, "Adding is not picking, here")
        model.useBackground(id)
        XCTAssertEqual(OnScreenModel(folder: folder).background?.label, "Wall")
        XCTAssertEqual(model.items(.picture), [], "Not among the pictures to show")
        model.removeBackground(id)
        XCTAssertEqual(picked, [id, nil])
        XCTAssertEqual(model.kit.backgrounds, [])
        XCTAssertNil(OnScreenModel(folder: folder).background)
    }

    // MARK: Afterwards

    func testInTheEditor() async throws {
        let item = try await take([.init(at: 0, scene: Self.lay(.side, gaps: false)), .init(at: 2, scene: SceneLayout(mode: .background))]), edit = EditorModel(item)
        for _ in 0..<100 where edit.media == nil { try await Task.sleep(for: .milliseconds(100)) }
        defer { edit.close() }
        let was = edit.timeline
        XCTAssertFalse(edit.canBack(at: 1), "Not in a take from Record")
        let url = try flat(Self.green, "Wall.png")
        edit.setBackground(url, at: 1)
        let file = try XCTUnwrap(edit.background(at: 1))
        XCTAssertEqual(ProjectAssets.name(file), "Wall")
        XCTAssertEqual(edit.gaps(at: 1), true)
        XCTAssertNil(edit.background(at: 3), "Only that part")
        XCTAssertTrue(edit.canBack(at: 1), "One that has one can lose it")
        near(try await shots(item, [1], timeline: edit.timeline)[0].at(Self.corner), Self.green, 6)
        edit.setBackground(nil, at: 1)
        XCTAssertNil(edit.background(at: 1))
        edit.undo()
        XCTAssertEqual(edit.background(at: 1), file)
        edit.undo()
        XCTAssertEqual(edit.timeline, was, "One step each")
    }
}
