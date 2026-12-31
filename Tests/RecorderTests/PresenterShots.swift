import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
import SwiftUI
import XCTest

/// Pictures of presenter mode's button, the pill, the View row and its views, for a person to look at. Only when RECORDER_SHOTS names a folder.
/// No window is on the screen and nothing of the screen is recorded.
@MainActor
final class PresenterShots: XCTestCase {
    private var dir: URL!, out: URL!

    override func setUp() async throws {
        guard let folder = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        out = URL(fileURLWithPath: folder)
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("presenter-shots-\(UUID().uuidString)")
    }
    override func tearDown() async throws { if let dir { try? FileManager.default.removeItem(at: dir) } }

    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    /// In a window that is never shown.
    private func save(_ view: some View, _ name: String, size: CGSize? = nil, wait: Double = 0.4) async throws {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size ?? host.fittingSize)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(wait))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
    }

    func testTheButtonAndThePill() async throws {
        let engine = PretendEngine(), model = AppModel(engine: engine), present = model.present
        let was = UserDefaults.standard.object(forKey: "presentMonitors")
        defer { UserDefaults.standard.set(was, forKey: "presentMonitors") }
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        let desk = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 0, width: 1920, height: 1050))
        present.there = { [desk] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        var go = false
        present.share = { _ in
            while !go { try await Task.sleep(for: .milliseconds(20)) }
            model.scene.screen.onChange?(desk.frame.size, nil)
        }
        present.unshare = { model.scene.screen.onChange?(nil, nil) }
        func buttons(_ name: String) async throws {
            try await save(HStack(alignment: .top, spacing: 24) {
                // As wide as it is in the bar of a room.
                PresenterModeButton(present: present, big: true, line: StartWay.presenter.line).frame(width: 290, height: 84)
                PresenterModeButton(present: present)
            }.padding(24).background(Color(white: 0.12)), name)
        }
        present.offer()
        try await save(PresentChoices(present: present).background(Color(white: 0.12)), "presenter-entry")
        try await buttons("button-before-a-take")
        // In the bar of the room, as wide as it gets there, at a usual window and the smallest.
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        model.room = .record
        for (name, size) in [("bar", CGSize(width: 1440, height: 900)), ("bar-small", Fit.smallest)] {
            try await StartShots.save(StartShots.window(model, size).environment(\.colorScheme, .dark), size, name, out.path)
        }
        model.record()
        try await buttons("button-in-a-take")
        present.toggle(); present.startTicked()
        try await buttons("button-starting")
        go = true
        for _ in 0..<400 where !present.isOn { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(present.isOn)
        try await buttons("button-on")
        for (name, chat) in [("pill", false), ("pill-with-chat", true)] {
            try await save(PresentPill(chat: chat, model: present, clock: model.clock).padding(20).background(Color(white: 0.45)), name)
        }
        for (name, chat, busy) in [("pill-presenting", false, nil), ("pill-presenting-with-chat", true, nil), ("pill-starting", false, "Starting"), ("pill-saving", false, "Saving")] as [(String, Bool, String?)] {
            try await save(PresentPill(taking: false, busy: busy, chat: chat, model: present, clock: model.clock).padding(20).background(Color(white: 0.45)), name)
        }
        // What opens from the pill, with its way out at the foot.
        present.setOpen(.all)
        try await save(PresentDrop(open: .all(present.controlsState, height: 372), model: present).padding(20).background(Color(white: 0.45)), "pill-open")
        model.cancelTake()
        try await Task.sleep(for: .milliseconds(200))
        present.menu.present = nil
        SnippetModel.shared.pose(.idle)
    }

    func testTheViewRowAndItsViews() async throws {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 1280, height: 720), screen: CGSize(width: 1280, height: 800), seconds: 24, codec: .h264)
        let has: [CardSource] = [.me, .screen(0)], me = SceneLayout(), round = me.arranged(.round, has: has, .wide)
        try SceneFile(frame: .wide, changes: [.init(at: 0, scene: me), .init(at: 4, scene: round, presenter: true), .init(at: 11, scene: me.arranged(.beside, has: has, .wide), presenter: true),
                                              .init(at: 16, scene: me, presenter: false), .init(at: 20, scene: me.arranged(.solo, has: has, main: .screen(0), .wide))]).save(for: movie)
        let edit = EditorModel(await TakeLibrary.item(movie))
        defer { edit.close() }
        for _ in 0..<200 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(edit.player.isMuted, "tests make no sound")
        edit.seek(6)
        try await save(LayoutPicker(edit: edit, time: 6).kitSheet().background(Color(white: 0.16)), "views", wait: 1)

        let model = AppModel.shared, room = model.room, tab = UserDefaults.standard.object(forKey: "editTab")
        defer {
            model.edit = nil
            model.room = room
            UserDefaults.standard.set(tab, forKey: "editTab")
            for tall in [false, true] { EditorTileStore.reset(tall: tall) }
        }
        model.edit = edit
        model.room = .cutting
        typealias Row = EditorTiles.Row
        let layouts: [(String, EditorTiles?, CGSize)] = [
            ("row-default", nil, CGSize(width: 1500, height: 920)),
            ("row-half", EditorTiles(rows: [Row(tiles: [.picture, .words], even: true), Row(tiles: [.inspector, .timeline], even: true), Row(tiles: [.tools])]), CGSize(width: 1400, height: 880)),
            ("row-third", EditorTiles(rows: [Row(tiles: [.words, .picture, .timeline], even: true), Row(tiles: [.inspector, .tools], even: true)]), CGSize(width: 1400, height: 880)),
            ("row-small", EditorTiles(rows: [Row(tiles: [.words, .timeline], even: true), Row(tiles: [.picture, .inspector], even: true), Row(tiles: [.tools])], sizes: [.timeline: .small, .picture: .small, .tools: .small]), Fit.smallest),
            ("row-default-small", nil, Fit.smallest),
        ]
        for (name, tiles, size) in layouts {
            for tall in [false, true] { if let tiles { EditorTileStore.save(tiles, tall: tall) } else { EditorTileStore.reset(tall: tall) } }
            let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
            try await save(view.frame(width: size.width, height: size.height).ignoresSafeArea(), name, size: size, wait: 1)
        }
    }
}
