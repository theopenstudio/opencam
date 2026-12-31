import XCTest
@testable import Jobs

final class OverlayPlannerTests: XCTestCase {
    private actor Recorder {
        var calls: [String] = []
        func record(_ line: String) { calls.append(line) }
    }

    private static func step(_ action: String) throws -> Data {
        let layers = #"[{"kind":"zoom","start":1,"end":3,"amount":1.4,"note":"first"}]"#
        return try JSONSerialization.data(withJSONObject: [
            "action": action, "from": 0, "layers": layers, "summary": "Made a zoom.", "missing": "", "job": "wrong", "take": "wrong"
        ] as [String: Any])
    }

    func testScopedLayerAndFrameReview() async throws {
        let log = Recorder()
        let planner = OverlayPlanner(ask: { model, prompt, pictures in
            XCTAssertEqual(model, "choice")
            if prompt.contains("Looked") {
                XCTAssertEqual(pictures, [Data([1, 2, 3])])
                return try Self.step("finish")
            }
            return try Self.step(prompt.contains("Laid") ? "look" : "lay")
        }, tools: { line in
            await log.record(line)
            if line.contains("check_layers") {
                return #"{"result":{"content":[{"text":"Looked"},{"data":"AQID"}]}}"#
            }
            return #"{"result":{"content":[{"text":"Laid"}]}}"#
        }, active: { true })
        try await planner.run(job: "myjob", take: "mine", model: "choice", brief: "Zoom here.", changes: nil, canRetry: false)
        let calls = await log.calls
        XCTAssertEqual(calls.count, 3)
        for (line, expected) in zip(calls, ["set_layers", "check_layers", "finish_job"]) {
            let request = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            let params = try XCTUnwrap(request["params"] as? [String: Any])
            XCTAssertEqual(params["name"] as? String, expected)
            let args = try XCTUnwrap(params["arguments"] as? [String: Any])
            XCTAssertEqual(args["job"] as? String, "myjob")
            XCTAssertEqual(args["take"] as? String, "mine")
        }
    }

    func testRejectsAssetsAndOtherTools() async throws {
        for value in ["[]", #"[{"kind":"graphic"}]"#, #"[{"kind":"caption","asset":{"file":"a"}}]"#, #"[{"kind":"zoom","clip":"a"}]"#] {
            XCTAssertThrowsError(try OverlayPlanner.layers(value))
        }
        let planner = OverlayPlanner(ask: { _, _, _ in try Self.step("apply_cuts") }, tools: { _ in
            XCTFail("No cuts or other tool access")
            return nil
        }, active: { true })
        do {
            try await planner.run(job: "job", take: "take", model: "m", brief: "Test", changes: nil, canRetry: true)
            XCTFail()
        } catch is JobTrouble {}
    }

    func testOnlyFirstLimitMaySwitchPlansWithConsent() async throws {
        for allowed in [false, true] {
            for acted in [false, true] {
                let planner = OverlayPlanner(ask: { _, text, _ in
                    if acted && !text.contains("Laid") { return try Self.step("lay") }
                    throw OverlayPlanner.Failure.limit
                }, tools: { _ in #"{"result":{"content":[{"text":"Laid"}]}}"# }, active: { true })
                do {
                    try await planner.run(job: "job", take: "take", model: "m", brief: "Test", changes: nil, canRetry: allowed)
                    XCTFail()
                } catch OverlayPlanner.Failure.retryClaude {
                    XCTAssertTrue(allowed && !acted)
                } catch is JobTrouble {
                    XCTAssertFalse(allowed && !acted)
                }
            }
        }
    }

    func testOldJobRemainsOnClaude() throws {
        let data = try JSONEncoder().encode(Job.Overlays())
        let old = try JSONDecoder().decode(Job.Overlays.self, from: data)
        XCTAssertNil(old.codexModel)
        XCTAssertNil(old.allowClaudeRetry)
    }
}
