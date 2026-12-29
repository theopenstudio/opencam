import AppKit
@testable import Document
import Ideas
import SwiftUI
@testable import Recorder
import XCTest

/// Going between Record and the Cutting room, and finding your way there with the keys.
final class RoomsTests: XCTestCase {
    @MainActor
    func testRoomsAndKeys() async throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rooms-\(UUID().uuidString)"), model = AppModel.shared
        defer {
            model.closeEditor(); model.room = .record; model.pickNone()
            try? FileManager.default.removeItem(at: dir)
            UserDefaults.standard.removeObject(forKey: "recordingsFolder")
        }
        for n in 1...5 { _ = try await DrawnTakes.make(dir, n, title: "Take \(n)", wide: false, seconds: 1) }
        model.library.use(dir)
        for _ in 0..<200 where model.library.shown.count < 5 { try await Task.sleep(for: .milliseconds(25)) }
        let shown = model.library.shown
        XCTAssertEqual(shown.count, 5)

        model.go(.record)
        XCTAssertTrue(model.recording)
        XCTAssertFalse(model.showTakes)
        model.go(.cutting)
        XCTAssertFalse(model.recording)
        XCTAssertTrue(model.showTakes)

        model.gridColumns = 3
        model.pickNext(1)
        XCTAssertEqual(model.picked, [shown[0].id], "The first key picks the first take")
        model.pickNext(1)
        XCTAssertEqual(model.picked, [shown[1].id])
        model.pickNext(model.gridColumns)
        XCTAssertEqual(model.picked, [shown[4].id], "Down goes a row")
        model.pickNext(1)
        XCTAssertEqual(model.picked, [shown[4].id], "It stops at the last one")
        model.pick(shown[2])
        model.pickNext(1)
        XCTAssertEqual(model.picked, [shown[3].id], "The arrows go on from the take that was clicked")


        // Opening a take from Record goes to the Cutting room, and back leaves you there.
        model.go(.record)
        XCTAssertTrue(model.picked.isEmpty)
        model.openEditor(shown[0])
        XCTAssertEqual(model.room, .cutting)
        XCTAssertFalse(model.showTakes)
        XCTAssertFalse(model.recording)
        model.closeEditor()
        XCTAssertTrue(model.showTakes)

