import CoreGraphics
import Document
import Foundation
import Render

/// A room the take sits in. Only `timeline.room` is saved: which room, and the time of the frame its light is matched to. The room itself is in its own folder.
extension EditorModel {
    /// The saved room `timeline.room` names, as it was when it was put on or made ready: read from memory, never the disk, so a view may ask often.
    /// nil while it is still being looked for, or if its folder is gone. A folder that goes away while the take is open is only noticed when the take opens again:
    /// until then the room keeps drawing from what is in memory.
    var room: Rooms.Saved? { timeline.room.flatMap { roomsSeen[$0.id] ?? nil } }

    /// `timeline.room` names a room whose folder was gone when it was looked for, or whose picture can't be read. The take plays as it would without one.
    var roomMissing: Bool {
        guard let id = timeline.room?.id, let seen = roomsSeen[id] else { return false }
        return seen == nil
    }

    /// Puts a room on the take, or takes it off with nil. One undo step. The light is matched to camera 1 at `at` (recording seconds): for a room just made,
    /// the moment it was made from; for a saved room picked from the tiles, nil, the playhead.
    /// A room put on a take with blurs gives a new frame, so the person is told to check them.
    func setRoom(_ saved: Rooms.Saved?, at: Double? = nil) {
        let new = saved.map { Timeline.RoomRef(id: $0.id, name: $0.room.name, at: at ?? head.recorded) }
        if let saved { roomsSeen[saved.id] = .some(saved) }
        let before = timeline.room, shown = room != nil
        change("Frame expansion") { $0.room = new }
        let putOn = before == nil && timeline.room != nil, takenOff = shown && timeline.room == nil
        if putOn || takenOff { warnBlurs() }
    }

    static let blursMoved = "New frame. Check that your blurs still cover things."

    /// The frame changed, so the blurs may no longer cover what they hid. Said only when there are blurs.
    func warnBlurs() {
        if !timeline.hidden.isEmpty { tell(Self.blursMoved) }
    }

    /// A shape from the Frame menu. A room on the take comes off in the same undo step.
    func pickFrame(_ new: FrameShape) {
        let changed = new != frame || room != nil
        change("Frame") {
            $0.frame = new
            $0.room = nil
        }
        if changed { warnBlurs() }
    }

    /// A saved room was renamed in the Room panel: what this take knows of it takes the new name. Not a step to undo, and the picture stays as it is.
    func roomRenamed(_ room: Room) {
        guard case let .some(.some(saved)) = roomsSeen[room.id] else { return }
        var renamed = saved
        renamed.room = room
        roomsSeen[room.id] = .some(renamed)
    }

    /// A saved room went to the Trash from the Room panel. If this take uses it, it plays without it from now, as a take whose room is gone. Not a step to undo.
    func roomGone(_ id: UUID) {
        guard roomsSeen[id] != nil || timeline.room?.id == id else { return }
        let shown = room?.id == id
        roomsSeen.updateValue(nil, forKey: id)
        if timeline.room?.id == id { useRoom(nil) }
        if shown { warnBlurs() }
    }

    /// Starts `prepareRoom`, kept in `roomTask` so an export can wait for it.
    func prepareRoomSoon() {
        roomRun &+= 1
        let run = roomRun
        roomTask = Task { [weak self] in
            await self?.prepareRoom()
            if self?.roomRun == run { self?.roomTask = nil }
        }
    }

    /// Returns once no room is being made ready, so what is exported has the room `timeline.room` names (or none, if it is gone or can't be read).
    func roomReady() async {
        while let task = roomTask { await task.value }
    }

    /// Makes the room ready to draw: its pictures matched to the take's camera-1 frame at `timeline.room.at`. Runs after the take opens and whenever `timeline.room` changes.
    /// A room that is gone, a room whose picture can't be read, or a room taken off, leaves the take as it plays without one; the first two are said in the Room tab.
    func prepareRoom() async {
        guard let media, !closed else { return }
        let ref = timeline.room
        let found = await Task.detached { ref.flatMap { Rooms.find($0.id) } }.value
        guard !closed, timeline.room == ref else { return }
        if let ref { roomsSeen[ref.id] = .some(found) }
        guard let ref, let found else {
            if media.room != nil { useRoom(nil) }
            return
        }
        let look = await Self.roomLook(found, media, timeline)
        // The room may have changed while this was made: only the one named now is used.
        guard !closed, timeline.room == ref else { return }
        // Its picture can't be read: as a room that is gone.
        if look == nil { roomsSeen[ref.id] = .some(nil) }
        useRoom(look)
    }

