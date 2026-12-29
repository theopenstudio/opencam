@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import XCTest

/// The editor's View row: what a bar says, where presenter mode was on, and the set views. A short made-up take, and nothing is heard.
@MainActor
final class ViewRowTests: XCTestCase {
    private var dir: URL!
    private var edit: EditorModel?

    override func setUp() async throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent("views-\(UUID().uuidString)") }
    override func tearDown() async throws {
        edit?.close()
        edit = nil
        try? FileManager.default.removeItem(at: dir)
    }

    private let has: [CardSource] = [.me, .screen(0)]

    /// Presenter mode from 1 to 3 and from 5 to 7, only you the rest of the time.
    private func open() async throws -> EditorModel {
        let movie = try await SizedTakes.make(dir, camera: CGSize(width: 640, height: 360), screen: CGSize(width: 640, height: 400), seconds: 8, codec: .h264)
        let me = SceneLayout(), round = me.arranged(.round, has: has, .wide)
        try SceneFile(frame: .wide, changes: [.init(at: 0, scene: me), .init(at: 1, scene: round, presenter: true), .init(at: 3, scene: me),
                                              .init(at: 5, scene: round, presenter: true), .init(at: 7, scene: me)]).save(for: movie)
        let e = EditorModel(await TakeLibrary.item(movie))
        edit = e
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func name(_ e: EditorModel, _ t: Double) -> String { e.layoutName(e.layout(at: t)!.scene) }

    /// It looks for faces first, so it lands a moment later.
    private func show(_ view: SetView, _ t: Double, _ scope: ViewScope, _ e: EditorModel) async throws {
        let before = e.timeline
        e.showView(view, at: t, scope: scope)
        for _ in 0..<400 where e.timeline == before { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotEqual(e.timeline, before, "\(view.title)")
    }

    private func me(_ e: EditorModel, _ t: Double) -> CGPoint {
        let scene = e.layout(at: t)!.scene, frame = e.viewFrame, shape = e.viewShape(at: t)
        let box = scene.places(in: frame, size: { shape($0) }).first { $0.source == .me }!.box
        return CGPoint(x: box.midX / frame.width, y: box.midY / frame.height)
    }

    func testABarSaysItsViewAndWhereOnlyYouShowSaysItToo() async throws {
        let e = try await open()
        XCTAssertEqual(e.layoutParts.map { e.layoutName($0.shown.scene) }, ["Presenter view", "Presenter view"])
        XCTAssertEqual(e.viewGaps, [.init(start: 0, end: 1), .init(start: 3, end: 5), .init(start: 7, end: 8)])
        XCTAssertEqual(name(e, 0.5), "Recorder view")
        XCTAssertEqual(e.presented, [.init(start: 1, end: 3), .init(start: 5, end: 7)])
        XCTAssertTrue(e.hasViews(at: 2))
        XCTAssertEqual(SetView.of(e.layout(at: 2)!.scene), .presenter(right: true, top: false))
    }

    func testEveryViewIsWhatItSaysAndIsOneStep() async throws {
        let e = try await open()
        let before = e.timeline
        for view in SetView.all {
            try await show(view, 2, .part, e)
            let scene = e.layout(at: 2)!.scene
            XCTAssertEqual(SetView.of(scene), view, view.title)
            XCTAssertEqual(e.undoName, "View")
            XCTAssertEqual(e.layout(at: 6)!.scene, round(e), "Only this part: \(view.title)")
            XCTAssertEqual(e.presented, [.init(start: 1, end: 3), .init(start: 5, end: 7)], "The mark stays")
            if case let .presenter(right, top) = view {
                XCTAssertEqual(me(e, 2).x > 0.5, right, view.title)
                XCTAssertEqual(me(e, 2).y < 0.5, top, view.title)
            }
            if view == .screen { XCTAssertEqual(scene.shownCards, [.screen(0)]) }
            if view == .recorder { XCTAssertTrue(scene.isJustMe) }
            // The one it already is changes nothing, so there is nothing to undo.
            if e.timeline != before {
                e.undo()
                XCTAssertEqual(e.timeline, before, "One step: \(view.title)")
            }
        }
    }

    private func round(_ e: EditorModel) -> SceneLayout { SceneLayout().arranged(.round, has: has, .wide) }

    func testEverywherePresenterModeWasOn() async throws {
        let e = try await open()
        let before = e.timeline
        try await show(.presenter(right: false, top: true), 2, .presented, e)
        for t in [2.0, 6] { XCTAssertEqual(SetView.of(e.layout(at: t)!.scene), .presenter(right: false, top: true)) }
        for t in [0.5, 4, 7.5] { XCTAssertTrue(e.layout(at: t)!.scene.isJustMe, "Not where it was off: \(t)") }
        e.undo()
        XCTAssertEqual(e.timeline, before, "One step for all of them")
        // From a moment where it was off, the same ones change.
        try await show(.beside, 4, .presented, e)
        XCTAssertEqual([name(e, 2), name(e, 4), name(e, 6)], ["Beside", "Recorder view", "Beside"])
    }

    func testTheWholeTake() async throws {
        let e = try await open()
        try await show(.above, 2, .whole, e)
        XCTAssertEqual([0.5, 2, 4, 6, 7.5].map { name(e, $0) }, Array(repeating: "Above", count: 5))
        XCTAssertEqual(e.viewGaps, [])
        XCTAssertEqual(e.presented, [.init(start: 1, end: 3), .init(start: 5, end: 7)])
        e.undo()
        XCTAssertEqual(e.layoutParts.count, 2)
    }

    func testTheNames() {
        let two: [CardSource] = [.me, .screen(0), .screen(1)], guest = CardSource.guest("g"), me = SceneLayout()
        func say(_ a: Arrangement, _ has: [CardSource], _ main: CardSource? = nil) -> String? { me.arranged(a, has: has, main: main, .wide).viewName }
        XCTAssertEqual(me.viewName, "Recorder view")
        XCTAssertEqual(say(.side, [.me, guest]), "Recorder view")
        XCTAssertEqual(say(.stage, [.me, guest, .guest("h")]), "Recorder view")
        XCTAssertEqual(say(.round, has), "Presenter view")
        XCTAssertEqual(say(.beside, has), "Beside")
        XCTAssertEqual(say(.stage, has), "Above")
        XCTAssertEqual(say(.side, has), "Side by side")
        XCTAssertEqual(say(.monitors, two), "Side by side")
        XCTAssertEqual(say(.staggered, two), "Staggered")
        XCTAssertEqual(say(.solo, has, .screen(0)), "Only the screen")
        // Anything else says what it said before.
        XCTAssertNil(say(.solo, two, .screen(1)))
        XCTAssertNil(say(.edge, has))
        XCTAssertNil(say(.wider, has))
        XCTAssertNil(me.inMode(.background, .wide).viewName)
        XCTAssertNil(say(.solo, [.me, .camera2], .camera2))
    }
}
