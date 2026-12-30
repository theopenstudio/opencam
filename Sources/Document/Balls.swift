import CoreGraphics
import Foundation

// A person as a little ball: a small circle on top of the picture, which can be put anywhere. The others share the picture as if they weren't in it.
// It is kept with the card, so it is there from the moment it was made in the finished video, and can be changed afterwards.

extension SceneLayout {
    /// The people who are little balls here, in order. One who is alone isn't: they fill the picture.
    package var balls: [CardSource] {
        guard arrangement != nil else { return [] }
        let shown = shownCards
        return shown.count > 1 ? shown.filter { card($0)?.ball == true } : []
    }

    /// The ones the layout is made of.
    package var tiles: [CardSource] {
        let balls = self.balls
        return shownCards.filter { !balls.contains($0) }
    }

    package func isBall(_ source: CardSource) -> Bool { balls.contains(source) }
    /// They can become one: there is something else to see.
    package func canBall(_ source: CardSource) -> Bool { !source.isScreen && shows(source) && shownCards.count > 1 }

    /// How big a new one is.
    package static func ballSize(in frame: CGSize) -> CGFloat { min(frame.width, frame.height) * (frame.height > frame.width ? 0.28 : 0.2) }

    /// Where they are if nobody put them anywhere: in a row from the bottom right.
    static func ballPlaces(_ n: Int, in frame: CGSize) -> [CGRect] {
        let edge = min(frame.width, frame.height) * 0.04, d = min(ballSize(in: frame), (frame.width - edge * CGFloat(n + 1)) / CGFloat(n))
        return (0..<n).map { CGRect(x: frame.width - (edge + d) * CGFloat($0 + 1), y: frame.height - edge - d, width: d, height: d) }
    }

    /// `source` becomes a little ball, or is like the others again. `at`: where to, as last time. nil: one that floated already shrinks where it is, a tile goes to the first free place at the bottom.
    /// `size`: as for `places`.
    package func balling(_ source: CardSource, _ on: Bool, at box: Box? = nil, in frame: CGSize, size: (CardSource) -> CGSize?) -> SceneLayout {
        guard on != isBall(source), !on || canBall(source), frame.width > 0, frame.height > 0 else { return self }
        // Over the screen, as before cards, is the circle in the corner now.
        let from = arrangement == nil ? arranged(.round, has: shownCards, frame.height > frame.width ? .tall : .wide) : self
        guard on else {
            // A face over a screen gets its size back around the same middle. A tile goes back to its place.
            let was = from.card(source)?.box, big = from.with(source) { ($0.ball, $0.box, $0.crop, $0.level) = (nil, nil, nil, nil) }
            guard from.floats, let was, let own = big.ownPlaces(in: frame, size: size).first(where: { $0.source == source })?.box, big.floatsFaces else { return big }
            let to = Box(x: was.x, y: was.y, width: Double(own.width / frame.width)).kept(in: CGRect(origin: .zero, size: frame), frame, ratio: own.width / own.height)
            return big.with(source) { $0.box = to }
        }
        let d = Self.ballSize(in: frame), now = places(in: frame, size: size)
        var to = box
        if to == nil, arrangement == nil || floatsFaces, let r = now.first(where: { $0.source == source })?.box { to = .init(x: Double(r.midX / frame.width), y: Double(r.midY / frame.height), width: Double(d / frame.width)) }
        if to == nil {
            let there = now.filter { isBall($0.source) }.map(\.box)
            let free = Self.ballPlaces(6, in: frame).map { CGRect(x: $0.midX - d / 2, y: $0.maxY - d, width: d, height: d) }.first { r in !there.contains { $0.insetBy(dx: 1, dy: 1).intersects(r) } }
            to = free.map { CardSpot.box($0, in: frame) }
        }
        return from.with(source) { ($0.ball, $0.box, $0.crop, $0.level) = (true, to?.kept(in: CGRect(origin: .zero, size: frame), frame), nil, nil) }
    }
}
