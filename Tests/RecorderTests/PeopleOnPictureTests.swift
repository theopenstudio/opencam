import AppKit
import Call
import WebKit
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import XCTest

/// Moving, hiding and shrinking people on the picture: the saved layout, the finished video and the live picture. Everybody is made up and drawn.
final class PeopleOnPictureTests: XCTestCase {
    private let a = CardSource.guest("a"), b = CardSource.guest("b"), screen = CardSource.screen(0)
    private let sizes: [CardSource: CGSize] = [.me: CGSize(width: 3840, height: 2160), .screen(0): CGSize(width: 2880, height: 1800), .guest("a"): CGSize(width: 1280, height: 720), .guest("b"): CGSize(width: 720, height: 1280)]
    private let frames: [(FrameShape, CGSize)] = [(.wide, CGSize(width: 1920, height: 1080)), (.tall, CGSize(width: 1080, height: 1920)), (.native, CGSize(width: 1920, height: 1440))]
    private func size(_ s: CardSource) -> CGSize? { sizes[s] }

    // MARK: The layout

    func testABallInEveryLayoutAndFrame() {
        for (shape, frame) in frames {
            for arrangement in Arrangement.allCases {
                for has in [[.me, a], [.me, a, screen], [.me, a, b, screen], [.me, screen]] as [[CardSource]] {
                    let plain = SceneLayout().arranged(arrangement, has: has, main: has[1], shape)
                    guard plain.arrangement != nil, plain.shownCards.count > 1 else { continue }
                    for who in plain.shownCards where !who.isScreen {
                        let what = "\(shape) \(arrangement) \(has) \(who)", ball = plain.balling(who, true, in: frame, size: size)
                        XCTAssertTrue(ball.isBall(who), what)
                        XCTAssertNotEqual(ball.look, plain.look, "\(what): the layout as shown is another")
                        let places = ball.places(in: frame, size: size), all = CGRect(origin: .zero, size: frame).insetBy(dx: -0.5, dy: -0.5)
                        XCTAssertEqual(places.last?.source, who, "\(what): on top")
                        for p in places {
                            XCTAssertTrue(all.contains(p.box), "\(what): \(p)")
                            XCTAssertTrue(p.picture.insetBy(dx: -0.5, dy: -0.5).contains(p.box), "\(what): an empty edge in \(p)")
                        }
                        let at = places.last!
                        XCTAssertEqual(at.box.width, at.box.height, accuracy: 0.5, "\(what): round")
                        XCTAssertEqual(at.radius, at.box.width / 2, accuracy: 0.5, what)
                        // The rest share the picture as if they weren't there.
                        let rest = places.dropLast().map(\.box), without = plain.hiding(who, has: has, shape).places(in: frame, size: size).map(\.box)
                        if arrangement != .round, arrangement != .monitors, arrangement != .staggered, arrangement != .speaker { XCTAssertEqual(rest.count, without.count, what) }
                        // And back as it was.
                        if !plain.floatsFaces { XCTAssertEqual(ball.balling(who, false, in: frame, size: size), plain, what) } else { XCTAssertFalse(ball.balling(who, false, in: frame, size: size).isBall(who), what) }
                    }
                }
            }
        }
    }

    func testBallsStandBesideEachOtherAndNobodyAloneIsOne() {
        for (shape, frame) in frames {
            var s = SceneLayout().arranged(.stage, has: [.me, a, b, screen], main: screen, shape)
            for who in [CardSource.me, a, b] { s = s.balling(who, true, in: frame, size: size) }
            let balls = s.places(in: frame, size: size).filter { !$0.source.isScreen }.map(\.box)
            XCTAssertEqual(balls.count, 3)
            for (i, x) in balls.enumerated() { for y in balls.dropFirst(i + 1) { XCTAssertFalse(x.insetBy(dx: 1, dy: 1).intersects(y), "\(shape)") } }
            XCTAssertEqual(s.places(in: frame, size: size).first?.source, screen)
            // The screen went and so did the others: whoever is left fills the picture.
            let alone = s.places(in: frame) { $0 == self.a ? self.sizes[$0] : nil }
            XCTAssertEqual(alone.map(\.source), [a])
            XCTAssertEqual(alone[0].box.width, frame.width, accuracy: 1)
            XCTAssertEqual(alone[0].box.height, frame.height, accuracy: 1)
            XCTAssertFalse(SceneLayout().arranged(.solo, has: [.me, a], main: a, shape).canBall(a))
            XCTAssertFalse(s.canBall(screen))
        }
    }

