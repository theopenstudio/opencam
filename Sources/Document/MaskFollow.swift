import CoreGraphics
import Foundation

// A mask stays on what it covers when your face or the screen is moved, cropped or laid out in another way after recording.
// The mask itself is not changed. It remembers the layouts it was drawn over, and what it covered in those is covered wherever it is now.
// Where nothing was changed, it is drawn exactly as a mask that remembers nothing.

extension Blur {
    package struct Follow: Codable, Equatable {
        /// The layouts of each recording as they were when the mask was put there, in the recording's own time.
        package var layouts: [String: [SceneFile.Change]]
        /// Where the mask was then. A mask that was divided still knows all of it.
        package var start: Double, end: Double
        /// What has a mask of its own here now, so this one leaves it alone. Empty: only what is behind the cards.
        package var skip: [CardSource]?

        package init(layouts: [String: [SceneFile.Change]], start: Double, end: Double, skip: [CardSource]? = nil) {
            (self.layouts, self.start, self.end, self.skip) = (layouts, start, end, skip)
        }
    }
}

/// The picture masks are fractions of, and what is on it, back to front. Not the whole frame inside a frame expansion.
package struct MaskSpace {
    package var size: CGSize
    package var places: [SceneLayout.Place]
    /// Can be seen through just now, so what is behind them is covered too.
    package var clear: Set<CardSource> = []

    package init(size: CGSize, places: [SceneLayout.Place]) { (self.size, self.places) = (size, places) }

    fileprivate var short: CGFloat { min(size.width, size.height) }

    /// The same things in the same places.
    fileprivate func same(as b: MaskSpace) -> Bool {
        func near(_ x: CGRect, _ y: CGRect) -> Bool { abs(x.minX - y.minX) < 0.01 && abs(x.minY - y.minY) < 0.01 && abs(x.width - y.width) < 0.01 && abs(x.height - y.height) < 0.01 }
        return size == b.size && places.count == b.places.count && zip(places, b.places).allSatisfy { $0.source == $1.source && near($0.box, $1.box) && near($0.picture, $1.picture) }
    }
}

/// One thing a mask covers, where it is now.
package struct MaskPart {
    /// nil: only what is behind the cards. It stays where it is.
    package var source: CardSource?
    /// What to cover, as fractions of the picture from the top left.
    package var path: CGPath
    /// Where the mask's box is, as such fractions.
    package var box: Blur.Box
    /// How much bigger the content is than it was, at least 1. The blur is that much stronger, so nothing gets readable.
    package var grown: Double
    /// From a place in the mask to where it is now.
    fileprivate var x: (k: CGFloat, by: CGFloat), y: (k: CGFloat, by: CGFloat)
    /// The mask's box where it covered this, when that was at another time.
    fileprivate var from: Blur.Box?

    fileprivate func moved(_ b: Blur.Box) -> Blur.Box {
        .init(x: b.x * Double(x.k) + Double(x.by), y: b.y * Double(y.k) + Double(y.by), width: b.width * Double(x.k), height: b.height * Double(y.k))
    }
}

extension MaskPart {
    /// The same, as fractions of a part of the picture.
    package func within(_ r: CGRect) -> MaskPart {
        var new = self, go = CGAffineTransform(translationX: -r.minX, y: -r.minY).concatenating(CGAffineTransform(scaleX: 1 / r.width, y: 1 / r.height))
        new.path = path.copy(using: &go) ?? path
        return new
    }
}

extension Blur {
    /// All of it, where it was put.
    package func whole(at t: Double) -> MaskPart {
        // Round corners are left out: they have no size of their own in fractions, and this never covers less.
        .init(source: nil, path: shape == .round ? CGPath(rect: CGRect(x: box(at: t).x, y: box(at: t).y, width: box(at: t).width, height: box(at: t).height), transform: nil)
              : path(at: t, in: CGSize(width: 1, height: 1)), box: box(at: t), grown: 1, x: (1, 0), y: (1, 0), from: nil)
    }
}

