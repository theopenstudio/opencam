import CoreGraphics
import Foundation

// What a person did to a layout by hand after recording: moved, resized or cropped a card, or put it in front.
// It is kept with the card, on top of the layout's own places. Without it, everything is where it always was.

extension Card {
    /// Something was done to it by hand.
    package var isPlaced: Bool { box != nil || crop != nil || level != nil || ball == true }
}

extension SceneLayout {
    package var isPlaced: Bool { cards?.contains(where: \.isPlaced) == true }

    package func card(_ source: CardSource) -> Card? { cards?.first { $0.source == source } }

    // MARK: Where they are

    /// Where the three modes from before cards have the camera and the screen, back to front: the same sums as `place`.
    func modePlaces(in frame: CGSize, size: (CardSource) -> CGSize?) -> [Place] {
        guard let camera = size(.me), camera.width > 0, camera.height > 0, frame.width > 0, frame.height > 0 else { return [] }
        let p = place(in: frame, camera: camera, screen: size(.screen(0))), whole = CGRect(origin: .zero, size: frame)
        guard let screen = p.screen else { return [.init(source: .me, box: whole, picture: p.camera, radius: 0)] }
        let over = mode == .overlay
        let me = Place(source: .me, box: p.cameraClip ?? (over ? whole : p.camera), picture: p.camera, radius: over ? 0 : p.radius)
        let shared = Place(source: .screen(0), box: p.screenClip ?? (over ? screen : screen.intersection(whole)), picture: screen, radius: over ? p.radius : 0)
        return over ? [me, shared] : [shared, me]
    }

    /// `own` with what was done by hand.
    func byHand(_ own: [Place], in frame: CGSize, mirrored: Set<CardSource>) -> [Place] {
        // One that is alone because the other has no picture now fills the frame, so there is never a hole.
        guard isPlaced, frame.width > 0, frame.height > 0, own.count > 1 || shownCards.count == 1 else { return own }
        let moved = own.map { p -> Place in
            // A little ball that is alone fills the frame, whatever it was before.
            guard let card = card(p.source), !(card.ball == true && own.count == 1), card.box != nil || card.crop != nil, p.box.width > 0, p.box.height > 0 else { return p }
            var new = p
            if let b = card.box {
                let to = CardSpot.kept(CardSpot.rect(b, shape: p.box.size, in: frame), in: frame), k = to.width / p.box.width
                new.box = to
                new.picture = CGRect(x: to.minX + (p.picture.minX - p.box.minX) * k, y: to.minY + (p.picture.minY - p.box.minY) * k, width: p.picture.width * k, height: p.picture.height * k)
                new.radius = p.radius * k
                // Away from every edge of the frame, one with square corners gets the round ones of everything that floats.
                let e = min(frame.width, frame.height) * 0.002
                if p.radius == 0, to.minX > e, to.minY > e, to.maxX < frame.width - e, to.maxY < frame.height - e { new.radius = min(to.width, to.height) * 0.06 }
            }
            if let crop = card.crop { new.picture = CardSpot.picture(crop, of: p.picture.size, in: new.box, mirrored: mirrored.contains(p.source)) }
            return new
        }
        return moved.enumerated().sorted { a, b in
            let x = card(a.element.source)?.level ?? 0, y = card(b.element.source)?.level ?? 0
            return (x, a.offset) < (y, b.offset)
        }.map(\.element)
    }

    // MARK: Changing it

    /// Changes one card. In one of the three modes, its cards are written down first.
    package func with(_ source: CardSource, _ body: (inout Card) -> Void) -> SceneLayout {
        var new = self, all = cards ?? shownCards.map { Card($0) }
        if arrangement == nil { for s in shownCards where !all.contains(where: { $0.source == s }) { all.append(Card(s)) } }
        guard let i = all.firstIndex(where: { $0.source == source }) else { return self }
        body(&all[i])
        // Nothing left by hand in a mode: as if there never was.
        new.cards = arrangement == nil && !all.contains(where: \.isPlaced) ? nil : all
        return new
    }

