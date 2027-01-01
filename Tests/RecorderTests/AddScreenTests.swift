import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder
@testable import Render

/// Add screen: every click one more screen, window or app, each with a file of its own. The picker is answered here.
@MainActor final class AddScreenTests: XCTestCase {
    private var scene: SceneModel!
    /// The next picks: a size, or nil for a picker that is closed.
    private var picks: [CGSize?] = []
    private var asked: [ScreenCapture] = []
    private var told: [String] = []
    private let wide = CGSize(width: 1600, height: 1000), tall = CGSize(width: 800, height: 1400)

    override func setUp() async throws {
        scene = SceneModel()
        scene.onProblem = { [weak self] in self?.told.append($0) }
        scene.ask = { [weak self] capture in
            guard let self else { return }
            asked.append(capture)
            guard let size = picks.isEmpty ? wide : picks.removeFirst() else { capture.onCancel?(); return }
            capture.onChange?(size, nil)
        }
    }

    override func tearDown() async throws { scene.removeScreens() }

    private var screens: [CardSource] { scene.sources.filter(\.isScreen) }

    func testSourceFocusPreservesInputsAndRestoresBoundedLayout() throws {
        scene.addScreen()
        scene.addScreen()
        scene.resizeMonitors(9)
        XCTAssertEqual(scene.monitorSplit, 0.75)
        let layout = scene.scene
        scene.focus(.screen(1))
        XCTAssertEqual(scene.focusedSource, .screen(1))
        XCTAssertEqual(scene.scene.shownCards, [.screen(1)])
        scene.focus(.me)
        XCTAssertEqual(scene.focusedSource, .me)
        XCTAssertEqual(screens.count, 2)
        scene.showAllSources()
        XCTAssertNil(scene.focusedSource)
        XCTAssertEqual(scene.scene, layout)
        let decoded = try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(decoded.monitorSplit, 0.75)
        scene.resizeMonitors(-3)
        XCTAssertEqual(scene.monitorSplit, 0.25)
        for frame in [CGSize(width: 1200, height: 800), CGSize(width: 800, height: 1200)] {
            let cells = scene.scene.places(in: frame) { _ in frame }.filter { $0.source.isScreen }
            XCTAssertEqual(cells.count, 2)
            guard cells.count == 2 else { return }
            XCTAssertFalse(cells[0].box.intersects(cells[1].box))
            XCTAssertLessThan(cells[0].box.width, cells[1].box.width)
        }
    }

    func testTileClickUsesTopmostSourceAndLeavesDragsAlone() {
        let display = LiveSourceTile(source: .screen(0), box: CGRect(x: 0, y: 0, width: 200, height: 100))
        let camera = LiveSourceTile(source: .me, box: CGRect(x: 0, y: 0, width: 30, height: 30))
        let tiles = [display, camera]
        XCTAssertEqual(LiveSourceTile.clicked(tiles, at: CGPoint(x: 12, y: 12), from: CGPoint(x: 11, y: 11)), .me)
        XCTAssertEqual(LiveSourceTile.clicked(tiles, at: CGPoint(x: 60, y: 50), from: CGPoint(x: 60, y: 50)), .screen(0))
        XCTAssertNil(LiveSourceTile.clicked(tiles, at: CGPoint(x: 33, y: 12), from: CGPoint(x: 31, y: 7)))
        XCTAssertNil(LiveSourceTile.clicked(tiles, at: CGPoint(x: 31, y: 12), from: CGPoint(x: 29, y: 12)))
    }

    func testEqualDisplayNamesGetDistinctLabels() {
        let choices = LiveSourceChoice.disambiguated([
            .init(source: .screen(0), name: "DELL", icon: "display"),
            .init(source: .screen(1), name: "Grok Bot", icon: "macwindow"),
            .init(source: .screen(2), name: "DELL", icon: "display")
        ])
        XCTAssertEqual(choices.map(\.name), ["DELL 1", "Grok Bot", "DELL 2"])
        XCTAssertEqual(choices.map(\.icon), ["display", "macwindow", "display"])
    }

