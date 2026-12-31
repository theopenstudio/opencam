import AppKit
import Document
@testable import Recorder
import SwiftUI
import XCTest

/// Only scripts/film/version-history.sh runs this. Capture the panel, never the display.
@MainActor
final class VersionHistoryFilm: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    func testFrames() async throws {
        guard let out = ProcessInfo.processInfo.environment["VERSION_FRAMES"] else { throw XCTSkip("no VERSION_FRAMES") }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: dir) }
        let movie = try await DrawnTakes.make(dir, 1, title: "Window light", wide: true, seconds: 8)
        let edit = EditorModel(await TakeLibrary.item(movie), kits: NoteKitStore(defaults: defaults))
        defer { edit.close() }
        XCTAssertTrue(edit.player.isMuted)
        for _ in 0..<300 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
        _ = try XCTUnwrap(edit.media)

        XCTAssertTrue(edit.ready)
        let model = AppModel(engine: PretendEngine())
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
            .defaultAppStorage(defaults).preferredColorScheme(.dark)
            let host = NSHostingView(rootView: view)
            let window = Sharp(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(1400))
            XCTAssertFalse(window.isVisible)
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: out).appendingPathComponent("frame\(index).png"))
        }

        let original = try Data(contentsOf: movie)
        try await shot(0, "Choose Project, then New Project… or an existing folder. Click Done.", FinishTake(model: model, take: edit.take))
        model.use(edit)
        defer { model.closeEditor() }
        let first = try model.saveVersion(edit.take, name: "First cut")
        try await shot(1, "Save version keeps this edit under a name.", EditorHeader(model: model, edit: edit).frame(width: 900))
        var caption = Layer(.caption, start: 0, end: 7, by: "you")
        caption.words = "Window light"
        caption.box = .init(x: 0.1, y: 0.6, width: 0.8, height: 0.3)
        edit.change("Trim and caption") {
            $0.cuts = [.init(start: 0, end: 3, why: "Trim")]
            $0.layers = [caption]
        }
        XCTAssertTrue(edit.versionChanged)
        try await shot(2, "Changed means your edit differs. Click First cut and choose Version history.", EditorHeader(model: model, edit: edit).frame(width: 900))
        let live = try model.versionSnapshot(edit.take)
        let preview = try await VersionFrame.read(movie, live, at: 0)
        XCTAssertEqual(preview.length, 5, accuracy: 0.2)
        try await shot(3, "Compare the pictures. Open version switches back and saves your changes.", VersionHistory(edit: edit, live: live) { _ in })
        let kept = try model.openVersion(first.id, of: edit.take)
        XCTAssertNotNil(kept)
        XCTAssertEqual(try Data(contentsOf: movie), original)
    }
}
