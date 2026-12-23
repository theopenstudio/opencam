import Foundation

package extension Layer {
    /// How far up it is drawn: a higher number is over a lower one, in the preview and in the export.
    /// A zoom is under everything and a transition over everything. B-roll, pictures, graphics and captions go by their `z`, and without one,
    /// by their kind: B-roll, then pictures, graphics and captions, as it always was.
    var depth: Double {
        if kind?.isPlaced == true, let z = self.z, z.isFinite { return z }
        return kindDepth
    }

    /// Where its kind goes by itself, with no order picked.
    var kindDepth: Double {
        switch kind {
        case .zoom: return -1_000_000
        case .broll: return 1000
        case .picture: return 2000
        case .graphic: return 3000
        case .caption: return 4000
        case .transition: return 1_000_000
        case .sound, .none: return 2_000_000
        }
    }

    /// Two layers that show at the same moment, so which is over which can be seen.
    func overlaps(_ other: Layer) -> Bool { start < other.end && other.start < end }
}