private extension SceneLayout.Place {
    func shape(_ inset: CGFloat = 0) -> CGPath {
        let r = box.insetBy(dx: inset, dy: inset)
        guard !r.isNull, r.width > 0, r.height > 0 else { return CGMutablePath() }
        let round = min(max(0, radius - inset), min(r.width, r.height) / 2)
        return round > 0 ? CGPath(roundedRect: r, cornerWidth: round, cornerHeight: round, transform: nil) : CGPath(rect: r, transform: nil)
    }
}

/// The edges of a mask are drawn a little soft, so what is cut at the edge of a card reaches this far over it.
private func edge(_ size: CGSize) -> CGFloat { max(2, 2 * max(size.width, size.height) / 1024) }

extension Blur {
    private enum Cover {
        /// It isn't in the layout, or the mask is over a place where it is behind another card: nobody could see whether it was covered.
        case unseen
        /// It could be seen there, and wasn't covered.
        case clear
        case covered(CGPath, SceneLayout.Place)
    }

    /// What it covered of one card in `space`.
    private func cover(_ source: CardSource, _ box: Box, in space: MaskSpace) -> Cover {
        guard let i = space.places.firstIndex(where: { $0.source == source }) else { return .unseen }
        let place = space.places[i], r = CGRect(x: box.x * space.size.width, y: box.y * space.size.height, width: box.width * space.size.width, height: box.height * space.size.height)
        // The plain cases, without cutting shapes. A drawn mask can reach out of its box.
        if shape != .drawn {
            if !r.intersects(place.box) { return .clear }
            if space.places[(i + 1)...].contains(where: { $0.box.insetBy(dx: $0.radius, dy: $0.radius).contains(r) }) { return .unseen }
        }
        let mask = path(box, in: space.size), on = mask.intersection(place.shape())
        guard !on.isEmpty, !on.boundingBoxOfPath.isNull else { return .clear }
        let seen = space.places[(i + 1)...].reduce(on) { $0.subtracting($1.shape()) }, bit = seen.boundingBoxOfPath
        guard !seen.isEmpty, !bit.isNull, bit.width > 0.5, bit.height > 0.5 else { return .unseen }
        // A mask that only just reaches over the edge of its card covers that edge of the next one. Any more, and all of it counts,
        // also what was behind another card or cut off: that can come into the picture, and it can be the rest of the same thing.
        let least = space.short * 0.01
        return .covered(min(bit.width, bit.height) < least ? seen : mask, place)
    }

    /// The other layouts it was drawn over, and moments in them.
    private func others(_ all: [SceneFile.Change], _ t: Double, not now: SceneLayout) -> [(at: Double, scene: SceneLayout)] {
        guard let follows else { return [] }
        var out: [(at: Double, scene: SceneLayout)] = []
        for (i, c) in all.enumerated() where c.scene != now {
            let a = max(i == 0 ? -.infinity : c.at, follows.start), b = min(i + 1 < all.count ? all[i + 1].at - 0.0001 : .infinity, follows.end)
            guard b > a else { continue }
            // It can move while it shows, so more than one moment.
            for at in moves ? [min(max(t, a), b), (a + b) / 2, a, b] : [min(max(t, a), b)] { out.append((at, c.scene)) }
        }
        return out.sorted { abs($0.at - t) < abs($1.at - t) }
    }

    private typealias Tie = (source: CardSource, box: Box?, path: CGPath, place: SceneLayout.Place, space: MaskSpace)

