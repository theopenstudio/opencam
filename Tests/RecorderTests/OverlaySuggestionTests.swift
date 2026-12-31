@testable import Agents
import Assist
import Combine
import Document
import Editing
import Jobs
@testable import Recorder
import XCTest

final class OverlaySuggestionTests: XCTestCase {
    private static let reply = Data(#"{"notes":[{"index":0,"type":"logo","text":"Show the Acme logo","duration":4}]}"#.utf8)
    private var pass: OverlayPass {
        OverlayPass([Word(text: "Acme", start: 1, end: 2), Word(text: "again", start: 90, end: 91)], in: Timeline(), length: 96)
    }

    func testOnlyKeptMainSpeechAndPersonalGuidanceReachReader() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let skill = folder.appendingPathComponent("Video/overlay-plan")
        try FileManager.default.createDirectory(at: skill, withIntermediateDirectories: true)
        try Data("Use clean lines".utf8).write(to: skill.appendingPathComponent("SKILL.md"))
        var t = Timeline()
        t.cuts = [.init(start: 3, end: 10, why: "Cut")]
        let pass = OverlayPass([Word(text: "Acme", start: 1, end: 2), Word(text: "private", start: 5, end: 6),
                                Word(text: "insert", start: 12, end: 13, cut: UUID())], in: t, length: 20)
        let reader = OverlayPass.Reader(run: { system, input, schema in
            XCTAssertTrue(system.contains("logos"))
            XCTAssertTrue(input.contains("Use clean lines"))
            XCTAssertTrue(input.contains("Go bold"))
            XCTAssertTrue(input.contains("Acme"))
            XCTAssertFalse(input.contains("private"))
            XCTAssertFalse(input.contains("insert"))
            _ = try JSONSerialization.jsonObject(with: Data(schema.utf8))
            return Self.reply
        }, skill: OverlayPass.Reader.guidance(in: folder))
        let notes = try await reader.suggest(XCTUnwrap(pass.batches.first), direction: "Go bold")
        XCTAssertEqual(notes.first?.tag, .logo)
        XCTAssertEqual(notes.first?.start, 1)
        XCTAssertEqual(notes.first?.end, 3)
    }

