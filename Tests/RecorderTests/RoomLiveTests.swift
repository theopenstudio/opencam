import AppKit
import Foundation
import XCTest
@testable import Recorder
@testable import Call
@testable import Document

/// A room from start to end with nothing made up but the guest: OpenCam's own code and call page, a call server on this Mac, and the guest's page in Chrome.
/// Runs when ROOM_LIVE is set, with `livekit-server --dev --bind 127.0.0.1` and `node Web/test/serve.mjs` running. No camera or mic of this Mac, and no sound.
@MainActor final class RoomLiveTests: XCTestCase {
    private final class Guest {
        let process = Process(), input = Pipe(), output = Pipe()
        private var lines: AsyncLineSequence<FileHandle.AsyncBytes>.AsyncIterator

        init() throws {
            let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Web")
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["node", "test/room-guest.mjs"]
            process.currentDirectoryURL = web
            (process.standardInput, process.standardOutput) = (input, output)
            lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
            try process.run()
        }

        func ready() async throws { while let line = try await lines.next() { if line == "ready" { return } } }

        @discardableResult func say(_ line: String) async throws -> String {
            try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
            return try await lines.next() ?? "gone"
        }

        func quit() { try? input.fileHandleForWriting.write(contentsOf: Data("quit\n".utf8)); process.waitUntilExit() }
    }

    private func soon(_ what: String, _ check: () -> Bool) async throws {
        for _ in 0..<400 where !check() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(check(), what)
    }

