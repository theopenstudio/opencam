import Foundation

/// How the faces are cut where they float over a screen: in `round`, `monitors` and `staggered`. All of them the same. New in 1.123.
package enum FaceShape: String, Codable, CaseIterable, Identifiable {
    case circle, square, wide
    package var id: String { rawValue }
    package var label: String { rawValue.capitalized }
    package var icon: String {
        switch self {
        case .circle: "circle"
        case .square: "square"
        case .wide: "rectangle"
        }
    }

    /// Its width for a height of 1.
    package var ratio: CGFloat { self == .wide ? 16 / 9 : 1 }
    /// All shapes of one face size have the same height, so changing the shape changes only the width.
    package func size(_ height: CGFloat) -> CGSize { CGSize(width: height * ratio, height: height) }
    /// Its corners, at this height.
    package func radius(_ height: CGFloat) -> CGFloat { height * (self == .circle ? 0.5 : 0.16) }
}

extension SceneLayout {
    /// Faces float over a screen here, so their shape shows.
    package var floatsFaces: Bool { floats && tiles.contains(where: \.isScreen) && tiles.contains { !$0.isScreen } }

    /// The same layout with the faces that float over a screen cut another way. One that was put by hand keeps its height and middle: only its width changes.
    /// Where nobody floats, the boxes are tiles and stay.
    package func shaped(_ new: FaceShape) -> SceneLayout {
        let old = faces ?? .circle
        var out = self
        out.faces = new == .circle ? nil : new
        guard floats, old.ratio != new.ratio, let all = cards else { return out }
        out.cards = all.map { card in
            var one = card
            // A little ball is always round.
            if !card.source.isScreen, card.ball != true { one.box?.width *= Double(new.ratio / old.ratio) }
            return one
        }
        return out
    }
}
