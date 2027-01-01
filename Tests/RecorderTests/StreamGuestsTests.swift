import AVFoundation
import AppKit
import XCTest
@testable import Call
@testable import Document
@testable import Render
@testable import Recorder

/// Several people in a stream: who has a card, what the page is told, the layout of the take and the finished picture.
/// Nothing goes to the network, and the call page is a few lines that hand back what it is told.
@MainActor
final class StreamGuestsTests: XCTestCase {
    private var dir: URL!
    private var heard: [[String: Any]] = []

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("guests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        heard = []
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: dir) }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<500 where !until() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    /// A page that sends back every message as a line of its log.
    private func echo() throws -> CallPage {
        let folder = dir.appendingPathComponent("page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("""
        <!doctype html><script>
        const say = (text) => window.webkit.messageHandlers.opencam.postMessage({ type: 'log', message: text });
        window.opencam = { now: () => Date.now(), receive(m) { if (m.type === 'places') say(JSON.stringify(m)) } };
        setInterval(() => say('loaded'), 50);
        </script>
        """.utf8).write(to: folder.appendingPathComponent("index.html"))
        return try XCTUnwrap(CallPage(files: folder))
    }

    /// Keeps what the page says it was told, and passes the rest on.
    private func listen(_ page: CallPage) async throws {
        var loaded = false
        let on = page.onMessage
        page.onMessage = { [weak self] message in
            guard case let .log(text) = message else { on?(message); return }
            if text == "loaded" { loaded = true } else if let one = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] { self?.heard.append(one) }
        }
        try await wait("the page") { loaded }
    }

    private func guest(_ n: Int) -> CallGuest { CallGuest(id: "guest-\(n)", name: "Guest \(n)") }
    private func here(_ page: CallPage, _ numbers: [Int]) { page.onMessage?(.state(.init(room: .connected, guests: numbers.map(guest)))) }

    private func madeUpCall(_ page: CallPage) -> CallModel {
        let call = CallModel()
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.ask = { _ in }
        call.limits.measure = { _ in nil }
        call.open(page)
        for n in 1...5 { call.admit("guest-\(n)") }
        return call
    }

    func testSeparateScreenIsEditableAndSilent() throws {
        let movie = dir.appendingPathComponent("REC_1.mov"), id = Guest.screenPrefix + "a"
        var t = Timeline(marks: [], splits: [], removed: [])
        let shot = Timeline.Picture(file: "share.mov", offset: -2, length: 3, start: 2, end: 5)
        t.addLinkGuest(id, name: "A’s screen", in: movie.lastPathComponent, [shot], layouts: SceneFile(), has: [.me])
        XCTAssertTrue(try XCTUnwrap(t.guest(id)).voices.isEmpty)
        XCTAssertTrue(t.cards(for: movie).contains(.guest(id)))
        XCTAssertNil(t.scenes)
        let scene = SceneLayout().showing(.guest(id), has: t.cards(for: movie), .wide)
        let moved = scene.with(.guest(id)) { $0.box = .init(x: 0.4, y: 0.3, width: 0.3) }
        XCTAssertEqual(moved.card(.guest(id))?.box?.x, 0.4)
        XCTAssertEqual(moved.card(.me), scene.card(.me))
    }

    func testNewShareLeadsUntilPinnedAndDepartureReleasesIt() async throws {
        let page = try echo(), call = madeUpCall(page)
        defer { call.leave() }
        here(page, [1, 2])
        let data = try XCTUnwrap(NSImage(systemSymbolName: "display", accessibilityDescription: nil)?.tiffRepresentation)
        func picture(_ id: String, _ bytes: Data) { page.onMessage?(.screenPreview(guest: id, picture: bytes)) }
        picture("guest-1", data)
        picture("guest-2", data)
        picture("guest-1", data)
        XCTAssertEqual(call.focusedScreen, "guest-2")
        call.focusScreen("guest-1")
        picture("guest-2", Data())
        picture("guest-2", data)
        XCTAssertEqual(call.focusedScreen, "guest-1")
        call.hideGuestScreen("guest-1")
        XCTAssertEqual(call.focusedScreen, "guest-2")
        XCTAssertNotNil(call.screenPreviews["guest-1"])
        call.focusScreen("guest-1")
        here(page, [2])
        picture("guest-1", data)
        XCTAssertEqual(call.focusedScreen, "guest-2")
        XCTAssertNil(call.screenPreviews["guest-1"])
    }

    func testPlacesGoByWhoCameFirst() async throws {
        let page = try echo(), call = madeUpCall(page)
        var told: [[String]] = []
        call.onCards = { told.append($0) }
        here(page, [2])
        here(page, [2, 1])
        XCTAssertEqual(call.cards, ["guest-2", "guest-1"])
        XCTAssertEqual(call.shown, "guest-2")
        XCTAssertNotNil(call.size(of: "guest-1"))
        var notices: [String] = []
        call.onShow = { notices.append($0) }
        // No empty tile while someone is away. Rejoining restores arrival order.
        here(page, [1])
        XCTAssertEqual(call.cards, ["guest-1"])
        XCTAssertEqual(notices, ["Guest 2 left"])
        here(page, [1, 2])
        XCTAssertEqual(told, [["guest-2"], ["guest-2", "guest-1"], ["guest-1"], ["guest-2", "guest-1"]])
        // Five guests and the host fit. No seventh person is admitted.
        here(page, [2, 1, 3, 4, 5])
        XCTAssertEqual(call.cards, ["guest-2", "guest-1", "guest-3", "guest-4", "guest-5"])
        XCTAssertEqual(call.guests.count, 5)
        XCTAssertNotNil(call.size(of: "guest-5"))
        XCTAssertFalse(call.hasSeat(for: "guest-6"))
        // Only connected guests appear.
        here(page, [2, 3, 4, 5])
        XCTAssertEqual(call.cards, ["guest-2", "guest-3", "guest-4", "guest-5"])
        here(page, [2, 1, 3, 4, 5])
        XCTAssertEqual(call.cards, ["guest-2", "guest-1", "guest-3", "guest-4", "guest-5"])
        call.remove("guest-2")
        XCTAssertEqual(call.cards, ["guest-1", "guest-3", "guest-4", "guest-5"])
        XCTAssertEqual(call.shown, "guest-1")
        call.leave()
        XCTAssertEqual(call.cards, [])
        XCTAssertEqual(told.last, [])
        await call.settled()
    }

    func testThePageIsToldWhereToDrawThemAlsoAfterItLoadsAgain() async throws {
        let page = try echo(), call = madeUpCall(page)
        try await listen(page)
        let places = ["guest-1": CGRect(x: 0, y: 0, width: 0.5, height: 1), "guest-2": CGRect(x: 0.5, y: 0.25, width: 0.5, height: 0.5)]
        call.place(places, round: true)
        call.place(places, round: true)
        try await wait("told") { self.heard.count == 1 }
        XCTAssertEqual(heard[0]["round"] as? Bool, true)
        let two = try XCTUnwrap((heard[0]["places"] as? [String: [String: Double]])?["guest-2"])
        XCTAssertEqual(two, ["x": 0.5, "y": 0.25, "width": 0.5, "height": 0.5])
        page.onMessage?(.ready(version: ToApp.version))
        try await wait("told again") { self.heard.count == 2 }
        XCTAssertEqual((heard[1]["places"] as? [String: Any])?.count, 2)
        call.place([:])
        try await wait("in a grid") { self.heard.count == 3 }
        XCTAssertTrue(heard[2]["places"] is NSNull)
        XCTAssertEqual(heard[2]["round"] as? Bool, false)
        call.leave()
        await call.settled()
    }

    /// The model with a call, in a room of the Studio.
    private func studio(_ page: CallPage, seconds: Double) async throws -> (AppModel, PretendEngine) {
        let engine = PretendEngine(), model = AppModel(engine: engine)
        model.library.use(dir.appendingPathComponent("library"))
        engine.movies = [try await DrawnTakes.make(dir.appendingPathComponent("library"), 1, title: "x", wide: true, seconds: seconds)]
        engine.turnOn()
        let call = model.call
        call.isAdded = { true }
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        call.secret = { "hush" }
        call.hasSecret = { true }
        call.ask = { _ in }
        call.limits.measure = { _ in nil }
        call.makePage = { _ in page }
        model.rooms.read = { _ in nil }
        model.rooms.copyText = { _ in }
        model.go(.podcast)
        model.enterRoom(try model.rooms.create("Show"))
        for n in 1...3 { call.admit("guest-\(n)") }
        return (model, engine)
    }

    private func close(_ model: AppModel) async {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.rooms.leave()
        model.rooms.watch(false)
        model.call.leave()
        await model.call.settled()
        model.putBack()
        model.closeEditor()
    }

    func testAGuestWhoComesInTheMiddleOfATakeHasACardInItFromThen() async throws {
        let page = try echo()
        let (model, engine) = try await studio(page, seconds: 3)
        let was = model.scene.frame
        defer { model.scene.frame = was }
        model.scene.frame = .wide
        here(page, [1])
        XCTAssertEqual(model.scene.linked, ["guest-1"])
        model.record()
        let files = try XCTUnwrap(engine.currentFiles)
        engine.currentTime = 60
        here(page, [1, 2])
        XCTAssertEqual(model.scene.linked, ["guest-1", "guest-2"])
        XCTAssertEqual(Set(model.scene.scene.shownCards), [.me, .guest("guest-1"), .guest("guest-2")])
        // What you picked stays: the one who left keeps their card, and nothing is laid out again when they are back.
        model.scene.use(model.scene.scene.hiding(.guest("guest-1"), has: model.scene.sources, .wide))
        here(page, [2])
        here(page, [1, 2])
        XCTAssertFalse(model.scene.scene.shows(.guest("guest-1")))
        XCTAssertTrue(model.scene.scene.shows(.guest("guest-2")))
        engine.currentTime = 70
        model.stop()
        try await wait("saved") { !model.hasTake }
        let saved = try XCTUnwrap(SceneFile.load(for: files.movie))
        XCTAssertFalse(saved.scene(at: 30).shows(.guest("guest-2")))
        XCTAssertTrue(saved.scene(at: 65).shows(.guest("guest-2")))
        await close(model)
    }

    func testTwoCardsAreDrawnByOnePage() async throws {
        let page = try echo()
        let (model, _) = try await studio(page, seconds: 3)
        try await listen(page)
        let preview = PreviewNSView(model: model), holder = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 450))
        preview.frame = holder.bounds
        holder.addSubview(preview)
        here(page, [1])
        preview.layout()
        XCTAssertNil(page.view.layer?.mask, "One alone: as before")
        let alone = page.view.frame
        XCTAssertLessThan(alone.width, 500)
        here(page, [1, 2])
        preview.layout()
        XCTAssertGreaterThan(page.view.frame.width, alone.width, "Over both")
        XCTAssertNotNil(page.view.layer?.mask)
        try await wait("told") { (self.heard.last?["places"] as? [String: Any])?.count == 2 }
        let places = try XCTUnwrap(heard.last?["places"] as? [String: [String: Double]])
        for one in places.values {
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(one["x"]), -0.001)
            XCTAssertLessThanOrEqual(try XCTUnwrap(one["x"]) + XCTUnwrap(one["width"]), 1.001)
        }
        XCTAssertNotEqual(places["guest-1"], places["guest-2"])
        await close(model)
    }

    /// Each guest's own recording shows in their own card, and one who came later only from then.
    func testTwoGuestsByLinkEachHaveTheirOwnPictureInTheVideo() async throws {
        _ = NSApplication.shared
        func flat(_ n: Int, _ color: CGColor, seconds: Double) async throws -> URL {
            try await DrawnTakes.make(dir, n, title: "x", wide: true, seconds: seconds) { c, size, _ in
                c.setFillColor(color)
                c.fill(CGRect(origin: .zero, size: size))
            }
        }
        let movie = try await flat(1, CGColor(red: 0, green: 0, blue: 0, alpha: 1), seconds: 4)
        let red = try await flat(2, CGColor(red: 1, green: 0, blue: 0, alpha: 1), seconds: 4)
        let green = try await flat(3, CGColor(red: 0, green: 1, blue: 0, alpha: 1), seconds: 2)
        try Guest.attachLink(to: movie, id: "guest-a", name: "A", [.init(file: red.lastPathComponent, offset: 0, length: 4)])
        try Guest.attachLink(to: movie, id: "guest-b", name: "B", [.init(file: green.lastPathComponent, offset: -2, length: 2, start: 2, end: 4)])
        let t = try XCTUnwrap(try Edit.load(for: movie).timeline)
        XCTAssertEqual(t.scenes?[movie.lastPathComponent]?.allSatisfy { $0.scene.shows(.guest("guest-a")) && $0.scene.shows(.guest("guest-b")) }, true)

        var media = try await EditMedia.open(movie: movie, wav: EditMedia.wav(of: movie))
        media.guests = try await EditorModel.openGuests(EditorModel.guestVoices(t), near: movie)
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        /// How much of the picture each color has, of 1.
        func colors(at time: Double) async throws -> (red: Double, green: Double) {
            let image = try await maker.image(at: EditMedia.time(time)).image
            var p = [UInt8](repeating: 0, count: 64 * 36 * 4)
            let c = try XCTUnwrap(CGContext(data: &p, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 64 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 36))
            var red = 0, green = 0
            for i in stride(from: 0, to: p.count, by: 4) {
                if p[i] > 180, p[i + 1] < 90 { red += 1 }
                if p[i + 1] > 180, p[i] < 110 { green += 1 }
            }
            return (Double(red) / (64 * 36), Double(green) / (64 * 36))
        }
        let early = try await colors(at: 1), late = try await colors(at: 3)
        XCTAssertGreaterThan(early.red, 0.15)
        XCTAssertLessThan(early.green, 0.01, "Not there yet")
        XCTAssertGreaterThan(late.red, 0.1)
        XCTAssertGreaterThan(late.green, 0.1)
    }
}