        // From a take, the Cutting room's row goes back to all takes, and Record closes it.
        model.openEditor(shown[0])
        model.go(.cutting)
        XCTAssertNil(model.edit)
        model.openEditor(shown[0])
        model.go(.record)
        XCTAssertNil(model.edit)
        XCTAssertTrue(model.recording)
    }

    @MainActor
    func testInterruptedTakeRecoveryAndContinueRecorder() async throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("continue-\(UUID().uuidString)")
        let model = AppModel.shared
        let movie = try await DrawnTakes.make(dir, 1, title: "Interrupted take", wide: true, seconds: 3)
        defer {
            model.cancelOver()
            model.go(.cutting)
            model.go(.record)
            model.problem = nil
            try? FileManager.default.removeItem(at: dir)
        }
        func shot(_ name: String) throws {
            guard let out = ProcessInfo.processInfo.environment["RECORDER_RECOVERY_SHOTS"] else { return }
            let size = CGSize(width: 1440, height: 900)
            let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
                .frame(width: size.width, height: size.height).preferredColorScheme(.dark)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }

        model.problem = "The take ended early: The camera was unplugged"
        model.showInterruptedTake(movie)
        XCTAssertTrue(model.canRecoverTake)
        XCTAssertEqual(model.room, .record)
        try shot("interrupted")

        model.record()
        for _ in 0..<200 where model.over == nil { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(model.over?.kind, .more)
        XCTAssertEqual(model.over?.take.movie, movie)
        XCTAssertEqual(model.room, .record)
        XCTAssertTrue(model.recording)
        model.cancelOver()
        XCTAssertEqual(model.room, .cutting)
        let edit = try XCTUnwrap(model.edit)
        for _ in 0..<200 where edit.media == nil { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertNotNil(edit.media)

        model.recordMore()
        XCTAssertEqual(model.over?.kind, .more)
        XCTAssertEqual(model.over?.take.movie, movie)
        XCTAssertEqual(model.room, .record)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.count)
        XCTAssertFalse(model.startingContinuation)
        try shot("continue")
        model.go(.cutting)
        XCTAssertTrue(model.edit === edit)
        XCTAssertNil(model.over)
        XCTAssertTrue(FileManager.default.fileExists(atPath: movie.path))

        model.showInterruptedTake(movie)
        model.recoverTake(continueRecording: false)
        for _ in 0..<200 where model.edit == nil { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(model.room, .cutting)
        XCTAssertEqual(model.edit?.take.movie, movie)
        XCTAssertFalse(model.canRecoverTake)
    }

    /// A take that stops early in the Studio is carried on there. With no room it is the page you record on by yourself. The one in a room is in StudioOneTests.
    @MainActor func testAnInterruptedStudioTakeStaysInTheStudio() {
        let model = AppModel.shared
        defer { model.room = .cutting; model.go(.record) }
        model.go(.podcast)
        model.showInterruptedTake(FileManager.default.temporaryDirectory.appendingPathComponent("Not there.mov"))
        XCTAssertEqual(model.room, .record)
        XCTAssertTrue(model.canRecoverTake)
        XCTAssertFalse(model.inPodcast)
        model.go(.cutting)
        XCTAssertFalse(model.canRecoverTake)
    }

    /// The sidebar has a row for a room only while there is something in it, and a room that empties is left for Record.
    @MainActor
    func testRoomsFromFolders() async throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("folders-\(UUID().uuidString)"), model = AppModel.shared, defaults = UserDefaults.standard, key = ContentFolders.key(.idea)
        defer {
            model.closeEditor(); model.room = .record
            defaults.removeObject(forKey: key); defaults.removeObject(forKey: "homeWasThere")
            try? FileManager.default.removeItem(at: dir)
        }
        func wait(_ what: String, _ done: () -> Bool) async throws {
            for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(25)) }
            XCTAssertTrue(done(), what)
        }
        XCTAssertTrue(model.jobs.all.isEmpty, "A test before this one left a job, and Home shows it")
        // What a run that took pictures may have left.
        defaults.removeObject(forKey: "homeWasThere")
        // The Library was looked at: no Footage here.
        model.footageRoom.reload()
        // Nothing picked: it opens at Record, as it always did, and no other room can be opened.
        model.startContent(atHome: true)
        XCTAssertEqual(model.room, .record)
        model.go(.ideas)
        XCTAssertEqual(model.room, .record)

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("# Water\n\nNobody measures it.\n".utf8).write(to: dir.appendingPathComponent("water.md"))
        defaults.set(dir.path, forKey: key)
        try await wait("The idea is read") { model.content.shows(.home) && model.content.homeWasThere }
        XCTAssertEqual(model.room, .record, "It never jumps to Home by itself")
        for room in [AppRoom.home, .ideas] {
            model.go(room)
            XCTAssertEqual(model.room, room)
            XCTAssertFalse(model.recording)
            XCTAssertFalse(model.showTakes)
        }
        model.go(.record)

        // Next time it opens at Home, but not over the tour.
        model.startContent(atHome: false)
        XCTAssertEqual(model.room, .record)
        model.startContent(atHome: true)
        XCTAssertEqual(model.room, .home)

        // Record it: the script is there to read, and nothing records.
        let idea = try XCTUnwrap(model.content.ideas.first)
        XCTAssertTrue(model.read(idea))
        model.go(.record)
        XCTAssertEqual(model.prompter.script?.title, "Water")
        XCTAssertEqual(model.state, .idle)
        model.go(.home)

        // The folder is taken away while something isn't saved: the room stays until it is.
        model.go(.ideas)
        let draft = IdeaDraft(try XCTUnwrap(model.content.ideas.first), store: try XCTUnwrap(model.content.store)), away = dir.appendingPathExtension("away")
        model.content.draft = draft
        draft.thought = "Typed."
        try FileManager.default.moveItem(at: dir, to: away)
        defer { try? FileManager.default.removeItem(at: away) }
        defaults.removeObject(forKey: key)
        try await wait("It is read again, without the idea") { model.content.ideas.isEmpty }
        let lost = await draft.save()
        XCTAssertFalse(lost)
        XCTAssertNotNil(draft.problem)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.room, .ideas)
        XCTAssertTrue(model.content.shows(.ideas))
        XCTAssertEqual(draft.thought, "Typed.")
        try FileManager.default.moveItem(at: away, to: dir)
        let kept = await draft.save()
        XCTAssertTrue(kept)
        XCTAssertTrue(try String(contentsOf: dir.appendingPathComponent("water.md"), encoding: .utf8).hasSuffix("# Water\n\nTyped.\n"))
        try await wait("Without the folder, Record is all there is") { model.room == .record && !model.content.homeWasThere }
        XCTAssertFalse(model.content.shows(.ideas))
        model.closeScript()
    }

    func testVersions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("versions-\(UUID().uuidString)"), project = dir.appendingPathComponent("A.ftc")
        defer { try? FileManager.default.removeItem(at: dir) }
        for folder in ["media", "exports"] { try FileManager.default.createDirectory(at: project.appendingPathComponent(folder), withIntermediateDirectories: true) }
        let takes = ["REC_20261201_101010", "REC_20261201_111111", "REC_20261201_121212"].map { project.appendingPathComponent("media/\($0).mov") }
        for take in takes { try Data().write(to: take) }
        for name in ["REC_20261201_101010_edit_v1.mp4", "REC_20261201_101010_edit_v3 - My title.mp4", "REC_20261201_111111_raw_v2"] {
            try Data().write(to: project.appendingPathComponent("exports/\(name)"))
        }
        XCTAssertEqual(Exports.versions(of: takes), ["REC_20261201_101010": 3], "Only finished videos count, the newest one")
    }
}
