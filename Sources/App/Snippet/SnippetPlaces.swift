import Capture
import CoreGraphics
import Document

/// Where things go on the screen for a quick recording. Only sums, so they are tested without a screen.
/// Unless it says otherwise, places are macOS's own: counted from the bottom left of the first display.
enum SnippetPlaces {
    /// Smaller than this is a slip of the hand.
    static let least = CGSize(width: 40, height: 40)

    /// The area between two corners of a drag, on whole points and inside its display.
    static func area(from a: CGPoint, to b: CGPoint, in screen: CGRect) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(screen).integral.intersection(screen)
    }

    /// Big enough to be meant.
    static func isArea(_ r: CGRect) -> Bool { !r.isNull && r.width >= least.width && r.height >= least.height }

    /// Moved, and stopped by the edges of its display.
    static func moved(_ r: CGRect, by d: CGSize, in screen: CGRect) -> CGRect { kept(r.offsetBy(dx: d.width, dy: d.height), in: screen) }

    /// Pushed inside, at the same size where that fits.
    static func kept(_ r: CGRect, in room: CGRect) -> CGRect {
        let w = min(r.width, room.width), h = min(r.height, room.height)
        return CGRect(x: min(max(r.minX, room.minX), room.maxX - w), y: min(max(r.minY, room.minY), room.maxY - h), width: w, height: h)
    }

    /// The corners and sides an area is pulled by. x and y: -1 left or bottom, 1 right or top, 0 neither.
    struct Handle: Equatable, CaseIterable {
        var x: Int, y: Int
        static let allCases = [Handle(x: -1, y: -1), Handle(x: 0, y: -1), Handle(x: 1, y: -1), Handle(x: -1, y: 0), Handle(x: 1, y: 0), Handle(x: -1, y: 1), Handle(x: 0, y: 1), Handle(x: 1, y: 1)]
        func point(on r: CGRect) -> CGPoint { CGPoint(x: x < 0 ? r.minX : x > 0 ? r.maxX : r.midX, y: y < 0 ? r.minY : y > 0 ? r.maxY : r.midY) }
    }

    static func handle(at p: CGPoint, on r: CGRect, reach: Double = 10) -> Handle? {
        // Corners first: they are over the ends of the sides.
        let all = Handle.allCases.sorted { abs($0.x) + abs($0.y) > abs($1.x) + abs($1.y) }
        if let corner = all.first(where: { let q = $0.point(on: r); return $0.x != 0 && $0.y != 0 && abs(q.x - p.x) <= reach && abs(q.y - p.y) <= reach }) { return corner }
        guard r.insetBy(dx: -reach, dy: -reach).contains(p) else { return nil }
        if abs(p.x - r.minX) <= reach { return Handle(x: -1, y: 0) }
        if abs(p.x - r.maxX) <= reach { return Handle(x: 1, y: 0) }
        if abs(p.y - r.minY) <= reach { return Handle(x: 0, y: -1) }
        if abs(p.y - r.maxY) <= reach { return Handle(x: 0, y: 1) }
        return nil
    }

    static func resized(_ r: CGRect, _ h: Handle, to p: CGPoint, in screen: CGRect) -> CGRect {
        var (x0, x1, y0, y1) = (r.minX, r.maxX, r.minY, r.maxY)
        if h.x < 0 { x0 = min(max(p.x, screen.minX), x1 - least.width) }
        if h.x > 0 { x1 = max(min(p.x, screen.maxX), x0 + least.width) }
        if h.y < 0 { y0 = min(max(p.y, screen.minY), y1 - least.height) }
        if h.y > 0 { y1 = max(min(p.y, screen.maxY), y0 + least.height) }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).integral
    }

    /// In points from the top left of its display, as macOS's screen recording wants it.
    static func inDisplay(_ r: CGRect, screen: CGRect) -> CGRect { CGRect(x: r.minX - screen.minX, y: screen.maxY - r.maxY, width: r.width, height: r.height) }

    /// From the window list's way, counted from the top left of the first display, to macOS's own. The same sum goes back.
    static func flipped(_ r: CGRect, first: CGRect) -> CGRect { CGRect(x: r.minX, y: first.maxY - r.maxY, width: r.width, height: r.height) }

    /// Where a panel goes so it is near what is recorded and, where there is room, not over it: under it, else above it, else inside at the bottom.
    static func panel(_ size: CGSize, near r: CGRect, in room: CGRect, gap: Double = 14) -> CGRect {
        var box = CGRect(x: r.midX - size.width / 2, y: r.minY - gap - size.height, width: size.width, height: size.height)
        if box.minY < room.minY + 4 { box.origin.y = r.maxY + gap }
        if box.maxY > room.maxY - 4 { box.origin.y = r.minY + gap }
        return kept(box, in: room.insetBy(dx: 8, dy: 8))
    }

    /// How wide the face's circle is over a recording this big.
    static func face(on r: CGRect) -> Double { min(max(min(r.width, r.height) * 0.28, 72), 240, min(r.width, r.height) * 0.8) }

    /// The circle where nobody moved it yet: the bottom left, where a page or an app has the least to say.
    /// `right`: at the other end, where the layout Round me in the corner has it. `size`: another size than its own.
    static func faceStart(on r: CGRect, right: Bool = false, size: Double? = nil) -> CGRect {
        let d = size ?? face(on: r), gap = max(12, d * 0.12)
        return kept(CGRect(x: right ? r.maxX - gap - d : r.minX + gap, y: r.minY + gap, width: d, height: d), in: r)
    }

    /// The circle on the screen as the place of the card in the video, so the video has it where you saw it. Outside what is recorded it comes in.
    static func card(_ circle: CGRect, on r: CGRect) -> SceneLayout.Box {
        let c = kept(circle, in: r)
        return .init(x: (c.midX - r.minX) / r.width, y: (r.maxY - c.midY) / r.height, width: c.width / r.width)
    }

    /// The same place, in a video of another shape that has bars around what is seen.
    static func inFrame(_ box: SceneLayout.Box, seen: CGSize, frame: CGSize) -> SceneLayout.Box {
        guard frame.width > 0, frame.height > 0 else { return box }
        let f = SnippetRecorder.fitted(seen, in: frame)
        guard f.size != frame else { return box }
        return .init(x: (f.minX + box.x * f.width) / frame.width, y: (f.minY + box.y * f.height) / frame.height, width: box.width * f.width / frame.width)
    }

    /// A long name with its middle left out. A view that may shrink would shrink to nothing in a row of these.
    static func short(_ name: String, _ most: Int = 22) -> String {
        guard name.count > most else { return name }
        return name.prefix(most * 6 / 10).trimmingCharacters(in: .whitespaces) + "..." + name.suffix(most * 3 / 10).trimmingCharacters(in: .whitespaces)
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension Take {
    /// What the camera is called in a take whose main picture is the screen.
    static let ofScreen = "Screen recording"
    var isOfScreen: Bool { camera == Self.ofScreen }
}

extension SceneLayout {
    /// The screen with your face in a circle on it.
    static func face(at box: Box) -> SceneLayout {
        var face = Card(.camera2)
        face.circle = true
        face.box = box
        var scene = SceneLayout()
        scene.arrangement = .speaker
        var screen = Card(.me)
        screen.whole = true
        scene.cards = [screen, face]
        return scene
    }
}
