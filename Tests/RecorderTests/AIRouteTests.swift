@testable import Assist
@testable import Recorder
import XCTest

final class AIRouteTests: XCTestCase {
    private func fresh() -> UserDefaults { UserDefaults(suiteName: "ai-route-" + UUID().uuidString)! }

    func testCarriesOldPick() {
        let d = fresh()
        XCTAssertNil(AIRoute.pickedDefault(d))
        d.set("chatgpt", forKey: "cleanUpWith")
        XCTAssertEqual(AIRoute.pickedDefault(d), .chatgpt)
        d.set("mac", forKey: "cleanUpWith")
        XCTAssertNil(AIRoute.pickedDefault(d), "Apple's AI is never a pick")
        d.set("ollama", forKey: AIRoute.defaultKey)
        XCTAssertEqual(AIRoute.pickedDefault(d), .ollama, "the new key wins")
    }

    func testFeaturePickWins() {
        let d = fresh()
        d.set("plan", forKey: AIRoute.defaultKey)
        d.set("ollama", forKey: AIRoute.engineKey(.fillers))
        XCTAssertEqual(AIRoute.resolve(.fillers, d, connected: [.plan, .ollama]), .use(.ollama))
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.plan, .ollama]), .use(.plan))
        XCTAssertTrue(AIRoute.isChosen(.ollama, .fillers, d))
        XCTAssertTrue(AIRoute.isChosen(.plan, .cleanUp, d))
        XCTAssertFalse(AIRoute.isChosen(.chatgpt, .cleanUp, d))
    }

    /// A pick on one page is a choice for that page only, and the default for all of them.
    func testChosenIsPerFeature() {
        let d = fresh()
        d.set("plan", forKey: AIRoute.engineKey(.scripts))
        XCTAssertTrue(AIRoute.isChosen(.plan, .scripts, d))
        XCTAssertFalse(AIRoute.isChosen(.plan, .cleanUp, d), "picked for Scripts is not a yes for Clean up")
        d.set("claude", forKey: AIRoute.engineKey(.cleanUp))
        XCTAssertEqual(AIRoute.resolve(.scripts, d, connected: [.claude]), .needsConnection, "the key picked for Clean up is not picked for Scripts")
        d.set("chatgpt", forKey: AIRoute.defaultKey)
        XCTAssertTrue(AIRoute.isChosen(.chatgpt, .fillers, d))
    }

    /// Scripts carry over what they did before: the key only when the old pick was the key, else the order.
    func testScriptsCarryOver() {
        let d = fresh()
        d.set("chatgpt", forKey: "cleanUpWith")
        XCTAssertEqual(AIRoute.resolve(.scripts, d, connected: [.plan, .chatgpt]), .use(.plan), "an old ChatGPT pick for Clean up does not move scripts")
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.plan, .chatgpt]), .use(.chatgpt))
        let e = fresh()
        e.set("claude", forKey: "cleanUpWith")
        XCTAssertEqual(AIRoute.resolve(.scripts, e, connected: [.plan, .claude]), .use(.claude))
        e.set("plan", forKey: AIRoute.defaultKey)
        XCTAssertEqual(AIRoute.resolve(.scripts, e, connected: [.plan, .claude]), .use(.plan), "a new default wins")
    }

    func testOrderWithNoPick() {
        let d = fresh()
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.ollama, .chatgpt]), .use(.chatgpt))
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.claude, .mac]), .use(.claude), "the key is last in the order")
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.claude, .ollama]), .use(.ollama), "and after Ollama")
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.plan, .chatgpt]), .use(.plan))
        d.set("plan", forKey: AIRoute.defaultKey)
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.chatgpt]), .use(.chatgpt), "a sending pick that is gone falls to another that sends")
    }

    func testOllamaClosedNeverFallsToSending() {
        let d = fresh()
        d.set("ollama", forKey: AIRoute.engineKey(.fillers))
        XCTAssertEqual(AIRoute.resolve(.fillers, d, connected: [.plan]), .notOpen(.ollama))
        let e = fresh()
        e.set("ollama", forKey: AIRoute.defaultKey)
        XCTAssertEqual(AIRoute.resolve(.cleanUp, e, connected: [.plan]), .notOpen(.ollama))
    }

    func testUnknownConnectionsUsePickOnly() {
        let d = fresh()
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: nil), .use(.mac))
        XCTAssertEqual(AIRoute.resolve(.scripts, d, connected: nil), .needsConnection)
        d.set("plan", forKey: AIRoute.defaultKey)
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: nil), .use(.plan))
        XCTAssertEqual(AIRoute.resolve(.scripts, d, connected: nil), .use(.plan))
    }

    func testScriptsSkipUnpickedKey() {
        let d = fresh()
        d.set("ollama", forKey: AIRoute.defaultKey)
        XCTAssertEqual(AIRoute.resolve(.scripts, d, connected: [.claude, .ollama]), .needsConnection, "Ollama can't write scripts and the key wasn't picked")
        d.set("claude", forKey: AIRoute.engineKey(.scripts))
        XCTAssertEqual(AIRoute.resolve(.scripts, d, connected: [.claude, .ollama]), .use(.claude))
    }

    func testSharedModelsApplyAndRestoreInheritanceWithoutErasingOtherPlans() {
        let d = fresh()
        AIRoute.setPlanModel("sonnet", .plan, d)
        AIRoute.setPlanModel("test-codex", .chatgpt, d)
        AIRoute.setPlanModel("invalid", .plan, d)
        AIRoute.setPlanModel("unsupported", .claude, d)
        XCTAssertNil(AIRoute.planModel(.claude, d))
        for f in AIFeature.allCases {
            XCTAssertEqual(AIRoute.model(f, .plan, d), "sonnet")
            XCTAssertEqual(AIRoute.model(f, .chatgpt, d), "test-codex")
        }
        d.set("haiku", forKey: AIRoute.modelKey(.scripts, .plan))
        d.set("special", forKey: AIRoute.modelKey(.scripts, .chatgpt))
        d.set("chatgpt", forKey: AIRoute.engineKey(.scripts))
        AIRoute.setPlanModel("opus", .plan, d)
        XCTAssertEqual(AIRoute.model(.scripts, .plan, d), "haiku")
        AIRoute.followPlan(.plan, d)
        XCTAssertNil(AIRoute.pick(.scripts, d))
        XCTAssertEqual(AIRoute.model(.scripts, .plan, d), "opus")
        XCTAssertEqual(AIRoute.model(.scripts, .chatgpt, d), "special")
        XCTAssertTrue(AIRoute.fallbackEnabled(d))
        d.set(false, forKey: AIRoute.retryKey)
        XCTAssertFalse(AIRoute.fallbackEnabled(d))
    }

    func testModelPerFeature() {
        let d = fresh()
        XCTAssertNil(AIRoute.model(.cleanUp, .plan, d))
        d.set("sonnet", forKey: "claudeModel")
        XCTAssertEqual(AIRoute.model(.cleanUp, .plan, d), "sonnet")
        d.set("haiku", forKey: AIRoute.modelKey(.scripts, .plan))
        XCTAssertEqual(AIRoute.model(.scripts, .plan, d), "haiku")
        XCTAssertEqual(AIRoute.model(.cleanUp, .plan, d), "sonnet", "only that feature changes")
        d.set("llama3", forKey: "ollamaModel")
        XCTAssertEqual(AIRoute.model(.fillers, .ollama, d), "llama3")
        XCTAssertNil(AIRoute.model(.fillers, .mac, d))
    }

    func testClaudeKeyRunSendsModel() async throws {
        final class Box: @unchecked Sendable { var models: [String] = [] }
        let box = Box()
        let send: Claude.Send = { request in
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
            box.models.append(body?["model"] as? String ?? "")
            throw Trouble("offline")
        }
        for model in ["claude-sonnet-5-5", "nonsense"] {
            _ = try? await Claude.run(key: "k", send: send, model: model)("system", "text", "{}")
        }
        XCTAssertEqual(box.models, ["claude-sonnet-5-5", Claude.chosen], "an unknown model is the one picked before")
    }

    /// The line under Clean up says what a click would do: a closed Ollama is named, never Apple's AI in its place.
    @MainActor func testUsesLine() {
        XCTAssertEqual(Cleaner.usesLine(.use(.plan), .use(.plan)), "Uses your Claude plan")
        XCTAssertEqual(Cleaner.usesLine(.use(.plan), .use(.ollama)), "Uses your Claude plan, fillers Ollama")
        XCTAssertEqual(Cleaner.usesLine(.notOpen(.ollama), .notOpen(.ollama)), "Uses Ollama, which isn't open")
        XCTAssertEqual(Cleaner.usesLine(.use(.plan), .notOpen(.ollama)), "Uses your Claude plan, fillers Ollama, which isn't open")
        XCTAssertEqual(Cleaner.usesLine(.needsConnection, .needsConnection), "No AI connected")
    }

    /// Each page's Ollama model is the one shown for it.
    func testOllamaModelPerPage() {
        let d = UserDefaults(suiteName: "models-" + UUID().uuidString)!
        d.set("qwen", forKey: AIRoute.modelKey(.cleanUp, .ollama))
        d.set("llama3", forKey: AIRoute.modelKey(.fillers, .ollama))
        XCTAssertEqual(Cleaner.Source.known(.ollama, .cleanUp, d).model, "qwen")
        XCTAssertEqual(Cleaner.Source.known(.ollama, .fillers, d).model, "llama3")
    }
}

