@testable import Assist
@testable import Interop
@testable import Recorder
import XCTest

/// The person's own AI gateway: off by default, and never gone around when it is on.
final class GatewayTests: XCTestCase {
    private func defaults(_ on: Bool = true, _ address: String = "http://localhost:4000/") -> UserDefaults {
        let d = UserDefaults(suiteName: "gateway-" + UUID().uuidString)!
        d.set(on, forKey: Gateway.onKey)
        d.set(address, forKey: Gateway.addressKey)
        return d
    }

    private final class Seen: @unchecked Sendable { var requests: [URLRequest] = [] }
    private let schema = #"{"type":"object","properties":{"cuts":{"type":"array"}},"required":["cuts"]}"#

    func testOffUntilTurnedOn() {
        let fresh = UserDefaults(suiteName: "gateway-" + UUID().uuidString)!
        XCTAssertFalse(Gateway.isOn(fresh))
        for e in AIEngine.allCases { XCTAssertNil(Gateway.way(e, model: nil, label: "x", fresh, key: { "k" })) }
    }

    /// The key of the person's own and what runs on this Mac never go through it.
    func testOnlyThePlansGoThrough() {
        XCTAssertEqual(AIEngine.allCases.filter { Gateway.way($0, model: nil, label: "x", defaults(), key: { "k" }) != nil }, [.plan, .chatgpt])
    }

    func testAddresses() {
        for good in ["https://ai.example.com", " https://ai.example.com/gate/ ", "http://localhost:4000", "http://127.0.0.1:4000"] { XCTAssertNotNil(Gateway.address(good), good) }
        for bad in ["", "localhost:4000", "http://example.com", "http://localhost.example.com", "ftp://localhost", "https://me:pass@example.com", "https://", "https://a.com?x=1", "file:///etc/passwd"] { XCTAssertNil(Gateway.address(bad), bad) }
    }

