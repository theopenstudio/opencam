@testable import Document
@testable import Editing
import XCTest

final class SaidInTests: XCTestCase {
    /// One word each half second, sentences a second apart.
    private func said(_ sentences: [String]) -> [Word] {
        var at = 0.0, out: [Word] = []
        for s in sentences {
            for w in s.split(separator: " ") { out.append(.init(text: String(w), start: at, end: at + 0.4)); at += 0.5 }
            at += 1
        }
        return out
    }

    private let sentences = ["So um what I wanted to say is about coffee.", "Nobody weighs their water and that is the whole problem.", "My grinder cost forty dollars and it works fine.", "Anyway nobody weighs their water you know.", "And then I moved to a small town by the sea."]

    func testFindsWhatWasSaidInOtherWords() throws {
        let words = said(sentences)
        let at = try XCTUnwrap(SaidIn.place(of: "My grinder? It cost forty dollars. It works.", in: words))
        XCTAssertTrue(at.contains(words.first { $0.text == "forty" }!.start))
        XCTAssertLessThan(at.upperBound - at.lowerBound, 8)
        // In the moment it was taken from, not where it was said first.
        let second = words.last { $0.text == "weighs" }!.start
        XCTAssertFalse(try XCTUnwrap(SaidIn.place(of: "Nobody weighs their water.", in: words)).contains(second))
        XCTAssertTrue(try XCTUnwrap(SaidIn.place(of: "Nobody weighs their water.", in: words, moments: [(second - 1)...(second + 3)])).contains(second))
    }

    func testWhatWasNeverSaidHasNoPlace() {
        let words = said(sentences)
        for text in ["", "[your example here]", "Subscribe for more videos every week", "Quarterly numbers went up"] { XCTAssertNil(SaidIn.place(of: text, in: words), text) }
        XCTAssertNil(SaidIn.place(of: "My grinder cost forty dollars", in: []))
        XCTAssertNil(SaidIn.place(of: "My grinder cost forty dollars", in: words, moments: [0...3]))
    }

    func testNotesInBracketsDontCount() {
        XCTAssertNotNil(SaidIn.place(of: "My grinder cost forty dollars [show the grinder on the kitchen table with the price tag on it]", in: said(sentences)))
    }
}
