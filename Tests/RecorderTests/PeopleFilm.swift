import AppKit
import AVFoundation
import Call
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import XCTest

/// Makes the How to film "The floating chat, and little balls", and pictures of each state when RECORDER_SHOTS names a folder. Only `scripts/film/floating-chat.sh` runs the film.
/// Drawn people stand in for the cameras. The layouts, the buttons on the picture, the chat and its grip are the app's own. No window is on the screen, and no call is made.
@MainActor
final class PeopleFilm: XCTestCase {
    private static let size = CGSize(width: 1280, height: 720), fps = 24
    private var dir: URL!, model: AppModel!, page: CallPage!, kit = PresentShots(), monitor: Monitor!
    private var demo: SceneModel?
    private var scene: SceneModel { demo ?? model.scene }
    private var chat: FloatingChat { model.floating }
    private let sam = CardSource.guest("guest-a"), dana = CardSource.guest("guest-b")
    private let keys = ["recordingsFolder", "project", "frame", "screenFill", "faceShape", FloatingChat.placesKey, FloatingChat.lastKey]

    /// The app with two made-up guests in a call.
    private func begin(_ size: CGSize = PeopleFilm.size, guests: Int = 2) throws {
        _ = NSApplication.shared
        XCTAssertTrue(SnippetWindows.isOff)
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("people-film-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: dir.appendingPathComponent("index.html"))
        let engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.turnOn()
        page = try XCTUnwrap(CallPage(files: dir))
        let call = model.call
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        (call.secret, call.ask) = ({ "hush" }, { _ in })
        call.limits.measure = { _ in nil }
        monitor = Monitor(id: 91, name: "Desk", frame: CGRect(origin: .zero, size: size), room: CGRect(origin: .zero, size: size))
        chat.there = { [monitor] in [monitor!] }
        scene.podcast = true
        model.engine(didUpdateVideoStats: 30, dropped: 0, width: 1920, height: 1080)
        call.open(page)
        let all = Array([CallGuest(id: "guest-a", name: "Sam"), CallGuest(id: "guest-b", name: "Dana"),
                         CallGuest(id: "guest-c", name: "Pat"), CallGuest(id: "guest-d", name: "Lee"),
                         CallGuest(id: "guest-e", name: "Max")].prefix(guests))
        for n in 1...guests {
            call.admit(all[n - 1].id, visit: "")
            page.onMessage?(.state(.init(room: .connected, guests: Array(all.prefix(n)))))
            scene.linkedChanged(all.prefix(n).map(\.id))
        }
        chat.sync()
        XCTAssertNotNil(chat.rect)
    }

    private func end() {
        model.call.leave()
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, page) = (nil, nil)
    }

    private func say(_ text: String, _ who: Int = 0) {
        if who < 0 { _ = model.call.chat.say(text, as: "You") } else { model.call.chat.got(text, from: ["guest-a", "guest-b"][who], name: ["Sam", "Dana"][who], only: false) }
    }

    /// Where everybody is in `stage`, by the app's own layout, back to front. Fills in what the mouse can be on, as the live picture does.
    private func places(_ stage: CGRect) -> [PeopleSpots.Spot] {
        let all = scene.scene.places(in: stage.size, mirrored: [.me, .camera2]) { [scene] in !scene.sources.contains($0) ? nil : $0.isScreen ? CGSize(width: 1920, height: 1080) : CGSize(width: 1280, height: 720) }
        let spots = all.map { PeopleSpots.Spot(source: $0.source, box: $0.box.offsetBy(dx: stage.minX, dy: stage.minY), radius: $0.radius, ball: scene.isBall($0.source)) }
        scene.picture = stage
        scene.spots = spots.filter { !$0.source.isScreen }
        return spots
    }

