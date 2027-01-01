import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render

final class CardTests: XCTestCase {
    private let three: [CardSource] = [.me, .camera2, .screen(0)]
    private let sizes: [CardSource: CGSize] = [.me: CGSize(width: 3840, height: 2160), .camera2: CGSize(width: 1440, height: 1080), .screen(0): CGSize(width: 2880, height: 1800), .guest("a"): CGSize(width: 1080, height: 1920)]
    private let frames: [(FrameShape, CGSize)] = [(.native, CGSize(width: 3840, height: 2160)), (.wide, CGSize(width: 1920, height: 1080)), (.tall, CGSize(width: 1080, height: 1920)), (.native, CGSize(width: 1920, height: 1440))]

    // MARK: On disk

    func testLastReleasesFileReadsAsBefore() throws {
        let old = #"{"changes":[{"at":0,"scene":{"box":{"width":0.46,"x":0.73,"y":0.3},"mode":"overlay"}},{"at":4,"scene":{"box":{"width":0.25,"x":0.85,"y":0.82},"crop":[[0,0.1],[1,0.8]],"fill":true,"mode":"background","source":1,"zoom":2,"panX":0.5}}],"frame":"tall","schema":"recorder.scene/1"}"#
        let file = try JSONDecoder().decode(SceneFile.self, from: Data(old.utf8))
        XCTAssertEqual(file.changes[0].scene, SceneLayout(mode: .overlay, box: .init(x: 0.73, y: 0.3, width: 0.46)))
        XCTAssertNil(file.changes[1].scene.arrangement)
        XCTAssertEqual(file.changes[1].scene.source, 1)
        let a = try JSONSerialization.jsonObject(with: JSONEncoder().encode(file)) as? NSDictionary, b = try JSONSerialization.jsonObject(with: Data(old.utf8)) as? NSDictionary
        XCTAssertEqual(a, b, "Written back as it was, with nothing new in it")
    }

    func testCardsRoundTrip() throws {
        var scene = SceneLayout().arranged(.speaker, has: three + [.guest("6F1C")], main: .guest("6F1C"), .wide).hiding(.camera2, has: three + [.guest("6F1C")], .wide)
        scene = scene.knowing(CGRect(x: 0.25, y: 0.25, width: 0.25, height: 0.5), in: .me)
        let data = try JSONEncoder().encode(SceneFile(changes: [.init(at: 0, scene: scene)]))
        XCTAssertEqual(try JSONDecoder().decode(SceneFile.self, from: data).changes[0].scene, scene)
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        for want in ["recorder.scene/2", "\"guest:6F1C\"", "\"screen:0\"", "\"camera2\"", "\"speaker\"", "\"hidden\":true"] { XCTAssertTrue(text.contains(want), want) }
        XCTAssertNil(CardSource(word: "screen:x"))
        XCTAssertNil(CardSource(word: "someone"))
        XCTAssertEqual(CardSource(word: "guest:a:b"), .guest("a:b"))
    }

    // MARK: Where they go

    func testEveryArrangementInEveryFrame() {
        for (shape, frame) in frames {
            for arrangement in Arrangement.allCases {
                for has in [three, [.me, .screen(0)], [.me, .camera2], three + [.guest("a")]] as [[CardSource]] {
                    for main in has {
                        for (fill, side) in [(nil, nil), (true, nil), (nil, .first), (nil, .last), (true, .last)] as [(Bool?, ScreenSide?)] {
                            var scene = SceneLayout().arranged(arrangement, has: has, main: main, shape)
                            scene.fill = fill
                            guard scene.arrangement != nil else { XCTAssertEqual(scene, SceneLayout(box: scene.box, fill: fill)); continue }
                            scene.screenSide = side
                            let places = scene.places(in: frame) { self.sizes[$0] }, what = "\(shape) \(arrangement) \(has) \(main) \(fill ?? false) \(side?.rawValue ?? "")"
                            XCTAssertEqual(Set(places.map(\.source)), Set(scene.shownCards), what)
                            let all = CGRect(origin: .zero, size: frame).insetBy(dx: -0.01, dy: -0.01)
                            for p in places {
                                XCTAssertTrue(all.contains(p.box), "\(what): \(p) is outside")
                                XCTAssertTrue(p.picture.insetBy(dx: -0.01, dy: -0.01).contains(p.box), "\(what): \(p) shows an empty edge")
                                let size = sizes[p.source]!
                                XCTAssertEqual(p.picture.width / p.picture.height, size.width / size.height, accuracy: 0.001, "\(what): \(p) is stretched")
                                if p.source.isScreen, fill == nil { XCTAssertEqual(p.box, p.picture, "\(what): all of the screen shows") }
                            }
                            for (i, a) in places.enumerated() {
                                for b in places.dropFirst(i + 1) where ![.round, .edge, .monitors, .staggered].contains(arrangement) && (arrangement != .speaker || i > 0) { XCTAssertFalse(a.box.insetBy(dx: 0.01, dy: 0.01).intersects(b.box), "\(what): \(a.source) and \(b.source) overlap") }
                            }
                            for card in scene.shownCards where scene.shownCards.count > 1 {
                                let less = scene.hiding(card, has: has, shape)
                                XCTAssertFalse(less.arrangement == nil ? less.mode == .camera && card == .me : less.places(in: frame) { self.sizes[$0] }.contains { $0.source == card }, "\(what): \(card) is hidden")
                                XCTAssertTrue(less.showing(card, has: has, shape).shows(card), "\(what): \(card) is back")
                            }
                        }
                    }
                }
            }
        }
    }

