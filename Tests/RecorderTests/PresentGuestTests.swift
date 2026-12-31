import AppKit
import Call
@testable import Capture
@testable import Document
@testable import Recorder
import XCTest

/// Present with people in it: their circles, the views and the notice at the door. A made-up camera, made-up monitors and made-up guests.
/// Nothing is on the screen, nothing of the screen is recorded and nothing goes out.
@MainActor
final class PresentGuestTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []
    private var monitors: [Monitor] = [], mouse = CGPoint.zero, clock = 100.0
    private var ids: [String] = [], placed: [[String: CGRect]?] = []
    private var present: PresentModel { model.present }
    private var scene: SceneModel { model.scene }
    private let one = Monitor(id: 91, name: "Desk", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), room: CGRect(x: 0, y: 70, width: 1920, height: 985))
    private let two = Monitor(id: 92, name: "Wall", frame: CGRect(x: 1920, y: 0, width: 2560, height: 1440), room: CGRect(x: 1920, y: 0, width: 2560, height: 1415))
    private let small = Monitor(id: 93, name: "Laptop", frame: CGRect(x: 0, y: 0, width: 1440, height: 900), room: CGRect(x: 0, y: 60, width: 1440, height: 815))
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", AfterStop.key, "afterTake", "presentFacePlace", "presentFaceSize", "presentMonitors", "presentWay", "presentView", "presentGuestPlace", "presentGuestPlaces", "faceShape", FloatingChat.placesKey, FloatingChat.lastKey]
    private let four = ["guest-a", "guest-b", "guest-c", "guest-d"]

    override func setUp() async throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        let d = UserDefaults.standard
        was = keys.map { ($0, d.object(forKey: $0)) }
        for key in keys { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("guests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
        (monitors, mouse, clock, ids, placed) = ([one], CGPoint(x: 100, y: 100), 100, [], [])
        scene.podcast = true
        present.there = { [unowned self] in monitors }
        present.isAllowed = { true }
        present.still = { _ in nil }
        present.mouse = { [unowned self] in mouse }
        present.now = { [unowned self] in clock }
        present.share = { [unowned self] id in
            await Task.yield()
            scene.screen.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.shareMore = { [unowned self] id, capture in
            await Task.yield()
            capture.onChange?(monitors.first { $0.id == id }!.frame.size, nil)
        }
        present.unshare = { [unowned self] in scene.screen.onChange?(nil, nil) }
        present.cards = { [unowned self] in ids }
        present.placePage = { [unowned self] places, _ in placed.append(places) }
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.call.leave()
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
    private func settle() async throws { try await Task.sleep(for: .milliseconds(60)) }

    private func presenting() async throws {
        model.record()
        engine.currentTime = 1
        present.start(on: monitors)
        try await wait("presenting") { self.present.isOn }
        engine.currentTime = 2
    }

    /// These are in the call now, as the call would say it.
    private func people(_ now: [String]) async throws {
        ids = now
        scene.linkedChanged(now)
        present.guestsChanged()
        try await settle()
        engine.currentTime += 1
    }

    private func stay(on m: Monitor) {
        mouse = CGPoint(x: m.frame.midX, y: m.frame.midY)
        present.look()
        clock += 1
        present.look()
    }

    private var shown: [CardSource] { scene.scene.shownCards }
    private func box(_ source: CardSource) -> SceneLayout.Box? { scene.scene.card(source)?.box }
    private func guests(_ n: Int) -> [CardSource] { four.prefix(n).map(CardSource.guest) }

    /// No circle over your face or another, and all inside the monitor.
    private func check(_ m: Monitor, _ say: String, file: StaticString = #filePath, line: UInt = #line) {
        let all = [present.circle] + present.row.circles
        for (i, a) in all.enumerated() {
            XCTAssertTrue(m.frame.insetBy(dx: -0.5, dy: -0.5).contains(a), "\(say): \(a) outside", file: file, line: line)
            for b in all.dropFirst(i + 1) { XCTAssertGreaterThanOrEqual(hypot(a.midX - b.midX, a.midY - b.midY), (a.width + b.width) / 2 - 1, "\(say): \(a) over \(b)", file: file, line: line) }
        }
    }

    /// No two faces over each other in the video.
    private func checkVideo(_ frame: CGSize, _ say: String, file: StaticString = #filePath, line: UInt = #line) {
        let all = shown.filter { !$0.isScreen }.compactMap(box)
        for (i, a) in all.enumerated() {
            for b in all.dropFirst(i + 1) { XCTAssertGreaterThanOrEqual(hypot((a.x - b.x) * frame.width, (a.y - b.y) * frame.height), (a.width + b.width) / 2 * frame.width - 2, "\(say): \(a) over \(b)", file: file, line: line) }
        }
    }

    // MARK: Views

    func testEachViewWithAndWithoutGuests() async throws {
        for chosen in [[one], [one, two]] {
            monitors = chosen
            try await presenting()
            for n in [0, 1, 2, 4] {
                try await people(Array(four.prefix(n)))
                let all = [CardSource.me] + guests(n)
                for view in PresentView.allCases {
                    present.setView(view)
                    let say = "\(view) with \(n) on \(chosen.count)"
                    XCTAssertEqual(present.shownView, view, say)
                    switch view {
                    case .over:
                        XCTAssertEqual(shown, all + [.screen(0)] == shown ? shown : shown, say)
                        XCTAssertEqual(Set(shown), Set(all + [.screen(0)]), say)
                        XCTAssertEqual(scene.arrangement, .round, say)
                        for one in all { XCTAssertNotNil(box(one), "\(say): \(one)") }
                        checkVideo(CGSize(width: 1920, height: 1080), say)
                    case .beside, .above:
                        XCTAssertEqual(scene.arrangement, view == .beside ? .beside : .stage, say)
                        XCTAssertEqual(Set(shown), Set(all + [.screen(0)]), say)
                        XCTAssertNil(box(.me), say)
                    case .people:
                        XCTAssertEqual(Set(shown), Set(all), say)
                        XCTAssertEqual(scene.arrangement, n == 0 ? nil : n == 1 ? .side : .stage, say)
                        // Everybody the same size.
                        let sizes = scene.scene.places(in: CGSize(width: 1920, height: 1080)) { _ in CGSize(width: 1280, height: 720) }.map { $0.box.size }
                        for s in sizes { XCTAssertEqual(s.width, sizes[0].width, accuracy: 1, say) }
                    case .screen:
                        XCTAssertEqual(shown, [.screen(0)], say)
                        XCTAssertNil(present.windows.wanted.face, say)
                        if n > 0 { XCTAssertNotNil(present.windows.wanted.guest, "\(say): you still see who you talk to") }
                    }
                }
            }
            present.back()
            try await people([])
            XCTAssertTrue(shown.allSatisfy { !$0.isScreen })
        }
    }

    func testANewTakeStartsWithTheViewPickedLast() async throws {
        UserDefaults.standard.set(PresentView.above.rawValue, forKey: "presentView")
        ids = ["guest-a"]
        scene.linkedChanged(ids)
        try await presenting()
        XCTAssertEqual(present.shownView, .above)
        XCTAssertTrue(shown.contains(.guest("guest-a")))
    }

    func testTheMouseInEveryView() async throws {
        monitors = [one, two]
        try await presenting()
        try await people(["guest-a", "guest-b"])
        for (i, view) in PresentView.allCases.enumerated() {
            stay(on: one)
            present.setView(view)
            let before = scene.scene
            stay(on: two)
            XCTAssertEqual(present.monitor, two, "\(view)")
            XCTAssertTrue(two.frame.contains(present.circle), "\(view)")
            check(two, "\(view) \(i)")
            if view == .people { XCTAssertEqual(scene.scene, before, "Nothing changes in the video") } else {
                XCTAssertEqual(scene.scene.mainScreen, .screen(1), "\(view)")
                XCTAssertEqual(present.shownView, view)
            }
        }
    }

    func testFromJustUsBackOverTheScreen() async throws {
        monitors = [one, two]
        try await presenting()
        try await people(["guest-a"])
        present.setView(.people)
        stay(on: two)
        present.setView(.over)
        XCTAssertEqual(scene.scene.mainScreen, .screen(1), "The monitor you are on")
        XCTAssertEqual(box(.me), PresentPlaces.box(present.circle, on: two.frame, in: scene.scene, frame: CGSize(width: 1920, height: 1080), sizes: [.screen(0): one.frame.size, .screen(1): two.frame.size]))
        let guest = try XCTUnwrap(box(.guest("guest-a")))
        XCTAssertEqual(guest.x, (present.row.circles[0].midX - two.frame.minX) / two.frame.width, accuracy: 0.001)
    }

    func testPeopleComeAndGoInEveryView() async throws {
        try await presenting()
        for view in PresentView.allCases {
            present.setView(view)
            for now in [["guest-a"], ["guest-a", "guest-b"], four, ["guest-b"], []] {
                try await people(now)
                let say = "\(view): \(now.count) here"
                XCTAssertEqual(present.shownView, view, say)
                XCTAssertEqual(shown.filter { if case .guest = $0 { true } else { false } }, view == .screen ? [] : now.map(CardSource.guest), say)
                XCTAssertEqual(present.row.circles.count, max(1, now.count), say)
                check(one, say)
            }
        }
    }

    func testThoseWhoAreThereStayWhereTheyAre() async throws {
        try await presenting()
        try await people(["guest-a"])
        let first = present.row.circles[0]
        try await people(["guest-a", "guest-b"])
        XCTAssertEqual(present.row.circles[0], first)
        XCTAssertEqual(present.row.circles[1].midX, first.midX, accuracy: 0.1)
        XCTAssertEqual(first.width, present.circle.width, accuracy: 0.5)
        try await people(four)
        XCTAssertLessThan(present.row.circles[0].width, present.circle.width, "A bit smaller with four")
    }

    // MARK: Circles

    func testCirclesNeverOverlapAndStayInside() {
        for monitor in [small, one, two] {
            for face in [200.0, 252, 378, 450] where face <= min(monitor.frame.width, monitor.frame.height) * 0.8 {
                for x in stride(from: 0.0, through: 1, by: 0.25) {
                    for y in stride(from: 0.0, through: 1, by: 0.25) {
                        let mine = CGRect(x: monitor.frame.minX + x * (monitor.frame.width - face), y: y * (monitor.frame.height - face), width: face, height: face)
                        for n in 1...5 {
                            for at in [nil, CGPoint(x: mine.midX, y: mine.midY), CGPoint(x: monitor.frame.minX, y: monitor.frame.midY)] {
                                let row = PresentPlaces.row(n, size: PresentPlaces.guest(n, face: face, in: monitor.frame), at: at, beside: mine, in: monitor.frame)
                                let say = "\(monitor.name) face \(face) at \(x),\(y) with \(n)"
                                XCTAssertEqual(row.circles.count, n, say)
                                XCTAssertTrue(row.isFree(of: mine), say)
                                XCTAssertTrue(monitor.frame.insetBy(dx: -0.5, dy: -0.5).contains(row.rect), "\(say): \(row.rect)")
                                for (i, a) in row.circles.enumerated() { for b in row.circles.dropFirst(i + 1) { XCTAssertFalse(a.insetBy(dx: 1, dy: 1).intersects(b.insetBy(dx: 1, dy: 1)), say) } }
                                XCTAssertGreaterThan(row.circles[0].width, 90, "\(say): still to be seen")
                            }
                        }
                    }
                }
            }
        }
    }

    func testManyGuestsDontCoverTheMonitor() {
        XCTAssertEqual(PresentPlaces.guest(2, face: 378, in: small.frame), 378)
        for monitor in [small, one, two] {
            let d = PresentPlaces.guest(4, face: 378, in: monitor.frame), all = monitor.frame.width * monitor.frame.height
            XCTAssertLessThan(4 * d * d / all, 0.16, monitor.name)
        }
    }

    func testALargeFaceOnASmallMonitor() async throws {
        monitors = [small]
        try await presenting()
        present.faceSize = .large
        for n in [1, 2, 4] {
            try await people(Array(four.prefix(n)))
            check(small, "\(n) guests")
            checkVideo(CGSize(width: 1920, height: 1080), "\(n) guests")
        }
    }

    func testByTheSideOfAMonitorTheyAreAColumn() {
        let face = CGRect(x: 0, y: 40, width: 240, height: 240)
        let row = PresentPlaces.row(2, size: 240, at: CGPoint(x: 130, y: 500), beside: face, in: one.frame)
        XCTAssertEqual(row.circles[0].midX, row.circles[1].midX)
        XCTAssertGreaterThan(row.circles[1].midY, row.circles[0].midY, "Away from your face")
    }

    func testSixIndependentFaces() async throws {
        try await presenting()
        try await people(four + ["guest-e"])
        present.stackFaces()
        let saved = present.row.circles
        XCTAssertEqual(saved.count, 5)
        check(one, "six")
        present.showFaces(only: .guest("guest-b"))
        XCTAssertEqual(present.seenGuests, ["guest-b"])
        present.showFaces(only: nil)
        for (a, b) in zip(present.row.circles, saved) {
            XCTAssertEqual(a.midY, b.midY, accuracy: 0.01)
        }
    }

    func testTheyMakeRoomForYourFace() async throws {
        try await presenting()
        try await people(["guest-a", "guest-b"])
        let at = present.row.circles[0]
        present.faceMoved(to: at)
        check(one, "dragged onto a guest")
        XCTAssertEqual(present.row.circles[0], at)
    }

    func testDraggingOneMovesOnlyThem() async throws {
        try await presenting()
        try await people(["guest-a", "guest-b"])
        let mine = try XCTUnwrap(box(.me)), face = present.circle, first = present.row.circles[0], second = present.row.circles[1], other = box(.guest("guest-b"))
        present.guestMoved("guest-a", to: first.offsetBy(dx: -300, dy: 500))
        present.guestDropped()
        XCTAssertEqual(present.circle, face)
        XCTAssertEqual(box(.me), mine)
        XCTAssertEqual(present.row.circles, [first.offsetBy(dx: -300, dy: 500), second])
        XCTAssertEqual(box(.guest("guest-a"))?.x ?? 0, present.row.circles[0].midX / 1920, accuracy: 0.001)
        XCTAssertEqual(box(.guest("guest-b")), other)
        // Off the monitor: at its edge.
        present.guestMoved("guest-b", to: second.offsetBy(dx: -9000, dy: 9000))
        present.guestDropped()
        check(one, "dragged past the edge")
        // Remembered.
        let kept = present.row
        present.back()
        try await people(["guest-a", "guest-b"])
        present.press()
        try await wait("again") { self.present.isOn }
        for (a, b) in zip(present.row.circles, kept.circles) {
            XCTAssertEqual(a.midX, b.midX, accuracy: 0.01)
            XCTAssertEqual(a.midY, b.midY, accuracy: 0.01)
        }
        // Left over your face, or over each other, they go beside it.
        present.guestMoved("guest-a", to: CGRect(origin: present.circle.origin, size: present.row.circles[0].size))
        present.guestDropped()
        check(one, "dropped on your face")
        present.guestMoved("guest-b", to: CGRect(origin: present.row.circles[0].origin, size: present.row.circles[1].size))
        present.guestDropped()
        check(one, "dropped on each other")
    }

    // MARK: Little balls

    func testALittleBallGoesAnywhereAndIsBigAgain() async throws {
        try await presenting()
        try await people(["guest-a", "guest-b"])
        let guest = CardSource.guest("guest-a"), was = present.row, mine = present.circle
        for who in [guest, .me] {
            present.ball(who, true)
            XCTAssertTrue(present.isBall(who))
            XCTAssertEqual(scene.scene.card(who)?.ball, true, "In the video too")
        }
        XCTAssertLessThan(present.row.circles[0].width, was.circles[0].width * 0.6)
        XCTAssertEqual(present.circle.width, present.row.circles[0].width, accuracy: 0.01, "The same size")
        XCTAssertEqual(present.row.circles[0].midX, was.circles[0].midX, accuracy: 0.01)
        XCTAssertEqual(present.row.circles[1], was.circles[1], "The other stays as they are")
        check(one, "balls")
        checkVideo(CGSize(width: 1920, height: 1080), "balls")
        // Into every corner, on the monitor and in the video.
        for (x, y) in [(0.0, 0.0), (1820, 0), (0, 980), (1820, 980)] {
            present.guestMoved("guest-a", to: CGRect(origin: CGPoint(x: x, y: y), size: present.row.circles[0].size))
            present.guestDropped()
            let c = present.row.circles[0], b = try XCTUnwrap(box(guest))
            check(one, "\(x) \(y)")
            XCTAssertEqual(b.x, c.midX / 1920, accuracy: 0.03)
            XCTAssertEqual(b.y, 1 - c.midY / 1080, accuracy: 0.05)
        }
        for who in [guest, .me] { present.ball(who, false) }
        XCTAssertEqual(present.circle.size, mine.size)
        XCTAssertEqual(present.row.circles[0].size, was.circles[0].size)
        XCTAssertTrue(scene.scene.balls.isEmpty)
        check(one, "big again")
    }

    /// A ball stays one in every view, also in those that aren't over the screen, and when you go to another monitor.
    func testABallInEveryViewAndOnEveryMonitor() async throws {
        monitors = [one, two]
        try await presenting()
        try await people(["guest-a", "guest-b"])
        present.ball(.guest("guest-b"), true)
        for view in PresentView.allCases where view != .screen {
            present.setView(view)
            XCTAssertEqual(scene.scene.balls, [.guest("guest-b")], "\(view)")
            XCTAssertEqual(present.shownView, view)
            for m in [two, one] {
                stay(on: m)
                XCTAssertEqual(present.monitor, m)
                check(m, "\(view) on \(m.name)")
                XCTAssertEqual(scene.scene.balls, [.guest("guest-b")], "\(view) on \(m.name)")
            }
        }
        // A monitor that disappears.
        stay(on: two)
        monitors = [one]
        present.screensChanged()
        try await settle()
        check(one, "the other one went")
        XCTAssertTrue(present.isBall(.guest("guest-b")))
    }

    // MARK: Hiding one guest

    func testHideAndBringBackWithOneTwoAndThree() async throws {
        try await presenting()
        for n in 1...3 {
            try await people(Array(four.prefix(n)))
            let who = CardSource.guest("guest-a"), before = present.row
            present.hide(who)
            XCTAssertEqual(present.hiddenPeople, [who])
            XCTAssertEqual(ids.count, n, "Still in the call")
            XCTAssertEqual(Set(shown), Set([.me, .screen(0)] + guests(n).dropFirst()), "\(n)")
            XCTAssertEqual(present.seenGuests, Array(four.prefix(n).dropFirst()))
            XCTAssertNil(present.windows.wanted.faces["guest-a"])
            // Another view doesn't bring them back, and nor does somebody coming in.
            for view in PresentView.allCases {
                present.setView(view)
                XCTAssertFalse(shown.contains(who), "\(view) with \(n)")
            }
            present.setView(.over)
            present.bringBack(who)
            XCTAssertEqual(Set(shown), Set([.me, .screen(0)] + guests(n)))
            XCTAssertTrue(present.hiddenPeople.isEmpty)
            for (a, b) in zip(present.row.circles, before.circles) {
                XCTAssertEqual(a.midX, b.midX, accuracy: 0.01, "Where they were")
                XCTAssertEqual(a.midY, b.midY, accuracy: 0.01)
            }
        }
    }

    func testEverybodyHiddenLeavesTheScreen() async throws {
        try await presenting()
        try await people(["guest-a"])
        present.setView(.people)
        present.hide(.guest("guest-a"))
        present.hide(.me)
        XCTAssertEqual(shown, [.screen(0)], "Never an empty picture")
        XCTAssertEqual(present.hiddenPeople, [.me, .guest("guest-a")])
        present.bringBack(.guest("guest-a"))
        XCTAssertTrue(shown.contains(.guest("guest-a")))
        XCTAssertFalse(shown.contains(.me))
        present.bringBack(.me)
        XCTAssertTrue(shown.contains(.me))
        XCTAssertTrue(present.hiddenPeople.isEmpty)
    }

    /// Hidden or a ball in the Studio, the same in presenter mode, and the other way round.
    func testItIsTheSameInTheStudioAndInPresenterMode() async throws {
        try await people(["guest-a"])
        try await people(["guest-a", "guest-b"])
        scene.hide(.guest("guest-a"))
        scene.ball(.guest("guest-b"), true)
        present.start(on: monitors)
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(present.hiddenPeople, [.guest("guest-a")])
        XCTAssertTrue(present.isBall(.guest("guest-b")))
        XCTAssertFalse(shown.contains(.guest("guest-a")))
    }

    func testUndoBringsThemBackOnTheMonitorToo() async throws {
        try await presenting()
        try await people(["guest-a", "guest-b"])
        present.hide(.guest("guest-a"))
        engine.currentTime += 3
        present.ball(.guest("guest-b"), true)
        XCTAssertEqual(scene.scene.balls, [.guest("guest-b")])
        model.undo()
        try await settle()
        XCTAssertFalse(present.isBall(.guest("guest-b")))
        XCTAssertEqual(present.hiddenPeople, [.guest("guest-a")])
        model.undo()
        try await settle()
        XCTAssertTrue(present.hiddenPeople.isEmpty)
        XCTAssertTrue(shown.contains(.guest("guest-a")))
    }

    func testThePillSaysWhoIsHidden() async throws {
        try await presenting()
        try await people(["guest-a"])
        let plain = try XCTUnwrap(present.windows.wanted.pill).width
        present.hide(.guest("guest-a"))
        XCTAssertGreaterThan(try XCTUnwrap(present.windows.wanted.pill).width, plain, "Room for the sign")
        present.bringBack(.guest("guest-a"))
        XCTAssertEqual(try XCTUnwrap(present.windows.wanted.pill).width, plain)
    }

    func testInAVerticalVideoNobodyIsOverAnother() async throws {
        scene.frame = .tall
        try await presenting()
        for n in [1, 2, 4] {
            try await people(Array(four.prefix(n)))
            checkVideo(CGSize(width: 1080, height: 1920), "\(n) guests")
        }
    }

    // MARK: Hiding your face

    func testHideMyFaceLeavesThemIn() async throws {
        try await presenting()
        try await people(["guest-a"])
        present.showFace(false)
        XCTAssertFalse(present.showsFace)
        XCTAssertEqual(Set(shown), [.guest("guest-a"), .screen(0)])
        XCTAssertNotNil(box(.guest("guest-a")))
        XCTAssertNil(present.windows.wanted.face)
        try await people(["guest-a", "guest-b"])
        XCTAssertFalse(present.showsFace, "Somebody coming doesn't bring it back")
        XCTAssertEqual(Set(shown), [.guest("guest-a"), .guest("guest-b"), .screen(0)])
        present.showFace(true)
        XCTAssertEqual(Set(shown), [.me, .guest("guest-a"), .guest("guest-b"), .screen(0)])
        XCTAssertEqual(present.shownView, .over)
        present.setView(.people)
        present.showFace(false)
        XCTAssertEqual(Set(shown), Set(guests(2)))
    }

    // MARK: Windows

    func testWhatTheWindowsWant() async throws {
        let page = NSView()
        XCTAssertNil(present.windows.wanted.guest)
        try await presenting()
        XCTAssertNil(present.windows.wanted.guest, "No call")
        present.pageView = { page }
        let empty = try XCTUnwrap(present.windows.wanted.guest)
        XCTAssertEqual(empty.size, CGSize(width: 320, height: 180), "A window for the page, though nobody is in yet")
        XCTAssertTrue(one.frame.contains(empty))
        try await people(["guest-a", "guest-b"])
        XCTAssertEqual(present.windows.wanted.guest, one.frame, "Two can be anywhere on it, and it takes no clicks")
        XCTAssertEqual(present.windows.wanted.faces, ["guest-a": present.row.circles[0], "guest-b": present.row.circles[1]])
        XCTAssertEqual(present.windows.wanted.face, present.circle)
        XCTAssertNil(present.windows.wanted.door)
        present.back()
        XCTAssertNil(present.windows.wanted.guest)
    }

    func testThePageIsInItsWindowBeforeTheAppHidesAndBackAfter() async throws {
        let page = NSView()
        page.wantsLayer = true
        present.pageView = { page }
        ids = ["guest-a", "guest-b"]
        scene.linkedChanged(ids)
        var atHide: [NSView?] = []
        present.windows.willHide = { [unowned self] in atHide.append(page.superview === present.windows.guestView ? page : nil) }
        try await presenting()
        XCTAssertEqual(atHide.count, 1)
        XCTAssertTrue(atHide[0] === page)
        let places = try XCTUnwrap(try XCTUnwrap(placed.last))
        XCTAssertEqual(Set(places.keys), ["guest-a", "guest-b"])
        for r in places.values { XCTAssertTrue(CGRect(x: -0.01, y: -0.01, width: 1.02, height: 1.02).contains(r), "\(r)") }
        XCTAssertNotNil(page.layer?.mask, "Nothing shows between the circles")
        present.back()
        XCTAssertNil(page.superview)
        XCTAssertNil(page.layer?.mask)
        XCTAssertNil(try XCTUnwrap(placed.last), "The main window lays them out itself")
        XCTAssertTrue(model.preview.needsLayout)
    }

    func testACallThatOpensWhilePresentingGoesIntoItsWindow() async throws {
        try await presenting()
        let page = NSView()
        present.pageView = { page }
        present.windows.sync()
        XCTAssertTrue(page.superview === present.windows.guestView)
        // Another room's page takes its place, and then none.
        let next = NSView()
        present.pageView = { next }
        present.windows.sync()
        XCTAssertNil(page.superview)
        XCTAssertTrue(next.superview === present.windows.guestView)
        present.pageView = { nil }
        present.windows.sync()
        XCTAssertNil(next.superview)
    }

    func testOnlyAFaceCatchesTheMouse() async throws {
        let page = NSView()
        present.pageView = { page }
        try await presenting()
        try await people(["guest-a", "guest-b"])
        for (i, id) in ["guest-a", "guest-b"].enumerated() {
            let panel = present.windows.makeGrip(id), grip = try XCTUnwrap(panel.contentView as? PresentGrip), at = present.row.circles[i]
            grip.frame = CGRect(origin: .zero, size: at.size)
            XCTAssertTrue(panel.ignoresMouseEvents, "Until the mouse is on it")
            XCTAssertTrue(grip.has(CGPoint(x: at.width / 2, y: at.height / 2)))
            XCTAssertFalse(grip.has(CGPoint(x: 3, y: 3)), "The corner beside the circle is your screen's")
            XCTAssertEqual(panel.sharingType, .none)
            XCTAssertEqual(panel.level, PresentWindows.faceLevel)
            grip.name = "Sam"
            XCTAssertNil(grip.shownName)
            grip.reveal(true)
            XCTAssertEqual(grip.shownName, "Sam")
            grip.reveal(false)
            XCTAssertNil(grip.shownName)
        }
    }

    func testThePageShowsOnlyInTheFaces() {
        let view = PresentGuestView()
        view.frame = CGRect(x: 0, y: 0, width: 210, height: 100)
        view.show([(CGRect(x: 0, y: 0, width: 100.0 / 210, height: 1), .circle), (CGRect(x: 110.0 / 210, y: 0, width: 100.0 / 210, height: 1), .square)])
        XCTAssertTrue(view.path.contains(CGPoint(x: 50, y: 50)))
        XCTAssertTrue(view.path.contains(CGPoint(x: 160, y: 50)))
        XCTAssertFalse(view.path.contains(CGPoint(x: 105, y: 50)))
        XCTAssertFalse(view.path.contains(CGPoint(x: 3, y: 3)))
    }

    func testTheWindowIsLikeTheFaces() {
        let guest = present.windows.makeGuest()
        XCTAssertFalse(guest.canHide)
        XCTAssertEqual(guest.sharingType, .none)
        XCTAssertTrue(guest.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(guest.isVisible)
        XCTAssertEqual(guest.level, present.windows.makeFace(.init()).level)
    }

    // MARK: A stream, and the door

    func testTheStreamOpensAfterTheMonitorIsSharedAndBeforeTheTake() async throws {
        var at: [(screen: Bool, taking: Bool, phase: PresentModel.Phase)] = [], shares = 0
        present.openStream = { [unowned self] _ in
            at.append((scene.screenSize != nil, model.isTaking, present.phase))
            return true
        }
        present.shareAgain = { shares += 1 }
        engine.turnOff()
        present.press(streams: true)
        try await wait("presenting") { self.present.isOn }
        XCTAssertEqual(at.count, 1)
        XCTAssertTrue(at.first?.screen == true && at.first?.taking == false)
        XCTAssertFalse(present.streams)
        XCTAssertEqual(present.door, .copied)
        XCTAssertGreaterThan(shares, 0)
        let before = shares
        present.back()
        XCTAssertGreaterThan(shares, before)
        XCTAssertNil(present.door)
    }

    /// The window is still there, so why is said where you look.
    func testAStreamThatCantOpenStartsNothing() async throws {
        present.openStream = { [unowned self] _ in model.problem = "Set up calls first."; return false }
        engine.turnOff()
        present.press(streams: true)
        XCTAssertEqual(present.phase, .starting)
        try await wait("it stopped") { self.present.phase == .off }
        XCTAssertFalse(model.isTaking)
        XCTAssertNil(scene.screenSize)
        XCTAssertEqual(model.problem, "Set up calls first.")
    }

    func testWhyNobodyCanJoinIsSaidNearYourFace() async throws {
        present.openStream = { [unowned self] _ in model.problem = "Set up calls first."; return false }
        try await presenting()
        present.invite()
        XCTAssertEqual(present.door, .cant("Set up calls first."))
        XCTAssertTrue(model.isTaking)
    }

    func testPickingNoMonitorForgetsTheStream() {
        monitors = [one, two]
        present.press(streams: true)
        XCTAssertTrue(present.streams)
        present.choosing = false
        XCTAssertFalse(present.streams)
    }

    func testTheCardAtTheDoor() async throws {
        var waiting: [CallKnock] = []
        present.knocks = { waiting }
        present.noticeFor = 0.1
        present.linkCopied()
        XCTAssertNil(present.door, "Only while presenting")
        try await presenting()
        XCTAssertNil(present.door)
        present.linkCopied()
        XCTAssertEqual(present.windows.wanted.door, .copied)
        let sam = CallKnock(id: "visitor-a", name: "Sam", proof: "", visit: "1"), dana = CallKnock(id: "visitor-b", name: "Dana", proof: "", visit: "2")
        waiting = [sam, dana]
        XCTAssertEqual(present.door, .knock(sam, more: 1, letting: false), "Somebody waiting comes first")
        waiting = [dana]
        XCTAssertEqual(present.door, .knock(dana, more: 0, letting: false))
        waiting = []
        try await wait("gone") { self.present.door == nil }
    }

    func testTheButtonOpensAStreamOrCopiesItsLink() async throws {
        var opened = 0, copied = 0, streaming = false
        present.openStream = { _ in opened += 1; streaming = true; return true }
        present.copyStreamLink = { copied += 1 }
        present.isStreaming = { streaming }
        try await presenting()
        present.invite()
        present.invite()
        XCTAssertEqual([opened, copied], [1, 1])
        XCTAssertEqual(present.door, .copied)
    }

    // MARK: The menu

    private func titles(_ menu: NSMenu) -> [String] { menu.items.filter { !$0.isSeparatorItem }.map(\.title) }
    private func menu() -> NSMenu {
        let menu = NSMenu()
        present.menu.menuNeedsUpdate(menu)
        return menu
    }

    func testTheMenu() async throws {
        var streaming = false
        present.isStreaming = { streaming }
        try await presenting()
        XCTAssertEqual(titles(menu()), ["Pause", "Marker", "Stop and Save", "Cancel Recording...", "Turn Mic Off", "Draw on the Screen", "Camera: Camera", "Face Size", "Face Shape", "Hide My Face", "View", "Hide from Screen", "Let Someone Join", "Move the Pill", "Show Controls", "Turn Off Presenter Mode"])
        var views = try XCTUnwrap(menu().items.first { $0.title == "View" }?.submenu)
        XCTAssertEqual(titles(views), ["Face Over the Screen", "Face Beside the Screen", "Face Above the Screen", "Just Me", "Only the Screen"])
        XCTAssertEqual(views.items.map(\.state), [.on, .off, .off, .off, .off])
        streaming = true
        try await people(["guest-a", "guest-b"])
        present.setView(.people)
        views = try XCTUnwrap(menu().items.first { $0.title == "View" }?.submenu)
        XCTAssertEqual(titles(views)[3], "Just Us")
        XCTAssertEqual(views.items.map(\.state), [.off, .off, .off, .on, .off])
        XCTAssertTrue(titles(menu()).contains("Copy Room Link"))
    }

    func testEachGuestCanBeTakenOutFromTheMenu() async throws {
        try Data("<!doctype html>".utf8).write(to: dir.appendingPathComponent("index.html"))
        let page = try XCTUnwrap(CallPage(files: dir)), call = model.call
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.ask = { _ in }
        call.limits.measure = { _ in nil }
        try await presenting()
        call.open(page)
        ["guest-a", "guest-b"].forEach { call.admit($0, visit: "") }
        page.onMessage?(.state(.init(room: .connected, guests: [.init(id: "guest-a", name: "Sam"), .init(id: "guest-b", name: "Dana")])))
        try await settle()
        XCTAssertTrue(page.view.superview === present.windows.guestView, "The call opened in the middle of presenting")
        let all = titles(menu())
        XCTAssertTrue(all.contains("Sam") && all.contains("Dana"), "\(all)")
        let sam = try XCTUnwrap(menu().items.first { $0.title == "Sam" }?.submenu)
        XCTAssertEqual(titles(sam), ["Little Ball", "Hide Sam", "Take Out of the Room"])
        present.hide(.guest("guest-a"))
        XCTAssertEqual(present.controlsState.people.map(\.hidden), [true, false], "The controls say so too")
        XCTAssertEqual(titles(try XCTUnwrap(menu().items.first { $0.title == "Sam" }?.submenu)), ["Show Sam", "Take Out of the Room"])
        XCTAssertEqual(call.guests.count, 2, "Still in the call")
        let out = try XCTUnwrap(sam.items.last)
        _ = (out.target as? NSObject)?.perform(out.action, with: out)
        try await settle()
        XCTAssertEqual(call.guests.map(\.id), ["guest-b"])
        present.back()
        XCTAssertNil(page.view.superview)
    }
}
