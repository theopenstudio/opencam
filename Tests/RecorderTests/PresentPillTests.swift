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
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", "faceShape", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "presentGuestPlace", "presentPillPlace", PresentModel.tipKey]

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
        model.floating.there = { [unowned self] in [one] }
        model.floating.isOn = { [unowned self] in stream != nil }
        model.floating.minimize()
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

    func testUnderTheFaceInTheMiddleAndAboveOnlyWithNoRoom() {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985)
        for y in [150.0, 400, 700] {
            let face = CGRect(x: 800, y: y, width: 270, height: 270), at = place(face, [], room)
            XCTAssertEqual(at.maxY, face.minY - 8)
            XCTAssertEqual(at.midX, face.midX)
        }
        let low = CGRect(x: 800, y: 75, width: 270, height: 270)
        XCTAssertEqual(place(low, [], room).minY, low.maxY + 8)
        XCTAssertEqual(place(low, [], room).midX, low.midX)
    }

    /// Wherever your face is put, on every monitor: it comes in just far enough, and the pill is right under its middle.
    func testTheFaceLeavesRoomForThePillUnderItsMiddle() {
        for size in sizes {
            let screen = CGRect(origin: CGPoint(x: -300, y: 100), size: size)
            let room = CGRect(x: screen.minX, y: screen.minY + 70, width: size.width, height: size.height - 95), d = SnippetPlaces.face(on: screen)
            for wide in [1.0, 16.0 / 9] {
                for x in [screen.minX, screen.midX - d / 2, screen.maxX - d * wide] {
                    for y in [screen.minY, screen.midY - d / 2, screen.maxY - d] {
                        let face = CGRect(x: x, y: y, width: d * wide, height: d), kept = PillPlaces.over(face, in: room, of: screen)
                        XCTAssertEqual(kept.size, face.size)
                        XCTAssertTrue(screen.contains(kept), "\(size) \(face)")
                        XCTAssertEqual(PillPlaces.over(kept, in: room, of: screen), kept, "Once is enough")
                        for chat in [false, true] {
                            let at = PillPlaces.pill(PillPlaces.size(chat: chat, hidden: true), face: kept, guests: [], in: room)
                            XCTAssertEqual(at.midX, kept.midX, accuracy: 0.01, "\(size) \(face)")
                            XCTAssertEqual(at.maxY, kept.minY - 8, accuracy: 0.01, "\(size) \(face)")
                        }
                    }
                }
            }
            let middle = CGRect(x: screen.midX - d / 2, y: screen.midY - d / 2, width: d, height: d)
            XCTAssertEqual(PillPlaces.over(middle, in: room, of: screen), middle, "With room already nothing moves")
        }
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
                            // The smallest screen with your face in its very middle has no room left for the chat. It lies under the pill there, whose buttons stay in front.
                            if size.width == 1024, face.midX == screen.midX, face.midY == screen.midY, wanted.width == 320 { continue }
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
        // A guest right under your face: above it.
        let middle = CGRect(x: 800, y: 500, width: 200, height: 200), under = CGRect(x: 800, y: 295, width: 200, height: 200)
        XCTAssertEqual(place(middle, [under], room).minY, middle.maxY + 8)
    }

    func testSourceRailKeepsItsHomeAcrossFocusChanges() throws {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985)
        let home = CGRect(x: 12, y: 280, width: PresenterSourceRail.width(expanded: false),
                          height: PresenterSourceRail.height(for: 3, expanded: false))
        let before = try XCTUnwrap(PresenterRailPosition.frame(by: CGRect(x: 700, y: 600, width: 320, height: 44), in: room,
                                                                clearOf: [], count: 3, expanded: false, preferred: home))
        let after = try XCTUnwrap(PresenterRailPosition.frame(by: CGRect(x: 1510, y: 180, width: 320, height: 44), in: room,
                                                               clearOf: [], count: 3, expanded: false, preferred: home))
        XCTAssertEqual(before, after)
        XCTAssertEqual(after.minX, 12)
    }

    func testCollapsedRailCanKeepItsHomeAndMoveAroundAnObstacle() throws {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985)
        let home = CGRect(x: 12, y: 400, width: PresenterSourceRail.width(expanded: false), height: 40)
        let pill = CGRect(x: 900, y: 500, width: 320, height: 44)
        let collapsed = try XCTUnwrap(PresenterRailPosition.frame(by: pill, in: room, clearOf: [], count: 3,
                                                                   expanded: false, collapsed: true, preferred: home))
        XCTAssertEqual(collapsed.minX, 12)
        XCTAssertEqual(collapsed.width, 42)
        XCTAssertEqual(collapsed.height, 40)
        let blocked = try XCTUnwrap(PresenterRailPosition.frame(by: pill, in: room, clearOf: [collapsed], count: 3,
                                                                 expanded: false, collapsed: true, preferred: home))
        XCTAssertFalse(blocked.intersects(collapsed))
    }

    func testStackedFacesHonorTheirManualFirstPositionAndStayApart() {
        let monitor = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let face = CGRect(x: 1350, y: 440, width: 180, height: 180)
        let row = PresentPlaces.row(3, size: 150, at: CGPoint(x: 420, y: 520), beside: face, in: monitor)
        XCTAssertEqual(row.circles.count, 3)
        XCTAssertEqual(row.circles[0].midX, 420, accuracy: 0.01)
        XCTAssertEqual(row.circles[0].midY, 520, accuracy: 0.01)
        XCTAssertTrue(row.isFree(of: face))
        for first in row.circles.indices {
            for second in row.circles.indices where second > first {
                XCTAssertFalse(row.circles[first].intersects(row.circles[second]))
            }
        }
    }

    func testWhatOpensIsOnTheFarSide() {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985)
        let low = CGRect(x: 800, y: 75, width: 270, height: 270), pill = place(low, [], room)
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
        // Only wider, for the sign that says so.
        let now = try XCTUnwrap(present.windows.wanted.pill), was = try XCTUnwrap(at)
        XCTAssertEqual([now.midX, now.minY], [was.midX, was.minY])
        XCTAssertGreaterThan(now.width, was.width)
        present.showFace(true)
        XCTAssertEqual(present.windows.wanted.pill, at)
        present.back()
        XCTAssertNil(present.windows.wanted.pill)
    }

    // MARK: Dragged somewhere

    func testACornerIsTheSameCornerOnEveryMonitorAndAtEveryWidth() {
        for size in sizes {
            let room = CGRect(origin: CGPoint(x: -300, y: 100), size: size)
            for chat in [false, true] {
                let pill = PillPlaces.size(chat: chat), inner = room.insetBy(dx: 12, dy: 12)
                let low = PillPlaces.placed(.init(x: 1, y: 0), pill, in: room), high = PillPlaces.placed(.init(x: 0, y: 1), pill, in: room)
                XCTAssertEqual(low.maxX, inner.maxX, accuracy: 0.01)
                XCTAssertEqual(low.minY, inner.minY, accuracy: 0.01)
                XCTAssertEqual(high.minX, inner.minX, accuracy: 0.01)
                XCTAssertEqual(high.maxY, inner.maxY, accuracy: 0.01)
                for at in [CGPoint(x: 0, y: 0), .init(x: 1, y: 1), .init(x: 0.3, y: 0.7), .init(x: 0.5, y: 0.5)] {
                    let there = PillPlaces.placed(at, pill, in: room), back = PillPlaces.place(of: there, in: room)
                    XCTAssertEqual(back.x, at.x, accuracy: 0.001)
                    XCTAssertEqual(back.y, at.y, accuracy: 0.001)
                }
            }
        }
    }

    func testPastAnEdgeOrNearItGoesToTheEdge() {
        let room = CGRect(x: 0, y: 70, width: 1920, height: 985), size = PillPlaces.size(chat: false)
        XCTAssertEqual(PillPlaces.place(of: CGRect(origin: CGPoint(x: 5000, y: -400), size: size), in: room), .init(x: 1, y: 0))
        XCTAssertEqual(PillPlaces.place(of: CGRect(origin: CGPoint(x: 24, y: room.maxY - size.height - 20), size: size), in: room), .init(x: 0, y: 1))
        // A room smaller than the pill, and a place that was written wrong.
        let tiny = CGRect(x: 0, y: 0, width: 100, height: 20)
        XCTAssertEqual(PillPlaces.place(of: CGRect(origin: .zero, size: size), in: tiny), .zero)
        XCTAssertTrue(room.contains(PillPlaces.placed(.init(x: 9, y: -9), size, in: room)))
    }

    func testDraggedItStaysThereAndTheNextTimeToo() async throws {
        try await presenting(stream: nil)
        let size = try XCTUnwrap(present.windows.wanted.pill).size, layout = model.scene.scene
        let to = CGRect(origin: CGPoint(x: 300, y: 600), size: size)
        present.pillMoved(to: to)
        XCTAssertEqual(present.windows.wanted.pill, to, "Under the mouse it is where the mouse has it")
        XCTAssertNil(present.pillPlace, "Not noted before the mouse lets go")
        present.dragEnded()
        let at = try XCTUnwrap(present.windows.wanted.pill)
        XCTAssertEqual(at.minX, 300, accuracy: 0.01)
        XCTAssertEqual(at.minY, 600, accuracy: 0.01)
        // Your face goes somewhere else, and the pill does not.
        present.faceMoved(to: CGRect(x: 100, y: 100, width: present.circle.width, height: present.circle.height))
        XCTAssertEqual(present.windows.wanted.pill, at)
        present.faceMoved(to: CGRect(x: 900, y: 500, width: present.circle.width, height: present.circle.height))
        XCTAssertEqual(present.windows.wanted.pill, at)
        XCTAssertEqual(model.scene.scene.arrangement, layout.arrangement, "Nothing in the video changes with the pill")
        present.back()
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertNil(present.windows.wanted.pill)
        present.start(on: [one])
        try await wait("again") { self.present.isOn }
        XCTAssertEqual(present.windows.wanted.pill, at)
    }

    /// Dropped about under your face, it is right under it again. In the corner your face comes in for it, in the video too.
    func testLetGoNearYourFaceItIsUnderItsMiddleAgain() async throws {
        try await presenting(stream: nil)
        let first = try XCTUnwrap(present.windows.wanted.pill)
        XCTAssertEqual(first.midX, present.circle.midX, accuracy: 0.01)
        XCTAssertEqual(first.maxY, present.circle.minY - 8, accuracy: 0.01)
        present.putPill(.init(x: 0, y: 1))
        let corner = CGRect(x: one.frame.maxX - present.circle.width, y: one.frame.minY, width: present.circle.width, height: present.circle.height)
        present.faceMoved(to: corner)
        present.dragEnded()
        XCTAssertEqual(present.circle, corner, "With the pill somewhere else your face goes all the way")
        let there = model.scene.scene.card(.me)?.box
        let home = PillPlaces.over(corner, in: one.room, of: one.frame)
        present.pillMoved(to: CGRect(x: home.midX - first.width / 2 + 20, y: home.minY - 8 - first.height - 15, width: first.width, height: first.height))
        present.dragEnded()
        XCTAssertNil(present.pillPlace)
        XCTAssertEqual(present.circle, home)
        XCTAssertNotEqual(model.scene.scene.card(.me)?.box, there, "The video has your face where the monitor has it")
        let pill = try XCTUnwrap(present.windows.wanted.pill)
        XCTAssertEqual(pill.midX, home.midX, accuracy: 0.01)
        XCTAssertEqual(pill.maxY, home.minY - 8, accuracy: 0.01)
        // Your face dragged into the corner again stops where the pill still fits.
        present.faceMoved(to: corner)
        XCTAssertEqual(present.circle, home)
    }

    func testDraggingThePillChangesNothingInTheVideo() async throws {
        try await presenting(stream: nil)
        let before = model.scene.scene, size = try XCTUnwrap(present.windows.wanted.pill).size
        present.pillMoved(to: CGRect(origin: CGPoint(x: 20, y: 900), size: size))
        present.dragEnded()
        XCTAssertEqual(model.scene.scene, before)
    }

    func testTheMenuPutsItInACornerAndBackByYourFace() async throws {
        try await presenting(stream: nil)
        func menu() -> NSMenu { let m = NSMenu(); present.fillPill(m, with: present.menu); return m }
        func pick(_ title: String) throws {
            let item = try XCTUnwrap(menu().items.first { $0.title == title })
            _ = item.target?.perform(item.action, with: item)
        }
        XCTAssertEqual(menu().items.map { $0.isSeparatorItem ? "-" : $0.title }, ["Top Left", "Top Right", "Bottom Left", "Bottom Right", "-", "By My Face"])
        XCTAssertEqual(menu().items.filter { $0.state == .on }.map(\.title), ["By My Face"])
        let first = present.windows.wanted.pill, inner = one.room.insetBy(dx: 12, dy: 12)
        try pick("Top Right")
        try await wait("moved") { self.present.pillPlace == .init(x: 1, y: 1) }
        let at = try XCTUnwrap(present.windows.wanted.pill)
        XCTAssertEqual(at.maxX, inner.maxX, accuracy: 0.01)
        XCTAssertEqual(at.maxY, inner.maxY, accuracy: 0.01)
        XCTAssertEqual(menu().items.filter { $0.state == .on }.map(\.title), ["Top Right"])
        try pick("By My Face")
        try await wait("back") { self.present.pillPlace == nil }
        XCTAssertEqual(present.windows.wanted.pill, first)
    }

    /// The real window, never shown: your camera, the time and the glass between are what it is dragged by, and every button is a button.
    func testItIsDraggedByEverythingButItsButtons() async throws {
        try await presenting(stream: nil)
        for chat in [false, true] {
            stream = chat ? "room-1" : nil
            let size = PillPlaces.size(chat: chat, ends: false), pill = present.windows.makePill(), host = try XCTUnwrap(pill.contentView as? SnippetHost<PresentPill>)
            XCTAssertEqual(host.makeMenu?().items.count, 6)
            XCTAssertTrue(pill.delegate === present.windows)
            XCTAssertTrue(pill.isMovable)
            pill.setFrame(CGRect(origin: .zero, size: CGSize(width: size.width + Icy.shadow * 2, height: size.height + Icy.shadow * 2)), display: false)
            host.layoutSubtreeIfNeeded()
            /// From the left of the glass, at its middle.
            func hit(_ x: Double, _ y: Double = PillPlaces.height / 2) -> NSView? { host.hitTest(CGPoint(x: Icy.shadow + x, y: Icy.shadow + y)) }
            let buttons = PillPlaces.inset + PillPlaces.camera.width + 8 + 14 + PillPlaces.time + 4
            for x in [10, 34, 60, 70, 90, buttons - 6] { XCTAssertTrue(hit(x) is PillGrip, "\(x): \(String(describing: hit(x)))") }
            XCTAssertTrue(hit(buttons + 13, 3) is PillGrip, "Above a button")
            XCTAssertFalse(hit(buttons + 46) is PillGrip, "End Session")
            let count = chat ? 7 : 6
            for n in 0..<count { XCTAssertFalse(hit(buttons + 98 + 13 + Double(n) * 28) is PillGrip, "Button \(n)") }
            for x in [size.width - 4 - 13, size.width - 4 - 26 - 2 - 13] { XCTAssertFalse(hit(x) is PillGrip, "\(x)") }
            // A press there starts macOS's own dragging of the window.
            let grip = try XCTUnwrap(hit(34) as? PillGrip)
            var dragged: NSWindow?
            grip.drag = { window, _ in dragged = window }
            XCTAssertTrue(grip.acceptsFirstMouse(for: nil))
            grip.mouseDown(with: try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            XCTAssertTrue(dragged === pill)
            pill.close()
        }
    }

    /// Onto another monitor of the take: that one is the main one, and the pill is where it was let go.
    func testDraggedToAnotherMonitor() async throws {
        let tv = Monitor(id: 92, name: "Television", frame: CGRect(x: 1920, y: 0, width: 1280, height: 720), room: CGRect(x: 1920, y: 0, width: 1280, height: 695))
        let desk = one
        present.there = { [desk, tv] }
        present.mouse = { CGPoint(x: 100, y: 100) }
        present.shareMore = { _, capture in
            await Task.yield()
            capture.onChange?(tv.frame.size, nil)
        }
        stream = nil
        model.record()
        engine.currentTime = 1
        present.start(on: [desk, tv])
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(present.monitor?.id, desk.id)
        let size = try XCTUnwrap(present.windows.wanted.pill).size
        present.pillMoved(to: CGRect(origin: CGPoint(x: 2300, y: 300), size: size))
        XCTAssertEqual(present.monitor?.id, desk.id, "Not before the mouse lets go")
        present.dragEnded()
        XCTAssertEqual(present.monitor?.id, tv.id)
        let at = try XCTUnwrap(present.windows.wanted.pill)
        XCTAssertEqual(at.minX, 2300, accuracy: 0.01)
        XCTAssertEqual(at.minY, 300, accuracy: 0.01)
        // Off every monitor: at the nearest edge.
        present.pillMoved(to: CGRect(origin: CGPoint(x: 9000, y: 300), size: size))
        present.dragEnded()
        XCTAssertEqual(try XCTUnwrap(present.windows.wanted.pill).maxX, tv.room.maxX - 12, accuracy: 0.01)
    }

    /// Wherever it is, what opens from it is on the monitor and never over the pill, also with the pen's strip.
    func testWhatOpensFitsWhereverThePillIs() async throws {
        try await presenting()
        for pen in [false, true] {
            present.pen.set(pen)
            for x in [0, 0.5, 1.0] {
                for y in [0, 0.5, 1.0] {
                    present.putPill(.init(x: x, y: y))
                    for open in [PillOpen.all] {
                        present.setOpen(open)
                        let pill = try XCTUnwrap(present.windows.wanted.pill), drop = try XCTUnwrap(present.windows.wanted.drop)
                        XCTAssertTrue(one.room.contains(drop), "\(x) \(y) \(open) \(pen)")
                        XCTAssertFalse(drop.insetBy(dx: 0.5, dy: 0.5).intersects(pill), "\(x) \(y) \(open) \(pen)")
                        guard pen else { continue }
                        let strip = try XCTUnwrap(present.pen.stripRect)
                        XCTAssertTrue(one.room.contains(strip))
                        XCTAssertFalse(strip.insetBy(dx: 0.5, dy: 0.5).intersects(pill))
                    }
                }
            }
        }
        present.pen.set(false)
    }

    /// Said once, at the pill, and never again once it is known.
    func testTheTipIsSaidOnce() async throws {
        present.tellsTip = { !UserDefaults.standard.bool(forKey: PresentModel.tipKey) }
        try await presenting(stream: nil)
        XCTAssertEqual(present.door, .tip)
        present.pillMoved(to: CGRect(x: 300, y: 600, width: 300, height: 44))
        XCTAssertNil(present.door, "It was moved, so it is known")
        present.dragEnded()
        present.back()
        try await Task.sleep(for: .milliseconds(60))
        present.start(on: [one])
        try await wait("again") { self.present.isOn }
        XCTAssertNil(present.door)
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
        XCTAssertTrue(watching.isEmpty, "Nothing is looked for")
        XCTAssertEqual(present.pillOpen, .none, "It is no part of the pill")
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
        XCTAssertEqual(model.ending?.why, .cancel, "It asks, and goes on recording")
        XCTAssertEqual(model.state, .recording)
        model.endAnyway()
        try await wait("cancelled") { !self.present.isOn && !FileManager.default.fileExists(atPath: movie.path) }
        model.putBack()
        XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path), "There is a way back")
    }

    func testARightClickOnAFaceHasOnlyTheFaceAndCancel() async throws {
        try await presenting()
        func titles() -> [String] {
            let menu = NSMenu()
            present.fillFace(menu, with: present.menu, of: .me)
            return menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
        }
        XCTAssertEqual(titles(), ["Little Ball", "Hide My Face", "-", "Circle", "Square", "Wide", "Face Size", "-", "Cancel Recording..."])
        present.setView(.beside)
        XCTAssertEqual(titles(), ["Little Ball", "Hide My Face", "-", "Face Size", "-", "Cancel Recording..."])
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
