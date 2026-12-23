@testable import Document
@testable import Editing
@testable import Render
import XCTest

/// Which layer is over which: pictures above or below captions, in the order the preview and the export both draw.
final class LayerOrderTests: XCTestCase {
    private func make(_ kind: Layer.Kind, _ id: String, _ start: Double = 0, _ end: Double = 10) -> Layer { Layer(kind, start: start, end: end, id: id) }

    private func timeline(_ l: Layer...) -> Timeline {
        var t = Timeline()
        t.layers = l
        return t
    }

    private func ids(_ t: Timeline) -> [String] { t.stack().map(\.id) }

    func testWithoutAnOrderTheKindsGoAsTheyAlwaysDid() {
        let t = timeline(make(.caption, "cap"), make(.graphic, "gfx"), make(.picture, "pic"), make(.broll, "roll"))
        XCTAssertEqual(ids(t), ["roll", "pic", "gfx", "cap"])
        XCTAssertTrue(make(.zoom, "z").depth < make(.broll, "b").depth)
        XCTAssertTrue(make(.caption, "c").depth < make(.transition, "t").depth)
        XCTAssertNil(make(.picture, "p").z, "nothing is written until someone picks an order")
    }

    func testAPictureCanGoOverACaption() {
        var t = timeline(make(.caption, "cap"), make(.picture, "pic"))
        XCTAssertEqual(ids(t), ["pic", "cap"])
        XCTAssertTrue(t.restack("pic", .forward))
        XCTAssertEqual(ids(t), ["cap", "pic"])
        XCTAssertTrue(t.layer("pic")!.depth > t.layer("cap")!.depth)
        XCTAssertTrue(t.restack("pic", .backward))
        XCTAssertEqual(ids(t), ["pic", "cap"])
    }

    func testFrontAndBack() {
        var t = timeline(make(.broll, "a"), make(.picture, "b"), make(.caption, "c"), make(.graphic, "d"))
        XCTAssertEqual(ids(t), ["a", "b", "d", "c"])
        XCTAssertTrue(t.restack("a", .front))
        XCTAssertEqual(ids(t), ["b", "d", "c", "a"])
        XCTAssertFalse(t.restack("a", .front), "already on top")
        XCTAssertTrue(t.restack("c", .back))
        XCTAssertEqual(ids(t), ["c", "b", "d", "a"])
        XCTAssertFalse(t.restack("c", .back))
        XCTAssertFalse(t.restack("c", .backward))
    }

    func testForwardPassesOnlyWhatShowsAtTheSameTime() {
        // The picture is early, the caption is late: they are never seen together, so passing the caption would change nothing.
        var t = timeline(make(.picture, "pic", 0, 4), make(.caption, "late", 6, 9), make(.graphic, "with", 2, 5))
        XCTAssertEqual(ids(t), ["pic", "with", "late"])
        XCTAssertTrue(t.restack("pic", .forward))
        XCTAssertEqual(ids(t), ["with", "pic", "late"], "it passed the one it shares time with, not the late caption")
        XCTAssertFalse(t.restack("pic", .forward), "nothing else shows with it above")
    }

    func testZoomsSoundsAndTransitionsAreNotInTheStack() {
        var t = timeline(make(.zoom, "z"), make(.picture, "p"), make(.sound, "s"), make(.transition, "t"), make(.caption, "c"))
        XCTAssertEqual(ids(t), ["p", "c"])
        XCTAssertFalse(t.restack("z", .front))
        XCTAssertFalse(t.restack("t", .back))
        XCTAssertFalse(t.restack("missing", .front))
        XCTAssertTrue(t.restack("p", .front))
        XCTAssertNil(t.layer("z")?.z)
        XCTAssertNil(t.layer("t")?.z)
    }

    func testEveryPlacedLayerGetsItsOwnPlace() {
        var t = timeline(make(.broll, "a"), make(.picture, "b"), make(.caption, "c"))
        t.restack("a", .front)
        let places = t.stack().compactMap(\.z)
        XCTAssertEqual(places.count, 3)
        XCTAssertEqual(Set(places).count, 3)
        XCTAssertEqual(places, places.sorted())
    }

    func testALayerAddedAfterAReorderStillGoesWhereItsKindGoes() {
        var t = timeline(make(.caption, "cap"), make(.picture, "pic"))
        t.restack("pic", .front)
        t.layers?.append(make(.broll, "new roll"))
        t.layers?.append(make(.picture, "new pic"))
        XCTAssertEqual(ids(t), ["new roll", "new pic", "cap", "pic"], "new footage doesn't cover the captions")
        // Again and again, the numbers don't drift up.
        for _ in 0..<50 { t.restack("pic", .backward); t.restack("pic", .front) }
        XCTAssertEqual(ids(t), ["new roll", "new pic", "cap", "pic"])
        XCTAssertLessThan(t.layer("pic")!.depth, 4010)
    }

    func testTheDrawOrderIsTheStackOrder() {
        // What the preview and the export draw is `depth`, by the same sort. A picture over a caption is drawn after it, a zoom first and a transition last.
        var t = timeline(make(.transition, "t"), make(.caption, "cap"), make(.picture, "pic"), make(.zoom, "z"))
        t.restack("pic", .front)
        let drawn = (t.layers ?? []).enumerated().sorted { ($0.element.depth, $0.offset) < ($1.element.depth, $1.offset) }.map(\.element.id)
        XCTAssertEqual(drawn, ["z", "cap", "pic", "t"])
        XCTAssertEqual(t.paintOrder(at: 5).map(\.id), ["z", "cap", "pic"], "a click goes to the top one")
        XCTAssertEqual(t.paintOrder(at: 11).map(\.id), [])
    }

    func testCanRestackDoesNotChangeAnything() {
        let t = timeline(make(.caption, "cap"), make(.picture, "pic"))
        XCTAssertTrue(t.canRestack("pic", .front))
        XCTAssertFalse(t.canRestack("cap", .front))
        XCTAssertNil(t.layer("pic")?.z)
    }

    func testTheOrderIsSavedAndComesBack() throws {
        var t = timeline(make(.caption, "cap"), make(.picture, "pic"))
        t.restack("pic", .front)
        let again = try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(again.stack().map(\.id), ["cap", "pic"])
        XCTAssertEqual(again.layer("pic")?.z, t.layer("pic")?.z)
        // An older take has no `z` and stays as it was.
        XCTAssertEqual(timeline(make(.caption, "cap"), make(.picture, "pic")).stack().map(\.id), ["pic", "cap"])
    }

    func testASplitCaptionKeepsItsPlaceInTheStack() throws {
        var t = timeline(make(.caption, "cap"), make(.picture, "pic"))
        t.layers?[0].words = "one two three"
        t.restack("cap", .back)
        XCTAssertEqual(ids(t), ["cap", "pic"])
        let made = try XCTUnwrap(t.splitCaption("cap", before: 1, at: 4))
        XCTAssertEqual(t.layer(made.second)?.z, t.layer("cap")?.z)
        XCTAssertEqual(ids(t), ["cap", made.second, "pic"], "both parts stay under the picture")
    }
}
