import AppKit
@testable import Call
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
import SwiftUI
import XCTest

/// Deleting what you just recorded: from the line that says it is saved, and from the bar under the picture.
@MainActor
final class DeleteTakeTests: XCTestCase {
    private var dir: URL!, model: AppModel!, engine: PretendEngine!
    private var was: [(String, Any?)] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        let d = UserDefaults.standard
        was = ["recordingsFolder", "project", AfterStop.key, "afterTake", "backupFolder", "autoFootage", "askFirst"].map { ($0, d.object(forKey: $0)) }
        for (key, _) in was { d.removeObject(forKey: key) }
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("delete-\(UUID().uuidString)")
        engine = PretendEngine()
        model = AppModel(engine: engine)
        model.library.use(dir)
        engine.movies = [try await DrawnTakes.make(dir, 1, title: "x", wide: true, seconds: 3), try await DrawnTakes.make(dir, 2, title: "x", wide: true, seconds: 3)]
        engine.turnOn()
    }

    override func tearDown() async throws {
        if model.isTaking { model.cancelTake() }
        try? await Task.sleep(for: .milliseconds(100))
        model.rooms.leave()
        model.rooms.watch(false)
        model.call.leave()
        await model.call.settled()
        // Nothing of a test stays in the Trash.
        model.putBack()
        model.closeEditor()
        try? await Task.sleep(for: .milliseconds(100))
        for (key, value) in was { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: dir)
        (model, engine) = (nil, nil)
    }

    private func wait(_ what: String, _ until: () -> Bool) async throws {
        for _ in 0..<400 where !until() { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(until(), "Never: \(what)")
    }

    private func there(_ movie: URL) -> Bool { FileManager.default.fileExists(atPath: movie.path) }

    /// Into a room. `page`: with a call that guests can be in.
    private func room(_ page: CallPage? = nil) throws {
        if let page {
            let call = model.call
            call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
            call.secret = { "hush" }
            call.hasSecret = { true }
            call.ask = { _ in }
            call.limits.measure = { _ in nil }
            call.makePage = { _ in page }
        }
        model.rooms.read = { _ in nil }
        model.go(.podcast)
        model.enterRoom(try model.rooms.create("Show"))
    }

    /// Records one and stops it. Returns its movie, once it is listed.
    @discardableResult private func take() async throws -> URL {
        let movie = engine.movies[0]
        // The camera rests after a take in a room with no window.
        engine.turnOn()
        model.record()
        XCTAssertEqual(model.state, .recording)
        model.stop()
        try await wait("saved") { !self.model.hasTake && self.model.state == .idle && self.model.library.takes.contains { $0.movie.lastPathComponent == movie.lastPathComponent } }
        return movie
    }

    private func item(_ movie: URL) throws -> TakeItem {
        try XCTUnwrap(model.library.takes.first { $0.movie.lastPathComponent == movie.lastPathComponent })
    }

    func testTheNoticeSaysAGuestsPartOnlyWhileOneIsComing() {
        XCTAssertEqual(StudioTakeNotice.words("Take 1", guestComing: false), "Saved Take 1.")
        XCTAssertEqual(StudioTakeNotice.words("Take 1", guestComing: true), "Saved Take 1. Your guest's part goes on coming in.")
    }

    func testLastTakeAfterRoomCopyRequiresConfirmationAndKeepsCopy() async throws {
        try room()
        let folder = dir.appendingPathComponent("copies")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        model.backupFolder = folder
        engine.movies.reverse() // The recording bar must win over a different take with a later date.
        model.nextTakeTitle = "Take 1"
        model.afterTake = .copy
        let movie = try await take(), selected = try item(movie)
        try await wait("copied and checked") { self.model.takeStatus[selected.name] == .saved }
        let copy = folder.appendingPathComponent("Inbox").appendingPathComponent(movie.lastPathComponent)
        XCTAssertTrue(there(copy))
        let card = LastTake(model: model, library: model.library)
        XCTAssertEqual(card.latest?.id, selected.id)
        if let out = ProcessInfo.processInfo.environment["LAST_TAKE_SHOTS"] {
            try await StartShots.save(card.frame(width: 202).padding(12).background(Color(white: 0.14)), nil, "last-take", out)
        }
        XCTAssertTrue(card.status(selected).contains("copied and checked"))
        XCTAssertNil(model.lastTakeBlock(selected))
        let question = model.trashPrompt([selected], all: model.allOf([selected]))
        XCTAssertTrue(question.question.contains(selected.title))
        XCTAssertNil(model.answerLastTake(selected, .cancel))
        XCTAssertTrue(there(movie))
        XCTAssertNil(model.trashed)

        // Work can start between the question and a click. Finishing it must never auto-confirm.
        model.transcribing.insert(selected.name)
        XCTAssertTrue(model.answerLastTake(selected, .local)?.contains("transcript") == true)
        model.transcribing.remove(selected.name)
        model.handoff.onStatus?(selected.name, .running)
        XCTAssertTrue(model.answerLastTake(selected, .local)?.contains("copied") == true)
        XCTAssertTrue(there(movie))
        model.handoff.onStatus?(selected.name, .saved)
        XCTAssertTrue(there(movie))
        XCTAssertNil(model.answerLastTake(selected, .local))
        XCTAssertFalse(there(movie))
        XCTAssertTrue(there(copy))
        XCTAssertNil(model.barTake)
        XCTAssertNil(model.studioTake)
        XCTAssertNotNil(model.lastTakeBlock(selected))
        XCTAssertTrue(model.trashed?.message.contains("other folder stays") == true)
        model.putBack()
        XCTAssertTrue(there(movie))
    }

    func testDeleteEmptiesTheBarAndOffersItBack() async throws {
        try room()
        let movie = try await take()
        XCTAssertNotNil(model.barTake)
        XCTAssertNotNil(model.barItem)
        XCTAssertNotNil(model.studioTake)
        XCTAssertNotNil(model.clock.take)
        model.deleteNow(try item(movie))
        XCTAssertFalse(there(movie))
        XCTAssertNil(model.barTake)
        XCTAssertNil(model.clock.take)
        XCTAssertEqual(model.clock.time, 0)
        XCTAssertNil(model.studioTake)
        XCTAssertNil(model.trashing, "Nothing is asked")
        XCTAssertTrue(model.trashed?.message.contains("is in the Trash") == true, model.trashed?.message ?? "")
        model.putBack()
        XCTAssertTrue(there(movie))
        XCTAssertTrue(model.library.takes.contains { $0.movie.lastPathComponent == movie.lastPathComponent })
    }

    func testTheNoticePutAwayLeavesTheBarsButtons() async throws {
        try room()
        try await take()
        model.studioTake = nil
        XCTAssertNotNil(model.barItem)
    }

    func testDeletingAnotherTakeLeavesTheBar() async throws {
        try room()
        let first = try await take(), second = try await take()
        model.deleteNow(try item(first))
        XCTAssertFalse(there(first))
        XCTAssertEqual(model.barTake?.lastPathComponent, second.lastPathComponent)
        XCTAssertNotNil(model.clock.take)
        XCTAssertNotNil(model.studioTake)
    }

    func testATakeMovedAwayLeavesTheBar() async throws {
        try room()
        let movie = try await take()
        model.move([try item(movie)], to: try model.library.addProject("Elsewhere", open: false))
        XCTAssertNil(model.problem)
        XCTAssertFalse(there(movie))
        try await wait("the bar is empty") { self.model.barTake == nil }
        XCTAssertNil(model.clock.take)
    }

    func testNothingOfItShowsWhileRecording() async throws {
        try room()
        try await take()
        engine.turnOn()
        model.record()
        XCTAssertEqual(model.state, .recording)
        XCTAssertNil(model.barTake)
        XCTAssertNil(model.barItem)
        let other = try item(try XCTUnwrap(model.library.takes.first?.movie))
        model.deleteNow(other)
        XCTAssertNotNil(model.clock.take, "The take being recorded stays on the bar")
        model.putBack()
        model.stop()
    }

    func testInTheStudioAloneTheLineGoesWithItsTake() async throws {
        UserDefaults.standard.set(AfterStop.stay.rawValue, forKey: AfterStop.key)
        let movie = try await take()
        try await wait("said") { self.model.savedTake != nil }
        model.deleteNow(try item(movie))
        XCTAssertNil(model.savedTake)
        XCTAssertNil(model.barTake)
        XCTAssertFalse(there(movie))
    }

    func testNotWhileAGuestsPartIsComingIn() async throws {
        let folder = dir.appendingPathComponent("page")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let page = try XCTUnwrap(CallPage(files: folder))
        try room(page)
        model.call.admit("guest-sam", visit: "")
        page.onMessage?(.ready(version: ToApp.version))
        page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: "guest-sam", name: "Sam")])))
        XCTAssertTrue(model.call.isOn)
        let movie = engine.movies[0], name = movie.deletingPathExtension().lastPathComponent
        model.record()
        page.onMessage?(.guestRecording(.init(guest: "guest-sam", take: name, part: 0, segment: 0, at: 1, error: 1, mime: "video/mp4", width: 640, height: 360)))
        model.stop()
        try await wait("saved") { !self.model.hasTake && self.model.state == .idle && !self.model.library.takes.isEmpty }
        XCTAssertEqual(model.call.coming(name), "Sam")
        XCTAssertTrue(model.answerLastTake(try item(movie), .local)?.contains("Sam") == true)
        model.deleteNow(try item(movie))
        XCTAssertTrue(there(movie), "Kept while theirs is coming")
        XCTAssertNil(model.trashed)
        XCTAssertNotNil(model.barTake)
        XCTAssertEqual(model.busy([try item(movie)]), "Sam's part is still coming in. Try again in a moment.")
        model.askTrash([try item(movie)])
        XCTAssertNil(model.trashing)

        // They drop out and send nothing more: it can go, and nothing of it is made again when they come back.
        page.onMessage?(.state(.init(room: .connected)))
        XCTAssertNil(model.call.coming(name))
        model.deleteNow(try item(movie))
        XCTAssertFalse(there(movie))
        page.onMessage?(.state(.init(room: .connected, guests: [CallGuest(id: "guest-sam", name: "Sam")])))
        for (seq, data) in ["piece", ""].enumerated() {
            page.onMessage?(.piece(.init(kind: .full, guest: "guest-sam", take: name, part: 0, segment: 0, seq: seq, final: seq == 1, at: 1, data: Data(data.utf8))))
        }
        try await Task.sleep(for: .milliseconds(500))
        await model.call.settled()
        XCTAssertFalse(there(movie))
        let media = (try? FileManager.default.contentsOfDirectory(atPath: movie.deletingLastPathComponent().path)) ?? []
        XCTAssertFalse(media.contains { $0.hasPrefix(name) }, "\(media)")
        XCTAssertNil(model.call.coming(name))
        XCTAssertNil(model.problem)
    }

    /// Only when RECORDER_SHOTS names a folder. No window is on the screen.
    func testPictures() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        try room()
        model.nextTakeTitle = "Take 1"
        model.pretend((DeviceInfo(id: "camera", name: "Camera"), FormatInfo(id: "f", width: 1280, height: 720, fps: 30), DeviceInfo(id: "mic", name: "Mic")))
        try await take()
        for (name, size) in [("room-after-stop", CGSize(width: 1440, height: 900)), ("room-after-stop-smallest", Fit.smallest)] {
            try await StartShots.save(StartShots.window(model, size).environment(\.colorScheme, .dark), size, name, out)
        }
        model.studioTake = nil
        try await StartShots.save(StartShots.window(model, Fit.smallest).environment(\.colorScheme, .dark), Fit.smallest, "room-notice-put-away-smallest", out)
        try await StartShots.save(LastTake(model: model, library: model.library).frame(width: 205).padding(12).background(Color(white: 0.14)),
                                  nil, "last-take", out)
    }
}