    /// The picture with everybody in it. `t` makes them move a little.
    private func people(_ c: CGContext, _ stage: CGRect, _ height: CGFloat, _ t: Double) {
        flat(c, height) { KeysFilm.fill(c, stage, 0x000000) }
        for s in places(stage) {
            let r = CGRect(x: s.box.minX, y: height - s.box.maxY, width: s.box.width, height: s.box.height)
            c.saveGState()
            c.addPath(CGPath(roundedRect: r, cornerWidth: min(s.radius, r.width / 2), cornerHeight: min(s.radius, r.height / 2), transform: nil))
            c.clip()
            if s.source.isScreen {
                c.setFillColor(.white)
                c.fill(r)
                for i in 0..<14 { c.setFillColor(NSColor(white: i % 5 == 0 ? 0.35 : 0.75, alpha: 1).cgColor); c.fill(CGRect(x: r.minX + 40, y: r.maxY - 60 - Double(i) * r.height / 16, width: r.width * [0.5, 0.7, 0.6, 0.4][i % 4], height: r.height / 40)) }
            } else {
                // Filled as the app fills it: the middle of a wide picture.
                let k = max(r.width / 1280, r.height / 720), hue = s.source == .me ? 0.58 : s.source == sam ? 0.08 : 0.86
                c.translateBy(x: r.midX - 640 * k, y: r.midY - 360 * k)
                c.scaleBy(x: k, y: k)
                DrawnTakes.person(c, CGSize(width: 1280, height: 720), hue: hue, sway: sin(t * 1.7 + hue * 9) * 5)
            }
            c.restoreGState()
        }
    }

