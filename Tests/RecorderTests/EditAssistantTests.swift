import Document
import Editing
@testable import Recorder
@testable import Transcription
import XCTest

@MainActor
final class EditAssistantTests: XCTestCase {
    func testRejectAndApprovePersistAndOnlyApprovalEditsTheTake() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("edit-assistant-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let movie = try await DrawnTakes.make(folder, 57, title: "Assistant", wide: true, seconds: 4)
        let wav = movie.deletingPathExtension().appendingPathExtension("WAV")
        let transcript = Transcript.cache(for: wav)
        defer { try? FileManager.default.removeItem(at: transcript) }
        let edit = EditorModel(await TakeLibrary.item(movie))
        defer { edit.close() }
        for _ in 0..<200 where !edit.isSettled || edit.said.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(edit.isSettled)
        let picked = Array(edit.said.prefix(2))
        XCTAssertEqual(picked.count, 2)
        let first = try XCTUnwrap(picked.first)
        let action = EditAssistant.Action(kind: .cut, first: 1, last: 2, value: "")
        let reject = EditAssistant.Proposal(action: action, label: "First proposal", words: picked)
        let stale = EditAssistant.Proposal(action: action, label: "Stale proposal",
                                           words: [Word(text: "Old transcript", start: first.start, end: first.end)] + picked.dropFirst())
        let approve = EditAssistant.Proposal(action: action, label: "New proposal", words: picked)
        let turn = EditAssistant.Turn(request: "Cut the first two words", answer: "Try this cut.",
                                      proposals: [reject, stale, approve])
        let file = folder.appendingPathComponent("chat.json")
        try JSONEncoder().encode([turn]).write(to: file)
        let chat = EditAssistant(file: file)
        let before = edit.timeline

        chat.decide(reject.id, .rejected)
        chat.approve(reject, in: edit, library: nil)
        XCTAssertEqual(edit.timeline, before)
        chat.approve(stale, in: edit, library: nil)
        XCTAssertEqual(edit.timeline, before)
        XCTAssertNotNil(chat.problem)

        chat.approve(approve, in: edit, library: nil)
        XCTAssertTrue(edit.timeline.isCut(first))
        XCTAssertEqual(edit.undo(), "Cut Words")
        XCTAssertEqual(edit.timeline, before)

        let reopened = EditAssistant(file: file)
        XCTAssertEqual(reopened.turns.first?.request, turn.request)
        XCTAssertEqual(reopened.turns.first?.answer, turn.answer)
        XCTAssertEqual(reopened.turns.first?.proposals.map(\.state), [.rejected, .pending, .approved])
    }

    func testCompactContextKeepsRecentDecisionsAndRecallsRelevantEarlierTurns() {
        let earlier = EditAssistant.Turn(request: "Keep the window-light example", answer: "I will keep the example.")
        let unrelated = EditAssistant.Turn(request: "Compare crop sizes", answer: "A wider crop gives more room.")
        let rejected = EditAssistant.Proposal(action: .init(kind: .color, first: 0, last: 0, value: "moody"),
                                              label: "Apply Moody blue", words: [], state: .rejected)
        let longText = String(repeating: "long reply ", count: 120)
        let recent = (1...5).map { number in
            EditAssistant.Turn(request: "Follow-up \(number)", answer: longText, proposals: [rejected])
        }
        let history = [earlier, unrelated] + recent

        let context = EditAssistant.compact(history, for: "Keep the window example")

        XCTAssertEqual(context.map(\.request), [earlier.request] + recent.map(\.request))
        XCTAssertEqual(context.last?.answer.count, 900)
        XCTAssertEqual(context.last?.decisions, ["rejected: Apply Moody blue"])
        XCTAssertEqual(history.count, 7)
        XCTAssertEqual(history.last?.answer, longText)
    }
}
