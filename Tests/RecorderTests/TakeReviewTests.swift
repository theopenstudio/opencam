import Agents
import AVFoundation
import Document
@testable import Recorder
import XCTest

@MainActor
final class TakeReviewTests: XCTestCase {
    func testGroupsAcrossCalendarBoundaries() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10))!
        let dates = [0, 1, 2, 6, 7, 45].map { calendar.date(byAdding: .day, value: -$0, to: now)! }
        let sections = ShootGroup.sections(dates, now: now, calendar: calendar, date: { $0 })
        XCTAssertEqual(sections.map(\.items.count), [1, 1, 1, 1, 2])
        XCTAssertEqual(sections.map(\.id).prefix(2), ["Today", "Yesterday"])
        XCTAssertEqual(sections.last?.id, "Older")
        XCTAssertEqual(sections.flatMap(\.items), dates)
    }

    func testReviewAndPreview() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = try await DrawnTakes.make(dir, 1, title: "Review", wide: true, seconds: 5)
        let original = try Data(contentsOf: movie)
        let library = TakeLibrary(root: dir)
        var take = await TakeLibrary.item(movie)
        XCTAssertEqual(take.stage, .recorded)
        take.editedAt = Date()
        XCTAssertEqual(take.stage, .editing)
        let excerpt = await TakeExcerpt.shared.read(movie, wav: take.wav)
        XCTAssertTrue(excerpt?.contains("camera") == true)
        XCTAssertNil(TakeExcerpt.sentence("   "))
        try Meeting.change(movie) { $0.summary = "Hello. Turn the desk toward the window for softer shadows." }
        let saved = await TakeExcerpt.shared.read(movie, wav: nil)
        XCTAssertEqual(saved, "Turn the desk toward the window for softer shadows")
        try library.review([take]) {
            $0.plan = .noEdit
            $0.rating = .pass
            $0.toggleTag("Test", add: true)
            $0.toggleTag("test", add: true)
        }
        take = await TakeLibrary.item(movie)
        XCTAssertEqual(take.stage, .noEdit)
        XCTAssertEqual(take.progress.tags, ["test"])
        XCTAssertTrue(WorkflowScope.passes.keeps(take.stage, rating: take.progress.rating))
        try library.review([take]) { $0.plan = nil; $0.rating = nil; $0.toggleTag("test", add: false) }
        XCTAssertEqual(try TakeProgress.load(for: movie), TakeProgress())

        let first = HoverPlayback(), second = HoverPlayback()
        defer { first.stop(); second.stop() }
        first.move(movie, fraction: 0)
        XCTAssertNil(first.player)
        second.move(movie, fraction: 0)
        for _ in 0..<100 where second.player?.currentItem?.status != .readyToPlay { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertNil(first.player)
        let player = try XCTUnwrap(second.player)
        XCTAssertTrue(player.isMuted)
        XCTAssertEqual(player.volume, 0)
        second.move(movie, fraction: 0.6)
        for _ in 0..<50 where abs(player.currentTime().seconds - 3) > 0.2 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(player.currentTime().seconds, 3, accuracy: 0.2)
        first.move(movie, fraction: 0)
        XCTAssertNil(second.player)
        XCTAssertNil(player.currentItem)
        first.stop()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(first.player)
        XCTAssertEqual(try Data(contentsOf: movie), original)
    }
}
