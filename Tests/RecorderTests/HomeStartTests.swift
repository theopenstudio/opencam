import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder

/// Home's row: Record in one click, and it fits at every width. A made-up camera, drawn in memory: nothing is on the screen.
@MainActor
final class HomeStartTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentMonitors", "studioLast"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-start-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 2)]
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(200))
        model.closeEditor()
        for (key, value) in was { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        try? FileManager.default.removeItem(at: dir)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<600 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what) \(model.problem ?? "")")
    }

    func testOneClickRecordsFromHome() async throws {
        model.room = .home
        engine.turnOn()
        XCTAssertFalse(model.homeRecordWaits)
        model.recordFromHome()
        XCTAssertEqual(model.room, .record)
        XCTAssertTrue(model.filmsAtHome, "Home stays")
        try await wait("the take") { model.isTaking }
        XCTAssertEqual(engine.started, 1)
    }

    /// The camera is off on Home: the same click wakes it and records.
    func testWithTheCameraOffTheSameClickWakesItAndRecords() async throws {
        model.room = .home
        model.recordFromHome()
        XCTAssertEqual(model.room, .record)
        XCTAssertTrue(model.filmsAtHome)
        XCTAssertTrue(model.warming)
        try await wait("the take") { model.isTaking }
    }

    func testInTheWayItStaysOnHomeWithTheReason() {
        model.room = .home
        engine.turnOn()
        SnippetModel.shared.pose(.recording)
        defer { SnippetModel.shared.pose(.idle) }
        model.recordFromHome()
        XCTAssertEqual(model.room, .home)
        XCTAssertFalse(model.filmsAtHome)
        XCTAssertEqual(engine.started, 0)
        XCTAssertNotNil(model.problem)
    }

    func testItWaitsWhereRecordsButtonDoes() {
        model.pretend(nil)
        XCTAssertTrue(model.homeRecordWaits, "Not prepared yet")
    }

    /// Choosing a camera on Home stays there.
    func testChoosingACameraStaysOnHome() {
        model.room = .home
        model.selectCamera("camera")
        model.choosePreviewCamera("camera")
        XCTAssertEqual(model.room, .home)
        XCTAssertTrue(model.previewAtHome)
    }

    func testTheRowFitsAtEveryWidth() {
        func size(_ width: Double) -> CGSize {
            NSHostingController(rootView: HomeStart(model: model)).sizeThatFits(in: NSSize(width: width, height: 1000))
        }
        model.pretend((DeviceInfo(id: "camera", name: "Sam's Very Long Named Camera Made By Somebody"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30),
                       DeviceInfo(id: "mic", name: "MacBook Pro Microphone")))
        let wide = size(900)
        for width in [380.0, 440, 520, 600, 700, 800, 1100] {
            XCTAssertLessThanOrEqual(size(width).width, width + 0.5, "\(width)")
            XCTAssertLessThanOrEqual(size(width).height, wide.height * 2, "\(width)")
        }
        XCTAssertEqual(size(700).height, wide.height, accuracy: 1, "One line where there is room")
        XCTAssertGreaterThan(size(300).height, wide.height + 10, "Two lines where there is none")
        XCTAssertEqual(HomeStart.short("MacBook Pro Microphone"), "MacBook Pro Microphone")
        XCTAssertEqual(HomeStart.short("Sam's Very Long Named Camera").count, 26)
    }

    // MARK: Pictures, when START_SHOTS names a folder

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["START_SHOTS"] else { throw XCTSkip("no START_SHOTS") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        model.room = .home
        for (name, size) in [("large", CGSize(width: 1500, height: 920)), ("middle", CGSize(width: 1100, height: 720)), ("small", Fit.smallest)] {
            try await StartShots.save(StartShots.window(model, size), size, "home-\(name)", out)
        }
        model.scene.screen.onChange?(CGSize(width: 1920, height: 1080), nil)
        try await StartShots.save(StartShots.window(model, CGSize(width: 1100, height: 720)), CGSize(width: 1100, height: 720), "home-with-screen", out)
        for width in [720.0, 460, 340] {
            try await StartShots.save(HomeStart(model: model).frame(width: width).padding(10).background(Color(hex: 0x3b4654)), nil, "home-row-\(Int(width))", out)
        }
        model.scene.screen.onChange?(nil, nil)
    }
}

/// Pictures drawn in memory, for the tests of the start of a stream.
@MainActor
enum StartShots {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    static func window(_ model: AppModel, _ size: CGSize) -> some View {
        MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).foregroundStyle(.white).frame(width: size.width, height: size.height).ignoresSafeArea()
    }

    static func save(_ view: some View, _ size: CGSize?, _ name: String, _ folder: String) async throws {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
        host.frame = CGRect(origin: .zero, size: size ?? host.fittingSize)
        let window = Sharp(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(700))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }
}