    func testNewestShareGoesOutUntilViewerFocusesAnotherSource() {
        scene.addScreen()
        XCTAssertEqual(scene.outgoingScreen, .screen(0))
        scene.addScreen()
        XCTAssertEqual(scene.outgoingScreen, .screen(1))
        scene.focus(.screen(0))
        XCTAssertEqual(scene.outgoingScreen, .screen(0))
        scene.addScreen()
        XCTAssertEqual(scene.outgoingScreen, .screen(0))
        scene.showAllSources()
        XCTAssertEqual(scene.outgoingScreen, .screen(2))
        scene.focus(.me)
        XCTAssertNil(scene.outgoingScreen)
    }

    func testAreaUsesDisplayLocalPointsAndRejectsInvalidSelections() {
        let size = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(ScreenCapture.sourceRect(for: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25), in: size),
                       CGRect(x: 480, y: 540, width: 960, height: 270))
        XCTAssertNil(ScreenCapture.sourceRect(for: CGRect(x: 0.75, y: 0, width: 0.5, height: 1), in: size))
        XCTAssertNil(ScreenCapture.sourceRect(for: CGRect(x: 0, y: 0, width: 0.001, height: 0.001), in: size))
    }

    func testDisplayBatchSkipsDuplicateIDs() async {
        var askedFor: [CGDirectDisplayID] = []
        await scene.addDisplays([23, 23, 48]) { capture, id in
            askedFor.append(id)
            capture.onChange?(self.wide, nil)
        }
        XCTAssertEqual(askedFor, [23, 48])
        XCTAssertEqual(screens, [.screen(0), .screen(1)])
    }

    func testEveryClickAddsOneMoreSideBySideWithYou() {
        scene.addScreen()
        XCTAssertEqual(screens, [.screen(0)])
        XCTAssertTrue(asked[0] === scene.screen)
        picks = [tall]
        scene.addScreen()
        XCTAssertEqual(screens, [.screen(0), .screen(1)])
        XCTAssertFalse(asked[1] === scene.screen, "The first one stays as it is.")
        XCTAssertEqual(scene.size(of: .screen(1)), tall)
        XCTAssertEqual(scene.scene.arrangement, .monitors)
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .screen(0), .screen(1)])
        scene.addScreen()
        XCTAssertEqual(Set(scene.scene.shownCards), [.me, .screen(0), .screen(1), .screen(2)])
    }

    func testYouStayHiddenWhenYouHidYourself() {
        scene.addScreen()
        scene.addScreen()
        scene.use(scene.scene.hiding(.me, has: scene.sources, .native))
        scene.addScreen()
        XCTAssertFalse(scene.scene.shows(.me))
        XCTAssertEqual(scene.scene.shownCards.count, 3)
    }

    func testFourIsTheMostAndItSaysSo() {
        for _ in 0..<SceneModel.most { scene.addScreen() }
        XCTAssertEqual(screens.count, 4)
        XCTAssertEqual(told, [])
        scene.addScreen()
        XCTAssertEqual(screens.count, 4)
        XCTAssertEqual(asked.count, 4, "Nothing is asked for then.")
        XCTAssertEqual(told, ["4 screens is the most a take can have. Remove one to add another."])
    }

    func testAPickerThatIsClosedLeavesNothing() {
        scene.addScreen()
        picks = [nil]
        scene.addScreen()
        XCTAssertEqual(screens, [.screen(0)])
        XCTAssertTrue(scene.monitors.isEmpty)
        scene.addScreen()
        XCTAssertEqual(screens, [.screen(0), .screen(1)], "Its number is free again.")
    }

    func testEachGoesByItselfAndTheFirstPlaceIsTakenAgain() {
        for _ in 0..<3 { scene.addScreen() }
        scene.remove(.screen(1))
        XCTAssertEqual(screens, [.screen(0), .screen(2)])
        scene.remove(.screen(0))
        XCTAssertEqual(screens, [.screen(2)])
        XCTAssertTrue(scene.scene.shows(.screen(2)))
        scene.addScreen()
        XCTAssertTrue(asked.last === scene.screen)
        XCTAssertEqual(screens, [.screen(0), .screen(2)])
        XCTAssertTrue(scene.scene.shows(.screen(0)))
        scene.removeScreens()
        XCTAssertEqual(screens, [])
        XCTAssertEqual(scene.mode, .camera)
    }

    func testPresenterModeTakesAwayOnlyItsOwn() async throws {
        scene.addScreen()
        scene.addScreen()
        let n = try await scene.addMonitor { $0.onChange?(self.tall, nil) }
        XCTAssertEqual(screens.count, 3)
        scene.removeMonitors()
        XCTAssertEqual(screens, [.screen(0), .screen(1)])
        XCTAssertNil(scene.monitors[n])
    }

    /// Where the X of each goes: not under what is in front of it.
    func testEachScreenHasItsOwnX() {
        let one = CGRect(x: 0, y: 200, width: 800, height: 500), two = CGRect(x: 700, y: 100, width: 300, height: 200)
        let at = PreviewNSView.corners([(.screen(0), one), (.screen(1), two), (.me, CGRect(x: 10, y: 600, width: 80, height: 80))])
        XCTAssertEqual(at, [.screen(0): CGPoint(x: 18, y: 218), .screen(1): CGPoint(x: 982, y: 118)])
    }

    /// Two screens of different sizes added during a take: two files, each as long as the take, and the editor reads both.
    func testBothAreInTheSavedTake() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("addscreen-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("REC_1.mov")
        let start = CMClockGetTime(CMClockGetHostTimeClock())
        let now: () -> CMTime = { CMClockGetTime(CMClockGetHostTimeClock()) - start }

        // The camera's file, made up.
        let camera = ScreenWriter(url: movie), face = buffer(1280, 720, .red)
        for i in 0..<20 { camera.append(face, at: CMTime(value: CMTimeValue(i), timescale: 10)) ; try await Task.sleep(for: .milliseconds(5)) }
        let _: String? = await withCheckedContinuation { c in camera.finish(at: 2) { c.resume(returning: $0) } }

        var feeds = [buffer(1600, 1000, .green), buffer(800, 1400, .blue)]
        scene.ask = { capture in
            let image = feeds.removeFirst()
            capture.onQueue { capture.got(image) }
            capture.onChange?(CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image)), nil)
        }
        scene.begin()
        scene.time = { now().seconds }
        scene.screen.begin({ SceneFile.screenURL(for: movie, $0) }, time: now)
        scene.beginMonitors(movie, time: now)
        scene.addScreen()
        try await Task.sleep(for: .milliseconds(600))
        scene.addScreen()
        try await Task.sleep(for: .milliseconds(900))
        let end = now().seconds
        let problems: [String?] = await withCheckedContinuation { c in scene.finish(at: end) { c.resume(returning: [$0, $1, $2]) } }
        XCTAssertEqual(problems, [nil, nil, nil])
        scene.time = nil
        try scene.file.save(for: movie)

        let media = try await EditMedia.open(movie: movie, wav: nil)
        XCTAssertEqual(media.screenSources, [.screen(0), .screen(1)])
        let one = try XCTUnwrap(media.files(of: 0).first ?? nil), two = try XCTUnwrap(media.files(of: 1).first ?? nil)
        XCTAssertEqual(one.size, CGSize(width: 1600, height: 1000))
        XCTAssertEqual(two.size, CGSize(width: 800, height: 1400))
        XCTAssertEqual(two.url.lastPathComponent, "REC_1.monitor2.screen.mov")
        // Added later, it still starts where the take starts.
        for file in [one, two] {
            XCTAssertEqual(file.range.start.seconds, 0, accuracy: 0.05)
            XCTAssertEqual(file.range.end.seconds, end, accuracy: 0.1)
        }
        let last = try XCTUnwrap(SceneFile.load(for: movie)?.changes.last?.scene)
        XCTAssertEqual(last.arrangement, .monitors)
        XCTAssertEqual(Set(last.shownCards), [.me, .screen(0), .screen(1)])
    }

    private func buffer(_ w: Int, _ h: Int, _ color: CIColor) -> CVPixelBuffer {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        CIContext().render(CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: w, height: h)), to: out!)
        return out!
    }
}
