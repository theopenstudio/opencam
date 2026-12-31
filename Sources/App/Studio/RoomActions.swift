import AppKit
import SwiftUI

/// Going in and out of the Studio's rooms, from the room's two buttons, a right-click, going to another page and quitting.
/// Each way out asks once. While a take is recorded the first answer is always that it goes on, and nothing ends it by itself.
extension AppModel {
    /// `closeThenTo`: close this one, and go into another.
    enum Leaving: Equatable { case leave, close, delete, to(String), closeThenTo(String) }

    /// The Studio with no room entered: only previews, and nothing records.
    var inLobby: Bool { over == nil && studio == .podcast && rooms.here == nil }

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
        if rooms.here == id { backToTake(); return true }
        if rooms.here != nil { leaveRoom(.to(id)); return rooms.here == id }
        backToTake()
        if isTaking, over == nil { takeIntoStudio(id); return rooms.here == id }
        go(.podcast, entering: true)
        guard room == .podcast else { return false }
        enterRoom(id)
        if rooms.here != id { backToStudio() }
        return rooms.here == id
    }

    /// The Leave button: asks whether the room stays active or is closed.
    func askLeave() { leaveRoom() }

    /// Turns a closed room on again, with its people and everything in it, and a new link, and goes into it.
    func reopenRoom(_ id: String) { if rooms.reopen(id) { openRoom(id) } }

    /// Out of a room you are in the Studio, on your own.
    func backToStudio() {
        if looking != nil { return stayHere() }
        if room == .podcast, rooms.here == nil, state == .idle { go(.record) }
    }

    /// In a room your camera and mic are live, so the ones you use come on by themselves, unless you turned them off.
    /// Record waits for a click.
    func wakeForStudio() {
        guard NSClassFromString("XCTestCase") == nil, state == .idle, cameraAllowed,
              Self.shouldWake(chosen: cameraID, there: cameras.map(\.id), on: cameraOn, declined: previewDeclined) else { return }
        turnOn()
    }

    nonisolated static func shouldWake(chosen: String?, there: [String], on: Bool, declined: Bool) -> Bool {
        !on && !declined && chosen.map(there.contains) == true
    }

    /// Out of the room, or into another. It asks first.
    func leaveRoom(_ way: Leaving = .leave) {
        guard let now = rooms.now else { return }
        switch way {
        case .close, .closeThenTo: askClose(now)
        case .delete: askDelete(now)
        case .leave where isTaking: askLeavingTake(now)
        case let .to(id) where isTaking:
            confirm("\(now.name) is recording", "You can be in one room at a time. Going to another one stops this recording and saves it." + callEnds, EndQuestion.keep, "Stop, Save and Go") { [weak self] in
                if self?.rooms.here == now.id { self?.getOut(.to(id)) }
            }
        case .leave: askLeaving(now) { [weak self] close in self?.getOut(close ? .close : .leave) }
        case let .to(id): askLeaving(now) { [weak self] close in self?.getOut(close ? .closeThenTo(id) : .to(id)) }
        }
    }

    private var callEnds: String { call.guests.isEmpty ? "" : " The call ends for \(call.names), once the rest of their recording is here." }

    /// Leave while it records: you go out, and the room, the call and the recording go on without you looking.
    private func askLeavingTake(_ now: RoomsModel.Listed) {
        choose("Leave \(now.name) while it records?", "Keep recording, and the room\(call.guests.isEmpty ? "" : ", the call") and the recording go on while you are elsewhere in OpenCam. Your camera and mic stay on. A bar at the top brings you back.",
               [EndQuestion.keep, "Stop and Save, Then Leave", "Stay"]) { [weak self] n in
            guard let self, rooms.here == now.id else { return }
            switch n {
            case 0: if isTaking { look(outside) } else { leaveRoom() }
            case 1: getOut(.leave)
            default: break
            }
        }
    }

    /// The one question on the way out. `then` is told whether the room is closed too. Stay does nothing.
    private func askLeaving(_ now: RoomsModel.Listed, then: @escaping (_ close: Bool) -> Void) {
        let text = [call.guests.isEmpty ? nil : "The call ends for \(call.names), once the rest of their recording is here.",
                    "Keep it active and its link goes on working. Close it and the link stops, nobody can come in, and everything recorded stays."]
        choose("Leave \(now.name)?", text.compactMap { $0 }.joined(separator: " "), ["Leave, keep it active", "Leave and close it", "Stay"]) { [weak self] n in
            // Somewhere else by now: the question was about this room.
            guard n < 2, let self, rooms.here == now.id else { return }
            // A recording began while this was asked, as when a guest came in. That is another question.
            guard !isTaking else { return leaveRoom() }
            then(n == 1)
        }
    }

    /// Out, with nothing more to ask. A take is stopped, and it is carried out once the take is saved.
    private func getOut(_ way: Leaving) {
        guard state != .idle else { return carryOut(way) }
        leaving = way
        end(.answered)
    }

    /// Once nothing records.
    func carryOut(_ way: Leaving) {
        guard let id = rooms.here else { return }
        rooms.form = nil
        switch way {
        case .to, .closeThenTo: backToTake()
        default: break
        }
        switch way {
        case .leave: rooms.leave()
        case .close: rooms.close(id)
        case .delete: rooms.delete(id)
        case let .to(other):
            rooms.leave()
            rooms.enter(other)
        case let .closeThenTo(other):
            rooms.close(id)
            rooms.enter(other)
        }
        backToStudio()
    }

    /// Copies the room's link, or opens the card that mails it (`mail`). With calls off or not set up, the People tab or
    /// the card says what to do.
    func copyLink(_ id: String, mail: Bool = false) {
        if mail { return invite.open(room: id) }
        rooms.copyLink(in: id)
        if rooms.form == .calls(id) { StudioPanel.show(.people, self) }
    }

    func askNewLink(_ one: RoomsModel.Listed) {
        confirm("Make a new link?", "The old link stops working now. People in the call stay.", "Cancel", "New Link") { [weak self] in self?.rooms.newLink(in: one.id) }
    }

    func askClose(_ one: RoomsModel.Listed) {
        if rooms.here == one.id, isTaking, let movie = liveMovie {
            choose("Close \(one.name)?", "This ends the room link. Earlier recordings stay in the project." + callEnds,
                   [EndQuestion.keep, "Stop, Save and Close Room", "Discard Recording and Close Room"]) { [weak self] answer in
                guard let self, rooms.here == one.id, liveMovie == movie, isTaking, leaving == nil, closingDiscard == nil else { return }
                if answer == 1 { getOut(.close) }
                if answer == 2 { confirmDiscardClose() }
            }
            return
        }
        askEnd(one, "Close \(one.name)?", "Its link stops, nobody can come in, and everything recorded stays, in the project \(one.name).", "Close Room", .close)
    }

    func discardSession() {
        guard ending?.why == .session, !inRoom else { return }
        keepRecording()
        confirmDiscardClose()
    }

    func finishDiscardClose(_ id: String?) {
        guard rooms.here == id, state == .idle, !hasTake else { return }
        if let id { rooms.close(id) }
        guard rooms.here == nil else { return }
        rooms.form = nil
        present.back()
        full.leave()
        backToTake()
        go(outside)
    }

    func askDelete(_ one: RoomsModel.Listed) {
        askEnd(one, "Delete \(one.name)?", "It goes off the list and its link stops for good. Its recordings and files are not deleted: they stay in the project \(one.name).", "Delete Room", .delete)
    }

    /// Closing or deleting, of any room: one question, with what it means for a take and a call that are on.
    private func askEnd(_ one: RoomsModel.Listed, _ title: String, _ text: String, _ yes: String, _ way: Leaving) {
        let here = rooms.here == one.id, taking = here && isTaking
        confirm(title, text + (taking ? " It is recording: that is stopped and saved first." : "") + (here ? callEnds : ""), taking ? EndQuestion.keep : "Cancel", taking ? "Stop, Save and \(yes)" : yes) { [weak self] in
            guard let self else { return }
            // A recording began while this was asked.
            if !taking, rooms.here == one.id, isTaking { return way == .close ? askClose(one) : askDelete(one) }
            if rooms.here == one.id { getOut(way) } else if way == .delete { rooms.delete(one.id) } else { rooms.close(one.id) }
        }
    }

    /// Everything recorded in a room.
    func openRoomTakes(_ one: RoomsModel.Listed) {
        go(.cutting)
        guard page == .cutting else { return }
        pickNone()
        library.all = false
        library.current = one.name
    }

    /// Takes one guest out of the call. The others stay.
    func removeGuest(_ id: String) {
        let name = call.name(of: id)
        confirm("Remove \(name)?", "They leave the call now, and can't come back until the next time you enter the room. What they recorded still comes to this Mac.", "Cancel", "Remove \(name)") { [weak self] in self?.call.remove(id) }
    }

    /// Going to another part of OpenCam leaves the room, with the same question. `go` is what the person wanted.
    func leaveStudio(_ go: @escaping () -> Void) {
        guard let now = rooms.now else { return go() }
        guard !isTaking else { return show("It records. End the recording first") }
        askLeaving(now) { [weak self] close in
            guard let self else { return }
            if close { rooms.close(now.id) } else { rooms.leave() }
            go()
        }
    }
}
