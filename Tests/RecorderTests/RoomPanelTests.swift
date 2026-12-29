import AppKit
import SwiftUI
import XCTest
@testable import Call
@testable import Recorder

/// What the Side panel, the bar above the picture and the sidebar say about who is in a room. All of it made up.
@MainActor
final class RoomPanelTests: XCTestCase {
    private func member(_ name: String, invited: Bool = false, joined: Bool = false) -> CallRoom.Member {
        CallRoom.Member(id: name, email: "\(name.lowercased())@example.com", name: name, identities: ["guest-\(name)"], invited: invited ? Date() : nil, joined: joined ? Date() : nil)
    }

    func testHowSomebodyWhoIsNotHereStands() {
        XCTAssertEqual(RoomWords.stands(member("Sam", invited: true)).words, "Waiting for them")
        XCTAssertEqual(RoomWords.stands(member("Sam", invited: true, joined: true)).words, "Was here")
        XCTAssertEqual(RoomWords.stands(member("Sam", joined: true)).words, "Was here")
        XCTAssertEqual(RoomWords.stands(member("Sam")).words, "Not invited yet")
    }

    func testInvitedLeavesOutWhoIsInOrAtTheDoorAndPutsTheOnesWaitedForFirst() {
        let all = [member("Ann", joined: true), member("Bo"), member("Sam", invited: true), member("Kim", invited: true), member("In", invited: true), member("Door", invited: true)]
        let listed = RoomWords.invited(all, isIn: { $0.name == "In" }, atDoor: { $0.name == "Door" })
        XCTAssertEqual(listed.map(\.name), ["Sam", "Kim", "Bo", "Ann"])
    }

    func testTheCountHasYouInYourOwnRoomAndUnknownIsNothing() {
        XCTAssertEqual(RoomWords.inside(here: true, guests: 0, calls: false, reachable: false, heard: nil), 1)
        XCTAssertEqual(RoomWords.inside(here: true, guests: 2, calls: true, reachable: true, heard: 7), 3)
        XCTAssertEqual(RoomWords.inside(here: false, guests: 2, calls: true, reachable: true, heard: 1), 1, "Your guests are not in another room")
        XCTAssertEqual(RoomWords.inside(here: false, guests: 0, calls: true, reachable: false, heard: nil), 0)
        XCTAssertNil(RoomWords.inside(here: false, guests: 0, calls: true, reachable: true, heard: nil))
        XCTAssertNil(RoomWords.inside(here: false, guests: 0, calls: false, reachable: false, heard: nil))
    }

    func testWhatARoomsRowSays() {
        XCTAssertEqual(RoomWords.row("Room 1", here: true, waiting: 0, inside: 2), "Room 1, you are in it, 2 people")
        XCTAssertEqual(RoomWords.row("Stream", here: false, waiting: 1, inside: 0), "Stream, empty, 1 waiting")
        XCTAssertEqual(RoomWords.row("Test", here: false, waiting: 0, inside: nil), "Test")
        XCTAssertEqual(RoomWords.people(1), "1 person")
        XCTAssertEqual(RoomWords.rowTip(here: false), "Still open, so its link works. Click to go in, or close it.")
    }

    func testAHiddenPanelsButtonSaysWhoWaitsOrThatSomebodyWrote() {
        XCTAssertNil(RoomWords.atButton(waiting: [], unread: 0))
        XCTAssertEqual(RoomWords.atButton(waiting: ["Sam"], unread: 3), "Sam is waiting")
        XCTAssertEqual(RoomWords.atButton(waiting: [""], unread: 0), "Your guest is waiting")
        XCTAssertEqual(RoomWords.atButton(waiting: ["Sam", "Kim"], unread: 0), "2 are waiting")
        XCTAssertEqual(RoomWords.atButton(waiting: [], unread: 1), "1 new message")
        XCTAssertEqual(RoomWords.atButton(waiting: [], unread: 2), "2 new messages")
        XCTAssertEqual(RoomWords.initials("Sam Lee Park"), "SP")
        XCTAssertEqual(RoomWords.initials("kim"), "K")
        XCTAssertNil(RoomWords.initials(""))
    }

