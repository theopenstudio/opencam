import Accelerate
import CoreGraphics

/// Follows a small patch of a screen from one picture to the next, on brightness only: still, scrolled, dragged, or gone.
struct KeyFollow {
    /// Brightness, one byte a pixel.
    struct Gray {
        var pixels: [UInt8]
        let width: Int, height: Int, stride: Int

        init(pixels: [UInt8], width: Int, height: Int, stride: Int) { (self.pixels, self.width, self.height, self.stride) = (pixels, width, height, stride) }

        /// A copy of a plane in memory, as it is or at half its size with each four pixels averaged.
        init(_ base: UnsafeRawPointer, width: Int, height: Int, rowBytes: Int, halved: Bool) {
            let w = halved ? width / 2 : width, h = halved ? height / 2 : height
            (self.width, self.height, stride) = (w, h, w)
            pixels = [UInt8](unsafeUninitializedCapacity: w * h) { out, n in
                n = w * h
                let from = UnsafeMutableRawPointer(mutating: base)
                guard halved else {
                    for y in 0..<h { memcpy(out.baseAddress! + y * w, from + y * rowBytes, w) }
                    return
                }
                // The four corners of each square apart, then their mean. Accelerate is fast in any build.
                var planes = [UInt8](repeating: 0, count: w * h * 4)
                planes.withUnsafeMutableBytes { p in
                    var all = (0..<4).map { vImage_Buffer(data: p.baseAddress! + $0 * w * h, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w) }
                    all.withUnsafeMutableBufferPointer { b in
                        for row in 0..<2 {
                            var sources: [UnsafeRawPointer?] = [UnsafeRawPointer(from + row * rowBytes), UnsafeRawPointer(from + row * rowBytes + 1)]
                            var targets: [UnsafePointer<vImage_Buffer>?] = [UnsafePointer(b.baseAddress! + row * 2), UnsafePointer(b.baseAddress! + row * 2 + 1)]
                            vImageConvert_ChunkyToPlanar8(&sources, &targets, 2, 2, vImagePixelCount(w), vImagePixelCount(h), rowBytes * 2, vImage_Flags(kvImageNoFlags))
                        }
                        var target = vImage_Buffer(data: out.baseAddress!, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w)
                        var sources: [UnsafePointer<vImage_Buffer>?] = (0..<4).map { UnsafePointer(b.baseAddress! + $0) }
                        var targets: [UnsafePointer<vImage_Buffer>?] = [withUnsafeMutablePointer(to: &target) { UnsafePointer($0) }]
                        let ones: [Int16] = [1, 1, 1, 1]
                        var half: Int32 = 2
                        vImageMatrixMultiply_Planar8(&sources, &targets, 4, 1, ones, 4, nil, &half, vImage_Flags(kvImageNoFlags))
                    }
                }
            }
        }
    }

    private static let tileWide = 16, tileHigh = 8, textured = 32, near = 10

    private struct Tile { let x: Int, y: Int, width: Int, height: Int }
    private struct Sample { let x: Int, y: Int, value: UInt8 }

    /// The patch as it would look after a move by an even (0) or an odd (1) number of pixels, which matters at half size.
    private struct Look {
        let phaseX: Int, phaseY: Int, pixels: [UInt8], tiles: [Tile], samples: [Sample]
    }

    private let scale: Int, wide: Int, high: Int
    private let looks: [Look]
    /// Where it is, in the full picture's pixels.
    private(set) var box: CGRect
    private var x: Int, y: Int, speed = (x: 0, y: 0)

