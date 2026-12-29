@testable import Document
import XCTest

/// The rows of the timeline, worked out from the layouts and from what there is a recording of. No pictures and no window.
final class ItemRowsTests: XCTestCase {
    private let sam = CardSource.guest("g1"), one = CardSource.screen(0), two = CardSource.screen(1)
    private var has: [CardSource] { [.me, sam, one, two] }
    private var screens: Set<CardSource> { [one, two] }

    private func r(_ a: Double, _ b: Double) -> Timeline.Range { .init(start: a, end: b) }
    private func stretch(_ a: Double, _ b: Double, _ state: ItemRows.State) -> ItemRows.Stretch { .init(range: r(a, b), state: state) }

    private var justMe: SceneLayout { SceneLayout() }
    private func lay(_ a: Arrangement, _ main: CardSource, has: [CardSource]? = nil) -> SceneLayout { SceneLayout().arranged(a, has: has ?? self.has, main: main, .wide) }

    /// 0 to 14: me and screen 1. 14 to 32: me, Sam and screen 1. 32 to 44: me and Sam. 44 to 60: monitors side by side with Sam.
    private var layout: [SceneFile.Shown] {
        let meOne = lay(.round, one, has: [.me, one, two])
        return [.init(range: r(0, 14), scene: meOne), .init(range: r(14, 32), scene: meOne.showing(sam, has: has, .wide)),
                .init(range: r(32, 44), scene: lay(.side, sam, has: [.me, sam])), .init(range: r(44, 60), scene: lay(.monitors, one))]
    }
    /// Sam came at 14. Screen 2 was unplugged at 50.
    private var recorded: [CardSource: [Timeline.Range]] { [.me: [r(0, 60)], sam: [r(14, 60)], one: [r(0, 60)], two: [r(0, 50)]] }

    func testShownHiddenAndNoRecordingMergedAcrossNeighbours() {
        let rows = ItemRows.rows(layout, recorded: recorded)
        XCTAssertEqual(rows[.me], [stretch(0, 60, .shown)], "One bar over all four layouts")
        XCTAssertEqual(rows[sam], [stretch(0, 14, .none), stretch(14, 60, .shown)])
        XCTAssertEqual(rows[one], [stretch(0, 32, .shown), stretch(32, 44, .hidden), stretch(44, 60, .shown)])
        XCTAssertEqual(rows[two], [stretch(0, 44, .hidden), stretch(44, 50, .shown), stretch(50, 60, .none)])
    }

    func testWhereNothingInTheLayoutWasRecordedTheCameraShows() {
        // The layout says only Sam, and Sam isn't there yet: the picture shows you.
        let rows = ItemRows.rows([.init(range: r(0, 60), scene: lay(.solo, sam, has: [.me, sam]))], recorded: [.me: [r(0, 60)], sam: [r(14, 60)]])
        XCTAssertEqual(rows[.me], [stretch(0, 14, .shown), stretch(14, 60, .hidden)])
        XCTAssertEqual(rows[sam], [stretch(0, 14, .none), stretch(14, 60, .shown)])
    }

    func testTheBarAtATime() {
        XCTAssertEqual(ItemRows.bar(one, at: 20, ItemRows.rows(layout, recorded: recorded)), r(0, 32))
        XCTAssertEqual(ItemRows.bar(one, at: 60, ItemRows.rows(layout, recorded: recorded)), r(44, 60), "The very end belongs to the last one")
        XCTAssertNil(ItemRows.bar(one, at: 40, ItemRows.rows(layout, recorded: recorded)))
        XCTAssertNil(ItemRows.bar(sam, at: 3, ItemRows.rows(layout, recorded: recorded)))
    }

    private func offer(_ item: CardSource, _ t: Double) -> ItemRows.Offer? { ItemRows.offer(item, at: t, layout: layout, recorded: recorded, screens: screens) }

    func testAClickOnAnEmptyStretch() {
        XCTAssertEqual(offer(two, 20), .init(move: .switchTo, range: r(14, 32)), "One screen shows, and one fits")
        XCTAssertEqual(offer(sam, 14), nil, "Shown already")
        XCTAssertEqual(offer(sam, 7), nil, "No recording")
        XCTAssertEqual(offer(two, 40), .init(move: .show, range: r(32, 44)), "No screen shows there")
        XCTAssertEqual(offer(one, 40), .init(move: .show, range: r(32, 44)))
        XCTAssertEqual(offer(two, 55), nil, "Unplugged")
        XCTAssertEqual(offer(.me, 20), nil)
        XCTAssertEqual(offer(two, 70), nil, "Past the end")
    }

