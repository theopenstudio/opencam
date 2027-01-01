import Foundation
import XCTest

final class FeedbackTests: XCTestCase {
    private let fm = FileManager.default

    private var script: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("scripts/feedback.py")
    }

    private func run(_ data: Data?, options: [String] = []) throws -> (Int32, String, String) {
        let folder = fm.temporaryDirectory.appendingPathComponent("feedback-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let library = folder.appendingPathComponent("Feedback.json")
        if let data { try data.write(to: library) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [script.path, "--json", "--library", library.path] + options
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        let output = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let errors = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (process.terminationStatus, output, errors)
    }

    func testMissingFileReturnsEmptyArray() throws {
        let (status, output, error) = try run(nil)
        XCTAssertEqual(status, 0, error)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[String: String]], [])
    }

    func testOnlyWhitelistedFieldsAreReturnedAndDatesAreUTCSeconds() throws {
        let fixture = #"[{"id":"one","date":"2026-12-31T18:30:45.987-05:00","version":"1.2.3","category":"Idea","text":"Keep this note","private":"DICTATION MUST NOT APPEAR"}]"#
        let (status, output, error) = try run(Data(fixture.utf8))
        XCTAssertEqual(status, 0, error)
        XCTAssertFalse(output.contains("DICTATION"))
        let values = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[String: String]])
        XCTAssertEqual(values, [["id": "one", "date": "2026-12-31T23:30:45Z", "version": "1.2.3", "category": "Idea", "text": "Keep this note"]])
    }

    func testDaysFiltersAndNewestComesFirst() throws {
        let formatter = ISO8601DateFormatter()
        let now = Date()
        let old = formatter.string(from: now.addingTimeInterval(-30 * 24 * 60 * 60))
        let recent = formatter.string(from: now.addingTimeInterval(-24 * 60 * 60))
        let newest = formatter.string(from: now)
        let fixture = try JSONSerialization.data(withJSONObject: [
            ["id": "old", "date": old, "version": "1", "category": "Idea", "text": "old"],
            ["id": "recent", "date": recent, "version": "2", "category": "Bug", "text": "recent"],
            ["id": "newest", "date": newest, "version": "3", "category": "Idea", "text": "newest"],
        ])
        let (status, output, error) = try run(fixture, options: ["--days", "7"])
        XCTAssertEqual(status, 0, error)
        let values = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[String: String]])
        XCTAssertEqual(values.compactMap { $0["id"] }, ["newest", "recent"])
    }

    func testMalformedFileFailsClearly() throws {
        let (status, _, error) = try run(Data("not json".utf8))
        XCTAssertNotEqual(status, 0)
        XCTAssertTrue(error.contains("feedback:"))
    }

    func testMalformedRecordFailsInsteadOfLeakingPartialData() throws {
        let fixture = #"[{"id":"one","date":"2026-12-31T00:00:00Z","version":"1","category":"Idea","text":4}]"#
        let (status, _, error) = try run(Data(fixture.utf8))
        XCTAssertNotEqual(status, 0)
        XCTAssertTrue(error.contains("feedback:"))
    }
}
