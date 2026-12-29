import AppKit
import AVFoundation
import Call
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import XCTest

/// The pill by your face: where it goes, what opens from it, and the clicks that close it.
/// A made-up camera, made-up monitors and a made-up stream. Nothing is on the screen and nothing goes out.
@MainActor
final class PresentPillTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var stream: String?
    /// The click monitors that are in, and every one that was.
    private var watching: [Int: @MainActor (NSWindow?) -> Void] = [:], added = 0
    private var present: PresentModel { model.present }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", "faceShape", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "presentGuestPlace"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("pill-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        (stream, watching, added) = (nil, [:], 0)
        present.there = { [unowned self] in [one] }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.share = { [unowned self] _ in
            await Task.yield()
            model.scene.screen.onChange?(one.frame.size, nil)
        }
        present.unshare = { [unowned self] in model.scene.screen.onChange?(nil, nil) }
        present.inStream = { [unowned self] in stream != nil }
        present.isStreaming = { [unowned self] in stream != nil }
        present.streamName = { [unowned self] in stream ?? "" }
        present.shareAgain = {}
        present.windows.watchClicks = { [unowned self] act in
            added += 1
            watching[added] = act
            return [added]
        }
        present.windows.unwatchClicks = { [unowned self] in watching[$0 as! Int] = nil }
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.putBack()
        model.closeEditor()
        SnippetModel.shared.pose(.idle)
        present.menu.present = nil
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    private func presenting(stream name: String? = "room-1") async throws {
        stream = name
        model.record()
        engine.currentTime = 1
        present.start(on: [one])
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
    }

    // MARK: Where it goes

    private let sizes = [CGSize(width: 1280, height: 720), CGSize(width: 1512, height: 982), CGSize(width: 2560, height: 1440), CGSize(width: 3840, height: 2160), CGSize(width: 1440, height: 2560), CGSize(width: 1024, height: 640)]

    private func place(_ face: CGRect, _ guests: [CGRect] = [], _ room: CGRect) -> CGRect {
        PillPlaces.pill(PillPlaces.size(chat: true), face: face, guests: guests, in: room)
    }

    func testAboveAFaceThatIsLowAndBelowOneThatIsHigh() {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985)
        let low = CGRect(x: 800, y: 150, width: 270, height: 270), high = CGRect(x: 800, y: 700, width: 270, height: 270)
        XCTAssertEqual(place(low, [], room).minY, low.maxY + 8)
        XCTAssertEqual(place(low, [], room).midX, low.midX)
        XCTAssertEqual(place(high, [], room).maxY, high.minY - 8)
        // No room above or below on the side it wants: the other one.
        let tall = CGRect(x: 800, y: 200, width: 270, height: 850)
        XCTAssertEqual(place(tall, [], room).maxY, tall.minY - 8)
    }

    func testInEveryCornerOfEveryMonitorItIsInsideAndOffTheFace() {
        for size in sizes {
            let screen = CGRect(origin: CGPoint(x: -300, y: 100), size: size), room = screen.insetBy(dx: 0, dy: 40)
            let d = SnippetPlaces.face(on: screen)
            for wide in [1.0, 16.0 / 9] {
                for x in [screen.minX, screen.midX - d / 2, screen.maxX - d * wide] {
                    for y in [screen.minY, screen.midY - d / 2, screen.maxY - d] {
                        let face = CGRect(x: x, y: y, width: d * wide, height: d), at = place(face, [], room)
                        XCTAssertTrue(room.contains(at), "\(size) \(face)")
                        XCTAssertFalse(at.intersects(face), "\(size) \(face)")
                        let above = PillPlaces.above(at, face: face)
                        for wanted in [CGSize(width: 290, height: 200), CGSize(width: 320, height: 340), CGSize(width: 290, height: 3000)] {
                            let most = PillPlaces.most(wanted, pill: at, above: above, face: face, in: room)
                            let open = CGSize(width: wanted.width, height: min(wanted.height, most))
                            let drop = PillPlaces.drop(open, pill: at, above: above, face: face, in: room)
                            XCTAssertTrue(room.insetBy(dx: 12, dy: 12).contains(drop), "12 points from the edges. \(size) \(face) \(wanted)")
                            XCTAssertFalse(drop.insetBy(dx: 0.5, dy: 0.5).intersects(at), "Never over the pill. \(size) \(face) \(wanted)")
                        }
                    }
                }
            }
        }
    }

    func testOffAGuestInAColumn() {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985)
        // Near the right side, guests go up from your face.
        let face = CGRect(x: 1700, y: 90, width: 200, height: 200)
        let row = PresentPlaces.row(3, size: 200, at: nil, beside: face, in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let column = [CGRect(x: 1700, y: 300, width: 200, height: 200), CGRect(x: 1700, y: 510, width: 200, height: 200)]
        for guests in [row.circles, column] {
            let at = place(face, guests, room)
            XCTAssertTrue(room.contains(at))
            XCTAssertFalse(guests.contains { $0.intersects(at) }, "\(at) \(guests)")
        }
        // In the middle there is room below.
        let middle = CGRect(x: 800, y: 300, width: 200, height: 200), over = CGRect(x: 800, y: 505, width: 200, height: 200)
        XCTAssertEqual(place(middle, [over], room).maxY, middle.minY - 8)
    }

    func testWhatOpensIsOnTheFarSide() {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985)
        let low = CGRect(x: 800, y: 150, width: 270, height: 270), pill = place(low, [], room)
        let size = CGSize(width: 290, height: 300)
        XCTAssertEqual(PillPlaces.drop(size, pill: pill, above: true, face: low, in: room).minY, pill.maxY + 6)
        let high = CGRect(x: 800, y: 700, width: 270, height: 270), under = place(high, [], room)
        XCTAssertEqual(PillPlaces.drop(size, pill: under, above: false, face: high, in: room).maxY, under.minY - 6)
    }

    /// Two people in and two monitors, on a small laptop: all of it shows, without scrolling, wherever your face is low or high.
    func testEverythingFitsOnAnElevenHundredBySevenSixtyScreen() {
        _ = NSApplication.shared
        let desk = Monitor(id: 91, name: "Built-in Retina Display", frame: .zero, room: .zero), tv = Monitor(id: 92, name: "Television", frame: .zero, room: .zero)
        var state = ControlsState(streaming: true, faces: .circle, size: .medium, view: .over, screens: [.init(monitor: desk, on: true), .init(monitor: tv, on: true)])
        state.people = [.init(id: "a", name: "Sam"), .init(id: "b", name: "Dana")]
        state.way = .follow
        let whole = NSHostingController(rootView: PresentControlsList(state: state)).sizeThatFits(in: CGSize(width: PillPlaces.all, height: 20000))
        // The menu bar is not part of the room.
        let room = CGRect(x: 0, y: 0, width: 1100, height: 735)
        for face in [CGRect(x: 810, y: 40, width: 200, height: 200), CGRect(x: 810, y: 500, width: 200, height: 200), CGRect(x: 90, y: 270, width: 200, height: 200)] {
            let at = place(face, [], room), above = PillPlaces.above(at, face: face)
            let most = PillPlaces.most(whole, pill: at, above: above, face: face, in: room)
            XCTAssertGreaterThanOrEqual(most, whole.height, "Nothing to scroll. \(face) \(whole)")
            let drop = PillPlaces.drop(whole, pill: at, above: above, face: face, in: room)
            XCTAssertTrue(room.insetBy(dx: 12, dy: 12).contains(drop), "\(face) \(drop)")
            XCTAssertFalse(drop.intersects(at), "\(face)")
            XCTAssertFalse(drop.intersects(face), "\(face)")
        }
    }

    /// Where it can't help covering the pill, the pill's window is in front.
    func testStopAndCancelAreNeverCovered() async throws {
        try await presenting()
        let pill = present.windows.makePill(), drop = present.windows.makeDrop()
        XCTAssertGreaterThan(pill.level.rawValue, drop.level.rawValue)
    }

    func testItFollowsYourFaceAndStaysWhenItIsHidden() async throws {
        try await presenting()
        func right() -> Bool {
            guard let pill = present.windows.wanted.pill else { return false }
            return pill == PillPlaces.pill(pill.size, face: present.circle, guests: [], in: one.room)
        }
        XCTAssertTrue(right())
        present.faceMoved(to: CGRect(x: 100, y: 700, width: present.circle.width, height: present.circle.height))
        XCTAssertTrue(right())
        XCTAssertLessThan(present.windows.wanted.pill!.midY, present.circle.minY)
        let at = present.windows.wanted.pill
        present.showFace(false)
        XCTAssertNil(present.windows.wanted.face)
        XCTAssertEqual(present.windows.wanted.pill, at)
        present.back()
        XCTAssertNil(present.windows.wanted.pill)
    }

    // MARK: Open and closed

    func testTheChevronOpensItAndAClickElsewhereClosesIt() async throws {
        try await presenting()
        XCTAssertEqual(present.pillOpen, .none)
        XCTAssertNil(present.windows.wanted.drop, "Nothing but the pill")
        XCTAssertTrue(watching.isEmpty)
        present.toggleControls()
        XCTAssertEqual(present.pillOpen, .all)
        let drop = try XCTUnwrap(present.windows.wanted.drop)
        XCTAssertTrue(one.room.contains(drop))
        XCTAssertEqual(drop.width, PillPlaces.all, accuracy: 1)
        XCTAssertEqual(watching.count, 1)
        // In the pill and in what opened: not elsewhere.
        let pill = present.windows.makePill(), open = present.windows.makeDrop()
        present.windows.clicked(in: pill)
        present.windows.clicked(in: open)
        XCTAssertEqual(present.pillOpen, .all)
        watching.values.first?(nil)
        XCTAssertEqual(present.pillOpen, .none, "A click in another app")
        XCTAssertTrue(watching.isEmpty, "Nothing is looked for while it is closed")
        present.toggleControls()
        watching.values.first?(NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true))
        XCTAssertEqual(present.pillOpen, .none, "Your face, or any other window")
        present.toggleControls()
        present.toggleControls()
        XCTAssertEqual(present.pillOpen, .none)
        XCTAssertTrue(watching.isEmpty)
        XCTAssertEqual(added, 3)
    }

    func testTheChatIsNotClosedByAClickElsewhereAndNeedsNoMonitor() async throws {
        try await presenting()
        present.showChat(true)
        XCTAssertTrue(watching.isEmpty)
        present.clickedAway()
        XCTAssertTrue(present.chatUp)
    }

    func testTheMonitorsGoWhenPresentingEnds() async throws {
        try await presenting()
        present.toggleControls()
        present.back()
        XCTAssertTrue(watching.isEmpty)
        XCTAssertEqual(present.pillOpen, .none)
        try await Task.sleep(for: .milliseconds(60))
        try await presenting()
        XCTAssertEqual(present.pillOpen, .none)
        present.toggleControls()
        present.stop()
        try await wait("saved") { !self.present.isOn }
        XCTAssertTrue(watching.isEmpty)
    }

    func testALongListIsNeverOutsideTheRoom() async throws {
        try await presenting()
        present.people = { (0..<40).map { CallGuest(id: "guest-\($0)", name: "Sam", camera: true, mic: true) } }
        present.toggleControls()
        XCTAssertTrue(one.room.contains(try XCTUnwrap(present.windows.wanted.drop)))
    }

    // MARK: Cancel, and the right-click

    func testCancelFromThePillPutsTheTakeInTheTrash() async throws {
        try await presenting()
        let movie = try XCTUnwrap(engine.currentFiles?.movie)
        present.cancel()
        try await wait("cancelled") { !self.present.isOn && !FileManager.default.fileExists(atPath: movie.path) }
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path), "There is a way back")
    }

    func testARightClickOnAFaceHasOnlyTheFaceAndCancel() async throws {
        try await presenting()
        func titles() -> [String] {
            let menu = NSMenu()
            present.fillFace(menu, with: present.menu)
            return menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
        }
        XCTAssertEqual(titles(), ["Circle", "Square", "Wide", "Face Size", "Hide My Face", "-", "Cancel Recording"])
        present.setView(.beside)
        XCTAssertEqual(titles(), ["Face Size", "Hide My Face", "-", "Cancel Recording"])
    }

    func testTheMenuOpensTheControlsAndTheChat() async throws {
        try await presenting()
        let menu = NSMenu()
        present.fill(menu, with: present.menu)
        func pick(_ title: String) throws {
            let item = try XCTUnwrap(menu.items.first { $0.title == title })
            _ = item.target?.perform(item.action, with: item)
        }
        try pick("Show Controls")
        try await wait("open") { self.present.pillOpen == .all }
        try pick("Show Chat")
        try await wait("chat") { self.present.chatUp }
    }
}
