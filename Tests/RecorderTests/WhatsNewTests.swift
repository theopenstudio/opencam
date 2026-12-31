import XCTest
@testable import Recorder

/// The What's new guide: plain words, real links into How to, and once for each edition.
@MainActor
final class WhatsNewTests: XCTestCase {
    func testPagesArePlainAndLinkToRealHelp() {
        let pages = WhatsNewGuide.pages
        XCTAssertGreaterThanOrEqual(pages.count, 8)
        XCTAssertEqual(pages.map(\.id).count, Set(pages.map(\.id)).count)
        for page in pages {
            for text in [page.title, page.lead] + page.steps {
                XCTAssertNil(text.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2013}\u{2014};")), "\(page.title): \(text)")
            }
            XCTAssertFalse(page.steps.isEmpty, page.title)
            if let more = page.more { XCTAssertNotNil(HelpCatalog.target(more), "\(page.title): \(more)") }
        }
    }

    func testOpensOnceForEachEdition() {
        let name = "whatsnew-" + UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(WhatsNewGuide.isDue(defaults))
        WhatsNewGuide.markSeen(defaults)
        XCTAssertFalse(WhatsNewGuide.isDue(defaults))
        defaults.set("1.97", forKey: WhatsNewGuide.seenKey)
        XCTAssertTrue(WhatsNewGuide.isDue(defaults))
    }

    /// The guide is drawn over the How to card, so opening the card closes it.
    func testMakesWayForTheHowToCard() {
        let model = AppModel.shared
        defer { model.showHelp = false; model.showWhatsNew = false }
        model.showWhatsNew = true
        model.showHelp = true
        XCTAssertFalse(model.showWhatsNew)
    }
}