    /// One picture of it all: what is behind, the app's buttons on the picture, the chat where its model has it, and a mouse pointer.
    private func shot(_ size: CGSize, back: CGImage, mouse: CGPoint?, extra: AnyView = AnyView(EmptyView())) async throws -> CGImage {
        let full = FullPicture(), height = size.height
        let whole = ZStack(alignment: .topLeading) {
            Image(decorative: back, scale: 2)
            PeopleOnPicture(scene: scene, call: model.call, full: full)
            extra
            if let r = chat.rect {
                FloatingChatView(chat: chat, lines: chat.chat, call: model.call).frame(width: r.width + Icy.shadow * 2, height: r.height + Icy.shadow * 2)
                    .offset(x: r.minX - Icy.shadow, y: height - r.maxY - Icy.shadow)
            }
            if let mouse {
                Image(nsImage: NSCursor.arrow.image).scaleEffect(1.5, anchor: .topLeading).offset(x: mouse.x - NSCursor.arrow.hotSpot.x * 1.5, y: mouse.y - NSCursor.arrow.hotSpot.y * 1.5)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(name: Icy.desk)
        .environment(\.icyStandIn, try kit.behind(back))
        return try await kit.screen(whole, size, wait: 0.03)
    }

    private func back(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> CGImage {
        try kit.canvas(CGSize(width: size.width * 2, height: size.height * 2)) { c in c.scaleBy(x: 2, y: 2); draw(c) }
    }

    /// `KeysFilm` counts from the top of a picture that isn't drawn at twice its size.
    private func flat(_ c: CGContext, _ height: CGFloat, _ draw: () -> Void) {
        c.saveGState()
        c.translateBy(x: 0, y: height - CGFloat(c.height))
        draw()
        c.restoreGState()
    }

    // MARK: Pictures

    /// The Studio's picture at full, half and a small width, with its buttons, balls, who is hidden and the chat in each form.
    func testStudio() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let folder = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, size) in [("full", CGSize(width: 1280, height: 720)), ("half", CGSize(width: 720, height: 420)), ("small", CGSize(width: 420, height: 300))] {
            try begin(size)
            let stage = CGRect(origin: .zero, size: size).insetBy(dx: 10, dy: 10)
            func save(_ what: String, _ hover: CardSource? = nil) async throws {
                let back = try back(size) { c in flat(c, size.height) { KeysFilm.fill(c, CGRect(origin: .zero, size: size), 0x1c2733) }; people(c, stage, size.height, 0) }
                scene.hovered = hover
                try kit.save(try await shot(size, back: back, mouse: nil), "studio-\(name)-\(what)", folder)
            }
            say("Can you see my slides?"); say("Yes, all of it", -1); say("Great. Page 4 is the one: https://example.com/deck", 1)
            try await save("open", sam)
            chat.minimize()
            say("Two minutes left")
            try await save("small", .me)
            chat.hover(true)
            try await save("peek")
            chat.hide()
            scene.ball(sam, true)
            try await save("ball", sam)
            scene.hide(dana)
            try await save("hidden")
            scene.hide(.me)
            try await save("two-hidden", sam)
            scene.bringBack(.me); scene.bringBack(dana)
            chat.open()
            scene.screen.onChange?(CGSize(width: 1920, height: 1080), nil)
            try await save("screen", sam)
            scene.screen.onChange?(nil, nil)
            end()
        }
    }

    /// Presenter mode's desktop, light, dark and busy: each face by itself, one a ball, one hidden, and the chat in each form.
    func testPresenting() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let folder = URL(fileURLWithPath: out), size = CGSize(width: 1280, height: 800)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for kind in PresentShots.Desk.allCases {
            try begin(size)
            say("Can you see my slides?"); say("Yes, all of it", -1); say("Great. Page 4 is the one: https://example.com/deck", 1)
            let faces = [(CGRect(x: 1010, y: 70, width: 210, height: 210), 0.58), (CGRect(x: 780, y: 70, width: 210, height: 210), 0.08), (CGRect(x: 1150, y: 660, width: 88, height: 88), 0.86)]
            let desk = try kit.desk(kind, size)
            let back = try back(size) { c in
                c.draw(desk, in: CGRect(origin: .zero, size: size))
                for (r, hue) in faces {
                    c.saveGState(); c.addEllipse(in: r); c.clip()
                    let k = r.height / 720
                    c.translateBy(x: r.midX - 640 * k, y: r.minY); c.scaleBy(x: k, y: k)
                    DrawnTakes.person(c, CGSize(width: 1280, height: 720), hue: hue, sway: 0)
                    c.restoreGState()
                }
            }
            for hidden in [false, true] {
                let clock = ClockModel(), pill = CGSize(width: PillPlaces.size(chat: true, hidden: hidden).width, height: PillPlaces.height)
                clock.time = 134
                let view = PresentPill(still: try kit.person(hue: 0.58), chat: true, new: hidden ? 2 : 0, chatUp: !hidden, hidden: hidden ? [dana] : [], clock: clock)
                    .frame(width: pill.width, height: pill.height).offset(x: size.width - pill.width - 24, y: size.height - 62)
                try kit.save(try await shot(size, back: back, mouse: nil, extra: AnyView(view)), "present-\(kind.rawValue)-\(hidden ? "chat-away" : "open")", folder)
                if hidden { break }
                chat.minimize(); say("Two minutes left")
                try kit.save(try await shot(size, back: back, mouse: nil, extra: AnyView(view)), "present-\(kind.rawValue)-small", folder)
                chat.hover(true)
                try kit.save(try await shot(size, back: back, mouse: nil, extra: AnyView(view)), "present-\(kind.rawValue)-peek", folder)
                chat.hide()
            }
            end()
        }
    }

    // MARK: The film

