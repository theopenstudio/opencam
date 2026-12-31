import Assist
import Document
import Editing
@testable import Recorder
import XCTest

@MainActor
final class OverlayConversationTests: XCTestCase {
    private func populate(_ review: OverlaySuggestions) async {
        let pass = OverlayPass([Word(text: "Acme", start: 1, end: 2), Word(text: "Sky", start: 4, end: 5)],
                               in: Timeline(), length: 10)
        review.start(pass) {
            .init(run: { _, _, _ in
                Data(#"{"notes":[{"index":0,"type":"logo","text":"Acme logo","duration":2},{"index":1,"type":"graphic","text":"Blue sky","duration":3}]}"#.utf8)
            }, skill: "")
        }
        await review.task?.value
        for draft in review.drafts { review.approve(draft.id) }
        XCTAssertEqual(review.approved.count, 2)
    }

    func testSelectionLimitsChangesAndChatKeepsContext() async throws {
        let review = OverlaySuggestions()
        await populate(review)
        review.selection = [try XCTUnwrap(review.drafts.last?.id)]
        review.style.logos = "Official only"
        review.request = "Use a photo for the second one"
        review.send {
            .init(run: { _, input, schema in
                XCTAssertFalse(input.contains("Acme logo"))
                XCTAssertTrue(input.contains("Blue sky"))
                XCTAssertTrue(input.contains("Official only"))
                _ = try JSONSerialization.jsonObject(with: Data(schema.utf8))
                return Data(#"{"answer":"Changed the sky.","changes":[{"number":2,"type":"broll","text":"Show actual clouds"}]}"#.utf8)
            }, skill: "")
        }
        await review.task?.value
        XCTAssertEqual(review.approved.map(\.text), ["Acme logo"])
        XCTAssertEqual(review.drafts.last?.note.text, "Show actual clouds")
        XCTAssertEqual(review.drafts.last?.note.tag, .broll)
        review.request = "Why?"
        review.send {
            .init(run: { _, input, _ in
                XCTAssertTrue(input.contains("Changed the sky."))
                return Data(#"{"answer":"More natural.","changes":[]}"#.utf8)
            }, skill: "")
        }
        await review.task?.value
        XCTAssertEqual(review.turns.count, 2)
        review.clearChat()
        XCTAssertTrue(review.turns.isEmpty)
    }

    func testRejectOffScopeAndLateChangesAtomically() async throws {
        let review = OverlaySuggestions()
        await populate(review)
        let id = try XCTUnwrap(review.drafts.first?.id)
        review.selection = [id]
        review.request = "Change the first logo"
        review.send {
            .init(run: { _, _, _ in
                Data(#"{"answer":"Both.","changes":[{"number":1,"type":"logo","text":"A"},{"number":2,"type":"logo","text":"B"}]}"#.utf8)
            }, skill: "")
        }
        await review.task?.value
        XCTAssertEqual(review.approved.map(\.text), ["Acme logo", "Blue sky"])
        review.send {
            .init(run: { _, _, _ in
                await MainActor.run { review.change(id, to: "My edit") }
                return Data(#"{"answer":"New.","changes":[{"number":1,"type":"logo","text":"Late reply"}]}"#.utf8)
            }, skill: "")
        }
        await review.task?.value
        XCTAssertEqual(review.drafts.first?.note.text, "My edit")
        XCTAssertTrue(review.turns.isEmpty)
    }

    func testReopenVersionAndCutInvalidation() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("test.mov")
        let review = OverlaySuggestions(), kept = Timeline().kept(in: 10)
        review.open(movie: movie, version: nil, kept: kept, defaults: defaults)
        review.direction = "Bright"
        review.style.type = "Green"
        await populate(review)
        review.request = "What do you think?"
        review.send { .init(run: { _, _, _ in Data(#"{"answer":"It works.","changes":[]}"#.utf8) }, skill: "") }
        await review.task?.value
        let version = UUID()
        review.newVersion(movie: movie, id: version)
        review.remove([try XCTUnwrap(review.drafts.first?.id)])
        review.close()
        let working = OverlaySuggestions()
        working.open(movie: movie, version: nil, kept: kept, defaults: defaults)
        XCTAssertEqual(working.approved.count, 2)
        XCTAssertEqual(working.style.type, "Green")
        XCTAssertEqual(working.direction, "Bright")
        XCTAssertEqual(working.turns.first?.answer, "It works.")
        let reopened = OverlaySuggestions()
        reopened.open(movie: movie, version: version, kept: [.init(start: 0, end: 3)], defaults: defaults)
        XCTAssertEqual(reopened.drafts.count, 1)
        XCTAssertEqual(reopened.drafts.first?.number, 2)
        XCTAssertEqual(reopened.drafts.first?.valid, false)
        XCTAssertTrue(reopened.approved.isEmpty)
    }

    func testFutureReviewIsNeverReplaced() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("test.mov")
        let file = OverlaySuggestions.reviewFile(movie, version: nil)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let unknown = Data(#"{"schema":999}"#.utf8)
        try unknown.write(to: file)
        let review = OverlaySuggestions()
        review.open(movie: movie, version: nil, kept: [], defaults: NoteKitStore.shared.defaults)
        review.direction = "New text"
        review.close()
        XCTAssertFalse(review.saveProblem.isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), unknown)
    }
}
