@testable import Document
@testable import Editing
@testable import Render
import XCTest

/// Cutting a caption at a word and leaving one word out: only text and times, no sound, no camera, no recording.
final class CaptionSplitTests: XCTestCase {
    private func caption(_ words: String, _ start: Double = 10, _ end: Double = 14) -> Layer {
        var l = Layer(.caption, start: start, end: end, id: "c")
        l.words = words
        l.style = "Editorial"
        l.show = .word
        l.box = .init(x: 0.1, y: 0.7, width: 0.8, height: 0.2)
        return l
    }

    private func timeline(_ l: Layer...) -> Timeline {
        var t = Timeline()
        t.layers = l
        return t
    }

    func testWordsHaveNoStars() {
        XCTAssertEqual(CaptionSplit.words("never *stop* now"), ["never", "stop", "now"])
        XCTAssertEqual(CaptionSplit.words("  a   b \n c "), ["a", "b", "c"])
        XCTAssertEqual(CaptionSplit.words("one - two"), ["one", "two"], "a dash alone is not a word, as in the caption itself")
        XCTAssertEqual(CaptionSplit.words(""), [])
    }

    func testSplitBeforeAWord() throws {
        let cut = try XCTUnwrap(CaptionSplit.split("one two three four", before: 2))
        XCTAssertEqual(cut.first, "one two")
        XCTAssertEqual(cut.second, "three four")
        XCTAssertNil(CaptionSplit.split("one two", before: 0), "nothing would come before it")
        XCTAssertNil(CaptionSplit.split("one two", before: 2), "nothing would come after it")
        XCTAssertNil(CaptionSplit.split("one", before: 1))
    }

    func testNothingIsLostInASplit() throws {
        let text = "this is *the big* deal today, truly"
        for n in 1..<CaptionSplit.words(text).count {
            let cut = try XCTUnwrap(CaptionSplit.split(text, before: n))
            XCTAssertEqual(CaptionSplit.words(cut.first) + CaptionSplit.words(cut.second), CaptionSplit.words(text), "cut before \(n)")
            XCTAssertEqual(CaptionSplit.words(cut.first).count, n)
        }
    }

    func testAStarredStretchIsClosedAndOpenedAgain() throws {
        let cut = try XCTUnwrap(CaptionSplit.split("so *really big deal* now", before: 3))
        XCTAssertEqual(cut.first, "so *really big*")
        XCTAssertEqual(cut.second, "*deal* now")
        for part in [cut.first, cut.second] { XCTAssertEqual(part.filter { $0 == "*" }.count % 2, 0, "stars pair up in \(part)") }
        // Cut outside a starred stretch, nothing is added.
        let plain = try XCTUnwrap(CaptionSplit.split("*big* deal now", before: 2))
        XCTAssertEqual(plain.first, "*big* deal")
        XCTAssertEqual(plain.second, "now")
    }

    func testRemovingAWord() {
        XCTAssertEqual(CaptionSplit.removing("one two three", word: 1), "one three")
        XCTAssertEqual(CaptionSplit.removing("one two three", word: 0), "two three")
        XCTAssertEqual(CaptionSplit.removing("one two three", word: 2), "one two")
        XCTAssertNil(CaptionSplit.removing("one two three", word: 3))
        XCTAssertNil(CaptionSplit.removing("one two three", word: -1))
        XCTAssertNil(CaptionSplit.removing("alone", word: 0), "its only word is the caption itself")
    }

    func testRemovingKeepsStarsInPairs() {
        XCTAssertEqual(CaptionSplit.removing("a *big deal* now", word: 1), "a *deal* now")
        XCTAssertEqual(CaptionSplit.removing("a *big deal* now", word: 2), "a *big* now")
        XCTAssertEqual(CaptionSplit.removing("a *big* deal", word: 1), "a deal", "a starred word alone takes its stars along")
    }

    func testWhereAPlayheadCuts() {
        let times = [10.0, 11, 12, 13]
        XCTAssertEqual(CaptionSplit.word(at: 11.5, times: times), 2)
        XCTAssertEqual(CaptionSplit.word(at: 10.5, times: times), 1)
        XCTAssertNil(CaptionSplit.word(at: 9, times: times), "before the first word")
        XCTAssertNil(CaptionSplit.word(at: 13.5, times: times), "after the last word started")
    }

    func testSplittingALayer() throws {
        var l = caption("never stop now friend")
        l.enter = .fade
        l.by = "job-1"
        var t = timeline(l)
        let made = try XCTUnwrap(t.splitCaption("c", before: 2, at: 12))
        XCTAssertEqual(made.first, "c")
        XCTAssertNotEqual(made.second, "c")
        XCTAssertEqual(t.layers?.map(\.id), ["c", made.second], "the new one comes right after")
        let a = try XCTUnwrap(t.layer("c")), b = try XCTUnwrap(t.layer(made.second))
        XCTAssertEqual(a.words, "never stop")
        XCTAssertEqual(b.words, "now friend")
        XCTAssertEqual([a.start, a.end, b.start, b.end], [10, 12, 12, 14])
        for part in [a, b] {
            XCTAssertEqual(part.box, l.box)
            XCTAssertEqual(part.style, "Editorial")
            XCTAssertEqual(part.show, .word)
            XCTAssertEqual(part.by, "job-1")
            XCTAssertTrue(part.isUsable)
        }
        XCTAssertEqual(a.enter, .fade)
        XCTAssertEqual(b.enter, .cut, "the second part doesn't come in again")
    }