    func testABallStaysThroughHidingFacesAndMonitors() {
        let has: [CardSource] = [.me, a, b, screen], frame = frames[0].1
        let s = SceneLayout().arranged(.round, has: has, main: screen, .wide).balling(a, true, at: .init(x: 0.2, y: 0.3, width: 0.1), in: frame, size: size)
        let box = s.card(a)?.box
        XCTAssertEqual(box?.x ?? 0, 0.2, accuracy: 0.001)
        XCTAssertEqual(s.hiding(b, has: has, .wide).card(a), s.card(a))
        XCTAssertEqual(s.hiding(b, has: has, .wide).showing(b, has: has, .wide).card(a), s.card(a))
        XCTAssertEqual(s.shaped(.wide).card(a)?.box, box, "Always round, whatever the faces are")
        XCTAssertEqual(s.shaped(.wide).places(in: frame, size: size).first { $0.source == a }?.box.width ?? 0, 192, accuracy: 1)
        XCTAssertTrue(s.unplaced.isBall(a))
        XCTAssertFalse(s.reset().isBall(a))
        XCTAssertFalse(s.arranged(.side, has: has, .wide).isBall(a), "Another layout lays everybody out anew")
    }

    // MARK: On disk

    func testOldAndNewFiles() throws {
        let old = #"{"changes":[{"at":0,"scene":{"arrangement":"side","box":{"width":0.46,"x":0.73,"y":0.3},"cards":[{"source":"me"},{"source":"guest:a"}],"mode":"camera"}}],"frame":"wide","schema":"recorder.scene/2"}"#
        let file = try JSONDecoder().decode(SceneFile.self, from: Data(old.utf8)), scene = file.changes[0].scene
        XCTAssertEqual(scene.balls, [])
        XCTAssertNil(scene.card(a)?.ball)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(file), as: UTF8.self).contains("ball"), "Nothing new is written into an old take")
        let new = scene.balling(a, true, in: frames[0].1, size: size), data = try JSONEncoder().encode(SceneFile(changes: [.init(at: 0, scene: new)]))
        XCTAssertEqual(try JSONDecoder().decode(SceneFile.self, from: data).changes[0].scene, new)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"ball\":true"))
    }

    // MARK: The finished video

    private func flat(_ color: CIColor, _ s: CardSource) -> CIImage { CIImage(color: color).cropped(to: CGRect(origin: .zero, size: sizes[s]!)) }

    /// The video has everybody where `places` has them, which is what the live picture and the editor draw from.
    func testTheVideoIsWhatWasSeen() throws {
        let frame = CGSize(width: 960, height: 540), has: [CardSource] = [.me, a, b, screen], colors: [CardSource: CIColor] = [.me: .red, a: .green, b: .blue, screen: .white]
        var all: [SceneLayout] = []
        for arrangement in [Arrangement.side, .stage, .beside, .round, .speaker] {
            let s = SceneLayout().arranged(arrangement, has: has, main: a, .wide)
            all.append(s.balling(a, true, at: .init(x: 0.3, y: 0.4, width: 0.12), in: frame, size: size))
            all.append(s.balling(a, true, in: frame, size: size).balling(.me, true, in: frame, size: size))
            all.append(s.hiding(b, has: has, .wide).balling(a, true, in: frame, size: size))
        }
        for (i, scene) in all.enumerated() {
            let drawn = SceneCompositor.draw(scene, size: frame, camera: flat(.red, .me), screen: flat(.white, screen), others: [a: flat(.green, a), b: flat(.blue, b)])
            var bytes = [UInt8](repeating: 0, count: Int(frame.width * frame.height) * 4)
            CIContext(options: [.workingColorSpace: NSNull()]).render(drawn, toBitmap: &bytes, rowBytes: Int(frame.width) * 4, bounds: CGRect(origin: .zero, size: frame), format: .RGBA8, colorSpace: nil)
            let places = scene.places(in: frame, size: size)
            func top(_ p: CGPoint) -> CardSource? {
                places.last { q in
                    guard q.box.insetBy(dx: 2, dy: 2).contains(p) else { return false }
                    let r = min(q.radius, q.box.width / 2), c = q.box.insetBy(dx: r, dy: r), dx = max(c.minX - p.x, 0, p.x - c.maxX), dy = max(c.minY - p.y, 0, p.y - c.maxY)
                    return hypot(dx, dy) <= r - 2
                }?.source
            }
            for p in places {
                let at = CGPoint(x: p.box.midX, y: p.box.midY)
                // On the rim of a ball it is half of each.
                guard !places.contains(where: { scene.isBall($0.source) && abs(hypot(at.x - $0.box.midX, at.y - $0.box.midY) - $0.radius) < 4 }) else { continue }
                guard let who = top(at), let want = colors[who] else { continue }
                let o = (Int(at.y) * Int(frame.width) + Int(at.x)) * 4, got = [bytes[o], bytes[o + 1], bytes[o + 2]].map { Double($0) / 255 }
                for (g, w) in zip(got, [want.red, want.green, want.blue]) { XCTAssertEqual(g, w, accuracy: 0.1, "\(i): \(who) at \(at)") }
            }
            // Just outside the circle, in its corner, is whoever is under it.
            if let ball = places.last, scene.isBall(ball.source) {
                let at = CGPoint(x: ball.box.minX + 3, y: ball.box.minY + 3)
                if let who = top(at), let want = colors[who] {
                    let o = (Int(at.y) * Int(frame.width) + Int(at.x)) * 4
                    XCTAssertEqual(Double(bytes[o]) / 255, want.red, accuracy: 0.1, "\(i): corner")
                    XCTAssertNotEqual(who, ball.source)
                }
            }
        }
    }

    // MARK: The mouse on the picture

    func testWhoseButtonsShow() {
        let picture = CGRect(x: 10, y: 20, width: 1000, height: 560)
        let tile = PeopleSpots.Spot(source: a, box: CGRect(x: 10, y: 20, width: 500, height: 560), radius: 0), ball = PeopleSpots.Spot(source: b, box: CGRect(x: 100, y: 450, width: 110, height: 110), radius: 55, ball: true)
        let all = [tile, ball]
        XCTAssertEqual(PeopleSpots.hovered(CGPoint(x: 155, y: 500), all, now: nil, in: picture), b)
        XCTAssertEqual(PeopleSpots.hovered(CGPoint(x: 102, y: 452), all, now: nil, in: picture), a, "Its corner isn't it")
        XCTAssertNil(PeopleSpots.hovered(CGPoint(x: 800, y: 300), all, now: nil, in: picture))
        let bar = PeopleSpots.bar(for: ball, in: picture)
        XCTAssertLessThan(bar.maxY, ball.box.minY, "No room under it, so over it")
        XCTAssertEqual(PeopleSpots.hovered(CGPoint(x: bar.midX, y: bar.midY), all, now: b, in: picture), b, "On its own buttons they stay")
        XCTAssertEqual(PeopleSpots.hovered(CGPoint(x: bar.midX, y: bar.midY), all, now: nil, in: picture), a)
        for x in stride(from: 10.0, through: 950, by: 90) { for y in stride(from: 20.0, through: 520, by: 50) {
            let s = PeopleSpots.Spot(source: b, box: CGRect(x: x, y: y, width: 60, height: 60), radius: 30, ball: true)
            XCTAssertTrue(picture.contains(PeopleSpots.bar(for: s, in: picture)), "\(x) \(y)")
        } }
        XCTAssertTrue(ball.resizes(at: CGPoint(x: 155 + 39, y: 505 + 39)))
        XCTAssertFalse(ball.resizes(at: CGPoint(x: 155, y: 505)))
    }

    /// Which guest the call's page has in front, in a page with the same tiles.
    @MainActor
    func testThePageDrawsABallOverTheOneWhoCameLater() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("<!doctype html><div id=guests><div class=tile style='left: 10%; top: 20%; width: 15%'></div><div class=tile style='left: 0%; top: 0%; width: 100%'></div></div>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let page = try XCTUnwrap(CallPage(files: folder))
        defer { page.close() }
        let web = try XCTUnwrap(page.view.subviews.first as? WKWebView)
        func ask(_ s: String) async throws -> String { try await web.callAsyncJavaScript("return " + s, arguments: [:], in: nil, contentWorld: .page) as? String ?? "" }
        for _ in 0..<200 { if (try? await ask("String(document.querySelectorAll('.tile').length)")) == "2" { break }; try await Task.sleep(for: .milliseconds(20)) }
        page.stack([.init(part: CGRect(x: 0, y: 0, width: 1, height: 1), radius: 0), .init(part: CGRect(x: 0.1, y: 0.2, width: 0.15, height: 0.3), radius: 40)])
        let got = try await ask("[...document.querySelectorAll('.tile')].map((t) => t.style.zIndex + ' ' + t.style.borderRadius).join('|')")
        XCTAssertEqual(got, "2 40px|1 ")
        page.stack([])
        let none = try await ask("[...document.querySelectorAll('.tile')].map((t) => t.style.zIndex + t.style.borderRadius).join('')")
        XCTAssertEqual(none, "")
    }
}

