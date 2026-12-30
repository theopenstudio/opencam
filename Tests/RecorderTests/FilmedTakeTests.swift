import AppKit
import AVFoundation
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// A take with a desk or a board that a second camera films. The pictures are drawn, on a clock of the test's own. No camera is opened and nothing is heard.
@MainActor final class FilmedTakeTests: XCTestCase {
    private var scene: SceneModel!
    private var dir: URL!
    private var edit: EditorModel?
    private var told: [String] = []
    private var off = 0
    private let now = Now()

    /// The take's clock, set by hand.
    private final class Now: @unchecked Sendable {
        private let lock = NSLock()
        private var _at: Double?
        var at: Double? { get { lock.withLock { _at } } set { lock.withLock { _at = newValue } } }
        var time: CMTime? { at.map { CMTime(seconds: $0, preferredTimescale: 6000) } }
    }

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("filmed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for key in ["filmed.desk", "filmed.board"] { UserDefaults.standard.removeObject(forKey: key) }
        scene = SceneModel()
        scene.makesKeys = false
        scene.frame = .wide
        scene.onProblem = { [weak self] in self?.told.append($0) }
        scene.onFilmOff = { [weak self] in self?.off += 1 }
        scene.ask = { $0.onChange?(CGSize(width: 1600, height: 1000), nil) }
        SceneModel.searchPause = 0.02
    }

