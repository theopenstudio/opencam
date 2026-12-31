import Agents
import AVFoundation
import Document
@testable import Recorder
import XCTest

@MainActor
final class TakeReviewTests: XCTestCase {
    func testRowNavigationAcrossShortSections() {
        let groups = [ShootGroup(id: "Pinned", items: [0]), ShootGroup(id: "Today", items: [1, 2, 3, 4, 5])]
        func move(_ start: Int, _ delta: Int) -> Int? {
            ShootGroup.adjacentRow(from: start, by: delta, columns: 4, groups: groups)
        }
        XCTAssertNil(move(0, -4))
        XCTAssertEqual(move(0, 4), 1)
        XCTAssertEqual(move(3, -4), 0)
        XCTAssertEqual(move(4, 4), 5)
        XCTAssertEqual(move(5, -4), 1)
        XCTAssertNil(move(5, 4))
    }

    func testTopicSummarySkipsUnrelatedIntro() throws {
        let text = """
        [00:00] Ariel: Welcome everyone to another recording in my studio.
        [00:05] Guest: Battery storage reduces peak demand.
        [00:12] Ariel: Solar panels charge the battery during daylight.
        """
        let excerpt = try XCTUnwrap(TakeExcerpt.summary(text))
        XCTAssertEqual(excerpt, "Battery storage reduces peak demand. Solar panels charge the battery during daylight")
        XCTAssertNil(TakeExcerpt.summary("   "))
    }

    func testRawPreviewRequiresKnownUnmaskedPicture() {
        XCTAssertTrue(TakeLibrary.protectedPicture(nil))
        XCTAssertFalse(TakeLibrary.protectedPicture(Edit()))
        var timeline = Timeline()
        timeline.blurs = [.init(.box, box: .init(x: 0, y: 0, width: 0.3, height: 0.2), from: 0, to: 3)]
        XCTAssertTrue(TakeLibrary.protectedPicture(Edit(timeline: timeline)))
        timeline.blurs = []
        timeline.dark = [.init(start: 1, end: 2)]
        XCTAssertTrue(TakeLibrary.protectedPicture(Edit(timeline: timeline)))
    }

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
