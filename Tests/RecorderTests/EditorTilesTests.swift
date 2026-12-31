@testable import Recorder
import XCTest

/// Where the parts of the editor go. Only sums: nothing is drawn.
final class EditorTilesTests: XCTestCase {
    typealias Room = EditorTiles.Room
    private let all = Set(EditorPart.allCases), closed = Set(EditorPart.allCases).subtracting([.inspector])
    private let wide = EditorTiles.usual(tall: false), tall = EditorTiles.usual(tall: true)

    /// As high as they are by themselves in a take without notes or layers.
    private func natural(_ part: EditorPart, _ width: Double) -> Double { part == .timeline ? 196 : width > 740 ? 84 : 137 }
    private func room(_ w: Double, _ h: Double, fit: Double = 1, gap: Double = 12, inspector: Bool = false) -> Room { Room(size: CGSize(width: w, height: h), gap: gap, fit: fit, shown: inspector ? all : closed) }
    private func order(_ t: EditorTiles) -> [[EditorPart]] { t.rows.map(\.tiles) }

    /// The smallest window: what is left under the header.
    private let smallest = CGSize(width: 688, height: 485)

    // MARK: As it was

    func testOverlayDockReservesSpaceBesideTheSavedLayout() throws {
        let gap = 12.0, width = 1_200.0, height = 660.0
        XCTAssertNil(EditorTilesView.overlayDockWidth(in: width, gap: gap, open: false))
        XCTAssertNil(EditorTilesView.overlayDockWidth(in: smallest.width, gap: gap, open: true))
        let dock = try XCTUnwrap(EditorTilesView.overlayDockWidth(in: width, gap: gap, open: true))
        let tilesWidth = width - gap - dock
        for layout in [wide, tall] {
            let plan = layout.plan(in: room(tilesWidth, height, gap: gap), natural: natural)
            XCTAssertNil(plan.frames[.inspector])
            XCTAssertNil(plan.covered)
            XCTAssertEqual(Set(plan.frames.keys), closed)
            for frame in plan.frames.values { XCTAssertLessThanOrEqual(frame.maxX, width - dock) }
        }
    }

    func testTheUsualWideLayoutIsWhatItWas() {
        let p = wide.plan(in: room(1238, 802, inspector: true), natural: natural)
        XCTAssertEqual(p.frames[.words], CGRect(x: 0, y: 0, width: 380, height: 498))
        XCTAssertEqual(p.frames[.picture], CGRect(x: 392, y: 0, width: 514, height: 498))
        XCTAssertEqual(p.frames[.inspector], CGRect(x: 918, y: 0, width: 320, height: 498))
        XCTAssertEqual(p.frames[.timeline], CGRect(x: 0, y: 510, width: 1238, height: 196))
        XCTAssertEqual(p.frames[.tools], CGRect(x: 0, y: 718, width: 1238, height: 84))
        XCTAssertEqual(Set(p.handles.keys), [.across(.words, .picture), .across(.picture, .inspector), .timeline(above: true)])
        let without = wide.plan(in: room(1238, 802), natural: natural)
        XCTAssertEqual(without.frames[.picture]?.width, 846)
        XCTAssertNil(without.frames[.inspector])
    }

    func testTheUsualTallLayoutIsWhatItWas() {
        let p = tall.plan(in: room(1238, 802), natural: natural), w = (802.0 - 56) * 9 / 16
        XCTAssertEqual(p.frames[.picture]!.minX, 1238 - w, accuracy: 0.01)
        XCTAssertEqual(p.frames[.picture]!.size.height, 802)
        XCTAssertEqual(p.frames[.words]!, CGRect(x: 0, y: 0, width: 1238 - w - 12, height: 498))
        XCTAssertEqual(p.frames[.timeline]!.width, 1238 - w - 12, accuracy: 0.01)
        let left = 1238 - w - 12, open = tall.plan(in: room(1238, 802, inspector: true), natural: natural)
        XCTAssertEqual(open.frames[.inspector]!.width, min(340, left * 0.44), accuracy: 0.01)
        XCTAssertEqual(open.frames[.words]!.width, left - 12 - min(340, left * 0.44), accuracy: 0.01)
        XCTAssertNil(open.covered)
        // Less room: they take turns.
        let small = tall.plan(in: room(688, 485, fit: 0.6, gap: 8.4, inspector: true), natural: natural)
        XCTAssertEqual(small.covered, .words)
        XCTAssertEqual(small.frames[.words], small.frames[.inspector])
        var waits = room(688, 485, fit: 0.6, gap: 8.4, inspector: true)
        waits.waits = true
        XCTAssertEqual(tall.plan(in: waits, natural: natural).covered, .inspector)
    }