    /// `saved`, the room `t` names, made ready for `media`: matched to camera 1 at `t.room.at`, as recorded. nil: no room, or its pictures can't be read.
    /// Also used when a take is exported without being open.
    nonisolated static func roomLook(_ saved: Rooms.Saved, _ media: EditMedia, _ t: Timeline) async -> RoomLook? {
        guard let ref = t.room else { return nil }
        let take = await media.cameraFrame(t, at: ref.at, camera: 1, maxWidth: 640)
        return await Task.detached { RoomLook.make(saved, take: take) }.value
    }

    /// Whether the take is framed as the room's reference frame was: compares their edges, camera 1 at the playhead.
    /// A frame that can't be measured (plain edges, or a picture that can't be read) counts as fitting: the room is applied and nothing is said.
    /// A vertical take (Frame: vertical) gets a vertical expansion, any other take a horizontal one: a room of the other shape doesn't fit, whatever the camera's edges say.
    func roomFits(_ saved: Rooms.Saved) async -> Bool {
        guard saved.room.isTall == roomTall else { return false }
        guard let media, var take = await media.cameraFrame(timeline, at: head.recorded, camera: 1, maxWidth: 640) else { return true }
        // A vertical expansion's reference is the camera cut in, so the take is cut in the same way.
        if saved.room.isTall { take = RoomCanvas.tallFrame(take, size: saved.room.size) }
        let reference = saved.reference, still = take
        return await Task.detached { Rooms.image(reference).flatMap { RoomCanvas.fits(reference: $0, take: still) } ?? true }.value
    }

    /// The take is framed vertical (Frame: vertical): a new expansion is made vertical too, 9:16, with the camera cut in from its sides (`RoomSize.tallShape`) across its width.
    var roomTall: Bool { frame == .tall }

    /// Camera 1 at the playhead, as it was recorded: no color, no blur, no layout. Up to 3840 wide. The frame a room is made from.
    func cameraStill() async -> CGImage? {
        await media?.cameraFrame(timeline, at: head.recorded, camera: 1, maxWidth: 3840)
    }

    /// What a room is made from, at the playhead: `real`, camera 1 as recorded, which stays on the Mac in the room's files;
    /// `sent`, the copy that goes to KIE, with the take's blurs at that moment drawn on it where they cover the camera; and `at`, the recording time, for the light.
    /// Inside a room, blurs are already fractions of the camera's own picture. Otherwise they are fractions of the shown frame, so each is moved onto the camera as the layout places it there.
    /// For a vertical expansion (`roomTall`), `real` and `sent` are the camera cut in from its sides to what `size` keeps, and the blurs are fractions of that part.
    func roomFrame(size: RoomSize = .medium) async -> (real: CGImage, sent: CGImage, at: Double, tall: Bool)? {
        guard let media else { return nil }
        let at = head.recorded, tall = roomTall
        // One that follows what it covers is put on your face wherever that is, also when it's hidden or behind the screen here.
        let shape = cameraShapeAtHead, following = cameraMasks(tall ? RoomCanvas.tallCrop(camera: shape, size: size) : CGRect(origin: .zero, size: shape), of: shape), done = Set(following.map(\.blur.id))
        var blurs = timeline.hidden.filter { !done.contains($0.id) }
        if !blursInRoom {
            let frame = media.frameSize(timeline, room: false)
            var camera = cameraPlace(in: frame, camera: shape)
            if tall {
                // The part kept, where it lies in the shown frame.
                let keep = RoomCanvas.tallCrop(camera: shape, size: size)
                camera = CGRect(x: camera.minX + keep.minX / shape.width * camera.width, y: camera.minY + keep.minY / shape.height * camera.height,
                                width: keep.width / shape.width * camera.width, height: keep.height / shape.height * camera.height)
            }
            blurs = RoomCanvas.inCamera(blurs, camera: camera, frame: frame)
        }
        guard var real = await media.cameraFrame(timeline, at: at, camera: 1, maxWidth: 3840) else { return nil }
        if tall { real = RoomCanvas.tallFrame(real, size: size) }
        let still = real
        let sent = await Task.detached { RoomCanvas.withBlurs(still, blurs, following: following, at: at) }.value
        return (still, sent, at, tall)
    }
}
