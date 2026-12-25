import AVFoundation
import Document
import Editing
import Render

/// Masks where the playhead is, on what they cover: see `Blur.parts`.
extension EditorModel {
    /// The layout at the playhead, and where everything is in any layout there. nil: something else plays there, and a mask is where it was put.
    private var maskStage: (now: SceneLayout, space: (SceneLayout) -> MaskSpace)? {
        guard let media, frameSize.width > 0, !inOtherPart, let s = layout(at: head.recorded) else { return nil }
        let t = head.recorded - s.offset, at = s.scene.source ?? 0, size = frameSize, others = otherSizes(at: head.recorded), flipped = timeline.flipped == true, room = cameraAtHead == 2 ? nil : media.room(timeline)
        let camera = media.cameraSize(timeline, file: s.media.movie.lastPathComponent, at: t, camera: cameraAtHead)
        let shared = s.media.screens.indices.contains(at) ? s.media.screens[at].flatMap { $0.range.containsTime(EditMedia.time(t)) ? $0.size : nil } : nil
        return (s.scene, { SceneCompositor.space($0, size: size, camera: camera, screen: shared, others: others, room: room, flipped: flipped) })
    }

    private func layoutThen(_ all: [SceneFile.Change]) -> SceneLayout { all.last { $0.at <= head.recorded + 0.0005 }?.scene ?? all.first?.scene ?? SceneLayout() }

    /// Where what a mask covers is now. nil: where the mask is. Empty: nothing of it shows here.
    func maskParts(_ b: Blur, in t: Timeline? = nil) -> [MaskPart]? {
        guard b.follows != nil, let media, let stage = maskStage else { return nil }
        let all = media.layouts(t ?? timeline, before: b)
        return b.parts(at: head.recorded, was: layoutThen(all), now: stage.now, all: all, space: stage.space)
    }

    /// The masks at the playhead, to draw.
    var masksNow: [(blur: Blur, parts: [MaskPart]?)] { timeline.hidden.filter { $0.covers(head.recorded) }.map { ($0, maskParts($0)) } }

    /// Before a mask that followed something is changed by hand: what is changed gets a mask of its own here, and the rest goes on following.
    /// `source`: which of the things it covers. The mask as it is then, with the same id.
    func ownMask(_ id: UUID, _ source: CardSource? = nil, in t: inout Timeline) {
        guard let media, let stage = maskStage, let b = t.blur(id), let parts = maskParts(b, in: t), let i = parts.firstIndex(where: { $0.source == source }) ?? parts.indices.first else { return }
        let part = parts[i], beside = parts.enumerated().filter { $0.offset != i && $0.element.source == part.source }.map(\.element)
        let now = head.recorded, all = media.layouts(t, before: b)
        var here = b
        here.follows = nil
        let edges = (all + media.layouts(t, before: here)).map(\.at)
        let within = Timeline.Range(start: edges.filter { $0 <= now + 0.0005 }.max() ?? 0, end: edges.filter { $0 > now + 0.0005 }.min() ?? length)
        t.ownMask(id, part, beside: beside, within: within, left: b.coversMore(than: part, at: now, was: layoutThen(all), all: all, space: stage.space))
    }

    func setMaskMoves(_ id: UUID, _ on: Bool, at t: Double) {
        change("Change Masking") {
            ownMask(id, in: &$0)
            $0.changeBlur(id) { $0.setMoves(on, at: t) }
        }
    }

    /// The camera's masks for a copy of its whole picture, as fractions of that picture. Also what is hidden behind the screen now.
    /// `keep`: the part of the camera's picture the copy has, of a picture of `camera`.
    func cameraMasks(_ keep: CGRect, of camera: CGSize) -> [(blur: Blur, parts: [MaskPart]?)] {
        guard let media, let stage = maskStage else { return [] }
        return timeline.hidden.filter { $0.follows != nil && $0.covers(head.recorded) }.compactMap { b in
            // As if only you were there.
            let all = media.layouts(timeline, before: b), only = SceneLayout(), space = stage.space(only)
            guard let me = space.places.first(where: { $0.source == .me })?.picture, me.width > 0, keep.width > 0 else { return nil }
            let parts = b.parts(at: head.recorded, was: layoutThen(all), now: only, all: all, clipped: false, space: stage.space)?.filter { $0.source == .me }
                ?? [b.whole(at: head.recorded)]
            let kx = me.width / camera.width, ky = me.height / camera.height
            let part = CGRect(x: me.minX + keep.minX * kx, y: me.minY + keep.minY * ky, width: keep.width * kx, height: keep.height * ky)
            return (b, parts.map { $0.within(CGRect(x: part.minX / space.size.width, y: part.minY / space.size.height, width: part.width / space.size.width, height: part.height / space.size.height)) })
        }
    }
}