    func testDraggedWidthsStayInTheWindow() {
        var t = wide
        t.sizes = [.words: .points(900), .inspector: .points(900)]
        let p = t.plan(in: room(1238, 802, inspector: true), natural: natural)
        XCTAssertEqual(p.frames[.words]?.width, 619, "half at most")
        XCTAssertGreaterThanOrEqual(p.frames[.picture]!.width, 200)
        XCTAssertGreaterThanOrEqual(p.frames[.inspector]!.width, 220)
        var s = tall
        s.sizes = [.picture: .points(2000)]
        XCTAssertEqual(s.plan(in: room(1238, 802), natural: natural).frames[.picture]!.width, 1238 * 0.6, accuracy: 0.01)
    }

    // MARK: Every layout, everywhere

    /// Nothing over something else, nothing outside, and everything at least as big as it needs while there is room.
    private func check(_ t: EditorTiles, _ r: Room, _ natural: (EditorPart, Double) -> Double, _ why: String, line: UInt = #line) {
        let p = t.plan(in: r, natural: natural), around = CGRect(origin: .zero, size: r.size).insetBy(dx: -0.01, dy: -0.01)
        XCTAssertEqual(Set(p.frames.keys), r.shown, why, line: line)
        for (part, f) in p.frames {
            XCTAssertTrue(around.contains(f), "\(part) \(f) in \(r.size): \(why)", line: line)
            XCTAssertGreaterThanOrEqual(f.width, part.least.width - 0.01, "\(part): \(why)", line: line)
            let natural = part.hugs ? min(part.least.height, natural(part, f.width)) : part.least.height
            XCTAssertGreaterThanOrEqual(f.height, natural - 0.01, "\(part) \(r.size): \(why)", line: line)
            for (other, g) in p.frames where other != part && p.covered != other && p.covered != part {
                XCTAssertTrue(f.insetBy(dx: 0.01, dy: 0.01).intersection(g).isEmpty, "\(part) and \(other): \(why)", line: line)
            }
        }
        for (h, f) in p.handles { for (part, g) in p.frames where f.insetBy(dx: 0.01, dy: 0.01).intersects(g) { XCTFail("\(h) over \(part): \(why)", line: line) } }
        // The parts fill it: no hole at the bottom.
        XCTAssertEqual(p.frames.values.map(\.maxY).max()!, r.size.height, accuracy: 0.01, why, line: line)
        XCTAssertEqual(p.frames.values.map(\.maxX).max()!, r.size.width, accuracy: 0.01, why, line: line)
    }

