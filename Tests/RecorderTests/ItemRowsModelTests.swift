@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// The rows of items in the editor: what they show, and Hide, Show and Switch as one undo step each. Short made-up takes, and nothing is heard.
@MainActor
final class ItemRowsModelTests: XCTestCase {
    private var dir: URL!
    private var edit: EditorModel?

    override func setUp() async throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent("item-rows-\(UUID().uuidString)") }
    override func tearDown() async throws {
        edit?.close()
        edit = nil
        try? FileManager.default.removeItem(at: dir)
    }

    private let sam = CardSource.guest("g")

    /// 8 seconds with two screens. `late`: a guest called Sam has a picture from then on.
    private func open(_ changes: [SceneFile.Change], late: Double? = nil, screens: Int = 2) async throws -> EditorModel {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 640, height: 360), screen: nil, seconds: 8, codec: .h264)
        for n in 0..<screens {
            let size = CGSize(width: n == 0 ? 640 : 800, height: 360), picture = SizedTakes.buffer(SizedTakes.screen(size))
            try await LayerRenderTests.movie(SceneFile.monitorURL(for: movie, n), size: size, codec: .h264, seconds: 8, fps: 10) { _ in picture }
        }
        try SceneFile(frame: .wide, changes: changes).save(for: movie)
        var guest: URL?
        if let late {
            let picture = SizedTakes.buffer(SizedTakes.screen(CGSize(width: 640, height: 360)))
            let file = movie.deletingLastPathComponent().appendingPathComponent("guest.mov")
            try await LayerRenderTests.movie(file, size: CGSize(width: 640, height: 360), codec: .h264, seconds: 8 - late, fps: 10) { _ in picture }
            var saved = try Edit.load(for: movie), t = Timeline()
            t.guests = [Guest(id: "g", name: "Sam", pictures: [movie.lastPathComponent: [.init(file: file.lastPathComponent, offset: -late, length: 8 - late)]])]
            saved.timeline = t
            try saved.save(for: movie)
            guest = file
        }
        var item = await TakeLibrary.item(movie)
        if guest != nil { item.podcast = true }
        let e = EditorModel(item)
        edit = e
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func bars(_ e: EditorModel, _ source: CardSource, _ state: ItemRows.State = .shown) -> [[Double]] {
        (e.itemData.stretches[source] ?? []).filter { $0.state == state }.map { [($0.range.start * 10).rounded() / 10, ($0.range.end * 10).rounded() / 10] }
    }

    private func shown(_ e: EditorModel, at t: Double) -> Set<CardSource> { Set(e.layout(at: t)?.scene.shownCards ?? [.me]) }

    /// The mouse is on the second monitor from 2 to 4 and from 6 on.
    private func follow(_ has: [CardSource]) -> [SceneFile.Change] {
        let one = SceneLayout().arranged(.round, has: has, main: .screen(0), .wide), other = one.turned(to: .screen(1))
        return [.init(at: 0, scene: one), .init(at: 2, scene: other), .init(at: 4, scene: one), .init(at: 6, scene: other)]
    }

    func testARowForEachPersonAndScreen() async throws {
        let has: [CardSource] = [.me, sam, .screen(0), .screen(1)]
        let e = try await open(follow(has), late: 3)
        XCTAssertEqual(e.itemRows.map(\.name), ["Me", "Sam", "Screen 1", "Screen 2"])
        XCTAssertEqual(e.itemRows.map(\.screen), [false, false, true, true])
        XCTAssertEqual(bars(e, .me), [[0, 8]], "Neighbours that show it are one bar")
        XCTAssertEqual(bars(e, sam), [[3, 8]])
        XCTAssertEqual(bars(e, sam, .none), [[0, 3]], "They came later")
        XCTAssertEqual(bars(e, .screen(0)), [[0, 2], [4, 6]])
        XCTAssertEqual(bars(e, .screen(1), .hidden), [[0, 2], [4, 6]])
    }

    func testOnlyOneItemHasNoRows() async throws {
        let e = try await open([.init(at: 0, scene: SceneLayout())], screens: 0)
        XCTAssertEqual(e.itemRows, [])
    }

    func testHidingABarOverSeveralLayoutsIsOneStep() async throws {
        let has: [CardSource] = [.me, sam, .screen(0), .screen(1)]
        let e = try await open(follow(has), late: 3)
        let before = e.timeline
        e.seek(1)
        e.pickBar(sam, at: 5)
        XCTAssertEqual(e.pickedBar?.range.start ?? 0, 3, accuracy: 0.05, "The one it was picked in, not the one at the playhead")
        XCTAssertTrue(e.canHideCard(sam))
        e.deleteSelection()
        XCTAssertEqual(bars(e, sam), [])
        XCTAssertEqual(bars(e, sam, .hidden), [[3, 8]])
        XCTAssertNil(e.selection)
        XCTAssertEqual(e.undoName, "Hide Sam")
        XCTAssertEqual(bars(e, .screen(0)), [[0, 2], [4, 6]], "The others stay")
        e.undo()
        XCTAssertEqual(e.timeline, before, "One step")
    }

    func testHidingOneBarLeavesTheOthers() async throws {
        let has: [CardSource] = [.me, .screen(0), .screen(1)]
        let e = try await open(follow(has))
        e.pickBar(.screen(0), at: 5)
        e.hideCard(.screen(0))
        XCTAssertEqual(bars(e, .screen(0)), [[0, 2]])
        XCTAssertEqual(shown(e, at: 5), [.me])
        XCTAssertEqual(shown(e, at: 1), [.me, .screen(0)])
        XCTAssertEqual(shown(e, at: 7), [.me, .screen(1)])
    }

    func testTheLastOneStays() async throws {
        let only = SceneLayout().arranged(.solo, has: [.me, .screen(0)], main: .screen(0), .wide)
        let e = try await open([.init(at: 0, scene: only)], screens: 1)
        XCTAssertEqual(e.itemRows.map(\.name), ["Me", "Screen"])
        e.pickBar(.screen(0), at: 2)
        XCTAssertFalse(e.canHideCard(.screen(0)))
        let before = e.timeline
        e.deleteSelection()
        XCTAssertEqual(e.timeline, before)
    }

    func testSwitchingAndShowingAtASpot() async throws {
        let has: [CardSource] = [.me, .screen(0), .screen(1)]
        let e = try await open(follow(has))
        let before = e.timeline
        XCTAssertEqual(e.offer(.screen(1), at: 1)?.move, .switchTo)
        XCTAssertEqual(e.offer(.screen(1), at: 1)?.range, .init(start: 0, end: 2), "As long as what will change")
        XCTAssertNil(e.offer(.screen(0), at: 1), "It shows there")
        e.takeOffer(.screen(1), at: 1)
        XCTAssertEqual(e.undoName, "Switch to Screen 2")
        XCTAssertEqual(bars(e, .screen(1)), [[0, 4], [6, 8]])
        XCTAssertEqual(bars(e, .screen(0)), [[4, 6]])
        XCTAssertEqual(e.selection, .card(.screen(1)))
        XCTAssertEqual(e.pickedBar?.range, .init(start: 0, end: 4), "The new bar is picked")
        e.undo()
        XCTAssertEqual(e.timeline, before)
    }

    func testAddingAGuestOnlyAsFarAsTheyWereRecorded() async throws {
        let side = SceneLayout().arranged(.round, has: [.me, .screen(0)], .wide)
        let e = try await open([.init(at: 0, scene: side)], late: 3, screens: 1)
        XCTAssertNil(e.offer(sam, at: 1), "Nothing shows on stripes")
        XCTAssertEqual(e.offer(sam, at: 5)?.move, .add)
        XCTAssertEqual(e.offer(sam, at: 5)?.range.start ?? 0, 3, accuracy: 0.05)
        e.takeOffer(sam, at: 5)
        XCTAssertEqual(e.undoName, "Add Sam")
        XCTAssertEqual(bars(e, sam), [[3, 8]])
        XCTAssertEqual(shown(e, at: 1), [.me, .screen(0)], "Before they came, the layout is as it was")
        XCTAssertEqual(shown(e, at: 5), [.me, sam, .screen(0)])
    }

    func testShowBothScreens() async throws {
        let has: [CardSource] = [.me, .screen(0), .screen(1)]
        let e = try await open(follow(has))
        XCTAssertNil(e.showAllScreens, "Nothing is picked")
        e.pickBar(.screen(1), at: 3)
        XCTAssertEqual(e.showAllScreens?.title, "Show both screens")
        e.showOtherScreens()
        XCTAssertEqual(e.undoName, "Show Both Screens")
        XCTAssertEqual(shown(e, at: 3), [.me, .screen(0), .screen(1)])
        XCTAssertEqual(shown(e, at: 1), [.me, .screen(0)], "Only there")
        XCTAssertEqual(e.layout(at: 3)?.scene.mainScreen, .screen(1), "The one that showed stays the main one")
        XCTAssertNil(e.showAllScreens, "Both show")
    }

    /// In a screen recording the main picture is the screen, and camera 2 is you.
    func testAScreenRecordingWithYourFace() async throws {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 640, height: 400), screen: nil, seconds: 8, codec: .h264)
        let face = movie.deletingLastPathComponent().appendingPathComponent("face.mov"), picture = SizedTakes.buffer(SizedTakes.screen(CGSize(width: 640, height: 360)))
        try await LayerRenderTests.movie(face, size: CGSize(width: 640, height: 360), codec: .h264, seconds: 8, fps: 10) { _ in picture }
        try SceneFile(frame: .wide, changes: [.init(at: 0, scene: SceneLayout())]).save(for: movie)
        var saved = try Edit.load(for: movie), t = Timeline()
        t.angles = [movie.lastPathComponent: [.init(file: face.lastPathComponent, offset: 0, length: 8)]]
        saved.timeline = t
        try saved.save(for: movie)
        var item = await TakeLibrary.item(movie)
        item.ofScreen = true
        let e = EditorModel(item)
        edit = e
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(e.itemRows.map(\.name), ["Me", "Screen"])
        XCTAssertEqual(e.itemRows.map(\.screen), [false, true])
        XCTAssertEqual(e.offer(.camera2, at: 2)?.move, .add)
        e.takeOffer(.camera2, at: 2)
        XCTAssertEqual(e.layout(at: 2).flatMap { e.layoutName($0.scene) }, "Me in the corner")
        e.pickBar(.me, at: 2)
        e.hideCard(.me)
        XCTAssertEqual(e.layout(at: 2)?.scene.shownCards, [.camera2], "The screen is hidden, and you fill the picture")
        XCTAssertEqual(e.offer(.me, at: 2)?.move, .show)
        e.takeOffer(.me, at: 2)
        XCTAssertEqual(shown(e, at: 2), [.me, .camera2])
        XCTAssertEqual(e.layout(at: 2)?.scene.card(.me)?.whole, true, "The screen is not cut to fit")
    }

    /// Presses and drags on the rows, as the mouse would do them. The take is 8 seconds on 800 points.
    func testClicksAndDragsOnTheRows() async throws {
        let has: [CardSource] = [.me, .screen(0), .screen(1)]
        let e = try await open(follow(has))
        let timeline = EditTimeline(edit: e)
        XCTAssertEqual(timeline.shownRows.map(\.name), ["Me", "Screen 1", "Screen 2"])
        func at(_ t: Double, _ row: Int) -> CGPoint { CGPoint(x: t * 100, y: timeline.itemsTop + (Double(row) + 0.5) * EditTimeline.blurRow) }
        func click(_ p: CGPoint) { timeline.dragged(p, p, 800, keys: []); timeline.dropped(p, p, 800) }
        let before = e.timeline

        click(at(5, 1))
        XCTAssertEqual(e.selection, .card(.screen(0)), "A click on a bar only selects")
        XCTAssertEqual(e.pickedBar?.range, .init(start: 4, end: 6))
        XCTAssertEqual(e.head.recorded, 5, accuracy: 0.05, "and the playhead goes there")
        XCTAssertEqual(e.timeline, before)

        timeline.dragged(at(1, 2), at(3.5, 2), 800, keys: [])
        timeline.dropped(at(1, 2), at(3.5, 2), 800)
        XCTAssertEqual(e.head.recorded, 3.5, accuracy: 0.05, "A plain drag moves the playhead")
        XCTAssertEqual(e.timeline, before, "also from an empty stretch")

        click(at(1, 2))
        XCTAssertEqual(e.undoName, "Switch to Screen 2")
        XCTAssertEqual(e.selection, .card(.screen(1)))
        e.undo()
        XCTAssertEqual(e.timeline, before)

        // The end of a bar is the end of its layout: dragging it does what the Layout row does there.
        let end = CGPoint(x: 600, y: at(0, 1).y)
        timeline.dragged(end, CGPoint(x: 650, y: end.y), 800, keys: [])
        timeline.dropped(end, CGPoint(x: 650, y: end.y), 800)
        XCTAssertEqual(e.undoName, "Move Layout")
        let moved = e.timeline
        e.undo()
        let onLayout = CGPoint(x: 600, y: timeline.layoutTop + 5)
        timeline.dragged(onLayout, CGPoint(x: 650, y: onLayout.y), 800, keys: [])
        timeline.dropped(onLayout, CGPoint(x: 650, y: onLayout.y), 800)
        XCTAssertEqual(e.timeline, moved, "The same as on the Layout row")
        e.undo()

        // A click on an end picks the bar.
        e.selection = nil
        click(end)
        XCTAssertNotNil(e.pickedBar)
        XCTAssertEqual(e.timeline, before)
    }

    private func shoot(_ view: some View, _ name: String, _ size: CGSize, _ out: URL) async throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .top).background(Color(white: 0.13)).preferredColorScheme(.dark))
        let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1.5))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: out.appendingPathComponent("\(name).png"))
    }

    /// Pictures of the timeline, drawn where nobody sees them, for a look at it. Only with ITEM_SHOTS.
    func testPictures() async throws {
        guard let folder = ProcessInfo.processInfo.environment["ITEM_SHOTS"] else { throw XCTSkip("no ITEM_SHOTS") }
        let out = URL(fileURLWithPath: folder)
        _ = NSApplication.shared
        defer { UserDefaults.standard.removeObject(forKey: "timelineItems") }
        UserDefaults.standard.removeObject(forKey: "timelineItems")
        let has: [CardSource] = [.me, sam, .screen(0), .screen(1)]
        var changes = follow(has)
        changes[2].scene = changes[2].scene.hiding(.me, has: has, .wide)
        changes[3].scene = changes[3].scene.hiding(sam, has: has, .wide)
        let e = try await open(changes, late: 3)
        let size = CGSize(width: 1100, height: 330)
        e.seek(5)
        try await shoot(EditTimeline(edit: e), "rows", size, out)
        e.pickBar(sam, at: 4)
        try await shoot(EditTimeline(edit: e), "rows-picked", size, out)
        e.pickBar(.screen(1), at: 3)
        // The tools with a screen picked: Hide, and the other screen too.
        try await shoot(EditorBar(model: .shared, edit: e), "tools", CGSize(width: 1100, height: 180), out)
        try await shoot(EditorBar(model: .shared, edit: e).environment(\.tile, TileRoom(width: 400)), "tools-narrow", CGSize(width: 400, height: 260), out)
        let timeline = EditTimeline(edit: e)
        // The mouse over an empty stretch: the dashed outline says what a click does.
        timeline.hover(CGPoint(x: 80, y: timeline.itemsTop + 3.5 * EditTimeline.blurRow), 940, keys: [])
        try await shoot(EditTimeline(edit: e), "rows-switch", size, out)
        timeline.hover(CGPoint(x: 820, y: timeline.itemsTop + 1.5 * EditTimeline.blurRow), 940, keys: [])
        try await shoot(EditTimeline(edit: e), "rows-add", size, out)
        // Away from the rows again.
        timeline.hover(CGPoint(x: 400, y: 10), 940, keys: [])
        UserDefaults.standard.set(false, forKey: "timelineItems")
        try await shoot(EditTimeline(edit: e), "rows-folded", size, out)
        UserDefaults.standard.removeObject(forKey: "timelineItems")
        try await shoot(EditTimeline(edit: e).environment(\.tile, TileRoom(width: 400)), "rows-narrow", CGSize(width: 400, height: 330), out)
    }

    func testShortNamesForANarrowTimeline() {
        func short(_ name: String, screen: Bool) -> String { EditTimeline.short(.init(source: screen ? .screen(0) : sam, name: name, screen: screen, stretches: [])) }
        XCTAssertEqual(short("sam", screen: false), "S")
        XCTAssertEqual(short("Screen 2", screen: true), "2")
        XCTAssertEqual(short("Screen", screen: true), "S")
        XCTAssertEqual(short("", screen: false), "")
        // A person's name with a number at its end is still a person.
        XCTAssertEqual(short("Guest 2", screen: false), "G")
    }

    func testPictureOfACameraOnlyTake() async throws {
        guard let folder = ProcessInfo.processInfo.environment["ITEM_SHOTS"] else { throw XCTSkip("no ITEM_SHOTS") }
        _ = NSApplication.shared
        let e = try await open([.init(at: 0, scene: SceneLayout())], screens: 0)
        try await shoot(EditTimeline(edit: e), "camera-only", CGSize(width: 1100, height: 330), URL(fileURLWithPath: folder))
    }
}
