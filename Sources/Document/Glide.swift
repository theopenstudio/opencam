import CoreGraphics
import Foundation

// Where everything is while one layout becomes the next, in a take with smooth moves.
// It only looks at the layouts and the places they give, so it works for any number of cards. Without smooth moves nothing here is used.

package struct Glide {
    /// How long a move takes, in seconds.
    package static let length = 0.4
    /// Changes closer than this, of the same layout, are somebody dragging. They play as they were made.
    private static let dragging = 0.15

    package enum Kind: Equatable {
        /// Another layout: everything moves there.
        case move
        /// The same layout, changed while it shows. It plays as it was made, and a move that is still going on ends there.
        case same
        /// Something was cut away here, or another recording starts: it's there at once.
        case cut
    }

    /// A layout, from when, and how it is come to.
    package struct Step: Equatable {
        package var at: Double, scene: SceneLayout, kind: Kind

        package init(at: Double, scene: SceneLayout, kind: Kind) { (self.at, self.scene, self.kind) = (at, scene, kind) }
    }

    /// A layout on the way, and how far everything has come to it from the ones before: 0 to 1, slow at both ends.
    package struct Stop {
        package var scene: SceneLayout, share: Double
        /// The last moment it was the newest one, or now.
        package var seen: Double
    }

    /// How each of `changes` is come to from the one before it. In time order. The first is a cut.
    package static func kinds(_ changes: [SceneFile.Change]) -> [Kind] {
        func core(_ s: SceneLayout) -> SceneLayout {
            var s = s
            // What the screen's file is, where the face is and how far the camera is zoomed are no moves.
            (s.crop, s.source, s.files, s.zoom, s.panX, s.panY) = (nil, nil, nil, nil, nil, nil)
            if let cards = s.cards { s.cards = cards.map { var c = $0; c.face = nil; return c } }
            return s
        }
        func loose(_ s: SceneLayout) -> SceneLayout {
            var s = s
            s.box = .init(x: 0, y: 0, width: 0)
            s.stack = s.stack.map { _ in .init() }
            return s
        }
        let all = changes.map { core($0.scene) }, dragged = all.indices.map { $0 > 0 && all[$0] != all[$0 - 1] && loose(all[$0]) == loose(all[$0 - 1]) }
        return all.indices.map { i in
            if i == 0 { return .cut }
            if all[i] == all[i - 1] { return .same }
            let before = dragged[i - 1] && changes[i].at - changes[i - 1].at < dragging, after = i + 1 < all.count && dragged[i + 1] && changes[i + 1].at - changes[i].at < dragging
            return dragged[i] && (before || after) ? .same : .move
        }
    }

    /// The layouts that share the picture at `t`: the one everything comes from, then each one after it. Only one: nothing moves. In time order, like `steps`.
    package static func stops(_ steps: [Step], at t: Double) -> [Stop] {
        var low = 0, high = steps.count
        while low < high {
            let mid = (low + high) / 2
            if steps[mid].at <= t + 0.0005 { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return [] }
        var first = low - 1
        while first > 0, steps[first].kind != .cut, steps[first].at > t - length { first -= 1 }
        var out = [Stop(scene: steps[first].scene, share: 1, seen: t)]
        for s in steps[first..<low].dropFirst() {
            let k = min(max((t - s.at) / length, 0), 1)
            if s.kind == .same {
                out[out.count - 1].scene = s.scene
            } else {
                out[out.count - 1].seen = s.at - 0.001
                out.append(Stop(scene: s.scene, share: k * k * (3 - 2 * k), seen: t))
            }
        }
        // The part of the screen there is now is the part to show, also in a layout from before.
        if let now = out.last?.scene { for i in out.indices { out[i].scene.files = now.files } }
        if let now = out.last?.scene, now.shows(.screen(0)) { for i in out.indices { (out[i].scene.crop, out[i].scene.source) = (now.crop, now.source) } }
        return out
    }

    /// When the move at `t` is over, before the next change. nil: nothing moves.
    package static func end(_ steps: [Step], at t: Double) -> Double? {
        guard stops(steps, at: t).count > 1, let last = steps.last(where: { $0.at <= t + 0.0005 && $0.kind == .move }) else { return nil }
        let end = last.at + length + 0.001
        return steps.contains { $0.at > t + 0.0005 && $0.at <= end && $0.kind != .same } ? nil : end
    }

    /// One that leaves in a move: from when, and until when a still of it is needed. It ends sooner if it comes back.
    package struct Left: Equatable { package var source: CardSource, at: Double, end: Double }

    package static func left(_ steps: [Step]) -> [Left] {
        steps.indices.dropFirst().filter { steps[$0].kind == .move }.flatMap { i in
            steps[i - 1].scene.shownCards.filter { !steps[i].scene.shows($0) }.map { source in
                let back = steps[i...].first { $0.scene.shows(source) }?.at ?? .infinity
                return Left(source: source, at: steps[i].at, end: min(steps[i].at + length + 0.05, back))
            }
        }
    }

    // MARK: Where everything is

    package struct Tile {
        package var place: SceneLayout.Place
        /// 0 to 1: how much of it shows, while it comes or goes.
        package var seen: Double
    }

    package struct Picture {
        package var tiles: [CardSource: Tile] = [:]
        /// Back to front. Two while something changes from behind to in front: one picture becomes the other.
        package var orders: [(order: [CardSource], share: Double)] = []
        /// How much of the color behind cards there is, over black.
        package var backdrop = 0.0

        /// The same as places, back to front, for the masks.
        package func places(_ order: [CardSource]) -> [SceneLayout.Place] { order.compactMap { tiles[$0]?.place } }
        /// What can be seen through.
        package var clear: Set<CardSource> { Set(tiles.filter { $0.value.seen < 0.999 }.keys) }
    }

    /// `places`: where everything is in one layout, when nothing moves.
    package static func picture(_ stops: [Stop], _ places: (Stop) -> [SceneLayout.Place]) -> Picture {
        var now = Picture()
        for (i, stop) in stops.enumerated() {
            let to = Dictionary(places(stop).map { ($0.source, $0) }) { $1 }, order = places(stop).map(\.source), k = stop.share, ground = stop.scene.arrangement == nil ? 0.0 : 1
            guard i > 0 else {
                now = Picture(tiles: to.mapValues { Tile(place: $0, seen: 1) }, orders: [(order, 1)], backdrop: ground)
                continue
            }
            now.backdrop += (ground - now.backdrop) * k
            let was = now.tiles, all = now.orders.first?.order ?? []
            for (source, tile) in was {
                if let new = to[source] {
                    // One that is hardly there has no place to come from: the less of it shows, the sooner it is at the new one. So one that left and comes back never jumps.
                    let left = tile.seen * (1 - k)
                    now.tiles[source] = Tile(place: tile.place.mixed(with: new, left + k > 0 ? k / (left + k) : 1), seen: tile.seen + (1 - tile.seen) * k)
                } else { now.tiles[source]!.seen = tile.seen * (1 - k) }
            }
            for (source, new) in to where was[source] == nil { now.tiles[source] = Tile(place: new, seen: k) }
            var orders = now.orders.map { (order: joined($0.order, order), share: $0.share * (1 - k)) }
            orders.append((joined(order, all), k))
            now.orders = orders.reduce(into: []) { out, one in
                if let i = out.firstIndex(where: { $0.order == one.order }) { out[i].share += one.share } else { out.append(one) }
            }
        }
        return now
    }

    /// `order` with what is only in `other`, each right in front of what it is in front of there.
    private static func joined(_ order: [CardSource], _ other: [CardSource]) -> [CardSource] {
        var out = order
        for (i, source) in other.enumerated() where !out.contains(source) {
            let under = other[..<i].last { out.contains($0) }.flatMap { out.firstIndex(of: $0) }
            out.insert(source, at: under.map { $0 + 1 } ?? 0)
        }
        return out
    }
}

private extension SceneLayout.Place {
    func mixed(with b: SceneLayout.Place, _ k: Double) -> SceneLayout.Place {
        let k = CGFloat(k)
        func mix(_ a: CGRect, _ b: CGRect) -> CGRect {
            CGRect(x: a.minX + (b.minX - a.minX) * k, y: a.minY + (b.minY - a.minY) * k, width: a.width + (b.width - a.width) * k, height: a.height + (b.height - a.height) * k)
        }
        return .init(source: source, box: mix(box, b.box), picture: mix(picture, b.picture), radius: radius + (b.radius - radius) * k)
    }
}
