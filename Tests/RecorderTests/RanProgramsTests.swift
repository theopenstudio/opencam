import XCTest

final class RanProgramsTests: XCTestCase {
    func testAFolderStaysForAnHour() throws {
        let fm = FileManager.default, all = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: all) }
        let first = try RanPrograms.folder(in: all)
        let second = try RanPrograms.folder(in: all, now: Date().addingTimeInterval(3000))
        XCTAssertTrue(fm.fileExists(atPath: first.path))
        let third = try RanPrograms.folder(in: all, now: Date().addingTimeInterval(4000))
        XCTAssertFalse(fm.fileExists(atPath: first.path) || fm.fileExists(atPath: second.path))
        XCTAssertTrue(fm.fileExists(atPath: third.path))
    }
}
