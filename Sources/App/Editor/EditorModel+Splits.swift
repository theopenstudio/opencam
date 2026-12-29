import Document
import Editing
import Foundation

/// C, S and the Split button split everything under the playhead. A right-click splits one thing. Each is one undo step, and none changes the video.
extension EditorModel {
    /// Everything the playhead is in: the picture and voice together, the View row, and every layer, mask and note.
    func split() {
        var new: UUID?
        let spot = spot, t = head.time, at = head.recorded, pieces = pieces, view = canSplitScreen ? layout(at: at) : nil
        change("Split") { edit in
            if let spot { new = edit.splitPart(spot.id, at: spot.seconds) } else { edit.splitBoth(at: t, in: clips) }
            if let view { relayout(&edit, view.media.movie.lastPathComponent) { $0.split(at: at - view.offset, in: view.length) } }
            edit.splitOverlays(at: at, pieces: pieces, times: captionTimes)
        }
        if let new { show(part: new) } else if spot == nil { select(at: t) }
    }

    /// Whether C would do anything at `v`, in the timeline's time.
    func canSplitEverything(at v: Double) -> Bool {
        if canSplitPart(at: v) { return true }
        let t = recorded(at: v)
        if canSplitScreen(at: t) { return true }
        var new = timeline
        new.splitBoth(at: t, in: clips)
        new.splitOverlays(at: t, pieces: pieces, times: captionTimes)
        return new != timeline
    }

    /// Whether `v` is far enough inside a part that was put in to split it.
    func canSplitPart(at v: Double) -> Bool {
        sections.contains { if case .part = $0.section { v > $0.view + Timeline.shortest && v < $0.end - Timeline.shortest } else { false } }
    }

    /// Only the part that was put in where the playhead is. Its picture and voice are one.
    func splitPartHere() {
        guard let spot else { return }
        var new: UUID?
        change("Split") { new = $0.splitPart(spot.id, at: spot.seconds) }
        if let new { show(part: new) }
    }

    // MARK: The Picture and Voice rows

    /// A stretch of one of them, in the timeline's time and the recording's. `own`: a split of that row alone made it.
    struct RowStretch: Equatable {
        var view: Double, length: Double
        var range: Timeline.Range
        var own: Bool
    }

    /// Also in the parts of this take that were moved or copied. Other footage that was put in has its picture and voice as one.
    func rowStretches(_ track: Timeline.Track) -> [RowStretch] {
        let splits = timeline.splits(of: track), axis = axis
        func divided(_ r: Timeline.Range, _ view: (Double) -> Double) -> [RowStretch] {
            let inside = splits.filter { $0 > r.start + 0.001 && $0 < r.end - 0.001 }
            let edges = [r.start] + inside + [r.end]
            return zip(edges, edges.dropFirst()).map { a, b in .init(view: view(a), length: view(b) - view(a), range: .init(start: a, end: b), own: !inside.isEmpty) }
        }
        return sections.flatMap { block -> [RowStretch] in
            switch block.section {
            case let .clip(r): return divided(r) { block.view + axis.view($0) - axis.view(r.start) }
            case let .part(id):
                guard let fill = timeline.cuts.first(where: { $0.id == id })?.fill, fill.isHere else { return [] }
                var from = block.view
                return fill.parts.flatMap { part -> [RowStretch] in
                    let at = from
                    from += part.length
                    return divided(part) { at + $0 - part.start }
                }
            }
        }
    }

    /// The stretch of one row at `v`, in the timeline's time. nil: the whole part is one there.
    func rowStretch(_ track: Timeline.Track, at v: Double) -> Timeline.Range? {
        rowStretches(track).first { $0.own && v >= $0.view && v < $0.view + $0.length }?.range
    }

    /// What Hide Picture and Silence Voice are for at `v`: the stretch there, what is hidden or silent there already, or the whole part.
    func offStretch(_ track: Timeline.Track, at v: Double, in s: Timeline.Section) -> Timeline.Range? {
        if let r = rowStretch(track, at: v) { return r }
        let t = recorded(at: v), off = Timeline.merged(track == .voice ? timeline.quiet : timeline.dark ?? [], in: length)
        if let r = off.first(where: { $0.contains(t) }) { return r }
        if case let .clip(r) = s { return r }
        return nil
    }

    func canSplitRow(_ track: Timeline.Track) -> Bool { !inOtherPart && canSplitRow(track, at: head.recorded) }
    func canSplitRow(_ track: Timeline.Track, at t: Double) -> Bool { timeline.canSplit(track, at: t, in: rowStretches(track).map(\.range)) }

    /// Only the voice, or only the picture, at the playhead. The second half is selected.
    func splitRow(_ track: Timeline.Track) {
        guard canSplitRow(track) else { return }
        let t = head.recorded, bounds = rowStretches(track).map(\.range)
        change(track == .voice ? "Split Voice" : "Split Picture") { $0.split(track, at: t, in: bounds) }
        if let r = rowStretches(track).first(where: { abs($0.range.start - t) < 0.001 })?.range { selection = track == .voice ? .voice(r) : .picture(r) }
    }

    /// Whether there is a split of that row where this stretch starts, to take away.
    func canJoinRow(_ track: Timeline.Track, _ r: Timeline.Range) -> Bool { timeline.splits(of: track).contains { abs($0 - r.start) < 0.001 } }

    func joinRow(_ track: Timeline.Track, _ r: Timeline.Range) {
        guard canJoinRow(track, r) else { return }
        change("Join") { $0.join(track, r, in: length) }
    }

    private func covered(_ r: Timeline.Range, by all: [Timeline.Range]) -> Bool { Timeline.merged(all, in: length).contains { $0.start <= r.start && $0.end >= r.end } }
    func isSilent(_ r: Timeline.Range) -> Bool { covered(r, by: timeline.quiet) }
    func isPictureHidden(_ r: Timeline.Range) -> Bool { covered(r, by: timeline.dark ?? []) }

    /// Black where the picture was, with the voice and the layers as they were. Again brings it back.
    func togglePictureHidden(_ r: Timeline.Range) {
        change(isPictureHidden(r) ? "Bring Picture Back" : "Hide Picture") { $0.toggleDark(r, in: length) }
    }

    // MARK: One layer, mask or note

    func canSplitLayer(_ id: String, at t: Double) -> Bool { timeline.canSplitLayer(id, at: t, times: captionTimes) }

    func splitLayer(_ id: String, at t: Double) {
        var new: String?
        let pieces = pieces
        change("Split") { new = $0.splitLayer(id, at: t, pieces: pieces, times: captionTimes) }
        if let new { selection = .layer(new) }
    }

    func canSplitBlur(_ id: UUID, at t: Double) -> Bool { timeline.canSplitBlur(id, at: t) }

    func splitBlur(_ id: UUID, at t: Double) {
        var new: UUID?
        change("Split") { new = $0.splitBlur(id, at: t) }
        if let new { selection = .blur(new) }
    }

    func canSplitNote(_ id: UUID, at t: Double) -> Bool { timeline.canSplitNote(id, at: t) }

    func splitNote(_ id: UUID, at t: Double) {
        var new: UUID?
        change("Split") { new = $0.splitNote(id, at: t) }
        if let new { selection = .note(new) }
    }
}
