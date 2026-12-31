import Document
import Editing
import XCTest
@testable import Recorder

final class StoryRecutTests: XCTestCase {
    func testUsesOnlyKeptRangesAndAppliesInProposedOrder() throws {
        let replacement = UUID()
        var original = Timeline()
        original.quiet = [.init(start: 7, end: 8)]
        original.cuts = [
            .init(start: 2, end: 3, why: "Cut"),
            .init(id: replacement, start: 4, end: 6, why: "Recorded over",
                  fill: .init(file: "other.mov", parts: [.init(start: 1, end: 3)]))
        ]
        let words = [
            Word(text: "Opening.", start: 0.2, end: 1.5),
            Word(text: "Cut words.", start: 2.1, end: 2.9),
            Word(text: "Replaced words.", start: 4.1, end: 4.9),
            Word(text: "Trimmed words.", start: 0.2, end: 0.9, cut: replacement),
            Word(text: "Replacement.", start: 1.2, end: 2.5, cut: replacement),
            Word(text: "Ending.", start: 6.2, end: 7.2)
        ]
        let files: Set<String> = ["other.mov"]
        let pieces = original.pieces(in: 8, files: files)
        let candidates = StoryRecut.segments(words: words, pieces: pieces)
        XCTAssertEqual(candidates.map(\.text), ["Opening.", "Replacement.", "Ending."])

        let response = #"{"stories":[{"title":"Reverse","summary":"Begin with the ending","segments":[2,1]}]}"#
        let story = try XCTUnwrap(StoryRecut.decode(Data(response.utf8), count: candidates.count).first)
        let proposal = StoryRecut.applying(story, segments: candidates, to: original, length: 8)
        XCTAssertEqual(proposal.pieces(in: 8, files: files).compactMap(\.fill), [candidates[2].fill, candidates[1].fill])
        XCTAssertEqual(proposal.quiet, original.quiet)
        XCTAssertEqual(original.pieces(in: 8, files: files), pieces)

        var savedEdit = Edit(timeline: original)
        savedEdit.step("AI Re-cut")
        savedEdit.timeline = proposal
        XCTAssertEqual(savedEdit.undo(), "AI Re-cut")
        XCTAssertEqual(savedEdit.timeline, original)
    }

    func testRejectsInventedAndRepeatedExcerptIDs() {
        for ids in ["[0,2]", "[0,0]", "[-1]", "[]"] {
            let response = """
            {"stories":[{"title":"Option","summary":"Summary","segments":\(ids)}]}
            """
            XCTAssertThrowsError(try StoryRecut.decode(Data(response.utf8), count: 2))
        }
    }

    func testAdjacentExcerptsNeverOverlap() {
        let piece = Timeline.Piece(.init(start: 0, end: 2))
        let candidates = StoryRecut.segments(words: [
            Word(text: "First.", start: 0.1, end: 1.1),
            Word(text: "Second.", start: 0.9, end: 1.6)
        ], pieces: [piece])
        XCTAssertEqual(candidates.count, 2)
        XCTAssertEqual(candidates.first?.fill.parts.first?.end, candidates.last?.fill.parts.first?.start)
    }
}
