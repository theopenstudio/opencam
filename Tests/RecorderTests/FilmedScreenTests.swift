import CoreImage
@testable import Capture
@testable import Document
@testable import Editing
@testable import Render
import XCTest

/// A desk or a board as data, how it is drawn, and which camera can film it. No camera is opened.
final class FilmedScreenTests: XCTestCase {
    private func save(_ image: CGImage, _ name: String) throws {
        guard let out = ProcessInfo.processInfo.environment["DESK_SHOTS"] else { return }
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
    private func pixel(_ image: CGImage, _ x: Double, _ y: Double) -> [Int] {
        let p = SizedTakes.bytes(image, image.width, image.height), i = (Int(y * Double(image.height - 1)) * image.width + Int(x * Double(image.width - 1))) * 4
        return [Int(p[i]), Int(p[i + 1]), Int(p[i + 2])]
    }
    /// The average difference of two pictures, made small. 0 to 255.
    private func apart(_ a: CGImage, _ b: CGImage) -> Double {
        let w = 300, h = 200, x = SizedTakes.bytes(a, w, h), y = SizedTakes.bytes(b, w, h)
        return Double(zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(x.count)
    }

    // MARK: Choosing the job

    private let osmo = JobCamera(id: "osmo", name: "Osmo"), phone = JobCamera(id: "phone", name: "My iPhone", isPhone: true, hasDesk: true)
    private let old = JobCamera(id: "old", name: "Old iPhone", isPhone: true), web = JobCamera(id: "web", name: "Webcam")

    func testTheJobsAreThereWhenAPhoneIs() {
        XCTAssertEqual(CameraJob.candidate(second: nil, first: "osmo", [osmo, phone]), phone)
        XCTAssertNil(CameraJob.candidate(second: nil, first: "osmo", [osmo, web]), "Without a phone nothing is added to the panel")
        XCTAssertEqual(CameraJob.candidate(second: "web", first: "osmo", [osmo, web, phone]), web, "The one that was picked")
        XCTAssertEqual(CameraJob.candidate(second: nil, first: "phone", [osmo, phone]), phone, "It can film the desk as well")
        XCTAssertNil(CameraJob.candidate(second: nil, first: "old", [osmo, old]))
    }

    func testWhatCanWork() {
        for job in CameraJob.allCases { XCTAssertTrue(job.works(phone, first: "osmo")); XCTAssertTrue(job.works(web, first: "osmo")) }
        XCTAssertEqual(CameraJob.allCases.filter { $0.works(phone, first: "phone") }, [.desk], "Its own picture is camera 1's")
        XCTAssertEqual(CameraJob.allCases.filter { $0.works(old, first: "old") }, [])
        XCTAssertTrue(CameraJob.desk.usesDeskView(phone))
        XCTAssertFalse(CameraJob.desk.usesDeskView(old))
        XCTAssertFalse(CameraJob.board.usesDeskView(phone))
    }

    func testWhatToDoIsSaidInOneLine() throws {
        XCTAssertTrue(try XCTUnwrap(CameraJob.advice(.desk, phone, first: "osmo")).contains("on top of your screen"))
        XCTAssertTrue(try XCTUnwrap(CameraJob.advice(.desk, old, first: "osmo")).contains("no Desk View"))
        XCTAssertTrue(try XCTUnwrap(CameraJob.advice(.desk, phone, first: "phone")).contains("at the same time"))
        XCTAssertTrue(try XCTUnwrap(CameraJob.advice(nil, phone, first: "phone")).contains("not another angle"))
        XCTAssertNil(CameraJob.advice(.angle, phone, first: "osmo"))
    }

    func testAPhoneThatGoesQuietIsNoticedOnceAndSoIsItsReturn() {
        var w = FilmWatch()
        XCTAssertNil(w.tick(last: nil, now: 0))
        XCTAssertEqual(w.tick(last: 9.9, now: 10), true)
        XCTAssertNil(w.tick(last: 9.9, now: 11), "A short hiccup is nothing")
        XCTAssertEqual(w.tick(last: 9.9, now: 13), false)
        XCTAssertNil(w.tick(last: 9.9, now: 14))
        XCTAssertNil(w.tick(last: nil, now: 15), "Started again, nothing sent yet")
        XCTAssertEqual(w.tick(last: 20, now: 20.1), true)
        XCTAssertEqual(w.tick(last: nil, now: 21), false, "Switched off")
    }

    // MARK: Saved

    func testOldFilesOpenAndNothingIsWrittenWithoutADesk() throws {
        // As a version without desks wrote it.
        let old = try JSONEncoder().encode(SceneFile(frame: .wide, changes: [.init(at: 0, scene: SceneLayout(mode: .overlay))]))
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("filmed"))
        let file = try JSONDecoder().decode(SceneFile.self, from: old)
        XCTAssertNil(file.filmed)
        XCTAssertEqual(file.names, [:])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(file), as: UTF8.self).contains("filmed"))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(Timeline()), as: UTF8.self).contains("filmed"))
    }

    func testADeskIsSavedAndReadAgain() throws {
        var file = SceneFile(frame: .wide)
        file.set(FilmedScreen(screen: 2, kind: .board, turns: 1, corners: DrawnDesk.corners(), clear: true))
        file.set(FilmedScreen(screen: 1, kind: .desk))
        file.set(FilmedScreen(screen: 1, kind: .desk, turns: 2))
        let back = try JSONDecoder().decode(SceneFile.self, from: JSONEncoder().encode(file))
        XCTAssertEqual(back, file)
        XCTAssertEqual(back.filmed?.map(\.screen), [1, 2], "One for each screen")
        XCTAssertEqual(back.names, [.screen(1): "Desk", .screen(2): "Whiteboard"])
        // From a newer version.
        let strange = #"{"screen":1,"kind":"aquarium"}"#
        XCTAssertEqual(try JSONDecoder().decode(FilmedScreen.self, from: Data(strange.utf8)).kind, .desk)
    }

    // MARK: Corners

    func testCornersThatMakeNoShapeAreNotUsed() {
        XCTAssertTrue(FilmedScreen.works(DrawnDesk.corners()))
        let c = FilmedScreen.whole
        XCTAssertFalse(FilmedScreen.works([c[1], c[0], c[2], c[3]]), "Crossed")
        XCTAssertFalse(FilmedScreen.works([c[0], c[1], CGPoint(x: 0.1, y: 0.1), c[3]]), "Folded in")
        XCTAssertFalse(FilmedScreen.works(Array(c.prefix(3))))
        XCTAssertFalse(FilmedScreen.works([c[0], c[1], CGPoint(x: CGFloat.nan, y: 1), c[3]]))
        var one = FilmedScreen(screen: 1, kind: .board, corners: [c[1], c[0], c[2], c[3]])
        XCTAssertTrue(one.isPlain)
        XCTAssertEqual(one.size(of: DrawnDesk.raw), DrawnDesk.raw)
        one.turns = 1
        XCTAssertEqual(one.size(of: DrawnDesk.raw), CGSize(width: 1440, height: 1920))
    }

    func testTheShapeOfARealBoardIsFound() {
        for (slant, tilt) in [(0.45, 0.12), (0.6, 0.0), (-0.5, 0.2), (0.0, 0.0), (0.25, -0.3)] {
            let one = FilmedScreen(screen: 1, kind: .board, corners: DrawnDesk.corners(slant: slant, tilt: tilt)), size = one.size(of: DrawnDesk.raw)
            XCTAssertEqual(size.width / size.height, DrawnDesk.boardRatio, accuracy: 0.12, "\(slant) \(tilt)")
            XCTAssertEqual(Int(size.width) % 2 + Int(size.height) % 2, 0)
        }
    }

    func testAPlaceTurnsThereAndBack() {
        let p = CGPoint(x: 0.2, y: 0.1)
        for turns in 0..<4 {
            let one = FilmedScreen(screen: 1, kind: .desk, turns: turns), q = one.unturned(one.turned(p))
            XCTAssertEqual(q.x, p.x, accuracy: 1e-9)
            XCTAssertEqual(q.y, p.y, accuracy: 1e-9)
        }
        XCTAssertEqual(FilmedScreen(screen: 1, kind: .desk, turns: 1).turned(CGPoint(x: 0, y: 0)), CGPoint(x: 1, y: 0), "Top left goes to the top right")
    }

    // MARK: Drawn

    func testRotateTurnsToTheRight() {
        // Red at the top left, green at the top right.
        let image = SizedTakes.picture(CGSize(width: 400, height: 300)) { c, s in
            c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
            c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 200, width: 100, height: 100))
            c.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)); c.fill(CGRect(x: 300, y: 200, width: 100, height: 100))
        }
        for (turns, x, y) in [(1, 0.95, 0.05), (2, 0.95, 0.95), (3, 0.05, 0.95)] {
            let one = FilmedScreen(screen: 1, kind: .desk, turns: turns), out = FilmedPicture.image(image, one)
            XCTAssertEqual(CGSize(width: out.width, height: out.height), one.size(of: CGSize(width: 400, height: 300)))
            XCTAssertGreaterThan(pixel(out, x, y)[0], 200, "\(turns)")
            // What is drawn and what the corners are turned by agree.
            let green = one.turned(CGPoint(x: 0.9, y: 0.1))
            XCTAssertGreaterThan(pixel(out, green.x, green.y)[1], 200, "\(turns)")
        }
    }

    func testABoardIsFoundByItselfAndMadeStraight() throws {
        let filmed = DrawnDesk.filmedBoard(), there = DrawnDesk.corners(), found = try XCTUnwrap(BoardFinder.corners(in: filmed))
        for (a, b) in zip(found, there) { XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 0.02) }
        XCTAssertTrue(BoardFinder.agree(found, there))
        XCTAssertFalse(BoardFinder.agree(found, FilmedScreen.whole))
        let out = FilmedPicture.image(filmed, FilmedScreen(screen: 1, kind: .board, corners: found)), clear = FilmedPicture.image(filmed, FilmedScreen(screen: 1, kind: .board, corners: found, clear: true))
        try save(filmed, "board-1-filmed"); try save(out, "board-2-straight"); try save(clear, "board-3-clear")
        let real = DrawnDesk.board()
        XCTAssertGreaterThan(apart(out, real), apart(clear, real), "Evened out it is nearer to the real board")
        XCTAssertLessThan(apart(clear, real), 24)
        // Nothing big and flat: no guess.
        XCTAssertNil(BoardFinder.corners(in: SizedTakes.picture(CGSize(width: 800, height: 600)) { c, s in c.setFillColor(CGColor(gray: 0.5, alpha: 1)); c.fill(CGRect(origin: .zero, size: s)) }))
    }

    func testEasierToReadLiftsWhiteAndInkAndAddsNothing() throws {
        let filmed = DrawnDesk.filmedBoard(), corners = DrawnDesk.corners()
        let plain = FilmedPicture.image(filmed, FilmedScreen(screen: 1, kind: .board, corners: corners)), clear = FilmedPicture.image(filmed, FilmedScreen(screen: 1, kind: .board, corners: corners, clear: true))
        // Bare white in the dark corner and in the light one.
        let (dark, light) = ((0.95, 0.92), (0.03, 0.06))
        XCTAssertGreaterThan(pixel(clear, dark.0, dark.1)[1], pixel(plain, dark.0, dark.1)[1] + 30)
        XCTAssertLessThan(abs(pixel(clear, dark.0, dark.1)[1] - pixel(clear, light.0, light.1)[1]), abs(pixel(plain, dark.0, dark.1)[1] - pixel(plain, light.0, light.1)[1]))
        // A sheet with nothing on it stays empty: no line or grain appears.
        let bare = SizedTakes.picture(CGSize(width: 960, height: 720)) { c, s in c.setFillColor(CGColor(gray: 0.7, alpha: 1)); c.fill(CGRect(origin: .zero, size: s)) }
        let p = SizedTakes.bytes(FilmedPicture.image(bare, FilmedScreen(screen: 1, kind: .desk, clear: true)), 960, 720), green = stride(from: 1, to: p.count, by: 4).map { p[$0] }
        XCTAssertLessThanOrEqual(Int(green.max()!) - Int(green.min()!), 3)
    }

    // MARK: Layouts

    func testADeskHasTheLayoutsOfAScreenUnderItsOwnName() {
        let has: [CardSource] = [.me, .screen(1)], names: [CardSource: String] = [.screen(1): "Desk"]
        let row = LayoutChoices.row(SceneLayout().arranged(.round, has: has, main: .screen(1), .wide), has: has, .wide, names: names)
        XCTAssertEqual(row.first?.title, "Just me")
        XCTAssertTrue(row.contains { $0.title == "Me over desk" && $0.on }, row.map(\.title).description)
        XCTAssertTrue(row.contains { $0.title == "Only desk" })
        XCTAssertFalse(row.contains { $0.title.lowercased().contains("screen") }, row.map(\.title).description)
        let both: [CardSource] = [.me, .screen(0), .screen(1)]
        let two = LayoutChoices.row(SceneLayout().arranged(.round, has: both, main: .screen(0), .wide), has: both, .wide, names: names)
        XCTAssertLessThanOrEqual(two.count, 9, "Each has a number key")
        for title in ["Me over screen", "Me over desk", "Only desk", "Only screen"] { XCTAssertTrue(two.contains { $0.title == title }, title + " in " + two.map(\.title).description) }
        XCTAssertEqual(Set(two.map(\.scene.look)).count, two.count, "No two are the same")
        // Without a desk nothing is different.
        XCTAssertEqual(LayoutChoices.row(SceneLayout(mode: .overlay), has: [.me, .screen(0)], .wide).map(\.title), LayoutChoices.row(SceneLayout(mode: .overlay), has: [.me, .screen(0)], .wide, names: [:]).map(\.title))
    }
}
