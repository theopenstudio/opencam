import CoreGraphics
import Foundation

/// Hides part of the picture for a while. Times are seconds in the recording, places are fractions of the frame from the top left.
package struct Blur: Codable, Equatable, Identifiable {
    package enum Shape: String, Codable, CaseIterable { case box, round, oval, drawn }

    package struct Point: Codable, Equatable {
        package var x: Double, y: Double

        package init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    package struct Box: Codable, Equatable {
        package var x: Double, y: Double, width: Double, height: Double

        func mixed(with b: Box, _ k: Double) -> Box {
            Box(x: x + (b.x - x) * k, y: y + (b.y - y) * k, width: width + (b.width - width) * k, height: height + (b.height - height) * k)
        }

        package func moved(_ dx: Double, _ dy: Double) -> Box {
            // Some of it always stays in the picture.
            Box(x: min(max(x + dx, 0.02 - width), 0.98), y: min(max(y + dy, 0.02 - height), 0.98), width: width, height: height)
        }

        package init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// Where it is at a moment. In between, it glides.
    package struct Key: Codable, Equatable {
        package var at: Double, box: Box

        package init(at: Double, box: Box) {
            self.at = at
            self.box = box
        }
    }

    /// Left to right.
    package var flipped: Blur {
        var b = self
        b.points = points.map { Point(x: 1 - $0.x, y: $0.y) }
        b.keys = keys.map { .init(at: $0.at, box: .init(x: 1 - $0.box.x - $0.box.width, y: $0.box.y, width: $0.box.width, height: $0.box.height)) }
        return b
    }

    package var id = UUID()
    package var start: Double, end: Double
    package var shape: Shape
    /// A drawn shape's corners, as fractions of its box.
    package var points: [Point] = []
    /// 0 to 1.
    package var strength = 0.5
    package var feather = 0.2
    package var pixels = false
    /// Moving it at another time adds a place, instead of changing the only one.
    package var moves = false
    package var keys: [Key]
    /// What it was drawn over, once a layout there was changed. nil: it stays where it is on the picture. New in 1.99.25.
    package var follows: Follow?
    /// How many times stronger it is, because what it covers was made bigger. nil: 1. New in 1.99.25.
    package var grown: Double?

    package init(_ shape: Shape, box: Box, points: [Point] = [], from start: Double, to end: Double) {
        self.shape = shape
        self.points = points
        self.start = start
        self.end = end
        keys = [.init(at: start, box: box)]
    }

    /// `corners` are places in the frame.
    package init(drawn corners: [Point], from start: Double, to end: Double) {
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let box = Box(x: xs.min() ?? 0, y: ys.min() ?? 0, width: max((xs.max() ?? 0) - (xs.min() ?? 0), 0.001), height: max((ys.max() ?? 0) - (ys.min() ?? 0), 0.001))
        self.init(.drawn, box: box, points: corners.map { Point(x: ($0.x - box.x) / box.width, y: ($0.y - box.y) / box.height) }, from: start, to: end)
    }

    package func covers(_ t: Double) -> Bool { t >= start - 0.001 && t < end + 0.001 }

    package func box(at t: Double) -> Box {
        guard let first = keys.first, let last = keys.last else { return Box(x: 0, y: 0, width: 1, height: 1) }
        guard t > first.at else { return first.box }
        guard let i = keys.firstIndex(where: { $0.at >= t }), i > 0 else { return last.box }
        let a = keys[i - 1], b = keys[i]
        return a.box.mixed(with: b.box, (t - a.at) / max(b.at - a.at, 0.0001))
    }

    package static let sameMoment = 0.02

    package mutating func place(_ box: Box, at t: Double) {
        if !moves {
            keys = [.init(at: start, box: box)]
        } else if let i = keys.firstIndex(where: { abs($0.at - t) < Self.sameMoment }) {
            keys[i].box = box
        } else {
            keys.append(.init(at: t, box: box))
            keys.sort { $0.at < $1.at }
        }
    }

    /// Off keeps only where it is now.
    package mutating func setMoves(_ on: Bool, at t: Double) {
        let now = box(at: t)
        moves = on
        keys = [.init(at: on ? t : start, box: now)]
    }

    package mutating func removeKey(at t: Double) {
        guard keys.count > 1 else { return }
        keys.removeAll { abs($0.at - t) < Self.sameMoment }
    }

    package mutating func shift(_ seconds: Double, in length: Double) {
        let by = min(max(seconds, -start), max(length - end, 0))
        start += by
        end += by
        for i in keys.indices { keys[i].at += by }
        follows?.start += by
        follows?.end += by
    }

    package mutating func moveEnd(start atStart: Bool, to t: Double, in length: Double) {
        if atStart { start = max(0, min(t, end - 0.1)) } else { end = min(length, max(t, start + 0.1)) }
    }

    /// In a frame of this size, from the top left.
    package func path(at t: Double, in frame: CGSize) -> CGPath { path(box(at: t), in: frame) }

    func path(_ b: Box, in frame: CGSize) -> CGPath {
        let r = CGRect(x: b.x * frame.width, y: b.y * frame.height, width: b.width * frame.width, height: b.height * frame.height)
        switch shape {
        case .drawn where points.count > 2:
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) })
            path.closeSubpath()
            return path
        case .box, .drawn: return CGPath(rect: r, transform: nil)
        case .round:
            let radius = min(r.width, r.height) * 0.2
            return CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .oval: return CGPath(ellipseIn: r, transform: nil)
        }
    }
}

extension Timeline {
    package var hidden: [Blur] { blurs ?? [] }
}