    /// Each card it covers something of, whether that shows now or not.
    private func ties(at t: Double, was: SceneLayout, all: [SceneFile.Change], _ space: (SceneLayout) -> MaskSpace) -> [Tie] {
        let home = space(was), skip = follows?.skip ?? []
        var more: [(at: Double, space: MaskSpace)]?
        // You and the screen, and anyone else who was in the picture then.
        let sources = ([.me, .screen(0)] + was.shownCards + all.flatMap(\.scene.shownCards)).reduce(into: [CardSource]()) { if !$0.contains($1) { $0.append($1) } }
        return sources.filter { !skip.contains($0) }.flatMap { source -> [Tie] in
            switch cover(source, box(at: t), in: home) {
            case .clear: return []
            case let .covered(path, place): return [(source, nil, path, place, home)]
            case .unseen: break
            }
            // Not to be seen at this moment, and covered at others: all of that, as it can be seen here now.
            more = more ?? others(all, t, not: was).map { ($0.at, space($0.scene)) }
            var out: [Tie] = [], done: [CGRect] = []
            for o in more ?? [] {
                let b = box(at: o.at)
                guard case let .covered(path, place) = cover(source, b, in: o.space), place.picture.width > 0, place.picture.height > 0 else { continue }
                // As a part of its own picture, so the same thing is there once.
                let r = path.boundingBoxOfPath, p = place.picture
                let part = CGRect(x: (r.minX - p.minX) / p.width, y: (r.minY - p.minY) / p.height, width: r.width / p.width, height: r.height / p.height)
                if done.contains(where: { $0.insetBy(dx: -0.001, dy: -0.001).contains(part) }) { continue }
                done.append(part)
                out.append((source, b, path, place, o.space))
            }
            return out
        }
    }

    /// Where what it covers is at `t`. nil: where the mask is, as always.
    /// `was` and `now`: the layout then and now. `all`: every layout then, in the take's time. `space`: where things are in a layout.
    /// `clipped`: only what can be seen now, so what lies in front stays clear.
    package func parts(at t: Double, was: SceneLayout, now: SceneLayout, all: [SceneFile.Change], clipped: Bool = true, space: (SceneLayout) -> MaskSpace) -> [MaskPart]? {
        guard follows != nil, was != now || follows?.skip != nil else { return nil }
        let here = space(now), home = space(was)
        if here.same(as: home), follows?.skip == nil { return nil }
        return parts(at: t, was: was, all: all, into: here, clipped: clipped, space: space)
    }

    /// The same, for any places, also ones on the way from one layout to the next. A mask that follows nothing is on what it covers in `was`.
    package func parts(at t: Double, was: SceneLayout, all: [SceneFile.Change], into here: MaskSpace, clipped: Bool = true, space: (SceneLayout) -> MaskSpace) -> [MaskPart] {
        let home = space(was), m = edge(here.size)
        guard here.size.width > 0, here.size.height > 0 else { return [] }
        let unit = CGAffineTransform(scaleX: 1 / here.size.width, y: 1 / here.size.height)
        func fraction(_ p: CGPath) -> CGPath { var u = unit; return p.copy(using: &u) ?? p }
        var out: [MaskPart] = []
        for tie in ties(at: t, was: was, all: all, space) {
            guard let i = here.places.firstIndex(where: { $0.source == tie.source }) else { continue }
            let to = here.places[i], from = tie.place.picture
            guard from.width > 0, from.height > 0 else { continue }
            let kx = to.picture.width / from.width, ky = to.picture.height / from.height
            var go = CGAffineTransform(a: kx, b: 0, c: 0, d: ky, tx: to.picture.minX - from.minX * kx, ty: to.picture.minY - from.minY * ky)
            guard var path = tie.path.copy(using: &go) else { continue }
            path = path.union(path.copy(strokingWithWidth: m * 2, lineCap: .butt, lineJoin: .miter, miterLimit: 4))
            if clipped { path = here.places[(i + 1)...].filter { !here.clear.contains($0.source) }.reduce(path.intersection(to.shape(-m))) { $0.subtracting($1.shape(m)) } }
            var part = MaskPart(source: tie.source, path: fraction(path), box: .init(x: 0, y: 0, width: 0, height: 0),
                                grown: max(1, Double(max(kx, ky) * tie.space.short / here.short)),
                                x: (kx * tie.space.size.width / here.size.width, go.tx / here.size.width), y: (ky * tie.space.size.height / here.size.height, go.ty / here.size.height), from: tie.box)
            part.box = part.moved(tie.box ?? box(at: t))
            if !path.boundingBoxOfPath.isNull { out.append(part) }
        }
        // It covered no card there: only what is behind them.
        if follows?.skip == nil, !home.places.contains(where: { if case .covered = cover($0.source, box(at: t), in: home) { true } else { false } }) {
            out.append(.init(source: nil, path: fraction(path(box(at: t), in: here.size)), box: box(at: t), grown: 1, x: (1, 0), y: (1, 0), from: nil))
        }
        return out
    }

