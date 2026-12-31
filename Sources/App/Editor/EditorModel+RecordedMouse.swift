import CoreMedia
import Document
import Render

extension EditorModel {
    /// Older takes keep their existing monitor options.
    var hasRecordedMouse: Bool {
        laid.contains { part in
            part.media.scenes?.pointerHistory?.contains { change in
                change.at.isFinite && change.at >= 0 && change.at < part.length
                    && change.screen.map { part.media.screenSources.contains(.screen($0)) } == true
            } == true
        }
    }

    /// Change the picture only where a mouse target was recorded and its source still has video.
    func followRecordedMouse() {
        guard hasRecordedMouse else { return }
        let kept = timeline.kept(in: length)
        var changed: [String: [SceneFile.Change]] = [:]
        for part in laid {
            let media = part.media
            guard let history = media.scenes?.pointerHistory, !history.isEmpty else { continue }
            let length = part.length
            let visible = kept.compactMap { range -> Timeline.Range? in
                let start = max(0, range.start - part.offset), end = min(length, range.end - part.offset)
                return start < end ? .init(start: start, end: end) : nil
            }
            let before = media.layouts(timeline)
            let next = Self.mouseLayouts(before, history: history, media: media, has: cards(media), kept: visible, length: length)
            if next != before.changes { changed[media.movie.lastPathComponent] = next }
        }
        guard !changed.isEmpty else { return }
        pause()
        endNudge()
        selection = nil
        change("Follow Recorded Mouse") { edit in
            for (file, changes) in changed {
                relayout(&edit, file) { $0.changes = changes }
            }
        }
    }

    private static func mouseLayouts(_ plan: SceneFile, history: [SceneFile.PointerChange], media: EditMedia,
                                     has: [CardSource], kept: [Timeline.Range], length: Double) -> [SceneFile.Change] {
        guard !kept.isEmpty else { return plan.changes }
        let pointer = history.filter { $0.at.isFinite && $0.at >= 0 && $0.at < length }.sorted { $0.at < $1.at }
        let original = plan.changes.sorted { $0.at < $1.at }
        guard !pointer.isEmpty else { return plan.changes }

        var boundaries = Set([0.0, length] + original.map(\.at) + pointer.map(\.at) + kept.flatMap { [$0.start, $0.end] })
        let screens = Set(media.screenSources.compactMap(\.screenNumber))
        for n in screens.intersection(pointer.compactMap(\.screen)) {
            for file in media.files(of: n).compactMap({ $0 }) {
                boundaries.insert(file.range.start.seconds)
                boundaries.insert(file.range.end.seconds)
            }
        }

        var out: [SceneFile.Change] = []
        var cursor = 0, layout = 0, range = 0
        var madeChange = false
        for at in boundaries.filter({ $0.isFinite && $0 >= 0 && $0 < length }).sorted() {
            while cursor + 1 < pointer.count, pointer[cursor + 1].at <= at { cursor += 1 }
            while layout + 1 < original.count, original[layout + 1].at <= at { layout += 1 }
            while range + 1 < kept.count, kept[range].end <= at { range += 1 }
            let old = original.indices.contains(layout) ? original[layout] : .init(at: 0, scene: SceneLayout())
            var next = SceneFile.Change(at: at, scene: old.scene, starts: old.at == at ? old.starts : nil, presenter: old.presenter)
            if kept[range].contains(at), pointer[cursor].at <= at, let n = pointer[cursor].screen, screens.contains(n),
               let video = media.file(of: n, in: old.scene), video.range.containsTime(EditMedia.time(at)) {
                next.scene = layoutFollowing(.screen(n), in: old.scene, has: has, frame: plan.frame)
                if next.scene != old.scene { madeChange = true }
            }
            if old.at == at || out.last?.scene != next.scene || out.last?.presenter != next.presenter { out.append(next) }
        }
        guard madeChange else { return plan.changes }
        return out + original.filter { $0.at >= length }
    }

    private static func layoutFollowing(_ source: CardSource, in scene: SceneLayout, has: [CardSource], frame: FrameShape) -> SceneLayout {
        let visible = scene.shownCards.filter(\.isScreen)
        if visible == [source] { return scene }
        if scene.arrangement != nil, let first = visible.first {
            let hold = visible.contains(source) ? source : first
            let one = visible.filter { $0 != hold }.reduce(scene) { $0.hiding($1, has: has, frame) }
            var next = hold == source ? one : one.turned(to: source)
            if next.arrangement != .monitors { next.monitorSplit = nil }
            return next
        }

        let people = scene.shownCards.filter { !$0.isScreen }
        let all = scene.arranged(people.isEmpty ? .solo : .round, has: has, main: source, frame)
        return all.shownCards.filter { !$0.isScreen && !people.contains($0) }.reduce(all) { $0.hiding($1, has: has, frame) }
    }
}