    func testTheCutStaysInsideTheCaption() throws {
        var t = timeline(caption("one two three"))
        let made = try XCTUnwrap(t.splitCaption("c", before: 1, at: 99))
        XCTAssertEqual(try XCTUnwrap(t.layer(made.second)).start, 13.9, accuracy: 0.0001)
        var u = timeline(caption("one two three"))
        let more = try XCTUnwrap(u.splitCaption("c", before: 1, at: -5))
        XCTAssertEqual(try XCTUnwrap(u.layer(more.second)).start, 10.1, accuracy: 0.0001)
        var tiny = timeline(caption("one two", 1, 1.15))
        XCTAssertNil(tiny.splitCaption("c", before: 1, at: 1.07), "too short to be two")
    }

    func testASplitThatCannotHappenChangesNothing() {
        var t = timeline(caption("one two"))
        let before = t
        XCTAssertNil(t.splitCaption("c", before: 0, at: 11))
        XCTAssertNil(t.splitCaption("c", before: 2, at: 11))
        XCTAssertNil(t.splitCaption("nope", before: 1, at: 11))
        XCTAssertNil(t.splitCaption("c", before: 1, at: .nan))
        var z = timeline(Layer(.zoom, start: 0, end: 5, id: "z"))
        XCTAssertNil(z.splitCaption("z", before: 1, at: 2), "only a caption")
        XCTAssertEqual(t, before)
    }

    func testTheNoteItWasMadeForStaysWithTheFirstPart() throws {
        var l = caption("one two three")
        l.note = UUID()
        var t = timeline(l)
        let made = try XCTUnwrap(t.splitCaption("c", before: 1, at: 11))
        XCTAssertNotNil(t.layer("c")?.note)
        XCTAssertNil(t.layer(made.second)?.note)
        XCTAssertNil(t.layer(made.second)?.answered)
    }

    func testCutsAreOnlyInTheLayers() throws {
        // What is saved is the two layers' own fields, and nothing else of the take changes.
        var t = timeline(caption("one two three"))
        t.cuts = [.init(start: 1, end: 2, why: "Mine")]
        let before = t.cuts
        _ = t.splitCaption("c", before: 1, at: 11)
        XCTAssertEqual(t.cuts, before)
        let again = try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(again.layers?.compactMap(\.words), ["one", "two three"])
        XCTAssertEqual(again.layers?.map(\.start), [10, 11])
    }

    func testLeavingAWordOut() throws {
        var t = timeline(caption("never stop now"))
        XCTAssertTrue(t.removeCaptionWord("c", word: 1))
        XCTAssertEqual(t.layer("c")?.words, "never now")
        XCTAssertEqual(t.layer("c")?.start, 10)
        XCTAssertEqual(t.layer("c")?.end, 14)
        XCTAssertFalse(t.removeCaptionWord("c", word: 5))
        XCTAssertTrue(t.removeCaptionWord("c", word: 0))
        XCTAssertEqual(t.layer("c")?.words, "now")
        XCTAssertFalse(t.removeCaptionWord("c", word: 0), "the last word is the caption: delete the caption")
        XCTAssertEqual(t.layer("c")?.words, "now")
    }

    func testASplitPieceCanBeDeletedWithoutLosingTheRest() throws {
        var t = timeline(caption("keep this oops remove me"))
        let made = try XCTUnwrap(t.splitCaption("c", before: 2, at: 12))
        let mid = try XCTUnwrap(t.splitCaption(made.second, before: 1, at: 13))
        t.removeLayers([mid.second])
        XCTAssertEqual(t.layers?.compactMap(\.words), ["keep this", "oops"])
    }

    func testTimesOfTheWordsComeFromTheTranscript() {
        let l = caption("never stop now")
        let said = [Word(text: "never", start: 10.2, end: 10.6), Word(text: "stop", start: 11.0, end: 11.4), Word(text: "now", start: 12.5, end: 12.9)]
        XCTAssertEqual(CaptionTimes.recorded(l, said: said), [10.2, 11.0, 12.5])
    }

    func testTimesOfTheWordsWithoutATranscript() {
        let l = caption("aa bbbb cc")
        let times = CaptionTimes.recorded(l, said: [])
        XCTAssertEqual(times.count, 3)
        XCTAssertEqual(times[0], 10, accuracy: 0.0001)
        XCTAssertTrue(times[0] < times[1] && times[1] < times[2])
        XCTAssertTrue(times.allSatisfy { $0 >= l.start && $0 <= l.end })
    }
}
