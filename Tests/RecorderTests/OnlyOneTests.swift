@testable import Recorder
import XCTest

final class OnlyOneTests: XCTestCase {
    func testOneAtATime() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Not there yet/open.lock")
        let first = try XCTUnwrap(OnlyOne.lock(file))
        XCTAssertGreaterThanOrEqual(first, 0)
        XCTAssertNil(OnlyOne.lock(file), "A second one opened")
        close(first)
        let next = try XCTUnwrap(OnlyOne.lock(file), "It stays locked after the first one ends")
        XCTAssertGreaterThanOrEqual(next, 0)
        close(next)
    }

    func testAFolderItCantUseDoesNotKeepItShut() {
        XCTAssertEqual(OnlyOne.lock(URL(fileURLWithPath: "/dev/null/open.lock")), -1)
    }
}
