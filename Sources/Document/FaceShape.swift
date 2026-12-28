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
