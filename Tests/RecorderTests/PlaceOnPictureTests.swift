import Accelerate
import AppKit
import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// Your face and the screen, moved, resized, cropped, hidden and put in front after recording.
@MainActor
final class PlaceOnPictureTests: XCTestCase {
    private var dir: URL!
    private let context = CIContext(options: [.cacheIntermediates: false])

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("place-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Made-up takes

    private func desktop(_ c: CGContext, _ s: CGSize, _ t: Double) {
        TakeTracksTests.desktop(c, s, t)
        c.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.25, alpha: 1)); c.fill(CGRect(x: s.width * 0.8, y: s.height * 0.12, width: s.width * 0.12, height: s.height * 0.2))
        c.setStrokeColor(CGColor(red: 0.1, green: 0.6, blue: 0.3, alpha: 1)); c.setLineWidth(10); c.stroke(CGRect(x: 5, y: 5, width: s.width - 10, height: s.height - 10))
    }

    private static func person(_ c: CGContext, _ s: CGSize, _ t: Double) { DrawnTakes.face(c, s, chin: CGPoint(x: 0.42, y: 0.68), tall: 0.36) }

    /// 6 seconds with a screen the whole time. `changes`: how it was laid out while recording.
    private func take(_ n: Int = 1, wide: Bool = true, wideScreen: Bool = true, frame: FrameShape = .native, screen: Bool = true, changes: [SceneFile.Change] = [.init(at: 0, scene: SceneLayout().inMode(.overlay, .wide))]) async throws -> TakeItem {
        let movie = try await DrawnTakes.make(dir, n, title: "Side by side", wide: wide, seconds: 6, draw: Self.person)
        if screen {
            let made = try await DrawnTakes.make(dir.appendingPathComponent("screens"), n, title: "", wide: wideScreen, seconds: 6, draw: desktop)
            try FileManager.default.moveItem(at: made, to: SceneFile.screenURL(for: movie))
            try TakeStore.register(movie)
            try TakeStore.update(movie) { $0.scene = SceneFile(frame: frame, changes: changes) }
        }
        return await TakeLibrary.item(movie)
    }

    private func open(_ item: TakeItem) async throws -> EditorModel {
        let e = EditorModel(item)
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func scene(_ e: EditorModel, _ t: Double) throws -> SceneLayout { try XCTUnwrap(e.media).layouts(e.timeline).scene(at: t) }
    private func place(_ e: EditorModel, _ s: CardSource) throws -> SceneLayout.Place { try XCTUnwrap(XCTUnwrap(e.cardStage).places.first { $0.source == s }) }
    private func moved(_ s: CardSource, _ x: Double, _ y: Double, _ w: Double) -> (SceneLayout) -> SceneLayout { { $0.with(s) { $0.box = .init(x: x, y: y, width: w) } } }

    private func bytes(_ image: CIImage, _ size: CGSize) -> [UInt8] {
        let w = Int(size.width), h = Int(size.height)
        var out = [UInt8](repeating: 0, count: w * h * 4)
        context.render(image, toBitmap: &out, rowBytes: w * 4, bounds: CGRect(origin: .zero, size: size), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return out
    }
    /// The most any byte differs. Whole pictures, so not one byte at a time in Swift.
    private func most(_ a: [UInt8], _ b: [UInt8]) -> Int {
        if a == b { return 0 }
        var x = [Float](repeating: 0, count: a.count), y = x, d = x
        vDSP.convertElements(of: a, to: &x); vDSP.convertElements(of: b, to: &y)
        vDSP.subtract(x, y, result: &d)
        return Int(vDSP.maximumMagnitude(d))
    }
    private func average(_ a: CGImage, _ b: CGImage) -> Double {
        let size = CGSize(width: 320, height: (320 * CGFloat(a.height) / CGFloat(a.width)).rounded())
        func small(_ i: CGImage) -> [UInt8] { bytes(CIImage(cgImage: i).transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(i.width), y: size.height / CGFloat(i.height))), size) }
        let x = small(a), y = small(b)
        return zip(x, y).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(x.count)
    }

    /// What the editor's player shows at `t`.
    private func shown(_ e: EditorModel, _ t: Double) async throws -> CGImage {
        let item = try XCTUnwrap(e.player.currentItem), maker = AVAssetImageGenerator(asset: item.asset)
        maker.videoComposition = item.videoComposition
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
    }

    /// The exported video, from the take as it is saved.
    private func exported(_ item: TakeItem, _ times: [Double]) async throws -> [CGImage] {
        let (media, t) = try await EditorModel.opened(item), session = try ExportKind.mp4.session(media, t)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        let url = try XCTUnwrap(session.outputURL), maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        defer { try? FileManager.default.removeItem(at: url) }
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [CGImage] = []
        for t in times { out.append(try await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image) }
        return out
    }

    // MARK: Places

    /// The moment one of the older three is first touched, it looks exactly as it did.
    func testTheOldModesLookTheSameWhenTouched() {
        func picture(_ size: CGSize, _ color: CIColor) -> CIImage {
            CIFilter(name: "CICheckerboardGenerator", parameters: ["inputColor0": color, "inputColor1": CIColor.white, "inputWidth": 47, "inputSharpness": 1])!.outputImage!.cropped(to: CGRect(origin: .zero, size: size))
        }
        for (shape, frame) in OldLayoutTests.frames { for (name, scene) in OldLayoutTests.scenes(shape) {
            for (cs, ss) in [(CGSize(width: 1440, height: 1080), CGSize(width: 1800, height: 1130)), (CGSize(width: 720, height: 1280), CGSize(width: 500, height: 1300))] {
                let camera = picture(cs, .red), screen = picture(ss, .blue), sizes: [CardSource: CGSize] = [.me: cs, .screen(0): ss]
                let own = scene.places(in: frame) { sizes[$0] }
                // As a drag that has gone nowhere yet writes it.
                var touched = scene
                for p in own { touched = touched.with(p.source) { $0.box = CardSpot.box(p.box, in: frame) } }
                let new = touched.places(in: frame) { sizes[$0] }
                XCTAssertEqual(new.map(\.source), own.map(\.source))
                for (a, b) in zip(own, new) where p(a, inside: frame) {
                    for (x, y) in [(a.box, b.box), (a.picture, b.picture)] {
                        XCTAssertEqual(x.minX, y.minX, accuracy: 0.01, name); XCTAssertEqual(x.minY, y.minY, accuracy: 0.01, name)
                        XCTAssertEqual(x.width, y.width, accuracy: 0.01, name); XCTAssertEqual(x.height, y.height, accuracy: 0.01, name)
                    }
                    XCTAssertEqual(a.radius, b.radius, accuracy: 0.01, name)
                }
                let was = bytes(SceneCompositor.draw(scene, size: frame, camera: camera, screen: screen), frame)
                // The card form itself, with nothing moved.
                let still = bytes(SceneCompositor.draw(scene.with(.me) { $0.level = 0 }.with(.screen(0)) { $0.level = 0 }, size: frame, camera: camera, screen: screen), frame)
                XCTAssertLessThanOrEqual(most(was, still), 1, "\(shape) \(name)")
            }
        } }
    }
    private func p(_ a: SceneLayout.Place, inside frame: CGSize) -> Bool { a.box.width > 0 }

    func testShapeStaysAndItCannotGetLost() throws {
        for (shape, frame) in OldLayoutTests.frames { for (name, scene) in OldLayoutTests.scenes(shape) { for camera in OldLayoutTests.cameras { for screen in OldLayoutTests.screens {
            let sizes: [CardSource: CGSize] = [.me: camera, .screen(0): screen], own = scene.places(in: frame) { sizes[$0] }
            for p in own { for (x, y, w) in [(-9.0, 4.0, 0.3), (0.5, 0.5, 0.0001), (0.2, 0.9, 50), (1.4, -0.4, 0.5)] {
                let new = try XCTUnwrap(scene.with(p.source) { $0.box = .init(x: x, y: y, width: w) }.places(in: frame) { sizes[$0] }.first { $0.source == p.source })
                XCTAssertEqual(new.box.width / new.box.height, p.box.width / p.box.height, accuracy: 0.001, name)
                let seen = new.box.intersection(CGRect(origin: .zero, size: frame)), least = min(frame.width, frame.height) * 0.07
                XCTAssertGreaterThanOrEqual(min(seen.width, seen.height), least, "\(name) \(x) \(y) \(w)")
                XCTAssertTrue(new.picture.insetBy(dx: -0.01, dy: -0.01).contains(new.box), "no hole in it: \(name)")
            } }
        } } } }
    }

    func testCrop() throws {
        let frame = CGSize(width: 1920, height: 1080), sizes: [CardSource: CGSize] = [.me: CGSize(width: 1920, height: 1080), .screen(0): CGSize(width: 1600, height: 1000)]
        let scene = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide)
        func at(_ s: SceneLayout, _ c: CardSource, mirrored: Set<CardSource> = []) throws -> SceneLayout.Place { try XCTUnwrap(s.places(in: frame, mirrored: mirrored) { sizes[$0] }.first { $0.source == c }) }
        for source in [CardSource.me, .screen(0)] { for mirrored in [Set<CardSource>(), [.me]] {
            let own = try at(scene, source, mirrored: mirrored), m = mirrored.contains(source)
            // Starting a crop changes nothing.
            let begun = try at(scene.with(source) { $0.crop = CardSpot.crop(own, mirrored: m) }, source, mirrored: mirrored)
            XCTAssertEqual(begun.box, own.box)
            XCTAssertEqual(begun.picture.minX, own.picture.minX, accuracy: 0.01); XCTAssertEqual(begun.picture.width, own.picture.width, accuracy: 0.01)
            // Twice as close, then dragged: the picture follows the mouse, and never leaves a hole.
            let close = try at(scene.with(source) { $0.crop = CardSpot.cropped(own, zoom: 2, mirrored: m) }, source, mirrored: mirrored)
            XCTAssertEqual(close.picture.width, own.picture.width * 2, accuracy: 0.01)
            XCTAssertEqual(close.box, own.box)
            let dragged = try at(scene.with(source) { $0.crop = CardSpot.cropped(close, by: CGSize(width: 40, height: -25), mirrored: m) }, source, mirrored: mirrored)
            XCTAssertEqual(dragged.picture.minX, close.picture.minX + 40, accuracy: 0.01)
            XCTAssertEqual(dragged.picture.minY, close.picture.minY - 25, accuracy: 0.01)
            let far = try at(scene.with(source) { $0.crop = CardSpot.cropped(close, by: CGSize(width: 90000, height: 90000), mirrored: m) }, source, mirrored: mirrored)
            XCTAssertEqual(far.picture.minX, far.box.minX, accuracy: 0.01); XCTAssertEqual(far.picture.minY, far.box.minY, accuracy: 0.01)
            // Moved and made smaller, the same part shows.
            let c = CardSpot.crop(dragged, mirrored: m), small = try at(scene.with(source) { $0.crop = c; $0.box = .init(x: 0.3, y: 0.4, width: 0.2) }, source, mirrored: mirrored)
            XCTAssertEqual(CardSpot.crop(small, mirrored: m).x, c.x, accuracy: 0.0001); XCTAssertEqual(CardSpot.crop(small, mirrored: m).zoom, c.zoom, accuracy: 0.0001)
        } }
        // A mirrored picture shows the same part of what was filmed.
        let c = Card.Crop(x: 0.4, y: 0.5, zoom: 2), plain = try at(scene.with(.me) { $0.crop = c }, .me), turned = try at(scene.with(.me) { $0.crop = c }, .me, mirrored: [.me])
        XCTAssertEqual(plain.picture.minX - plain.box.minX, turned.box.maxX - turned.picture.maxX, accuracy: 0.01)
    }

    func testFrontAndBack() {
        let size = { (_: CardSource) -> CGSize? in CGSize(width: 1600, height: 900) }, frame = CGSize(width: 1920, height: 1080)
        for (shape, _) in OldLayoutTests.frames { for (name, scene) in OldLayoutTests.scenes(shape) where scene.shownCards.count > 1 {
            for source in scene.shownCards {
                XCTAssertEqual(scene.putting(source, front: true).places(in: frame, size: size).last?.source, source, name)
                XCTAssertEqual(scene.putting(source, front: false).places(in: frame, size: size).first?.source, source, name)
                XCTAssertEqual(scene.putting(source, front: true).putting(source, front: false).places(in: frame, size: size).first?.source, source, name)
                XCTAssertEqual(scene.putting(source, front: true).reset().places(in: frame, size: size), scene.places(in: frame, size: size), name)
            }
        } }
    }

    func testSnapping() {
        let frame = CGSize(width: 1000, height: 600), r = CGRect(x: 100, y: 100, width: 200, height: 100), margin = 15.0
        var m = CardSpot.move(r, by: CGSize(width: -95, height: 0), in: frame, near: 8)
        XCTAssertEqual(m.rect.minX, 0); XCTAssertEqual(m.guides, [.init(upright: true, at: 0)])
        m = CardSpot.move(r, by: CGSize(width: -88, height: -83), in: frame, near: 8)
        XCTAssertEqual(m.rect.origin, CGPoint(x: margin, y: margin)); XCTAssertEqual(m.guides.count, 2)
        m = CardSpot.move(r, by: CGSize(width: 304, height: 146), in: frame, near: 8)
        XCTAssertEqual(m.rect.midX, 500); XCTAssertEqual(m.rect.midY, 300)
        m = CardSpot.move(r, by: CGSize(width: -95, height: 0), in: frame, near: 0)
        XCTAssertEqual(m.rect.minX, 5, "not while Command is held"); XCTAssertEqual(m.guides, [])
        for c in [(0.0, 0.0), (1, 0), (0, 1), (1, 1)] {
            let s = CardSpot.resize(r, corner: (c.0, c.1), by: CGSize(width: c.0 > 0 ? 40 : -40, height: 0), in: frame, near: 0).rect
            XCTAssertEqual(s.width / s.height, 2, accuracy: 0.0001)
            XCTAssertEqual(s.width, 240, accuracy: 0.0001)
            XCTAssertEqual(c.0 > 0 ? s.minX : s.maxX, c.0 > 0 ? r.minX : r.maxX, accuracy: 0.0001, "the corner across stays")
            XCTAssertEqual(c.1 > 0 ? s.minY : s.maxY, c.1 > 0 ? r.minY : r.maxY, accuracy: 0.0001)
        }
        let edge = CardSpot.resize(r, corner: (0, 0), by: CGSize(width: -97, height: 0), in: frame, near: 8)
        XCTAssertEqual(edge.rect.minX, 0, accuracy: 0.0001); XCTAssertEqual(edge.guides, [.init(upright: true, at: 0)])
        XCTAssertEqual(edge.rect.width / edge.rect.height, 2, accuracy: 0.0001)
    }

    // MARK: Saved

    func testSavedAndOlderVersions() throws {
        // Untouched: not a word more in the file.
        let old = SceneFile(changes: [.init(at: 0, scene: SceneLayout().inMode(.overlay, .wide))]), text = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        for word in ["cards", "starts", "level", "arrangement"] { XCTAssertFalse(text.contains(word), word) }
        XCTAssertTrue(text.contains(#"recorder.scene\/1"#))
        for (_, scene) in OldLayoutTests.scenes(.wide) {
            let new = scene.with(.me) { $0.box = .init(x: 0.2, y: 0.3, width: 0.4); $0.crop = .init(x: 0.4, y: 0.6, zoom: 1.5); $0.level = 3 }
            let data = try JSONEncoder().encode(SceneFile(changes: [.init(at: 0, scene: new, starts: true)])), back = try JSONDecoder().decode(SceneFile.self, from: data)
            XCTAssertEqual(back.changes, [.init(at: 0, scene: new, starts: true)])
            // What an older version reads is as it was: the mode and its floating box, and the arrangement.
            XCTAssertEqual(back.changes[0].scene.mode, scene.mode); XCTAssertEqual(back.changes[0].scene.box, scene.box); XCTAssertEqual(back.changes[0].scene.stack, scene.stack)
            XCTAssertEqual(back.changes[0].scene.arrangement, scene.arrangement)
            XCTAssertEqual(new.reset().places(in: CGSize(width: 1920, height: 1080)) { _ in CGSize(width: 1600, height: 900) }, scene.places(in: CGSize(width: 1920, height: 1080)) { _ in CGSize(width: 1600, height: 900) })
        }
    }

    func testStretches() {
        let over = SceneLayout().inMode(.overlay, .wide), me = SceneLayout()
        var f = SceneFile(changes: [.init(at: 0, scene: me), .init(at: 2, scene: over), .init(at: 3, scene: { var s = over; s.box.x = 0.2; return s }()), .init(at: 6, scene: me)])
        XCTAssertEqual(f.stretch(at: 1, in: 10).range, .init(start: 0, end: 2)); XCTAssertEqual(f.stretch(at: 2.5, in: 10).range, .init(start: 2, end: 6)); XCTAssertEqual(f.stretch(at: 9, in: 10).range, .init(start: 6, end: 10))
        XCTAssertFalse(f.canSplit(at: 2.1, in: 10))
        f.split(at: 4, in: 10)
        XCTAssertEqual(f.shown(in: 10).map(\.range), [.init(start: 2, end: 4), .init(start: 4, end: 6)])
        XCTAssertEqual(f.scene(at: 4.5).box.x, 0.2, "nothing looks different yet")
        f.change(in: f.stretch(at: 5, in: 10).range) { $0.with(.screen(0)) { $0.box = .init(x: 0.5, y: 0.5, width: 0.5) } }
        XCTAssertFalse(f.scene(at: 3).isPlaced); XCTAssertTrue(f.scene(at: 5).isPlaced)
        // The ends still drag, and the split goes along.
        f.move(f.shown(in: 10)[1], start: true, to: 3.5, in: 10)
        XCTAssertEqual(f.shown(in: 10).map(\.range), [.init(start: 2, end: 3.5), .init(start: 3.5, end: 6)])
        f.move(f.shown(in: 10)[0], start: false, to: 5, in: 10)
        XCTAssertEqual(f.shown(in: 10).map(\.range), [.init(start: 2, end: 5), .init(start: 5, end: 6)])
        XCTAssertTrue(f.isSplit(at: 5.5, in: 10)); XCTAssertFalse(f.isSplit(at: 3, in: 10))
        f.join(at: 5.5, in: 10)
        XCTAssertEqual(f.shown(in: 10).map(\.range), [.init(start: 2, end: 6)]); XCTAssertFalse(f.scene(at: 5.5).isPlaced)
        var empty = SceneFile()
        empty.split(at: 3, in: 10)
        XCTAssertEqual(empty.stretch(at: 5, in: 10).range, .init(start: 3, end: 10))
    }

    // MARK: In the editor

    func testOneStepOneStretchOrAll() async throws {
        let item = try await take(changes: [.init(at: 0, scene: SceneLayout().inMode(.overlay, .wide)), .init(at: 2, scene: SceneLayout()), .init(at: 4, scene: SceneLayout().inMode(.background, .wide))]), e = try await open(item)
        defer { e.close() }
        let before = e.timeline
        e.seek(1)
        // A drag of many moves is one step.
        for i in 1...10 { e.changeCards(done: nil, moved(.screen(0), 0.7 - Double(i) * 0.04, 0.4, 0.3)) }
        XCTAssertNil(e.undoName)
        e.changeCards(done: "Move Screen", nil)
        XCTAssertEqual(e.undoName, "Move Screen")
        XCTAssertEqual(try scene(e, 1).card(.screen(0))?.box?.x ?? 0, 0.3, accuracy: 0.0001)
        XCTAssertFalse(try scene(e, 3).isPlaced); XCTAssertFalse(try scene(e, 5).isPlaced)
        XCTAssertEqual(e.undo(), "Move Screen"); XCTAssertEqual(e.timeline, before, "one step back is all of it")
        XCTAssertEqual(e.redo(), "Move Screen"); XCTAssertTrue(try scene(e, 1).isPlaced)
        // Where only you show.
        e.seek(3)
        e.changeCards(done: "Move Me", moved(.me, 0.3, 0.3, 0.5))
        XCTAssertTrue(try scene(e, 3).isPlaced); XCTAssertEqual(try scene(e, 1).card(.screen(0))?.box?.x ?? 0, 0.3, accuracy: 0.0001)
        // Split, and only what follows changes.
        e.seek(1); e.splitScreen(); e.seek(1.5)
        e.changeCards(done: "Move Screen", moved(.screen(0), 0.8, 0.8, 0.2))
        XCTAssertEqual(try scene(e, 0.5).card(.screen(0))?.box?.x ?? 0, 0.3, accuracy: 0.0001); XCTAssertEqual(try scene(e, 1.5).card(.screen(0))?.box?.x, 0.8)
        XCTAssertEqual(e.screenParts.map(\.range), [.init(start: 0, end: 1), .init(start: 1, end: 2), .init(start: 4, end: 6)])
        // The whole take.
        e.layoutForAll()
        for t in [0.5, 1.5, 3, 5] { XCTAssertEqual(try scene(e, t).card(.screen(0))?.box?.x, 0.8); XCTAssertEqual(try scene(e, t).mode, .overlay) }
        XCTAssertEqual(e.screenParts.map(\.range), [.init(start: 0, end: 6)])
        e.undo()
        XCTAssertEqual(try scene(e, 5).mode, .background)
        // Saved, and there when it's opened again. And in a version of the film.
        let now = e.timeline
        let kept = try FilmVersions.save(try XCTUnwrap(e.settled()), name: "Moved", for: item.movie)
        e.seek(1.5); e.changeCards(done: "Reset Places") { $0.reset() }
        XCTAssertFalse(try scene(e, 1.5).isPlaced)
        let again = try await open(item)
        XCTAssertFalse(try scene(again, 1.5).isPlaced); XCTAssertTrue(try scene(again, 0.5).isPlaced)
        XCTAssertNotNil(try FilmVersions.open(kept.id, now: try Edit.load(for: item.movie), for: item.movie))
        again.close()
        let version = try await open(item)
        defer { version.close() }
        XCTAssertEqual(version.timeline.scenes, now.scenes)
    }

    func testHideLayoutsAndKeys() async throws {
        let e = try await open(try await take()), model = AppModel.shared
        defer { model.edit = nil; model.room = .record; e.close() }
        model.edit = e; model.room = .cutting
        func key(_ code: UInt16, _ text: String = "", shift: Bool = false) throws -> Bool {
            model.act(try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [], timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
        }
        e.seek(3)
        // With nothing selected the arrows step through the video, as before.
        XCTAssertTrue(try key(124)); XCTAssertEqual(e.head.time, 3 + 1.0 / 30, accuracy: 0.02); XCTAssertEqual(e.timeline.scenes, nil)
        XCTAssertFalse(try key(125))
        e.pickCard(.screen(0))
        let at = try place(e, .screen(0)).box, time = e.head.time
        for _ in 0..<5 { XCTAssertTrue(try key(123)) }
        XCTAssertTrue(try key(125, shift: true))
        XCTAssertEqual(e.head.time, time, "the playhead stays")
        XCTAssertEqual(try place(e, .screen(0)).box.minX, at.minX - 10 * 0.72, accuracy: 0.01); XCTAssertEqual(try place(e, .screen(0)).box.minY, at.minY + 20 * 0.72, accuracy: 0.01)
        XCTAssertEqual(e.undo(), "Move Screen"); XCTAssertEqual(try place(e, .screen(0)).box, at, "presses after each other are one step"); XCTAssertNil(e.undoName)
        // Escape lets go, Delete hides.
        e.pickCard(.me); XCTAssertTrue(try key(53)); XCTAssertNil(e.selection)
        e.pickCard(.me); XCTAssertTrue(try key(51)); XCTAssertEqual(try scene(e, 3).shownCards, [.screen(0)]); XCTAssertNil(e.pickedCard)
        e.pickCard(.screen(0)); XCTAssertTrue(try key(51)); XCTAssertEqual(try scene(e, 3).shownCards, [.screen(0)], "never nothing at all")
        e.undo()
        e.pickCard(.screen(0)); e.deleteSelection(); XCTAssertTrue(try scene(e, 3).isJustMe)
        // The row's numbers, for the whole stretch.
        for n in 1...9 {
            XCTAssertTrue(try key(0, "\(n)"))
            let choices = { e.layoutChoices(at: 3) }
            for _ in 0..<100 where choices().firstIndex(where: \.on) != n - 1 { try await Task.sleep(for: .milliseconds(30)) }
            XCTAssertEqual(choices().firstIndex(where: \.on), n - 1)
            XCTAssertEqual(e.cardStretch, .init(start: 0, end: 6))
        }
        // A layout begins in its own places. The one that is on does nothing.
        e.changeCards(done: "Move Screen", moved(.screen(0), 0.4, 0.4, 0.5))
        e.pickLayout(try XCTUnwrap(e.layoutChoices(at: 3).first(where: \.on))); XCTAssertTrue(try scene(e, 3).isPlaced)
        e.pickLayout(e.layoutChoices(at: 3)[2]); XCTAssertFalse(try scene(e, 3).isPlaced)
        // Swap sides puts a moved one back in the layout's place.
        e.lay(SceneLayout().arranged(.side, has: [.me, .screen(0)], .native), at: 3)
        e.changeCards(done: "Move Screen", moved(.screen(0), 0.4, 0.4, 0.5)); e.swapSides(at: 3)
        XCTAssertNil(try scene(e, 3).card(.screen(0))?.box); XCTAssertLessThan(try place(e, .screen(0)).box.midX, try place(e, .me).box.midX)
    }

    func testWithoutAScreen() async throws {
        let plain = try await open(try await take(1, screen: false))
        XCTAssertNil(plain.cardStage); XCTAssertFalse(plain.hasScreen); XCTAssertNil(plain.pickedCard); XCTAssertFalse(plain.nudge(1, 0))
        plain.close()
        // A layout that was changed, and then its screen file went missing: you fill the picture.
        let item = try await take(2), e = try await open(item)
        e.seek(3)
        e.changeCards(done: "Move Me", moved(.me, 0.2, 0.2, 0.3)); e.changeCards(done: "Move Screen", moved(.screen(0), 0.7, 0.7, 0.4))
        e.close()
        try FileManager.default.moveItem(at: SceneFile.screenURL(for: item.movie), to: dir.appendingPathComponent("away.mov"))
        let gone = try await open(item)
        defer { gone.close() }
        XCTAssertNil(gone.cardStage)
        gone.changeCards(done: "x", nil)
        XCTAssertTrue(try scene(gone, 3).isPlaced, "kept for when the file is back")
        let c = try await shown(gone, 3), whole = try await open(try await take(3, screen: false)), d = try await shown(whole, 3)
        whole.close()
        XCTAssertLessThan(average(c, d), 2)
    }

    /// Every changed layout: the editor's picture, during the drag and after it, and the exported video.
    func testEditorAndExportAreTheSame() async throws {
        let out = ProcessInfo.processInfo.environment["PLACE_SHOTS"].map { URL(fileURLWithPath: $0) }, has: [CardSource] = [.me, .screen(0)]
        for (n, frame, wide, wideScreen) in [(1, FrameShape.wide, true, true), (2, .tall, true, true), (3, .native, false, true), (4, .wide, true, false)] {
            let item = try await take(n, wide: wide, wideScreen: wideScreen, frame: frame), e = try await open(item)
            let layouts: [(String, (SceneLayout) -> SceneLayout)] = [
                ("over-moved", { $0.inMode(.overlay, frame).with(.screen(0)) { $0.box = .init(x: 0.3, y: 0.7, width: 0.35) } }),
                ("over-face-small", { $0.inMode(.overlay, frame).with(.me) { $0.box = .init(x: 0.35, y: 0.6, width: 0.6) }.putting(.me, front: true) }),
                ("behind-cropped", { $0.inMode(.background, frame).with(.screen(0)) { $0.crop = .init(x: 0.7, y: 0.6, zoom: 2.2) } }),
                ("side-moved", { $0.arranged(.side, has: has, frame).with(.me) { $0.box = .init(x: 0.8, y: 0.3, width: 0.3); $0.crop = .init(x: 0.42, y: 0.45, zoom: 1.6) }.with(.screen(0)) { $0.box = .init(x: 0.42, y: 0.55, width: 0.7) } }),
                ("round-moved", { $0.arranged(.round, has: has, frame).with(.me) { $0.box = .init(x: 0.2, y: 0.25, width: 0.25) } }),
            ]
            e.seek(3)
            let untouched = try await shown(e, 3)
            var during: [CGImage] = [], after: [CGImage] = []
            for (i, one) in layouts.enumerated() {
                e.seek(Double(i) + 0.5)
                e.changeCards(done: nil, one.1)
                try await Task.sleep(for: .milliseconds(150))
                during.append(try await shown(e, Double(i) + 0.5))
                e.changeCards(done: one.0, nil)
                after.append(try await shown(e, Double(i) + 0.5))
                e.seek(Double(i) + 1)
                e.splitScreen()
            }
            e.close()
            let video = try await exported(item, layouts.indices.map { Double($0) + 0.5 })
            for (i, one) in layouts.enumerated() {
                XCTAssertGreaterThan(average(untouched, after[i]), 3, "\(frame) \(one.0) looks different")
                for j in 0..<i { XCTAssertGreaterThan(average(after[j], after[i]), 1.5, "\(one.0) is not \(layouts[j].0)") }
                XCTAssertLessThan(average(during[i], after[i]), 0.2, "\(frame) \(one.0) while dragging")
                XCTAssertLessThan(average(after[i], video[i]), 2, "\(frame) \(one.0) exported")
                if let out { for (kind, image) in [("editor", after[i]), ("export", video[i])] { try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("frame-\(n)-\(frame.rawValue)-\(one.0)-\(kind).png")) } }
            }
            // The small picture of a finished take.
            let small = try await XCTUnwrapAsync(await AppModel.finishedPicture(item.movie)), full = try await exported(item, [1])[0]
            XCTAssertLessThan(average(small, full), 4)
        }
    }
    private func XCTUnwrapAsync<T>(_ v: T?) async throws -> T { try XCTUnwrap(v) }

    /// Margins on, off and on again in the editor, also with things placed by hand: the export shows what the editor does, and what was placed stays placed.
    func testMarginsInTheEditorAndTheExport() async throws {
        let out = ProcessInfo.processInfo.environment["PLACE_SHOTS"].map { URL(fileURLWithPath: $0) }, has: [CardSource] = [.me, .screen(0)]
        for (n, frame) in [(1, FrameShape.wide), (2, .tall)] {
            let made: [(String, SceneLayout)] = [("side", SceneLayout().arranged(.side, has: has, frame)), ("stack", SceneLayout().arranged(.stack, has: has, frame)), ("wider", SceneLayout().arranged(.wider, has: has, frame)),
                                                 ("placed", SceneLayout().arranged(.side, has: has, frame).with(.me) { $0.box = .init(x: 0.7, y: 0.4, width: 0.4); $0.crop = .init(x: 0.42, y: 0.45, zoom: 1.4) })]
            // As a take from before there was space.
            let item = try await take(n, frame: frame, changes: made.enumerated().map { i, one in var old = one.1; old.gaps = nil; return .init(at: Double(i) * 1.5, scene: old) }), e = try await open(item)
            let times = made.indices.map { Double($0) * 1.5 + 0.5 }
            var flat: [CGImage] = [], on: [CGImage] = []
            for t in times { flat.append(try await shown(e, t)) }
            for (i, t) in times.enumerated() {
                e.seek(t)
                XCTAssertEqual(e.gaps(at: t), false)
                let before = try scene(e, t)
                e.toggleGaps(at: t)
                XCTAssertEqual(e.gaps(at: t), true)
                XCTAssertEqual(try scene(e, t).cards, before.cards, "\(made[i].0): nothing placed by hand is lost")
            }
            try await Task.sleep(for: .milliseconds(150))
            for t in times { on.append(try await shown(e, t)) }
            XCTAssertNotNil(e.settled())
            let video = try await exported(item, times)
            for i in times.indices {
                XCTAssertGreaterThan(average(flat[i], on[i]), 0.8, "\(frame) \(made[i].0) looks different")
                XCTAssertLessThan(average(on[i], video[i]), 2, "\(frame) \(made[i].0) exported")
                if let out { for (kind, image) in [("editor", on[i]), ("export", video[i]), ("off", flat[i])] { try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("margins-\(frame.rawValue)-\(made[i].0)-\(kind).png")) } }
            }
            for t in times { e.toggleGaps(at: t) }
            try await Task.sleep(for: .milliseconds(150))
            for (i, t) in times.enumerated() { let again = try await shown(e, t); XCTAssertLessThan(average(flat[i], again), 0.2, "\(frame) \(made[i].0) off again") }
            e.close()
        }
    }

    /// The real mouse, on the whole editor in a window nobody sees: select, drag with guides, a corner, a crop. Pictures when PLACE_SHOTS names a folder.
    func testWithTheMouse() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, out = ProcessInfo.processInfo.environment["PLACE_SHOTS"].map { URL(fileURLWithPath: $0) }
        defer { model.edit = nil; model.room = .record }
        for (n, name, frame, size) in [(1, "large", FrameShape.wide, CGSize(width: 1440, height: 900)), (2, "small", .wide, Fit.smallest), (3, "tall-large", .tall, CGSize(width: 1440, height: 900)), (4, "tall-small", .tall, Fit.smallest), (5, "medium", .wide, CGSize(width: 1180, height: 760))] {
            let item = try await take(n, frame: frame, changes: [.init(at: 0, scene: SceneLayout().inMode(.overlay, frame)), .init(at: 3, scene: SceneLayout())]), e = try await open(item)
            defer { e.close() }
            model.edit = e; model.room = .cutting
            e.seek(1)
            let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)), needs = NSHostingController(rootView: view).sizeThatFits(in: size)
            XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, name); XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, name)
            let host = FirstMouse(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.alphaValue = 0
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.orderFrontRegardless()
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(1))
            func player(_ v: NSView) -> NSView? { v.layer is AVPlayerLayer ? v : v.subviews.lazy.compactMap(player).first }
            let screenView = try XCTUnwrap(player(host)), b = screenView.convert(screenView.bounds, to: host), top = host.isFlipped ? b.minY : size.height - b.maxY
            let v = LayerOnPicture.video(e.frameSize, in: b.size).offsetBy(dx: b.minX, dy: top)
            func mouse(_ type: NSEvent.EventType, _ p: CGPoint, _ flags: NSEvent.ModifierFlags = []) async throws {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: p.x, y: size.height - p.y), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(50))
            }
            func click(_ p: CGPoint) async throws { try await mouse(.leftMouseDown, p); try await mouse(.leftMouseUp, p); try await Task.sleep(for: .milliseconds(150)) }
            func on(_ p: CGPoint) -> CGPoint { CGPoint(x: v.minX + p.x / e.frameSize.width * v.width, y: v.minY + p.y / e.frameSize.height * v.height) }
            func shoot(_ what: String) async throws {
                guard let out else { return }
                try await Task.sleep(for: .milliseconds(500))
                // The player draws outside what can be photographed here: its own frame goes in its place.
                let picture = CALayer()
                picture.contents = try await shown(e, 1); picture.contentsGravity = .resizeAspect; picture.frame = screenView.bounds
                screenView.layer?.addSublayer(picture)
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                picture.removeFromSuperlayer()
                try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("editor-\(name)-\(what).png"))
            }
            try await shoot("0-open")
            // Your face: a click selects it and doesn't play.
            try await click(on(CGPoint(x: e.frameSize.width * 0.12, y: e.frameSize.height * 0.92)))
            XCTAssertEqual(e.pickedCard, .me, name); XCTAssertFalse(e.playing)
            try await shoot("1-face")
            try await click(on(CGPoint(x: try place(e, .screen(0)).box.midX, y: try place(e, .screen(0)).box.midY)))
            XCTAssertEqual(e.pickedCard, .screen(0), name)
            try await shoot("2-screen")
            // Drag it by its middle to a little beside the middle of the frame: it snaps.
            let was = try place(e, .screen(0)).box, goal = CGPoint(x: e.frameSize.width / 2 + 3 * e.frameSize.width / v.width, y: e.frameSize.height * 0.6), undo = e.undoName
            // Make it smaller first, by its corner.
            let corner = on(CGPoint(x: was.maxX, y: was.maxY)), by = min(40, was.width / e.frameSize.width * v.width * 0.3)
            let from = CGPoint(x: min(max(corner.x, v.minX + 7), v.maxX - 7), y: min(max(corner.y, v.minY + 7), v.maxY - 7))
            for (type, k) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, 0.5), (.leftMouseDragged, 1), (.leftMouseUp, 1)] { try await mouse(type, CGPoint(x: from.x - by * k, y: from.y - by * k)) }
            let less = try place(e, .screen(0)).box
            XCTAssertLessThan(less.width, was.width - 1, name); XCTAssertEqual(less.minX, was.minX, accuracy: 0.5); XCTAssertEqual(less.width / less.height, was.width / was.height, accuracy: 0.001)
            XCTAssertEqual(e.undoName, "Resize Screen", name); XCTAssertNotEqual(e.undoName, undo)
            let start = on(CGPoint(x: less.midX, y: less.midY)), to = on(goal)
            try await mouse(.leftMouseDown, start)
            for i in 1...6 { try await mouse(.leftMouseDragged, CGPoint(x: start.x + (to.x - start.x) * Double(i) / 6, y: start.y + (to.y - start.y) * Double(i) / 6)) }
            XCTAssertEqual(try place(e, .screen(0)).box.midX, e.frameSize.width / 2, accuracy: 0.5, "\(name): snapped to the middle")
            try await shoot("3-dragging")
            try await mouse(.leftMouseUp, to)
            XCTAssertEqual(e.undoName, "Move Screen", name)
            XCTAssertFalse(try scene(e, 5).isPlaced, "only this stretch")
            try await shoot("4-moved")
            // Crop: a drag inside changes what shows, not where it is.
            let still = try place(e, .screen(0)).box
            e.cropping = true
            e.changeCards(done: "Crop Screen") { $0.with(.screen(0)) { $0.crop = .init(x: 0.5, y: 0.5, zoom: 2) } }
            try await Task.sleep(for: .milliseconds(400))
            let c = on(CGPoint(x: still.midX, y: still.midY)), part = try place(e, .screen(0)).picture
            try await mouse(.leftMouseDown, c); for i in 1...4 { try await mouse(.leftMouseDragged, CGPoint(x: c.x - Double(i) * 8, y: c.y - Double(i) * 3)) }
            try await mouse(.leftMouseUp, CGPoint(x: c.x - 32, y: c.y - 12))
            XCTAssertEqual(try place(e, .screen(0)).box, still, name); XCTAssertLessThan(try place(e, .screen(0)).picture.minX, part.minX - 5, name)
            XCTAssertEqual(e.undoName, "Crop Screen")
            try await shoot("5-crop")
            if out != nil { try NSBitmapImageRep(cgImage: try await exported(item, [1])[0]).representation(using: .png, properties: [:])?.write(to: XCTUnwrap(out).appendingPathComponent("editor-\(name)-6-exported.png")) }
            e.cropping = false
            // A click beside the picture's cards lets go. All of it is covered here, so Escape does it.
            e.clearSelection()
            XCTAssertNil(e.pickedCard)
            model.edit = nil
        }
    }
}
