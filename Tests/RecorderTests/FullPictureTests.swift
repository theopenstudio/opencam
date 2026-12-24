import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render

/// The live picture filling the display. No window is shown, macOS's full screen is made up, and no camera is used.
@MainActor
final class FullPictureTests: XCTestCase {
    /// macOS's full screen, which takes a while to go in and out.
    @MainActor private final class Display {
        var full = false, toggles = 0
        func join(_ picture: FullPicture) {
            picture.isFull = { self.full }
            picture.toggle = { self.toggles += 1 }
        }
        func arrive(_ picture: FullPicture) { full = true; picture.didEnter() }
        func gone(_ picture: FullPicture) { full = false; picture.didExit() }
    }

    private func make() -> (FullPicture, Display) {
        let picture = FullPicture(), display = Display()
        display.join(picture)
        return (picture, display)
    }

    // MARK: In and out

    func testInAndOutOpensAndClosesMacOSFullScreen() {
        let (p, d) = make()
        p.enter()
        XCTAssertTrue(p.on)
        XCTAssertEqual(d.toggles, 1)
        d.arrive(p)
        XCTAssertTrue(p.on)
        p.leave()
        XCTAssertFalse(p.on)
        XCTAssertEqual(d.toggles, 2)
        p.enter()
        XCTAssertFalse(p.on, "not while macOS is still closing it")
        d.gone(p)
        p.enter()
        XCTAssertTrue(p.on)
        XCTAssertEqual(d.toggles, 3)
        p.leave()
    }

    func testLeavingHalfwayInWaitsForMacOS() {
        let (p, d) = make()
        p.enter()
        p.leave()
        XCTAssertFalse(p.on)
        XCTAssertEqual(d.toggles, 1, "macOS ignores it halfway")
        d.arrive(p)
        XCTAssertEqual(d.toggles, 2)
        d.gone(p)
        XCTAssertFalse(p.on)
    }

    func testAWindowThatWasFullStaysFull() {
        let (p, d) = make()
        d.full = true
        p.enter()
        p.leave()
        XCTAssertEqual(d.toggles, 0)
        XCTAssertTrue(d.full)
    }

    func testTheGreenButtonAndTheMenuBarLeaveIt() {
        for wasFull in [false, true] {
            let (p, d) = make()
            d.full = wasFull
            p.enter()
            if !wasFull { d.arrive(p) }
            let before = d.toggles
            p.willMove()
            d.gone(p)
            XCTAssertFalse(p.on)
            XCTAssertEqual(d.toggles, before, "it is already closed")
        }
    }

    func testMacOSFullScreenByItselfIsNotThis() {
        let (p, d) = make()
        p.willMove()
        d.arrive(p)
        XCTAssertFalse(p.on)
        XCTAssertEqual(d.toggles, 0)
    }

    // MARK: The buttons

    func testButtonsGoWhenTheMouseRestsAndComeBackWhenItMoves() {
        let (p, _) = make()
        p.enter()
        defer { p.leave() }
        let start = Date()
        p.wake(start)
        p.look(start + FullPicture.rest - 0.1)
        XCTAssertTrue(p.shown)
        p.look(start + FullPicture.rest)
        XCTAssertFalse(p.shown)
        p.moved(to: CGPoint(x: 5, y: 5))
        XCTAssertTrue(p.shown)
        p.look(Date() + 10)
        XCTAssertFalse(p.shown)
        p.moved(to: CGPoint(x: 5, y: 5))
        XCTAssertFalse(p.shown, "the mouse is where it was")
        p.moved(to: CGPoint(x: 6, y: 5))
        XCTAssertTrue(p.shown)
    }

