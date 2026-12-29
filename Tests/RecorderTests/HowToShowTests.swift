import AppKit
import SwiftUI
import XCTest
@testable import Recorder

/// The moving pictures under the mouse: when they come and go, where, and that nothing is left running. No window is shown.
@MainActor
final class HowToShowTests: XCTestCase {
    private var how: HowToShow!

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        how = HowToShow()
        how.delay = 0.05
        how.inFront = { _ in true }
    }

    override func tearDown() async throws {
        for kind in ShowKind.allCases { how.leave(kind) }
        how = nil
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(200)) }

    func testItComesAfterTheMouseRestsAndGoesAtOnce() async throws {
        XCTAssertEqual(HowToShow().delay, 0.5)
        how.rest(.record) { nil }
        XCTAssertNil(how.shown, "Not at once")
        XCTAssertTrue(how.isWaiting && how.isWatching)
        try await settle()
        XCTAssertEqual(how.shown, .record)
        XCTAssertFalse(how.isWaiting)
        how.leave(.record)
        XCTAssertNil(how.shown)
        XCTAssertFalse(how.isWaiting || how.isWatching, "Nothing is left")
    }

    func testLeavingBeforeItComesLeavesNothing() async throws {
        how.rest(.stream) { nil }
        how.leave(.stream)
        XCTAssertFalse(how.isWaiting || how.isWatching)
        try await settle()
        XCTAssertNil(how.shown)
    }

    func testAClickOrAKeyPutsItAwayUntilTheMouseLeft() async throws {
        how.rest(.camera) { nil }
        try await settle()
        how.dismiss()
        XCTAssertNil(how.shown)
        XCTAssertFalse(how.isWaiting || how.isWatching)
        how.rest(.camera) { nil }
        XCTAssertFalse(how.isWaiting, "Moving on the button that was clicked brings nothing")
        how.leave(.camera)
        how.rest(.camera) { nil }
        try await settle()
        XCTAssertEqual(how.shown, .camera)
    }

    func testTheNextButtonTakesOver() async throws {
        how.rest(.camera) { nil }
        try await settle()
        how.rest(.mic) { nil }
        XCTAssertNil(how.shown)
        how.leave(.camera)
        try await settle()
        XCTAssertEqual(how.shown, .mic)
    }

    func testNothingWhenTheWindowIsNotInFront() async throws {
        how.inFront = { _ in false }
        how.rest(.record) { nil }
        try await settle()
        XCTAssertNil(how.shown)
        XCTAssertFalse(how.isWaiting || how.isWatching)
    }

    func testItStaysOnTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900), card = CGSize(width: 260, height: 220)
        let under = HowToShow.place(card, by: CGRect(x: 600, y: 700, width: 100, height: 30), on: screen)
        XCTAssertEqual(under, CGPoint(x: 520, y: 472))
        let above = HowToShow.place(card, by: CGRect(x: 600, y: 100, width: 100, height: 30), on: screen)
        XCTAssertEqual(above.y, 138)
        for x in [0.0, 1400] {
            let at = HowToShow.place(card, by: CGRect(x: x, y: 700, width: 40, height: 30), on: screen)
            XCTAssertTrue(screen.contains(CGRect(origin: at, size: card)), "\(at)")
        }
    }

    func testEveryButtonHasItsWords() {
        for kind in ShowKind.allCases {
            XCTAssertFalse(kind.line.isEmpty, kind.rawValue)
            XCTAssertNil(kind.line.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2013}\u{2014};")), kind.line)
            XCTAssertNotNil(HelpCatalog.target(kind.entry), kind.entry)
            XCTAssertTrue((5...6).contains(kind.seconds))
            let card = NSHostingController(rootView: ShowCard(kind: kind, moment: kind.still)).sizeThatFits(in: NSSize(width: 1000, height: 1000))
            XCTAssertEqual(card.width, 260, accuracy: 1)
        }
    }

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["START_SHOTS"] else { throw XCTSkip("no START_SHOTS") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for kind in ShowKind.allCases {
            let row = HStack(alignment: .top, spacing: 10) {
                ForEach([0.05, 0.3, 0.55, 0.82], id: \.self) { ShowCard(kind: kind, moment: $0) }
            }
            .padding(10).background(Color(hex: 0x3b4654))
            try await StartShots.save(row, nil, "tip-\(kind.rawValue)", out)
        }
    }
}
