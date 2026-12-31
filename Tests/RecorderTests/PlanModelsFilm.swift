import AppKit
@testable import Assist
@testable import Recorder
import SwiftUI
import XCTest

/// Offscreen, isolated controls from the actual AI pages. No model or keychain lookups.
@MainActor
final class PlanModelsFilm: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    func testFrames() async throws {
        guard let out = ProcessInfo.processInfo.environment["PLAN_MODEL_FRAMES"] else { throw XCTSkip("no PLAN_MODEL_FRAMES") }
        _ = NSApplication.shared
        let suite = "plan-film-" + UUID().uuidString
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        let size = CGSize(width: 960, height: 540)
        let window = Sharp(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        defer { window.contentView = nil; window.close() }

        @MainActor func menu(_ view: NSView, containing title: String) -> NSPopUpButton? {
            if let button = view as? NSPopUpButton, button.itemTitles.contains(title) { return button }
            for child in view.subviews {
                if let button = menu(child, containing: title) { return button }
            }
            return nil
        }

        @MainActor func shot(_ index: Int, _ caption: String, select title: String? = nil) async throws {
            let connections = index < 2
            let view = VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(connections ? "Connections" : "Scripts").font(.system(size: 22, weight: .light))
                    if connections {
                        ScrollView {
                            Form { AIConnectionsPage(connections: .stub) }.frame(width: 630, alignment: .leading)
                        }.frame(height: 337)
                    } else {
                        Form { AIUsesRow(feature: .scripts, connections: .stub) }.frame(width: 630, alignment: .leading)
                    }
                }
                .frame(width: 652).padding(22)
                .background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 18))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(caption).font(.system(size: 21, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 58).background(.black.opacity(0.5))
            }
            .frame(width: size.width, height: size.height)
            .background(LinearGradient(colors: [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom))
            .environment(\.fit, Fit.of(size)).foregroundStyle(.white).buttonStyle(.pill)
            .environment(\.stubbed, d).defaultAppStorage(d).preferredColorScheme(.dark)
            let host = NSHostingView(rootView: view)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(350))
            if let title {
                let picker = try XCTUnwrap(menu(host, containing: title))
                picker.selectItem(withTitle: title)
                XCTAssertTrue(picker.sendAction(picker.action, to: picker.target))
                try await Task.sleep(for: .milliseconds(350))
            }
            let models = try XCTUnwrap(menu(host, containing: "Haiku"))
            let expected = ["Opus", "Sonnet", "Default (Sonnet)", "Haiku", "Default (Sonnet)"]
            XCTAssertEqual(models.titleOfSelectedItem, expected[index])
            XCTAssertFalse(window.isVisible)
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: out).appendingPathComponent("frame\(index).png"))
        }

        try await shot(0, "In Settings → AI → Connections, choose a default plan.", select: AIEngine.plan.label)
        XCTAssertEqual(AIRoute.pickedDefault(d), .plan)
        try await shot(1, "Choose the model for each plan. Here Claude uses Sonnet.", select: "Sonnet")
        XCTAssertEqual(AIRoute.planModel(.plan, d), "sonnet")
        try await shot(2, "Open Scripts. Default follows your plan’s model.")
        try await shot(3, "Pick Haiku to change Scripts alone.", select: "Haiku")
        XCTAssertEqual(AIRoute.model(.scripts, .plan, d), "haiku")
        XCTAssertEqual(AIRoute.model(.cleanUp, .plan, d), "sonnet")
        try await shot(4, "Choose Default again to follow your plan.", select: "Default (Sonnet)")
        XCTAssertNil(d.string(forKey: AIRoute.modelKey(.scripts, .plan)))
    }
}
