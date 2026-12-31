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

    func testChatAndReactionNotesKeepTheSelectedModelWithoutGrantingCuts() {
        let suite = UUID().uuidString, d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        AIRoute.followPlan(.chatgpt, d)
        AIRoute.setPlanModel("demo", .chatgpt, d)
        var timeline = Timeline()
        timeline.notes = [Note("Animate the conversation", start: 1, end: 3, x: 0, y: 0),
                          Note("Add a reaction meme", start: 2, end: 3, x: 0, y: 0)]
        let brief = OverlayBrief(timeline, take: URL(fileURLWithPath: "/tmp/example.mov"), length: 4)
        let plan = OverlayRoute(d).request(brief, engine: .chatgpt, allowRetry: false)
        XCTAssertEqual(plan.codexModel, "demo")
        XCTAssertEqual(plan.notes.count, 2)
        XCTAssertNil(plan.skillEdit)
    }

    func testSkillMustMatchConfiguredRegistry() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let selected = Job.Skill(name: "example", folder: dir.path)
        let file = dir.appendingPathComponent("SKILL.md")
        try Data("Keep the hook".utf8).write(to: file)
        XCTAssertThrowsError(try JobEngine.recipe(selected, in: []))
        XCTAssertEqual(try JobEngine.recipe(selected, in: [selected]), "Keep the hook")
        try Data(repeating: 65, count: 65537).write(to: file)
        XCTAssertThrowsError(try JobEngine.recipe(selected, in: [selected]))
    }
}
