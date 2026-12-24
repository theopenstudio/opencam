import Accelerate
import CoreGraphics
import CoreImage
import Document
import Foundation
import simd

/// The picture math for rooms: the canvas sent to the model, lining its answer back up, the desk line and the light.
/// Rects are in pixels from the top left.
package enum RoomCanvas {
    package static let size = CGSize(width: 3840, height: 2160)
    /// The canvas of a vertical expansion: 9:16, the shape of a vertical take.
    package static let tallSize = CGSize(width: 2160, height: 3840)
    /// The canvas of an expansion that is `tall` or not.
    package static func size(tall: Bool) -> CGSize { tall ? tallSize : size }
    /// The canvas a picture of this size is: a picture taller than wide is a vertical expansion's.
    package static func size(of picture: CGSize) -> CGSize { picture.height > picture.width ? tallSize : size }
    /// The frame's top, as a fraction of the canvas height.
    static let top = 0.17
    /// In a vertical expansion, the frame's top, as a fraction of the canvas height that is left over: a little less than half, so there is a little more room under the frame than over it,
    /// where the desk with the laptop, the notebook, the mug and the microphone stand. The most the frame fills of the canvas's height, for a camera that is already tall.
    static let tallTop = 0.45, tallMost = 0.7
    /// The border around the frame on the canvas: flat mid gray, 128 on red, green and blue.
    package static let border: UInt8 = 128

    /// How the model's answer sits on the canvas: result pixel = rotate(canvas pixel * scale) + d, from the top left. `rotation` in degrees, clockwise on screen.
    package struct Fit: Equatable {
        package var scaleX, scaleY, dx, dy, rotation: Double

        package init(scaleX: Double, scaleY: Double, dx: Double, dy: Double, rotation: Double) {
            self.scaleX = scaleX
            self.scaleY = scaleY
            self.dx = dx
            self.dy = dy
            self.rotation = rotation
        }

        /// Canvas to result, from the top left.
        var transform: CGAffineTransform {
            let r = rotation * .pi / 180
            return CGAffineTransform(a: scaleX * cos(r), b: scaleX * sin(r), c: -scaleY * sin(r), d: scaleY * cos(r), tx: dx, ty: dy)
        }
    }

    // MARK: The canvas

    /// Where the camera goes: `size` of the canvas height, the camera's shape, centered left to right, its top 17% down.
    /// On a vertical canvas, it spans the canvas's width, a little above the middle (`tallTop`); a camera too tall for that is held to `tallMost` of the height, centered left to right.
    package static func place(camera: CGSize, size: RoomSize, in canvas: CGSize = RoomCanvas.size) -> CGRect {
        let shape = camera.width / max(camera.height, 1)
        if canvas.height > canvas.width {
            var w = canvas.width, h = (w / shape).rounded()
            if h > canvas.height * tallMost { h = (canvas.height * tallMost).rounded(); w = (h * shape).rounded() }
            return CGRect(x: ((canvas.width - w) / 2).rounded(), y: ((canvas.height - h) * tallTop).rounded(), width: w, height: h)
        }
        var h = (canvas.height * size.height).rounded(), w = (h * shape).rounded()
        if w > canvas.width { w = canvas.width; h = (w / shape).rounded() }
        return CGRect(x: ((canvas.width - w) / 2).rounded(), y: (canvas.height * top).rounded(), width: w, height: h)
    }

    /// The part of the camera that goes into a vertical expansion, in the camera's pixels from the top left: the middle, cut in from the sides to `size.tallShape`. The whole camera when that is nil, or the camera is narrower.
    package static func tallCrop(camera: CGSize, size: RoomSize) -> CGRect {
        let whole = CGRect(origin: .zero, size: camera)
        guard let shape = size.tallShape, camera.width > 0, camera.height > 0 else { return whole }
        let w = min(camera.width, (camera.height * shape).rounded())
        return CGRect(x: ((camera.width - w) / 2).rounded(), y: 0, width: w, height: camera.height)
    }

    /// `frame` as a vertical expansion takes it (`tallCrop`).
    package static func tallFrame(_ frame: CGImage, size: RoomSize) -> CGImage {
        let r = tallCrop(camera: CGSize(width: frame.width, height: frame.height), size: size)
        return r.width == CGFloat(frame.width) ? frame : (frame.cropping(to: r) ?? frame)
    }

    /// The shape of the camera's picture inside an expansion: as it is for a horizontal one, cut in (`tallCrop`) for a vertical one.
    package static func shape(of camera: CGSize, tall: Bool, size: RoomSize) -> CGSize {
        tall ? tallCrop(camera: camera, size: size).size : camera
    }

    /// The color of the desk's top on the canvas: flat dark brown.
    package static let desk = SIMD3<UInt8>(64, 44, 34)
    /// How wide the desk's far edge is on the canvas: at least `least` of the canvas's width, and `past` of it beyond the frame on each side. An ordinary desk, not a slab from wall to wall.
    static let deskWidth = (least: 0.73, past: 0.05)
    /// How far down the frame the lines of the desk's sides meet, as a fraction of its height: about eye height, where a camera at a desk has its horizon.
    static let deskHorizon = 0.4

    /// The shape of the desk's top on the canvas, from the top left, starting at its far left corner and going round: the far edge lies along the frame's bottom row and a little past it on each side,
    /// the sides come toward the camera along lines from a point above the frame's middle (`deskHorizon`), out to the canvas's sides, and it fills the canvas's width below that.
    package static func deskShape(place: CGRect, size: CGSize = RoomCanvas.size) -> [CGPoint] {
        let W = Double(size.width), H = Double(size.height), b = Double(place.maxY.rounded()), cx = Double(place.midX)
        let half = min(max(deskWidth.least * W / 2, Double(place.width) / 2 + deskWidth.past * W), cx, W - cx)
        let rise = b - (Double(place.minY) + deskHorizon * Double(place.height))
        // Where the side through the far corner at `half` from the middle reaches the canvas's side, `reach` from the middle.
        func side(_ reach: Double) -> Double { half > 0 && rise > 0 ? min(H, b + rise * (reach / half - 1)) : b }
        return [CGPoint(x: cx - half, y: b), CGPoint(x: cx + half, y: b), CGPoint(x: W, y: side(W - cx)), CGPoint(x: W, y: H), CGPoint(x: 0, y: H), CGPoint(x: 0, y: side(cx))]
    }

    /// The frame at `place`; around it flat mid gray (`border`), where the model paints the room; and under it the desk's top (`deskShape`) in flat dark brown (`desk`), where it paints the desk.
    /// The brown is a guide: told in words alone, the model put the desk's far edge 10 to 60 pixels under the frame, and pulling it up bent whatever stood on the desk.
    /// Shown where the desk goes, it puts the edge on the frame's bottom row, or close under it. A brown band across the whole width gave a desk from wall to wall, which read as a fake room;
    /// the shape of an ordinary desk gives one with corners, and the floor beside it.
    /// The blurred, stretched edges used before made the model draw a fake arm in one test; with the mask, flat color worked.
    package static func canvas(frame: CGImage, place: CGRect, size: CGSize = RoomCanvas.size) -> CGImage {
        let gray = CGFloat(border) / 255
        return picture(size) { c in
            c.setFillColor(CGColor(colorSpace: GradeTools.space, components: [gray, gray, gray, 1])!)
            c.fill(CGRect(origin: .zero, size: size))
            c.setShouldAntialias(false)
            c.setFillColor(CGColor(colorSpace: GradeTools.space, components: [CGFloat(desk.x) / 255, CGFloat(desk.y) / 255, CGFloat(desk.z) / 255, 1])!)
            c.addLines(between: deskShape(place: place, size: size).map { CGPoint(x: $0.x, y: size.height - $0.y) })
            c.closePath()
            c.fillPath()
            c.draw(frame, in: flipped(place, height: size.height))
        }
    }

    /// The mask sent with the canvas, the same size: clear where the model may paint, solid black exactly over the frame at `place`, which it keeps.
    /// `white`: opaque white where it may paint, for a model that reads the mask's color (Nano Banana 3).
    package static func mask(place: CGRect, size: CGSize = RoomCanvas.size, white: Bool = false) -> CGImage {
        // Only fails for a size of zero or a lack of memory.
        let c = CGContext(data: nil, width: max(1, Int(size.width)), height: max(1, Int(size.height)), bitsPerComponent: 8, bytesPerRow: 0,
                          space: GradeTools.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setShouldAntialias(false)
        c.clear(CGRect(origin: .zero, size: size))
        if white {
            c.setFillColor(CGColor(colorSpace: GradeTools.space, components: [1, 1, 1, 1])!)
            c.fill(CGRect(origin: .zero, size: size))
        }
        c.setFillColor(CGColor(colorSpace: GradeTools.space, components: [0, 0, 0, 1])!)
        c.fill(flipped(place.integral, height: size.height))
        return c.makeImage()!
    }

    /// The frame with the blurs that cover `t` (recording seconds) drawn on it, as the picture draws them on the camera inside a room: places are fractions of the frame.
    /// The copy of the frame that leaves the Mac. Without a blur at `t`, the frame as it is.
    /// `blurs`, whose boxes are fractions of the shown frame (`frame`), as fractions of the camera picture, which sits at `camera` (pixels from the frame's top left),
    /// as the layout places it without a room: a tall or wide frame crops the camera, and in Background it floats. What lies off the camera is cut off when drawn.
    package static func inCamera(_ blurs: [Blur], camera: CGRect, frame: CGSize) -> [Blur] {
        guard camera.width > 0, camera.height > 0 else { return [] }
        let sx = frame.width / camera.width, sy = frame.height / camera.height
        return blurs.map { blur in
            var b = blur
            b.keys = blur.keys.map { key in
                let r = key.box
                return .init(at: key.at, box: .init(x: (r.x * frame.width - camera.minX) / camera.width, y: (r.y * frame.height - camera.minY) / camera.height,
                                                    width: r.width * sx, height: r.height * sy))
            }
            return b
        }
    }

    package static func withBlurs(_ frame: CGImage, _ blurs: [Blur], following: [(blur: Blur, parts: [MaskPart]?)] = [], at t: Double) -> CGImage {
        guard blurs.contains(where: { $0.covers(t) }) || !following.isEmpty else { return frame }
        let size = CGSize(width: frame.width, height: frame.height)
        return render(Blur.draw(blurs.map { ($0, nil) } + following, at: t, on: CIImage(cgImage: frame), size: size), CGRect(origin: .zero, size: size)) ?? frame
    }

    /// The room at `width`, with the frame's area filled from the room around it, heavily blurred, so no person shows.
    package static func withoutFrame(room: CGImage, place: CGRect, width: Int = 1920) -> CGImage {
        let k = CGFloat(width) / CGFloat(room.width)
        let size = CGSize(width: CGFloat(width), height: (CGFloat(room.height) * k).rounded()), full = CGRect(origin: .zero, size: size)
        let hole = flipped(CGRect(x: place.minX * k, y: place.minY * k, width: place.width * k, height: place.height * k), height: size.height)
        let scaled = picture(size) { $0.draw(room, in: full) }
        // The room with the hole clear. Blurred, each pixel is the room near it times how much room was near it; divided by that, the hole gets only the room around it.
        let outside = CIImage(cgImage: picture(size) { c in
            c.draw(scaled, in: full)
            c.clear(hole)
        })
        func blurred(_ fraction: Double) -> CIImage { outside.clampedToExtent().applyingGaussianBlur(sigma: fraction * Double(width)).cropped(to: full) }
        let base = render(blurred(0.12).unpremultiplyingAlpha().settingAlphaOne(in: full), full)
        // Smaller blurs on top, still clear deep in the hole, so the fill meets the room at the hole's edge and smooths out inward. Layered here, each made on its own.
        let layers = [0.04, 0.012, 0.004].map { render(blurred($0), full) }
        return picture(size) { c in
            c.draw(scaled, in: full)
            c.clip(to: hole)
            for layer in [base] + layers { if let layer { c.draw(layer, in: full) } }
        }
    }

    /// The room at its own size with the camera box filled as `withoutFrame` fills it, so no frame from the session it was made in shows. Outside the box, the room as it is.
    /// `keep`: the part of the box the take's camera covers, left as it is, so the camera's faded edges blend into the frame the room was made around; only the rest of the box is filled.
    /// nil: the whole box. `place` and `keep` in pixels from the top left.
    package static func emptied(room: CGImage, place: CGRect, keep: CGRect? = nil) -> CGImage {
        let size = CGSize(width: room.width, height: room.height), full = CGRect(origin: .zero, size: size)
        let kept = keep.map { $0.intersection(place) } ?? .null
        // The camera covers the whole box: nothing of the old frame shows, so the room stays exactly as it is.
        if !kept.isNull, kept.insetBy(dx: -1.5, dy: -1.5).contains(place) { return room }
        let fill = withoutFrame(room: room, place: place, width: min(room.width, 1920))
        return picture(size) { c in
            c.draw(room, in: full)
            c.clip(to: flipped(place, height: size.height))
            if !kept.isNull, !kept.isEmpty {
                // Even-odd: the box without the camera's part.
                c.addRect(flipped(place, height: size.height))
                c.addRect(flipped(kept, height: size.height))
                c.clip(using: .evenOdd)
            }
            c.draw(fill, in: full)
        }
    }

    // MARK: Lining up

    /// Where the canvas is in the model's answer, from the frame area, where both hold the same picture. nil: it isn't found.
    package static func register(canvas: CGImage, result: CGImage, place: CGRect) -> Fit? {
        let wa = min(canvas.width, 1920), f = Double(wa) / Double(canvas.width), ha = Int((Double(canvas.height) * f).rounded())
        let a = Gray(canvas, width: wa, height: ha), b = Gray(result, width: wa, height: ha)
        // The frame, less its edges and the bottom where the model draws the desk.
        let p = CGRect(x: place.minX * f, y: place.minY * f, width: place.width * f, height: place.height * f)
        let area = CGRect(x: p.minX + 0.06 * p.width, y: p.minY + 0.06 * p.height, width: 0.88 * p.width, height: 0.82 * p.height)
        guard let m = Registration.solve(a, b, areas: [area], reach: max(8, Int(0.03 * Double(ha)))) else { return nil }
        // a is the canvas at f; b is the result at (gx, gy).
        let gx = Double(wa) / Double(result.width), gy = Double(ha) / Double(result.height)
        let l00 = m.a * f / gx, l01 = m.b * f / gx, l10 = m.c * f / gy, l11 = m.d * f / gy
        let turn = (atan2(l10, l00) + atan2(-l01, l11)) / 2 * 180 / .pi
        return Fit(scaleX: hypot(l00, l10), scaleY: hypot(l01, l11), dx: m.e / gx, dy: m.f / gy, rotation: turn)
    }

    /// Within 1% of the expected scale each way, and turned less than 0.3 degrees.
    package static func acceptable(_ fit: Fit, canvas: CGSize, result: CGSize) -> Bool {
        let ex = Double(result.width / canvas.width), ey = Double(result.height / canvas.height)
        return abs(fit.scaleX / ex - 1) <= 0.01 && abs(fit.scaleY / ey - 1) <= 0.01 && abs(fit.rotation) < 0.3
    }

    /// How much better than straight a found fit must match the frame to be used: under this, the answer is taken as it came.
    static let settledBy = 0.9

    /// The fit to line the answer up by. A model that paints through a mask gives the canvas back in place, but draws the frame again a pixel or two off here and there,
    /// and `register` reads that as a small shrink or turn of the whole picture. Lined up by it, the room sits a few pixels off the frame all round, which shows as a seam,
    /// and the frame's bottom rows no longer match the canvas, which reads as a desk that is not there.
    /// So the answer laid straight over the canvas (only scaled to its size) is tried too, and wins unless `fit` leaves under `settledBy` of its difference from the canvas, inside the frame.
    package static func settled(_ fit: Fit, canvas: CGImage, result: CGImage, place: CGRect) -> Fit {
        let straight = Fit(scaleX: Double(result.width) / Double(canvas.width), scaleY: Double(result.height) / Double(canvas.height), dx: 0, dy: 0, rotation: 0)
        let size = CGSize(width: canvas.width, height: canvas.height)
        let area = CGRect(x: place.minX + 0.06 * place.width, y: place.minY + 0.06 * place.height, width: 0.88 * place.width, height: 0.82 * place.height).integral
        let w = max(1, Int(area.width) / 2), h = max(1, Int(area.height) / 2)
        guard fit != straight, let wanted = canvas.cropping(to: area) else { return fit }
        let want = rgba(wanted, width: w, height: h)
        func miss(_ f: Fit) -> Double {
            guard let part = aligned(result: result, fit: f, size: size).cropping(to: area) else { return .infinity }
            let got = rgba(part, width: w, height: h)
            var sum = 0
            for i in 0..<w * h { sum += abs(Int(got[i * 4]) - Int(want[i * 4])) + abs(Int(got[i * 4 + 1]) - Int(want[i * 4 + 1])) + abs(Int(got[i * 4 + 2]) - Int(want[i * 4 + 2])) }
            return Double(sum)
        }
        return miss(fit) < settledBy * miss(straight) ? fit : straight
    }

    /// The answer redrawn at the canvas's size, so the frame sits exactly where it was put.
    package static func aligned(result: CGImage, fit: Fit, size: CGSize = RoomCanvas.size) -> CGImage {
        // Result, y up, to result from the top, to the canvas from the top, to the canvas y up.
        let toTop = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(result.height))
        let toBottom = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)
        let edge = 32, padded = pad(result, by: edge)
        return picture(size) { c in
            c.concatenate(toTop.concatenating(fit.transform.inverted()).concatenating(toBottom))
            // Its edges stretched a little, so a few pixels of shift never leave a clear border.
            c.draw(padded, in: CGRect(x: -edge, y: -edge, width: result.width + 2 * edge, height: result.height + 2 * edge))
        }
    }

    /// Where the model's desk starts in the frame's bottom: the top of the band of rows, from the bottom up, that differ from the canvas by over 20/255. Looks at most 6% of the frame's height up. nil: under 2 rows.
    package static func deskLine(canvas: CGImage, aligned: CGImage, place: CGRect) -> Double? {
        let rows = Int(place.height * 0.06), bottom = Int(place.maxY.rounded()), w = Int(place.width.rounded())
        let band = CGRect(x: place.minX.rounded(), y: CGFloat(bottom - rows), width: CGFloat(w), height: CGFloat(rows))
        guard rows >= 2, w > 0, let c = canvas.cropping(to: band), let a = aligned.cropping(to: band) else { return nil }
        let pc = rgba(c, width: w, height: rows), pa = rgba(a, width: w, height: rows)
        var count = 0
        for y in stride(from: rows - 1, through: 0, by: -1) {
            var sum = 0
            for i in (y * w * 4)..<((y + 1) * w * 4) where i % 4 != 3 { sum += abs(Int(pc[i]) - Int(pa[i])) }
            guard Double(sum) / Double(w * 3) > 20 else { break }
            count += 1
        }
        return count >= 2 ? Double(bottom - count) : nil
    }

    /// How far under the frame's bottom edge the model's desk may start and still be pulled up to it, as a fraction of the picture's height.
    static let deskReach = 0.08
    /// How close under the frame's bottom edge a desk is taken as starting at it, as a fraction of the picture's height: nothing is pulled. With the brown band on the canvas the model's desk lands here.
    static let deskNear = 0.004

    /// Where the model's desk starts under the frame, as a row of the picture from the top, when the model first carried the frame on below its bottom edge (a sleeve, a hand).
    /// Searched from 2 rows under the frame's bottom edge down to `deskReach` of the height under it. Each row is the median over the frame's columns, red, green and blue on their own,
    /// so a mic or a hand crossing doesn't count. At each row, the mean of the next 0.5% of the height is compared with the mean of the previous 0.5%, by the color that moved most,
    /// which covers brightness too: the desk's top is the strongest step of at least 15 levels that still holds, the same way, over the 0.5% after that. nil: no such step.
    package static func deskTop(aligned: CGImage, place: CGRect) -> Int? {
        let H = aligned.height, Hd = Double(H)
        let b = Int(place.maxY.rounded()), x0 = max(0, Int(place.minX.rounded())), x1 = min(aligned.width, Int(place.maxX.rounded()))
        let half = max(1, Int((0.005 * Hd).rounded())), first = b + 2, last = min(b + Int((deskReach * Hd).rounded()), H - 2 * half)
        guard x1 > x0, first - half >= 0, last >= first else { return nil }
        let top = first - half, rows = last + 2 * half - top, w = x1 - x0
        guard let band = aligned.cropping(to: CGRect(x: x0, y: top, width: w, height: rows)) else { return nil }
        let px = rgba(band, width: w, height: rows)
        // Running sums of each row's median, so any run of rows has its mean at once.
        var sums = [SIMD3<Float>](repeating: .zero, count: rows + 1), counts = [Int](repeating: 0, count: 256)
        for y in 0..<rows {
            var median = SIMD3<Float>.zero
            for c in 0..<3 {
                for i in counts.indices { counts[i] = 0 }
                for x in 0..<w { counts[Int(px[(y * w + x) * 4 + c])] += 1 }
                var seen = 0, level = 0
                while level < 255 { seen += counts[level]; if seen > w / 2 { break }; level += 1 }
                median[c] = Float(level)
            }
            sums[y + 1] = sums[y] + median
        }
        func mean(_ from: Int) -> SIMD3<Float> { (sums[from + half] - sums[from]) / Float(half) }
        var best: (row: Int, step: Float)?
        for d in first...last {
            let i = d - top, before = mean(i - half), next = mean(i) - before, after = mean(i + half) - before
            let step = simd_reduce_max(simd_abs(next))
            guard step >= 15, simd_reduce_max(simd_abs(after)) >= 15, simd_dot(next, after) > 0 else { continue }
            if step > best?.step ?? 0 { best = (d, step) }
        }
        return best?.row
    }

    /// How much of the frame's bottom row the model must have carried on under it for its desk to be pulled up, 0...1 of the frame's columns.
    /// Over 26 answers: where it painted a sleeve or a wall on under the frame, a half to four fifths; with its desk at the frame's edge, a third at most (a mic that crosses, a sweater the wood's color).
    static let deskCarried = 0.45

    /// Whether the model carried the frame on below its bottom edge before its desk starts: in at least `deskCarried` of the frame's columns, its rows just under the edge
    /// have the color the real frame's last rows have there (within 20 levels of 255, red, green and blue each, both evened a little along the edge).
    /// `deskTop` alone can't tell: it takes the strongest step under the frame, and with a laptop, a notebook and a mic on the desk that step is their tops, not the desk's.
    /// Pulled up to the frame then, the picture under it moved up by that much, and a mic crossing the edge was cut: its knob gone, its body squared off.
    package static func carriedOn(aligned: CGImage, frame: CGImage, place: CGRect) -> Bool {
        let W = aligned.width, H = aligned.height
        let x0 = max(0, Int(place.minX.rounded())), x1 = min(W, Int(place.maxX.rounded())), b = Int(place.maxY.rounded()), bw = x1 - x0, bh = Int(place.height.rounded())
        let rows = max(2, Int((5.0 / 2160 * Double(H)).rounded())), gap = max(1, Int((3.0 / 2160 * Double(H)).rounded())), run = max(1, Int((4.0 / 3840 * Double(W)).rounded()))
        guard bw > 2 * run, bh > rows + 1, b + gap + rows <= H, let under = aligned.cropping(to: CGRect(x: x0, y: b + gap, width: bw, height: rows)) else { return false }
        let real = rgba(frame, width: bw, height: bh), model = rgba(under, width: bw, height: rows)
        // Each column's mean over the rows, then over `run` columns each way.
        func line(_ px: [UInt8], from: Int) -> [SIMD3<Float>] {
            var sums = [SIMD3<Float>](repeating: .zero, count: bw + 1)
            for x in 0..<bw {
                var v = SIMD3<Float>.zero
                for y in from..<(from + rows) { let i = (y * bw + x) * 4; v += SIMD3(Float(px[i]), Float(px[i + 1]), Float(px[i + 2])) }
                sums[x + 1] = sums[x] + v / Float(rows)
            }
            return (0..<bw).map { x in
                let from = max(0, x - run), to = min(bw, x + run + 1)
                return (sums[to] - sums[from]) / Float(to - from)
            }
        }
        let above = line(real, from: bh - 1 - rows), below = line(model, from: 0)
        let same = (0..<bw).filter { simd_reduce_max(simd_abs(above[$0] - below[$0])) < 20 }.count
        return Double(same) >= deskCarried * Double(bw)
    }

    /// How far above the frame's bottom edge the room gives way when its desk is pulled up, as a fraction of the picture's height, and as a multiple of how far the desk is pulled.
    static let liftEase = (height: 0.1, pull: 4.0)

    /// `image` with what started at row `from` (the model's desk) starting at row `to` (the frame's bottom edge), full width.
    /// From `to` down, the rows from `from` to the bottom are stretched to fill. For `ease` rows above `to`, the rows down to `from` are squeezed to fit,
    /// so the picture stays in one piece across the line: a mug or a laptop that stands on the desk beside the frame moves up with the desk, a little flatter, and is never cut through.
    /// (Stretching only the desk left their tops where they were: a mug's logo lost its top half.) Rows above that as they are. Bilinear.
    static func lift(_ image: CGImage, from: Int, to: Int, ease: Int = 0) -> CGImage {
        let w = image.width, h = image.height
        guard from > to, to >= 0, from < h else { return image }
        let source = rgba(image), n = w * 4, k = Double(h - from) / Double(h - to)
        let top = max(0, to - max(0, ease)), squeeze = to > top ? Double(from - top) / Double(to - top) : 1
        return picture(CGSize(width: w, height: h)) { c in
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let data = c.data else { return }
            let px = data.assumingMemoryBound(to: UInt8.self), stride = c.bytesPerRow
            var a = [Float](repeating: 0, count: n), b = a, out = a, low: Float = 0, high: Float = 255
            source.withUnsafeBufferPointer { s in
                guard let at = s.baseAddress else { return }
                for y in top..<h {
                    let f: Double = y < to
                        ? min(max(Double(top) + (Double(y - top) + 0.5) * squeeze - 0.5, Double(top)), Double(from))
                        : min(max(Double(from) + (Double(y - to) + 0.5) * k - 0.5, Double(from)), Double(h - 1))
                    let r0 = Int(f), r1 = min(r0 + 1, h - 1)
                    var t = Float(f - Double(r0))
                    vDSP_vfltu8(at + r0 * n, 1, &a, 1, vDSP_Length(n))
                    vDSP_vfltu8(at + r1 * n, 1, &b, 1, vDSP_Length(n))
                    vDSP_vintb(a, 1, b, 1, &t, &out, 1, vDSP_Length(n))
                    vDSP_vclip(out, 1, &low, &high, &out, 1, vDSP_Length(n))
                    vDSP_vfixru8(out, 1, px + y * stride, 1, vDSP_Length(n))
                }
            }
        }
    }

    /// A matte moved as `lift` moves the picture above row `to`: over the `ease` rows above it, the matte's rows are squeezed the same way, so what it gives up stays over what the room shows there.
    /// The rows the squeeze would bring in from under the frame, where a matte is black, take the frame's last row instead: the frame still shows down to its bottom edge.
    static func lifted(matte: CGImage, from: Int, to: Int, ease: Int) -> CGImage {
        let w = matte.width, h = matte.height, top = max(0, to - ease)
        guard from > to, to > top, to <= h else { return matte }
        var px = [UInt8](repeating: 0, count: w * h)
        func context(_ raw: UnsafeMutableRawBufferPointer) -> CGContext? {
            CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        }
        let drawn: Bool = px.withUnsafeMutableBytes { raw in
            guard let c = context(raw) else { return false }
            c.draw(matte, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return matte }
        let source = px, squeeze = Double(from - top) / Double(to - top)
        for y in top..<to {
            let f = min(max(Double(top) + (Double(y - top) + 0.5) * squeeze - 0.5, Double(top)), Double(to - 1))
            let r0 = Int(f), r1 = min(r0 + 1, to - 1), t = f - Double(r0)
            for x in 0..<w { px[y * w + x] = UInt8((Double(source[r0 * w + x]) * (1 - t) + Double(source[r1 * w + x]) * t).rounded()) }
        }
        return px.withUnsafeMutableBytes { raw in context(raw)?.makeImage() } ?? matte
    }

    /// How far under the frame's bottom edge `matchBelow` reaches, as a fraction of the picture's height.
    static let matchReach = 0.12

    /// `aligned` with what it carries on just under the frame's bottom edge (a mic, a sleeve) moved, column by column, to start where the real frame leaves it.
    /// The model redraws the frame too, a few pixels off here and there, and its continuation follows its own redraw. We show the real frame above the edge,
    /// so without this a mic would jump sideways at the edge, its knob cut.
    /// Compares the last 3% of the height above the edge, the model's redraw against the real frame scaled to `place`, in blocks 2.5% of the width apart,
    /// each seen through a window two blocks wide. A block's shift, at most 2% of the width sideways and 1% of the height up or down, is the one with the least squared difference
    /// in brightness, each window's own mean taken off so the model's light doesn't count; of equal fits the smallest wins. It is kept when it is at least 20% better than none.
    /// A block too plain to tell takes the shift of the nearest block that could, since moving a plain stretch shows nothing; with none that could, nothing moves.
    /// The shifts are smoothed (a median of 3, then 1 2 1), spread to the frame's columns, and fade to 0 over 3% of the width inside each side of the frame:
    /// nothing outside the frame's columns moves, so a mug or a laptop standing beside the frame is never bent.
    /// `measured` is the picture the model's redraw is read from, when `aligned` has since had its desk pulled up (which moves that redraw); nil: `aligned`.
    /// Row y under the edge then reads the model's picture at (x + dx w, y + dy w), bilinear, with w falling smoothly from 1 at the edge to 0 at `matchReach` under it,
    /// where the model's own picture takes over (its mic on its arm on the desk). Rows above the edge and past the reach as they are. `place` is from the top left.
    static func matchBelow(aligned: CGImage, measured: CGImage? = nil, frame: CGImage, place: CGRect) -> CGImage {
        let W = aligned.width, H = aligned.height, Wd = Double(W), Hd = Double(H)
        let x0 = Int(place.minX.rounded()), x1 = Int(place.maxX.rounded()), y0 = Int(place.minY.rounded()), b = Int(place.maxY.rounded())
        let bw = x1 - x0, bh = b - y0
        let hb = min(bh, max(2, Int((0.03 * Hd).rounded()))), step = max(4, Int((0.025 * Wd).rounded()))
        let mdx = max(1, Int((0.02 * Wd).rounded())), mdy = max(1, Int((0.01 * Hd).rounded())), reach = max(1, Int((matchReach * Hd).rounded()))
        guard x0 >= 0, x1 <= W, y0 >= 0, bw >= step, hb >= 2, b - hb - mdy >= 0, b + mdy <= H, b < H else { return aligned }
        guard measured.map({ $0.width == W && $0.height == H }) ?? true else { return aligned }
        let source = rgba(aligned), read = measured.map { rgba($0) } ?? source, real = rgba(frame, width: bw, height: bh)
        func luma(_ p: [UInt8], _ i: Int) -> Float { 0.299 * Float(p[i]) + 0.587 * Float(p[i + 1]) + 0.114 * Float(p[i + 2]) }
        // The model's brightness from `mdy` above the band to `mdy` under the edge, its sides repeated so every shift of every window stays inside.
        let P = step + mdx + 1, LW = W + 2 * P, r0 = b - hb - mdy, LH = hb + 2 * mdy
        var ai = [Float](repeating: 0, count: LW * LH), sums = [Double](repeating: 0, count: (LW + 1) * LH)
        for r in 0..<LH {
            for i in 0..<LW {
                let v = luma(read, ((r0 + r) * W + min(max(i - P, 0), W - 1)) * 4)
                ai[r * LW + i] = v
                sums[r * (LW + 1) + i + 1] = sums[r * (LW + 1) + i] + Double(v)
            }
        }
        var re = [Float](repeating: 0, count: bw * hb)
        for r in 0..<hb { for x in 0..<bw { re[r * bw + x] = luma(real, ((bh - hb + r) * bw + x) * 4) } }
        // Every shift, smallest first, so of equal fits the smallest wins (a straight up and down bar fits any dy).
        var shifts: [(dx: Int, dy: Int)] = []
        for dy in -mdy...mdy { for dx in -mdx...mdx { shifts.append((dx, dy)) } }
        shifts.sort { p, q in
            let a = abs(p.dx) + abs(p.dy), z = abs(q.dx) + abs(q.dy)
            return a != z ? a < z : abs(p.dy) != abs(q.dy) ? abs(p.dy) < abs(q.dy) : p.dx != q.dx ? p.dx < q.dx : p.dy < q.dy
        }
        let nb = max(1, Int((Double(bw) / Double(step)).rounded()))
        var found = [SIMD2<Float>?](repeating: nil, count: nb)
        ai.withUnsafeBufferPointer { a in
            guard let a = a.baseAddress else { return }
            for k in 0..<nb {
                let c = Double(x0) + (Double(k) + 0.5) * Double(bw) / Double(nb)
                let from = max(x0, Int((c - Double(step)).rounded())), to = min(x1, Int((c + Double(step)).rounded())), n = to - from, count = Double(n * hb)
                guard n >= 2 else { continue }
                var win = [Float](repeating: 0, count: n * hb)
                for r in 0..<hb { for x in 0..<n { win[r * n + x] = re[r * bw + from - x0 + x] } }
                let mean = win.reduce(0, +) / Float(win.count)
                for i in win.indices { win[i] -= mean }
                var energy: Float = 0
                for r in 0..<hb { for x in 0..<n {
                    if x + 1 < n { let g = win[r * n + x + 1] - win[r * n + x]; energy += g * g }
                    if r + 1 < hb { let g = win[(r + 1) * n + x] - win[r * n + x]; energy += g * g }
                } }
                guard energy / Float(n * hb) >= matchTexture else { continue }
                found[k] = .zero
                win.withUnsafeBufferPointer { w in
                    guard let w = w.baseAddress else { return }
                    // Squared difference with each window's mean taken off: the sum of (model - real)^2, less count times the model's mean squared, as the real window's mean is 0.
                    func error(_ dx: Int, _ dy: Int) -> Double {
                        var total = 0.0, sum = 0.0, d: Float = 0
                        for r in 0..<hb {
                            let row = mdy + dy + r, start = from + dx + P
                            vDSP_distancesq(a + row * LW + start, 1, w + r * n, 1, &d, vDSP_Length(n))
                            total += Double(d)
                            sum += sums[row * (LW + 1) + start + n] - sums[row * (LW + 1) + start]
                        }
                        let m = sum / count
                        return total - count * m * m
                    }
                    let none = error(0, 0)
                    var best = (dx: 0, dy: 0, e: none)
                    func consider(_ dx: Int, _ dy: Int) {
                        guard abs(dx) <= mdx, abs(dy) <= mdy else { return }
                        let e = error(dx, dy)
                        if e < best.e - 1e-6 * max(none, 1) { best = (dx, dy, e) }
                    }
                    // Every second shift, then the ones around the best: an edge's fit falls off steadily on each side of its place.
                    for s in shifts where s.dx % 2 == 0 && s.dy % 2 == 0 { consider(s.dx, s.dy) }
                    let coarse = best
                    for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 { consider(coarse.dx + dx, coarse.dy + dy) } }
                    if best.e <= 0.8 * none { found[k] = SIMD2(Float(best.dx), Float(best.dy)) }
                }
            }
        }
        // A plain block takes the nearest block's shift that could tell, the mean of both when as near.
        var block = [SIMD2<Float>](repeating: .zero, count: nb)
        for k in 0..<nb {
            if let f = found[k] { block[k] = f; continue }
            let left = (0..<k).last { found[$0] != nil }, right = ((k + 1)..<nb).first { found[$0] != nil }
            switch (left, right) {
            case let (l?, r?): block[k] = k - l < r - k ? found[l]! : r - k < k - l ? found[r]! : (found[l]! + found[r]!) / 2
            case let (l?, nil): block[k] = found[l]!
            case let (nil, r?): block[k] = found[r]!
            default: break
            }
        }
        guard block.contains(where: { $0 != .zero }) else { return aligned }
        func at(_ v: [SIMD2<Float>], _ i: Int) -> SIMD2<Float> { v[min(max(i, 0), v.count - 1)] }
        let median = (0..<nb).map { k in
            let a = at(block, k - 1), m = block[k], c = at(block, k + 1)
            return simd_max(simd_min(a, m), simd_min(simd_max(a, m), c))
        }
        let smooth = (0..<nb).map { (at(median, $0 - 1) + 2 * median[$0] + at(median, $0 + 1)) / 4 }
        // Per column: straight between the blocks' middles, held past the outer ones, fading to nothing at the frame's sides.
        let fade = max(1, min(0.03 * Wd, Double(bw) / 4))
        func inside(_ x: Int) -> SIMD2<Float> {
            let t = (Double(x) + 0.5 - Double(x0)) / Double(bw) * Double(nb) - 0.5, i = Int(t.rounded(.down)), f = Float(t - Double(i))
            return at(smooth, i) * (1 - f) + at(smooth, i + 1) * f
        }
        var shift = [SIMD2<Float>](repeating: .zero, count: W)
        for x in x0..<x1 {
            let t: Double = min((Double(min(x - x0, x1 - 1 - x)) + 0.5) / fade, 1), k: Double = t * t * (3 - 2 * t)
            shift[x] = inside(x) * Float(k)
        }
        return picture(CGSize(width: W, height: H)) { c in
            c.draw(aligned, in: CGRect(x: 0, y: 0, width: W, height: H))
            guard let data = c.data else { return }
            let px = data.assumingMemoryBound(to: UInt8.self), stride = c.bytesPerRow
            let right = Float(W - 1), bottom = Float(H - 1)
            for y in b..<min(b + reach, H) {
                let t = Double(y - b) / Double(reach), k: Double = 1 - t * t * (3 - 2 * t), w = Float(k)
                for x in 0..<W where shift[x] != .zero {
                    let sx: Float = Float(x) + shift[x].x * w, sy: Float = Float(y) + shift[x].y * w
                    let fx = min(max(sx, 0), right), fy = min(max(sy, 0), bottom)
                    let ix = Int(fx), iy = Int(fy), jx = min(ix + 1, W - 1), jy = min(iy + 1, H - 1), u = fx - Float(ix), v = fy - Float(iy)
                    let p00 = (iy * W + ix) * 4, p10 = (iy * W + jx) * 4, p01 = (jy * W + ix) * 4, p11 = (jy * W + jx) * 4
                    for ch in 0..<4 {
                        let top: Float = Float(source[p00 + ch]) * (1 - u) + Float(source[p10 + ch]) * u
                        let low: Float = Float(source[p01 + ch]) * (1 - u) + Float(source[p11 + ch]) * u
                        let mixed: Float = (top * (1 - v) + low * v).rounded()
                        px[y * stride + x * 4 + ch] = UInt8(min(max(mixed, 0), 255))
                    }
                }
            }
        }
    }

    /// How far under the frame's bottom edge `carryBelow` reaches, and how many rows it reads on each side of the edge, as fractions of the picture's height.
    static let carryReach = 0.2, carryBand = 4.0 / 2160
    /// How far apart two colors may be, in stops, to be the same thing carrying on.
    static let carryLike: Float = 0.2

    /// `lit` with what crosses the frame's bottom edge (a mic) given, under the edge, the tone the real frame has just above it.
    /// The model redraws the frame too, and shades what it carries on its own way: a mic a fifth darker than the real one, where the wall around it is as it was.
    /// `relight` and the cube follow the frame's light as it changes slowly from place to place, so they can't follow that, and the real frame over the model's picture showed a line across the mic.
    /// Read in cells a 960th of the width wide. For each cell along the edge: the real frame's last rows against the room's first rows under them, red, green and blue as powers of two, held to a half...double.
    /// That counts only where the model's own picture has no edge there (its rows above against its rows under, within `carryLike`): where the desk starts at the frame's bottom, nothing carries on.
    /// It then goes down row by row, each cell taking it from the cells above that are its color, four each way, so it stays inside the mic as the mic widens or leans and never reaches the desk beside it,
    /// easing to nothing by `carryReach`, where the model's own picture takes over. Rows above the edge and columns beside the frame as they are. `place` is from the top left.
    static func carryBelow(lit: CGImage, frame: CGImage, place: CGRect) -> CGImage {
        let W = lit.width, H = lit.height
        let x0 = Int(place.minX.rounded()), x1 = Int(place.maxX.rounded()), y0 = Int(place.minY.rounded()), b = Int(place.maxY.rounded())
        let bw = x1 - x0, bh = b - y0, k = max(1, W / 960), win = 4
        let band = max(2, Int((carryBand * Double(H)).rounded())), cw = bw / k, rows = min(Int(carryReach * Double(H)), H - b) / k
        guard x0 >= 0, x1 <= W, y0 >= 0, cw > 2 * win, rows >= 2, bh > band, b + band <= H else { return lit }
        let p = rgba(lit), real = rgba(frame, width: bw, height: bh)
        /// The mean color of `count` rows from row `y` of `q`, `stride` wide, for each cell of columns from column `x`.
        func cells(_ q: [UInt8], _ stride: Int, _ x: Int, _ y: Int, _ count: Int) -> [SIMD3<Float>] {
            (0..<cw).map { c in
                var sum = SIMD3<Float>(repeating: 0)
                for r in y..<y + count { for i in 0..<k { let j = (r * stride + x + c * k + i) * 4; sum += SIMD3(Float(q[j]), Float(q[j + 1]), Float(q[j + 2])) } }
                return sum / Float(count * k)
            }
        }
        func stops(_ a: SIMD3<Float>, over z: SIMD3<Float>, _ floor: Float) -> SIMD3<Float> {
            SIMD3(log2((a.x + floor) / (z.x + floor)), log2((a.y + floor) / (z.y + floor)), log2((a.z + floor) / (z.z + floor)))
        }
        /// 1 for one color, falling to nothing as they part.
        func like(_ a: SIMD3<Float>, _ z: SIMD3<Float>) -> Float {
            let d = stops(a, over: z, 16), u = (abs(d.x) + abs(d.y) + abs(d.z)) / 3 / carryLike
            return exp(-u * u)
        }
        let above = cells(real, bw, 0, bh - band, band), under = cells(p, W, x0, b, band), model = cells(p, W, x0, b - band, band)
        var gain = (0..<cw).map { simd_clamp(stops(above[$0], over: under[$0], 4), SIMD3(repeating: -1), SIMD3(repeating: 1)) }
        var sure = (0..<cw).map { like(model[$0], under[$0]) }
        // Under a hundredth of a stop nowhere along the edge: nothing to carry.
        guard (0..<cw).contains(where: { simd_reduce_max(simd_abs(gain[$0])) * sure[$0] > 0.015 }) else { return lit }
        let side = (0...win).map { d -> Float in let u = Float(d) / (Float(win) / 1.5); return exp(-u * u) }
        var field = [SIMD3<Float>](repeating: .zero, count: rows * cw), color = under
        for r in 0..<rows {
            let here = cells(p, W, x0, b + r * k, k), t = (Float(r) + 0.5) / Float(rows), fade = 1 - t * t * (3 - 2 * t)
            var next = [SIMD3<Float>](repeating: .zero, count: cw), kept = [Float](repeating: 0, count: cw)
            for c in 0..<cw {
                var sum = SIMD3<Float>(repeating: 0), total: Float = 0, best: Float = 0
                for d in -win...win {
                    let i = c + d
                    guard i >= 0, i < cw, sure[i] > 0.001 else { continue }
                    let w = like(here[c], color[i]) * side[abs(d)] * sure[i]
                    sum += gain[i] * w
                    total += w
                    best = max(best, w)
                }
                if total > 1e-4 { next[c] = sum / total; kept[c] = best }
                field[r * cw + c] = next[c] * kept[c] * fade
            }
            gain = next; sure = kept; color = here
        }
        return picture(CGSize(width: W, height: H)) { c in
            c.draw(lit, in: CGRect(x: 0, y: 0, width: W, height: H))
            guard let data = c.data else { return }
            let px = data.assumingMemoryBound(to: UInt8.self), stride = c.bytesPerRow, cell = Float(k)
            for y in b..<b + rows * k {
                let fy = min(max((Float(y - b) + 0.5) / cell - 0.5, 0), Float(rows - 1)), j = min(Int(fy), rows - 2), v = fy - Float(j)
                for x in x0..<x0 + cw * k {
                    let fx = min(max((Float(x - x0) + 0.5) / cell - 0.5, 0), Float(cw - 1)), i = min(Int(fx), cw - 2), u = fx - Float(i)
                    let top = field[j * cw + i] * (1 - u) + field[j * cw + i + 1] * u, low = field[(j + 1) * cw + i] * (1 - u) + field[(j + 1) * cw + i + 1] * u
                    let f = top * (1 - v) + low * v
                    guard simd_reduce_max(simd_abs(f)) > 0.004 else { continue }
                    let at = y * stride + x * 4
                    for ch in 0..<3 {
                        let value = ((Float(px[at + ch]) + 4) * exp2(f[ch]) - 4).rounded()
                        px[at + ch] = UInt8(min(max(value, 0), 255))
                    }
                }
            }
        }
    }

    /// The least texture, as the mean squared step in brightness between neighboring pixels, for a block to be lined up by: under it, a block is too plain to tell.
    static let matchTexture: Float = 8

    // MARK: Light

    /// A cube that moves the model's colors to the real frame's: `model` is the answer's frame area, `real` the frame.
    package static func lightCube(model: CGImage, real: CGImage) -> Data {
        transfer(model, to: real)
    }

    /// A cube that moves `reference`'s colors to `take`'s, from their rings only: the left and right 20% and the top 20%, never the middle.
    package static func matchCube(reference: CGImage, take: CGImage) -> Data {
        transfer(ring(reference), to: ring(take))
    }

    /// Lab mean and spread of `from` moved to those of `to`, each channel on its own, the spread ratio held to 0.6...1.6 as `GradeTools.matchCube` does.
    /// No tone curve: the two pictures are nearly the same, and a picture matched to itself must come back as it was.
    static func transfer(_ from: CGImage, to: CGImage) -> Data {
        typealias V = GradeTools.V
        let f = GradeTools.pixels(from).map(GradeTools.lab), t = GradeTools.pixels(to).map(GradeTools.lab)
        guard f.count > 16, t.count > 16 else { return cube { $0 } }
        func stats(_ v: [V]) -> (mean: V, spread: V) {
            let n = Float(v.count), mean = v.reduce(V.zero, +) / n
            return (mean, (v.reduce(V.zero) { $0 + ($1 - mean) * ($1 - mean) } / n).squareRoot())
        }
        let a = stats(f), b = stats(t)
        // Both spreads held to at least 0.5, so two plain pictures with the same small spread give 1, not 0.6.
        let ratio = simd_clamp(simd_max(b.spread, V(repeating: 0.5)) / simd_max(a.spread, V(repeating: 0.5)), V(repeating: 0.6), V(repeating: 1.6))
        return cube { GradeTools.fit((GradeTools.lab($0) - a.mean) * ratio + b.mean) }
    }

    /// The rings line up: within 1% in scale and 1% of the width in position.
    /// nil: could not measure, because the reference's rings are too plain to line anything up with. A take that can't be lined up with textured rings doesn't fit.
    package static func fits(reference: CGImage, take: CGImage) -> Bool? {
        let shape = Double(reference.width) / Double(max(reference.height, 1)), other = Double(take.width) / Double(max(take.height, 1))
        guard abs(other / shape - 1) <= 0.01 else { return false }
        let wa = min(reference.width, 640), ha = Int((Double(wa) / shape).rounded())
        let a = Gray(reference, width: wa, height: ha), b = Gray(take, width: wa, height: ha)
        let w = Double(wa), h = Double(ha)
        let rings = [CGRect(x: 0, y: 0, width: 0.2 * w, height: h), CGRect(x: 0.8 * w, y: 0, width: 0.2 * w, height: h), CGRect(x: 0.2 * w, y: 0, width: 0.6 * w, height: 0.2 * h)]
        let reach = max(6, Int(0.03 * w))
        guard Registration.textured(a, areas: rings, reach: reach) >= 6 else { return nil }
        guard let m = Registration.solve(a, b, areas: rings, reach: reach) else { return false }
        let center = m.apply(SIMD2(w / 2, h / 2))
        return abs(hypot(m.a, m.c) - 1) <= 0.01 && abs(hypot(m.b, m.d) - 1) <= 0.01 && abs(center.x - w / 2) <= 0.01 * w && abs(center.y - h / 2) <= 0.01 * w
    }

    /// The room lit to match (`light`, on top of `relight`), with the real frame at `place`; and the desk layer: transparent above `desk`, the lit room below it, full width.
    /// The room's edge by the frame is not evened any further: comparing the room just outside with the frame just inside brightened a wall under a ceiling the model drew along the frame's top edge, and `relight` already carries the frame's own light out.
    /// When the model carried the frame on below its bottom edge before its desk starts (`deskTop`), the desk is first pulled up to the frame's bottom edge, full width,
    /// so the camera's bottom edge meets the desk's top: arms and hands cut off by the camera go behind the desk. Only when the model did carry the frame on (`carriedOn`), and under `deskReach` only; with no step under the frame, with one within `deskNear` of it, or when `desk` says the desk already starts inside it, as it is.
    /// What stands on the desk beside the frame moves up with it (`lift`'s ease), so it is never cut along the frame's bottom row.
    /// Then what the model carries on under the frame's bottom edge is lined up with the real frame just above it (`matchBelow`), so a mic carries straight on across the edge.
    /// and, once lit, given the real frame's tone there (`carryBelow`), so no line shows across it.
    /// With `matte` (`matte(lit:real:place:)` makes one from the lit room, as it was before its desk was pulled up), the frame is drawn only where it is white, faded as it fades: the room's own picture stays in the strips the camera gives up.
    package static func layers(aligned: CGImage, frame: CGImage, place: CGRect, desk: Double?, light: Data, matte: ((CGImage) -> CGImage)? = nil) -> (room: CGImage, desk: CGImage?, matte: CGImage?) {
        let size = CGSize(width: aligned.width, height: aligned.height), full = CGRect(origin: .zero, size: size)
        let b = Int(place.maxY.rounded())
        var source = aligned, pulled: (from: Int, ease: Int)?
        if desk == nil, let d = deskTop(aligned: aligned, place: place), Double(d - b) > deskNear * size.height, Double(d - b) <= deskReach * size.height,
           carriedOn(aligned: aligned, frame: frame, place: place) {
            let ease = max(Int(liftEase.height * size.height), Int(liftEase.pull * Double(d - b)))
            source = lift(aligned, from: d, to: b, ease: ease)
            pulled = (d, ease)
        }
        source = matchBelow(aligned: source, measured: pulled == nil ? nil : aligned, frame: frame, place: place)
        func relit(_ image: CGImage) -> CGImage { render(GradeTools.apply(cube: light, to: CIImage(cgImage: image)), full) ?? image }
        // Last, what crosses the bottom edge takes the real frame's tone there: the cube and `relight` change light slowly from place to place, a mic the model shaded its own way is not that.
        let lit = carryBelow(lit: relit(source), frame: frame, place: place)
        // Where the model painted over the frame's edges is read before the desk was pulled up: pulling moves the model's own copy of the frame, which is not the model painting over it.
        // What it gives up then moves up with the picture, so a laptop the model stood in front of a corner is shown where the pulled room has it.
        let shows = matte.map { made in pulled.map { lifted(matte: made(relit(aligned)), from: $0.from, to: b, ease: $0.ease) } ?? made(lit) }
        let room = picture(size) { c in
            c.draw(lit, in: full)
            if let shows { c.clip(to: full, mask: shows) }
            c.draw(frame, in: flipped(place, height: size.height))
        }
        guard let desk else { return (room, nil, shows) }
        let under = picture(size) { c in
            c.clip(to: CGRect(x: 0, y: 0, width: size.width, height: size.height - CGFloat(desk.rounded())))
            c.draw(lit, in: full)
        }
        return (room, under, shows)
    }

    // MARK: Relight

    /// How far a thing the model drew differently may reach and still be dropped from the light, and how far out the frame's own light is carried, as fractions of the picture's height.
    static let relightPlain = 0.04, relightReach = 0.3
    /// The most the model changes the light of a place, as a power of two (0.4 is about a third brighter or darker). Over twelve rooms it changed the light by a twentieth, and all that was further off was drawn again:
    /// a doorway it closed above the frame's top, a face, a microphone. Counted as light, a redrawn doorway threw a gray smudge on the wall beside the frame.
    static let relightMost: Float = 0.4

    /// The answer lit to the real frame everywhere, from what the two share. The model draws the frame's area again nearly as it is, so the real frame over the model's, there, is the light the model changed and nothing else:
    /// a lamp it made hotter, a wall it warmed. One cube for the whole picture can't follow that.
    /// Worked out at an eighth of the size. In each cell the ratio for red, green and blue, as a power of two, held to a half...double;
    /// what is further than `relightMost` from the frame's usual ratio was drawn again, and takes the ratio around it; a median over `relightPlain` each way drops the small things the model drew differently
    /// (a mount it tidied away, an edge it moved); then it is smoothed.
    /// Outside the frame a cell takes the ratio at the nearest point of the frame, eased over `relightReach` to the middle ratio of the whole frame, so the far corners move as one.
    /// `real` is the frame as it was sent; `place` is from the top left. Encoded sRGB, 8 bits a channel.
    package static func relight(aligned: CGImage, real: CGImage, place: CGRect) -> CGImage {
        let w = aligned.width, h = aligned.height, k = 8, box = place.integral
        let bw = Int(box.width) / k, bh = Int(box.height) / k
        guard bw >= 8, bh >= 8, CGRect(x: 0, y: 0, width: w, height: h).contains(box), let inside = aligned.cropping(to: box) else { return aligned }
        let model = rgba(inside, width: bw, height: bh), frame = rgba(real, width: bw, height: bh)
        let reach = max(1, Int((relightPlain * Double(h) / Double(k)).rounded()))
        let raw = (0..<3).map { c -> [Float] in
            var p = [Float](repeating: 0, count: bw * bh)
            for i in 0..<bw * bh { p[i] = min(max(log2((Float(frame[i * 4 + c]) + 4) / (Float(model[i * 4 + c]) + 4)), -1), 1) }
            return p
        }
        // What is further than `relightMost` from the frame's usual ratio was drawn again, not lit again: it takes the light of what is around it.
        let usual = raw.map { p -> Float in p.sorted()[p.count / 2] }
        let kept = (0..<bw * bh).map { i -> Float in (0..<3).contains { abs(raw[$0][i] - usual[$0]) > relightMost } ? 0 : 1 }
        let share = smoothed(kept, width: bw, height: bh, sigma: Double(reach))
        var planes = (0..<3).map { c -> [Float] in
            let around = smoothed(zip(raw[c], kept).map { $0 * $1 }, width: bw, height: bh, sigma: Double(reach))
            let p = (0..<bw * bh).map { kept[$0] > 0 ? raw[c][$0] : share[$0] > 0.05 ? around[$0] / share[$0] : usual[c] }
            return smoothed(middles(p, width: bw, height: bh, reach: reach), width: bw, height: bh, sigma: Double(reach) / 2)
        }
        let whole = planes.map { p -> Float in p.sorted()[p.count / 2] }
        let gw = max(2, (w + k - 1) / k), gh = max(2, (h + k - 1) / k), far = relightReach * Double(h)
        let x0 = Double(box.minX), y0 = Double(box.minY), x1 = Double(box.maxX), y1 = Double(box.maxY)
        var gain = [[Float]](repeating: [Float](repeating: 1, count: gw * gh), count: 3)
        for j in 0..<gh { for i in 0..<gw {
            let x = (Double(i) + 0.5) * Double(k), y = (Double(j) + 0.5) * Double(k)
            let cx = min(max(x, x0), x1), cy = min(max(y, y0), y1), u = max(0, 1 - hypot(x - cx, y - cy) / far), weight = Float(u * u * (3 - 2 * u))
            let at = min(Int((cy - y0) / Double(k)), bh - 1) * bw + min(Int((cx - x0) / Double(k)), bw - 1)
            for c in 0..<3 { gain[c][j * gw + i] = exp2(whole[c] * (1 - weight) + planes[c][at] * weight) }
        } }
        planes = []
        return picture(CGSize(width: w, height: h)) { c in
            c.draw(aligned, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let data = c.data else { return }
            apply((gw, gh, gain), cell: k, to: data.assumingMemoryBound(to: UInt8.self), stride: c.bytesPerRow, width: w, height: h)
        }
    }

    /// Each value replaced by the middle one of its row within `reach` each way, then of its column: what is unlike its surroundings over less than half of that goes.
    static func middles(_ p: [Float], width w: Int, height h: Int, reach r: Int) -> [Float] {
        var rows = p, out = p, window = [Float]()
        for y in 0..<h { for x in 0..<w {
            window = (max(0, x - r)...min(w - 1, x + r)).map { p[y * w + $0] }
            window.sort()
            rows[y * w + x] = window[window.count / 2]
        } }
        for x in 0..<w { for y in 0..<h {
            window = (max(0, y - r)...min(h - 1, y + r)).map { rows[$0 * w + x] }
            window.sort()
            out[y * w + x] = window[window.count / 2]
        } }
        return out
    }

    /// A Gaussian blur of `sigma` cells, the edge values carried on past the edges.
    static func smoothed(_ p: [Float], width w: Int, height h: Int, sigma: Double) -> [Float] {
        let r = max(1, Int((sigma * 2.5).rounded()))
        var kernel = (-r...r).map { Float(exp(-Double($0 * $0) / (2 * sigma * sigma))) }
        let sum = kernel.reduce(0, +)
        kernel = kernel.map { $0 / sum }
        var rows = p, out = p
        for y in 0..<h { for x in 0..<w {
            var v: Float = 0
            for i in -r...r { v += kernel[i + r] * p[y * w + min(max(x + i, 0), w - 1)] }
            rows[y * w + x] = v
        } }
        for y in 0..<h { for x in 0..<w {
            var v: Float = 0
            for i in -r...r { v += kernel[i + r] * rows[min(max(y + i, 0), h - 1) * w + x] }
            out[y * w + x] = v
        } }
        return out
    }

    // MARK: How well the room joins

    /// How wide the strip read on each side of the frame's outline is, and how far along the outline it is evened, as fractions of the picture's height (5 and 16 pixels of 2160).
    static let stepStrip = 5.0 / 2160, stepRun = 16.0 / 2160

    /// How much of the frame's outline the model drew as a line, in levels of 255: in its answer, the strip just outside the frame against the strip just inside, along the top and the sides, averaged.
    /// An answer that carries the frame's walls and light on has 1 to 6: there is no line where the frame ended. One that stops them there, so the frame looks cut out and pasted in, had 8 and 12:
    /// a lamp's glow and a doorway ending at the frame's top, another wall starting at its side. Read right at the outline, so a thing that ends a little way outside the frame, as a mount does, doesn't count.
    /// The bottom edge is the desk's and is left out, with the bottom tenth of the sides, where the desk and what stands on it are.
    /// `answer` is the model's whole picture, lined up; `place` is from the top left.
    package static func step(answer: CGImage, place: CGRect) -> Double {
        let W = answer.width, H = answer.height, x0 = Int(place.minX), y0 = Int(place.minY), w = Int(place.width), h = Int(place.height) * 9 / 10
        let b = max(2, Int((stepStrip * Double(H)).rounded())), run = max(1, Int((stepRun * Double(H)).rounded()))
        // A side that is the canvas's own edge (a vertical expansion's frame spans the width) has no room beside it to read.
        let left = x0 > b, right = x0 + w + b < W
        guard w > 4 * run, h > 4 * run, y0 > b, y0 + h < H, x0 >= 0, x0 + w <= W else { return 0 }
        let p = rgba(answer)
        /// The mean color of the `b - 1` pixels from `from` on, going `by` each step, for each place along an edge.
        func strip(_ count: Int, _ at: (Int, Int) -> Int) -> [SIMD3<Float>] {
            (0..<count).map { i in
                var sum = SIMD3<Float>(repeating: 0)
                for d in 1..<b { let j = at(i, d) * 4; sum += SIMD3(Float(p[j]), Float(p[j + 1]), Float(p[j + 2])) }
                return sum / Float(b - 1)
            }
        }
        /// Evened along the edge over `run`, then the mean difference of the two sides.
        func change(_ out: [SIMD3<Float>], _ inside: [SIMD3<Float>]) -> (sum: Double, count: Int) {
            var sum = 0.0, count = 0
            var i = 0
            while i + run <= out.count {
                var a = SIMD3<Float>(repeating: 0), c = a
                for k in i..<i + run { a += out[k]; c += inside[k] }
                let d = (a - c) / Float(run)
                sum += Double(abs(d.x) + abs(d.y) + abs(d.z)) / 3
                count += 1
                i += run
            }
            return (sum, count)
        }
        var edges = [change(strip(w) { i, d in (y0 - d) * W + x0 + i }, strip(w) { i, d in (y0 + d) * W + x0 + i })]
        if left { edges.append(change(strip(h) { i, d in (y0 + i) * W + x0 - d }, strip(h) { i, d in (y0 + i) * W + x0 + d })) }
        if right { edges.append(change(strip(h) { i, d in (y0 + i) * W + x0 + w - 1 + d }, strip(h) { i, d in (y0 + i) * W + x0 + w - 1 - d })) }
        let count = edges.reduce(0) { $0 + $1.count }
        return count > 0 ? edges.reduce(0) { $0 + $1.sum } / Double(count) : 0
    }

    // MARK: Where the camera shows

    /// How far in from an edge the join may move, as a fraction of the frame's side; and how wide the fade is, in pixels of a 2160-high picture (as `SceneCompositor.feather`).
    static let matteReach = 0.08, matteFade = 24.0
    /// From the top edge the join may move further in, as a fraction of the frame's height: a doorway the model closed with its own header a little under the frame's top is then the model's down to that header,
    /// and not cut partway, the real doorway showing dark above the header the model drew.
    static let matteTop = 0.14
    /// By the frame's bottom corners the join may move further in from the left and right edges: `reach` of the frame's width, over the bottom `rows` of its height.
    /// A laptop or a mug the model stood in front of a corner of the frame is then whole, standing in front of the camera's picture as the desk does, and not cut along the frame's edge.
    static let matteCorner = (rows: 0.4, reach: 0.25)
    /// How unlike the frame the model's redraw of it must be, in levels of 255 after a small blur, to count as painted over.
    static let matteUnlike: Float = 18

    /// Where the camera's picture shows over the room: white inside the frame, fading to black at its left, right and top edges, hard along the bottom, black outside. The size of `lit`.
    /// The model is asked to leave the frame alone, and mostly does, but it sometimes paints over a strip just inside an edge: a bookshelf carried a little into the photo, a mount at the edge tidied away.
    /// There the room and the real picture disagree right at the edge, and a fade at the edge shows a line. So along each edge the fade starts where the two agree again:
    /// walking in from the edge, the first place followed by a fade's width of agreement, at most `matteReach` in, and `matteCorner` by the bottom corners. Where the model kept the frame that is the edge itself.
    /// The room's own picture shows in the strip given up, and it is the model's, so it carries on from the room with no line.
    /// `lit` is the answer lit to the frame, `real` the frame; `place` from the top left. Also gives how much was given up, 0...1 of the most there could be, to tell two answers apart.
    package static func matte(lit: CGImage, real: CGImage, place: CGRect) -> (image: CGImage, given: Double) {
        let W = lit.width, H = lit.height, box = place.integral, bw = Int(box.width), bh = Int(box.height), k = 4
        let w = bw / k, h = bh / k, fade = matteFade * Double(H) / 2160
        var left = [Double](repeating: 0, count: bh), right = left, top = [Double](repeating: 0, count: bw), given = 0.0
        if w >= 16, h >= 16, let inside = lit.cropping(to: box) {
            let a = rgba(inside, width: w, height: h), b = rgba(real, width: w, height: h)
            // Unlike: the largest difference of the three colors, each cell with its neighbors.
            var raw = [Float](repeating: 0, count: w * h)
            for i in 0..<w * h { raw[i] = max(abs(Float(a[i * 4]) - Float(b[i * 4])), abs(Float(a[i * 4 + 1]) - Float(b[i * 4 + 1])), abs(Float(a[i * 4 + 2]) - Float(b[i * 4 + 2]))) }
            let unlike = smoothed(raw, width: w, height: h, sigma: 1.5).map { $0 > matteUnlike }
            let run = max(2, Int((fade / Double(k)).rounded()))
            /// Walking in along `at(step)`, the first step followed by `run` steps of agreement, at most `most`.
            func inset(most: Int, at: (Int) -> Bool) -> Int {
                var good = 0, start = 0
                for i in 0..<most + run {
                    if at(i) { good = 0; start = i + 1 } else { good += 1; if good >= run { return min(start, most) } }
                }
                return min(start, most)
            }
            /// The widest inset within a fade's width along the edge, then evened out, so the join is a smooth line.
            func even(_ v: [Int]) -> [Double] {
                let n = v.count
                let wide = (0..<n).map { i in v[max(0, i - run)...min(n - 1, i + run)].max() ?? 0 }
                return (0..<n).map { i in let part = wide[max(0, i - run)...min(n - 1, i + run)]; return Double(part.reduce(0, +)) / Double(part.count) }
            }
            let dx = max(1, Int(matteReach * Double(w))), dy = max(1, Int(matteTop * Double(h)))
            let low = Int((1 - matteCorner.rows) * Double(h)), deep = max(dx, Int(matteCorner.reach * Double(w)))
            /// By the bottom corners, what is given up at a row is given up at every row under it: a thing that stands on the desk in front of a corner fills it from its top down to the desk,
            /// also where it happens to look like what the camera has behind it (a white mug in front of a white bowl).
            func standing(_ v: [Int]) -> [Int] {
                var v = v
                for y in max(low, 0) + 1..<h where v[y] < v[y - 1] { v[y] = v[y - 1] }
                return v
            }
            // A side that is the canvas's own edge has no room beyond it to give the picture up to: nothing is given up or faded there.
            let l = box.minX <= 0 ? [Double](repeating: 0, count: h) : even(standing((0..<h).map { y in inset(most: y >= low ? deep : dx) { $0 < w && unlike[y * w + $0] } }))
            let r = box.maxX >= CGFloat(W) ? [Double](repeating: 0, count: h) : even(standing((0..<h).map { y in inset(most: y >= low ? deep : dx) { $0 < w && unlike[y * w + (w - 1 - $0)] } }))
            let t = even((0..<w).map { x in inset(most: dy) { $0 < h && unlike[$0 * w + x] } })
            /// Read between the cells' middles, so the join is a line and not steps.
            func between(_ v: [Double], _ at: Int) -> Double {
                let f = min(max((Double(at) + 0.5) / Double(k) - 0.5, 0), Double(v.count - 1)), i = Int(f), j = min(i + 1, v.count - 1)
                return (v[i] + (v[j] - v[i]) * (f - Double(i))) * Double(k)
            }
            for y in 0..<bh { left[y] = between(l, y); right[y] = between(r, y) }
            for x in 0..<bw { top[x] = between(t, x) }
            given = min(1, (l.reduce(0, +) + r.reduce(0, +)) / Double(2 * h * dx) / 2 + t.reduce(0, +) / Double(w * dy) / 2)
        }
        var bytes = [UInt8](repeating: 0, count: W * H)
        let x0 = Int(box.minX), y0 = Int(box.minY)
        func ramp(_ d: Double) -> Double { let u = min(max(d / fade, 0), 1); return u * u * (3 - 2 * u) }
        if CGRect(x: 0, y: 0, width: W, height: H).contains(box) {
            for y in 0..<bh {
                let fromTop = Double(y) + 0.5
                for x in 0..<bw {
                    let edgeL = box.minX <= 0 ? 1 : ramp(Double(x) + 0.5 - left[y]), edgeR = box.maxX >= CGFloat(W) ? 1 : ramp(Double(bw - x) - 0.5 - right[y])
                    let v = edgeL * edgeR * ramp(fromTop - top[x])
                    bytes[(y0 + y) * W + x0 + x] = UInt8((v * 255).rounded())
                }
            }
        }
        let image = bytes.withUnsafeMutableBytes { raw -> CGImage? in
            CGContext(data: raw.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
        }
        // Only fails for a size of zero or a lack of memory.
        return (image!, given)
    }

    // MARK: Gain

    /// Multiplies each pixel's red, green and blue by the gain, spread bilinearly from the cell centers, rounded and held to 0...255. Alpha is left as it is.
    static func apply(_ gain: (width: Int, height: Int, planes: [[Float]]), cell k: Int, to px: UnsafeMutablePointer<UInt8>, stride: Int, width w: Int, height h: Int) {
        let gw = gain.width, gh = gain.height
        // Where each column falls between cell centers, for vDSP_vlint: the whole part is the center to its left, the fraction the way to the next.
        let last = Double(gw - 1) - 1e-3, cell = Double(k)
        let columns = (0..<w).map { x -> Float in Float(min(max((Double(x) + 0.5) / cell - 0.5, 0), last)) }
        var line = [Float](repeating: 0, count: gw), row = [Float](repeating: 0, count: w), value = [Float](repeating: 0, count: w)
        var low: Float = 0, high: Float = 255
        for y in 0..<h {
            let fy = min(max((Double(y) + 0.5) / cell - 0.5, 0), Double(gh - 1)), j = min(Int(fy), gh - 2)
            var ty = Float(fy - Double(j))
            let out = px + y * stride
            for c in 0..<3 {
                gain.planes[c].withUnsafeBufferPointer { p in
                    guard let at = p.baseAddress else { return }
                    vDSP_vintb(at + j * gw, 1, at + (j + 1) * gw, 1, &ty, &line, 1, vDSP_Length(gw))
                }
                vDSP_vlint(line, columns, 1, &row, 1, vDSP_Length(w), vDSP_Length(gw))
                vDSP_vfltu8(out + c, 4, &value, 1, vDSP_Length(w))
                vDSP_vmul(value, 1, row, 1, &value, 1, vDSP_Length(w))
                vDSP_vclip(value, 1, &low, &high, &value, 1, vDSP_Length(w))
                vDSP_vfixru8(value, 1, out + c, 4, vDSP_Length(w))
            }
        }
    }

    // MARK: Helpers

    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func render(_ image: CIImage, _ rect: CGRect) -> CGImage? {
        context.createCGImage(image, from: rect, format: .RGBA8, colorSpace: GradeTools.space)
    }

    /// A clear sRGB picture of `size`, drawn by `body` with y up.
    static func picture(_ size: CGSize, _ body: (CGContext) -> Void) -> CGImage {
        // Only fails for a size of zero or a lack of memory.
        let c = CGContext(data: nil, width: max(1, Int(size.width)), height: max(1, Int(size.height)), bitsPerComponent: 8, bytesPerRow: 0, space: GradeTools.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        body(c)
        return c.makeImage()!
    }

    /// A rect from the top left, in y-up coordinates.
    static func flipped(_ r: CGRect, height: CGFloat) -> CGRect { CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height) }

    /// sRGB bytes, red green blue alpha, the top row first, drawn at `width` x `height` (its own size by default).
    static func rgba(_ image: CGImage, width: Int? = nil, height: Int? = nil) -> [UInt8] {
        let w = width ?? image.width, h = height ?? image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: GradeTools.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            c.interpolationQuality = .high
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return bytes
    }

    /// `image` with its outer pixels repeated `n` more each way.
    static func pad(_ image: CGImage, by n: Int) -> CGImage {
        let w = image.width, h = image.height, W = CGFloat(w), H = CGFloat(h), N = CGFloat(n)
        return picture(CGSize(width: w + 2 * n, height: h + 2 * n)) { c in
            c.interpolationQuality = .none
            // Each piece is from the top left of `image`, drawn y up.
            func put(_ x: Int, _ y: Int, _ cw: Int, _ ch: Int, _ to: CGRect) { if let piece = image.cropping(to: CGRect(x: x, y: y, width: cw, height: ch)) { c.draw(piece, in: to) } }
            put(0, 0, 1, h, CGRect(x: 0, y: N, width: N, height: H))
            put(w - 1, 0, 1, h, CGRect(x: N + W, y: N, width: N, height: H))
            put(0, 0, w, 1, CGRect(x: N, y: N + H, width: W, height: N))
            put(0, h - 1, w, 1, CGRect(x: N, y: 0, width: W, height: N))
            put(0, 0, 1, 1, CGRect(x: 0, y: N + H, width: N, height: N))
            put(w - 1, 0, 1, 1, CGRect(x: N + W, y: N + H, width: N, height: N))
            put(0, h - 1, 1, 1, CGRect(x: 0, y: 0, width: N, height: N))
            put(w - 1, h - 1, 1, 1, CGRect(x: N + W, y: 0, width: N, height: N))
            c.draw(image, in: CGRect(x: N, y: N, width: W, height: H))
        }
    }

    /// The left and right 20% and the top 20% of a picture, as one picture: its pixels in reading order, 160 wide. Where they sit doesn't matter to the transfer, only their colors.
    static func ring(_ image: CGImage) -> CGImage {
        let w = min(160, max(image.width, 1)), px = GradeTools.pixels(image, width: w), h = px.count / w
        var kept: [GradeTools.V] = []
        for y in 0..<h { for x in 0..<w where x < w / 5 || x >= w - w / 5 || y < h / 5 { kept.append(px[y * w + x]) } }
        let rows = max(1, kept.count / w)
        var bytes = [UInt8](repeating: 255, count: w * rows * 4)
        for i in 0..<min(kept.count, w * rows) { for j in 0..<3 { bytes[i * 4 + j] = UInt8((kept[i][j] * 255).rounded()) } }
        return picture(CGSize(width: w, height: rows)) { c in
            guard let data = c.data else { return }
            let to = data.assumingMemoryBound(to: UInt8.self)
            for y in 0..<rows { for x in 0..<(w * 4) { to[y * c.bytesPerRow + x] = bytes[y * w * 4 + x] } }
        }
    }

    /// A function of one color as the cube data `GradeTools.apply(cube:to:)` takes, the same as `GradeTools.cube(_:)` makes: 33 points each way, red fastest, RGBA floats.
    static func cube(_ f: (GradeTools.V) -> GradeTools.V) -> Data {
        let n = GradeTools.points
        var floats = [Float](repeating: 1, count: n * n * n * 4), i = 0
        for b in 0..<n { for g in 0..<n { for r in 0..<n {
            let o = GradeTools.clamp(f(GradeTools.V(Float(r), Float(g), Float(b)) / Float(n - 1)))
            floats[i] = o.x; floats[i + 1] = o.y; floats[i + 2] = o.z
            i += 4
        } } }
        return floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

// MARK: Registration

extension RoomCanvas {
    /// A picture's brightness, 0 to 1, the top row first. Pixel (x, y) covers x...x+1, y...y+1.
    struct Gray {
        let width: Int, height: Int
        var v: [Float]

        init(width: Int, height: Int, v: [Float]) {
            self.width = width
            self.height = height
            self.v = v
        }

        init(_ image: CGImage, width: Int, height: Int) {
            let px = RoomCanvas.rgba(image, width: width, height: height)
            self.width = width
            self.height = height
            let count = width * height
            var r = [Float](repeating: 0, count: count), g = r, b = r
            px.withUnsafeBufferPointer { p in
                guard let at = p.baseAddress, count > 0 else { return }
                vDSP_vfltu8(at, 4, &r, 1, vDSP_Length(count))
                vDSP_vfltu8(at + 1, 4, &g, 1, vDSP_Length(count))
                vDSP_vfltu8(at + 2, 4, &b, 1, vDSP_Length(count))
            }
            v = vDSP.add(multiplication: (b, 0.0722 / 255), vDSP.add(multiplication: (g, 0.7152 / 255), vDSP.multiply(0.2126 / 255, r)))
        }

        /// Half the size each way, each pixel the mean of four.
        func half() -> Gray {
            let w = width / 2, h = height / 2
            var out = [Float](repeating: 0, count: w * h)
            for y in 0..<h { for x in 0..<w {
                let i = 2 * y * width + 2 * x
                out[y * w + x] = (v[i] + v[i + 1] + v[i + width] + v[i + width + 1]) / 4
            } }
            return Gray(width: w, height: h, v: out)
        }

        /// Bilinear, at a point (pixel centers are at +0.5), held at the edges.
        func sample(_ x: Double, _ y: Double) -> Float {
            let fx = min(max(x - 0.5, 0), Double(width - 1)), fy = min(max(y - 0.5, 0), Double(height - 1))
            let x0 = min(Int(fx), width - 2), y0 = min(Int(fy), height - 2), tx = Float(fx - Double(x0)), ty = Float(fy - Double(y0))
            let i = y0 * width + x0
            let top = v[i] + (v[i + 1] - v[i]) * tx, low = v[i + width] + (v[i + width + 1] - v[i + width]) * tx
            return top + (low - top) * ty
        }
    }

    /// x' = a x + b y + e, y' = c x + d y + f.
    struct Affine {
        var a = 1.0, b = 0.0, c = 0.0, d = 1.0, e = 0.0, f = 0.0

        func apply(_ p: SIMD2<Double>) -> SIMD2<Double> { SIMD2(a * p.x + b * p.y + e, c * p.x + d * p.y + f) }

        typealias Pair = (from: SIMD2<Double>, to: SIMD2<Double>)

        /// Least squares, dropping pairs that miss by more than `within` (or three times the median miss) until it settles. nil: under 6 pairs, or under 40% of them, agree.
        static func fit(_ pairs: [Pair], within: Double) -> Affine? {
            var use = pairs
            for _ in 0..<5 {
                guard use.count >= 6, let m = squares(use) else { return nil }
                let misses = use.map { simd_distance(m.apply($0.from), $0.to) }.sorted()
                let limit = max(within, 3 * misses[misses.count / 2])
                let next = pairs.filter { simd_distance(m.apply($0.from), $0.to) <= limit }
                if next.count == use.count { break }
                use = next
            }
            guard use.count >= max(6, pairs.count * 2 / 5) else { return nil }
            return squares(use)
        }

        static func squares(_ pairs: [Pair]) -> Affine? {
            let n = Double(pairs.count), p0 = pairs.reduce(SIMD2<Double>.zero) { $0 + $1.from } / n, q0 = pairs.reduce(SIMD2<Double>.zero) { $0 + $1.to } / n
            var xx = 0.0, xy = 0.0, yy = 0.0, xu = 0.0, yu = 0.0, xv = 0.0, yv = 0.0
            for (p, q) in pairs {
                let s = p - p0, t = q - q0
                xx += s.x * s.x; xy += s.x * s.y; yy += s.y * s.y
                xu += s.x * t.x; yu += s.y * t.x; xv += s.x * t.y; yv += s.y * t.y
            }
            let det = xx * yy - xy * xy
            guard det > 1e-9 * max(xx * yy, 1) else { return nil }
            let a = (xu * yy - yu * xy) / det, b = (yu * xx - xu * xy) / det, c = (xv * yy - yv * xy) / det, d = (yv * xx - xv * xy) / det
            return Affine(a: a, b: b, c: c, d: d, e: q0.x - a * p0.x - b * p0.y, f: q0.y - c * p0.x - d * p0.y)
        }
    }

    /// Finds the affine that takes points in `a` to the same picture in `b`, from many small patches: first at a quarter size, then full, then polished.
    enum Registration {
        static func solve(_ a: Gray, _ b: Gray, areas: [CGRect], reach: Int) -> Affine? {
            // A quarter the size: whole-pixel matches, far.
            let a4 = a.half().half(), b4 = b.half().half(), n4 = 12, r4 = reach / 4 + 2
            var pairs: [Affine.Pair] = []
            for (x, y) in spots(areas.map { $0.applying(CGAffineTransform(scaleX: 0.25, y: 0.25)) }, in: a4, size: n4, margin: r4 + 1, most: 10) {
                if let u = find(a4, b4, x: x, y: y, size: n4, guess: (0, 0), reach: r4, least: 0.5) {
                    let p = SIMD2(Double(x), Double(y)) + Double(n4) / 2
                    pairs.append(((p) * 4, (p + u) * 4))
                }
            }
            guard var m = Affine.fit(pairs, within: 4) else { return nil }
            // Full size, near where the quarter said, to a fraction of a pixel.
            let n = patch, patches = spots(areas, in: a, size: n, margin: reach + 2, most: 14)
            pairs = []
            for (x, y) in patches {
                let p = SIMD2(Double(x), Double(y)) + Double(n) / 2, guess = (m.apply(p) - p).rounded(.toNearestOrEven)
                guard let u = find(a, b, x: x, y: y, size: n, guess: (Int(guess.x), Int(guess.y)), reach: 3, least: 0.6) else { continue }
                pairs.append((p, p + u))
            }
            guard let fine = Affine.fit(pairs, within: 1) else { return nil }
            m = fine
            // Polish: each patch's leftover shift against `b` drawn through m.
            for _ in 0..<3 {
                let more = patches.compactMap { polish(a, b, x: $0.0, y: $0.1, size: n, through: m) }
                guard let next = Affine.fit(more, within: 0.5) else { break }
                m = next
            }
            return m
        }

        /// The side of a patch at full size.
        static let patch = 32
        /// A patch whose brightness varies less than this, as a standard deviation, is too plain to match.
        static let plain: Float = 0.004

        /// How many full-size patches in `areas` have enough in them to match: the ones `solve` can use.
        static func textured(_ a: Gray, areas: [CGRect], reach: Int) -> Int {
            spots(areas, in: a, size: patch, margin: reach + 2, most: 14).filter { x, y in
                var s: Float = 0, ss: Float = 0
                for j in 0..<patch { for i in 0..<patch { let q = a.v[(y + j) * a.width + x + i]; s += q; ss += q * q } }
                let n = Float(patch * patch)
                return (ss / n - (s / n) * (s / n)).squareRoot() > plain
            }.count
        }

        /// Top left corners of patches tiling `areas`, at most `most` each way per area, each `margin` inside the picture.
        static func spots(_ areas: [CGRect], in g: Gray, size n: Int, margin: Int, most: Int) -> [(Int, Int)] {
            var out: [(Int, Int)] = []
            let bounds = CGRect(x: margin, y: margin, width: g.width - 2 * margin - n, height: g.height - 2 * margin - n)
            for r in areas {
                let fit = CGRect(x: r.minX, y: r.minY, width: r.width - CGFloat(n), height: r.height - CGFloat(n)).intersection(bounds)
                guard !fit.isNull, fit.width >= 0, fit.height >= 0 else { continue }
                let cols = min(most, Int(fit.width) / n + 1), rows = min(most, Int(fit.height) / n + 1)
                for j in 0..<rows { for i in 0..<cols {
                    let x = cols == 1 ? fit.midX : fit.minX + fit.width * CGFloat(i) / CGFloat(cols - 1)
                    let y = rows == 1 ? fit.midY : fit.minY + fit.height * CGFloat(j) / CGFloat(rows - 1)
                    out.append((Int(x), Int(y)))
                } }
            }
            return out
        }

        /// Where the n x n patch of `a` at (x, y) is in `b`, as a shift, searched `reach` pixels around `guess`. nil: flat, no clear peak, or the peak at the search's edge.
        static func find(_ a: Gray, _ b: Gray, x: Int, y: Int, size n: Int, guess: (Int, Int), reach: Int, least: Float) -> SIMD2<Double>? {
            let count = Float(n * n)
            var t = [Float](repeating: 0, count: n * n)
            for j in 0..<n { for i in 0..<n { t[j * n + i] = a.v[(y + j) * a.width + x + i] } }
            let mean = t.reduce(0, +) / count
            for i in t.indices { t[i] -= mean }
            let norm = sqrtf(t.reduce(0) { $0 + $1 * $1 })
            guard norm / sqrtf(count) > plain else { return nil }
            let side = 2 * reach + 1
            var score = [Float](repeating: -2, count: side * side)
            t.withUnsafeBufferPointer { tp in b.v.withUnsafeBufferPointer { bp in
                guard let tb = tp.baseAddress, let bb = bp.baseAddress else { return }
                for oy in -reach...reach { for ox in -reach...reach {
                    let bx = x + guess.0 + ox, by = y + guess.1 + oy
                    guard bx >= 0, by >= 0, bx + n <= b.width, by + n <= b.height else { continue }
                    var s: Float = 0, ss: Float = 0, st: Float = 0, r: Float = 0
                    for j in 0..<n {
                        let row = bb + (by + j) * b.width + bx
                        vDSP_sve(row, 1, &r, vDSP_Length(n)); s += r
                        vDSP_svesq(row, 1, &r, vDSP_Length(n)); ss += r
                        vDSP_dotpr(row, 1, tb + j * n, 1, &r, vDSP_Length(n)); st += r
                    }
                    let spread = ss - s * s / count
                    guard spread > 1e-9 else { continue }
                    score[(oy + reach) * side + ox + reach] = st / (norm * sqrtf(spread))
                } }
            } }
            guard let best = score.indices.max(by: { score[$0] < score[$1] }) else { return nil }
            let bx = best % side, by = best / side
            guard score[best] >= least, bx > 0, by > 0, bx < side - 1, by < side - 1 else { return nil }
            func peak(_ l: Float, _ c: Float, _ r: Float) -> Double {
                let d = l - 2 * c + r
                return l < -1 || r < -1 || d >= 0 ? 0 : min(max(Double((l - r) / (2 * d)), -0.5), 0.5)
            }
            let px = peak(score[best - 1], score[best], score[best + 1]), py = peak(score[best - side], score[best], score[best + side])
            return SIMD2(Double(guess.0 + bx - reach) + px, Double(guess.1 + by - reach) + py)
        }

        /// The patch's place in `b` after one step of Lucas-Kanade against `b` drawn through m, brightness and contrast evened out. nil: flat, or it moved too far.
        static func polish(_ a: Gray, _ b: Gray, x: Int, y: Int, size n: Int, through m: Affine) -> Affine.Pair? {
            var t = [Float](repeating: 0, count: n * n), s = t, gx = t, gy = t
            for j in 0..<n { for i in 0..<n {
                let k = j * n + i, at = (y + j) * a.width + x + i
                t[k] = a.v[at]
                gx[k] = (a.v[at + 1] - a.v[at - 1]) / 2
                gy[k] = (a.v[at + a.width] - a.v[at - a.width]) / 2
                let q = m.apply(SIMD2(Double(x + i) + 0.5, Double(y + j) + 0.5))
                s[k] = b.sample(q.x, q.y)
            } }
            let count = Float(n * n), mt = t.reduce(0, +) / count, ms = s.reduce(0, +) / count
            let dt = sqrtf(t.reduce(0) { $0 + ($1 - mt) * ($1 - mt) }), ds = sqrtf(s.reduce(0) { $0 + ($1 - ms) * ($1 - ms) })
            guard dt > 1e-4, ds > 1e-4 else { return nil }
            var hxx: Float = 0, hxy: Float = 0, hyy: Float = 0, bx: Float = 0, by: Float = 0
            for k in 0..<(n * n) {
                let r = (t[k] - mt) - (s[k] - ms) * dt / ds
                hxx += gx[k] * gx[k]; hxy += gx[k] * gy[k]; hyy += gy[k] * gy[k]
                bx += gx[k] * r; by += gy[k] * r
            }
            let det = hxx * hyy - hxy * hxy
            guard det > 1e-12 else { return nil }
            let v = SIMD2(Double((hyy * bx - hxy * by) / det), Double((hxx * by - hxy * bx) / det))
            guard simd_length(v) < 1.5 else { return nil }
            let p = SIMD2(Double(x), Double(y)) + Double(n) / 2
            return (p, m.apply(p + v))
        }
    }
}
