import Agents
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

    /// A test copy opens beside OpenCam. Two of the same app still don't.
    func testATestCopyIsAnotherApp() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let real = OnlyOne.file(for: "local.recorder", in: folder), copy = OnlyOne.file(for: "local.recorder.podcast-test", in: folder)
        XCTAssertEqual(real.lastPathComponent, "open.lock", "Older versions lock this one")
        let one = try XCTUnwrap(OnlyOne.lock(real)), two = try XCTUnwrap(OnlyOne.lock(copy), "The test copy was stopped by OpenCam")
        defer { close(one); close(two) }
        XCTAssertGreaterThanOrEqual(two, 0)
        XCTAssertNil(OnlyOne.lock(real), "A second OpenCam opened")
        XCTAssertNil(OnlyOne.lock(OnlyOne.file(for: "local.recorder.podcast-test", in: folder)), "A second test copy opened")
    }

    /// What Claude sends to OpenCam is never picked up by a test copy.
    func testATestCopyHasItsOwnAgentsFolder() {
        XCTAssertEqual(AgentNote.folder(for: "local.recorder").lastPathComponent, "Agents")
        XCTAssertEqual(AgentNote.folder(for: nil).lastPathComponent, "Agents")
        XCTAssertEqual(AgentNote.folder(for: "local.recorder.podcast-test").lastPathComponent, "Agents-podcast-test")
    }

    func testAFolderItCantUseDoesNotKeepItShut() {
        XCTAssertEqual(OnlyOne.lock(URL(fileURLWithPath: "/dev/null/open.lock")), -1)
    }
}