    /// `full` is the picture at its own size. `scale` 2: what it is followed on is half that. nil: there is nothing to tell it by.
    init?(_ full: Gray, box: CGRect, scale: Int) {
        let x0 = max(0, Int(box.minX.rounded(.down))), y0 = max(0, Int(box.minY.rounded(.down)))
        let w = min(full.width, Int(box.maxX.rounded(.up))) - x0, h = min(full.height, Int(box.maxY.rounded(.up))) - y0
        guard w >= 8 * scale, h >= 6 * scale else { return nil }
        self.scale = scale
        (x, y) = (x0, y0)
        self.box = CGRect(x: x0, y: y0, width: w, height: h)
        let wide = w / scale, high = h / scale
        (self.wide, self.high) = (wide, high)
        var looks: [Look] = []
        for py in 0..<scale { for px in 0..<scale {
            var p = [UInt8](repeating: 0, count: wide * high)
            for j in 0..<high { for i in 0..<wide {
                let sx = min(x0 + px + i * scale, full.width - scale), sy = min(y0 + py + j * scale, full.height - scale), at = sy * full.stride + sx
                p[j * wide + i] = scale == 1 ? full.pixels[at] : UInt8((Int(full.pixels[at]) + Int(full.pixels[at + 1]) + Int(full.pixels[at + full.stride]) + Int(full.pixels[at + full.stride + 1]) + 2) / 4)
            } }
            var tiles: [Tile] = [], samples: [Sample] = []
            var ty = 0
            while ty < high {
                let th = min(Self.tileHigh, high - ty)
                var tx = 0
                while tx < wide {
                    let tw = min(Self.tileWide, wide - tx)
                    var low = 255, top = 0, total = 0
                    for j in ty..<ty + th { for i in tx..<tx + tw {
                        let v = Int(p[j * wide + i])
                        low = min(low, v)
                        top = max(top, v)
                        total += v
                    } }
                    if tw >= 4, th >= 3, top - low >= Self.textured {
                        tiles.append(Tile(x: tx, y: ty, width: tw, height: th))
                        // Its ink: what stands out most. A blank place never has it.
                        let paper = total / (tw * th)
                        var ink = (x: tx, y: ty, by: -1)
                        for j in ty..<ty + th { for i in tx..<tx + tw {
                            let d = abs(Int(p[j * wide + i]) - paper)
                            if d > ink.by { ink = (i, j, d) }
                        } }
                        samples.append(Sample(x: ink.x, y: ink.y, value: p[ink.y * wide + ink.x]))
                    }
                    tx += Self.tileWide
                }
                ty += Self.tileHigh
            }
            guard !tiles.isEmpty else { return nil }
            // Spread over the patch, and no more than are needed.
            let step = max(1, samples.count / 16)
            samples = stride(from: 0, to: samples.count, by: step).map { samples[$0] }
            looks.append(Look(phaseX: px, phaseY: py, pixels: p, tiles: tiles, samples: samples))
        } }
        self.looks = looks
    }

    /// `typed`: how far the last tile that matches reaches, and where the first blank one begins.
    private struct Score { var matched = 0, flat = 0, seen = 0, lastMatch = 0, firstFlat = Int.max
        var share: Double { seen == 0 ? 0 : Double(matched) / Double(seen) }
    }

    // The loops below are written with `while`, bytes and Accelerate: so they are fast in a build that is not optimized too.

    /// Whether it is worth a full compare: most of a few pixels are as they were.
    private func glance(_ l: Look, _ p: UnsafePointer<UInt8>, _ g: Gray, _ px: Int, _ py: Int) -> Bool {
        var bad = 0, seen = 0, n = 0
        let count = l.samples.count, most = count / 2
        while n < count {
            let s = l.samples[n]
            n &+= 1
            let x = px &+ s.x, y = py &+ s.y
            if x < 0 || y < 0 || x >= g.width || y >= g.height { continue }
            seen &+= 1
            let v = p[y &* g.stride &+ x]
            if (v > s.value ? v &- s.value : s.value &- v) > 40 { bad &+= 1; if bad > most { return false } }
        }
        return seen > 0 && bad &* 2 <= seen
    }

    private func compare(_ l: Look, _ p: UnsafePointer<UInt8>, _ g: Gray, _ px: Int, _ py: Int) -> Score {
        var score = Score()
        // Room for a row of a tile: the picture's, the patch's and what is between them.
        let rows = UnsafeMutablePointer<Float>.allocate(capacity: Self.tileWide * 3)
        defer { rows.deallocate() }
        let there = rows, here = rows + Self.tileWide, gap = rows + Self.tileWide * 2
        l.pixels.withUnsafeBufferPointer { mine in
            let mine = mine.baseAddress!
            var n = 0
            let tiles = l.tiles.count
            while n < tiles {
                let t = l.tiles[n]
                n &+= 1
                let x0 = max(t.x, -px), x1 = min(t.x + t.width, g.width - px), y0 = max(t.y, -py), y1 = min(t.y + t.height, g.height - py)
                if x1 - x0 < 4 || y1 - y0 < 3 { continue }
                let count = vDSP_Length(x1 - x0)
                var sum: Float = 0, low: Float = 255, top: Float = 0, one: Float = 0
                var j = y0
                while j < y1 {
                    vDSP_vfltu8(p + ((py + j) * g.stride + px + x0), 1, there, 1, count)
                    vDSP_vfltu8(mine + (j * wide + x0), 1, here, 1, count)
                    vDSP_vsub(here, 1, there, 1, gap, 1, count)
                    vDSP_svemg(gap, 1, &one, count)
                    sum += one
                    vDSP_minv(there, 1, &one, count)
                    if one < low { low = one }
                    vDSP_maxv(there, 1, &one, count)
                    if one > top { top = one }
                    j &+= 1
                }
                score.seen += 1
                // Where there is nothing now, nothing of it is left, however little it had.
                if top - low < Float(Self.textured) {
                    score.flat += 1
                    score.firstFlat = min(score.firstFlat, t.x)
                } else if sum <= Float(Self.near * (x1 - x0) * (y1 - y0)) {
                    score.matched += 1
                    score.lastMatch = max(score.lastMatch, t.x)
                }
            }
        }
        // Mostly off the picture is not seen.
        if score.seen * 3 < l.tiles.count { score = Score() }
        return score
    }