    override func tearDown() async throws {
        scene.film(nil)
        scene.removeScreens()
        edit?.close()
        SceneModel.searchPause = 0.8
        for key in ["filmed.desk", "filmed.board"] { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
    }

    private func gray(_ v: Double, _ size: CGSize = CGSize(width: 640, height: 480)) -> CVPixelBuffer {
        SizedTakes.buffer(SizedTakes.picture(size) { c, s in c.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1)); c.fill(CGRect(origin: .zero, size: s)) })
    }
    private func until(_ what: String, _ ok: () -> Bool) async throws {
        for _ in 0..<300 where !ok() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(ok(), what)
    }
    private var filmed: CardSource { scene.filmed!.source }

    // MARK: On the page

    func testItComesBigWithYouInTheCornerAndHasNumberKeys() async throws {
        let desk = try XCTUnwrap(scene.film(.desk))
        XCTAssertFalse(scene.hasScreen, "Nothing changes until its picture is there")
        XCTAssertEqual(scene.mode, .camera)
        desk.film(gray(0.5), at: nil)
        try await until("its picture") { self.scene.filmSize != nil }
        XCTAssertEqual(scene.filmSize, CGSize(width: 640, height: 480))
        XCTAssertNotEqual(filmed, .screen(0), "Its number is never the shared screen's")
        XCTAssertEqual(scene.scene.arrangement, .round)
        XCTAssertEqual(scene.scene.mainScreen, filmed)
        XCTAssertTrue(scene.scene.shows(.me))
        XCTAssertTrue(scene.choices.contains { $0.title == "Me over desk" && $0.on }, scene.choices.map(\.title).description)
        scene.quick(1)
        XCTAssertFalse(scene.scene.shows(filmed), "1 is just you")
        let only = try XCTUnwrap(scene.choices.firstIndex { $0.title == "Only desk" })
        scene.quick(only + 1)
        XCTAssertFalse(scene.scene.shows(.me))
        XCTAssertTrue(scene.scene.shows(filmed))
        // The X, with no take running.
        scene.remove(filmed)
        XCTAssertEqual(off, 1)
        scene.film(nil)
        XCTAssertFalse(scene.hasScreen)
        XCTAssertEqual(scene.mode, .camera)
        XCTAssertTrue(scene.scene.shows(.me))
    }

    func testBesideAScreen() async throws {
        let desk = try XCTUnwrap(scene.film(.desk))
        desk.film(gray(0.5), at: nil)
        try await until("its picture") { self.scene.filmSize != nil }
        scene.addScreen()
        XCTAssertEqual(scene.screenCount, 1, "A desk isn't a shared screen")
        XCTAssertEqual(scene.shared, [.screen(0)])
        XCTAssertLessThanOrEqual(scene.choices.count, 9)
        XCTAssertTrue(["Me over screen", "Me over desk"].allSatisfy { t in scene.choices.contains { $0.title == t } }, scene.choices.map(\.title).description)
        scene.removeScreens()
        XCTAssertEqual(scene.sources, [.me, filmed], "The desk stays when the screens go")
        XCTAssertTrue(scene.scene.shows(filmed) || scene.scene.shows(.me))
        // Presenter mode takes away only its own.
        _ = try await scene.addMonitor { $0.onChange?(CGSize(width: 800, height: 600), nil) }
        scene.removeMonitors()
        XCTAssertEqual(scene.sources, [.me, filmed])
    }

    func testTheBoardIsFoundByItselfAndTheCornersCanBeDragged() async throws {
        let board = try XCTUnwrap(scene.film(.board)), pixels = SizedTakes.buffer(DrawnDesk.filmedBoard())
        XCTAssertEqual(scene.filmed?.clear, true, "A board starts easier to read")
        board.film(pixels, at: nil)
        try await until("found") { self.scene.search == .found }
        let found = try XCTUnwrap(scene.filmed?.corners)
        XCTAssertTrue(BoardFinder.agree(found, DrawnDesk.corners()))
        let size = try XCTUnwrap(scene.filmSize)
        XCTAssertEqual(size.width / size.height, DrawnDesk.boardRatio, accuracy: 0.12)
        // The live picture is the one the export makes.
        let shown = try XCTUnwrap(scene.filmView.buffer(pixels))
        XCTAssertEqual(CGSize(width: CVPixelBufferGetWidth(shown), height: CVPixelBufferGetHeight(shown)), size)
        var mine = found
        mine[0].x += 0.05
        scene.setCorners(mine, dragging: true)
        XCTAssertEqual(scene.filmed?.corners, mine)
        let dragged = try XCTUnwrap(scene.filmSize)
        scene.turnFilm()
        XCTAssertEqual(scene.filmSize?.width, dragged.height, "A quarter turn stands it up")
        scene.setCorners(nil)
        XCTAssertEqual(scene.filmSize, CGSize(width: DrawnDesk.raw.height, height: DrawnDesk.raw.width))
        // Picked again later, it is turned as before, and looked for again.
        scene.film(nil)
        scene.film(.board)
        XCTAssertEqual(scene.filmed?.turns, 1)
        XCTAssertNil(scene.filmed?.corners)
    }

    func testNoBoardIsSaidAndNothingIsGuessed() async throws {
        SceneModel.searches = 3
        defer { SceneModel.searches = 15 }
        try XCTUnwrap(scene.film(.board)).film(gray(0.4), at: nil)
        try await until("gave up") { self.scene.search == .missed }
        XCTAssertNil(scene.filmed?.corners)
        XCTAssertNotNil(FilmControls.words(.missed))
    }

    // MARK: In a take

    /// 6 seconds of you, and of the desk from `from`, without what is in `gone`. Both get lighter by the second, so the same moment looks the same in both.
    private func record(_ kind: FilmedScreen.Kind = .desk, from: Double = 0, gone: Range<Double>? = nil, picture: ((Double) -> CVPixelBuffer)? = nil, at: [Double: () throws -> Void] = [:]) async throws -> URL {
        let movie = dir.appendingPathComponent("REC_1.mov"), length = 6.0, fps = 20.0
        let shades = (0..<7).map { gray(0.1 + 0.12 * Double($0)) }
        let wide = (0..<7).map { gray(0.1 + 0.12 * Double($0), CGSize(width: 640, height: 360)) }
        try await LayerRenderTests.movie(movie, size: CGSize(width: 640, height: 360), codec: .h264, seconds: length, fps: Int(fps)) { wide[min(6, $0 / Int(fps))] }
        try LayerRenderTests.tone(dir.appendingPathComponent("REC_1.WAV"), seconds: length, level: 0.001)
        let capture = try XCTUnwrap(scene.film(kind))
        if from == 0 { capture.film(picture?(0) ?? shades[0], at: nil); try await until("its picture") { self.scene.filmSize != nil } }
        now.at = 0
        scene.begin()
        scene.time = { [now] in now.at ?? 0 }
        scene.beginMonitors(movie, time: { [now] in now.time })
        var todo = at.sorted { $0.key < $1.key }, stopped = false
        for i in 0..<Int(length * fps) {
            let t = Double(i) / fps
            now.at = t
            while let next = todo.first, next.key <= t { try next.value(); todo.removeFirst() }
            if let gone, gone.contains(t) {
                if !stopped { capture.filmStopped(); stopped = true }
            } else if t >= from { capture.film(picture?(t) ?? shades[Int(t)], at: now.time) }
            try await Task.sleep(for: .milliseconds(gone?.contains(t) == true ? 45 : 12))
        }
        now.at = length
        let problems: [String?] = await withCheckedContinuation { c in scene.finish(at: length) { c.resume(returning: [$0, $1, $2]) } }
        XCTAssertEqual(problems, [nil, nil, nil])
        scene.time = nil
        try scene.file.save(for: movie)
        return movie
    }

    private func shade(_ url: URL, _ t: Double) async throws -> Int {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        (g.requestedTimeToleranceBefore, g.requestedTimeToleranceAfter) = (.zero, .zero)
        return Int(SizedTakes.bytes(try await g.image(at: EditMedia.time(t)).image, 4, 4)[21])
    }

    func testBothAreRecordedWholeAndInStep() async throws {
        let movie = try await record(at: [2: { self.scene.quick(1) }, 4: { self.scene.quick(2) }]), n = scene.filmed!.screen
        let desk = SceneFile.monitorURL(for: movie, n)
        XCTAssertEqual(desk.lastPathComponent, "REC_1.monitor\(n + 1).screen.mov")
        let length = try await AVURLAsset(url: desk).load(.duration).seconds
        XCTAssertEqual(length, 6, accuracy: 0.1, "All of it, also while only you showed")
        for t in [0.5, 1.9, 2.1, 3.5, 4.95, 5.05, 5.8] {
            let a = try await shade(movie, t), b = try await shade(desk, t)
            XCTAssertEqual(a, b, accuracy: 8, "\(t)")
        }
        let saved = try XCTUnwrap(SceneFile.load(for: movie))
        XCTAssertEqual(saved.filmed, [FilmedScreen(screen: n, kind: .desk)])
        XCTAssertEqual(saved.changes.map { $0.scene.shows(.screen(n)) }, [true, false, true])
        let tracks = try await TakeTracks.of(movie)
        XCTAssertTrue(tracks.tracks.contains { $0.name == "Desk" }, tracks.tracks.map(\.name).description)
    }

    func testAPhoneThatDropsOutCostsNothingAndComesBack() async throws {
        var during: SceneLayout?, after: SceneLayout?, before: SceneLayout?
        let movie = try await record(gone: 1.5..<3.5, at: [1.4: { before = self.scene.scene }, 3: { during = self.scene.scene }, 4.5: { after = self.scene.scene }]), n = scene.filmed!.screen
        XCTAssertEqual(before?.shows(.screen(n)), true)
        XCTAssertEqual(during?.shows(.screen(n)), false, "You fill the picture while it is gone")
        XCTAssertEqual(during?.shows(.me), true)
        XCTAssertEqual(after?.look, before?.look, "Back as it was")
        let desk = SceneFile.monitorURL(for: movie, n)
        XCTAssertEqual(SceneFile.allScreenURLs(for: movie).count, 1, "One file, not a new one")
        let length = try await AVURLAsset(url: desk).load(.duration).seconds
        XCTAssertEqual(length, 6, accuracy: 0.1)
        let kept = try await shade(desk, 1.2), held = try await shade(desk, 2.8), back = try await shade(desk, 4.5), mine = try await shade(movie, 4.5)
        XCTAssertEqual(kept, held, accuracy: 6, "Its last picture stands in")
        XCTAssertEqual(back, mine, accuracy: 8, "In step again")
    }

    func testAPhoneThatComesInTheMiddleChangesNothingUntilYouAsk() async throws {
        var then: SceneLayout?
        let movie = try await record(from: 2, at: [3: { then = self.scene.scene; XCTAssertTrue(self.scene.sources.contains(self.filmed)); self.scene.quick(2) }]), n = scene.filmed!.screen
        XCTAssertEqual(then?.shows(.screen(n)), false)
        let desk = SceneFile.monitorURL(for: movie, n), length = try await AVURLAsset(url: desk).load(.duration).seconds
        XCTAssertEqual(length, 6, accuracy: 0.1, "It starts where the take starts")
        XCTAssertEqual(SceneFile.load(for: movie)?.changes.last?.scene.shows(.screen(n)), true)
    }

    func testTheXDuringATakeOnlyHidesIt() async throws {
        let movie = try await record(at: [2: { self.scene.remove(self.filmed) }]), n = scene.filmed!.screen
        XCTAssertEqual(off, 0, "The camera stays on")
        XCTAssertEqual(SceneFile.load(for: movie)?.changes.last?.scene.shows(.screen(n)), false)
        let length = try await AVURLAsset(url: SceneFile.monitorURL(for: movie, n)).load(.duration).seconds
        XCTAssertEqual(length, 6, accuracy: 0.1)
    }

    // MARK: Afterwards

    private func open(_ movie: URL) async throws -> EditorModel {
        let e = EditorModel(await TakeLibrary.item(movie))
        edit = e
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func frame(_ asset: AVAsset, _ video: AVVideoComposition?, _ t: Double) async throws -> CGImage {
        let g = AVAssetImageGenerator(asset: asset)
        g.videoComposition = video
        (g.requestedTimeToleranceBefore, g.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await g.image(at: EditMedia.time(t)).image
    }

    func testInTheEditorItIsNamedChangedUndoneAndExportedAsShown() async throws {
        let board = SizedTakes.buffer(DrawnDesk.filmedBoard(CGSize(width: 1280, height: 960)))
        var found = false
        let movie = try await record(.board, picture: { _ in board }, at: [3: { found = self.scene.filmed?.corners != nil }]), n = scene.filmed!.screen
        XCTAssertTrue(found, "Found while the take ran")
        let raw = SceneFile.monitorURL(for: movie, n), before = try Data(contentsOf: raw)
        let e = try await open(movie)
        XCTAssertEqual(e.names, [.screen(n): "Whiteboard"])
        XCTAssertFalse(e.hasMonitors, "It isn't a second monitor of the Mac")
        XCTAssertEqual(e.layoutName(e.layout(at: 1)!.scene), "Me over whiteboard")
        XCTAssertTrue(e.layoutChoices(at: 1).contains { $0.title == "Only whiteboard" }, e.layoutChoices(at: 1).map(\.title).description)
        e.seek(1)
        let shape = try XCTUnwrap(e.cardStage?.sizes[.screen(n)])
        XCTAssertEqual(shape.width / shape.height, DrawnDesk.boardRatio, accuracy: 0.12)
        let small = await e.cardPicture(.screen(n)), card = try XCTUnwrap(small)
        XCTAssertEqual(Double(card.width) / Double(card.height), DrawnDesk.boardRatio, accuracy: 0.15, "The card in the editor is straight too")

        // What you see is what is saved, in each way of looking at it.
        let first = try XCTUnwrap(e.filmed(at: 1))
        for change in ["as filmed in the take", "turned", "all of the picture"] {
            if change == "turned" { var one = first; one.turns = 2; one.clear = nil; e.setFilmed(one, "Rotate Whiteboard", at: 1) }
            if change == "all of the picture" { var one = first; one.corners = nil; e.setFilmed(one, "Straighten Whiteboard", at: 1) }
            let media = try XCTUnwrap(e.media), built = try media.build(e.timeline, pieces: media.pieces(e.timeline), picture: true, voice: false)
            let seen = try await frame(built.asset, built.video, 1)
            let session = try ExportKind.mp4.session(media, e.timeline, size: .camera)
            await session.export()
            XCTAssertEqual(session.status, .completed)
            let out = try XCTUnwrap(session.outputURL), saved = try await frame(AVURLAsset(url: out), nil, 1)
            try? FileManager.default.removeItem(at: out)
            let a = SizedTakes.bytes(seen, 160, 90), b = SizedTakes.bytes(saved, 160, 90), mean = Double(zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(a.count)
            XCTAssertLessThan(mean, 4, change)
        }
        XCTAssertNil(e.filmed(at: 1)?.corners)
        e.undo()
        XCTAssertEqual(e.filmed(at: 1)?.turns, 2)
        e.undo()
        XCTAssertEqual(e.filmed(at: 1), first)
        XCTAssertEqual(try Data(contentsOf: raw), before, "The file is as it was filmed")
        // Kept with the take, and read again.
        var one = first
        one.turn(by: 1)
        e.setFilmed(one, "Rotate Whiteboard", at: 1)
        e.close()
        let again = try await open(movie)
        XCTAssertEqual(again.filmed(at: 1)?.turns, 1)
    }
}