    // MARK: Pictures, when RECORDER_SHOTS names a folder

    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let d = UserDefaults.standard
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("panel-\(UUID().uuidString)"), root = folder.appendingPathComponent("takes")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Before the app is made, so it never reads anybody's own recordings.
        d.set(root.path, forKey: "recordingsFolder")
        let model = AppModel.shared, call = model.call, rooms = model.rooms
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let page = try XCTUnwrap(CallPage(files: folder)), before = (call.place, call.secret, call.hasSecret, call.ask, call.makePage, call.devices, call.isAdded), old = model.library.root
        let read = rooms.read, keys = [StudioPanel.tabKey, StudioPanel.hiddenKey, StudioPanel.widthKey, "studioBottom", Sidebar.foldedKey], was = keys.map { ($0, d.object(forKey: $0)) }
        call.isAdded = { true }
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        (call.secret, call.hasSecret, call.ask, call.makePage, call.devices) = ({ "hush" }, { true }, { _ in }, { _ in page }, { (nil, nil, "You") })
        // Every other room is empty, as far as the made-up server says.
        rooms.read = { _ in Data(#"{"rooms":[]}"#.utf8) }
        model.library.use(root)
        // The list is read again at once, as another test may have left the app with its own.
        rooms.reload()
        defer {
            rooms.leave(); rooms.watch(false); call.leave()
            (call.place, call.secret, call.hasSecret, call.ask, call.makePage, call.devices, call.isAdded) = before
            rooms.read = read
            model.library.use(old)
            d.removeObject(forKey: "recordingsFolder")
            for (key, value) in was { d.set(value, forKey: key) }
            model.room = .record
            try? FileManager.default.removeItem(at: folder)
        }
        model.room = .podcast
        for key in keys { d.removeObject(forKey: key) }

        func picture(_ view: some View, _ size: CGSize, _ name: String) async throws {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().environment(\.colorScheme, .dark).preferredColorScheme(.dark).foregroundStyle(.white))
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(600))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
        let back = Color(red: 0.05, green: 0.37, blue: 0.58)
        func panel(_ tab: String, _ name: String, width: Double = 340, height: Double = 800) async throws {
            d.set(tab, forKey: StudioPanel.tabKey)
            try await picture(StudioPanel(model: model, prompter: PrompterModel()).padding(8).background(back), CGSize(width: width + 16, height: height), name)
        }
        func window(_ name: String) async throws {
            for size in [Fit.smallest, CGSize(width: 1440, height: 900)] {
                let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
                let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
                XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, "\(size) \(name)")
                XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, "\(size) \(name)")
                try await picture(view, size, "\(name)-\(Int(size.width))")
            }
        }
        func sidebar(_ name: String, tight: Bool, tip: SideTip? = nil) async throws {
            let side = Sidebar(model: model, library: model.library, footage: model.footageRoom, jobs: model.jobs, content: model.content, tight: tight, tip: tip)
            try await picture(side.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(back), CGSize(width: tight ? 260 : 250, height: 620), name)
        }
        func state(_ guests: [CallGuest], _ waiting: [CallKnock] = []) {
            guests.forEach { call.admit($0.id, visit: "PA_2") }
            page.onMessage?(.ready(version: ToApp.version))
            page.onMessage?(.state(.init(room: .connected, guests: guests, waiting: waiting)))
        }
        func guest(_ id: String, _ name: String, mic: Bool = true) -> CallGuest { CallGuest(id: id, name: name, camera: true, mic: mic, canRecord: true, quality: "good", visit: "PA_2") }

        // Three rooms: one you are in, two that are still open and empty.
        let one = try rooms.create("Room 1"), stream = try rooms.create("Stream"), test = try rooms.create("Test")
        for id in [stream, test] { _ = rooms.roomLink(id) }
        rooms.enter(one)
        state([])
        for width in [340.0, 300, EditorColumns.least] { try await panel("people", "people-nobody-\(Int(width))", width: width) }

        let sam = try rooms.add(email: "sam@example.com", name: "Sam", to: one), lee = try rooms.add(email: "lee@example.com", name: "Lee Park", to: one)
        _ = try rooms.add(email: "kim@example.com", name: "Kim", to: one)
        _ = try rooms.add(email: "a.very.long.address.indeed@example.com", name: "", to: one)
        let knock = CallKnock(id: lee.guest, name: "Lee", proof: GuestEmail.proof("lee@example.com", guest: lee.guest), visit: "PA_9")
        state([guest(sam.guest, "Sam")], [knock])
        XCTAssertEqual(rooms.waiting.count, 1)
        await rooms.look()
        for width in [340.0, 300, EditorColumns.least] { try await panel("people", "people-some-\(Int(width))", width: width, height: 900) }

        call.chat.got("Can you hear me?", from: sam.guest, name: "Sam", only: false)
        _ = call.chat.say("Loud and clear", as: "You")
        try await panel("chat", "chat-340")
        try await panel("chat", "chat-300", width: 300, height: 560)
        try await panel("script", "script-340")
        try await panel("show", "show-340")
        try await panel("settings", "settings-340")

        // The whole window, with one guest.
        state([guest(sam.guest, "Sam")])
        d.set("people", forKey: StudioPanel.tabKey)
        await rooms.look()
        try await window("room")
        try await sidebar("sidebar", tight: false)
        try await sidebar("sidebar-folded", tight: true, tip: SideTip(name: "Studio", count: 2, y: 150, people: true))
        let rows = VStack(spacing: 2) {
            RoomRow(name: "Room 1", here: true, waiting: 0, inside: 2, go: {}, close: {})
            RoomRow(name: "Stream", here: false, waiting: 1, inside: 0, go: {}, close: {}, over: true)
            RoomRow(name: "A room with a very long name", here: false, waiting: 2, inside: 3, go: {}, close: {}, over: true)
            RoomRow(name: "Test", here: false, waiting: 0, inside: nil, go: {}, close: {})
        }
        try await picture(rows.padding(12).background(back), CGSize(width: 226, height: 150), "rows-hover")

        // Hidden, with somebody waiting: the button says so.
        d.set(true, forKey: StudioPanel.hiddenKey)
        state([guest(sam.guest, "Sam")], [knock])
        try await window("hidden-waiting")
        state([guest(sam.guest, "Sam")])
        try await window("hidden")
        d.set(false, forKey: StudioPanel.hiddenKey)

        // Eight people in.
        let names = ["Sam", "Kim", "Ann", "Bo", "Cal", "Dee", "Eli", "Maximiliana von Hohenberg"]
        let many = names.enumerated().map { n, name in guest(n == 0 ? sam.guest : "guest-\(n)", name, mic: n % 3 != 1) }
        state(many, [knock])
        for width in [340.0, 300, EditorColumns.least] { try await panel("people", "people-eight-\(Int(width))", width: width, height: 2000) }
    }
}