/// The same in the running app: a made-up camera, made-up guests, and no window.
@MainActor
final class PeopleLiveTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var scene: SceneModel { model.scene }
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "faceShape"]
    private let a = CardSource.guest("guest-a"), b = CardSource.guest("guest-b")

    override func setUp() async throws {
        _ = NSApplication.shared
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("people-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        scene.podcast = true
        model.engine(didUpdateVideoStats: 30, dropped: 0, width: 1920, height: 1080)
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.call.leave()
        model.putBack()
        model.closeEditor()
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    func testSixStackedFacesStayWhereTheyWere() throws {
        scene.linkedChanged(["guest-a", "guest-b", "guest-c", "guest-d", "guest-e"])
        scene.stackFaces()
        let boxes = scene.roomFaces.compactMap { scene.scene.card($0)?.box }
        XCTAssertEqual(boxes.count, 6)
        XCTAssertEqual(Set(boxes.map(\.x)).count, 1)
        scene.place(a, at: .init(x: 0.23, y: 0.5, width: 0.1))
        let kept = scene.scene.card(b)?.box
        scene.hide(.me)
        XCTAssertEqual(scene.scene.card(b)?.box, kept)
        scene.showFaces(only: b)
        XCTAssertEqual(scene.scene.shownCards, [b])
        scene.showFaces(only: nil)
        XCTAssertEqual(scene.scene.card(a)?.box?.x, 0.23)
        XCTAssertEqual(scene.scene.card(b)?.box, kept)
    }

    func testHidingAndBringingBackWithTwoAndThree() {
        for all in [["guest-a"], ["guest-a", "guest-b"]] {
            scene.linkedChanged(all)
            let before = scene.scene, people = [CardSource.me] + all.map(CardSource.guest)
            XCTAssertEqual(Set(scene.scene.shownCards), Set(people))
            for who in people {
                scene.hide(who)
                XCTAssertFalse(scene.scene.shows(who))
                XCTAssertEqual(scene.hiddenPeople, [who])
                XCTAssertTrue(scene.sources.contains(who), "Still here")
                scene.bringBack(who)
                XCTAssertEqual(scene.scene, before, "\(who) with \(all.count)")
                XCTAssertEqual(scene.hiddenPeople, [])
            }
        }
        // Two of three, brought back in the other order.
        let before = scene.scene
        scene.hide(a); scene.hide(.me)
        XCTAssertEqual(scene.hiddenPeople, [.me, a])
        XCTAssertFalse(scene.canHide(b), "The last one stays")
        scene.hide(b)
        XCTAssertTrue(scene.scene.shows(b))
        scene.bringBack(a); scene.bringBack(.me)
        XCTAssertEqual(scene.scene, before)
        // After another layout was picked they join that one.
        scene.hide(a)
        scene.use(scene.scene.arranged(.stack, has: scene.sources, scene.frame))
        if !scene.scene.shows(a) { scene.bringBack(a) }
        XCTAssertTrue(scene.scene.shows(a))
    }

    func testABallMovesHidesAndComesBackWhereItWas() throws {
        scene.linkedChanged(["guest-a"])
        scene.linkedChanged(["guest-a", "guest-b"])
        let before = scene.scene
        scene.ball(a, true)
        XCTAssertTrue(scene.isBall(a))
        let there = SceneLayout.Box(x: 0.2, y: 0.25, width: 0.1)
        scene.place(a, at: there, front: true)
        XCTAssertEqual(scene.scene.card(a)?.box, there)
        scene.hide(a)
        scene.bringBack(a)
        XCTAssertEqual(scene.scene.card(a)?.box, there)
        XCTAssertTrue(scene.isBall(a))
        scene.hide(b)
        XCTAssertTrue(scene.isBall(a), "The others stay as they are")
        scene.bringBack(b)
        scene.ball(a, false)
        XCTAssertEqual(scene.scene, before)
        scene.ball(a, true)
        XCTAssertEqual(scene.scene.card(a)?.box, there, "Where it was the last time")
    }

    /// Not only balls: a tile goes where it is dragged as well, at that size, over the others, who stay.
    func testATileIsDraggedToo() throws {
        scene.linkedChanged(["guest-a", "guest-b"])
        let size = CGSize(width: 1280, height: 720)
        func places() -> [SceneLayout.Place] { scene.scene.places(in: size) { [scene] in scene.sources.contains($0) ? CGSize(width: 1280, height: 720) : nil } }
        let before = places(), was = try XCTUnwrap(before.first { $0.source == a }).box
        let to = was.offsetBy(dx: 150, dy: 40).insetBy(dx: was.width * 0.1, dy: was.height * 0.1)
        scene.place(a, at: CardSpot.box(to, in: size), front: true)
        let now = places(), new = try XCTUnwrap(now.last)
        XCTAssertEqual(new.source, a, "Over the others")
        XCTAssertEqual(new.box.midX, to.midX, accuracy: 1)
        XCTAssertEqual(new.box.midY, to.midY, accuracy: 1)
        XCTAssertEqual(new.box.width, to.width, accuracy: 1)
        for who in [CardSource.me, b] { XCTAssertEqual(now.first { $0.source == who }?.box, before.first { $0.source == who }?.box) }
    }

    func testWhileRecordingEachIsNotedAndCanBeUndone() async throws {
        scene.linkedChanged(["guest-a"])
        scene.linkedChanged(["guest-a", "guest-b"])
        model.record()
        for _ in 0..<200 where model.state != .recording { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.state, .recording)
        var seen: [SceneLayout] = [scene.scene]
        engine.currentTime = 1; scene.ball(a, true); seen.append(scene.scene)
        engine.currentTime = 2; scene.place(a, at: .init(x: 0.5, y: 0.5, width: 0.1), front: true); seen.append(scene.scene)
        engine.currentTime = 3; scene.hide(b); seen.append(scene.scene)
        engine.currentTime = 4; scene.bringBack(b); seen.append(scene.scene)
        let noted = scene.file.changes.map(\.scene)
        for one in seen { XCTAssertTrue(noted.contains { $0.cards == one.cards && $0.arrangement == one.arrangement }, "Noted in the take") }
        XCTAssertEqual(model.state, .recording, "The recording isn't touched")
        for want in seen.dropLast().reversed() {
            model.undo()
            XCTAssertEqual(scene.scene.cards, want.cards)
        }
    }
}
