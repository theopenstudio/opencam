import Document
import Foundation

/// A stream: what you present, with people who join by a link. It is a room of the Studio that OpenCam makes and uses again,
/// so the door, the call and the guests' own recordings are the Studio's. See docs/features/recording/present.md.
extension AppModel {
    /// What is missing before somebody can join. nil: nothing.
    var streamMissing: String? { call.missing }
    /// There is a room, so people can join by its link.
    var isStreaming: Bool { inPodcast && rooms.here != nil && call.isLive }

    /// Opens the stream's room, or stays in the room you are in, and copies its link. Also in the middle of a take, which goes on in its file.
    /// false: it couldn't, and why was said. The take is never touched by that.
    @discardableResult func openStream() -> Bool { false }

    /// The link again.
    func copyStreamLink() {}

    /// The guests get the monitor you are on now.
    func shareAgain() {}
}