    func testAsksAndReads() async throws {
        let seen = Seen(), send: Gateway.Send = { r in
            seen.requests.append(r)
            return (Data(#"{"run":"1","model":"claude-sonnet-x","output":"{\"cuts\":[]}"}"#.utf8), 200)
        }
        let run = try XCTUnwrap(Gateway.way(.plan, model: "sonnet", label: "Clean up", defaults(), key: { "secret" }, send: send))
        let out = try await run("who you are", "the words", schema)
        XCTAssertEqual(String(decoding: out, as: UTF8.self), #"{"cuts":[]}"#)
        XCTAssertEqual(ClaudeCode.last?.model, "claude-sonnet-x")
        let r = try XCTUnwrap(seen.requests.first)
        XCTAssertEqual(r.url?.absoluteString, "http://localhost:4000/v1/ask")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "sonnet")
        XCTAssertEqual(body["system"] as? String, "who you are")
        XCTAssertEqual(body["input"] as? String, "the words")
        XCTAssertEqual(body["label"] as? String, "Clean up")
        XCTAssertEqual((body["schema"] as? [String: Any])?["required"] as? [String], ["cuts"])
        XCTAssertFalse(String(decoding: r.httpBody!, as: UTF8.self).contains("secret"))
        XCTAssertEqual(Gateway.model(.chatgpt, "some-model"), "chatgpt")
    }

    func testSaysWhatIsWrong() async {
        func why(_ d: UserDefaults, key: String? = "k", _ body: String = "", _ status: Int = 200) async -> String {
            do { _ = try await Gateway.way(.plan, model: nil, label: "x", d, key: { key }, send: { _ in (Data(body.utf8), status) })!("s", "t", schema); return "" } catch { return error.localizedDescription }
        }
        let noAddress = await why(defaults(true, "http://example.com")), noKey = await why(defaults(), key: nil)
        XCTAssertTrue(noAddress.contains("no address"), noAddress)
        XCTAssertTrue(noKey.contains("no key"), noKey)
        let badKey = await why(defaults(), #"{"error":"x"}"#, 401), limit = await why(defaults(), #"{"error":"opencam may ask 10 times a minute, and has."}"#, 429)
        XCTAssertTrue(badKey.contains("didn't accept the key"), badKey)
        XCTAssertTrue(limit.contains("10 times a minute"), limit)
        let words = await why(defaults(), #"{"output":"Sure! Here you go"}"#), page = await why(defaults(), "<html>")
        XCTAssertTrue(words.contains("couldn't be read") && page.contains("couldn't be read"))
    }

    @MainActor func testWhatItLetsThroughIsConnected() async {
        let list: Gateway.Send = { r in
            XCTAssertEqual(r.url?.path(), "/v1/models")
            return (Data(#"{"data":[{"id":"sonnet"},{"id":"other"}]}"#.utf8), 200)
        }
        let open = try? await Gateway.open(defaults(), key: { "k" }, send: list)
        XCTAssertEqual(open, [.plan])
        let some = await AIConnections.plans(defaults(), open: { _ in [.plan] })
        XCTAssertTrue(some == (.ready, .out, nil))
        XCTAssertEqual(AIConnections.usable(plan: .ready, chatgpt: .out, ollama: .out, key: true, trouble: nil), [.plan, .claude])
    }

    /// A gateway that is down must not make a feature go to an API key, or to the program, by itself.
    @MainActor func testDownIsNeverGoneAround() async {
        let down = await AIConnections.plans(defaults(), open: { _ in throw Trouble("It is off.") })
        XCTAssertTrue(down == (.out, .out, "It is off."))
        let d = defaults()
        d.set("plan", forKey: AIRoute.defaultKey)
        let there = AIConnections.usable(plan: down.0, chatgpt: down.1, ollama: .out, key: true, trouble: down.2)
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: there), .use(.plan))
    }

    /// The features ask through it, and by their name.
    @MainActor func testFeaturesUseIt() async throws {
        var s = Cleaner.Source(), asked: [String] = []
        s.defaults = defaults()
        s.run = { _ in { _, _, _ in XCTFail("went around the gateway"); return Data() } }
        s.gateway = { e, _, label in asked.append(label); return e == .plan ? { _, _, _ in Data("{}".utf8) } : nil }
        _ = try await s.reader(.plan, .fillers)("", "", "{}")
        XCTAssertEqual(asked, ["Fillers and repeats"])
        let (engine, run) = try ScriptMaker.Source.routed(defaults(true, ""), connected: [.plan], key: { nil })
        XCTAssertEqual(engine, .plan)
        do { _ = try await run("", "", "{}"); XCTFail("went around the gateway") } catch { XCTAssertTrue(error.localizedDescription.contains("gateway has no address"), "\(error)") }
    }

    /// Footage gets the address as an argument and the key only on its input.
    func testFootageIsTold() async {
        let f = FakeFootage()
        f.answer("ai", "{}")
        let told = await FootageSays.tell(defaults(), f, key: { "secret" })
        XCTAssertEqual(told, .nothing)
        XCTAssertEqual(f.calls, [["ai", "--gateway=http://localhost:4000", "--json"]])
        XCTAssertEqual(f.inputs, [Data("secret".utf8)])
        _ = await FootageSays.tell(defaults(false), f, key: { "secret" })
        XCTAssertEqual(f.calls.last, ["ai", "--gateway=off", "--json"])
        XCTAssertEqual(f.inputs.last, .some(nil))
        let old = await FootageSays.tell(defaults(), FakeFootage(), key: { "secret" }), oldOff = await FootageSays.tell(defaults(false), FakeFootage())
        XCTAssertEqual(old, .old)
        XCTAssertEqual(oldOff, .nothing)
    }

    /// The real command reads its input to the end.
    func testTheKeyReachesTheProgram() async throws {
        let tool = try XCTUnwrap(FootageTool(URL(fileURLWithPath: "/bin/cat")))
        let out = try await tool.ask([], input: Data("secret".utf8), limit: 10)
        XCTAssertEqual(String(decoding: out, as: UTF8.self), "secret")
    }

    /// With a real gateway: OPENCAM_GATEWAY is its address and OPENCAM_GATEWAY_KEY the key. Uses the plans it is signed in with.
    func testARealGateway() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let at = env["OPENCAM_GATEWAY"], let key = env["OPENCAM_GATEWAY_KEY"] else { throw XCTSkip("no OPENCAM_GATEWAY") }
        let d = defaults(true, at)
        let open = try await Gateway.open(d, key: { key })
        XCTAssertEqual(open, [.plan, .chatgpt])
        for e in [AIEngine.plan, .chatgpt] {
            let run = try XCTUnwrap(Gateway.way(e, model: "haiku", label: "Clean up", d, key: { key }))
            let out = try await run("You suggest cuts for a video. Cut only a line that is said again: the first of the two.", "<transcript>\n1 So today I want to\n2 So today I want to talk about pianos.\n3 They have 88 keys.\n</transcript>",
                                    #"{"type":"object","properties":{"cuts":{"type":"array","items":{"type":"object","properties":{"first":{"type":"integer"},"last":{"type":"integer"}},"required":["first","last"],"additionalProperties":false}}},"required":["cuts"],"additionalProperties":false}"#)
            let cuts = (try JSONSerialization.jsonObject(with: out) as? [String: Any])?["cuts"] as? [[String: Int]]
            XCTAssertEqual(cuts, [["first": 1, "last": 1]], e.rawValue)
        }
    }
}

extension GatewayTests {
    @MainActor func testPlanLimitInCleanUp() async throws {
        var s = Cleaner.Source()
        let d = defaults(), seen = Seen()
        s.defaults = d
        s.connected = { [.plan, .chatgpt] }
        s.gateway = { e, model, label in
            Gateway.way(e, model: model, label: label, d, key: { "test" }) { request in
                seen.requests.append(request)
                if seen.requests.count == 2 { return (Data(#"{"output":"{}"}"#.utf8), 200) }
                return (Data(#"{"error":"You've hit your weekly limit · resets Jan 3 · out of usage credits"}"#.utf8), 429)
            }
        }
        d.set("plan", forKey: AIRoute.defaultKey)
        _ = try await s.reader(.plan, .cleanUp)("system", "fixture", "{}")
        XCTAssertEqual(seen.requests.count, 2)
        let last = try XCTUnwrap(seen.requests.last?.httpBody)
        XCTAssertEqual((try JSONSerialization.jsonObject(with: last) as? [String: Any])?["model"] as? String, "chatgpt")
        XCTAssertEqual(AIRoute.pickedDefault(d), .plan)
        d.set(false, forKey: AIRoute.retryKey)
        do { _ = try await s.reader(.plan, .cleanUp)("", "", "{}"); XCTFail() } catch {}
        XCTAssertEqual(seen.requests.count, 3)
    }

    func testPlanBoundaries() async throws {
        let d = defaults()
        for feature in AIFeature.allCases { d.set("plan", forKey: AIRoute.engineKey(feature)) }
        AIRoute.followPlan(.chatgpt, d)
        for feature in AIFeature.allCases {
            XCTAssertNil(AIRoute.pick(feature, d))
            XCTAssertEqual(AIRoute.resolve(feature, d, connected: [.plan, .chatgpt]), .use(.chatgpt))
        }
        for message in ["not signed in", "bad schema", "gateway has no key"] {
            let run = AIRoute.withBackup(.plan, { _,_,_ in throw Trouble(message) }, d, connected: [.chatgpt]) { _ in
                { _,_,_ in XCTFail("unexpected retry"); return Data() }
            }
            do { _ = try await run("", "", ""); XCTFail() } catch { XCTAssertEqual(error.localizedDescription, message) }
        }
    }
}
