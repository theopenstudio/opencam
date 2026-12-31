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

    func testOrganizeSeparateRecordings() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = TakeLibrary(root: dir)
        var originals: [TakeItem] = []
        for n in 0...2 {
            let movie = dir.appendingPathComponent("REC_\(n).mov")
            try Data("Recording \(n)".utf8).write(to: movie)
            let edit = Edit(title: "Original \(n)")
            try edit.save(for: movie)
            _ = try FilmVersions.save(edit, name: "First cut", for: movie)
            originals.append(await TakeLibrary.item(movie))
        }
        let drag = TakeOrganizer()
        drag.capture(originals[0], selection: Array(originals.prefix(2)))
        XCTAssertEqual(drag.dragging.count, 2)
        drag.cancel()
        XCTAssertTrue(drag.dragging.isEmpty)
        drag.capture(originals[0], selection: [])
        drag.pair(with: originals[0])
        XCTAssertNil(drag.naming)
        drag.capture(originals[0], selection: [])
        drag.pair(with: originals[1])
        XCTAssertEqual(drag.naming, .project)
        XCTAssertEqual(drag.pending.map(\.id), originals.prefix(2).map(\.id))
        let stack = TakeProgress.Stack(id: UUID(), title: "Alternates")
        try library.review(drag.pending) { $0.stack = stack }
        try library.review([originals[2]]) { $0.pinned = true }
        var after: [TakeItem] = []
        for (i, item) in originals.enumerated() {
            let reopened = await TakeLibrary.item(item.movie)
            XCTAssertEqual(reopened.title, item.title)
            XCTAssertEqual(reopened.versions, 1)
            XCTAssertEqual(try Data(contentsOf: item.movie), Data("Recording \(i)".utf8))
            after.append(reopened)
        }
        let groups = ShootGroup.organized(after, by: { $0.progress }, date: { $0.date })
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.first?.id, "Pinned")
        XCTAssertEqual(groups.last?.title, "Alternates")
        XCTAssertEqual(groups.last?.items.map(\.id), drag.pending.map(\.id))
        try library.review(after) { $0.pinned = nil; $0.stack = nil }
        for item in originals {
            let restored = await TakeLibrary.item(item.movie)
            XCTAssertEqual(restored, item)
        }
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