    /// In front of the rest, or behind them.
    package func putting(_ source: CardSource, front: Bool) -> SceneLayout {
        let levels = shownCards.filter { $0 != source }.map { card($0)?.level ?? 0 }
        guard let edge = front ? levels.max() : levels.min() else { return self }
        return with(source) { $0.level = front ? edge + 1 : edge - 1 }
    }

    /// Back in the layout's own places. nil: all of them.
    package func reset(_ source: CardSource? = nil) -> SceneLayout {
        (source.map { [$0] } ?? (cards ?? []).map(\.source)).reduce(self) { $0.with($1) { ($0.box, $0.crop, $0.level, $0.ball) = (nil, nil, nil, nil) } }
    }

    /// Without what was moved by hand. What shows of each stays, and so do little balls, which are nobody's place.
    package var unplaced: SceneLayout { (cards ?? []).map(\.source).reduce(self) { $0.with($1) { if $0.ball != true { $0.box = nil } } } }

    /// `other`'s layout, with this one's own screen file and the part of it that has something in it.
    package func laidOut(as other: SceneLayout) -> SceneLayout {
        var new = other
        (new.crop, new.source, new.files) = (crop, source, files)
        return new
    }
}

/// The sums for moving and cropping a card. Points and sizes are from the top left, in any scale.
package enum CardSpot {
    /// The least of a card that stays on the picture, and the least it can be, as a share of the frame's shorter side.
    static let onPicture = 0.12, least = 0.08
    /// The most it can be, in frames.
    static let most = 3.0

    static func rect(_ b: SceneLayout.Box, shape: CGSize, in frame: CGSize) -> CGRect {
        let k = scale(CGFloat(b.width) * frame.width / shape.width, shape, frame), w = shape.width * k, h = shape.height * k
        return CGRect(x: CGFloat(b.x) * frame.width - w / 2, y: CGFloat(b.y) * frame.height - h / 2, width: w, height: h)
    }

    package static func box(_ r: CGRect, in frame: CGSize) -> SceneLayout.Box {
        .init(x: Double(r.midX / frame.width), y: Double(r.midY / frame.height), width: Double(r.width / frame.width))
    }

    /// `k` times `shape`, kept between the least and the most.
    static func scale(_ k: CGFloat, _ shape: CGSize, _ frame: CGSize) -> CGFloat {
        let low = min(frame.width, frame.height) * least / min(shape.width, shape.height), high = min(frame.width / shape.width, frame.height / shape.height) * most
        return min(max(k.isFinite ? k : 1, low), max(low, high))
    }

    /// Moved back until some of it is on the picture.
    package static func kept(_ r: CGRect, in frame: CGSize) -> CGRect {
        let part = min(frame.width, frame.height) * onPicture, x = min(part, r.width), y = min(part, r.height)
        return CGRect(x: min(max(r.minX, x - r.width), frame.width - x), y: min(max(r.minY, y - r.height), frame.height - y), width: r.width, height: r.height)
    }

    /// Where a card's whole picture is. It always covers the box.
    static func picture(_ c: Card.Crop, of shape: CGSize, in box: CGRect, mirrored: Bool) -> CGRect {
        let k = max(box.width / shape.width, box.height / shape.height) * CGFloat(min(max(c.zoom, Card.Crop.zooms.lowerBound), Card.Crop.zooms.upperBound))
        let w = shape.width * k, h = shape.height * k, at = mirrored ? 1 - c.x : c.x
        return CGRect(x: min(box.minX, max(box.maxX - w, box.midX - CGFloat(at) * w)), y: min(box.minY, max(box.maxY - h, box.midY - CGFloat(c.y) * h)), width: w, height: h)
    }

    /// The crop that shows what `p` shows now.
    package static func crop(_ p: SceneLayout.Place, mirrored: Bool) -> Card.Crop {
        let fill = max(p.box.width / p.picture.width, p.box.height / p.picture.height)
        let x = Double((p.box.midX - p.picture.minX) / p.picture.width), y = Double((p.box.midY - p.picture.minY) / p.picture.height)
        return .init(x: mirrored ? 1 - x : x, y: y, zoom: min(max(Double(1 / fill), Card.Crop.zooms.lowerBound), Card.Crop.zooms.upperBound))
    }

    /// The picture dragged by `by` inside its box, or `zoom` times as close around the middle.
    package static func cropped(_ p: SceneLayout.Place, by: CGSize = .zero, zoom: Double = 1, mirrored: Bool) -> Card.Crop {
        var c = crop(p, mirrored: mirrored)
        c.zoom = min(max(c.zoom * zoom, Card.Crop.zooms.lowerBound), Card.Crop.zooms.upperBound)
        c.x -= Double(by.width / p.picture.width) * (mirrored ? -1 : 1)
        c.y -= Double(by.height / p.picture.height)
        // Where it really is, so a drag past the edge doesn't have to come back first.
        var now = p
        now.picture = picture(c, of: p.picture.size, in: p.box, mirrored: mirrored)
        return crop(now, mirrored: mirrored)
    }

    // MARK: Snapping

    /// A line shown while something sits on it. `at` is from the left, or from the top.
    package struct Guide: Hashable {
        package var upright: Bool, at: CGFloat
    }

    /// The frame's edges, the margins the layouts use, and the middle.
    private static func lines(_ long: CGFloat, _ frame: CGSize) -> [CGFloat] {
        let margin = min(frame.width, frame.height) * 0.025
        return [0, long, long / 2, margin, long - margin]
    }

    /// The nearest line to one of `points` within `near`, and how far it is.
    private static func nearest(_ points: [CGFloat], _ long: CGFloat, _ frame: CGSize, _ near: CGFloat) -> (by: CGFloat, at: CGFloat)? {
        lines(long, frame).flatMap { line in points.map { (by: line - $0, at: line) } }.filter { abs($0.by) <= near }.min { abs($0.by) < abs($1.by) }
    }

    /// `r` moved by `by`. `near`: how close it snaps, 0 for not at all.
    package static func move(_ r: CGRect, by: CGSize, in frame: CGSize, near: CGFloat) -> (rect: CGRect, guides: [Guide]) {
        var new = r.offsetBy(dx: by.width, dy: by.height), guides: [Guide] = []
        if near > 0 {
            if let x = nearest([new.minX, new.midX, new.maxX], frame.width, frame, near) { new.origin.x += x.by; guides.append(.init(upright: true, at: x.at)) }
            if let y = nearest([new.minY, new.midY, new.maxY], frame.height, frame, near) { new.origin.y += y.by; guides.append(.init(upright: false, at: y.at)) }
        }
        let kept = kept(new, in: frame)
        return (kept, kept == new ? guides : [])
    }

    /// `r` with one corner (0 or 1 each way) dragged by `by`. The corner across from it stays, and so does the shape.
    package static func resize(_ r: CGRect, corner: (x: Double, y: Double), by: CGSize, in frame: CGSize, near: CGFloat) -> (rect: CGRect, guides: [Guide]) {
        let right = corner.x > 0.5, low = corner.y > 0.5, anchor = CGPoint(x: right ? r.minX : r.maxX, y: low ? r.minY : r.maxY)
        let w = r.width + (right ? by.width : -by.width), h = r.height + (low ? by.height : -by.height)
        var k = scale(max(w / r.width, h / r.height), r.size, frame), guides: [Guide] = []
        if near > 0 {
            let x = anchor.x + (right ? 1 : -1) * r.width * k, y = anchor.y + (low ? 1 : -1) * r.height * k
            let sx = nearest([x], frame.width, frame, near), sy = nearest([y], frame.height, frame, near)
            let kx = sx.map { abs($0.at - anchor.x) / r.width }, ky = sy.map { abs($0.at - anchor.y) / r.height }
            if let sx, let kx, abs(sx.by) <= abs(sy?.by ?? .infinity), scale(kx, r.size, frame) == kx {
                (k, guides) = (kx, [.init(upright: true, at: sx.at)])
            } else if let sy, let ky, scale(ky, r.size, frame) == ky {
                (k, guides) = (ky, [.init(upright: false, at: sy.at)])
            }
        }
        let size = CGSize(width: r.width * k, height: r.height * k)
        let new = CGRect(x: right ? anchor.x : anchor.x - size.width, y: low ? anchor.y : anchor.y - size.height, width: size.width, height: size.height), kept = kept(new, in: frame)
        return (kept, kept == new ? guides : [])
    }
}
