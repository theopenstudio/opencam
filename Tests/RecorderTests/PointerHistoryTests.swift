import AppKit
import XCTest
@testable import Document
@testable import Recorder

@MainActor final class PointerHistoryTests: XCTestCase {
    func testWindowAndAppTakePriorityOverDisplay() {
        let sources: [PointerHistory.Source] = [
            .init(screen: 0, display: 42),
            .init(screen: 1, windows: [18]),
            .init(screen: 2, processes: [55])
        ]
        XCTAssertEqual(PointerHistory.screen(in: sources, display: 42, window: (18, 55)), 1)
        XCTAssertEqual(PointerHistory.screen(in: sources, display: 42, window: (19, 55)), 2)
        XCTAssertEqual(PointerHistory.screen(in: sources, display: 42, window: (19, 56)), 0)
        XCTAssertNil(PointerHistory.screen(in: sources, display: 43, window: (19, 56)))
    }

    func testOnlySourceChangesAreKeptInTakeTime() {
        let history = PointerHistory()
        history.note(nil, at: 0)
        history.note(1, at: 1)
        history.note(1, at: 2)
        history.note(0, at: 3)
        history.note(2, at: 2)
        history.note(2, at: 3)
        history.note(nil, at: 5)
        history.note(1, at: 6)
        history.finish(at: 6)
        XCTAssertEqual(history.changes, [
            .init(at: 1, screen: 1), .init(at: 3, screen: 2), .init(at: 5, screen: nil)
        ])
    }

    func testSceneMetadataRoundTripsAndOldFilesStillDecode() throws {
        let old = SceneFile()
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        XCTAssertNil(try decoder.decode(SceneFile.self, from: encoder.encode(old)).pointerHistory)
        var current = old
        current.pointerHistory = [.init(at: 0.25, screen: 2), .init(at: 1, screen: nil)]
        let bytes = try encoder.encode(current)
        XCTAssertEqual(try decoder.decode(SceneFile.self, from: bytes), current)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let history = try XCTUnwrap(object["pointerHistory"] as? [[String: Any]])
        XCTAssertEqual(Set(history[0].keys), ["at", "screen"])
        XCTAssertEqual(Set(history[1].keys), ["at"])
    }
}