    private struct Place { var x: Int, y: Int, share: Double, far: Int }

    /// The best of the places in these ranges of the followed picture, at least `least` of it matching. Nearest to where it was heading wins a draw.
    private func best(_ p: UnsafePointer<UInt8>, _ g: Gray, xs: (Look) -> ClosedRange<Int>, ys: (Look) -> ClosedRange<Int>, only: (Look) -> Bool = { _ in true }, least: Double) -> Place? {
        let toX = x + speed.x, toY = y + speed.y
        var best: Place?
        for l in looks where only(l) {
            let xr = xs(l), yr = ys(l)
            var py = yr.lowerBound
            let lastY = yr.upperBound, firstX = xr.lowerBound, lastX = xr.upperBound
            while py <= lastY {
                var px = firstX
                while px <= lastX {
                    if glance(l, p, g, px, py) {
                        let s = compare(l, p, g, px, py).share
                        if s >= least {
                            let atX = px * scale - l.phaseX, atY = py * scale - l.phaseY, far = abs(atX - toX) + abs(atY - toY)
                            if best.map({ s > $0.share + 0.001 || s >= $0.share - 0.001 && far < $0.far }) ?? true { best = Place(x: atX, y: atY, share: s, far: far) }
                        }
                    }
                    px &+= 1
                }
                py &+= 1
            }
        }
        return best
    }

    private func half(_ v: Int, _ phase: Int) -> Int { (v + phase) / scale }

    /// Where it is in the next picture, or nil when it is gone.
    mutating func find(in g: Gray) -> CGRect? {
        guard let at = g.pixels.withUnsafeBufferPointer({ search($0.baseAddress!, g) }) else { return nil }
        speed = (at.x - x, at.y - y)
        (x, y) = (at.x, at.y)
        box.origin = CGPoint(x: x, y: y)
        return box
    }

    private func search(_ p: UnsafePointer<UInt8>, _ g: Gray) -> (x: Int, y: Int)? {
        // The look that sits on a whole followed pixel where it is now.
        let ex = scale == 1 ? 0 : x & 1, ey = scale == 1 ? 0 : y & 1
        let still = looks[ey * scale + ex], sx = half(x, ex), sy = half(y, ey), here = compare(still, p, g, sx, sy)
        if here.share >= 0.75 { return (x, y) }
        let toX = (x + speed.x) / scale, toY = (y + speed.y) / scale
        if speed != (0, 0), let b = best(p, g, xs: { _ in toX - 3...toX + 3 }, ys: { _ in toY - 3...toY + 3 }, least: 0.75) { return (b.x, b.y) }
        let allY = -high * 2 / 3...max(-high * 2 / 3, g.height - high / 3), allX = -wide * 2 / 3...max(-wide * 2 / 3, g.width - wide / 3)
        // Straight up or down, then straight sideways.
        if let b = best(p, g, xs: { l in let c = half(x, l.phaseX); return c...c }, ys: { _ in allY }, only: { $0.phaseX == ex }, least: 0.5) { return (b.x, b.y) }
        if let b = best(p, g, xs: { _ in allX }, ys: { l in let c = half(y, l.phaseY); return c...c }, only: { $0.phaseY == ey }, least: 0.5) { return (b.x, b.y) }
        // Close by and clearly it: a window that began to move.
        if g.width > wide, g.height > high {
            let reach = 80 / scale, cx = min(max(toX, 0), g.width - wide), cy = min(max(toY, 0), g.height - high)
            if let b = best(p, g, xs: { _ in max(0, cx - reach)...min(g.width - wide, cx + reach) }, ys: { _ in max(0, cy - reach)...min(g.height - high, cy + reach) }, least: 0.75) { return (b.x, b.y) }
        }
        // A cursor over it, or it is still being typed or was not all there yet.
        if here.share >= 0.25 || // Typed so far: what is there is on the left, and the rest is blank.
            here.matched > 0 && (here.matched + here.flat) * 10 >= here.seen * 9 && here.lastMatch <= here.firstFlat { return (x, y) }
        // Anywhere: a window dragged.
        if g.width > wide, g.height > high, let b = best(p, g, xs: { _ in 0...g.width - wide }, ys: { _ in 0...g.height - high }, least: 0.5) { return (b.x, b.y) }
        return nil
    }
}
