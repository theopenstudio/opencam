import AppKit
import Assist
import Document
@testable import Recorder
import SwiftUI
import XCTest

/// Only scripts/film/suggest-notes.sh runs this. Capture the panel, never the display.
@MainActor
final class SuggestNotesFilm: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    func testFrames() async throws {
        guard let out = ProcessInfo.processInfo.environment["SUGGEST_FRAMES"] else { throw XCTSkip("no SUGGEST_FRAMES") }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        AIRoute.followPlan(.plan, defaults)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: dir) }
        let movie = try await DrawnTakes.make(dir, 1, title: "Window light", wide: true, seconds: 80)
        let edit = EditorModel(await TakeLibrary.item(movie), kits: NoteKitStore(defaults: defaults))
        defer { edit.close() }
        XCTAssertTrue(edit.player.isMuted)
        for _ in 0..<300 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
        _ = try XCTUnwrap(edit.media)
        await edit.loadWords()
        XCTAssertTrue(edit.ready)
        let model = AppModel(engine: PretendEngine())
        let review = edit.overlaySuggestions
        review.direction = "Show how to use window light."
        let panel = OverlaysPanel(model: model, edit: edit, jobs: model.jobs)
        @MainActor func shot(_ index: Int, _ caption: String, _ content: some View) async throws {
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
            .defaultAppStorage(defaults).environment(\.stubbed, defaults).preferredColorScheme(.dark)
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

        review.showStyle = true
        review.style.motion = "Soft fades"
        review.style.logos = "One logo at a time"
        try await shot(0, "Under AI Review, set your overlay style.", panel.frame(width: 440, height: 430))
        review.showStyle = false
        try await shot(1, "Choose timing and write a prompt, then click Suggest Notes.", panel.frame(width: 440, height: 430))
        let pass = OverlayPass(edit.said, in: edit.timeline, length: edit.length)
        XCTAssertEqual(pass.batches.count, 2)
        @MainActor @Sendable func arriving() async throws {
            XCTAssertEqual(review.drafts.count, 1)
            try await shot(2, "Review each idea as it arrives.", panel.frame(width: 360, height: 380))
        }
        review.start(pass) {
            .init(run: { _, input, _ in
                if input.contains("Okay") {
                    return Data(#"{"notes":[{"index":24,"type":"headline","text":"Add the headline “Light before gear”","duration":4}]}"#.utf8)
                }
                try await arriving()
                return Data(#"{"notes":[{"index":0,"type":"broll","text":"Cut to a desk facing a window","duration":4}]}"#.utf8)
            }, skill: "")
        }
        await review.task?.value
        XCTAssertEqual(review.drafts.count, 2)
        let drafts = panel.frame(width: 440, height: 430)

        let first = try XCTUnwrap(review.drafts.first)
        review.showChat = true
        review.selection = [first.id]
        review.request = "Make the headline shorter."
        try await shot(3, "Choose Revise notes, check a number, then ask for a change.", drafts)
        review.send {
            .init(run: { _, _, _ in
                Data(#"{"answer":"I shortened the headline to two words.","changes":[{"number":1,"type":"headline","text":"Add the headline “Window light”"}]}"#.utf8)
            }, skill: "")
        }
        await review.task?.value
        XCTAssertEqual(review.turns.count, 1)
        review.showChat = false
        review.approve(first.id)
        XCTAssertEqual(review.approved.map(\.id), [first.id])
        try await shot(4, "Click Approve on one note or Approve All for every valid note.", drafts)
        review.approveAll()
        let approvedIDs = review.drafts.map(\.id)
        XCTAssertEqual(review.approved.map(\.id), approvedIDs)
        try await shot(5, "Click Make Approved Overlays.", drafts)
        let brief = OverlayBrief(edit.timeline, take: movie, length: edit.length, suggestions: (review.session, review.approved))
        XCTAssertEqual(Set(brief.sent.map(\.id)), Set(approvedIDs))
        try await shot(6, "Check the approved notes before you click Start.",
                       OverlaySheet(brief: brief, kit: .standard, turnsOn: false, start: {}, close: {}).fixedSize())
    }
}