    /// `part` as a mask of its own, for changing it by hand.
    fileprivate func alone(_ part: MaskPart) -> Blur {
        var b = self
        b.follows = nil
        b.grown = part.grown * (grown ?? 1) > 1 ? part.grown * (grown ?? 1) : nil
        if let from = part.from { (b.moves, b.keys) = (false, [.init(at: start, box: part.moved(from))]) } else {
            b.keys = keys.map { .init(at: $0.at, box: part.moved($0.box)) }
        }
        return b
    }
}

extension Timeline {
    /// The layouts of a recording changed from `old`: every mask on it remembers what it was drawn over. `from` to `to`: where the recording is in the take.
    package mutating func tieMasks(_ file: String, to old: SceneFile, from: Double, to: Double) {
        guard let new = scenes?[file], blurs != nil else { return }
        let now = SceneFile(changes: new)
        guard Set((old.changes + new).map(\.at) + [0]).contains(where: { old.scene(at: $0) != now.scene(at: $0) }) else { return }
        for i in blurs!.indices where blurs![i].end > from && blurs![i].start < to && blurs![i].follows?.layouts[file] == nil {
            var f = blurs![i].follows ?? .init(layouts: [:], start: blurs![i].start, end: blurs![i].end)
            f.layouts[file] = old.changes.isEmpty ? [.init(at: 0, scene: SceneLayout())] : old.changes
            blurs![i].follows = f
        }
    }

    /// Gives one thing a mask covers at `t` a mask of its own, with the same id, so it can be changed by hand without uncovering anything else.
    /// It is for the time around `t` where no layout begins or ends (`within`). Before and after that, and for the other things it covers, the mask stays as it was.
    /// `beside`: what else it covers of the same card. Each gets its own too. `left`: it covers something of another card there, also when that is hidden.
    package mutating func ownMask(_ id: UUID, _ part: MaskPart, beside: [MaskPart] = [], within: Range, left: Bool) {
        guard let i = blurs?.firstIndex(where: { $0.id == id }), let was = blurs?[i] else { return }
        var out: [Blur] = []
        func rest(_ start: Double, _ end: Double, without: Bool = false) {
            guard end - start > 0.001 else { return }
            var b = was
            (b.id, b.start, b.end) = (UUID(), start, end)
            if without { b.follows?.skip = (was.follows?.skip ?? []) + [part.source].compactMap { $0 } }
            out.append(b)
        }
        let a = max(was.start, within.start), b = min(was.end, within.end)
        rest(was.start, a)
        rest(b, was.end)
        if left { rest(a, b, without: true) }
        for (i, p) in (beside + [part]).enumerated() {
            var own = was.alone(p)
            (own.start, own.end) = (a, b)
            if i < beside.count { own.id = UUID() }
            out.append(own)
        }
        blurs!.replaceSubrange(i...i, with: out)
    }
}

extension Blur {
    /// It covers more than `part` there, also when that is hidden now.
    package func coversMore(than part: MaskPart, at t: Double, was: SceneLayout, all: [SceneFile.Change], space: (SceneLayout) -> MaskSpace) -> Bool {
        ties(at: t, was: was, all: all, space).contains { $0.source != part.source }
    }
}
