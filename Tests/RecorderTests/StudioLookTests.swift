@testable import Recorder
import SwiftUI
import XCTest

/// The Studio's panels: folding in steps, and words that are never cut off.
final class StudioLookTests: XCTestCase {
    func testBottomPanelFoldsInSteps() {
        typealias Fold = StudioBottom.Fold
        let words = 170.0, numbers = 78.0
        // Dragged down from open, point by point: each step once, in this order.
        var seen: [Fold] = []
        for down in stride(from: 0.0, through: 260, by: 1) {
            let now = Fold.nearest(Fold.all.height(words: words, numbers: numbers) - down, words: words, numbers: numbers)
            if seen.last != now { seen.append(now) }
        }
        XCTAssertEqual(seen, [.all, .words, .away])
        // And up again from the handle.
        seen = []
        for up in stride(from: 0.0, through: 260, by: 1) {
            let now = Fold.nearest(Fold.away.height(words: words, numbers: numbers) + up, words: words, numbers: numbers)
            if seen.last != now { seen.append(now) }
        }
        XCTAssertEqual(seen, [.away, .words, .all])
        for fold in Fold.allCases { XCTAssertEqual(Fold.nearest(fold.height(words: words, numbers: numbers), words: words, numbers: numbers), fold, "A click without a drag changes nothing") }
    }

    /// Tabs need no more room than there is, from all the words down to the side panel at its narrowest.
    @MainActor
    func testTabsFitAnyWidth() {
        let tabs = [("people", "People", "person.2"), ("chat", "Chat 12", "bubble.left"), ("script", "Script", "text.alignleft"), ("show", "Show", "star.square.on.square")].map { (tag: $0.0, name: $0.1, icon: $0.2) }
        var widths: [Double] = []
        // The two round buttons beside them, and the space around it all.
        for room in [EditorColumns.least - 100, 200, 260, 400] {
            let host = NSHostingController(rootView: KitTabs(tabs: tabs, picked: .constant("chat")))
            let size = host.sizeThatFits(in: CGSize(width: room, height: 100))
            XCTAssertLessThanOrEqual(size.width, room + 0.5, "\(room)")
            XCTAssertLessThan(size.height, 40, "One line")
            widths.append(size.width)
        }
        XCTAssertEqual(widths, widths.sorted())
        XCTAssertGreaterThan(widths[3], widths[0] + 60, "Words where they fit")
    }

    /// A long address breaks where it reads well, and is still the same address.
    func testAnAddressBreaksAtItsParts() {
        XCTAssertEqual(EmailText.breaks("dana@example.com").split(separator: "\u{200B}"), ["dana@", "example", ".com"])
        XCTAssertEqual(EmailText.breaks("Dr. Dana Levi"), "Dr. Dana Levi")
    }
}
