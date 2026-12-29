import Foundation

/// The rows of the timeline, one for each person and each screen: where it shows, where it is hidden and where there is no recording of it.
/// `layout` is what the Layout row says at every moment, in the take's time and in order, also where only the first camera shows.
/// `recorded` is where there is a picture of each item. Worked out from what is saved already: nothing new is kept.
package enum ItemRows {
    package enum State: Equatable {
        /// In the video.
        case shown
        /// Recorded, and doesn't show.
        case hidden
        /// Nothing of it was recorded there.
        case none
    }

    package struct Stretch: Equatable {
        package var range: Timeline.Range
        package var state: State

        package init(range: Timeline.Range, state: State) {
            self.range = range
            self.state = state
        }
    }

    /// What a click on an empty stretch does.
    package enum Move: Equatable {
        /// A screen takes the place of the one that shows.
        case switchTo
        /// A screen is added.
        case show
        /// A person is added.
        case add
    }

    package struct Offer: Equatable {
        package var move: Move
        /// All that changes: the stretch of the layout there, as far as the item was recorded.
        package var range: Timeline.Range

        package init(move: Move, range: Timeline.Range) {
            self.move = move
            self.range = range
        }
    }

    private static let least = 0.001

    private static func there(_ item: CardSource, at t: Double, _ recorded: [CardSource: [Timeline.Range]]) -> Bool {
        recorded[item]?.contains { $0.contains(t) } == true
    }

    /// What is in the picture at `t`: the layout's cards that have a recording there. With none of them it is the first camera, as in the video.
    private static func showing(_ scene: SceneLayout, at t: Double, _ recorded: [CardSource: [Timeline.Range]]) -> [CardSource] {
        let shown = scene.shownCards.filter { there($0, at: t, recorded) }
        return shown.isEmpty && there(.me, at: t, recorded) ? [.me] : shown
    }

    /// Each item's stretches. Neighbours that are the same are one, so a bar goes over as many layouts as it shows in.
    /// `breaks`: where a person split the layout, so bars break there, to hide one side alone.
    package static func rows(_ layout: [SceneFile.Shown], recorded: [CardSource: [Timeline.Range]], breaks: [Double] = []) -> [CardSource: [Stretch]] {
        let edges = recorded.values.flatMap { $0.flatMap { [$0.start, $0.end] } }.sorted()
        var out = recorded.mapValues { _ in [Stretch]() }
        for part in layout {
            var points = [part.range.start]
            for p in edges where p > points[points.count - 1] + least && p < part.range.end - least { points.append(p) }
            points.append(part.range.end)
            for (a, b) in zip(points, points.dropFirst()) where b - a > least {
                let mid = (a + b) / 2, seen = showing(part.scene, at: mid, recorded)
                for item in recorded.keys {
                    let state: State = !there(item, at: mid, recorded) ? .none : seen.contains(item) ? .shown : .hidden
                    if let last = out[item]?.last, last.state == state, abs(last.range.end - a) <= least, !breaks.contains(where: { abs($0 - a) <= least }) {
                        out[item]![out[item]!.count - 1].range.end = b
                    } else {
                        out[item]!.append(.init(range: .init(start: a, end: b), state: state))
                    }
                }
            }
        }
        return out
    }

    /// The bar of `item` at `t`. nil: it doesn't show there.
    package static func bar(_ item: CardSource, at t: Double, _ rows: [CardSource: [Stretch]]) -> Timeline.Range? {
        guard let all = rows[item], let hit = all.first(where: { $0.range.contains(t) }) ?? all.last.flatMap({ abs($0.range.end - t) <= least ? $0 : nil }), hit.state == .shown else { return nil }
        return hit.range
    }

    /// What a click on the empty stretch of `item` at `t` does, and how far it goes. nil: it shows there, or there is no recording of it.
    /// `screens`: which items are screens. Only one screen fits most layouts, so another one takes its place.
    package static func offer(_ item: CardSource, at t: Double, layout: [SceneFile.Shown], recorded: [CardSource: [Timeline.Range]], screens: Set<CardSource>) -> Offer? {
        guard let part = layout.first(where: { $0.range.contains(t) }), !showing(part.scene, at: t, recorded).contains(item) else { return nil }
        // Stretches of recording that touch are one.
        var run: Timeline.Range?
        for r in (recorded[item] ?? []).sorted(by: { $0.start < $1.start }) {
            if let now = run, r.start <= now.end + least { run!.end = max(now.end, r.end) } else if run?.contains(t) == true { break } else { run = r }
        }
        guard let run, run.contains(t) else { return nil }
        let range = Timeline.Range(start: max(part.range.start, run.start), end: min(part.range.end, run.end))
        guard screens.contains(item) else { return .init(move: .add, range: range) }
        let several = part.scene.arrangement == .monitors || part.scene.arrangement == .staggered
        let one = part.scene.shownCards.filter(screens.contains).count == 1
        return .init(move: one && !several ? .switchTo : .show, range: range)
    }

    /// Whether hiding `item` during `r` does anything: somewhere in it, something else is left to fill the picture.
    package static func canHide(_ item: CardSource, in r: Timeline.Range, layout: [SceneFile.Shown], recorded: [CardSource: [Timeline.Range]]) -> Bool {
        layout.contains { part in
            let a = max(part.range.start, r.start), b = min(part.range.end, r.end)
            return b - a > least && hides(item, part.scene, during: .init(start: a, end: b), recorded: recorded)
        }
    }

    /// The same for one layout, while it plays. The last item there is stays.
    package static func hides(_ item: CardSource, _ scene: SceneLayout, during r: Timeline.Range, recorded: [CardSource: [Timeline.Range]]) -> Bool {
        scene.shows(item) && scene.shownCards.contains { other in
            other != item && recorded[other]?.contains { min($0.end, r.end) - max($0.start, r.start) > least } == true
        }
    }
}

extension SceneFile {
    /// Every layout that plays during `r`, in a recording `length` long, becomes what `body` makes of it. `body` also gets when it plays in `r`.
    package mutating func change(during r: Timeline.Range, in length: Double, _ body: (SceneLayout, Timeline.Range) -> SceneLayout) {
        if changes.isEmpty { changes = [.init(at: 0, scene: SceneLayout())] }
        changes.sort { $0.at < $1.at }
        for i in changes.indices {
            let from = i == 0 ? 0 : changes[i].at, to = i + 1 < changes.count ? changes[i + 1].at : length
            let a = max(from, r.start), b = min(to, r.end)
            if b - a > 0.001 { changes[i].scene = body(changes[i].scene, .init(start: a, end: b)) }
        }
    }

    /// A change at `t` with the layout that plays there, so what is before and after it can differ. The picture stays the same, and it isn't a split a person made.
    package mutating func cut(at t: Double, in length: Double) {
        guard t > 0.001, t < length - 0.001 else { return }
        let now = scene(at: t), mark = presenter(at: t)
        if changes.isEmpty { changes = [.init(at: 0, scene: now)] }
        // The first one already plays from the start.
        changes[0].at = 0
        guard !changes.contains(where: { abs($0.at - t) < 0.0001 }) else { return }
        changes.append(.init(at: t, scene: now, presenter: mark))
        changes.sort { $0.at < $1.at }
    }
}
