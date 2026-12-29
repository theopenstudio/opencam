import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Recorder

/// Home and Record share one camera view. It has to be in the window, on the screen that is showing,
/// or the camera and the shared screen are both blank. Nothing here is shown, and no camera is used.
/// No takes here, so Home has the picture with the camera off too. With takes: HomeTakesTests.
@MainActor
final class PreviewHandoffTests: XCTestCase {
    private var model: AppModel { .shared }
    private var window: NSWindow!
    private var room = AppRoom.home
    private var root: URL!, saved: Any?
    private let empty = FileManager.default.temporaryDirectory.appendingPathComponent("handoff-\(UUID().uuidString)")

    override func setUp() async throws {
        _ = NSApplication.shared
        room = model.room
        (root, saved) = (model.library.root, UserDefaults.standard.object(forKey: "recordingsFolder"))
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        model.library.use(empty)
        let size = CGSize(width: 1280, height: 800)
        let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        model.room = .home
        try await settle()
    }

    override func tearDown() async throws {
        model.edit = nil
        model.room = room
        window.contentView = nil
        window.close()
        window = nil
        model.library.use(root)
        if let saved { UserDefaults.standard.set(saved, forKey: "recordingsFolder") } else { UserDefaults.standard.removeObject(forKey: "recordingsFolder") }
        try? FileManager.default.removeItem(at: empty)
    }

    private func settle() async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private func check(home: Bool, _ step: String, line: UInt = #line) {
        let preview = model.preview
        XCTAssertEqual((preview.superview as? PreviewHost)?.home, home, "\(step): the wrong screen has the picture", line: line)
        XCTAssertTrue(preview.window === window, "\(step): the picture is not in the window", line: line)
        XCTAssertGreaterThan(preview.bounds.width, 100, step, line: line)
        XCTAssertGreaterThan(preview.bounds.height, 100, step, line: line)
        XCTAssertFalse(preview.isHiddenOrHasHiddenAncestor, step, line: line)
    }

    func testPictureFollowsHomeAndRecord() async throws {
        check(home: true, "start")
        for n in 1...4 {
            model.room = .record
            try await settle()
            check(home: false, "Record \(n)")
            model.room = .home
            try await settle()
            check(home: true, "Home \(n)")
        }
    }

    func testPictureComesBackFromOtherRooms() async throws {
        for other in [AppRoom.cutting, .all, .finished] {
            model.room = other
            try await settle()
            model.room = .home
            try await settle()
            check(home: true, "Home after \(other)")
            model.room = other
            try await settle()
            model.room = .record
            try await settle()
            check(home: false, "Record after \(other)")
        }
    }

    func testPictureSurvivesFastSwitching() async throws {
        for last in [AppRoom.record, .home] {
            for n in 0..<12 {
                model.room = n % 2 == 0 ? last : last == .home ? .record : .home
                if n % 3 == 0 { await Task.yield() } else { try await Task.sleep(for: .milliseconds(15)) }
            }
            model.room = last
            try await settle()
            check(home: last == .home, "ended on \(last)")
        }
    }

    func testPictureIsThereToContinueATake() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await movie(url)
        try Package.create(dir.appendingPathComponent("Test.ftc"))
        let edit = EditorModel(await TakeLibrary.item(url))
        defer { model.cancelOver(); model.edit = nil; edit.close(); try? FileManager.default.removeItem(at: dir) }
        model.edit = edit
        model.room = .cutting
        try await settle()
        model.recordInto(AppModel.Over(take: edit.take, start: 1, kind: .more))
        XCTAssertTrue(model.recording)
        try await settle()
        check(home: false, "Continue Recording")
        model.cancelOver()
        XCTAssertNil(model.over)
        model.edit = nil
        model.room = .home
        try await settle()
        check(home: true, "Home after the take")
    }

    func testChoosingACameraOnHomeStaysOnHome() async throws {
        let had = model.cameras
        defer { model.cameras = had }
        let osmo = DeviceInfo(id: "test-osmo", name: "OsmoPocket3"), mac = DeviceInfo(id: "test-mac", name: "MacBook Camera")
        for second in [nil, mac.id] {
            model.room = .home
            try await settle()
            model.cameras = [osmo, mac]
            model.choosePreviewCamera(osmo.id, second: second)
            XCTAssertEqual(model.room, .home)
            try await settle()
            check(home: true, "Home shows the camera that was chosen")
        }
        model.room = .home
        try await settle()
        model.declinePreview()
        XCTAssertEqual(model.room, .home, "Don't use camera stays on Home")
        model.selectCamera("test-osmo")
        XCTAssertEqual(model.room, .home, "the bar over the picture only switches the camera")
    }

    private func movie(_ url: URL) async throws {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        let w = ScreenWriter(url: url)
        for i in 0..<90 {
            w.append(out!, at: CMTime(seconds: Double(i) / 30, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(5))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: 3) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }
}
