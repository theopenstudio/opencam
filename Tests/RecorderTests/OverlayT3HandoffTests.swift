import Document
@testable import Ideas
@testable import Recorder
import XCTest

final class OverlayT3HandoffTests: XCTestCase {
    func testApprovedHandoffUsesOnlyReviewedSuggestionsAndCanonicalTakeID() throws {
        var timeline = Timeline()
        timeline.notes = [Note("Private manual note", start: 3, end: 4, x: 0, y: 0)]
        timeline.generalNotes = "Private whole-video instructions"
        let movie = URL(fileURLWithPath: "/private/local/Project/REC_1.mov")
        let approved = Note("Approved title", start: 5.125, end: 8.25, x: 0, y: 0)
        let brief = OverlayBrief(timeline, take: movie, length: 12, suggestions: (UUID(), [approved]))
        let version = UUID()
        let skill = Skill(id: "overlay-plan", name: "Overlay Plan", about: "", description: "", group: nil,
                          file: URL(fileURLWithPath: "/private/skills/SKILL.md"), changed: Date(), lessons: [])
        let message = OverlayT3Handoff.message(brief, version: version, kept: [.init(start: 2, end: 12)], skill: skill)

        XCTAssertTrue(message.contains("Project/REC_1"))
        XCTAssertTrue(message.contains("Overlay Plan (overlay-plan)"))
        XCTAssertTrue(message.contains(version.uuidString))
        XCTAssertTrue(message.contains("2.0 to 12.0"))
        XCTAssertTrue(message.contains("5.125 to 8.25: Approved title"))
        XCTAssertTrue(message.contains(approved.id.uuidString))
        XCTAssertTrue(message.contains("Do not export, publish"))
        XCTAssertFalse(message.contains("Private manual note"))
        XCTAssertFalse(message.contains("Private whole-video instructions"))
        XCTAssertFalse(message.contains("/private/"))
    }

    func testManualHandoffExcludesSkippedNotesAndIncludesWholeVideoInstructions() {
        var timeline = Timeline()
        timeline.cuts = [.init(start: 0, end: 2, why: "Cut")]
        timeline.notes = [
            Note("Cut note", start: 0.5, end: 1, x: 0, y: 0),
            Note("Reviewed note", start: 3, end: 4, x: 0, y: 0)
        ]
        timeline.generalNotes = "Use small titles"
        let movie = URL(fileURLWithPath: "/private/local/Project/REC_1.mov")
        let brief = OverlayBrief(timeline, take: movie, length: 12)
        let message = OverlayT3Handoff.message(brief, version: nil, kept: timeline.kept(in: 12), skill: nil)

        XCTAssertTrue(message.contains("none (working edit)"))
        XCTAssertTrue(message.contains("Reviewed note"))
        XCTAssertTrue(message.contains("Use small titles"))
        XCTAssertFalse(message.contains("Cut note"))
    }
}