import SwiftUI

extension AIRouteTests {
    @MainActor func testConnectionsSelectsPlanModelForInheritedFeatures() async throws {
        let d = fresh()
        d.set("plan", forKey: AIRoute.defaultKey)
        d.set("haiku", forKey: AIRoute.modelKey(.scripts, .plan))
        let host = NSHostingView(rootView: Form {
            AIConnectionsPage(connections: .stub)
        }.environment(\.stubbed, d).defaultAppStorage(d))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 1400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        func modelMenu(_ view: NSView) -> NSPopUpButton? {
            if let button = view as? NSPopUpButton, button.itemTitles.contains("Haiku") { return button }
            for child in view.subviews { if let found = modelMenu(child) { return found } }
            return nil
        }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        let menu = try XCTUnwrap(modelMenu(host))
        menu.selectItem(withTitle: "Sonnet")
        XCTAssertTrue(menu.sendAction(menu.action, to: menu.target))
        XCTAssertEqual(AIRoute.model(.cleanUp, .plan, d), "sonnet")
        XCTAssertEqual(AIRoute.model(.scripts, .plan, d), "haiku")
    }

    @MainActor func testChangeProviderOnCleanUpPage() async throws {
        let d = fresh()
        d.set("plan", forKey: AIRoute.defaultKey)
        let host = NSHostingView(rootView: Form {
            AIUsesRow(feature: .cleanUp, connections: .stub)
        }.environment(\.stubbed, d).defaultAppStorage(d))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        func popups(_ view: NSView) -> [NSPopUpButton] {
            if let button = view as? NSPopUpButton { return [button] }
            return view.subviews.flatMap { popups($0) }
        }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        let model = try XCTUnwrap(popups(host).first { $0.itemTitles.contains("Haiku") })
        XCTAssertEqual(model.titleOfSelectedItem, "Default (Opus)")
        model.selectItem(withTitle: "Haiku")
        XCTAssertTrue(model.sendAction(model.action, to: model.target))
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(AIRoute.model(.cleanUp, .plan, d), "haiku")
        model.selectItem(at: 0)
        XCTAssertTrue(model.sendAction(model.action, to: model.target))
        XCTAssertNil(AIRoute.model(.cleanUp, .plan, d))
        let menu = try XCTUnwrap(popups(host).first { $0.itemTitles.contains(AIEngine.chatgpt.label) })
        menu.selectItem(withTitle: AIEngine.chatgpt.label)
        XCTAssertTrue(menu.sendAction(menu.action, to: menu.target))
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(AIRoute.pick(.cleanUp, d), .chatgpt)
        XCTAssertEqual(AIRoute.resolve(.cleanUp, d, connected: [.plan, .chatgpt]), .use(.chatgpt))
        XCTAssertEqual(AIRoute.pickedDefault(d), .plan)
    }
}
