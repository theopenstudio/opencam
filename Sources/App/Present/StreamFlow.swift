import Document
import Foundation

/// Presenting with people in it: what you present, seen by whoever is in your room. The door, the call and the guests' own
/// recordings are the Studio's rooms. See docs/features/recording/podcast.md.
extension AppModel {
    /// What is missing before somebody can join. nil: nothing.
    var streamMissing: String? { call.missing }
    /// There is a room, so people can join by its link.
    var isStreaming: Bool { inPodcast && rooms.here != nil && call.isLive }

    /// Opens a new room, or stays in the one you are in, and copies its link (`copies`). Also in the middle of a take, which goes on in its file.
    /// false: it couldn't, and why was said. The take is never touched by that.
    @discardableResult func openStream(copies: Bool = true) -> Bool {
        // All of it is looked at before anything changes.
        if let why = streamMissing ?? streamBlocked {
            problem = why
            return false
        }
        if rooms.here != nil { return !copies || copyRoomLink() }
        let id: String
        // The same default as the invitation card. Named rooms require an explicit choice.
        rooms.reload()
        do { id = try rooms.openStudioRoom() } catch {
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

    /// What else is in the way of opening a room. The card says it.
    var streamBlocked: String? {
        if SnippetModel.shared.isOn { return "OpenCam is recording your screen. Stop that first, then open the room." }
        if over != nil { return "You're recording into a take. Finish that first, then open the room." }
        if placing || state == .finishing || hasTake && !isTaking { return "Your last take is still being saved. Try again in a moment." }
        if warming { return "The camera is still starting. Try again in a moment." }
        if rooms.here == nil, asked != nil { return "Answer the question on screen first, then open the room." }
        if rooms.here == nil, !(AppRoom.podcast.content.map(content.shows) ?? true) { return "The Studio is turned off. Turn it on, then open the room." }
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
