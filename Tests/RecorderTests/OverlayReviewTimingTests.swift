import Document
@testable import Recorder
import XCTest

final class OverlayReviewTimingTests: XCTestCase {
    private let words = [
        Word(text: "earlier", start: 1, end: 2),
        Word(text: "nearby", start: 9, end: 10),
        Word(text: "removed", start: 11, end: 12),
        Word(text: "next", start: 13, end: 14),
        Word(text: "inserted", start: 14, end: 15, cut: UUID())
    ]

    func testNearPlayheadUsesSourceTimeInCurrentKeptSection() throws {
        var timeline = Timeline()
        timeline.cuts = [.init(start: 10, end: 13, why: "Cut")]
        let scoped = OverlayReviewTiming.playhead.pass(words, timeline: timeline, length: 20, recorded: 9, inOtherPart: false)
        let anchor = try XCTUnwrap(scoped.batches.first?.first)
        XCTAssertEqual(scoped.batches.flatMap { $0 }.map(\.text), ["nearby"])
        XCTAssertEqual(anchor.seconds, 9)
        XCTAssertEqual(anchor.until, 10)
        let whole = OverlayReviewTiming.whole.pass(words, timeline: timeline, length: 20, recorded: 9, inOtherPart: false)
        XCTAssertEqual(whole.batches.flatMap { $0 }.map(\.text), ["earlier", "nearby", "next"])
    }

    func testNearPlayheadRejectsAnInsertedPartOrCut() {
        var timeline = Timeline()
        timeline.cuts = [.init(start: 10, end: 13, why: "Cut")]
        let inserted = OverlayReviewTiming.playhead.pass(words, timeline: timeline, length: 20, recorded: 9, inOtherPart: true)
        let removed = OverlayReviewTiming.playhead.pass(words, timeline: timeline, length: 20, recorded: 11, inOtherPart: false)
        XCTAssertTrue(inserted.batches.isEmpty)
        XCTAssertTrue(removed.batches.isEmpty)
    }
}
