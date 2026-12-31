import AppKit
import Assist
import Ideas
import Jobs
@testable import Recorder
import SwiftUI
import XCTest

/// The film script also captures this sheet offscreen, with a synthetic starter.
@MainActor
final class TakeSkillTests: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    private final class Starter: AskStarter {
        var block: JobEngine.Block?
        var asks = [JobAsk]()
        var failure: JobTrouble?
        func start(_ ask: JobAsk) throws {
            if let failure { throw failure }
            asks.append(ask)
        }
    }

    func testReviewAndStart() async throws {
        let out = ProcessInfo.processInfo.environment["TAKE_SKILL_FRAMES"]
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: dir) }
        let movie = try await DrawnTakes.make(dir, 1, title: "Window light", wide: true, seconds: 2)
        let take = await TakeLibrary.item(movie)
        let file = dir.appendingPathComponent("skills/add-captions/SKILL.md")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("---\nname: add-captions\ndescription: Adds captions.\n---\n".utf8).write(to: file)
        defaults.set(dir.appendingPathComponent("skills").path, forKey: ContentFolders.skills)
        defaults.set(AIEngine.plan.rawValue, forKey: AIRoute.defaultKey)
        let content = ContentModel(defaults: defaults), starter = Starter(), draft = TakeSkillDraft()
        content.starter = starter
        await content.read()
        let skill = try XCTUnwrap(content.skills.first)
        XCTAssertEqual(EditStage.all.matches(content.skills), [skill])
        XCTAssertTrue(EditStage.short.matches(content.skills).isEmpty)
        var long = skill, short = skill, overlay = skill
        long.id = "talking-head-cut"
        short.id = "short-form-cut"
        overlay.id = "overlay-plan"
        let available = [long, short, overlay, skill]
        XCTAssertEqual(EditStage.tighten.matches(available).first?.id, long.id)
        XCTAssertEqual(EditStage.short.matches(available).first?.id, short.id)
        XCTAssertEqual(EditStage.overlays.matches(available).first?.id, overlay.id)
        let sheet = TakeSkillSheet(content: content, take: take, draft: draft, jobs: {}).kitSheet()
        @MainActor func shot(_ index: Int, _ caption: String, _ content: some View) async throws {
            guard let out else { return }
            let size = CGSize(width: 960, height: 540)
            let view = VStack(spacing: 0) {
                content.padding(16).background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 18))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(caption).font(.system(size: 21, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 58).background(.black.opacity(0.5))
            }
            .frame(width: size.width, height: size.height)
            .background(LinearGradient(colors: [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom))
            .environment(\.fit, Fit.of(size)).foregroundStyle(.white).buttonStyle(.pill)
            .defaultAppStorage(defaults).preferredColorScheme(.dark)
            let host = NSHostingView(rootView: view)
            let window = Sharp(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(450))
            XCTAssertFalse(window.isVisible)
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: out).appendingPathComponent("frame\(index).png"))
        }

        try await shot(0, "Right-click the take’s name and choose Edit with skill.", sheet)
        draft.prompt = "  "
        draft.skill = skill
        draft.check(take, route: OverlayRoute(defaults))
        XCTAssertNil(draft.review)
        draft.prompt = "Add captions below my face. Keep the opening pause."
        try await shot(1, "Choose a skill, describe the edit and click Review.", sheet)
        draft.check(take, route: OverlayRoute(defaults))
        draft.back()
        draft.start(content, take: take)
        XCTAssertTrue(starter.asks.isEmpty)
        draft.check(take, route: OverlayRoute(defaults))
        try await shot(2, "Check the take and instructions before you click Start job.", sheet)
        starter.block = .off
        draft.start(content, take: take)
        starter.block = nil
        var other = take
        other.movie = dir.appendingPathComponent("Other.mov")
        draft.start(content, take: other)
        XCTAssertTrue(starter.asks.isEmpty)
        starter.failure = JobTrouble("Reconnect the drive.")
        draft.start(content, take: take)
        XCTAssertEqual(draft.errorText, "Reconnect the drive.")
        XCTAssertFalse(draft.started)
        starter.failure = nil
        draft.start(content, take: take)
        draft.start(content, take: take)
        XCTAssertEqual(starter.asks, [JobAsk(sentence: draft.prompt, skill: skill, attached: [Attachment(take)])])
        XCTAssertTrue(draft.started)
        try await shot(3, "Click Open Jobs to follow the edit.", sheet)

        let chatgpt = TakeSkillDraft()
        chatgpt.skill = skill
        chatgpt.prompt = "Add red and blue chat bubbles."
        defaults.set(AIEngine.chatgpt.rawValue, forKey: AIRoute.defaultKey)
        defaults.set("example-model", forKey: "codexModel")
        chatgpt.check(take, route: OverlayRoute(defaults))
        starter.block = .noClaude
        defaults.set(AIEngine.plan.rawValue, forKey: AIRoute.defaultKey)
        chatgpt.start(content, take: take)
        XCTAssertFalse(chatgpt.started)
        defaults.set(AIEngine.chatgpt.rawValue, forKey: AIRoute.defaultKey)
        chatgpt.start(content, take: take)
        XCTAssertTrue(chatgpt.started)
        XCTAssertEqual(starter.asks.last, JobAsk(sentence: chatgpt.prompt, skill: skill,
                                               attached: [Attachment(take)], codexModel: "example-model"))
        defaults.set(AIEngine.plan.rawValue, forKey: AIRoute.defaultKey)
        starter.block = nil

        let stale = TakeSkillDraft()
        stale.skill = skill
        stale.prompt = "Another edit"
        stale.check(take, route: OverlayRoute(defaults))
        try FileManager.default.removeItem(at: file)
        await content.read()
        stale.start(content, take: take)
        XCTAssertFalse(stale.started)
        XCTAssertEqual(starter.asks.count, 2)
    }
}