    @MainActor func testProgressEditingPartialFailureRetryAndReject() async throws {
        let review = OverlaySuggestions()
        review.start(pass) {
            .init(run: { _, input, _ in
                if input.contains("again") {
                    await MainActor.run {
                        XCTAssertTrue(review.running)
                        XCTAssertEqual(review.drafts.count, 1)
                        if let id = review.drafts.first?.id {
                            review.approve(id)
                            review.change(id, to: "Keep this edit")
                            XCTAssertTrue(review.approved.isEmpty)
                            review.approve(id)
                        }
                    }
                    return Data(#"{"notes":[{"index":8,"type":"logo","text":"invalid","duration":3}]}"#.utf8)
                }
                return Self.reply
            }, skill: "")
        }
        await review.task?.value
        XCTAssertTrue(review.retry)
        XCTAssertEqual(review.approved.map(\.text), ["Keep this edit"])
        review.start { .init(run: { _, input, _ in
            XCTAssertTrue(input.contains("again"))
            return Self.reply
        }, skill: "") }
        await review.task?.value
        XCTAssertFalse(review.retry)
        XCTAssertEqual(review.drafts.map(\.note.start), [1, 90])
        review.remove([try XCTUnwrap(review.drafts.last?.id)])
        XCTAssertEqual(review.drafts.map(\.note.text), ["Keep this edit"])
        review.invalidate()
        XCTAssertTrue(review.approved.isEmpty)
        XCTAssertEqual(review.drafts.first?.note.text, "Keep this edit")
        let id = try XCTUnwrap(review.drafts.first?.id)
        review.approve(id)
        XCTAssertTrue(review.approved.isEmpty)
        review.invalidate(kept: [.init(start: 0, end: 10)])
        review.approve(id)
        XCTAssertEqual(review.approved.map(\.id), [id])
    }

    @MainActor func testLateReplyAfterCancellationOrCutIsIgnored() async {
        for changed in [false, true] {
            let review = OverlaySuggestions()
            let session = review.session
            review.start(pass) {
                .init(run: { _, _, _ in
                    await MainActor.run {
                        if changed { review.invalidate() } else { review.cancel() }
                    }
                    return Self.reply
                }, skill: "")
            }
            await review.task?.value
            XCTAssertFalse(review.running)
            XCTAssertTrue(review.drafts.isEmpty)
            XCTAssertEqual(review.retry, !changed)
            XCTAssertEqual(review.session != session, changed)
        }
    }

    @MainActor func testApprovalPublishesAndBulkApprovalSkipsIneligibleDrafts() async throws {
        let review = OverlaySuggestions()
        let words = [Word(text: "Acme", start: 1, end: 2), Word(text: "Sky", start: 12, end: 13),
                     Word(text: "Sun", start: 24, end: 25)]
        review.start(OverlayPass(words, in: Timeline(), length: 30)) {
            .init(run: { _, _, _ in
                Data("""
                {"notes":[
                    {"index":0,"type":"logo","text":"Show Acme","duration":2},
                    {"index":1,"type":"headline","text":"Show Sky","duration":2},
                    {"index":2,"type":"graphic","text":"Show the sun","duration":2}
                ]}
                """.utf8)
            }, skill: "")
        }
        await review.task?.value
        let ids = review.drafts.map(\.id)
        XCTAssertEqual(ids.count, 3)
        let first = try XCTUnwrap(ids.first), second = try XCTUnwrap(ids.dropFirst().first)
        review.invalidate(kept: [.init(start: 0, end: 20)])
        review.change(second, to: " ")
        review.selection = [second]
        var publishedApprovals: [[UUID]] = []
        let updates = review.$drafts.sink { drafts in
            publishedApprovals.append(drafts.filter(\.approved).map(\.id))
        }
        defer { updates.cancel() }

        XCTAssertTrue(review.canApproveAll)
        review.approve(first)
        XCTAssertEqual(review.approved.map(\.id), [first])
        review.approve(first)
        XCTAssertTrue(review.approved.isEmpty)
        review.approveAll()
        XCTAssertEqual(review.approved.map(\.id), [first])
        XCTAssertFalse(review.canApproveAll)
        review.approveAll()
        XCTAssertEqual(publishedApprovals, [[], [first], [], [first]])
        XCTAssertEqual(review.selection, [second])

        review.change(second, to: "Show Sky")
        XCTAssertTrue(review.canApproveAll)
        review.approveAll()
        XCTAssertEqual(review.approved.map(\.id), [first, second])
        XCTAssertEqual(publishedApprovals.last, [first, second])
    }

    func testApprovedBriefAndJobHideOtherNotesWithoutChangingManualBrief() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let movie = root.appendingPathComponent("take.mov")
        var t = Timeline(), kit = NoteKit.standard
        kit.template = "Private template"
        t.notes = [Note("Private manual", start: 0, x: 0, y: 0)]
        t.generalNotes = "Private whole"
        let approved = Note("Use Acme", tag: .logo, start: 1, end: 2, x: 0, y: 0)
        let brief = OverlayBrief(t, take: movie, kit: kit, length: 5, suggestions: (UUID(), [approved]))
        XCTAssertEqual(brief.items.map(\.id), [approved.id])
        XCTAssertEqual(brief.overlays.notes.map(\.id), [approved.id.uuidString])
        XCTAssertFalse(brief.overlays.whole)
        XCTAssertFalse(brief.sentence.contains("Private"))
        let manual = OverlayBrief(t, take: movie, kit: kit, length: 5)
        XCTAssertTrue(manual.sentence.contains("Private manual"))
        XCTAssertTrue(manual.sentence.contains("Private whole"))
        let store = JobStore(root: root)
        let project = root.appendingPathComponent("Test.ftc")
        try Package.create(project)
        let job = try store.make(Job(sentence: brief.sentence), in: project)
        let server = AgentServer(library: { AgentLibrary(root: root) }, folder: root, mayCut: { false },
                                 desk: { JobDesk(store: store, mine: job.folder, isOn: { true }) })
        let visible = try server.visibleNotes(in: t)
        XCTAssertNil(visible.notes)
        XCTAssertEqual(kit.exportedGeneral(visible), "")
        XCTAssertEqual(t.notes?.first?.text, "Private manual")
    }
}