    func testARoomFromInviteToClosed() async throws {
        guard ProcessInfo.processInfo.environment["ROOM_LIVE"] != nil else { throw XCTSkip("no ROOM_LIVE") }
        _ = NSApplication.shared
        let d = UserDefaults.standard, keys = ["project", "projectBeforeRoom", "recordingsFolder"], was = keys.map { d.object(forKey: $0) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("live-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { for (key, value) in zip(keys, was) { d.set(value, forKey: key) }; try? FileManager.default.removeItem(at: root) }
        let call = CallModel(), rooms = RoomsModel(call: call, library: TakeLibrary(root: root))
        call.place = { CallPlace(server: "ws://127.0.0.1:7880", key: "devkey", site: "http://127.0.0.1:4173") }
        (call.secret, call.hasSecret) = ({ "secret" }, { true })
        call.devices = { (nil, nil, "Ariel") }
        var problems: [String] = []
        (call.onProblem, rooms.onProblem) = ({ problems.append($0) }, { problems.append($0) })
        let id = try rooms.create("Sam's show"), sam = try rooms.add(email: "sam@example.com", name: "", to: id)
        let link = try XCTUnwrap(rooms.link(sam.guest, in: id))

        let guest = try Guest()
        defer { rooms.leave(); call.leave(); guest.quit() }
        try await guest.ready()
        func ok(_ line: String) async throws { let said = try await guest.say(line); XCTAssertTrue(said.hasPrefix("ok"), said) }
        var said = try await guest.say("open \(link)")
        XCTAssertEqual(said, "ok ")
        try await ok("ask someone@example.com")
        said = try await guest.say("problem")
        XCTAssertTrue(said.contains("for someone else"), said)
        try await ok("ask Sam@example.com")
        said = try await guest.say("waits")
        XCTAssertTrue(said.hasPrefix("ok "), said)

        // From the lobby: they show as waiting, and nothing of you goes anywhere.
        for _ in 0..<40 where rooms.others[id]?.waiting.isEmpty != false { await rooms.look(); try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertEqual(rooms.others[id]?.waiting.map(\.name), ["Sam"])
        XCTAssertFalse(call.isOn)

        // In a window, as in OpenCam: WebKit draws no video outside one. It is never shown.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        rooms.enter(id)
        try window.contentView?.addSubview(XCTUnwrap(call.page?.view))
        call.page?.view.frame = window.contentLayoutRect
        try await soon("They are at the door") { rooms.waiting.map(\.id) == [sam.guest] }
        try await soon("You see their camera") { rooms.faces[sam.guest] != nil }
        XCTAssertTrue(call.guests.isEmpty, "Not in before you say so")
        rooms.letIn(sam.guest, visit: rooms.waiting[0].visit)
        try await soon("They are in") { call.guests.map(\.id) == [sam.guest] }
        XCTAssertTrue(rooms.waiting.isEmpty)
        said = try await guest.say("inside")
        XCTAssertEqual(said, "ok yes")

        // The chat, both ways, one of them only for them.
        XCTAssertTrue(call.chat.say("Only for you", to: sam.guest, as: "Ariel"))
        said = try await guest.say("chat")
        XCTAssertTrue(said.contains("Only for you"), said)
        try await ok("write Hello back")
        try await soon("Their answer came") { call.chat.lines.contains { $0.text == "Hello back" } }

        // Back to the lobby: they are told, and the same link brings them to the door again.
        rooms.leave()
        said = try await guest.say("told")
        XCTAssertTrue(said.contains("left the room"), said)
        try await soon("The call is over") { !call.isOn }
        try await ok("open \(link)")
        try await ok("ask sam@example.com")
        said = try await guest.say("waits")
        XCTAssertTrue(said.hasPrefix("ok "), said)
        rooms.enter(id)
        try await soon("At the door again") { rooms.waiting.map(\.id) == [sam.guest] }
        XCTAssertEqual(call.chat.lines.map(\.text), ["Only for you", "Hello back"], "The room kept its chat")
        rooms.deny(sam.guest)
        said = try await guest.say("told")
        XCTAssertTrue(said.contains("let you in"), said)
        try await ok("again")
        try await ok("ask sam@example.com")
        try await ok("waits")
        try await soon("They asked again") { rooms.waiting.count == 1 }

        rooms.close(id)
        said = try await guest.say("told")
        XCTAssertEqual(said, "ok This room is closed")
        try await soon("The call is over") { !call.isOn }
        // Later, with the old link.
        try await ok("open \(link)")
        _ = try await guest.say("ask sam@example.com")
        for _ in 0..<3 { await rooms.look(); try await Task.sleep(for: .seconds(1)) }
        said = try await guest.say("told")
        XCTAssertEqual(said, "ok This room is closed")
        XCTAssertEqual(problems, [])
    }

    /// One link, sent to two people. Each is somebody of their own, waits without a trace in the call, and is recorded apart.
    func testOneLinkForTwo() async throws { try await oneLink(site: "http://127.0.0.1:4173") }

    private func oneLink(site: String) async throws {
        guard ProcessInfo.processInfo.environment["ROOM_LIVE"] != nil else { throw XCTSkip("no ROOM_LIVE") }
        _ = NSApplication.shared
        let d = UserDefaults.standard, keys = ["project", "projectBeforeRoom", "recordingsFolder"], was = keys.map { d.object(forKey: $0) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("live-" + UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { for (key, value) in zip(keys, was) { d.set(value, forKey: key) }; try? FileManager.default.removeItem(at: root) }
        let call = CallModel(), rooms = RoomsModel(call: call, library: TakeLibrary(root: root))
        call.place = { CallPlace(server: "ws://127.0.0.1:7880", key: "devkey", site: site) }
        (call.secret, call.hasSecret) = ({ "secret" }, { true })
        call.devices = { (nil, nil, "Ariel") }
        var problems: [String] = [], copied: [String] = []
        (call.onProblem, rooms.onProblem) = ({ problems.append($0) }, { problems.append($0) })
        rooms.copyText = { copied.append($0) }
        let id = try rooms.create("One link")
        rooms.copyLink(in: id)
        rooms.copyLink(in: id)
        let link = try XCTUnwrap(copied.first)
        XCTAssertEqual(copied, [link, link], "The same link every time")

        let one = try Guest(), two = try Guest()
        defer { rooms.leave(); call.leave(); one.quit(); two.quit() }
        func ok(_ guest: Guest, _ line: String, _ at: UInt = #line) async throws -> String { let said = try await guest.say(line); XCTAssertTrue(said.hasPrefix("ok"), said, line: at); return said }
        try await one.ready()
        try await two.ready()
        _ = try await ok(one, "open \(link)")
        _ = try await ok(one, "knock Sam")
        _ = try await ok(one, "waits")

        // From the lobby.
        for _ in 0..<40 where rooms.others[id]?.waiting.first?.name != "Sam" { await rooms.look(); try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertEqual(rooms.others[id]?.waiting.map(\.name), ["Sam"])

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        rooms.enter(id)
        try window.contentView?.addSubview(XCTUnwrap(call.page?.view))
        call.page?.view.frame = window.contentLayoutRect
        // The same name, and the same link, at the same time.
        _ = try await ok(two, "open \(link)")
        _ = try await ok(two, "knock Sam")
        try await soon("Both are at the door") { Set(rooms.waiting.map(\.id)).count == 2 }
        XCTAssertEqual(rooms.waiting.map(\.name), ["Sam", "Sam"])
        XCTAssertTrue(call.guests.isEmpty && call.state.waiting.isEmpty, "Nobody who waits is in the call's own room")
        try await soon("You see how they look") { rooms.waiting.allSatisfy { rooms.faces[$0.id] != nil } }

        let first = rooms.waiting[0], second = rooms.waiting[1]
        rooms.letIn(first.id, visit: first.visit)
        try await soon("The first is in") { call.guests.map(\.id) == [first.id] }
        XCTAssertEqual(rooms.waiting.map(\.id), [second.id], "The other one still waits")
        rooms.letIn(second.id, visit: second.visit)
        try await soon("Both are in") { Set(call.guests.map(\.id)) == [first.id, second.id] }
        for guest in [one, two] { let said = try await ok(guest, "inside"); XCTAssertEqual(said, "ok yes") }

        // Recorded apart.
        let movie = root.appendingPathComponent("REC_20261225_030303.mov")
        try Data("x".utf8).write(to: movie)
        call.takeStarted("REC_20261225_030303", movie: movie)
        call.partStarted("REC_20261225_030303", at: 0)
        func pieces(_ guest: String, _ ext: String) -> Int {
            let at = GuestStore.root(for: movie).appendingPathComponent("REC_20261225_030303/\(guest)/full")
            return (FileManager.default.enumerator(at: at, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { $0.pathExtension == ext }.count
        }
        try await soon("Both send their own recording") { pieces(first.id, "part") >= 3 && pieces(second.id, "part") >= 3 }

        // A reload: the same guest, at the door again, and still recorded with the other one once let in.
        _ = try await ok(one, "reload")
        _ = try await ok(one, "knock Sam")
        _ = try await ok(one, "waits")
        try await soon("The one who reloaded waits") { rooms.waiting.count == 1 }
        let back = rooms.waiting[0]
        XCTAssertTrue([first.id, second.id].contains(back.id), "The same guest as before")
        XCTAssertFalse([first.visit, second.visit].contains(back.visit))
        XCTAssertTrue(rooms.isBack(back.id))
        rooms.letIn(back.id, visit: back.visit)
        try await soon("Both are in again") { Set(call.guests.map(\.id)) == [first.id, second.id] }
        let had = pieces(back.id, "part")
        try await soon("Their recording goes on") { pieces(back.id, "part") >= had + 2 }
        call.partEnded(at: 10)
        // Its movie is made up, so nothing can go into it.
        call.takeFinished("REC_20261225_030303", length: 10, thrown: true)
        try await soon("Everything came") { pieces(first.id, "end") >= 1 && pieces(second.id, "end") >= 1 && pieces(back.id, "end") >= 2 }

        // A new link: the old one is over, and nobody in the call notices.
        rooms.newLink(in: id)
        XCTAssertEqual(copied.count, 3)
        XCTAssertNotEqual(copied[2], link)
        XCTAssertEqual(Set(call.guests.map(\.id)), [first.id, second.id])
        rooms.call.remove(first.id)
        try await soon("One is out") { call.guests.map(\.id) == [second.id] }
        XCTAssertEqual(problems, [])
    }
}
