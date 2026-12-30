import CoreGraphics
import Foundation

// A desk or a whiteboard that a second camera films. To the take it is one more screen, `screen:1` or later, with files of its own, so every layout, number key,
// row and export that knows a screen knows it too. The file is what the camera sent. What is here is only how to look at it. New in 1.138.

/// What a second camera is for.
package enum CameraJob: String, Codable, CaseIterable, Identifiable {
    /// Another picture of you: camera 2, as it was before there were jobs.
    case angle
    /// The desk, from above. An iPhone's Desk View where it has that.
    case desk
    /// A whiteboard or a sheet on the wall, made straight.
    case board

    package var id: String { rawValue }
    package var label: String { switch self { case .angle: "Another angle"; case .desk: "Desk from above"; case .board: "Whiteboard" } }
    /// nil: it is camera 2, not a screen.
    package var kind: FilmedScreen.Kind? { switch self { case .angle: nil; case .desk: .desk; case .board: .board } }
}

/// How one filmed screen is looked at, for all of its recording. Nothing here changes the file.
package struct FilmedScreen: Codable, Equatable {
    package enum Kind: String, Codable, CaseIterable {
        case desk, board
        package var name: String { self == .desk ? "Desk" : "Whiteboard" }

        /// A kind from a newer version is shown as a desk. The take still opens.
        package init(from decoder: Decoder) throws { self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .desk }
    }

    /// Which of the take's screens it is: 1 for `screen:1`.
    package var screen: Int
    package var kind: Kind
    /// Quarter turns to the right, 1 to 3. nil: none.
    package var turns: Int?
    /// Where the corners of the board are in the picture as filmed, as fractions from the top left: top left, top right, bottom right, bottom left. nil: all of the picture.
    package var corners: [CGPoint]?
    /// Easier to read: evens out the light, and lifts white and ink.
    package var clear: Bool?

    package init(screen: Int, kind: Kind, turns: Int? = nil, corners: [CGPoint]? = nil, clear: Bool? = nil) {
        self.screen = screen
        self.kind = kind
        self.turns = turns
        self.corners = corners
        self.clear = clear
    }

    package var source: CardSource { .screen(screen) }
    package var quarter: Int { (((turns ?? 0) % 4) + 4) % 4 }
    /// It is shown just as it was filmed.
    package var isPlain: Bool { quarter == 0 && usable == nil && clear != true }

    package static let whole = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]

    /// The corners, where they make a shape that can be made straight. nil: the whole picture is used.
    package var usable: [CGPoint]? { corners.flatMap { $0 != Self.whole && Self.works($0) ? $0 : nil } }

    /// Four corners in order, none folded in, and not next to nothing.
    package static func works(_ c: [CGPoint]) -> Bool {
        guard c.count == 4, c.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.x >= -0.001 && $0.x <= 1.001 && $0.y >= -0.001 && $0.y <= 1.001 }) else { return false }
        var area = 0.0
        for i in 0..<4 {
            let a = c[i], b = c[(i + 1) % 4], d = c[(i + 2) % 4]
            guard (b.x - a.x) * (d.y - b.y) - (b.y - a.y) * (d.x - b.x) > 0.0005 else { return false }
            area += a.x * b.y - b.x * a.y
        }
        return area / 2 > 0.01
    }

    /// How big its picture is, once straight and turned, for a file of this size. Even numbers.
    package func size(of raw: CGSize) -> CGSize {
        let flat = flat(raw)
        return quarter % 2 == 1 ? CGSize(width: flat.height, height: flat.width) : flat
    }

    /// The same before it is turned.
    package func flat(_ raw: CGSize) -> CGSize {
        guard let usable, raw.width > 0, raw.height > 0 else { return raw }
        let p = usable.map { CGPoint(x: $0.x * raw.width, y: $0.y * raw.height) }
        func far(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        var w = max(far(p[0], p[1]), far(p[3], p[2])), h = max(far(p[0], p[3]), far(p[1], p[2]))
        let simple = w / h
        // Seen at a slant, a board looks narrower than it is. Never far from what it looks like, or a corner a little off would stretch it.
        let ratio = Self.shape(p, in: raw).map { min(max($0, simple * 0.6), simple * 1.7) } ?? simple
        if simple < ratio { w = h * ratio } else { h = w / ratio }
        let k = min(1, 3840 / max(w, h))
        return CGSize(width: max(2, (w * k / 2).rounded() * 2), height: max(2, (h * k / 2).rounded() * 2))
    }

    /// The true width to height of a flat rectangle filmed at a slant, by a camera that looks through the middle of its picture. (Zhang and He, Whiteboard scanning, 2004.) nil: it can't be told.
    static func shape(_ p: [CGPoint], in raw: CGSize) -> CGFloat? {
        typealias V = (x: Double, y: Double, z: Double)
        // Around the middle, and small, so the sums stay well behaved. In the paper's order: top left, top right, bottom left, bottom right.
        let k = Double(max(raw.width, raw.height)), all = [p[0], p[1], p[3], p[2]].map { V((Double($0.x) - Double(raw.width) / 2) / k, (Double($0.y) - Double(raw.height) / 2) / k, 1) }
        func cross(_ a: V, _ b: V) -> V { (a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
        func dot(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
        let c14 = cross(all[0], all[3]), c24 = cross(all[1], all[3]), c34 = cross(all[2], all[3])
        let d2 = dot(c24, all[2]), d3 = dot(c34, all[1])
        guard abs(d2) > 1e-9, abs(d3) > 1e-9 else { return nil }
        let k2 = dot(c14, all[2]) / d2, k3 = dot(c14, all[1]) / d3
        func less(_ a: V, _ k: Double) -> V { (k * a.x - all[0].x, k * a.y - all[0].y, k * a.z - all[0].z) }
        let n2 = less(all[1], k2), n3 = less(all[2], k3)
        var ff = 1.0
        // Straight on in one direction, how far away the camera is can't be told, and hardly matters.
        if abs(n2.z) > 0.02, abs(n3.z) > 0.02 {
            ff = -(n2.x * n3.x + n2.y * n3.y) / (n2.z * n3.z)
            guard ff > 0.05, ff < 40 else { return nil }
        } else if abs(n2.z) > 0.02 || abs(n3.z) > 0.02 {
            // A phone's ordinary lens.
            ff = 0.6
        }
        let across = (n2.x * n2.x + n2.y * n2.y) / ff + n2.z * n2.z, down = (n3.x * n3.x + n3.y * n3.y) / ff + n3.z * n3.z
        guard across > 0, down > 0 else { return nil }
        let out = (across / down).squareRoot()
        return out.isFinite ? CGFloat(out) : nil
    }

    // MARK: Turned, for whoever drags the corners

    /// A place in the picture as filmed, in the picture as it is turned.
    package func turned(_ p: CGPoint) -> CGPoint {
        switch quarter {
        case 1: CGPoint(x: 1 - p.y, y: p.x)
        case 2: CGPoint(x: 1 - p.x, y: 1 - p.y)
        case 3: CGPoint(x: p.y, y: 1 - p.x)
        default: p
        }
    }

    /// The other way around.
    package func unturned(_ p: CGPoint) -> CGPoint {
        switch quarter {
        case 1: CGPoint(x: p.y, y: 1 - p.x)
        case 2: CGPoint(x: 1 - p.x, y: 1 - p.y)
        case 3: CGPoint(x: 1 - p.y, y: p.x)
        default: p
        }
    }

    package mutating func turn(by quarters: Int) {
        let now = (((quarter + quarters) % 4) + 4) % 4
        turns = now == 0 ? nil : now
    }
}

extension SceneFile {
    package func filmed(_ screen: Int) -> FilmedScreen? { filmed?.last { $0.screen == screen } }
    /// What its filmed screens are called. Everything else has its own name.
    package var names: [CardSource: String] { FilmedScreen.names(filmed) }

    package mutating func set(_ one: FilmedScreen) {
        filmed = (filmed ?? []).filter { $0.screen != one.screen } + [one]
        filmed?.sort { $0.screen < $1.screen }
    }
}

extension FilmedScreen {
    package static func names(_ all: [FilmedScreen]?) -> [CardSource: String] { Dictionary((all ?? []).map { ($0.source, $0.kind.name) }) { $1 } }
}
