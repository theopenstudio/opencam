@testable import Assist
@testable import Document
@testable import Jobs
@testable import Recorder
import XCTest

final class OverlayRouteTests: XCTestCase {
    @MainActor func testCodexStatusHasNoPromptOrInheritedPlanKeys() async throws {
        let keys = ["OPENAI_API_KEY", "CODEX_API_KEY", "ANTHROPIC_API_KEY", "CLAUDE_CODE_OAUTH_TOKEN"]
        let sanitized = ClaudeCode.environment(Dictionary(uniqueKeysWithValues: keys.map { ($0, "fake") }))
        for key in keys { XCTAssertNil(sanitized[key]) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let script = """
        #!/bin/sh
        test "$*" = "login status" && ! read -r line
        """
        try Data(script.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let connected = await AIConnections.signed(file, ["login", "status"])
        let disconnected = await AIConnections.signed(file, ["auth", "status"])
        XCTAssertEqual(connected, .ready)
        XCTAssertEqual(disconnected, .out)
    }

    func testChatGPTWinsOverAnInstalledClaudeAndReviewExpires() {
        let suite = UUID().uuidString, d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        XCTAssertNil(OverlayRoute(d).plan)
        AIRoute.followPlan(.chatgpt, d)
        AIRoute.setPlanModel("demo-codex", .chatgpt, d)
        d.set("plan", forKey: AIRoute.engineKey(.scripts))
        let reviewed = OverlayRoute(d)
        XCTAssertEqual(reviewed.plan, .chatgpt)
        XCTAssertEqual(reviewed.label, "ChatGPT · demo-codex")
        AIRoute.setPlanModel("new-model", .chatgpt, d)
        XCTAssertNotEqual(OverlayRoute(d), reviewed)
        AIRoute.followPlan(.plan, d)
        XCTAssertNotEqual(OverlayRoute(d), reviewed)
    }

    func testOldClaudeFailureCannotResumeAsPreferredChatGPT() {
        let suite = UUID().uuidString, d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        var job = Job(sentence: Job.overlaysStart)
        XCTAssertNotNil(OverlayRoute(d).retryProblem(job))
        AIRoute.followPlan(.chatgpt, d)
        XCTAssertNotNil(OverlayRoute(d).retryProblem(job))
        job.overlays = Job.Overlays()
        job.overlays?.codexModel = Codex.best
        XCTAssertNil(OverlayRoute(d).retryProblem(job))
        AIRoute.followPlan(.plan, d)
        XCTAssertNotNil(OverlayRoute(d).retryProblem(job))
        XCTAssertNil(OverlayRoute(d).retryProblem(Job(sentence: "Ordinary skill job")))
    }

    func testFreeformAssetsAreNotSentToCaptionPlanner() {
        for text in ["Add a meme here", "Animate the conversation with captions", "Use a GIF", "Custom design"] {
            var t = Timeline()
            t.notes = [Note(text, start: 1, end: 2, x: 0, y: 0)]
            XCTAssertTrue(OverlayRoute.unsupported(OverlayBrief(t, take: URL(fileURLWithPath: "/tmp/example.mov"), length: 3)))
        }
    }

    func testTaggedAssetsRequireExplicitClaudeChoice() {
        var t = Timeline()
        var n = Note("Visual", start: 1, end: 2, x: 0, y: 0)
        for tag in [Note.Tag.logo, .graphic, .broll, .sound, .headline, .text, .zoom] {
            n.tag = tag
            t.notes = [n]
            let b = OverlayBrief(t, take: URL(fileURLWithPath: "/tmp/example.mov"), length: 3)
            XCTAssertEqual(OverlayRoute.unsupported(b), ![Note.Tag.headline, .text, .zoom].contains(tag))
        }
    }
}