    func testWithSeveralScreensInTheLayoutTheOtherIsAdded() {
        for way in [Arrangement.monitors, .staggered] {
            let only = lay(way, one).hiding(two, has: has, .wide).showing(two, has: has, .wide)
            // Monitors with one left is Round in the corner, so make one that is still a way for several.
            var scene = lay(way, one)
            scene.cards = scene.cards?.map { var c = $0; if c.source == two { c.hidden = true }; return c }
            XCTAssertEqual(scene.shownCards.filter(\.isScreen), [one])
            XCTAssertEqual(ItemRows.offer(two, at: 1, layout: [.init(range: r(0, 4), scene: scene)], recorded: recorded, screens: screens)?.move, .show, "\(way)")
            XCTAssertTrue(only.shows(two))
        }
    }

    func testAPersonIsAdded() {
        let meOne = lay(.round, one, has: [.me, one, two])
        XCTAssertEqual(ItemRows.offer(sam, at: 20, layout: [.init(range: r(0, 40), scene: meOne)], recorded: recorded, screens: screens),
                       .init(move: .add, range: r(14, 40)), "Only where Sam was recorded")
    }

    func testTheOutlineStopsWhereTheRecordingDoes() {
        let meOne = lay(.round, one, has: [.me, one, two])
        XCTAssertEqual(ItemRows.offer(two, at: 45, layout: [.init(range: r(44, 60), scene: meOne)], recorded: recorded, screens: screens),
                       .init(move: .switchTo, range: r(44, 50)))
    }

    func testTheLastItemCantBeHidden() {
        let alone = [SceneFile.Shown(range: r(0, 10), scene: justMe)]
        XCTAssertFalse(ItemRows.canHide(.me, in: r(0, 10), layout: alone, recorded: recorded))
        XCTAssertFalse(ItemRows.canHide(one, in: r(0, 10), layout: [.init(range: r(0, 10), scene: lay(.solo, one, has: [.me, one]))], recorded: recorded), "Nothing else is there")
        XCTAssertFalse(ItemRows.canHide(.me, in: r(0, 10), layout: [.init(range: r(0, 10), scene: lay(.side, sam, has: [.me, sam]))], recorded: recorded), "Sam isn't there yet")
        XCTAssertTrue(ItemRows.canHide(.me, in: r(0, 60), layout: layout, recorded: recorded))
        XCTAssertTrue(ItemRows.canHide(.me, in: r(0, 20), layout: alone + [.init(range: r(10, 20), scene: lay(.round, one, has: [.me, one]))], recorded: recorded), "In a part of it there is something else")
        XCTAssertFalse(ItemRows.canHide(two, in: r(0, 10), layout: alone, recorded: recorded), "Not shown")
    }

    func testChangingWhatPlaysDuringAStretch() {
        let meOne = lay(.round, one, has: [.me, one])
        var file = SceneFile(frame: .wide, changes: [.init(at: 0, scene: justMe), .init(at: 4, scene: meOne), .init(at: 8, scene: justMe)])
        var seen: [Timeline.Range] = []
        file.change(during: r(2, 9), in: 10) { s, when in seen.append(when); return s }
        XCTAssertEqual(seen, [r(2, 4), r(4, 8), r(8, 9)])
        file.change(during: r(4, 8), in: 10) { _, _ in justMe }
        XCTAssertEqual(file.changes.map(\.scene.isJustMe), [true, true, true])
    }

    func testCuttingALayoutInTwoKeepsThePicture() {
        var file = SceneFile(frame: .wide, changes: [.init(at: 4, scene: lay(.round, one, has: [.me, one]))])
        file.cut(at: 6, in: 10)
        XCTAssertEqual(file.changes.map(\.at), [0, 6], "The first one begins at the start")
        XCTAssertNil(file.changes[1].starts, "Not a split a person made")
        XCTAssertEqual(file.stretch(at: 1, in: 10).range, r(0, 10), "Still one stretch")
        file.cut(at: 6, in: 10)
        file.cut(at: 0, in: 10)
        file.cut(at: 10, in: 10)
        XCTAssertEqual(file.changes.count, 2)
        var empty = SceneFile()
        empty.cut(at: 3, in: 10)
        XCTAssertEqual(empty.changes.map(\.at), [0, 3])
    }
}