    func testFilm() async throws {
        let stack = ProcessInfo.processInfo.environment["STACK_FILM"] == "1"
        guard stack || ProcessInfo.processInfo.environment["CHAT_FILM"] == "1" else { throw XCTSkip("no CHAT_FILM") }
        let look = ProcessInfo.processInfo.environment["FILM_LOOK"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        try begin(guests: stack ? 5 : 2)
        defer { end() }
        let size = Self.size, stage = CGRect(x: 28, y: 150, width: 960, height: 540)
        say("Can you see my slides?"); say("Yes, all of it", -1); say("Great. Page 4 is the one", 1)
        chat.resize(try XCTUnwrap(chat.rect), 1, 1, by: CGSize(width: -30, height: -90)); chat.dropped()
        chat.move(to: CGRect(x: 80, y: 190, width: 290, height: 290)); chat.dropped()

        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(stack ? "Resources/HowTo/Films/room-faces.mp4" : "Resources/HowTo/Films/floating-chat.mp4")
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_800_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        var at = 0, mouse = CGPoint(x: 700, y: 640), parts = 0
        /// `step` gets how far along it is, 0 to 1, before each picture.
        func film(_ title: String, _ words: String, _ seconds: Double, _ step: (Double) -> Void = { _ in }) async throws {
            let count = Int(seconds * Double(Self.fps))
            parts += 1
            for i in 0..<count {
                step(Double(i) / Double(max(count - 1, 1)))
                if stack {
                    let expected = parts == 3 ? 1 : 6
                    XCTAssertEqual(places(stage).filter { !$0.source.isScreen }.count, expected)
                }
                let back = try back(size) { c in
                    flat(c, size.height) {
                        KeysFilm.fill(c, CGRect(origin: .zero, size: size), 0x14161b)
                        KeysFilm.say(c, title, 28, 54, 46, 0xffffff, bold: true)
                        KeysFilm.say(c, words, 28, 108, 30, 0xffd166)
                        KeysFilm.say(c, "Made with", 1010, 640, 20, 0x8b93a3)
                        KeysFilm.say(c, "drawn people", 1010, 666, 20, 0x8b93a3)
                    }
                    people(c, stage, size.height, Double(at) / Double(Self.fps))
                }
                let controls = stack ? AnyView(RoomPictures(call: model.call, scene: scene).foregroundStyle(.white).offset(x: 1010, y: 160)) : AnyView(EmptyView())
                let image = try await shot(size, back: back, mouse: mouse, extra: controls)
                let buffer = KeysFilm.buffer(size) { c in c.interpolationQuality = .high; c.draw(image, in: CGRect(origin: .zero, size: size)) }
                while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
                XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(at), timescale: CMTimeScale(Self.fps))))
                at += 1
                if let look, i == count - 1 {
                    try FileManager.default.createDirectory(at: look, withIntermediateDirectories: true)
                    try kit.save(image, String(format: "film-%02d", parts), look)
                }
            }
        }
        func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        /// The pointer goes there.
        func go(_ to: CGPoint) -> (Double) -> Void { let from = mouse; return { t in mouse = CGPoint(x: from.x + (to.x - from.x) * ease(t), y: from.y + (to.y - from.y) * ease(t)) } }
        func top(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX - 30, y: size.height - r.maxY + 20) }

        if stack {
            chat.hide()
            // Keep the synthetic room independent of any app navigation during a frame.
            demo = SceneModel()
            defer { demo = nil }
            scene.makesKeys = false
            scene.podcast = true
            scene.linkedChanged(["guest-a", "guest-b", "guest-c", "guest-d", "guest-e"])
            scene.screen.onChange?(CGSize(width: 1920, height: 1080), nil)
            scene.step(scene.scene.arranged(.round, has: scene.sources, .wide))
            scene.stackFaces()
            XCTAssertEqual(scene.roomFaces.count, 6)
            let other = try XCTUnwrap(scene.scene.card(dana)?.box)
            let box = try XCTUnwrap(scene.scene.card(sam)?.box)
            mouse = CGPoint(x: stage.minX + stage.width * box.x, y: stage.minY + stage.height * box.y)
            try await film("Six faces in a room", "In People, choose Faces and Stack vertically.", 2)
            try await film("Move one face", "Drag it away from the others.", 2) { t in
                let x = box.x - ease(t) * 0.65
                mouse.x = stage.minX + stage.width * x
                scene.place(sam, at: .init(x: x, y: box.y, width: box.width), front: true)
            }
            XCTAssertEqual(scene.scene.card(dana)?.box, other)
            scene.showFaces(only: sam)
            try await film("Show one person", "In Faces, choose Only Sam.", 2)
            scene.showFaces(only: nil)
            try await film("Bring everyone back", "Choose Show all. Each face has its own place.", 2.5)
            XCTAssertEqual(scene.scene.card(dana)?.box, other)
        } else {
        // The chat, by its own grip.
        let grip = ChatGrip()
        grip.chat = chat
        let float = "The chat floats over everything"
        try await film(float, "Drag it anywhere.", 0.8, go(top(try XCTUnwrap(chat.rect))))
        let from = mouse, to = CGPoint(x: 1095, y: 190), start = try XCTUnwrap(chat.rect)
        grip.press(CGPoint(x: from.x, y: size.height - from.y))
        let move = go(to)
        try await film(float, "Drag it anywhere.", 1.3) { t in move(t); grip.drag(CGPoint(x: mouse.x, y: size.height - mouse.y)) }
        grip.release()
        let moved = try XCTUnwrap(chat.rect)
        XCTAssertGreaterThan(moved.minX, start.minX + 500, "It went along")
        try await film(float, "Click the minus. New messages are counted.", 0.7, go(CGPoint(x: moved.maxX - 20, y: size.height - moved.maxY + 24)))
        chat.minimize()
        say("Two minutes left")
        XCTAssertEqual(chat.new, 1)
        let ball = try XCTUnwrap(chat.rect)
        try await film(float, "Click the minus. New messages are counted.", 1.1, go(CGPoint(x: ball.midX - 90, y: size.height - ball.midY + 60)))
        try await film(float, "Rest the mouse on it to peek.", 0.4, go(CGPoint(x: ball.midX, y: size.height - ball.midY)))
        chat.hover(true)
        XCTAssertTrue(chat.peeking)
        try await film(float, "Rest the mouse on it to peek.", 1.6)

        // People, by the app's own buttons' places.
        let balls = "Anybody can be a little ball"
        _ = places(stage)
        let spot = try XCTUnwrap(scene.spots.first { $0.source == sam }), bar = PeopleSpots.bar(for: spot, in: stage)
        chat.minimize()
        try await film(balls, "Rest the mouse on them, and click the ball.", 0.9) { [g = go(CGPoint(x: bar.minX + 17, y: bar.midY))] t in
            g(t)
            scene.hovered = PeopleSpots.hovered(mouse, scene.spots, now: scene.hovered, in: stage)
        }
        XCTAssertEqual(scene.hovered, sam)
        try await film(balls, "Rest the mouse on them, and click the ball.", 0.4)
        scene.ball(sam, true)
        scene.hovered = nil
        _ = places(stage)
        let little = try XCTUnwrap(scene.spots.first { $0.source == sam })
        XCTAssertTrue(little.ball)
        try await film(balls, "Drag it anywhere, also while you record.", 0.6, go(CGPoint(x: little.box.midX, y: little.box.midY)))
        let box = try XCTUnwrap(scene.scene.card(sam)?.box), pull = go(CGPoint(x: stage.minX + 100, y: stage.maxY - 90)), was = mouse
        try await film(balls, "Drag it anywhere, also while you record.", 1.2) { t in
            pull(t)
            scene.place(sam, at: .init(x: box.x + (mouse.x - was.x) / stage.width, y: box.y + (mouse.y - was.y) / stage.height, width: box.width), front: true)
        }
        XCTAssertLessThan(try XCTUnwrap(scene.scene.card(sam)?.box).x, 0.2)
        let hide = "Or hide them"
        _ = places(stage)
        let other = try XCTUnwrap(scene.spots.first { $0.source == dana }), eye = PeopleSpots.bar(for: other, in: stage)
        try await film(hide, "You still hear them, and they are still recorded.", 0.8) { [g = go(CGPoint(x: eye.maxX - 17, y: eye.midY))] t in
            g(t)
            scene.hovered = PeopleSpots.hovered(mouse, scene.spots, now: scene.hovered, in: stage)
        }
        scene.hide(dana)
        XCTAssertEqual(scene.hiddenPeople, [dana])
        try await film(hide, "You still hear them, and they are still recorded.", 1.2)
        try await film(hide, "One click brings them back.", 0.8, go(CGPoint(x: stage.minX + 135, y: stage.minY + 26)))
        scene.bringBack(dana)
        XCTAssertTrue(scene.hiddenPeople.isEmpty)
        try await film(hide, "One click brings them back.", 1.2)

        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        print("film: \(out.path), \(Double(at) / Double(Self.fps)) s")
    }
}
