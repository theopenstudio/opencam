import AppKit
import Document

// What the pen draws with, and a line of it. Only sums and layers, so they are tested without a screen.

enum PenColor: String, CaseIterable, Identifiable {
    case red, yellow, green, blue
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    /// Bright, so each reads on a dark page. The thin dark edge around a line is for the light one.
    var hex: UInt32 {
        switch self {
        case .red: 0xff453a
        case .yellow: 0xffd60a
        case .green: 0x30d158
        case .blue: 0x2f9dff
        }
    }
    var cg: CGColor {
        CGColor(srgbRed: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255, alpha: 1)
    }
}

enum PenWidth: String, CaseIterable, Identifiable {
    case thin, thick
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    /// In points of the monitor.
    var points: Double { self == .thin ? 4 : 11 }
}

struct PenStroke: Identifiable, Equatable {
    let id: Int
    var monitor: CGDirectDisplayID
    var color: PenColor
    var width: PenWidth
    /// Counted from the bottom left of its monitor.
    var points: [CGPoint]

    /// Past this, the edge on each side.
    static let edge = 1.5

    /// Smooth through the middle of each two points, and always up to where the mouse is, so nothing trails behind it.
    static func path(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        // A click without a move is a dot.
        guard points.count > 1 else { path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)); return path }
        for i in 1..<points.count - 1 {
            let a = points[i], b = points[i + 1]
            path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    /// The edge under the color.
    static func layers() -> (all: CALayer, edge: CAShapeLayer, ink: CAShapeLayer) {
        let all = CALayer(), edge = CAShapeLayer(), ink = CAShapeLayer()
        for one in [edge, ink] {
            one.fillColor = nil
            one.lineCap = .round
            one.lineJoin = .round
            all.addSublayer(one)
        }
        edge.strokeColor = CGColor(gray: 0, alpha: 0.5)
        return (all, edge, ink)
    }
}

/// The pointer while the pen is on: a dot as wide as the line, in its color, with the same edge and a light rim for dark pages.
enum PenPointer {
    static func size(_ width: PenWidth) -> Double { max(width.points, 6) + 2 * PenStroke.edge + 2 }

    static func image(_ color: PenColor, _ width: PenWidth) -> NSImage {
        let side = size(width)
        return NSImage(size: CGSize(width: side, height: side), flipped: false) { all in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.setFillColor(CGColor(gray: 1, alpha: 0.9))
            c.fillEllipse(in: all)
            c.setFillColor(CGColor(gray: 0, alpha: 0.55))
            c.fillEllipse(in: all.insetBy(dx: 1, dy: 1))
            c.setFillColor(color.cg)
            c.fillEllipse(in: all.insetBy(dx: 1 + PenStroke.edge, dy: 1 + PenStroke.edge))
            return true
        }
    }

    @MainActor static func cursor(_ color: PenColor, _ width: PenWidth) -> NSCursor {
        let side = size(width)
        return NSCursor(image: image(color, width), hotSpot: CGPoint(x: side / 2, y: side / 2))
    }

    /// macOS lets only the app in front change the pointer, and while you present that is never OpenCam. This asks it to let
    /// OpenCam too, the way screen drawing apps do: with a call macOS has but does not list. Where it is not there, the arrow stays.
    static func allow(_ on: Bool) {
        typealias Connection = @convention(c) () -> Int32
        typealias Change = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let here = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        guard let find = dlsym(here, "_CGSDefaultConnection"), let set = dlsym(here, "CGSSetConnectionProperty") else { return }
        let id = unsafeBitCast(find, to: Connection.self)()
        _ = unsafeBitCast(set, to: Change.self)(id, id, "SetsCursorInBackground" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
    }
}
