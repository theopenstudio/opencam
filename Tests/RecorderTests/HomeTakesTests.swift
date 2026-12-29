import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder

/// Home's takes, and the camera's picture coming and going. Nothing is on the screen and no camera is used.
@MainActor
final class HomeTakesTests: XCTestCase {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private let now = ISO8601DateFormatter().date(from: "2026-12-28T15:00:00Z")!

    private func take(_ name: String, hoursAgo: Double = 1, cuts: Int = 0, partOf: String? = nil, imported: Bool = false, posted: Bool = false) -> TakeItem {
        var t = TakeItem(name: name, movie: URL(fileURLWithPath: "/tmp/\(name).mov"), wav: nil, project: nil, title: name, date: now - hoursAgo * 3600,
                         length: 75, bytes: 0, width: 1280, height: 720, marks: [], cuts: cuts, stars: 0, partOf: partOf, imported: imported)
        if posted { t.progress.postedAt = now }
        return t
    }

    func testTodaysUntouchedTakesNewestFirst() {
        let all = [take("old", hoursAgo: 30), take("cut", cuts: 2), take("part", partOf: "a"), take("imported", imported: true),
                   take("posted", posted: true), take("earlier", hoursAgo: 3), take("later", hoursAgo: 1)]
        let picked = HomeTakes.pick(all, now: now, calendar: utc)
        XCTAssertEqual(picked.title, "Waiting to be cut")
        XCTAssertEqual(picked.takes.map(\.name), ["later", "earlier"])
        XCTAssertEqual(Home.uncutToday(all, now: now, calendar: utc), 2)
    }

    func testTheNewestWhenTodayHasNone() {
        let picked = HomeTakes.pick([take("older", hoursAgo: 80), take("yesterday", hoursAgo: 25), take("part", hoursAgo: 1, partOf: "a"), take("done", hoursAgo: 2, cuts: 1)], now: now, calendar: utc)
        XCTAssertEqual(picked.title, "Latest takes")
        XCTAssertEqual(picked.takes.map(\.name), ["done", "yesterday", "older"])
        XCTAssertEqual(picked.takes.map(HomeTakes.verb), ["Open", "Cut", "Cut"])
        XCTAssertEqual(HomeTakes.about(picked.takes[1], now: now), "01:15, \(Home.day(now - 25 * 3600, now: now))")
        XCTAssertTrue(HomeTakes.pick([], now: now, calendar: utc).takes.isEmpty)
    }

    func testHowManyFit() {
        XCTAssertEqual([300.0, 379, 380, 640, 899, 900, 1200].map(HomeTakes.count), [1, 1, 2, 2, 2, 3, 3])
    }

    func testWhenThePictureShows() {
        func shows(_ cameraOn: Bool = false, _ screen: Bool = false, _ panel: Bool = false, _ call: Bool = false, _ takes: Bool = true) -> Bool {
            HomeTakes.showsPicture(cameraOn: cameraOn, screen: screen, panel: panel, call: call, takes: takes)
        }
        XCTAssertFalse(shows())
        XCTAssertTrue(shows(true))
        XCTAssertTrue(shows(false, true))
        XCTAssertTrue(shows(false, false, true))
        XCTAssertTrue(shows(false, false, false, true))
        XCTAssertTrue(shows(false, false, false, false, false), "No takes: nothing else to show")
    }

    func testOnlyTheTakesLineGoes() {
        XCTAssertTrue(HomeTakes.hidesLine(picture: true, needsYou: 0, toReview: 0, uncutToday: 2))
        XCTAssertFalse(HomeTakes.hidesLine(picture: false, needsYou: 0, toReview: 0, uncutToday: 2))
        XCTAssertFalse(HomeTakes.hidesLine(picture: true, needsYou: 1, toReview: 0, uncutToday: 2))
        XCTAssertFalse(HomeTakes.hidesLine(picture: true, needsYou: 0, toReview: 1, uncutToday: 2))
        XCTAssertFalse(HomeTakes.hidesLine(picture: true, needsYou: 0, toReview: 0, uncutToday: 0))
    }

    /// The one camera view is not on Home while the camera is off. It has to get there when the camera is turned on, every time.
    func testThePictureComesWithTheCameraAndGoesWithIt() async throws {
        _ = NSApplication.shared
        let d = UserDefaults.standard, keys = ["recordingsFolder", "project", "frame", "screenFill"], was = keys.map { d.object(forKey: $0) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("home-takes-\(UUID().uuidString)")
        let size = CGSize(width: 1280, height: 800)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            window.contentView = nil
            window.close()
            for (key, value) in zip(keys, was) { if let value { d.set(value, forKey: key) } else { d.removeObject(forKey: key) } }
            try? FileManager.default.removeItem(at: dir)
        }
        _ = try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 2)
        let engine = PretendEngine(), model = AppModel(engine: engine)
        model.library.use(dir)
        for _ in 0..<300 where model.library.takes.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        engine.turnOn()
        engine.turnOff()
        XCTAssertFalse(model.cameraOn)
        model.room = .home
        let host = NSHostingView(rootView: MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height))
        window.contentView = host
        func settle() async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(500))
            host.layoutSubtreeIfNeeded()
        }
        func there(_ home: Bool, _ step: String, line: UInt = #line) {
            XCTAssertEqual((model.preview.superview as? PreviewHost)?.home, home, step, line: line)
            XCTAssertTrue(model.preview.window === window, step, line: line)
            XCTAssertGreaterThan(model.preview.bounds.width, 100, step, line: line)
            XCTAssertGreaterThan(model.preview.bounds.height, 100, step, line: line)
        }
        try await settle()
        XCTAssertNil(model.preview.window, "Takes, not the picture")
        XCTAssertTrue(model.window === window, "The window is known without the picture")
        for n in 1...3 {
            // Choosing the camera that is already chosen turns it on.
            model.choosePreviewCamera("camera")
            XCTAssertTrue(model.cameraOn)
            try await settle()
            there(true, "On \(n)")
            model.restCamera()
            try await settle()
            XCTAssertNil(model.preview.window, "Off \(n)")
        }
        // Record from Home with the camera off, and back.
        model.room = .record
        try await settle()
        there(false, "Record")
        model.room = .home
        try await settle()
        XCTAssertNil(model.preview.window)
        engine.turnOn()
        try await settle()
        there(true, "On after Record")
        model.room = .record
        try await settle()
        there(false, "Record with the camera on")
        model.room = .home
        try await settle()
        there(true, "Home with the camera on")
        for other in [AppRoom.cutting, .all, .finished] {
            model.room = other
            try await settle()
            model.room = .home
            try await settle()
            // Other rooms rest the camera, so it's the takes again, until it is turned on.
            XCTAssertFalse(model.cameraOn)
            XCTAssertNil(model.preview.window, "Home after \(other)")
            model.choosePreviewCamera("camera")
            try await settle()
            there(true, "On after \(other)")
        }
        // Clicked back and forth faster than it can be drawn.
        for last in [AppRoom.record, .home] {
            for n in 0..<12 {
                model.room = n % 2 == 0 ? last : last == .home ? .record : .home
                if n % 3 == 0 { await Task.yield() } else { try await Task.sleep(for: .milliseconds(15)) }
            }
            model.room = last
            try await settle()
            there(last == .home, "Ended on \(last)")
        }
    }
}
