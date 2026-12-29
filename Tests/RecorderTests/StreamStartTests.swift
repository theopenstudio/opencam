import SwiftUI
import XCTest
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder

/// The ways to start in the Studio, the one button that has the list of monitors, and what a stream needs first.
/// Made-up camera and monitors, drawn in memory: nothing is on the screen.
@MainActor
final class StreamStartTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentMonitors", "presentWay", "studioLast"]
    private let size = CGSize(width: 1600, height: 1000)

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("stream-start-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        model.present.isAllowed = { true }
        model.present.still = { _ in nil }
        monitors(2)
        setUpCalls(true)
        PresentPress.shared.spot = nil
    }

    override func tearDown() async throws {
        if model.isTaking { model.stop(); try await Task.sleep(for: .milliseconds(300)) }
        PresentPress.shared.spot = nil
        for (key, value) in was { if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        try? FileManager.default.removeItem(at: dir)
    }

    private func monitors(_ count: Int) {
        let all = [Monitor(id: 91, name: "Built-in Retina Display", frame: CGRect(origin: .zero, size: size), room: CGRect(origin: .zero, size: size)),
                   Monitor(id: 92, name: "Studio Display", frame: CGRect(x: 1600, y: 0, width: 2560, height: 1440), room: CGRect(x: 1600, y: 0, width: 2560, height: 1440))]
        model.present.there = { Array(all.prefix(count)) }
    }

    private func setUpCalls(_ done: Bool, added: Bool = true) {
        model.call.isAdded = { added }
        model.call.hasSecret = { done }
        model.call.place = { CallPlace(server: done ? "wss://example.livekit.cloud" : "", key: done ? "key" : "") }
    }

    private func record() async throws {
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 2)]
        engine.turnOn()
        model.record()
        for _ in 0..<100 where !model.isTaking { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(model.isTaking, model.problem ?? "")
    }

    private var bar: ControlBar { ControlBar(model: model, prompter: model.prompter) }

    private func height(_ view: some View, _ width: Double, fit: Double) -> CGSize {
        NSHostingController(rootView: view.environment(\.fit, fit)).sizeThatFits(in: NSSize(width: width, height: 1000))
    }

    func testThreeWaysOnlyWhenNothingRecords() async throws {
        XCTAssertTrue(bar.starts)
        try await record()
        XCTAssertFalse(bar.starts, "A take has its own buttons")
        model.togglePause()
        XCTAssertFalse(bar.starts)
        model.stop()
        for _ in 0..<200 where model.state != .idle { try await Task.sleep(for: .milliseconds(20)) }
        model.edit = nil
        XCTAssertTrue(bar.starts)
        XCTAssertEqual(StartWay.allCases.map(\.line), ["You, on camera", "Records your screen,\nwith your face on it", "A window, app or monitor", "People join by link"])
        for line in StartWay.allCases.flatMap({ $0.line.split(separator: "\n") }) { XCTAssertLessThanOrEqual(line.count, StartWay.longest.count) }
    }

    /// The picture above doesn't jump when recording starts, and the bar fits the smallest window and a large one.
    func testTheBarKeepsItsHeightAndFits() async throws {
        let sizes = [(720.0, Fit.of(Fit.smallest)), (1000.0, 0.8), (1400.0, 1.0)]
        let idle = sizes.map { height(bar, $0.0, fit: $0.1) }
        try await record()
        for (i, (width, fit)) in sizes.enumerated() {
            let taking = height(bar, width, fit: fit)
            XCTAssertEqual(idle[i].height, taking.height, accuracy: 1, "\(width)")
            XCTAssertLessThanOrEqual(idle[i].width, width + 0.5, "\(width)")
        }
    }

    func testTheListOpensOnOneButtonOnly() {
        func at(_ pressed: PresentSpot?, studio: Bool = false, taking: Bool = false) -> PresentSpot {
            PresentSpot.at(pressed, studio: studio, taking: taking)
        }
        XCTAssertEqual(at(.present), .present)
        XCTAssertEqual(at(nil), .present)
        XCTAssertEqual(at(.present, taking: true), .pill, "The big buttons are gone in a take")
        XCTAssertEqual(at(.pill, taking: true), .pill, "Picking People can join doesn't move it")
        XCTAssertEqual(at(.pill), .present, "No pill before a take")
        XCTAssertEqual(at(nil, studio: true), .studio)
        XCTAssertEqual(at(.present, studio: true, taking: true), .studio)
        XCTAssertEqual(at(.pill, studio: true, taking: true), .pill)
        XCTAssertEqual(at(.studio, taking: true), .studio, "Pressed in the bar, the list opens there with no room too")
    }

    func testStreamAsksForTheMonitorsAndPresentDoesNot() {
        model.present.press(streams: true)
        XCTAssertTrue(model.present.choosing && model.present.streams)
        model.present.choosing = false
        model.present.press()
        XCTAssertFalse(model.present.streams)
        model.present.streams = true
        XCTAssertTrue(model.present.streams, "The list can change it")
        model.present.choosing = false
    }

    func testWhatAStreamNeedsFirst() {
        XCTAssertNil(model.streamMissing)
        setUpCalls(false)
        XCTAssertTrue(model.streamMissing?.contains("Settings, Calls") == true)
        XCTAssertEqual(StreamSettingsButton.tab(callsAdded: model.call.isAdded()), .calls)
        setUpCalls(true, added: false)
        XCTAssertTrue(model.streamMissing?.contains("Add-ons") == true)
        XCTAssertEqual(StreamSettingsButton.tab(callsAdded: model.call.isAdded()), .addOns)
        // Present works all the same.
        model.present.press()
        XCTAssertTrue(model.present.choosing)
        XCTAssertNil(model.problem)
        model.present.choosing = false
    }

    func testEveryButtonHasItsHelp() {
        for name in ["Record", "Presenter mode", "Open a room", "Restart", "Mute", "Full screen", "Script: side, box, off", "Open a room, step by step", "Let someone join during a take",
                     "Who comes in", "Views in presenter mode", "What people in a room see", "What a take with people saves", "Version 1.120", "Set up guest calls"] {
            XCTAssertNotNil(HelpCatalog.target(name), name)
        }
        // The views are named as the menu names them.
        let views = HelpCatalog.tip("Views in presenter mode")
        for view in PresentView.allCases where view != .over { XCTAssertTrue(views.contains(view.label(guest: true)) || view.label(guest: true).hasPrefix("Faces") && views.contains("Faces"), view.rawValue) }
        for section in HelpCatalog.sections where section.title == "Presenting with people" || section.title == "Presenter mode" {
            for text in [section.note ?? ""] + section.entries.map(\.text) {
                XCTAssertNil(text.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2013}\u{2014};")), text)
            }
        }
    }

    // MARK: Pictures, when RECORDER_SHOTS names a folder

    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    private func shot(_ view: some View, _ size: CGSize? = nil, _ name: String, _ folder: String) async throws {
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

    private func window(_ size: CGSize) -> some View {
        MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).foregroundStyle(.white).frame(width: size.width, height: size.height).ignoresSafeArea()
    }

    private func popover(_ view: some View) -> some View {
        view.background(Color(hex: 0x2a2d33), in: RoundedRectangle(cornerRadius: 12))
    }

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        engine.turnOn()
        let large = CGSize(width: 1500, height: 920), sizes = [("large", large), ("middle", CGSize(width: 1100, height: 720)), ("small", Fit.smallest)]
        for (name, size) in sizes { try await shot(window(size), size, "idle-\(name)", out) }

        model.present.press(streams: true)
        try await shot(popover(PresentChoices(present: model.present)), nil, "popover-stream", out)
        model.present.streams = false
        try await shot(popover(PresentChoices(present: model.present)), nil, "popover-present", out)
        model.present.streams = true
        setUpCalls(false)
        try await shot(popover(PresentChoices(present: model.present)), nil, "popover-stream-missing", out)
        try await shot(popover(StreamNeeds(app: model, why: model.streamMissing ?? "")), nil, "needs-setup", out)
        setUpCalls(true, added: false)
        try await shot(popover(StreamNeeds(app: model, why: model.streamMissing ?? "")), nil, "needs-addon", out)
        setUpCalls(true)
        model.present.choosing = false
        model.present.streams = false

        try await record()
        for (name, size) in sizes { try await shot(window(size), size, "recording-\(name)", out) }
        model.present.press()
        try await shot(popover(PresentChoices(present: model.present)), nil, "popover-during-take", out)
        model.present.choosing = false
        for (name, size) in sizes {
            try await shot(CameraControls(model: model, scene: model.scene).frame(width: size.width - 100).padding(8).background(Color(hex: 0x3b4654)), nil, "pill-\(name)", out)
        }
        model.stop()
        // The take opens a moment after Stop.
        for _ in 0..<200 where model.state != .idle || model.edit == nil { try await Task.sleep(for: .milliseconds(20)) }

        model.edit = nil
        // With no call set up the room has no call, so nothing goes to the network.
        setUpCalls(false)
        model.go(.podcast)
        model.enterRoom(try model.rooms.create())
        for (name, size) in sizes { try await shot(window(size), size, "studio-\(name)", out) }
        engine.movies = [try await DrawnTakes.make(dir, 2, title: "y", wide: true, seconds: 2)]
        model.record()
        for _ in 0..<100 where !model.isTaking { try await Task.sleep(for: .milliseconds(20)) }
        for (name, size) in sizes { try await shot(window(size), size, "studio-recording-\(name)", out) }
        model.stop()
        for _ in 0..<200 where model.state != .idle { try await Task.sleep(for: .milliseconds(20)) }
        model.edit = nil
        model.choose = { _, _, _, then in then(0) }
        model.leaveRoom()
        try await Task.sleep(for: .milliseconds(300))
    }
}
