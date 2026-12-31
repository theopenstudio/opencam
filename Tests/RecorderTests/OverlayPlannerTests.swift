import XCTest
@testable import Jobs

final class OverlayPlannerTests: XCTestCase {
    private actor Recorder {
        var calls: [String] = []
        func record(_ line: String) { calls.append(line) }
    }

    private static func step(_ action: String, layers: String = #"[{"kind":"zoom","start":1,"end":3,"amount":1.4,"note":"first"}]"#) throws -> Data {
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

    private static func reply(_ text: String, failed: Bool = false) -> String {
        let result: [String: Any] = ["content": [["text": text]], "isError": failed]
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["result": result]), as: UTF8.self)
    }

    func testTranscriptGifsAndNativeGraphicUseTheSameTake() async throws {
        let log = Recorder()
        let planner = OverlayPlanner(ask: { _, prompt, _ in
            if prompt.contains("Looked") { return try Self.step("finish") }
            if prompt.contains("Laid") { return try Self.step("look") }
            if prompt.contains("Rendered a native chat graphic as chat-1.mov") {
                return try Self.step("lay", layers: """
                [{"id":"reaction","kind":"picture","start":12,"end":14,"asset":{"file":"gif-react.gif"}},
                 {"id":"chat","kind":"graphic","start":0,"end":24,"asset":{"file":"chat-1.mov"}}]
                """)
            }
            if prompt.contains("The real one, as assets/gif-react.gif") {
                return try Self.step("render_graphic", layers: """
                {"duration":24,"messages":[{"at":4,"color":"red","text":"Hello"},{"at":13,"color":"blue","text":"Hi"}]}
                """)
            }
            if prompt.contains("Found reactions") {
                return try Self.step("get_gif", layers: #"{"url":"https://gif.example/react.gif"}"#)
            }
            if prompt.contains("Layer read") {
                return try Self.step("get_gif", layers: #"{"words":"surprised reaction"}"#)
            }
            if prompt.contains("Transcript read") { return try Self.step("get_layers") }
            return try Self.step("get_transcript")
        }, tools: { line in
            await log.record(line)
            if line.contains("get_transcript") { return Self.reply("Transcript read") }
            if line.contains("get_layers") { return Self.reply("Layer read") }
            if line.contains("get_gif") {
                if line.contains("words") {
                    return Self.reply("[{\"url\":\"https://gif.example/react.gif\"}]\n\nFound reactions")
                }
                return Self.reply("The real one, as assets/gif-react.gif: 480 by 240 pixels")
            }
            if line.contains("set_layers") { return Self.reply("Laid") }
            if line.contains("check_layers") { return Self.reply("Looked") }
            return Self.reply("Finished")
        }, active: { true }, renderGraphic: { graphic in
            XCTAssertEqual(graphic.duration, 24)
            XCTAssertEqual(graphic.messages.map(\.at), [4, 13])
            XCTAssertEqual(graphic.messages.map(\.color), ["red", "blue"])
            return "chat-1.mov"
        })
        try await planner.run(job: "myjob", take: "mine", model: "choice", brief: "Conversation with a GIF.", changes: nil, canRetry: false)
        let calls = await log.calls
        let names = ["get_transcript", "get_layers", "get_gif", "get_gif", "set_layers", "check_layers", "finish_job"]
        XCTAssertEqual(calls.count, names.count)
        for (call, name) in zip(calls, names) {
            let request = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(call.utf8)) as? [String: Any])
            let params = try XCTUnwrap(request["params"] as? [String: Any])
            let args = try XCTUnwrap(params["arguments"] as? [String: Any])
            XCTAssertEqual(params["name"] as? String, name)
            XCTAssertEqual(args["job"] as? String, "myjob")
            XCTAssertEqual(args["take"] as? String, "mine")
            if name == "get_transcript" {
                XCTAssertEqual(args["from"] as? Int, 0)
                XCTAssertEqual(args["to"] as? Int, 90)
            }
        }
    }

    func testRejectsUnreturnedGifURLsAndFiles() async throws {
        XCTAssertThrowsError(try OverlayPlanner.layers(#"[{"kind":"picture","asset":{"file":"gif-made-up.gif"}}]"#))
        XCTAssertThrowsError(try OverlayPlanner.layers(
            #"[{"kind":"picture","asset":{"file":"chat.mov"}}]"#, assets: ["chat.mov": "graphic"]
        ))
        let planner = OverlayPlanner(ask: { _, _, _ in
            try Self.step("get_gif", layers: #"{"url":"https://gif.example/unreturned.gif"}"#)
        }, tools: { _ in
            XCTFail("A URL from the model must not reach OpenCam")
            return nil
        }, active: { true })
        do {
            try await planner.run(job: "job", take: "take", model: "m", brief: "GIF", changes: nil, canRetry: false)
            XCTFail("Expected the URL to be rejected")
        } catch is JobTrouble {}
    }

    func testSkillCutsKeepScopeAndUseOpenCamPermission() async throws {
        let log = Recorder()
        let planner = OverlayPlanner(ask: { _, prompt, _ in
            if prompt.contains("Direct editing is off") { return try Self.step("finish") }
            if prompt.contains("Read source") {
                return try Self.step("apply_cuts", layers: #"[{"first_line":2,"last_line":3,"reason":"Repeated introduction","take":"wrong"}]"#)
            }
            return try Self.step("get_transcript")
        }, tools: { line in
            await log.record(line)
            if line.contains("get_transcript") { return Self.reply("Read source") }
            if line.contains("apply_cuts") { return Self.reply("Direct editing is off", failed: true) }
            return Self.reply("Finished")
        }, active: { true })
        try await planner.run(job: "job", take: "take", model: "m", brief: "Apply my clean-up skill.", changes: nil, canRetry: false, skillMode: true)
        let calls = await log.calls
        XCTAssertEqual(calls.count, 3)
        let cut = try XCTUnwrap(calls.first(where: { $0.contains("apply_cuts") }))
        XCTAssertFalse(cut.contains("wrong"))
        XCTAssertTrue(cut.contains("first_line"))
        XCTAssertTrue(calls.last?.contains("finish_job") == true)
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
