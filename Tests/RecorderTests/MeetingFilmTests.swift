import Agents
import SwiftUI
import XCTest
@testable import Recorder

@MainActor final class MeetingFilmTests: XCTestCase {
    func testMeetingFilm() async throws {
        guard let path = ProcessInfo.processInfo.environment["MEETING_SHOTS"] else { throw XCTSkip("Set MEETING_SHOTS to draw the meeting") }
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: path), movie = root.appendingPathComponent("Garden plan.mov")
        let suite = UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try Data().write(to: movie)
        try Data().write(to: root.appendingPathComponent("Garden plan.WAV"))
        let book = MeetingBook(TranscriptMaker())
        book.source.defaults = defaults
        book.source.connected = { [] }
        let take = TakeItem(name: "Garden plan", movie: movie, title: "Garden plan", date: Date(timeIntervalSince1970: 1798650000),
                            length: 187, bytes: 0, width: 1280, height: 720, marks: [], cuts: 0, stars: 0)
        book.update(movie) {
            $0.participants = ["Alex", "Sam"]
            $0.status = "Ready"
            $0.pending = false
            $0.provider = "Ollama"
            $0.summary = "Alex and Sam chose the sunny corner for the herb garden.\n\nSam will bring basil on Saturday. Alex will mark out the beds."
            $0.transcript = "[00:12] Alex: Let's put the herbs in the sunny corner.\n\n[00:18] Sam: Great. I'll bring basil on Saturday.\n\n[00:22] Alex: I'll mark out the beds."
        }
        for (index, pair) in [("Summary", "Open Meetings after recording to find your summary."),
                              ("Transcript", "Choose Transcript to see who said what."),
                              ("Notes", "Write your own notes and click Save notes."),
                              ("Files", "Click a file to reveal the original in Finder.")].enumerated() {
            if pair.0 == "Notes" { book.update(movie) { $0.notes = "Bring a tape measure and two bags of compost." } }
            let record = try XCTUnwrap(Meeting.read(movie))
            XCTAssertEqual(record, book[movie])
            let page = MeetingPage(book: book, take: take, record: record, open: {}, tab: pair.0)
            let content = VStack(alignment: .leading, spacing: 20) {
                RoomTitle("Meetings")
                page
                Text(pair.1).font(.system(size: 23, weight: .semibold)).frame(maxWidth: .infinity)
            }.padding(40).frame(width: 1280, height: 720)
                .background(LinearGradient(colors: [Color(hex: 0x224c77), Color(hex: 0x483c57)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .environment(\.colorScheme, .dark).defaultAppStorage(defaults)
            let host = NSHostingView(rootView: content)
            host.frame = CGRect(x: 0, y: 0, width: 1280, height: 720)
            host.appearance = NSAppearance(named: .darkAqua)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: root.appendingPathComponent("frame\(index).png"))
        }
        XCTAssertEqual(Meeting.assets(movie).count, 2)
    }
}
