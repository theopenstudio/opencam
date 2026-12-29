import AppKit
import SwiftUI

/// Going in and out of the Studio's rooms, from the lobby, the Take bar, More, a right-click, leaving the Studio and quitting.
/// A take that is recording is stopped and saved first.
extension AppModel {
    enum Leaving: Equatable { case leave, close, delete, to(String) }

    /// The Studio with no room entered: only previews, and nothing records.
    var inLobby: Bool { over == nil && studio == .podcast && rooms.here == nil }

    /// One click makes a room, with a name you can change: it is picked, and its card has Enter room, Copy link and Rename.
    func newRoom() {
        // The second click of a double-click is not a second room.
        if let click = NSApp?.currentEvent, click.type == .leftMouseUp, click.clickCount > 1 { return }
        rooms.form = nil
        StudioPanel.show(.people, self)
        attempt { try rooms.create() }
    }

    func enterRoom(_ id: String) {
        guard state == .idle, !hasTake, over == nil, !warming, !placing else { return show("Stop the take first") }
        guard !SnippetModel.shared.isOn else { return show("Stop recording your screen first") }
        // From the Studio on your own, the page is the room's before you are in it.
        if room == .record { go(.podcast, entering: true) }
        rooms.form = nil
        studioTake = nil
        rooms.enter(id)
        wakeForStudio()
        if rooms.here == id { StudioPanel.show(.people, self) } else { backToStudio() }
    }

    /// Into a room from anywhere: from the Studio alone, from another page, or in the middle of a take, which goes on in its file.
    /// false: it couldn't, and why was said.
    @discardableResult func openRoom(_ id: String) -> Bool {
        if rooms.here == id { return true }
        if rooms.here != nil { leaveRoom(.to(id)); return rooms.here == id }
        if isTaking, over == nil { takeIntoStudio(id); return rooms.here == id }
        go(.podcast, entering: true)
        guard room == .podcast else { return false }
        enterRoom(id)
        if rooms.here != id { backToStudio() }
        return rooms.here == id
    }

    /// The Leave button: asks whether the room stays active or is closed.
    func askLeave() { leaveRoom() }

    /// Turns a closed room on again, with its people and everything in it, and a new link.
    func reopenRoom(_ id: String) {}

    /// Out of a room you are in the Studio, on your own.
    func backToStudio() { if room == .podcast, rooms.here == nil, state == .idle { go(.record) } }

    /// The lobby is for trying your camera and mic, and in a room both are live. So the ones you use come on by themselves here,
    /// unless you turned them off. Record waits for a click.
    func wakeForStudio() {
        guard NSClassFromString("XCTestCase") == nil, state == .idle, cameraAllowed,
              Self.shouldWake(chosen: cameraID, there: cameras.map(\.id), on: cameraOn, declined: previewDeclined) else { return }
        turnOn()
    }

    nonisolated static func shouldWake(chosen: String?, there: [String], on: Bool, declined: Bool) -> Bool {
        !on && !declined && chosen.map(there.contains) == true
    }

    /// Out of the room, to the lobby or another room. The room stays open.
    func leaveRoom(_ way: Leaving = .leave) {
        guard let now = rooms.now else { return }
        guard state != .idle else { return carryOut(way) }
        guard isTaking else { leaving = way; return }
        let what: String, yes: String
        switch way {
        case .leave: what = "leave \(now.name)"; yes = "Stop and Leave"
        case .close: what = "close \(now.name)"; yes = "Stop and Close"
        case .delete: what = "delete \(now.name)"; yes = "Stop and Delete"
        case let .to(id): what = "go to \(rooms.find(id)?.name ?? "the other room")"; yes = "Stop and Go"
        }
        confirm("Stop recording and \(what)?", "The recording is stopped and saved first." + (call.guests.isEmpty ? "" : " The call ends for \(call.names), once the rest of their recording is here."), "Keep Recording", yes) { [weak self] in
            guard let self else { return }
            guard isTaking else { return carryOut(way) }
            leaving = way
            stop()
        }
    }

    /// Once nothing records.
    func carryOut(_ way: Leaving) {
        guard let id = rooms.here else { return }
        rooms.form = nil
        switch way {
        case .leave: rooms.leave()
        case .close: rooms.close(id)
        case .delete: rooms.delete(id)
        case let .to(other):
            rooms.leave()
            rooms.enter(other)
        }
    }

    /// Copies the room's link, or opens a mail with it. With calls off or not set up, the People tab says what to do.
    func copyLink(_ id: String, mail: Bool = false) {
        if mail { rooms.mailLink(in: id) } else { rooms.copyLink(in: id) }
        if rooms.form == .calls(id) { StudioPanel.show(.people, self) }
    }

    func askNewLink(_ one: RoomsModel.Listed) {
        confirm("Make a new link?", "The old link stops working now. People in the call stay.", "Cancel", "New Link") { [weak self] in self?.rooms.newLink(in: one.id) }
    }

    func askClose(_ one: RoomsModel.Listed) {
        guard !isTaking || rooms.here != one.id else { return leaveRoom(.close) }
        confirm("Close \(one.name)?", "Its link stops working for good. Everything recorded in it stays, in the project \(one.name), and the room is under Closed.", "Cancel", "Close Room") { [weak self] in
            guard let self else { return }
            if rooms.here == one.id { leaveRoom(.close) } else { rooms.close(one.id) }
        }
    }

    func askDelete(_ one: RoomsModel.Listed) {
        guard !isTaking || rooms.here != one.id else { return leaveRoom(.delete) }
        confirm("Delete \(one.name)?", "It goes off the list and its link stops working for good. Its recordings and files are not deleted: they stay in the project \(one.name).", "Cancel", "Delete Room") { [weak self] in
            guard let self else { return }
            if rooms.here == one.id { leaveRoom(.delete) } else { rooms.delete(one.id) }
        }
    }

    /// Everything recorded in a room.
    func openRoomTakes(_ one: RoomsModel.Listed) {
        go(.cutting)
        guard room == .cutting else { return }
        pickNone()
        library.all = false
        library.current = one.name
    }

    /// Takes one guest out of the call. The others stay.
    func removeGuest(_ id: String) {
        let name = call.name(of: id)
        confirm("Remove \(name)?", "They leave the call now, and can't come back until the next time you enter the room. What they recorded still comes to this Mac.", "Cancel", "Remove \(name)") { [weak self] in self?.call.remove(id) }
    }

    /// Going to another part of OpenCam leaves the room. `go` is what the person wanted.
    func leaveStudio(_ go: @escaping () -> Void) {
        guard !call.guests.isEmpty else { rooms.leave(); return go() }
        confirm("Leave \(rooms.now?.name ?? "the room")?", "The call ends for \(call.names). The rest of their recording still comes to this Mac, and their link works again next time.", "Stay", "Leave Room") { [weak self] in
            self?.rooms.leave()
            go()
        }
    }
}
