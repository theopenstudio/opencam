import Document
import Foundation

/// A stream: what you present, with people who join by a link. It is a room of the Studio that OpenCam makes and uses again,
/// so the door, the call and the guests' own recordings are the Studio's. See docs/features/recording/stream.md.
extension AppModel {
    /// What is missing before somebody can join. nil: nothing.
    var streamMissing: String? { call.missing }
    /// There is a room, so people can join by its link.
    var isStreaming: Bool { inPodcast && rooms.here != nil && call.isLive }

    /// Opens the stream's room, or stays in the room you are in, and copies its link, unless the invite did that already (`copies`). Also in the middle of a take, which goes on in its file.
    /// false: it couldn't, and why was said. The take is never touched by that.
    @discardableResult func openStream(copies: Bool = true) -> Bool {
        // All of it is looked at before anything changes.
        if let why = streamMissing ?? streamBlocked {
            problem = why
            return false
        }
        if rooms.here != nil { return !copies || copyRoomLink() }
        let id: String
        do { id = try rooms.streamRoom() } catch {
            problem = error.localizedDescription
            return false
        }
        if isTaking {
            takeIntoStudio(id)
        } else {
            go(.podcast, entering: true)
            guard room == .podcast else { return false }
            enterRoom(id)
            if rooms.here != id { backToStudio() }
        }
        guard rooms.here == id else { return false }
        return !copies || copyRoomLink()
    }

    /// The room a stream will be in, with its link, before anything starts: for the invite. You are not in it yet. nil: why was said.
    func streamInvite() -> (room: String, link: String)? {
        if let why = streamMissing ?? streamBlocked { problem = why; return nil }
        do {
            let id = try rooms.here ?? rooms.streamRoom()
            return rooms.roomLink(id).map { (id, $0) }
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    /// What else is in the way of a stream. The invite says it in its card.
    var streamBlocked: String? {
        if SnippetModel.shared.isOn { return "OpenCam is recording your screen. Stop that first, then stream." }
        if over != nil { return "You're recording into a take. Finish that first, then stream." }
        if placing || state == .finishing || hasTake && !isTaking { return "Your last take is still being saved. Try again in a moment." }
        if warming { return "The camera is still starting. Try again in a moment." }
        if rooms.here == nil, asked != nil { return "Answer the question on screen first, then stream." }
        if rooms.here == nil, !(AppRoom.podcast.content.map(content.shows) ?? true) { return "The Studio is turned off. Turn it on, then stream." }
        return nil
    }

    private func copyRoomLink() -> Bool {
        guard let id = rooms.here else { return false }
        return rooms.copyLink(in: id)
    }

    /// The link again.
    func copyStreamLink() {
        if let id = rooms.here { copyLink(id) }
    }

    /// The guests get the monitor you are on now.
    func shareAgain() { shareScreen(call.isOn) }
}