    /// The same space around the tiles and between them, the same round corners, and as much on the left as on the right. Off, or in an older take: edge to edge.
    func testMarginsBetweenTiles() throws {
        let people: [CardSource] = [.me, .guest("a"), .guest("b")]
        func size(_ s: CardSource) -> CGSize? { s.isScreen ? sizes[.screen(0)] : CGSize(width: 1920, height: 1080) }
        for (shape, frame) in frames {
            let gap = min(frame.width, frame.height) * 0.025, all = CGRect(origin: .zero, size: frame)
            for (arrangement, has) in [(Arrangement.side, Array(people.prefix(2))), (.stack, Array(people.prefix(2))), (.side, [.me, .screen(0)]), (.stack, [.me, .screen(0)]), (.wider, [.me, .screen(0)]), (.wider, people + [.screen(0)]), (.beside, people), (.stage, people)] {
                for side in [nil, ScreenSide.first, .last] {
                    var scene = SceneLayout().arranged(arrangement, has: has, shape), what = "\(shape) \(arrangement) \(has.count) \(side?.rawValue ?? "")"
                    (scene.screenSide, scene.fill) = (side, true)
                    XCTAssertTrue(scene.canGap, what)
                    XCTAssertEqual(scene.gaps, true, "\(what): on in a new layout")
                    let boxes = scene.places(in: frame, size: size)
                    let whole = boxes.map(\.box).reduce(CGRect.null) { $0.union($1) }
                    for (a, b) in [(whole.minX, gap), (whole.minY, gap), (whole.maxX, frame.width - gap), (whole.maxY, frame.height - gap)] { XCTAssertEqual(a, b, accuracy: 0.01, what) }
                    for p in boxes {
                        XCTAssertEqual(p.radius, gap, accuracy: 0.01, what)
                        // The nearest other one is exactly one space away.
                        let near = boxes.filter { $0.source != p.source }.map { q in max(q.box.minX - p.box.maxX, p.box.minX - q.box.maxX, q.box.minY - p.box.maxY, p.box.minY - q.box.maxY) }.min()
                        XCTAssertEqual(try XCTUnwrap(near), gap, accuracy: 0.01, what)
                    }
                    for off in [false, nil] {
                        scene.gaps = off
                        what += " off"
                        let flat = scene.places(in: frame, size: size)
                        XCTAssertEqual(flat.map(\.box).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: 0.01, dy: 0.01), all.insetBy(dx: 0.01, dy: 0.01), what)
                        XCTAssertTrue(flat.allSatisfy { $0.radius == 0 }, what)
                    }
                    XCTAssertEqual(scene.arranged(arrangement, has: has, shape).gaps, true, "\(what): picked again")
                    scene.gaps = false
                    XCTAssertEqual(scene.arranged(.stack, has: has, shape).gaps, false, "\(what): stays off")
                }
            }
            // One alone, and one that fills the frame, have none.
            for scene in [SceneLayout().arranged(.solo, has: [.me, .screen(0)], main: .screen(0), shape), SceneLayout().arranged(.speaker, has: people, shape)] {
                XCTAssertFalse(scene.canGap)
                var off = scene
                off.gaps = nil
                XCTAssertEqual(scene.places(in: frame, size: size), off.places(in: frame, size: size))
            }
        }
        // On disk: there when it's known, and older files are written back without it.
        let on = SceneLayout().arranged(.side, has: [.me, .screen(0)], .wide)
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(on), as: UTF8.self).contains("\"gaps\":true"))
        XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(on)), on)
        var old = on
        old.gaps = nil
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(old), as: UTF8.self).contains("gaps"))
        XCTAssertNil(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(old)).gaps)
        XCTAssertNil(on.inMode(.overlay, .wide).gaps)
    }

    /// Screen Beside: the screen big at one side, everybody else in a column next to it. In a vertical frame, in a row under it.
    func testScreenBeside() throws {
        let has = three + [.guest("a")]
        func boxes(_ side: ScreenSide?, _ shape: FrameShape, _ frame: CGSize) throws -> (screen: CGRect, people: [CGRect]) {
            var scene = SceneLayout().arranged(.beside, has: has, shape)
            scene.screenSide = side
            let places = scene.places(in: frame) { self.sizes[$0] }
            return (try XCTUnwrap(places.first { $0.source.isScreen }).box, [.me, .guest("a"), .camera2].compactMap { s in places.first { $0.source == s }?.box })
        }
        let wide = CGSize(width: 1920, height: 1080), tall = CGSize(width: 1080, height: 1920)
        let left = try boxes(nil, .wide, wide)
        XCTAssertEqual(left.people.count, 3)
        for p in left.people {
            XCTAssertGreaterThan(p.minX, left.screen.maxX)
            XCTAssertEqual(p.minX, left.people[0].minX, accuracy: 0.001, "One column")
            XCTAssertGreaterThan(left.screen.width, p.width * 2)
        }
        XCTAssertEqual(left.people.map(\.minY), left.people.map(\.minY).sorted(), "You on top")
        let right = try boxes(.last, .wide, wide)
        for p in right.people { XCTAssertLessThan(p.maxX, right.screen.minX) }
        XCTAssertEqual(right.screen.size.width, left.screen.size.width, accuracy: 0.001)
        let top = try boxes(nil, .tall, tall), bottom = try boxes(.last, .tall, tall)
        for p in top.people { XCTAssertGreaterThan(p.minY, top.screen.maxY) }
        for p in bottom.people { XCTAssertLessThan(p.maxY, bottom.screen.minY) }
        // One person: no tall sliver.
        let one = SceneLayout().arranged(.beside, has: [.me, .screen(0)], .wide).places(in: wide) { self.sizes[$0] }
        XCTAssertLessThan(try XCTUnwrap(one.first { $0.source == .me }).box.height, 1080 * 0.7)
    }

    func testScreenSideIsSavedAndKept() throws {
        var scene = SceneLayout().arranged(.beside, has: three, .wide)
        let plain = String(decoding: try JSONEncoder().encode(scene), as: UTF8.self)
        XCTAssertTrue(plain.contains("\"beside\"") && !plain.contains("screenSide"), plain)
        XCTAssertEqual(scene.mode, .background, "What a version without cards shows")
        scene.screenSide = .last
        XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(scene)), scene)
        XCTAssertEqual(scene.arranged(.stage, has: three, .wide).screenSide, .last, "Kept from one layout to the next")
        XCTAssertNil(scene.inMode(.overlay, .wide).screenSide)
        XCTAssertEqual(LayoutChoices.sides(scene, tall: false).map(\.title), ["Screen on the Left", "Screen on the Right"])
        XCTAssertEqual(LayoutChoices.sides(scene, tall: false).map(\.on), [false, true])
        XCTAssertEqual(LayoutChoices.sides(scene, tall: true).map(\.title), ["Screen on Top", "Screen at the Bottom"])
        XCTAssertTrue(LayoutChoices.sides(SceneLayout().arranged(.speaker, has: three, .wide), tall: false).isEmpty)
        XCTAssertTrue(LayoutChoices.sides(SceneLayout().arranged(.side, has: three, main: .camera2, .wide), tall: false).isEmpty, "No screen in it")
    }

    // MARK: The row

    private func row(_ has: [CardSource], _ shape: FrameShape = .wide, _ now: SceneLayout = SceneLayout()) -> [String] { LayoutChoices.row(now, has: has, shape).map(\.title) }

    func testTheRow() {
        let two: [CardSource] = [.me, .screen(0)]
        XCTAssertEqual(row([.me]), [])
        for shape in [FrameShape.native, .wide] {
            XCTAssertEqual(row(two, shape), ["Just me", "Screen over me", "Me over screen", "Screen beside me", "Side by side", "Side by side, screen wider", "Round me in the corner", "Me on the edge", "Only screen"])
        }
        XCTAssertEqual(row(two, .tall), ["Just me", "Screen above me", "Me above screen", "Round me in the corner", "Only screen"])
        XCTAssertEqual(row([.me, .guest("a")]), ["Just me", "Side by side", "Stacked", "Speaker, guest big"])
        XCTAssertEqual(row([.me, .guest("a"), .screen(0)]).count, 9)
        for (has, shape) in [(two, .wide), (two, .tall), (three + [.guest("a")], .wide)] as [([CardSource], FrameShape)] {
            for choice in LayoutChoices.row(SceneLayout(), has: has, shape) {
                XCTAssertEqual(LayoutChoices.row(choice.scene, has: has, shape).filter(\.on).map(\.title), [choice.title], "\(shape)")
                XCTAssertFalse(choice.scene.arrangement != nil && choice.scene.stack != nil, "Never both")
            }
        }
        XCTAssertEqual(LayoutChoices.row(SceneLayout(), has: two, .wide).map(\.menuTitle).suffix(3), ["Round Me in the Corner", "Me on the Edge", "Only Screen"])
        // From before the two could be on top of each other: floating in a vertical frame isn't one of the pictures.
        XCTAssertEqual(LayoutChoices.row(SceneLayout(mode: .overlay), has: two, .tall).filter(\.on).map(\.title), [])
    }

    /// The three new ones, and Screen beside me: the screen whole, you where the name says.
    func testMeAndAScreen() throws {
        for (shape, frame) in frames {
            func at(_ a: Arrangement, _ side: ScreenSide? = nil) throws -> (me: SceneLayout.Place, screen: SceneLayout.Place) {
                var scene = SceneLayout().arranged(a, has: [.me, .screen(0)], shape)
                scene.screenSide = side
                let all = scene.places(in: frame) { self.sizes[$0] }
                if a == .round || a == .edge { XCTAssertEqual(all.last?.source, .me, "Over the screen") }
                return (try XCTUnwrap(all.first { $0.source == .me }), try XCTUnwrap(all.first { $0.source.isScreen }))
            }
            let tall = shape == .tall
            for a in [Arrangement.beside, .side, .wider, .round, .edge] {
                let one = try at(a)
                XCTAssertEqual(one.screen.box, one.screen.picture, "\(shape) \(a): whole")
                if [.beside, .side, .wider].contains(a) { XCTAssertFalse(one.me.box.insetBy(dx: 0.01, dy: 0.01).intersects(one.screen.box), "\(shape) \(a)") }
                let swapped = try at(a, try XCTUnwrap(SceneLayout().arranged(a, has: [.me, .screen(0)], shape).swapped(tall: tall)?.screenSide))
                if tall, a != .round { XCTAssertEqual(one.me.box.midY < frame.height / 2, swapped.me.box.midY > frame.height / 2, "\(a)") } else {
                    XCTAssertEqual(one.me.box.midX < frame.width / 2, swapped.me.box.midX > frame.width / 2, "\(shape) \(a)")
                }
            }
            let round = try at(.round)
            XCTAssertEqual(round.me.box.width, round.me.box.height, accuracy: 0.001)
            XCTAssertEqual(round.me.radius, round.me.box.width / 2, accuracy: 0.001, "A circle")
            XCTAssertGreaterThan(round.me.box.midX, frame.width / 2, "On the right")
            let edge = try at(.edge)
            XCTAssertGreaterThan(edge.me.box.height, edge.me.box.width, "Upright")
            XCTAssertTrue(edge.me.box.intersects(edge.screen.box))
            XCTAssertFalse(edge.screen.box.contains(edge.me.box))
            guard !tall else { continue }
            let beside = try at(.beside), wider = try at(.wider), side = try at(.side)
            XCTAssertEqual(beside.me.box.width / beside.me.box.height, 16 / 9, accuracy: 0.01)
            XCTAssertEqual(beside.me.box.midY, frame.height / 2, accuracy: 0.5)
            XCTAssertGreaterThan(beside.screen.box.width, beside.me.box.width * 1.8)
            XCTAssertGreaterThan(beside.me.box.minX, beside.screen.box.maxX)
            let gap = min(frame.width, frame.height) * 0.025
            XCTAssertEqual(wider.me.box.width, (frame.width - gap * 3) / 3, accuracy: 0.5)
            XCTAssertEqual(wider.me.box.height, frame.height - gap * 2, accuracy: 0.5)
            XCTAssertGreaterThan(wider.me.box.minX, wider.screen.box.maxX)
            XCTAssertEqual(side.me.box.width, (frame.width - gap * 3) / 2, accuracy: 0.5)
        }
    }

    /// A take from a newer version opens, and shows what `mode` says.
    func testAnUnknownLayoutFallsBackToItsMode() throws {
        func read(_ extra: String) throws -> SceneLayout {
            let text = #"{"changes":[{"at":0,"scene":{"box":{"width":0.25,"x":0.85,"y":0.82},"mode":"background","screenSide":"last",EXTRA}}],"frame":"wide","schema":"recorder.scene/2"}"#
            return try JSONDecoder().decode(SceneFile.self, from: Data(text.replacingOccurrences(of: "EXTRA", with: extra).utf8)).changes[0].scene
        }
        let mode = SceneLayout(mode: .background, box: .init(x: 0.85, y: 0.82, width: 0.25))
        XCTAssertEqual(try read(#""arrangement":"spiral","cards":[]"#), mode)
        XCTAssertEqual(try read(#""arrangement":"beside","cards":[{"source":"hologram"}]"#), mode)
        for a in [Arrangement.wider, .round, .edge] {
            var scene = SceneLayout().arranged(a, has: [.me, .screen(0)], .wide)
            scene.screenSide = .last
            XCTAssertEqual(scene.mode, .background, "What an older version shows")
            XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(scene)), scene)
        }
        // Kept on disk with the take, and the older ones keep the older number.
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(SceneFile(frame: .tall, changes: [.init(at: 0, scene: SceneLayout().inMode(.overlay, .tall))])), as: UTF8.self).contains("scene\\/1"))
    }

    /// A frame expansion goes around you, not around a layout.
    func testARoomIsNotAroundALayout() {
        XCTAssertTrue(SceneLayout().takesRoom(tall: true))
        XCTAssertTrue(SceneLayout(mode: .overlay).takesRoom(tall: false))
        XCTAssertFalse(SceneLayout(mode: .background).takesRoom(tall: false))
        XCTAssertFalse(SceneLayout().inMode(.overlay, .tall).takesRoom(tall: true))
        for a in [Arrangement.beside, .side, .wider, .round, .edge] { XCTAssertFalse(SceneLayout().arranged(a, has: [.me, .screen(0)], .wide).takesRoom(tall: false)) }
    }

    func testPartners() {
        XCTAssertEqual(SceneLayout().arranged(.side, has: three, .wide).shownCards, [.me, .screen(0)])
        XCTAssertEqual(SceneLayout().arranged(.side, has: three, main: .camera2, .wide).shownCards, [.me, .camera2])
        XCTAssertEqual(SceneLayout().arranged(.side, has: three + [.guest("a")], .wide).shownCards, [.me, .guest("a")])
        XCTAssertTrue(SceneLayout().arranged(.side, has: [.me], .wide).isJustMe, "Nobody to be beside")
        XCTAssertTrue(SceneLayout().arranged(.side, has: [.me, .camera2], .wide).hiding(.camera2, has: [.me, .camera2], .wide).isJustMe)
        XCTAssertEqual(SceneLayout().showing(.camera2, has: three, .tall).arrangement, .stack, "Vertical is stacked")
        let solo = SceneLayout().arranged(.solo, has: three, main: .camera2, .wide)
        XCTAssertTrue(solo.hiding(.camera2, has: three, .wide).isJustMe)
        XCTAssertEqual(SceneLayout().hiding(.me, has: three, .wide), SceneLayout(), "The last card stays")
        XCTAssertEqual(SceneLayout(mode: .overlay).hiding(.me, has: three, .wide).shownCards, [.screen(0)])
    }

    /// A camera that isn't there leaves no hole.
    func testMissingCardLeavesNoHole() {
        let frame = CGSize(width: 1920, height: 1080), side = SceneLayout().arranged(.side, has: three, main: .camera2, .wide)
        let alone = side.places(in: frame) { $0 == .me ? self.sizes[.me] : nil }
        XCTAssertEqual(alone.map(\.box), [CGRect(origin: .zero, size: frame)])
        let solo = SceneLayout().arranged(.solo, has: three, main: .camera2, .wide)
        XCTAssertEqual(solo.places(in: frame) { $0 == .me ? self.sizes[.me] : nil }.map(\.source), [.me])
        XCTAssertTrue(solo.places(in: frame) { _ in nil }.isEmpty)
    }

    func testFaceIsKept() {
        let frame = CGSize(width: 1920, height: 1080)
        let side = SceneLayout().arranged(.side, has: three, main: .camera2, .wide)
        func shown(_ scene: SceneLayout, mirrored: Set<CardSource> = []) -> CGRect {
            let p = scene.places(in: frame, mirrored: mirrored) { self.sizes[$0] }.first { $0.source == .me }!
            return CGRect(x: (p.box.minX - p.picture.minX) / p.picture.width, y: 0, width: p.box.width / p.picture.width, height: 1)
        }
        XCTAssertEqual(shown(side).midX, 0.5, accuracy: 0.001, "From the middle")
        let middle = CGRect(x: 0.4, y: 0.2, width: 0.2, height: 0.4), left = CGRect(x: 0.05, y: 0.2, width: 0.2, height: 0.4)
        XCTAssertEqual(shown(side.knowing(middle, in: .me)).midX, 0.5, accuracy: 0.001, "Already in it")
        XCTAssertTrue(shown(side.knowing(left, in: .me)).insetBy(dx: -0.001, dy: 0).contains(left))
        XCTAssertEqual(shown(side.knowing(left, in: .me)).minX, 0.05, accuracy: 0.001, "No further than it needs")
        let other = CGRect(x: 1 - left.maxX, y: left.minY, width: left.width, height: left.height)
        XCTAssertTrue(shown(side.knowing(left, in: .me), mirrored: [.me]).insetBy(dx: -0.001, dy: 0).contains(other), "The other way around in a flipped picture")
    }

    // MARK: Editing

    func testStretches() {
        let side = SceneLayout().arranged(.side, has: three, .wide)
        var f = SceneFile(changes: [.init(at: 0, scene: SceneLayout()), .init(at: 2, scene: side), .init(at: 3, scene: side.knowing(CGRect(x: 0, y: 0, width: 0.1, height: 0.1), in: .me)), .init(at: 5, scene: SceneLayout(mode: .overlay))])
        XCTAssertEqual(f.shown(in: 8).map(\.range), [.init(start: 2, end: 5), .init(start: 5, end: 8)], "Knowing a face doesn't divide it")
        XCTAssertEqual(f.ranges(with: .screen(0), in: .init(start: 1, end: 7)), [.init(start: 2, end: 7)])
        f.change(f.shown(in: 8)[0]) { $0.arranged(.stack, has: self.three, .wide) }
        XCTAssertEqual(f.shown(in: 8).map { $0.scene.label() }, ["Stacked", "Screen over me"])
        f.move(f.shown(in: 8)[0], start: false, to: 4, in: 8)
        XCTAssertTrue(f.scene(at: 4.5).isJustMe)
        XCTAssertFalse(f.isPlain)
    }

    func testChoices() {
        func titles(_ has: [CardSource], _ about: CardSource? = nil, _ now: SceneLayout = SceneLayout()) -> [[String]] { LayoutChoices.all(now, has: has, about: about, .wide).map { $0.map(\.title) } }
        XCTAssertEqual(titles([.me]), [])
        XCTAssertEqual(titles([.me, .camera2]), [["Just Me"], ["Side by Side", "Stacked", "Speaker, Me Big", "Speaker, Camera 2 Big", "Only Camera 2"], ["Show Camera 2"]])
        XCTAssertEqual(titles(three, .screen(0), SceneLayout(mode: .overlay)), [["Just Me", "Screen Over Me", "Me Over Screen"], ["Full Screen", "Side by Side", "Stacked", "Speaker", "Screen Beside", "Screen Stage"], ["Show Camera 2", "Hide Screen"]])
        let on = LayoutChoices.all(SceneLayout().arranged(.stage, has: three, .wide), has: three, .wide).flatMap { $0 }.filter(\.on).map(\.title)
        XCTAssertEqual(on, ["Screen Stage"])
    }

    // MARK: Drawn

    /// Every layout and frame, exported and looked at: the same as `--selftest layouts`.
    func testEveryLayoutExports() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wrong = try await LayoutCheck.check(dir)
        XCTAssertEqual(wrong, [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 102)
    }

    // MARK: In the editor and the live picture

    private func movie(_ url: URL, _ color: CIColor) async throws {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        let buffer = try XCTUnwrap(out)
        CIContext().render(CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 640, height: 360)), to: buffer)
        let w = ScreenWriter(url: url)
        for i in 0..<240 {
            w.append(buffer, at: CMTime(seconds: Double(i) / 30, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(3))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: 8) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }

    /// 8 seconds with a screen from 1 to 3, open in the editor.
    @MainActor private func open(shown: Bool = true, saved: Bool = true) async throws -> (EditorModel, URL) {
        try await open { url in
            try await self.movie(SceneFile.screenURL(for: url), .blue)
            if saved { try SceneFile(changes: shown ? [.init(at: 0, scene: SceneLayout()), .init(at: 1, scene: SceneLayout(mode: .overlay)), .init(at: 3, scene: SceneLayout())] : [.init(at: 0, scene: SceneLayout())]).save(for: url) }
            return await TakeLibrary.item(url)
        }
    }

    /// The same with a camera 2, and a screen or not.
    @MainActor private func openTwo(screen: Bool = false, podcast: Bool = true) async throws -> (EditorModel, URL) {
        try await open { url in
            try await self.movie(url.deletingLastPathComponent().appendingPathComponent("REC_2.mov"), .green)
            if screen {
                try await self.movie(SceneFile.screenURL(for: url), .blue)
                try SceneFile(changes: [.init(at: 0, scene: SceneLayout()), .init(at: 1, scene: SceneLayout(mode: .overlay)), .init(at: 3, scene: SceneLayout())]).save(for: url)
            }
            var file = try Edit.load(for: url), t = Timeline()
            t.angles = ["REC_1.mov": [.init(file: "REC_2.mov", offset: 0)]]
            file.timeline = t
            try file.save(for: url)
            var item = await TakeLibrary.item(url)
            item.podcast = podcast
            return item
        }
    }

    @MainActor private func open(_ fill: (URL) async throws -> TakeItem) async throws -> (EditorModel, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Package.create(dir.appendingPathComponent("Test.ftc"))
        try await movie(url, .red)
        let edit = EditorModel(try await fill(url))
        XCTAssertTrue(edit.player.isMuted, "tests make no sound")
        for _ in 0..<100 where edit.media == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(edit.media)
        return (edit, dir)
    }

    @MainActor private func pick(_ edit: EditorModel, _ title: String, at t: Double) throws {
        edit.lay(try XCTUnwrap((edit.layoutChoices(at: t) + edit.moreLayouts(at: t)).first { $0.title == title }, title).scene, at: t)
    }

    @MainActor func testLayoutRow() async throws {
        let (edit, dir) = try await openTwo()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertFalse(edit.hasScreen)
        XCTAssertTrue(edit.hasLayouts, "Two cameras are enough for the row")
        XCTAssertEqual(edit.layoutParts, [])

        try pick(edit, "Side by side", at: 1)
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 6)], "For 5 seconds")
        try pick(edit, "Stacked", at: 3)
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 6)], "All of the stretch changes")
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.arrangement, .stack)
        edit.undo()
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.arrangement, .side, "One step each")
        let part = try XCTUnwrap(edit.layoutParts.first)
        edit.dragLayout(part, start: false, to: 4)
        edit.endDrag("Move Layout")
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 4)])
        edit.undo()
        edit.undo()
        XCTAssertEqual(edit.layoutParts, [])
        edit.redo()
        XCTAssertEqual(edit.layoutParts.count, 1)

        edit.removeSecondCamera()
        XCTAssertFalse(edit.hasLayouts)
        XCTAssertTrue(edit.timeline.scenes?["REC_1.mov"]?.allSatisfy { $0.scene.isJustMe } ?? true, "Its card goes with it")
        edit.undo()
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.arrangement, .side)
        try pick(edit, "Just me", at: 2)
        XCTAssertEqual(edit.layoutParts, [])
    }

    /// Nothing next to it is written over, and Fill only changes a screen.
    @MainActor func testLayoutRowWithScreen() async throws {
        let (edit, dir) = try await openTwo(screen: true)
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 3)])
        try pick(edit, "Screen stage", at: 0)
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 0, end: 1), .init(start: 1, end: 3)], "Until the next one")
        XCTAssertEqual(edit.fills(at: 0.5), false)
        edit.toggleFill(at: 0.5)
        XCTAssertEqual(edit.fills(at: 0.5), true)
        XCTAssertNil(edit.fills(at: 2), "Floating")
        try pick(edit, "Hide Camera 2", at: 0.5)
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.shownCards, [.me, .screen(0)])
        for (name, view, size) in [("layout-picker", AnyView(LayoutPicker(edit: edit, time: 0.5)), CGSize(width: 500, height: 440)), ("layout-row", AnyView(EditTimeline(edit: edit)), CGSize(width: 1000, height: 300))] {
            let host = NSHostingView(rootView: view.foregroundStyle(.white).background(Color(white: 0.15)).environment(\.colorScheme, .dark))
            if name == "layout-picker" { XCTAssertLessThan(host.fittingSize.height, size.height) }
            guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { continue }
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            try await Task.sleep(for: .seconds(0.6))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        }
    }

    @MainActor func testLiveSecondCamera() {
        let scene = SceneModel()
        scene.podcast = true
        var at: Double? = 0, steps = 0
        scene.time = { at }
        scene.willChange = { _ in steps += 1 }
        XCTAssertEqual(scene.sources, [.me])
        scene.secondChanged(CGSize(width: 1280, height: 720))
        scene.begin()
        at = 2
        scene.use(scene.scene.arranged(.side, has: scene.sources, .wide))
        XCTAssertTrue(scene.showsSecond)
        XCTAssertFalse(scene.isMode(.camera))
        at = 3
        scene.knows(CGRect(x: 0, y: 0.2, width: 0.2, height: 0.3), in: .me)
        XCTAssertEqual(steps, 1, "Finding a face isn't a step")
        XCTAssertEqual(scene.file.shown(in: 9).map(\.range), [.init(start: 2, end: 9)])
        scene.secondChanged(nil)
        XCTAssertFalse(scene.showsSecond, "Unplugged")
        scene.secondChanged(CGSize(width: 1280, height: 720))
        XCTAssertTrue(scene.showsSecond, "And back")
        at = 5
        scene.set(.camera)
        XCTAssertTrue(scene.isMode(.camera))
        XCTAssertEqual(scene.file.shown(in: 9).map(\.range), [.init(start: 2, end: 5)])
        scene.use(scene.scene.arranged(.stack, has: scene.sources, .wide))
        scene.secondRemoved()
        XCTAssertTrue(scene.scene.isJustMe)
    }

    /// The Studio's live controls: the same row on the numbers, the screen's side and Fill. Each is one step, and undone whole.
    @MainActor func testLiveScreenControls() {
        let scene = SceneModel(), was = UserDefaults.standard.object(forKey: "screenFill")
        defer { UserDefaults.standard.set(was, forKey: "screenFill"); scene.screen.onChange?(nil, nil) }
        scene.podcast = true
        scene.fill = false
        var at: Double? = 0, steps: [SceneModel.Saved] = []
        scene.time = { at }
        scene.begin()
        XCTAssertFalse(scene.quick(7), "No screen to put beside anybody")
        scene.linkedChanged(["a"])
        XCTAssertEqual(scene.arrangement, .side)
        at = 2
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        XCTAssertEqual(scene.arrangement, .beside, "Two people and a screen: the screen is big")
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .guest("a"), .screen(0)])
        scene.willChange = { _ in steps.append(scene.saved) }
        at = 4
        XCTAssertTrue(scene.canSwap)
        scene.swapSides()
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(scene.file.scene(at: 5).screenSide, .last)
        XCTAssertNil(scene.file.scene(at: 3).screenSide)
        at = 6
        scene.fill = true
        XCTAssertEqual(scene.file.scene(at: 7).fill, true)
        XCTAssertEqual(steps.count, 2)
        scene.restore(steps[1])
        XCTAssertFalse(scene.fill, "Undo takes Fill back, live too")
        XCTAssertEqual(scene.screenSide, .last)
        XCTAssertEqual(steps.count, 2, "Undoing isn't a step")
        at = 8
        XCTAssertEqual(scene.choices.map(\.title), ["Just me", "Screen over me", "Me over screen", "Screen beside", "Side by side", "Stacked", "Speaker, guest big", "Screen stage", "Only screen"])
        XCTAssertTrue(scene.quick(8))
        XCTAssertEqual(scene.file.scene(at: 9).arrangement, .stage)
        XCTAssertTrue(scene.quick(1))
        XCTAssertTrue(scene.scene.isJustMe)
        XCTAssertFalse(scene.canSwap)
        scene.swapSides()
        XCTAssertEqual(steps.count, 4, "Only you: the screen has no side")
    }

    /// A guest who comes while a screen shows joins it. The screen stays.
    @MainActor func testAGuestJoinsAScreen() {
        let scene = SceneModel()
        defer { scene.screen.onChange?(nil, nil) }
        scene.podcast = true
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        scene.set(.overlay)
        scene.linkedChanged(["a"])
        XCTAssertEqual(scene.arrangement, .beside)
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .guest("a"), .screen(0)])
    }

    @MainActor func testDepartureRestoresCameraOrKeepsShare() {
        let scene = SceneModel()
        scene.podcast = true
        scene.linkedChanged(["a"])
        scene.linkedChanged([])
        XCTAssertEqual(scene.scene.shownCards, [.me])
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        defer { scene.screen.onChange?(nil, nil) }
        scene.set(.overlay)
        scene.linkedChanged(["a"])
        scene.linkedChanged([])
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .screen(0)])
    }

    @MainActor func testLivePicture() {
        let model = AppModel.shared, scene = model.scene
        let view = PreviewNSView(model: model)
        view.frame = NSRect(x: 0, y: 0, width: 800, height: 450)
        model.room = .podcast
        defer { scene.secondRemoved(); scene.set(.camera); model.room = .record }
        view.layout()
        XCTAssertNil(view.menu(at: CGPoint(x: 400, y: 225)), "Only you")
        scene.secondChanged(CGSize(width: 1280, height: 720))
        scene.use(scene.scene.arranged(.side, has: scene.sources, .native))
        view.layout()
        let me = view.menu(at: CGPoint(x: 100, y: 225))?.items.map(\.title) ?? [], two = view.menu(at: CGPoint(x: 700, y: 225))?.items.map(\.title) ?? []
        XCTAssertTrue(me.contains("Just Me") && me.contains("Hide Me") && !me.contains("Remove Camera 2"), "\(me)")
        XCTAssertTrue(two.contains("Full Screen") && two.contains("Hide Camera 2") && two.contains("Remove Camera 2"), "\(two)")

        // The Record room is as it was: only you, and no menu. Back in the Podcast room, both are there again.
        model.room = .record
        view.layout()
        XCTAssertNil(scene.arrangement)
        XCTAssertEqual(scene.sources, [.me])
        XCTAssertFalse(scene.showsSecond)
        XCTAssertNil(view.menu(at: CGPoint(x: 400, y: 225)))
        model.room = .cutting
        XCTAssertFalse(model.inPodcast, "Another room keeps the last one with the camera")
        model.room = .podcast
        XCTAssertEqual(scene.arrangement, .side)
        XCTAssertTrue(scene.showsSecond)
    }

    /// Markers and the room are saved in the take. A take from the Record room is saved as before.
    func testMarkers() throws {
        let info = TakeSession.Info(startedAt: Date(timeIntervalSince1970: 0), movieFile: "a.mov", wavFile: "a.wav", width: 1920, height: 1080, fps: 30, codec: "hevc", droppedFrames: 0, camera: "C", mic: "M", sampleRate: 48000)
        let s = TakeSession(info: info, script: nil)
        let plain = try XCTUnwrap(String(data: s.take(at: 9).jsonData(), encoding: .utf8))
        XCTAssertFalse(plain.contains("markers") || plain.contains("studio"))
        s.podcast = true
        XCTAssertTrue(s.marker(at: 5))
        let before = s.saved
        XCTAssertTrue(s.marker(at: 2))
        XCTAssertFalse(s.marker(at: 2.1), "Pressed twice")
        let back = try JSONDecoder().decode(Take.self, from: s.take(at: 9).jsonData())
        XCTAssertTrue(back.podcast)
        XCTAssertEqual(back.markers, [2, 5])
        s.saved = before
        XCTAssertEqual(s.markers, [5], "Undone")
    }

    /// A take from the Record room with a second camera has no Layout row, as before.
    @MainActor func testRecordTakeIsAsBefore() async throws {
        let (edit, dir) = try await openTwo(screen: true, podcast: false)
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(edit.hasScreen)
        XCTAssertFalse(edit.layoutChoices(at: 2).contains { $0.title.contains("Camera 2") })
        XCTAssertEqual(edit.moreLayouts(at: 2), [])
        XCTAssertEqual(edit.layoutChoices(at: 2).count, 9, "The same as with one camera")
    }

    /// Every layout after recording, on the Screen row. Nothing next to it is written over, and each is one step.
    @MainActor func testChangedLater() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        func pick(_ title: String, _ t: Double) throws { edit.lay(try XCTUnwrap(edit.layoutChoices(at: t).first { $0.title == title }, title).scene, at: t) }
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 3)])
        XCTAssertFalse(edit.canSwap(at: 2), "Floating")
        for title in ["Screen beside me", "Side by side", "Side by side, screen wider", "Round me in the corner", "Me on the edge", "Only screen", "Me over screen"] {
            try pick(title, 2)
            XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 1, end: 3)], "All of the stretch changes")
            XCTAssertEqual(edit.layoutParts.first?.shown.scene.label(), title)
        }
        edit.undo()
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.shownCards, [.screen(0)])
        XCTAssertFalse(edit.canSwap(at: 2), "Only one there")
        edit.undo()
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.arrangement, .edge, "One step each")
        XCTAssertTrue(edit.canSwap(at: 2))
        edit.swapSides(at: 2)
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.screenSide, .last)
        edit.swapSides(at: 2)
        XCTAssertEqual(edit.layoutParts.first?.shown.scene.screenSide, .first)
        XCTAssertEqual(edit.fills(at: 2), false)
        edit.toggleFill(at: 2)
        XCTAssertEqual(edit.fills(at: 2), true)
        try pick("Screen beside me", 0)
        XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 0, end: 1), .init(start: 1, end: 3)], "Until the next one")
        try pick("Side by side", 5)
        XCTAssertEqual(edit.layoutParts.last?.range.start, 5)
        try pick("Just me", 0.5)
        XCTAssertEqual(edit.layoutParts.first?.range, .init(start: 1, end: 3))
        XCTAssertEqual(try XCTUnwrap(edit.media).layouts(edit.timeline).scene(at: 5.5).arrangement, .side)
    }

    /// A screen was shared the whole time and never shown, with and without a layout file, as old takes have it: every layout is there after.
    @MainActor func testRecordedAsJustMe() async throws {
        for saved in [true, false] {
            let (edit, dir) = try await open(shown: false, saved: saved)
            defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
            XCTAssertTrue(edit.hasScreen)
            XCTAssertEqual(edit.layoutParts, [])
            XCTAssertEqual(edit.layoutChoices(at: 2).count, 9)
            for choice in edit.layoutChoices(at: 2).dropFirst() {
                edit.lay(choice.scene, at: 2)
                XCTAssertEqual(edit.layoutParts.map(\.range), [.init(start: 2, end: 7)], choice.title)
                XCTAssertEqual(edit.layoutParts.first?.shown.scene.label(), choice.title)
                edit.undo()
                XCTAssertEqual(edit.layoutParts, [])
            }
            // The one that looks for the face first does the same.
            edit.lay(try XCTUnwrap(edit.layoutChoices(at: 2).last), at: 2)
            for _ in 0..<100 where edit.layoutParts.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(edit.layoutParts.first?.shown.scene.shownCards, [.screen(0)])
        }
    }

    // MARK: While recording

    @MainActor func testLive() throws {
        let scene = SceneModel(), d = UserDefaults.standard, was = ["screenFill", "frame"].map { ($0, d.object(forKey: $0)) }
        defer { scene.screen.onChange?(nil, nil); for (key, value) in was { d.set(value, forKey: key) } }
        scene.frame = .native
        scene.fill = false
        var at: Double? = 0, steps: [SceneModel.Saved] = []
        scene.time = { at }
        scene.willChange = { _ in steps.append(scene.saved) }
        scene.begin()
        XCTAssertEqual(scene.choices.count, 0)
        XCTAssertFalse(scene.quick(4), "No screen to put beside anybody")
        at = 1
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        XCTAssertEqual(scene.choices.count, 9)
        XCTAssertFalse(scene.quick(10))
        let first = steps.count
        for n in 4...8 {
            at = Double(n)
            XCTAssertTrue(scene.quick(n))
            XCTAssertEqual(scene.choices.map(\.on).firstIndex(of: true), n - 1)
            scene.quick(n)
        }
        XCTAssertEqual(steps.count, first + 5, "The same again isn't a step")
        XCTAssertEqual((4...8).map { scene.file.scene(at: Double($0) + 0.5).arrangement }, [.beside, .side, .wider, .round, .edge], "Every switch is in the take")
        at = 8.4
        scene.knows(CGRect(x: 0, y: 0.2, width: 0.2, height: 0.3), in: .me)
        XCTAssertEqual(steps.count, first + 5, "Finding a face isn't a step")
        XCTAssertNotNil(scene.file.scene(at: 8.1).cards?.first { $0.source == .me }?.face, "From the switch, so nothing jumps in the video")
        at = 10
        scene.swapSides()
        XCTAssertEqual(scene.file.scene(at: 11).screenSide, .last)
        XCTAssertNil(scene.file.scene(at: 9).screenSide)
        at = 12
        scene.fill = true
        XCTAssertEqual(scene.file.scene(at: 13).fill, true)
        let count = steps.count
        scene.restore(try XCTUnwrap(steps.last))
        XCTAssertFalse(scene.fill)
        XCTAssertEqual(scene.screenSide, .last)
        XCTAssertEqual(scene.arrangement, .edge)
        XCTAssertEqual(steps.count, count, "Undoing isn't a step")
        at = 14
        scene.set(.background)
        XCTAssertNil(scene.arrangement)
        XCTAssertTrue(scene.isMode(.background))
        XCTAssertFalse(scene.canSwap)
        scene.quick(6)
        XCTAssertEqual(scene.scene.screenSide, .last, "Your side is kept")
        // Vertical has fewer, and never one that isn't in its row.
        scene.frame = .tall
        XCTAssertNil(scene.arrangement)
        XCTAssertTrue(scene.stacked)
        XCTAssertEqual(scene.choices.count, 5)
        scene.quick(4)
        XCTAssertFalse(scene.stacked)
        XCTAssertNil(scene.scene.stack)
        scene.screen.onChange?(nil, nil)
        XCTAssertTrue(scene.scene.isJustMe, "Nobody to share with")
        XCTAssertEqual(scene.choices.count, 0)
    }

    /// Margins, switched while recording: from that moment in the take, one step to undo, and kept for the next layout.
    @MainActor func testMarginsWhileRecording() throws {
        let scene = SceneModel(), d = UserDefaults.standard, was = ["screenFill", "tileGaps", "frame"].map { ($0, d.object(forKey: $0)) }
        defer { scene.screen.onChange?(nil, nil); for (key, value) in was { d.set(value, forKey: key) } }
        scene.frame = .wide
        scene.gaps = true
        var at: Double? = 0, steps: [SceneModel.Saved] = []
        scene.time = { at }
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        scene.quick(5)
        scene.willChange = { _ in steps.append(scene.saved) }
        scene.begin()
        at = 2
        scene.gaps = false
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual([1, 3].map { scene.file.scene(at: $0).gaps }, [true, false])
        XCTAssertEqual([1, 3].map { scene.file.scene(at: $0).arrangement }, [.side, .side])
        at = 4
        scene.quick(6)
        XCTAssertEqual(scene.file.scene(at: 5).gaps, false, "stays off in the next layout")
        at = 6
        scene.gaps = true
        XCTAssertEqual(scene.file.scene(at: 7).gaps, true)
        XCTAssertEqual(try JSONDecoder().decode(SceneFile.self, from: JSONEncoder().encode(scene.file)).changes, scene.file.changes)
        let count = steps.count
        scene.restore(try XCTUnwrap(steps.last))
        XCTAssertFalse(scene.gaps)
        XCTAssertEqual(scene.file.scene(at: 7).gaps, false)
        XCTAssertEqual(steps.count, count, "Undoing isn't a step")
        // A vertical frame's two panels have no such choice, and go edge to edge.
        scene.gaps = true
        scene.frame = .tall
        for key in [2, 3] {
            scene.quick(key)
            XCTAssertTrue(scene.stacked); XCTAssertFalse(scene.scene.canGap); XCTAssertNil(scene.scene.gaps)
            let p = scene.scene.place(in: CGSize(width: 1080, height: 1920), camera: CGSize(width: 1920, height: 1080), screen: CGSize(width: 1600, height: 1000))
            let both = try [XCTUnwrap(p.cameraClip), XCTUnwrap(p.screenClip)]
            XCTAssertEqual(both[0].union(both[1]), CGRect(x: 0, y: 0, width: 1080, height: 1920))
            XCTAssertEqual(both[0].height + both[1].height, 1920, accuracy: 0.01)
        }
    }

    @MainActor func testLivePictureAndMenu() throws {
        let model = AppModel.shared, scene = model.scene, frame = scene.frame
        let view = PreviewNSView(model: model)
        view.frame = NSRect(x: 0, y: 0, width: 800, height: 450)
        let gaps = UserDefaults.standard.object(forKey: "tileGaps")
        defer { scene.screen.onChange?(nil, nil); scene.frame = frame; UserDefaults.standard.set(gaps, forKey: "tileGaps") }
        scene.frame = .wide
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        for (n, margins) in [true, false].flatMap({ on in (1...9).map { ($0, on) } }) {
            scene.gaps = margins
            scene.quick(n)
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
            let clips = try XCTUnwrap(view.layer?.sublayers?.first?.sublayers), me = clips[0], screen = clips[1]
            XCTAssertEqual(screen.isHidden, n == 1)
            guard scene.arrangement != nil else { XCTAssertEqual(me.cornerRadius > 0, n == 3, "Only where you float"); continue }
            let places = scene.scene.places(in: CGSize(width: 800, height: 450)) { $0 == .me ? CGSize(width: 1600, height: 900) : CGSize(width: 1600, height: 1000) }
            XCTAssertEqual(me.isHidden, n == 9)
            for (layer, place) in [(me, places.first { $0.source == .me }), (screen, places.first { $0.source.isScreen })] where !layer.isHidden {
                let r = try XCTUnwrap(place)
                XCTAssertEqual(layer.frame.minX, r.box.minX, accuracy: 0.01, "\(n)")
                XCTAssertEqual(layer.frame.minY, 450 - r.box.maxY, accuracy: 0.01, "\(n)")
                XCTAssertEqual(layer.frame.width, r.box.width, accuracy: 0.01, "\(n)")
                XCTAssertEqual(layer.cornerRadius, r.radius, accuracy: 0.01, "\(n)")
            }
            XCTAssertGreaterThan(me.zPosition, [7, 8].contains(n) ? screen.zPosition : -1)
            let titles = try XCTUnwrap(view.menu(at: CGPoint(x: 400, y: 200))).items.map(\.title)
            XCTAssertEqual(Array(titles.dropFirst(4).prefix(9)), scene.choices.map(\.menuTitle), "The row's names, after Change and Remove")
            XCTAssertEqual(titles.contains("Swap Sides"), n != 9)
            XCTAssertEqual(titles.contains("Margins"), [5, 6].contains(n))
            XCTAssertFalse(titles.contains("Reset Size"))
        }
        scene.quick(2)
        view.layoutSubtreeIfNeeded()
        view.layout()
        let floating = try XCTUnwrap(view.menu(at: CGPoint(x: 800 * 0.73, y: 450 * 0.3))).items.map(\.title)
        XCTAssertTrue(floating.contains("Reset Size"))
        XCTAssertFalse(floating.contains("Swap Sides"))
    }

    /// The number keys, as the window gets them. Without a screen, or past the end of the row, they do nothing.
    @MainActor func testKeys() throws {
        let model = AppModel.shared, scene = model.scene, frame = scene.frame, room = model.room
        defer { scene.screen.onChange?(nil, nil); scene.frame = frame; model.room = room }
        model.room = .record
        scene.frame = .wide
        func press(_ n: Int) throws -> Bool {
            model.act(try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\(n)", charactersIgnoringModifiers: "\(n)", isARepeat: false, keyCode: 0)))
        }
        for n in 4...9 { XCTAssertFalse(try press(n), "No screen") }
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        for n in 1...9 {
            XCTAssertTrue(try press(n))
            XCTAssertEqual(scene.choices.map(\.on).firstIndex(of: true), n - 1)
        }
        scene.frame = .tall
        XCTAssertFalse(try press(6))
        XCTAssertTrue(try press(5))
        XCTAssertEqual(scene.scene.shownCards, [.screen(0)])
    }

    /// The same keys in the Studio, for whoever is there, also with no screen. D is still Marker.
    @MainActor func testKeysInTheStudio() throws {
        let model = AppModel.shared, scene = model.scene, frame = scene.frame, room = model.room
        defer { scene.linkedChanged([]); scene.screen.onChange?(nil, nil); scene.set(.camera); scene.frame = frame; model.room = room }
        model.room = .podcast
        scene.frame = .wide
        func press(_ n: Int) throws -> Bool {
            model.act(try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\(n)", charactersIgnoringModifiers: "\(n)", isARepeat: false, keyCode: 0)))
        }
        scene.linkedChanged(["a"])
        XCTAssertEqual(scene.choices.map(\.title), ["Just me", "Side by side", "Stacked", "Speaker, guest big"])
        for n in 1...4 {
            XCTAssertTrue(try press(n))
            XCTAssertEqual(scene.choices.map(\.on).firstIndex(of: true), n - 1)
        }
        XCTAssertFalse(try press(5), "Past the end of the row")
        scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil)
        XCTAssertEqual(scene.choices.count, 9)
        for n in 1...9 {
            XCTAssertTrue(try press(n))
            XCTAssertEqual(scene.choices.map(\.on).firstIndex(of: true), n - 1)
        }
        scene.linkedChanged([])
        XCTAssertEqual(scene.choices.map(\.title), LayoutChoices.row(SceneLayout(), has: [.me, .screen(0)], .wide).map(\.title), "You and a screen: just as in Record")
        XCTAssertTrue(try press(7))
        model.room = .record
        XCTAssertEqual(scene.arrangement, .round, "The same layout in both rooms")
    }

    /// The row fits the smallest window, with the names and keys, and isn't there without a screen.
    @MainActor func testTheRowFits() {
        let two: [CardSource] = [.me, .screen(0)]
        func size(_ has: [CardSource], _ shape: FrameShape, _ width: CGFloat) -> CGSize {
            NSHostingController(rootView: LayoutRow(sources: has, current: SceneLayout(), shape: shape, frame: shape == .tall ? CGSize(width: 9, height: 16) : CGSize(width: 16, height: 9)) { _ in }).sizeThatFits(in: CGSize(width: width, height: 60))
        }
        XCTAssertEqual(size([.me], .wide, 700).height, 0)
        for width in [CGFloat(300), 560, 900] {
            XCTAssertLessThanOrEqual(size(two, .wide, width).width, width + 0.5)
            XCTAssertLessThanOrEqual(size(two, .wide, width).height, 40)
            XCTAssertLessThanOrEqual(size(two, .tall, width).width, width + 0.5)
        }
    }

    /// Pictures to look at: every layout with a drawn person, and the Record room with the row. Nobody real.
    @MainActor func testLayoutShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        func drawn(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CIImage {
            let c = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            draw(c)
            return CIImage(cgImage: try XCTUnwrap(c.makeImage()))
        }
        let cameraSize = CGSize(width: 1920, height: 1080), screenSize = CGSize(width: 1920, height: 1200)
        let camera = try drawn(cameraSize) { DrawnTakes.face($0, cameraSize, chin: CGPoint(x: 0.42, y: 0.68), tall: 0.36) }
        let screen = try drawn(screenSize) { c in
            c.setFillColor(CGColor(gray: 0.96, alpha: 1)); c.fill(CGRect(origin: .zero, size: screenSize))
            c.setFillColor(CGColor(gray: 0.82, alpha: 1)); c.fill(CGRect(x: 0, y: 1130, width: 1920, height: 70))
            for i in 0..<9 { c.setFillColor(CGColor(gray: i == 0 ? 0.2 : 0.62, alpha: 1)); c.fill(CGRect(x: 120, y: 1000 - i * 100, width: [1100, 1500, 1380, 1620, 900, 1540, 1200, 1660, 700][i], height: i == 0 ? 56 : 30)) }
            c.setStrokeColor(CGColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)); c.setLineWidth(16); c.stroke(CGRect(x: 8, y: 8, width: 1904, height: 1184))
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, context = CIContext()
        // Where it is drawn, if the finder doesn't take a drawing for a face.
        let found = Faces.find(try XCTUnwrap(context.createCGImage(camera, from: camera.extent)))
        print("layout shots: the finder says \(found.map { "\($0)" } ?? "no face")")
        let face = found ?? CGRect(x: 0.33, y: 0.18, width: 0.18, height: 0.5)
        for (shape, size) in [(FrameShape.wide, cameraSize), (.tall, CGSize(width: 1080, height: 1920))] {
            for (i, choice) in LayoutChoices.row(SceneLayout(), has: [.me, .screen(0)], shape).enumerated() {
                var scene = choice.scene
                scene = scene.knowing(face, in: .me)
                for (name, one) in [("", scene), ("-swapped", scene.swapped(tall: shape == .tall))] {
                    guard let one else { continue }
                    let picture = SceneCompositor.draw(one, size: size, camera: camera, screen: screen)
                    try context.writePNGRepresentation(of: picture, to: URL(fileURLWithPath: out).appendingPathComponent("\(shape.rawValue)-\(i + 1)-\(choice.title.lowercased().replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "-"))\(name).png"), format: .RGBA8, colorSpace: space)
                }
            }
        }
        _ = NSApplication.shared
        let model = AppModel.shared, scene = model.scene, frame = scene.frame
        defer { scene.screen.onChange?(nil, nil); scene.frame = frame; model.room = .record }
        model.room = .record
        for (shape, key) in [(FrameShape.wide, 4), (.tall, 2)] {
            scene.frame = shape
            scene.screen.onChange?(screenSize, nil)
            scene.quick(key)
            for size in [Fit.smallest, CGSize(width: 1440, height: 900)] {
                let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
                let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
                XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, "\(size)")
                XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, "\(size)")
                let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(0.9))
                // No camera in a test: the drawn pictures stand in for the live ones, in the places the live ones have.
                let clips = try XCTUnwrap(model.preview.layer?.sublayers?.first?.sublayers)
                clips[0].sublayers?.first?.contents = context.createCGImage(camera, from: camera.extent)
                clips[1].sublayers?.first?.contents = context.createCGImage(screen, from: screen.extent)
                try await Task.sleep(for: .seconds(0.2))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("room-\(shape.rawValue)-\(key)-\(Int(size.width)).png"))
                window.close()
            }
        }
    }

    /// Where the place is narrow, a face near its edge looks cut off, so it goes to the middle.
    func testNarrowPlacesHaveTheFaceInTheMiddle() throws {
        let frame = CGSize(width: 1920, height: 1080), face = CGRect(x: 0.3, y: 0.2, width: 0.16, height: 0.4)
        for a in [Arrangement.wider, .round, .edge] {
            for mirrored in [false, true] {
                let scene = SceneLayout().arranged(a, has: [.me, .screen(0)], .wide).knowing(face, in: .me)
                let me = try XCTUnwrap(scene.places(in: frame, mirrored: mirrored ? [.me] : []) { self.sizes[$0] }.first { $0.source == .me })
                XCTAssertEqual(me.picture.minX + me.picture.width * (mirrored ? 1 - face.midX : face.midX), me.box.midX, accuracy: 0.5, "\(a)")
            }
        }
    }
}
