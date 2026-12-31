import Agents
import AppKit
import Document
@testable import Recorder
import SwiftUI
import XCTest

/// Only scripts/film/take-review.sh runs this. Capture the panel, never the display.
@MainActor
final class TakeReviewFilm: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    func testFrames() async throws {
        guard let out = ProcessInfo.processInfo.environment["REVIEW_FRAMES"] else { throw XCTSkip("no REVIEW_FRAMES") }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: dir) }
        let model = AppModel(engine: PretendEngine())
        let room = LibraryModel(find: { nil }, old: { [] })
        room.show(.all)
        await room.settle()
        let library = TakeLibrary(root: dir)
        var samples: [TakeItem] = []
        let titles = ["Window light", "Desk setup", "Camera test"]
        let lines = ["Turn the desk toward the window for softer shadows.", "Move the monitor back to give the camera more room.", "Compare the two lenses before buying a camera."]
        for i in titles.indices {
            let movie = try await DrawnTakes.make(dir, i, title: titles[i], wide: true, seconds: 8)
            try Meeting.change(movie) { $0.summary = lines[i] }
            if i == 2 {
                var edit = try Edit.load(for: movie), timeline = Timeline()
                timeline.cuts = [.init(start: 1, end: 3, why: "Pause")]
                edit.timeline = timeline
                try edit.save(for: movie)
                try TakeProgress(plan: .editing).save(for: movie)
            }
            samples.append(await TakeLibrary.item(movie))
        }
        let originals = try samples.map { try Data(contentsOf: $0.movie) }
        room.use(samples)
        await room.settle()
        func grid() -> some View { ClipsRoom(model: model, library: room, place: .all).frame(width: 1020, height: 550) }
        @MainActor func shot(_ index: Int, _ caption: String, _ content: some View) async throws {
            let size = CGSize(width: 1152, height: [5, 6, 12].contains(index) ? 820 : 648)
            let view = VStack(spacing: 0) {
                content.padding(16).background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 18))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(caption).font(.system(size: 24, weight: .semibold))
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
            try await Task.sleep(for: .milliseconds(650))
            XCTAssertFalse(window.isVisible)
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: out).appendingPathComponent("frame\(index).png"))
        }

        try await shot(0, "Compare the recorded time, cuts and saved words in All footage.", grid())
        try library.review([samples[2]]) { $0.rating = .pick }
        try library.review([samples[0]]) { $0.rating = .pass; $0.plan = .noEdit }
        for i in samples.indices { samples[i] = await TakeLibrary.item(samples[i].movie) }
        room.use(samples)
        XCTAssertEqual(samples[0].stage, .noEdit)
        XCTAssertEqual(samples[2].cuts, 1)
        try await shot(1, "Click a thumb to Pick or Pass. Click it again to clear.", grid())
        room.workflow = .picks
        XCTAssertEqual(room.rows(.all).map(\.clip.id), [samples[2].id])
        try await shot(2, "Choose Picks to see your shortlist.", grid())
        room.workflow = .editing
        XCTAssertEqual(room.rows(.all).map(\.clip.id), [samples[2].id])
        try await shot(3, "Resume edit returns to the cut. New shoot starts a separate take.", grid())
        room.workflow = .current
        room.pickAll(samples.prefix(2).map(\.id))
        try await shot(4, "Select the circles, then use Mark or type a tag and press Return.", grid())
        let wasAll = library.all, project = library.current
        defer { library.all = wasAll; library.current = project }
        library.all = true
        library.reload()
        for _ in 0..<100 where library.pictures.count < 3 { try await Task.sleep(for: .milliseconds(35)) }
        XCTAssertEqual(library.shown.count, 3)
        try await shot(5, "Cutting room", TakesList(model: model, library: library).frame(width: 900, height: 700))
        try await shot(6, "Narrow width", TakesList(model: model, library: library).frame(width: 490, height: 700))
        try await shot(7, "Click circles to select. Group makes a project. Stack keeps separate edits.", grid())
        room.pickNone()
        let stack = TakeProgress.Stack(id: UUID(), title: "Lighting alternatives")
        try library.review(Array(samples.prefix(2))) { $0.stack = stack }
        func refresh() async {
            for i in samples.indices { samples[i] = await TakeLibrary.item(samples[i].movie) }
            room.use(samples)
        }
        await refresh()
        XCTAssertEqual(room.groups(room.rows(.all)).first?.title, stack.title)
        try await shot(8, "Name the stack. Each recording still opens with its own title and edits.", grid())
        try library.review([samples[2]]) { $0.pinned = true }
        await refresh()
        XCTAssertEqual(room.groups(room.rows(.all)).first?.id, "Pinned")
        try await shot(9, "Hover and click the pin to keep a take at the top. Click again to unpin.", grid())
        try library.review(samples) { $0.pinned = nil; $0.stack = nil }
        await refresh()
        _ = try library.addProject("Short films", open: false)
        _ = try library.addProject("Camera notes", open: false)
        for _ in 0..<100 where library.groups.count != 1 { try await Task.sleep(for: .milliseconds(25)) }
        let drag = TakeOrganizer()
        drag.capture(samples[0], selection: [])
        func tray(_ w: CGFloat, _ h: CGFloat) -> some View {
            TakesList(model: model, library: library, organizer: drag).frame(width: w, height: h)
        }
        try await shot(10, "Drag to a folder at the top. Trash always asks before moving a take.", tray(1040, 550))
        XCTAssertTrue(drag.dragging.isEmpty)
        drag.capture(samples[0], selection: [])
        try await shot(12, "Narrow drag targets", tray(485, 700))
        drag.capture(samples[0], selection: [])
        drag.pair(with: samples[1])
        XCTAssertEqual(drag.pending.map(\.id), samples.prefix(2).map(\.id))
        XCTAssertEqual(drag.naming, .project)
        XCTAssertTrue(drag.dragging.isEmpty)
        let projectName = try library.addProject("Light study", open: false)
        try library.move(drag.pending, to: projectName)
        for _ in 0..<150 where library.counts[projectName] != 2 { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertEqual(library.counts[projectName], 2)
        try await shot(11, "Drop on another take and name a project for both. Light study now has two.", TakesList(model: model, library: library).frame(width: 1040, height: 550))
        XCTAssertEqual(try samples.map { try Data(contentsOf: library.now($0.movie)) }, originals)
    }
}
