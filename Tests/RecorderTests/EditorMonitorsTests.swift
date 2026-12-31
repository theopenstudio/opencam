import AppKit
import AVFoundation
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// The editor with several monitors in one take. Short made-up takes, and nothing is heard.
@MainActor
final class EditorMonitorsTests: XCTestCase {
    private var dir: URL!
    private var edit: EditorModel?

    override func setUp() async throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent("monitors-\(UUID().uuidString)") }
    override func tearDown() async throws {
        edit?.close()
        edit = nil
        try? FileManager.default.removeItem(at: dir)
    }

    private static let camera = CGSize(width: 640, height: 360), first = CGSize(width: 640, height: 400), second = CGSize(width: 800, height: 360)
    private let two: [CardSource] = [.me, .screen(0), .screen(1)]

    /// Follow my mouse, as recorded: the mouse is on the second monitor from 2 to 4 and from 6 on.
    private func follow() -> [SceneFile.Change] {
        let one = SceneLayout().arranged(.round, has: two, main: .screen(0), .wide), other = one.turned(to: .screen(1))
        return [.init(at: 0, scene: one), .init(at: 2, scene: other), .init(at: 4, scene: one), .init(at: 6, scene: other)]
    }

    /// `screens`: how long the file of each monitor is.
    private func open(_ changes: [SceneFile.Change], screens: [Double] = [8, 8],
                      mouse: [SceneFile.PointerChange]? = nil, desk: Bool = false) async throws -> EditorModel {
        let movie = try await SizedTakes.make(dir, camera: Self.camera, screen: nil, seconds: 8, codec: .h264)
        for (n, seconds) in screens.enumerated() {
            let size = n == 0 ? Self.first : Self.second, picture = SizedTakes.buffer(SizedTakes.screen(size))
            try await LayerRenderTests.movie(SceneFile.monitorURL(for: movie, n), size: size, codec: .h264, seconds: seconds, fps: 10) { _ in picture }
        }
        var file = SceneFile(frame: .wide, changes: changes)
        if desk { file.filmed = [.init(screen: 1, kind: .desk)] }
        file.pointerHistory = mouse
        try file.save(for: movie)
        let e = EditorModel(await TakeLibrary.item(movie))
        edit = e
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func changes(_ e: EditorModel) -> [SceneFile.Change] { e.layout(at: 0)!.media.layouts(e.timeline).changes }
    private func mains(_ e: EditorModel) -> [CardSource?] { [1.0, 3, 5, 7].map { e.layout(at: $0)!.scene.mainScreen } }
    private func place(_ source: CardSource, _ e: EditorModel) -> SceneLayout.Place? { e.cardStage?.places.first { $0.source == source } }

    func testFocusAndRestoreOnlyTheCurrentView() async throws {
        let e = try await open(follow())
        let original = changes(e)
        XCTAssertEqual(Set(e.focusableSources(at: 3)), Set(two))
        e.focusSource(.screen(0), at: 3)
        XCTAssertEqual(e.layout(at: 3)?.scene.shownCards, [.screen(0)])
        XCTAssertEqual(e.layout(at: 1)?.scene, original[0].scene)
        XCTAssertEqual(e.layout(at: 5)?.scene, original[2].scene)
        e.focusSource(.me, at: 3)
        XCTAssertEqual(e.layout(at: 3)?.scene.shownCards, [.me])
        e.restoreSources(at: 3)
        XCTAssertEqual(changes(e), original)
    }

    func testNumberedLayoutsWithDeskAndSeveralScreens() async throws {
        let sources: [CardSource] = [.me, .screen(0), .screen(1), .screen(2)]
        let first = SceneLayout().arranged(.round, has: sources, main: .screen(1), .wide)
        let e = try await open([.init(at: 0, scene: first)], screens: [8, 8, 8], desk: true)
        XCTAssertEqual(e.names[.screen(1)], "Desk")
        for (number, expected) in [(3, Arrangement.monitors), (4, .staggered), (5, .beside)] {
            let choices = e.layoutChoices(at: e.head.recorded)
            let row = LayoutRow(sources: sources, current: first, shape: .wide, offered: choices, pick: e.pickLayout)
            let button = try XCTUnwrap(row.offered?[number - 1])
            XCTAssertEqual(button.scene.arrangement, expected)
            row.pick(button)
            await e.layoutRequest?.value
            XCTAssertEqual(e.layout(at: e.head.recorded)?.scene.arrangement, expected)
        }
        let choices = e.layoutChoices(at: e.head.recorded)
        e.pickLayout(choices[2])
        e.pickLayout(choices[3])
        await e.layoutRequest?.value
        XCTAssertEqual(e.layout(at: e.head.recorded)?.scene.arrangement, .staggered)
    }

    func testFollowRecordedMouseUsesOnlyAvailableVideoOutsideCuts() async throws {
        let baseline = SceneLayout().arranged(.monitors, has: two, main: .screen(0), .wide)
        let initial = [SceneFile.Change(at: 0, scene: baseline, presenter: true),
                       SceneFile.Change(at: 5, scene: baseline, starts: true)]
        let e = try await open(initial, screens: [8, 4.5], mouse: [
            .init(at: 0, screen: 0), .init(at: 2, screen: 1),
            .init(at: 6, screen: nil), .init(at: 7, screen: 0)
        ])
        e.change("Cut") { $0.cuts = [.init(start: 2.5, end: 3.5, why: "Test")] }
        let before = e.timeline
        XCTAssertTrue(e.hasRecordedMouse)
        e.followRecordedMouse()
        XCTAssertEqual(e.undoName, "Follow Recorded Mouse")
        XCTAssertEqual(e.layout(at: 1)?.scene.shownCards.filter(\.isScreen), [.screen(0)])
        XCTAssertEqual(e.layout(at: 2.25)?.scene.shownCards.filter(\.isScreen), [.screen(1)])
        XCTAssertEqual(e.layout(at: 3)?.scene, baseline, "Cut material keeps its earlier layout")
        XCTAssertEqual(e.layout(at: 3.75)?.scene.shownCards.filter(\.isScreen), [.screen(1)])
        XCTAssertEqual(e.layout(at: 4.75)?.scene, baseline, "The second screen is unavailable")
        XCTAssertEqual(e.layout(at: 6.5)?.scene, baseline, "No pointer target was recorded")
        XCTAssertEqual(e.layout(at: 7.5)?.scene.shownCards.filter(\.isScreen), [.screen(0)])
        XCTAssertEqual(changes(e).first(where: { $0.at == 5 })?.starts, true)
        XCTAssertEqual(changes(e).first(where: { $0.at == 2 })?.presenter, true)
        XCTAssertEqual(e.timeline.cuts, before.cuts)
        e.undo()
        XCTAssertEqual(e.timeline, before)
    }

    func testFollowRecordedMouseIsUnavailableWithoutHistory() async throws {
        let e = try await open(follow())
        let before = e.timeline
        XCTAssertFalse(e.hasRecordedMouse)
        e.followRecordedMouse()
        XCTAssertEqual(e.timeline, before)
    }

    func testTheCardsAtATime() async throws {
        let e = try await open(follow())
        XCTAssertEqual(e.cards(at: 1), two)
        XCTAssertTrue(e.hasMonitors)
        XCTAssertEqual(e.layoutParts.map(\.range.start), [0, 2, 4, 6], "A part for each stay of the mouse")
        XCTAssertEqual(e.layoutParts.map { e.layoutName($0.shown.scene) }, ["Screen", "Screen 2", "Screen", "Screen 2"])
        XCTAssertEqual(e.monitorWay, .follow)
        e.seek(3)
        XCTAssertEqual(e.cardStage?.sizes[.screen(0)], Self.first)
        XCTAssertEqual(e.cardStage?.sizes[.screen(1)], Self.second)
        XCTAssertEqual(e.cardStage?.places.map(\.source), [.screen(1), .me], "Only the one with the mouse shows")
        XCTAssertEqual(EditorModel.cardName(.screen(1), ofScreen: false), "Screen 2")
        XCTAssertEqual(e.screenShapes(at: 3), [.screen(0): Self.first, .screen(1): Self.second])
        XCTAssertEqual(e.monitorsToShow(at: 3), [.screen(0), .screen(1)])
        e.pickCard(.screen(1))
        XCTAssertEqual(e.pickedCard, .screen(1))
        let picture = await e.cardPicture(.screen(1))
        XCTAssertEqual(picture?.width, 800)
    }

    func testTheThreeWaysForTheWholeTake() async throws {
        let e = try await open(follow())
        let before = changes(e), screens = mains(e)
        e.setMonitorWay(.side)
        XCTAssertEqual(e.monitorWay, .side)
        XCTAssertEqual(changes(e).map(\.scene.arrangement), Array(repeating: .monitors, count: 4))
        XCTAssertEqual(mains(e), screens, "When each was the main one stays")
        e.seek(3)
        XCTAssertEqual(Set(e.cardStage!.places.map(\.source)), Set(two))
        e.setMonitorWay(.staggered)
        XCTAssertEqual(e.monitorWay, .staggered)
        XCTAssertEqual(mains(e), screens)
        XCTAssertEqual(e.layoutName(e.layout(at: 3)!.scene), "Staggered, screen 2 big")
        e.setMonitorWay(.follow)
        XCTAssertEqual(changes(e), before, "The same switches again")
        e.undo()
        XCTAssertEqual(e.monitorWay, .staggered, "One step each")
        e.undo()
        XCTAssertEqual(e.monitorWay, .side)
        e.undo()
        XCTAssertEqual(changes(e), before)
        let timeline = e.timeline
        e.setMonitorWay(.follow)
        XCTAssertEqual(e.timeline, timeline, "Already so")
    }

    func testAPartAtThePlayheadAndTheMainMonitor() async throws {
        let e = try await open(follow())
        e.seek(3)
        let side = try XCTUnwrap(e.layoutChoices(at: 3).first { $0.title == "Monitors side by side" })
        e.lay(side.scene, at: 3)
        XCTAssertEqual(e.layout(at: 3)?.scene.mainScreen, .screen(1), "The main one stays noted")
        XCTAssertEqual(changes(e).map(\.scene.arrangement), [.round, .monitors, .round, .round], "Only that part")
        XCTAssertNil(e.monitorWay, "Not one way everywhere")
        e.showMonitor(.screen(0), at: 3)
        XCTAssertEqual(e.layout(at: 3)?.scene.mainScreen, .screen(0))
        XCTAssertEqual(e.layout(at: 7)?.scene.mainScreen, .screen(1))
        e.undo()
        XCTAssertEqual(e.layout(at: 3)?.scene.mainScreen, .screen(1))
        // In Follow my mouse the part becomes the same as its neighbors, and they are one.
        e.undo()
        e.showMonitor(.screen(0), at: 3)
        XCTAssertEqual(e.layoutParts.map(\.range), [.init(start: 0, end: 6), .init(start: 6, end: 8)])
    }

    func testAMonitorsCardByHand() async throws {
        let e = try await open(follow())
        e.setMonitorWay(.side)
        e.seek(3)
        let was = try XCTUnwrap(place(.screen(1), e))
        e.pickCard(.screen(1))
        XCTAssertTrue(e.nudge(100, 0))
        e.endNudge()
        XCTAssertGreaterThan(try XCTUnwrap(place(.screen(1), e)).box.midX, was.box.midX)
        XCTAssertEqual(try XCTUnwrap(place(.screen(0), e)).box.width, was.box.width, accuracy: was.box.width)
        e.changeCards(done: "Resize Screen 2") { $0.with(.screen(1)) { $0.box = .init(x: 0.5, y: 0.5, width: 0.3) } }
        XCTAssertEqual(try XCTUnwrap(place(.screen(1), e)).box.width, e.cardStage!.frame.width * 0.3, accuracy: 1)
        e.hideCard(.screen(1))
        XCTAssertNil(place(.screen(1), e))
        XCTAssertEqual(e.layout(at: 3)?.scene.arrangement, .round, "One monitor left fills the picture")
        XCTAssertEqual(e.layout(at: 3)?.scene.mainScreen, .screen(0))
        e.showMonitor(.screen(1), at: 3)
        XCTAssertNotNil(place(.screen(1), e))
    }

    func testAMonitorThatWasUnplugged() async throws {
        let e = try await open(follow(), screens: [8, 3])
        XCTAssertEqual(e.cards(at: 7), two)
        e.seek(2.5)
        XCTAssertNotNil(place(.screen(1), e))
        e.seek(7)
        XCTAssertNil(e.cardStage?.sizes[.screen(1)])
        XCTAssertNil(place(.screen(1), e))
        XCTAssertEqual(e.monitorsToShow(at: 7), [.screen(0), .screen(1)], "It is still the main one there, so the other can be picked")
        e.showMonitor(.screen(0), at: 7)
        XCTAssertEqual(e.monitorsToShow(at: 7), [], "Nothing to pick: the other one is gone")
        e.setMonitorWay(.side)
        XCTAssertEqual(e.cardStage?.places.map(\.source).filter(\.isScreen), [.screen(0)])
    }

    func testAMaskStaysOnTheSecondMonitor() async throws {
        let e = try await open(follow())
        e.setMonitorWay(.side)
        e.seek(3)
        let p = try XCTUnwrap(place(.screen(1), e)).picture, frame = e.cardStage!.frame
        let box = Blur.Box(x: (p.minX + p.width * 0.2) / frame.width, y: (p.minY + p.height * 0.2) / frame.height, width: p.width * 0.2 / frame.width, height: p.height * 0.2 / frame.height)
        let b = Blur(.box, box: box, from: 0, to: 8)
        e.change("Masking") { $0.blurs = [b] }
        for way in [MonitorWay.staggered, .side] {
            e.setMonitorWay(way)
            e.seek(3)
            guard way == .staggered else { XCTAssertNil(e.maskParts(e.timeline.blurs![0]), "Back where it was drawn"); continue }
            let parts = try XCTUnwrap(e.maskParts(e.timeline.blurs![0])), to = try XCTUnwrap(place(.screen(1), e)).picture, f = e.cardStage!.frame
            XCTAssertEqual(parts.map(\.source), [.screen(1)])
            XCTAssertEqual(parts[0].box.x, (to.minX + to.width * 0.2) / f.width, accuracy: 0.002)
            XCTAssertEqual(parts[0].box.y, (to.minY + to.height * 0.2) / f.height, accuracy: 0.002)
        }
    }

    func testOneScreenIsAsBefore() async throws {
        let e = try await open([.init(at: 0, scene: SceneLayout(mode: .background))], screens: [8])
        XCTAssertEqual(e.cards(at: 1), [.me, .screen(0)])
        XCTAssertFalse(e.hasMonitors)
        XCTAssertEqual(e.monitorsToShow(at: 1), [])
        XCTAssertEqual(e.screenShapes(at: 1), [:])
        XCTAssertEqual(e.layoutChoices(at: 1).map(\.title), LayoutChoices.row(e.layout(at: 1)!.scene, has: [.me, .screen(0)], .wide).map(\.title))
        XCTAssertFalse(e.layoutChoices(at: 1).contains { $0.title.contains("Monitors") })
        XCTAssertEqual(e.layoutName(e.layout(at: 1)!.scene), "Me over screen")
        e.setMonitorWay(.side)
        XCTAssertEqual(e.layout(at: 1)?.scene.mode, .background)
    }

    // MARK: Pictures, for a person to look at

    private func shoot(_ view: some View, _ name: String, _ size: CGSize, _ out: URL) async throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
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

    func testPictures() async throws {
        guard let folder = ProcessInfo.processInfo.environment["MONITOR_SHOTS"] else { throw XCTSkip("no MONITOR_SHOTS") }
        let out = URL(fileURLWithPath: folder)
        _ = NSApplication.shared
        let e = try await open(follow())
        e.seek(3)
        let model = AppModel.shared, room = model.room
        model.room = .cutting
        model.edit = e
        defer { model.edit = nil; model.room = room }
        for way in MonitorWay.allCases {
            e.setMonitorWay(way)
            e.seek(3)
            for size in [CGSize(width: 1400, height: 880), Fit.smallest] {
                try await shoot(MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)), "editor-\(way.rawValue)-\(Int(size.width))", size, out)
            }
        }
        e.setMonitorWay(.follow)
        e.seek(3)
        // A menu can't be drawn without showing it, so what is in it is drawn as a list.
        try await shoot(VStack(alignment: .leading, spacing: 6) { EditorLayoutItems(edit: e, head: e.head) }.padding(16).frame(width: 320, height: 620, alignment: .topLeading).background(Color(white: 0.15)), "menu", CGSize(width: 320, height: 620), out)
    }
}