    func testButtonsStayUnderTheMouseAndWithAPanelOrMenuOpen() {
        let (p, _) = make()
        p.enter()
        defer { p.leave() }
        let later = Date() + 60
        p.pointer("buttons", over: true)
        p.look(later)
        XCTAssertTrue(p.shown)
        p.look(later + 60)
        XCTAssertTrue(p.shown)
        p.pointer("buttons", over: false)
        p.look(later + 60 + FullPicture.rest - 0.1)
        XCTAssertTrue(p.shown, "it counts from when the mouse left")
        p.look(later + 60 + FullPicture.rest)
        XCTAssertFalse(p.shown)

        var open = true
        p.holds = { open }
        p.look(later + 100)
        XCTAssertTrue(p.shown, "a panel opened from the keyboard brings them back")
        open = false
        p.look(later + 200)
        XCTAssertFalse(p.shown)

        p.use(NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: [.titled], backing: .buffered, defer: true))
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: nil)
        p.look(later + 300)
        XCTAssertTrue(p.shown)
        p.look(later + 400)
        XCTAssertTrue(p.shown)
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: nil)
        p.look(later + 500)
        XCTAssertFalse(p.shown)
        p.use(nil)
    }

    func testButtonsShowAgainAfterLeaving() {
        let (p, _) = make()
        p.enter()
        p.look(Date() + 60)
        XCTAssertFalse(p.shown)
        p.leave()
        XCTAssertTrue(p.shown)
    }

    // MARK: Where things go

    private final class Places { var at: [String: CGRect] = [:] }

    private func places(_ size: CGSize, script: Bool) async throws -> [String: CGRect] {
        let found = Places()
        func part(_ name: String, _ slot: StageLayout.Slot, _ height: CGFloat?) -> some View {
            Color.clear.frame(height: height).onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { found.at[name] = $0 }.stage(slot)
        }
        let view = StageLayout(kind: .full, column: 300) {
            part("name", .top, 40)
            part("picture", .picture, nil)
            if script { part("script", .side, nil) }
            part("buttons", .tools, 120)
        }.coordinateSpace(name: "stage").frame(width: size.width, height: size.height)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: view)
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        return found.at
    }

    func testPictureFillsAndButtonsLieOverIt() async throws {
        for size in [CGSize(width: 800, height: 600), CGSize(width: 1512, height: 982), CGSize(width: 2560, height: 1440)] {
            for script in [false, true] {
                let at = try await places(size, script: script), all = CGRect(origin: .zero, size: size)
                let picture = try XCTUnwrap(at["picture"]), buttons = try XCTUnwrap(at["buttons"]), name = try XCTUnwrap(at["name"])
                XCTAssertTrue(picture.contains(buttons) && picture.contains(name), "\(size)")
                XCTAssertLessThan(name.maxY, buttons.minY)
                XCTAssertEqual(buttons.midX, picture.midX, accuracy: 1)
                if script {
                    let words = try XCTUnwrap(at["script"])
                    XCTAssertFalse(words.intersects(picture), "the script never hides what is recorded")
                    XCTAssertTrue(all.contains(words))
                    XCTAssertGreaterThan(words.width, 220)
                    XCTAssertEqual(picture.height, size.height)
                } else {
                    XCTAssertEqual(picture, all)
                }
            }
        }
    }

    // MARK: In the app

    private var model: AppModel { .shared }

    private func open(_ size: CGSize) -> NSWindow {
        _ = NSApplication.shared
        let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
        return window
    }

    private func settle(_ window: NSWindow) async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func press(_ key: String, _ code: UInt16 = 0) throws {
        _ = model.act(try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                     characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)))
    }

    func testTheSamePictureFillsTheWindowAndTheTakeGoesOn() async throws {
        let size = CGSize(width: 1512, height: 982), d = Display(), had = (model.room, model.prompter.layout)
        d.join(model.full)
        model.room = .record
        model.prompter.layout = .hidden
        let window = open(size)
        defer { model.full.leave(); model.engine(didChangeState: .idle); (model.room, model.prompter.layout) = had; window.contentView = nil; window.close() }
        try await settle(window)
        let preview = model.preview, host = preview.superview, small = preview.bounds.size
        XCTAssertLessThan(small.width, size.width)
        for state in [EngineState.idle, .recording, .paused] {
            model.engine(didChangeState: state)
            let scene = model.scene.scene
            try press("f")
            XCTAssertTrue(model.full.on)
            d.arrive(model.full)
            try await settle(window)
            XCTAssertTrue(model.preview === preview && preview.superview === host, "the same view, in the same place")
            // With the buttons there, it is between the bars. Without them it fills the display, but for the strip with the time.
            let between = preview.bounds.height, bars = try XCTUnwrap(window.contentView)
            XCTAssertEqual(preview.bounds.width, size.width)
            XCTAssertLessThan(between, size.height - StageLayout.Kind.over.bar - 150)
            let at = bars.convert(preview.bounds, from: preview)
            // Lower with a warning above it.
            XCTAssertGreaterThanOrEqual(bars.isFlipped ? at.minY : size.height - at.maxY, StageLayout.Kind.over.bar - 1)
            model.full.look(Date() + 60)
            try await settle(window)
            // Paused, the tip about it goes with the buttons, and leaves its room.
            if state == .paused { XCTAssertGreaterThanOrEqual(preview.bounds.height, between) } else {
                XCTAssertEqual(preview.bounds.height, state == .idle ? size.height : between, accuracy: 0.5, "still while recording")
            }
            // All of the frame shows, in its own shape.
            let picture = try XCTUnwrap(model.scene.picture)
            XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains(picture))
            if state == .idle { XCTAssertEqual(picture.width, size.width, accuracy: 0.5) } else { XCTAssertEqual(picture.height, preview.bounds.height, accuracy: 0.5) }
            XCTAssertEqual(picture.width / picture.height, 16.0 / 9, accuracy: 0.01)
            XCTAssertEqual(model.state, state)
            XCTAssertEqual(model.scene.scene, scene)
            try press("f")
            XCTAssertFalse(model.full.on)
            d.gone(model.full)
            try await settle(window)
            XCTAssertTrue(preview.superview === host)
            XCTAssertEqual(preview.bounds.size.width, small.width, accuracy: 1)
            XCTAssertEqual(model.state, state)
        }
    }

    func testNothingLiesOverAFullPicture() {
        let bar = StageLayout.Kind.over.bar, strip = StageLayout.Kind.Clear.strip
        func clear(_ shown: Bool, _ marks: Bool, _ notices: Double, still: Bool = false) -> [Double] {
            let c = StageLayout.Kind.Clear(shown: shown, still: still, marks: marks, notices: notices, buttons: 200)
            XCTAssertEqual(c.marks, marks && !shown, "REC shows once")
            return [c.top, c.bottom]
        }
        XCTAssertEqual(clear(true, true, bar), [bar, 200])
        XCTAssertEqual(clear(true, false, bar + 50), [bar + 50, 200], "a warning is above it")
        XCTAssertEqual(clear(false, false, bar), [0, 0], "the whole display")
        XCTAssertEqual(clear(false, true, bar), [0, strip])
        XCTAssertEqual(clear(false, true, bar + 50), [bar + 50, strip])
        XCTAssertEqual(clear(false, true, bar, still: true), clear(true, true, bar, still: true), "recording: it doesn't move")
    }

    func testEscLeavesLast() throws {
        let d = Display(), had = model.room
        d.join(model.full)
        d.full = true
        model.room = .record
        defer { model.full.leave(); model.showHelp = false; model.showCamera = false; model.clock.bar.picked = nil; model.room = had }
        try press("f")
        model.showHelp = true
        model.showCamera = true
        model.clock.bar.picked = 1...2
        try press("\u{1b}", 53)
        XCTAssertFalse(model.showHelp)
        XCTAssertTrue(model.showCamera && model.full.on)
        try press("\u{1b}", 53)
        XCTAssertFalse(model.showCamera)
        XCTAssertTrue(model.clock.bar.picked != nil && model.full.on)
        try press("\u{1b}", 53)
        XCTAssertNil(model.clock.bar.picked)
        XCTAssertTrue(model.full.on)
        try press("\u{1b}", 53)
        XCTAssertFalse(model.full.on)
    }

    func testAnotherRoomLeavesIt() async throws {
        let d = Display(), had = model.room
        d.join(model.full)
        d.full = true
        defer { model.full.leave(); model.room = had }
        for other in [AppRoom.home, .cutting, .all] {
            model.room = .record
            try press("f")
            XCTAssertTrue(model.full.on)
            model.room = other
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertFalse(model.full.on, "\(other)")
            model.toggleFull()
            XCTAssertFalse(model.full.on, "only where the live picture is")
        }
    }

    // MARK: Pictures to look at

    func testFullScreenShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        func drawn(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
            let c = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            draw(c)
            return try XCTUnwrap(c.makeImage())
        }
        let cameraSize = CGSize(width: 1920, height: 1080), screenSize = CGSize(width: 1920, height: 1200)
        // A line around each, so anything cut off shows.
        let camera = try drawn(cameraSize) { c in
            DrawnTakes.face(c, cameraSize, chin: CGPoint(x: 0.5, y: 0.68), tall: 0.36)
            c.setStrokeColor(CGColor(red: 0.2, green: 0.9, blue: 0.4, alpha: 1)); c.setLineWidth(12); c.stroke(CGRect(x: 6, y: 6, width: 1908, height: 1068))
        }
        let screen = try drawn(screenSize) { c in
            c.setFillColor(CGColor(gray: 0.96, alpha: 1)); c.fill(CGRect(origin: .zero, size: screenSize))
            for i in 0..<9 { c.setFillColor(CGColor(gray: i == 0 ? 0.2 : 0.62, alpha: 1)); c.fill(CGRect(x: 120, y: 1000 - i * 100, width: [1100, 1500, 1380, 1620, 900, 1540, 1200, 1660, 700][i], height: i == 0 ? 56 : 30)) }
            c.setStrokeColor(CGColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)); c.setLineWidth(16); c.stroke(CGRect(x: 8, y: 8, width: 1904, height: 1184))
        }
        let scene = model.scene, d = Display(), had = (model.room, model.prompter.layout, scene.frame, model.cameras)
        d.join(model.full)
        d.full = true
        let words = PrompterScript(text: "The first camera I bought was the wrong one.\n\nNobody tells you the light matters more.\n\nTurn your desk to face a window, and film ten takes there.\n\nThen watch them back with the sound off.", title: "First camera", url: nil)
        defer {
            model.full.leave(); model.engine(didChangeState: .idle); model.clock.time = 0; scene.screen.onChange?(nil, nil); model.prompter.load(PrompterScript(text: "", title: "", url: nil))
            (model.room, model.prompter.layout, scene.frame, model.cameras) = had
        }
        model.room = .record
        struct Shot { var name: String, state = EngineState.idle, buttons = true, screen = false, script: PrompterLayout? = nil, frame = FrameShape.wide, panel = false, notice = false, room = AppRoom.record }
        let shots = [
            Shot(name: "1-idle"), Shot(name: "2-recording-buttons", state: .recording), Shot(name: "3-recording", state: .recording, buttons: false),
            Shot(name: "4-screen-buttons", state: .recording, screen: true), Shot(name: "5-screen", state: .recording, buttons: false, screen: true),
            Shot(name: "6-script-beside-buttons", state: .recording, script: .side), Shot(name: "7-script-beside", state: .recording, buttons: false, screen: true, script: .side),
            Shot(name: "8-script-box", state: .recording, buttons: false, script: .overlay),
            Shot(name: "9-tall-buttons", state: .recording, frame: .tall), Shot(name: "10-tall-screen", state: .recording, buttons: false, screen: true, frame: .tall),
            Shot(name: "11-paused-buttons", state: .paused), Shot(name: "12-picture-panel", panel: true),
            Shot(name: "13-notice-buttons", state: .recording, screen: true, notice: true),
            Shot(name: "14-studio", room: .podcast), Shot(name: "15-studio-recording", state: .recording, screen: true, room: .podcast),
        ]
        for size in [CGSize(width: 1512, height: 982), CGSize(width: 2560, height: 1440), Fit.smallest] {
            for shot in shots {
                scene.screen.onChange?(nil, nil)
                scene.frame = shot.frame
                if shot.screen { scene.screen.onChange?(screenSize, nil); scene.quick(shot.frame == .tall ? 2 : 4) }
                if let layout = shot.script { model.prompter.load(words); model.prompter.layout = layout } else { model.prompter.layout = .hidden }
                model.engine(didChangeState: shot.state)
                model.room = shot.room
                UserDefaults.standard.set(false, forKey: StudioPanel.hiddenKey)
                model.clock.time = shot.state == .idle ? 0 : 83
                model.showCamera = shot.panel
                model.problem = shot.notice ? "The microphone stopped. Plug it in again." : nil
                let window = open(size)
                try await settle(window)
                model.full.enter()
                if !shot.buttons { model.full.look(Date() + 60) }
                try await Task.sleep(for: .seconds(0.7))
                XCTAssertEqual(model.full.shown, shot.buttons, shot.name)
                let clips = try XCTUnwrap(model.preview.layer?.sublayers?.first?.sublayers)
                clips[0].sublayers?.first?.contents = camera
                if shot.screen { clips[1].sublayers?.first?.contents = screen }
                try await Task.sleep(for: .seconds(0.2))
                let host = try XCTUnwrap(window.contentView), rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(shot.name)-\(Int(size.width)).png"))
                XCTAssertFalse(window.isVisible)
                model.full.leave()
                model.showCamera = false
                model.problem = nil
                window.contentView = nil
                window.close()
            }
        }
    }

    // MARK: The Studio's panel beside it

    func testThePanelIsAsWideAsItWasDraggedAndLeavesHalfThePicture() {
        XCTAssertEqual(StageLayout.Kind.script(1800), 420)
        XCTAssertEqual(StageLayout.Kind.script(900), 300)
        XCTAssertEqual(StageLayout.Kind.script(1800, picked: 600), 624, "The panel and the room around it")
        XCTAssertEqual(StageLayout.Kind.script(1800, picked: 100), EditorColumns.least + 24)
        XCTAssertEqual(StageLayout.Kind.script(1000, picked: 900), 500)
    }
}
