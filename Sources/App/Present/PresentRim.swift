import AppKit

/// A thin line of soft moving color around the edge of a monitor.
///
/// All of it is Core Animation: macOS turns the colors by itself, and OpenCam does nothing for each frame. Only four narrow strips along the edges are drawn, never the middle.
/// The four show parts of the same turning wheel of colors, so the line has no seams.
final class PresentRim: NSView {
    /// How deep the glow goes, and how round the corners are.
    static let depth = 26.0, corner = 20.0
    /// Seconds for one time around.
    static let turn = 14.0
    private static let colors: [UInt32] = [0xff6fae, 0xffa66b, 0xffd58a, 0x8ce0d0, 0x5cc3ff, 0x7b8cff, 0xb57bff, 0xff6fae]

    /// Reduce Motion: the colors stand still.
    let isStill: Bool
    private var strips: [(clip: CALayer, wheel: CAGradientLayer, shine: CAGradientLayer, ring: CALayer)] = []

    init(still: Bool) {
        isStill = still
        super.init(frame: CGRect(x: 0, y: 0, width: 800, height: 500))
        wantsLayer = true
        for _ in 0..<4 {
            let clip = CALayer(), wheel = Self.wheel(Self.colors.map { NSColor(rgb: $0).cgColor }), ring = CALayer()
            // Two brighter places that go the other way around. That is the glimmer.
            let shine = Self.wheel([0, 0.75, 0, 0, 0.6, 0, 0].map { NSColor.white.withAlphaComponent($0).cgColor })
            clip.masksToBounds = true
            ring.contents = Self.glow
            ring.contentsScale = 2
            ring.contentsCenter = CGRect(x: 0.5, y: 0.5, width: 0, height: 0)
            clip.addSublayer(wheel)
            clip.addSublayer(shine)
            clip.mask = ring
            layer?.addSublayer(clip)
            strips.append((clip, wheel, shine, ring))
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private static func wheel(_ colors: [CGColor]) -> CAGradientLayer {
        let new = CAGradientLayer()
        new.type = .conic
        new.colors = colors
        new.startPoint = CGPoint(x: 0.5, y: 0.5)
        new.endPoint = CGPoint(x: 0.5, y: 0)
        return new
    }

    /// How much of the color shows: a thin bright line at the very edge, then a glow that is gone within a finger's width.
    /// Drawn once and small. Its middle is stretched to the size of the monitor, and its corners stay as they are.
    private static let glow: CGImage? = {
        let half = Int(depth + corner) * 2, side = half * 2
        var alphas = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                // How far inside the rounded edge it is, in points. Outside of the round corner is below zero.
                let across = min(Double(x), Double(side - 1 - x)) / 2 + 0.25, up = min(Double(y), Double(side - 1 - y)) / 2 + 0.25
                let cx = corner - across, cy = corner - up
                let inside = cx > 0 && cy > 0 ? corner - (cx * cx + cy * cy).squareRoot() : min(across, up)
                let line = min(1, max(0, (4 - inside) / 2.5)), left = max(0, 1 - max(0, inside) / depth)
                alphas[y * side + x] = UInt8(255 * max(0.95 * line, 0.5 * left * left * left))
            }
        }
        return alphas.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)?.makeImage() }
    }()

    override func layout() {
        super.layout()
        let all = bounds, d = Self.depth
        guard all.width > d * 2, all.height > d * 2 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let places = [CGRect(x: 0, y: 0, width: all.width, height: d), CGRect(x: 0, y: all.height - d, width: all.width, height: d),
                      CGRect(x: 0, y: d, width: d, height: all.height - d * 2), CGRect(x: all.width - d, y: d, width: d, height: all.height - d * 2)]
        // Big enough to cover the monitor at every angle.
        let side = (all.width * all.width + all.height * all.height).squareRoot()
        for (strip, place) in zip(strips, places) {
            strip.clip.frame = place
            for wheel in [strip.wheel, strip.shine] {
                wheel.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                wheel.position = CGPoint(x: all.midX - place.minX, y: all.midY - place.minY)
            }
            strip.ring.frame = CGRect(x: -place.minX, y: -place.minY, width: all.width, height: all.height)
        }
        CATransaction.commit()
    }

    /// Only while it's on the screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else { start() }
    }

    var isMoving: Bool { strips.contains { $0.wheel.animation(forKey: "turn") != nil } }

    func start() {
        guard !isStill, !isMoving else { return }
        // The same moment for all four, or the colors would not meet.
        let now = CACurrentMediaTime()
        for strip in strips {
            for (wheel, seconds, way) in [(strip.wheel, Self.turn, 1.0), (strip.shine, Self.turn * 0.7, -1.0)] {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0
                spin.toValue = way * 2 * Double.pi
                spin.duration = seconds
                spin.beginTime = now
                spin.repeatCount = .infinity
                spin.isRemovedOnCompletion = false
                // Soft and slow, so it doesn't need more.
                spin.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                wheel.add(spin, forKey: "turn")
            }
        }
    }

    func stop() { for strip in strips { strip.wheel.removeAllAnimations(); strip.shine.removeAllAnimations() } }
}

private extension NSColor {
    convenience init(rgb: UInt32) { self.init(srgbRed: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255, alpha: 1) }
}