    private struct Dice: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 { s = s &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return s ^ (s >> 29) }
    }

    /// Thousands of moves one after another, by menu, drag and handle. Each layout must be whole, and fit the smallest window with the panel open.
    func testNoMoveEverLosesAPart() throws {
        var dice = Dice(s: 7), seen = Set<String>()
        for start in [wide, tall] {
            var t = start
            for n in 0..<4000 {
                let shown = Bool.random(using: &dice) ? all : closed, part = shown.sorted { $0.rawValue < $1.rawValue }.randomElement(using: &dice)!
                let big = Room(size: CGSize(width: 1238, height: 802), shown: shown), was = order(t)
                var said = ""
                switch Int.random(in: 0..<5, using: &dice) {
                case 0, 1:
                    let act = EditorTiles.Act.allCases.randomElement(using: &dice)!
                    if let new = t.doing(act, part, shown: shown) { t = new }
                    said = "\(act) \(part)"
                case 2, 3:
                    let p = CGPoint(x: Double.random(in: 0..<1238, using: &dice), y: Double.random(in: 0..<802, using: &dice))
                    if let drop = t.drop(part, at: p, plan: t.plan(in: big, natural: natural), in: big), let new = t.moved(part, to: drop, shown: shown) { t = new; said = "\(drop) \(part)" }
                default:
                    let plan = t.plan(in: big, natural: natural)
                    if let h = plan.handles.keys.sorted(by: { "\($0)" < "\($1)" }).randomElement(using: &dice) { t = t.resized(h, by: Double.random(in: -500...500, using: &dice), from: plan, shown: shown); said = "\(h)" }
                }
                let why = "\(n): \(said) from \(was) to \(order(t)) beside \(String(describing: t.beside)) sizes \(t.sizes)"
                XCTAssertTrue(t.isWhole, why)
                // What is saved is what comes back.
                XCTAssertEqual(try JSONDecoder().decode(EditorTiles.self, from: JSONEncoder().encode(t)), t)
                for who in [all, closed] {
                    for notes in [196.0, 460] {
                        let natural: (EditorPart, Double) -> Double = { part, w in part == .timeline ? notes : w > 740 ? 84 : 137 }
                        check(t, Room(size: smallest, gap: 8.4, fit: 0.6, shown: who), natural, why)
                        check(t, Room(size: CGSize(width: 1238, height: 802), shown: who), natural, why)
                    }
                }
                if testRun?.hasSucceeded == false { return }
                seen.insert("\(order(t)) \(String(describing: t.beside))")
            }
        }
        XCTAssertGreaterThan(seen.count, 100, "it got around")
    }

    /// Even with no room at all, nothing overlaps and nothing is below zero.
    func testInNoRoom() {
        for size in [CGSize(width: 300, height: 200), CGSize(width: 10, height: 10), .zero] {
            let p = tall.plan(in: Room(size: size, shown: all), natural: natural)
            for f in p.frames.values { XCTAssertGreaterThanOrEqual(f.width, 0); XCTAssertGreaterThanOrEqual(f.height, 0) }
        }
    }

    // MARK: Moving

    func testDropsNextToAPart() throws {
        let t = try XCTUnwrap(wide.moved(.timeline, to: .beside(.tools, leading: true), shown: closed))
        XCTAssertEqual(order(t), [[.words, .picture, .inspector], [.timeline, .tools]])
        let p = t.plan(in: room(1012, 802), natural: natural)
        XCTAssertEqual(p.frames[.timeline]?.width, 500)
        XCTAssertEqual(p.frames[.tools]?.width, 500, "halves")
        // The order in a row can change without the sizes.
        let swapped = try XCTUnwrap(wide.moved(.words, to: .beside(.picture, leading: false), shown: closed))
        XCTAssertEqual(order(swapped)[0], [.picture, .words, .inspector])
        XCTAssertEqual(swapped.plan(in: room(1238, 802), natural: natural).frames[.words]?.width, 380)
    }

    func testNeverAFourthPartOrRow() {
        XCTAssertNil(wide.moved(.timeline, to: .beside(.words, leading: true), shown: all), "three are there")
        XCTAssertNil(wide.moved(.words, to: .row(.timeline, above: true), shown: all), "three rows are there")
        XCTAssertNil(wide.moved(.words, to: .beside(.words, leading: true), shown: all))
        XCTAssertNil(wide.moved(.words, to: .beside(.picture, leading: true), shown: all), "it is there already")
        XCTAssertNil(tall.moved(.timeline, to: .edge(leading: true, first: 0, last: 2), shown: all), "one part stands beside the rows")
        XCTAssertNil(tall.moved(.timeline, to: .beside(.words, leading: true), shown: all), "with the picture beside them that's four")
    }

    /// The side panel is closed, so nobody sees why there would be no room.
    func testAClosedPanelIsInNobodysWay() throws {
        let t = try XCTUnwrap(wide.moved(.timeline, to: .beside(.picture, leading: false), shown: closed))
        XCTAssertEqual(order(t), [[.words, .picture, .timeline], [.inspector], [.tools]])
        XCTAssertTrue(t.isWhole)
    }

    func testAPartOverAndUnder() throws {
        let t = try XCTUnwrap(tall.moved(.picture, to: .row(.words, above: true), shown: closed) ?? tall.doing(.full, .picture, shown: closed))
        XCTAssertNil(t.beside)
        XCTAssertEqual(order(t), [[.picture], [.words, .inspector, .timeline], [.tools]])
    }

    func testBesideTwoRows() throws {
        let t = try XCTUnwrap(wide.doing(.two, .picture, shown: closed))
        XCTAssertEqual(t.beside, .init(tile: .picture, leading: false, first: 0, last: 1))
        XCTAssertEqual(order(t), [[.words, .inspector], [.timeline], [.tools]])
        let p = t.plan(in: room(1238, 802), natural: natural)
        XCTAssertEqual(p.frames[.tools]?.width, 1238, "the tools are under it all")
        XCTAssertEqual(p.frames[.picture]?.maxY, p.frames[.timeline]?.maxY)
        XCTAssertTrue(t.isNow(.two, .picture, shown: closed))
        let back = try XCTUnwrap(t.doing(.two, .picture, shown: closed))
        XCTAssertNil(back.beside)
    }

    func testTheMenu() throws {
        XCTAssertNil(wide.doing(.left, .words, shown: closed))
        XCTAssertEqual(order(try XCTUnwrap(wide.doing(.right, .words, shown: closed)))[0], [.picture, .words, .inspector])
        XCTAssertNil(wide.doing(.right, .picture, shown: closed), "the panel after it is closed")
        XCTAssertEqual(order(try XCTUnwrap(wide.doing(.up, .tools, shown: closed))), [[.words, .picture, .inspector], [.tools], [.timeline]])
        XCTAssertEqual(order(try XCTUnwrap(wide.doing(.down, .words, shown: closed))), [[.picture, .inspector], [.timeline, .words], [.tools]])
        XCTAssertNil(wide.doing(.down, .tools, shown: closed))
        XCTAssertTrue(wide.isNow(.full, .timeline, shown: closed))
        // A row of its own, and what it leaves goes with the row under it.
        let full = try XCTUnwrap(wide.doing(.full, .picture, shown: closed))
        XCTAssertEqual(order(full), [[.picture], [.words, .inspector, .timeline], [.tools]])
        let half = try XCTUnwrap(wide.doing(.half, .words, shown: closed)), p = half.plan(in: room(1012, 802), natural: natural)
        XCTAssertEqual(p.frames[.words]?.width, 500)
        XCTAssertEqual(p.frames[.picture]?.width, 500)
        XCTAssertTrue(half.isNow(.half, .words, shown: closed))
        let third = try XCTUnwrap(wide.doing(.third, .words, shown: all)), q = third.plan(in: room(1224, 802, inspector: true), natural: natural)
        XCTAssertEqual([.words, .picture, .inspector].map { q.frames[$0]!.width }, [400, 400, 400])
        // Alone in its row, it goes beside the next one.
        let together = try XCTUnwrap(wide.doing(.half, .timeline, shown: closed))
        XCTAssertEqual(order(together), [[.words, .picture, .inspector], [.timeline, .tools]])
        let small = try XCTUnwrap(together.doing(.small, .timeline, shown: closed))
        XCTAssertEqual(small.plan(in: room(1238, 802), natural: natural).frames[.timeline]?.width, 280)
        XCTAssertEqual(small.doing(.small, .timeline, shown: closed)?.sizes[.timeline], nil, "and back")
    }

    func testSmallAtTheBottom() throws {
        var t = try XCTUnwrap(wide.moved(.words, to: .beside(.tools, leading: true), shown: closed))
        t = try XCTUnwrap(t.doing(.small, .words, shown: closed))
        let p = t.plan(in: room(1238, 802), natural: natural)
        XCTAssertEqual(p.frames[.words]?.width, 240)
        XCTAssertEqual(p.frames[.words]?.height, 170)
        // All of them small: the picture takes the rest.
        for part in EditorPart.allCases { t.sizes[part] = .small }
        let q = t.plan(in: room(1238, 802), natural: natural)
        XCTAssertEqual(q.frames[.picture]?.width, 1238)
        XCTAssertGreaterThan(q.frames[.picture]!.height, 400)
    }

    // MARK: Handles

    func testHandlesChangeOnlyTheirTwoParts() throws {
        var t = wide
        t.rows[0].even = true
        let r = room(1224, 802, inspector: true), was = t.plan(in: r, natural: natural)
        let new = t.resized(.across(.words, .picture), by: 60, from: was, shown: all), p = new.plan(in: r, natural: natural)
        XCTAssertEqual([.words, .picture, .inspector].map { p.frames[$0]!.width }, [460, 340, 400])
        XCTAssertEqual(new.usualSize(.across(.words, .picture)).plan(in: r, natural: natural).frames[.words]!.width, 400, accuracy: 0.01, "an even part of what is left")
        // Two rows that share the height.
        let two = try XCTUnwrap(wide.moved(.timeline, to: .beside(.words, leading: true), shown: closed)?.moved(.picture, to: .beside(.tools, leading: true), shown: closed))
        let rows = two.plan(in: room(1238, 802), natural: natural), h = try XCTUnwrap(rows.handles.keys.first { !$0.upright })
        let more = two.resized(h, by: 50, from: rows, shown: closed).plan(in: room(1238, 802), natural: natural)
        XCTAssertEqual(more.frames[.words]!.height, rows.frames[.words]!.height + 50, accuracy: 0.01)
        XCTAssertEqual(two.resized(h, by: 50, from: rows, shown: closed).usualSize(h).plan(in: room(1238, 802), natural: natural), rows)
    }

    // MARK: Dropping

    func testWhereADragLands() throws {
        let r = room(1238, 802), p = wide.plan(in: r, natural: natural)
        XCTAssertEqual(wide.drop(.timeline, at: CGPoint(x: 600, y: 790), plan: p, in: r), .row(.tools, above: false))
        XCTAssertEqual(wide.drop(.timeline, at: CGPoint(x: 60, y: 750), plan: p, in: r), .beside(.tools, leading: true))
        XCTAssertNil(wide.drop(.timeline, at: CGPoint(x: 600, y: 600), plan: p, in: r), "over itself")
        XCTAssertEqual(wide.drop(.picture, at: CGPoint(x: 1235, y: 200), plan: p, in: r), .edge(leading: false, first: 0, last: 2))
        XCTAssertEqual(wide.drop(.picture, at: CGPoint(x: 3, y: 505), plan: p, in: r), .edge(leading: true, first: 0, last: 1), "where the first two rows meet")
        // The bar never lies on a part.
        for drop in [EditorTiles.Drop.beside(.words, leading: false), .row(.timeline, above: true), .edge(leading: true, first: 0, last: 2), .row(.tools, above: false)] {
            let m = wide.mark(drop, plan: p, in: r)
            XCTAssertGreaterThan(m.width * m.height, 0)
            for f in p.frames.values { XCTAssertFalse(m.insetBy(dx: 0.01, dy: 0.01).intersects(f)) }
        }
    }

    /// In every layout the menu can make, wherever the mouse is.
    func testTheMapIsNeverOverThePicture() {
        let card = CGSize(width: 132, height: 112)
        for start in [wide, tall] {
            for t in [start] + EditorPart.allCases.flatMap({ part in EditorTiles.Act.allCases.compactMap { start.doing($0, part, shown: all) } }) {
                for r in [room(1238, 802, inspector: true), Room(size: smallest, gap: 8.4, fit: 0.6, shown: all)] {
                    let picture = t.plan(in: r, natural: natural).frames[.picture]!
                    for x in stride(from: 0.0, through: r.size.width, by: 80) { for y in stride(from: 0.0, through: r.size.height, by: 60) {
                        let c = EditorTiles.aside(card, near: CGPoint(x: x, y: y), picture: picture, in: r.size)
                        XCTAssertFalse(c.intersects(picture), "\(order(t)) \(r.size) \(x) \(y)")
                        XCTAssertTrue(CGRect(origin: .zero, size: r.size).contains(c))
                    } }
                }
            }
        }
    }

    // MARK: Saving

    func testSaving() throws {
        let name = "tiles-\(UUID().uuidString)", d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        XCTAssertEqual(EditorTileStore.load(tall: false, d), wide)
        // The widths from before parts could move.
        d.set(500.0, forKey: EditorColumns.words)
        d.set(410.0, forKey: EditorColumns.panel)
        d.set(333.0, forKey: EditorColumns.tall)
        XCTAssertEqual(EditorTileStore.load(tall: false, d).sizes, [.words: .points(500), .inspector: .points(410)])
        XCTAssertEqual(EditorTileStore.load(tall: true, d).sizes, [.picture: .points(333), .inspector: .points(410)])
        // Still kept there, for as long as nothing is moved.
        var t = EditorTileStore.load(tall: false, d)
        t.sizes[.words] = .points(444)
        EditorTileStore.save(t, tall: false, d)
        XCTAssertEqual(d.double(forKey: EditorColumns.words), 444)
        XCTAssertNil(d.string(forKey: EditorTileStore.key(tall: false)))
        // Moved: only this kind of video.
        let moved = try XCTUnwrap(t.doing(.right, .words, shown: closed))
        EditorTileStore.save(moved, tall: false, d)
        XCTAssertEqual(EditorTileStore.load(tall: false, d), moved)
        XCTAssertEqual(order(EditorTileStore.load(tall: true, d)), order(tall))
        EditorTileStore.reset(tall: false, d)
        XCTAssertEqual(EditorTileStore.load(tall: false, d), wide)
        XCTAssertEqual(EditorTileStore.load(tall: true, d).sizes[.picture], .points(333), "the other one is as it was")
    }

    func testABrokenLayoutIsTheUsualOne() throws {
        let name = "tiles-\(UUID().uuidString)", d = try XCTUnwrap(UserDefaults(suiteName: name)), key = EditorTileStore.key(tall: false)
        defer { d.removePersistentDomain(forName: name) }
        func load(_ rows: String, _ rest: String = #""sizes":{}"#) -> EditorTiles {
            d.set(#"{"version":1,"tiles":{"rows":[\#(rows)],\#(rest)}}"#, forKey: key)
            return EditorTileStore.load(tall: false, d)
        }
        func row(_ t: String) -> String { #"{"tiles":[\#(t)],"even":true}"# }
        XCTAssertNotEqual(load(row(#""words""#) + "," + row(#""picture","tools""#) + "," + row(#""timeline","inspector""#)), wide, "a good one is read")
        for bad in [row(#""words","words""#), row(#""words","hologram""#), row(""), "", row(#""words","picture","timeline","tools""#), [String](repeating: row(#""words""#), count: 4).joined(separator: ","), "7"] {
            XCTAssertEqual(load(bad), wide, bad)
        }
        XCTAssertEqual(load(row(#""words""#), #""sizes":{"words":{"points":{"_0":-4}}}"#), wide)
        XCTAssertEqual(load(row(#""words""#), #""sizes":{},"beside":{"tile":"picture","leading":true,"first":0,"last":9}"#), wide)
        d.set("not even that", forKey: key)
        XCTAssertEqual(EditorTileStore.load(tall: false, d), wide)
    }

    /// Saved before a part was added.
    func testAMissingPartGetsAPlace() throws {
        let some = EditorTiles(rows: [.init(tiles: [.picture]), .init(tiles: [.words])]), t = try XCTUnwrap(some.completed)
        XCTAssertEqual(order(t), [[.picture], [.words, .inspector], [.timeline, .tools]])
        XCTAssertTrue(t.isWhole)
        for part in EditorPart.allCases {
            for start in [wide, tall] {
                var t = start
                for r in t.rows.indices { t.rows[r].tiles.removeAll { $0 == part } }
                t.rows.removeAll { $0.tiles.isEmpty }
                if let b = t.beside { t.beside = b.tile == part ? nil : .init(tile: b.tile, leading: b.leading, first: 0, last: t.rows.count - 1) }
                XCTAssertEqual(t.completed?.isWhole, true, "\(part)")
            }
        }
    }
}
