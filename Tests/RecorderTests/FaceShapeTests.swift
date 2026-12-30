import AppKit
@testable import Capture
import CoreImage
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import XCTest

/// Faces over a screen as circles, squares or wide: the sums, the saved form, the monitor, the take and the editor. Nothing is on the screen and nothing is heard.
@MainActor
final class FaceShapeTests: XCTestCase {
    private let wide = CGSize(width: 1920, height: 1080), tall = CGSize(width: 1080, height: 1920)
    private let guests: [CardSource] = ["a", "b", "c"].map { .guest($0) }
    private var dir: URL!, model: AppModel?, edit: EditorModel?
    private var was: [(String, Any?)] = []
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", "tileGaps", "faceShape", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "presentGuestPlace"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        was = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("faces-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        edit?.close()
        edit = nil
        if let model {
            if model.isTaking { model.cancelTake() }
            try? await Task.sleep(for: .milliseconds(100))
            model.call.leave()
            model.putBack()
            model.closeEditor()
            SnippetModel.shared.pose(.idle)
            model.present.menu.present = nil
        }
        model = nil
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
    }

    private func size(_ source: CardSource) -> CGSize? { source.isScreen ? wide : CGSize(width: 1280, height: 720) }

    private func layout(_ arrangement: Arrangement, people: Int, screens: Int = 1, _ shape: FaceShape, _ frame: FrameShape = .wide) -> SceneLayout {
        let has = [.me] + guests.prefix(people - 1) + (0..<screens).map { CardSource.screen($0) }
        return SceneLayout().arranged(arrangement, has: has, main: .screen(0), frame).shaped(shape)
    }

    private func faces(_ s: SceneLayout, in frame: CGSize) -> [SceneLayout.Place] { s.places(in: frame, size: size).filter { !$0.source.isScreen } }

    // MARK: Saved

    func testOldLayoutsAreAsTheyWereAndAnUnknownShapeIsACircle() throws {
        let old = layout(.round, people: 2, .circle)
        XCTAssertNil(old.faces)
        let json = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("faces"))
        let read = try JSONDecoder().decode(SceneLayout.self, from: json)
        XCTAssertEqual(read, old)
        for p in faces(read, in: wide) {
            XCTAssertEqual(p.box.width, p.box.height, "A circle")
            XCTAssertEqual(p.radius, p.box.width / 2)
        }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        object["faces"] = "star"
        let newer = try JSONDecoder().decode(SceneLayout.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(newer, old, "A word from a newer version: circles")
    }

    func testTheShapeIsSaved() throws {
        for shape in [FaceShape.square, .wide] {
            let s = layout(.monitors, people: 2, screens: 2, shape)
            XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(s)).faces, shape)
        }
        XCTAssertNil(layout(.round, people: 1, .wide).inMode(.camera, .wide).faces)
    }

    // MARK: Places

    func testEveryShapeStaysInTheFrameAndNoneIsOverAnother() {
        for (arrangement, screens) in [(Arrangement.round, 1), (.monitors, 2), (.staggered, 2), (.monitors, 3)] {
            for (frame, size) in [(FrameShape.wide, wide), (.tall, tall)] {
                for people in 1...4 {
                    let circles = faces(layout(arrangement, people: people, screens: screens, .circle, frame), in: size)
                    XCTAssertEqual(circles.count, people)
                    for shape in FaceShape.allCases {
                        let say = "\(arrangement) \(screens) \(frame) \(people) \(shape)"
                        let all = faces(layout(arrangement, people: people, screens: screens, shape, frame), in: size)
                        XCTAssertEqual(all.count, people, say)
                        for (i, p) in all.enumerated() {
                            XCTAssertEqual(p.box.width / p.box.height, shape.ratio, accuracy: 0.001, say)
                            XCTAssertEqual(p.radius, shape.radius(p.box.height), accuracy: 0.001, say)
                            XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(p.box), "\(say) \(p.box)")
                            XCTAssertLessThanOrEqual(p.box.height, circles[i].box.height + 0.001, say)
                            if shape != .wide { XCTAssertEqual(p.box, circles[i].box, say) }
                            XCTAssertEqual(p.box.height, all[0].box.height, accuracy: 0.001, "All the same: \(say)")
                            for other in all.dropFirst(i + 1) { XCTAssertFalse(p.box.intersects(other.box), say) }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(faces(layout(.round, people: 1, .wide), in: wide)[0].box.height, faces(layout(.round, people: 1, .circle), in: wide)[0].box.height, accuracy: 0.001, "One face never gets smaller")
    }

    func testAFacePutByHandKeepsItsHeightAndMiddle() throws {
        let circle = layout(.round, people: 2, .circle).with(.me) { $0.box = .init(x: 0.4, y: 0.6, width: 0.2) }
        let before = try XCTUnwrap(faces(circle, in: wide).first { $0.source == .me })
        for shape in [FaceShape.wide, .square, .circle] {
            let now = circle.shaped(.wide).shaped(shape)
            let p = try XCTUnwrap(faces(now, in: wide).first { $0.source == .me })
            XCTAssertEqual(p.box.height, before.box.height, accuracy: 0.001)
            XCTAssertEqual(p.box.midX, before.box.midX, accuracy: 0.001)
            XCTAssertEqual(p.box.midY, before.box.midY, accuracy: 0.001)
            XCTAssertEqual(p.box.width, before.box.height * shape.ratio, accuracy: 0.001)
        }
        XCTAssertEqual(circle.shaped(.wide).card(.me)?.box?.width ?? 0, 0.2 * 16 / 9, accuracy: 1e-9)
        // Cropped, it still is the shape of the faces.
        let cropped = circle.shaped(.wide).with(.me) { $0.crop = .init(zoom: 2) }
        let p = try XCTUnwrap(faces(cropped, in: wide).first { $0.source == .me })
        XCTAssertEqual(p.box.width / p.box.height, 16.0 / 9, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(p.picture.width, p.box.width)
    }

    func testTilesKeepTheirWidth() {
        let side = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide).with(.me) { $0.box = .init(x: 0.3, y: 0.5, width: 0.3) }
        XCTAssertEqual(side.shaped(.wide).card(.me)?.box?.width, 0.3)
        XCTAssertEqual(side.shaped(.wide).shaped(.circle), side)
        XCTAssertFalse(side.floatsFaces)
        XCTAssertFalse(SceneLayout().arranged(.round, has: [.me, .guest("a")], .wide).floatsFaces, "No screen under them")
        XCTAssertTrue(layout(.staggered, people: 1, screens: 2, .circle).floatsFaces)
    }

    func testBesideOrAboveTheOtherMonitorTheHeightStays() throws {
        let has: [CardSource] = [.me, .screen(0), .screen(1)]
        let follow = SceneLayout().arranged(.round, has: has, main: .screen(0), .wide).shaped(.wide).with(.me) { $0.box = .init(x: 0.5, y: 0.5, width: 0.3) }
        let side = follow.showing(.side, has: has, .wide, in: wide, size: size)
        XCTAssertEqual(side.faces, .wide)
        let p = try XCTUnwrap(faces(side, in: wide).first)
        XCTAssertEqual(p.box.width / p.box.height, 16.0 / 9, accuracy: 0.001)
        let main = try XCTUnwrap(side.places(in: wide, size: size).first { $0.source == .screen(0) }).box
        XCTAssertTrue(main.insetBy(dx: -0.5, dy: -0.5).contains(p.box), "\(main) \(p.box)")
    }

    // MARK: On the monitor

    func testRowsOfFacesOnSmallAndLargeMonitors() {
        for monitor in [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: 0, y: 0, width: 3840, height: 2160), CGRect(x: 0, y: 0, width: 800, height: 600)] {
            for ratio in [1, 16.0 / 9] {
                for count in 1...4 {
                    let d = SnippetPlaces.face(on: monitor), me = CGRect(x: monitor.maxX - d * ratio - 20, y: 20, width: d * ratio, height: d)
                    let row = PresentPlaces.row(count, size: d, ratio: ratio, at: nil, beside: me, in: monitor)
                    XCTAssertEqual(row.circles.count, count)
                    XCTAssertTrue(row.isFree(of: me), "\(monitor) \(ratio) \(count)")
                    XCTAssertTrue(monitor.insetBy(dx: -0.5, dy: -0.5).contains(row.rect), "\(monitor) \(ratio) \(count) \(row.rect)")
                    for (i, one) in row.circles.enumerated() {
                        XCTAssertEqual(one.width / one.height, ratio, accuracy: 0.001)
                        for other in row.circles.dropFirst(i + 1) { XCTAssertFalse(one.intersects(other)) }
                    }
                }
            }
        }
    }

    func testAnotherShapeMovesARowOnlyAsFarAsItMust() throws {
        let monitor = CGRect(x: 0, y: 0, width: 1920, height: 1080), me = CGRect(x: 1600, y: 24, width: 240, height: 240)
        let circles = PresentPlaces.row(2, size: 240, at: CGPoint(x: 900, y: 700), beside: me, in: monitor)
        let wide = try XCTUnwrap(PresentPlaces.reshaped(circles, ratio: 16.0 / 9, beside: me, in: monitor))
        XCTAssertEqual(wide.circles[0].midX, 900, accuracy: 0.001)
        XCTAssertEqual(wide.circles[0].midY, 700, accuracy: 0.001)
        XCTAssertEqual(wide.circles[0].height, 240)
        XCTAssertFalse(wide.circles[0].intersects(wide.circles[1]))
        let back = try XCTUnwrap(PresentPlaces.reshaped(wide, ratio: 1, beside: me, in: monitor))
        XCTAssertEqual(back, circles)
        // Beside your face, it is pushed off it and no further.
        let close = PresentPlaces.row(1, size: 240, at: nil, beside: me, in: monitor)
        let bigger = CGRect(x: me.midX - me.width * 8 / 9, y: me.minY, width: me.width * 16 / 9, height: me.height)
        let shown = SnippetPlaces.kept(bigger, in: monitor)
        let moved = try XCTUnwrap(PresentPlaces.reshaped(close, ratio: 16.0 / 9, beside: shown, in: monitor))
        XCTAssertTrue(moved.isFree(of: shown))
        XCTAssertEqual(moved.circles[0].midY, close.circles[0].midY, accuracy: 0.001)
        XCTAssertEqual(moved.circles[0].maxX, shown.minX - 240 * 0.08, accuracy: 0.001)
    }

    func testWideFacesInATallVideoAreApart() {
        let first = SceneLayout.Box(x: 0.7, y: 0.8, width: 0.5)
        let their = PresentPlaces.apart(.init(x: 0.6, y: 0.8, width: 0.5), ratio: 16.0 / 9, from: [(first, 16.0 / 9)], in: tall)
        let h = 0.5 * tall.width * 9 / 16
        XCTAssertTrue(abs(their.x - first.x) * tall.width >= 0.5 * tall.width - 1 || abs(their.y - first.y) * tall.height >= h - 1)
    }

    // MARK: While presenting

    private func presenting(_ guests: [String]) async throws -> (AppModel, PretendEngine, Monitor) {
        let engine = PretendEngine(), model = AppModel(engine: engine), present = model.present
        self.model = model
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        let monitor = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
        model.scene.podcast = true
        present.there = { [monitor] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.cards = { guests }
        present.share = { _ in model.scene.screen.onChange?(monitor.frame.size, nil) }
        present.unshare = { model.scene.screen.onChange?(nil, nil) }
        model.record()
        engine.currentTime = 1
        present.start(on: monitor)
        for _ in 0..<300 where !present.isOn { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(present.isOn)
        model.scene.linkedChanged(guests)
        present.guestsChanged()
        try await Task.sleep(for: .milliseconds(80))
        engine.currentTime = 4
        return (model, engine, monitor)
    }

    func testChangingTheShapeDuringATakeIsOneChangeAndOneStep() async throws {
        let (model, engine, monitor) = try await presenting(["guest-a"])
        let present = model.present, scene = model.scene
        var round: [Bool] = []
        let page = NSView()
        present.pageView = { page }
        present.placePage = { _, r in round.append(r) }
        let me = present.circle, their = present.row.circles[0], changes = scene.file.changes.count
        let shown = scene.scene.places(in: wide, size: size).filter { !$0.source.isScreen }
        engine.currentTime = 6
        present.faceShape = .wide
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(present.circle.height, me.height, accuracy: 0.001)
        XCTAssertEqual(present.circle.width, me.height * 16 / 9, accuracy: 0.001)
        XCTAssertTrue(monitor.frame.contains(present.circle))
        XCTAssertEqual(present.row.circles[0].height, their.height, accuracy: 0.001)
        XCTAssertTrue(present.row.isFree(of: present.circle))
        XCTAssertEqual(scene.file.changes.count, changes + 1, "One new layout")
        XCTAssertEqual(scene.file.changes.last?.at, 6)
        XCTAssertEqual(scene.file.scene(at: 6).faces, .wide)
        XCTAssertNil(scene.file.scene(at: 5.9).faces)
        for p in scene.scene.places(in: wide, size: size) where !p.source.isScreen {
            let old = try XCTUnwrap(shown.first { $0.source == p.source })
            XCTAssertEqual(p.box.height, old.box.height, accuracy: 0.5)
            XCTAssertEqual(p.box.width, p.box.height * 16 / 9, accuracy: 0.5)
        }
        XCTAssertEqual(round.last, false, "The page's tiles are square, the mask cuts them")
        // One step takes all of it back.
        model.undo()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertNil(scene.scene.faces)
        XCTAssertEqual(scene.faces, .circle)
        XCTAssertEqual(scene.scene.places(in: wide, size: size).filter { !$0.source.isScreen }.map(\.box), shown.map(\.box))
        XCTAssertEqual(present.circle.width, present.circle.height, accuracy: 0.001, "On the monitor too")
    }

    func testTheShapeIsRememberedAndTheMenuOffersIt() async throws {
        let (model, _, _) = try await presenting([])
        let present = model.present
        func titles() -> [String] {
            let menu = NSMenu()
            present.fill(menu, with: present.menu)
            return menu.items.map(\.title)
        }
        XCTAssertTrue(titles().contains("Face Shape"))
        present.faceShape = .square
        XCTAssertEqual(UserDefaults.standard.string(forKey: "faceShape"), "square")
        XCTAssertEqual(SceneModel().faces, .square)
        present.faceSize = .large
        XCTAssertEqual(present.circle.width, present.circle.height)
        present.setView(.beside)
        XCTAssertFalse(titles().contains("Face Shape"), "Nobody floats there")
    }

    func testALayoutFromBeforeTheShapeTakesItsNewWidth() {
        let scene = SceneModel()
        scene.screen.onChange?(wide, nil)
        let old = SceneLayout().arranged(.round, has: [.me, .screen(0)], .wide).with(.me) { $0.box = .init(x: 0.5, y: 0.5, width: 0.2) }
        scene.faces = .wide
        scene.use(old)
        XCTAssertEqual(scene.scene.card(.me)?.box?.width ?? 0, 0.2 * 16 / 9, accuracy: 1e-9)
        scene.faces = .circle
        XCTAssertEqual(scene.scene.card(.me)?.box?.width ?? 0, 0.2, accuracy: 1e-9)
    }

    // MARK: In the editor

    func testTheEditorChangesOnePartInOneStep() async throws {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 640, height: 360), screen: CGSize(width: 640, height: 360), seconds: 8, codec: .h264)
        let round = SceneLayout().arranged(.round, has: [.me, .screen(0)], .wide).with(.me) { $0.box = .init(x: 0.8, y: 0.7, width: 0.2) }
        let side = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide)
        try SceneFile(frame: .wide, changes: [.init(at: 0, scene: round), .init(at: 2, scene: round.shaped(.square)), .init(at: 4, scene: side)]).save(for: movie)
        let e = EditorModel(await TakeLibrary.item(movie))
        edit = e
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        XCTAssertEqual(e.faces(at: 1), .circle)
        XCTAssertEqual(e.faces(at: 3), .square)
        XCTAssertNil(e.faces(at: 5), "Side by side: nobody floats")
        let before = e.timeline
        e.setFaces(.wide, at: 1)
        XCTAssertEqual(e.faces(at: 1), .wide)
        XCTAssertEqual(e.faces(at: 3), .wide, "The whole part")
        XCTAssertEqual(e.layout(at: 3)?.scene.card(.me)?.box?.width ?? 0, 0.2 * 16 / 9, accuracy: 1e-9)
        XCTAssertEqual(e.layout(at: 5)?.scene, side)
        XCTAssertEqual(e.undoName, "Faces")
        e.undo()
        XCTAssertEqual(e.timeline, before)
        // A face dragged where the part has two shapes keeps one height in both.
        e.seek(3)
        e.changeCards(done: "Move Me") { $0.with(.me) { $0.box = .init(x: 0.5, y: 0.5, width: 0.25) } }
        XCTAssertEqual(e.layout(at: 3)?.scene.card(.me)?.box?.width ?? 0, 0.25, accuracy: 1e-9)
        XCTAssertEqual(e.layout(at: 1)?.scene.card(.me)?.box?.width ?? 0, 0.25, accuracy: 1e-9)
        // Another layout for the part keeps the shape of each moment.
        e.lay(e.layout(at: 3)!.scene, at: 1)
        XCTAssertNil(e.layout(at: 1)?.scene.faces)
        XCTAssertEqual(e.layout(at: 3)?.scene.faces, .square)
    }

    // MARK: A look at them

    private func picture(_ size: CGSize, _ color: CIColor, person: Bool) -> CIImage {
        let whole = CGRect(origin: .zero, size: size)
        var out = CIImage(color: color).cropped(to: whole)
        if person {
            // A head and shoulders in the middle, so a cut through them is seen.
            func disc(_ x: Double, _ y: Double, _ r: Double) -> CIImage {
                SceneCompositor.rounded(CIImage(color: CIColor(red: 0.96, green: 0.8, blue: 0.66)).cropped(to: whole), CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), r)
            }
            out = disc(size.width / 2, size.height * 0.58, size.height * 0.2).composited(over: disc(size.width / 2, -size.height * 0.05, size.height * 0.42).composited(over: out))
        } else {
            for i in 0..<12 {
                out = CIImage(color: CIColor(red: 0.3, green: 0.34, blue: 0.4)).cropped(to: CGRect(x: size.width * 0.06, y: size.height * (0.06 + Double(i) * 0.075), width: size.width * (i % 3 == 0 ? 0.5 : 0.85), height: size.height * 0.025)).composited(over: out)
            }
        }
        return out
    }

    /// Frames as the export draws them. Only with FACE_SHOTS.
    func testPictures() throws {
        guard let folder = ProcessInfo.processInfo.environment["FACE_SHOTS"] else { throw XCTSkip("no FACE_SHOTS") }
        let out = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let context = CIContext(), camera = CGSize(width: 1280, height: 720), screen = picture(wide, CIColor(red: 0.85, green: 0.87, blue: 0.9), person: false)
        let others = Dictionary(uniqueKeysWithValues: zip(guests, [CIColor(red: 0.2, green: 0.5, blue: 0.4), CIColor(red: 0.5, green: 0.3, blue: 0.5), CIColor(red: 0.6, green: 0.35, blue: 0.2)]).map { ($0, picture(camera, $1, person: true)) })
        let me = picture(camera, CIColor(red: 0.2, green: 0.35, blue: 0.65), person: true)
        for (name, frame, size, arrangement, screens) in [("round", FrameShape.wide, wide, Arrangement.round, 1), ("round-tall", .tall, tall, .round, 1), ("monitors", .wide, wide, .monitors, 2), ("staggered", .wide, wide, .staggered, 2)] {
            for people in [1, 4] {
                for shape in FaceShape.allCases {
                    var all = others
                    if screens > 1 { all[.screen(1)] = picture(wide, CIColor(red: 0.75, green: 0.8, blue: 0.72), person: false) }
                    let image = SceneCompositor.draw(layout(arrangement, people: people, screens: screens, shape, frame), size: size, camera: me, screen: screen, others: all)
                    let made = try XCTUnwrap(context.createCGImage(image, from: CGRect(origin: .zero, size: size)))
                    try XCTUnwrap(NSBitmapImageRep(cgImage: made).representation(using: .png, properties: [:])).write(to: out.appendingPathComponent("\(name)-\(people)-\(shape.rawValue).png"))
                }
            }
        }
    }
}
