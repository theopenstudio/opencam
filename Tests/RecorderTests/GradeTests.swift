import AVFoundation
import CoreText
import SwiftUI
import XCTest
@testable import Agents
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render

/// Color: the cube, the LUT files, Auto and Match, and what an export shows. Made-up pictures and videos, nothing is played.
final class GradeTests: XCTestCase {
    typealias V = GradeTools.V
    private var dir = URL(fileURLWithPath: "/")
    private var wasFolder = LUTs.folder

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        wasFolder = LUTs.folder
        LUTs.folder = dir.appendingPathComponent("LUTs")
    }

    override func tearDown() {
        LUTs.folder = wasFolder
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Helpers

    private func through(_ g: Grade, _ c: V) -> V { GradeTools.Pipeline(g)(c) }
    private func gray(_ x: Float) -> V { V(repeating: x) }
    private func slider(_ name: WritableKeyPath<Grade, Double>, _ v: Double) -> Grade { var g = Grade(); g[keyPath: name] = v; return g }
    private let sliders: [(String, WritableKeyPath<Grade, Double>)] = [
        ("exposure", \.exposure), ("contrast", \.contrast), ("highlights", \.highlights), ("shadows", \.shadows), ("warmth", \.warmth), ("tint", \.tint), ("saturation", \.saturation),
    ]

    /// A talking head: a wall, a shirt, a face with a shaded cheek and dark hair. `cast` and `gain` spoil it.
    private func portrait(_ w: Int = 320, _ h: Int = 180, cast: V = V(1, 1, 1), gain: Float = 1, wall: V = V(0.60, 0.60, 0.60)) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func fill(_ v: V, _ r: CGRect, oval: Bool = false) {
            let o = (v * cast * gain).clamped(lowerBound: V(repeating: 0), upperBound: V(repeating: 1))
            c.setFillColor(CGColor(colorSpace: space, components: [CGFloat(o.x), CGFloat(o.y), CGFloat(o.z), 1])!)
            if oval { c.fillEllipse(in: r) } else { c.fill(r) }
        }
        let W = CGFloat(w), H = CGFloat(h)
        for y in 0..<h { fill(wall * (0.8 + 0.3 * Float(y) / Float(h)), CGRect(x: 0, y: y, width: w, height: 1)) }
        fill(V(0.97, 0.97, 0.95), CGRect(x: W * 0.05, y: H * 0.55, width: W * 0.12, height: H * 0.3))
        fill(V(0.18, 0.27, 0.45), CGRect(x: W * 0.25, y: 0, width: W * 0.5, height: H * 0.28), oval: true)
        fill(V(0.10, 0.07, 0.05), CGRect(x: W * 0.36, y: H * 0.32, width: W * 0.28, height: H * 0.60), oval: true)
        fill(V(0.86, 0.65, 0.54), CGRect(x: W * 0.38, y: H * 0.30, width: W * 0.24, height: H * 0.52), oval: true)
        fill(V(0.76, 0.54, 0.44), CGRect(x: W * 0.52, y: H * 0.34, width: W * 0.09, height: H * 0.34), oval: true)
        return c.makeImage()!
    }

    private func stats(_ image: CGImage, _ g: Grade) -> GradeTools.Stats { GradeTools.Stats(GradeTools.pixels(image).map { GradeTools.Pipeline(g)($0) }) }

    // MARK: The cube

    func testNeutralIsNil() {
        XCTAssertTrue(Grade().isNone)
        XCTAssertNil(GradeTools.cube(Grade()))
        var g = Grade()
        g.look = .film
        g.intensity = 0
        XCTAssertNil(GradeTools.cube(g))
        g.intensity = 1
        XCTAssertEqual(GradeTools.cube(g)?.count, 33 * 33 * 33 * 16)
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        XCTAssertEqual(GradeTools.apply(nil, to: image).extent, image.extent)
        XCTAssertEqual(GradeTools.apply(Grade(), to: image).extent, image.extent)
    }

    func testEverySliderMovesTheRightWay() {
        func luma(_ c: V) -> Float { GradeTools.luma(c) }
        XCTAssertGreaterThan(luma(through(slider(\.exposure, 0.5), gray(0.4))), 0.4)
        XCTAssertLessThan(luma(through(slider(\.exposure, -0.5), gray(0.4))), 0.4)
        // About 1.5 stops at the ends. Measured in scene light now, since exposure works there, not in the screen's light.
        XCTAssertEqual(GradeTools.light(through(slider(\.exposure, -1), gray(0.8)).x), GradeTools.light(0.8) / 2.83, accuracy: 0.002)
        XCTAssertLessThan(through(slider(\.contrast, 0.6), gray(0.25)).x, 0.25)
        XCTAssertGreaterThan(through(slider(\.contrast, 0.6), gray(0.75)).x, 0.75)
        XCTAssertGreaterThan(through(slider(\.contrast, -0.6), gray(0.25)).x, 0.25)
        XCTAssertLessThan(through(slider(\.contrast, -0.6), gray(0.75)).x, 0.75)
        XCTAssertEqual(through(slider(\.contrast, 0.6), gray(0.46)).x, 0.46, accuracy: 0.002)
        XCTAssertLessThan(through(slider(\.highlights, -0.8), gray(0.9)).x, 0.88)
        XCTAssertEqual(through(slider(\.highlights, -0.8), gray(0.1)).x, 0.1, accuracy: 0.01)
        XCTAssertGreaterThan(through(slider(\.highlights, 0.8), gray(0.8)).x, 0.8)
        XCTAssertGreaterThan(through(slider(\.shadows, 0.8), gray(0.15)).x, 0.18)
        XCTAssertEqual(through(slider(\.shadows, 0.8), gray(0.9)).x, 0.9, accuracy: 0.01)
        XCTAssertLessThan(through(slider(\.shadows, -0.8), gray(0.2)).x, 0.18)
        let warm = through(slider(\.warmth, 0.8), gray(0.5)), cool = through(slider(\.warmth, -0.8), gray(0.5))
        XCTAssertGreaterThan(warm.x, warm.z)
        XCTAssertLessThan(cool.x, cool.z)
        XCTAssertEqual(luma(warm), 0.5, accuracy: 0.03)
        XCTAssertEqual(luma(cool), 0.5, accuracy: 0.03)
        let magenta = through(slider(\.tint, 0.8), gray(0.5)), green = through(slider(\.tint, -0.8), gray(0.5))
        XCTAssertLessThan(magenta.y, (magenta.x + magenta.z) / 2)
        XCTAssertGreaterThan(green.y, (green.x + green.z) / 2)
        let skin = V(0.7, 0.5, 0.4)
        func chroma(_ c: V) -> Float { c.max() - c.min() }
        XCTAssertGreaterThan(chroma(through(slider(\.saturation, 0.7), skin)), chroma(skin))
        XCTAssertLessThan(chroma(through(slider(\.saturation, -0.5), skin)), chroma(skin))
        let flat = through(slider(\.saturation, -1), skin)
        XCTAssertEqual(flat.x, flat.z, accuracy: 0.01)
        XCTAssertEqual(luma(flat), luma(skin), accuracy: 0.03)
    }

    func testMonotonic() {
        func check(_ g: Grade, _ what: String) {
            var last: V = V(repeating: -1)
            for i in 0...255 {
                let o = through(g, gray(Float(i) / 255)), slack: Float = g.look == nil ? 1e-5 : 0.002
                XCTAssertTrue(o.x >= last.x - slack && o.y >= last.y - slack && o.z >= last.z - slack, "\(what) at \(i)")
                last = o
            }
        }
        for (name, key) in sliders { for v in [-1, -0.5, 0.5, 1] { check(slider(key, v), "\(name) \(v)") } }
        for look in Grade.Look.allCases {
            var g = Grade()
            g.look = look
            check(g, look.rawValue)
            g.exposure = 0.6; g.contrast = 0.5; g.shadows = 0.5; g.highlights = -0.5
            check(g, "\(look) with sliders")
        }
    }

    func testEveryLookIsSane() throws {
        var results: [[V]] = []
        let samples: [V] = [V(0.86, 0.65, 0.54), V(0.5, 0.5, 0.5), V(0.1, 0.1, 0.1), V(0.9, 0.9, 0.9), V(0.2, 0.3, 0.7), V(0.2, 0.6, 0.3), V(0.8, 0.2, 0.2), V(0.9, 0.8, 0.5)]
        for look in Grade.Look.allCases {
            var g = Grade()
            g.look = look
            let data = try XCTUnwrap(GradeTools.cube(g))
            let floats = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            XCTAssertTrue(floats.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 }, look.rawValue)
            XCTAssertEqual(look.swatches.count, 5)
            results.append(samples.map { through(g, $0) })
            // Skin stays skin: warm, the same hue, never far off.
            let skin = samples[0], o = through(g, skin), a = GradeTools.lab(skin), b = GradeTools.lab(o)
            if look != .noir {
                XCTAssertGreaterThan(o.x, o.z, "\(look)")
                XCTAssertLessThan(abs(atan2(b.z, b.y) - atan2(a.z, a.y)) * 180 / .pi, 22, "\(look)")
            }
            // Full strength is still fine to post.
            XCTAssertEqual(GradeTools.luma(through(g, gray(0.5))), 0.5, accuracy: 0.2, "\(look)")
        }
        for i in 0..<results.count { for j in (i + 1)..<results.count {
            let d = zip(results[i], results[j]).map { simd_distance($0, $1) }.reduce(0, +) / Float(samples.count)
            XCTAssertGreaterThan(d, 0.03, "\(Grade.Look.allCases[i]) and \(Grade.Look.allCases[j]) look alike")
        } }
        XCTAssertEqual(try XCTUnwrap(results.last)[1].x, try XCTUnwrap(results.last)[1].z, accuracy: 0.001)  // noir is black and white
        // Intensity mixes toward the original.
        var g = Grade()
        g.look = .tealOrange
        g.intensity = 0.5
        let half = through(g, samples[4])
        g.intensity = 1
        let full = through(g, samples[4])
        XCTAssertLessThan(simd_distance(half, samples[4]), simd_distance(full, samples[4]))
    }

    func testContrastKeepsHue() {
        // Contrast works on brightness only, so a saturated color keeps its hue.
        func hue(_ c: V) -> Float { let l = GradeTools.oklab(GradeTools.linear(c)); return atan2f(l.z, l.y) * 180 / .pi }
        for c in [V(0.8, 0.2, 0.2), V(0.2, 0.6, 0.3), V(0.2, 0.3, 0.7), V(0.86, 0.65, 0.54), V(0.7, 0.6, 0.2), V(0.5, 0.25, 0.6)] {
            for v in [0.8, -0.8] {
                let o = through(slider(\.contrast, v), c)
                var d = abs(hue(o) - hue(c))
                if d > 180 { d = 360 - d }
                XCTAssertLessThan(d, 5, "\(c) \(v)")
            }
        }
    }

    func testHighlightsRollOff() {
        // Exposure works in scene light and the display curve rolls the lights off: near white stays below white, in order.
        let g = slider(\.exposure, 1)
        XCTAssertLessThan(through(g, gray(0.9)).x, 0.99)
        XCTAssertLessThan(through(g, gray(0.95)).x, 0.999)
        var last: Float = 0, white = 0
        for i in 0...1000 {
            let x = Float(i) / 1000, o = through(g, gray(x)).x
            XCTAssertGreaterThanOrEqual(o, last, "\(x)")
            if x <= 0.96 && x > 0 { XCTAssertGreaterThan(o, last, "flat at \(x)") }
            if o >= 0.9999 { white += 1 }
            last = o
        }
        // Only what the display curve itself reaches white from: the top 3 percent.
        XCTAssertLessThan(white, 30)
        // A bright warm color keeps getting brighter instead of clipping one channel early.
        let warm = V(0.9, 0.8, 0.6)
        XCTAssertLessThan(through(g, warm).max(), 0.995)
        XCTAssertGreaterThan(through(g, warm).max(), through(g, warm * 0.97).max())
    }

    func testHighlightsBringABlownOutLightDown() {
        // A lamp in a real take: the middle clips near 247, its rim at 255. They come down together, so no grey patch sits inside a white rim.
        let middle = gray(247 / 255), rim = gray(1), warmRim = V(1, 1, 235 / 255)
        let full = slider(\.highlights, -1)
        XCTAssertLessThan(through(full, rim).x, 0.81)
        XCTAssertLessThan(through(full, middle).x, 0.80)
        var moody = Grade(), both = full
        moody.look = .moody
        both.look = .moody
        for (g, what) in [(full, "highlights"), (slider(\.highlights, -0.5), "half"), (moody, "moody"), (both, "both")] {
            let a = GradeTools.luma(through(g, middle)), b = GradeTools.luma(through(g, rim)), c = GradeTools.luma(through(g, warmRim))
            // They were recorded 8 levels apart, and stay about that. It was up to 42.
            XCTAssertLessThan(abs(b - a), 12.0 / 255, what)
            XCTAssertLessThan(abs(c - a), 12.0 / 255, what)
            // The lamp is still brighter than a lit wall.
            XCTAssertGreaterThan(a, GradeTools.luma(through(g, gray(215 / 255))), what)
        }
        // Moody blue leaves no yellow ring: the warm rim is no yellower than the middle, only a little less blue.
        for g in [moody, both] {
            let a = through(g, middle), c = through(g, warmRim)
            XCTAssertGreaterThan(c.z, c.y)
            XCTAssertLessThan((a.z - a.y) - (c.z - c.y), 8.0 / 255)
        }
        // A face and the mid tones hardly move.
        for c in [V(158, 105, 85) / 255, gray(0.5), gray(0.3)] { XCTAssertLessThan(simd_distance(through(full, c), c), 0.03, "\(c)") }
    }

    func testNoJumpsNearALamp() {
        // A bright warm off-white, like a lampshade: every look moves it smoothly, with no blotch where a mask starts.
        let lamp = V(0.98, 0.90, 0.72)
        let ramps: [[V]] = [
            (0...80).map { lamp * (0.6 + 0.4 * Float($0) / 80) },
            (0...80).map { V(0.94, 0.93, 0.91) + (V(0.98, 0.80, 0.50) - V(0.94, 0.93, 0.91)) * Float($0) / 80 },
            (0...80).map { V(0.98, 0.95, 0.85) + (V(0.85, 0.55, 0.40) - V(0.98, 0.95, 0.85)) * Float($0) / 80 },
        ]
        for look in Grade.Look.allCases {
            var g = Grade()
            g.look = look
            for (r, ramp) in ramps.enumerated() {
                let out = ramp.map { through(g, $0) }
                let steps = zip(out, out.dropFirst()).map { simd_distance($0, $1) }, input = simd_distance(ramp[0], ramp[1])
                // Each step is like the one before it: a step that grows or shrinks by more than a quarter is an edge.
                let bend = zip(steps, steps.dropFirst()).map { abs($0 - $1) / max($0, $1, input / 4) }.max() ?? 0
                XCTAssertLessThan(steps.max() ?? 0, input * 3, "\(look) ramp \(r)")
                XCTAssertLessThan(bend, 0.25, "\(look) ramp \(r)")
            }
        }
    }

    func testCubeIsQuick() {
        // A slider drag bakes a new cube up to 20 times a second. Release builds take a few milliseconds; this only catches a slow mistake.
        var g = Grade()
        g.look = .tealOrange
        g.contrast = 0.2; g.saturation = 0.1; g.warmth = 0.1
        // Every point of a cube on this thread, by the time it got: a busy Mac, or cores in each other's way in a debug build, say nothing about the work.
        func used() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
        let run = GradeTools.Pipeline(g), n = GradeTools.points, start = used()
        for b in 0..<n { for gr in 0..<n { for r in 0..<n { _ = run(V(Float(r), Float(gr), Float(b)) / Float(n - 1)) } } }
        XCTAssertLessThan(used() - start, 0.5)
        // Baked for real, a few times over.
        let wall = Date()
        for i in 0..<5 { g.exposure = 0.1 + Double(i) / 100; XCTAssertNotNil(GradeTools.cube(g)) }
        XCTAssertLessThan(Date().timeIntervalSince(wall) / 5, 5)
    }

    // MARK: LUT files

    private func cubeText(_ size: Int, crlf: Bool = false, domain: Bool = false, extra: String = "", transform: (V) -> V = { $0 }) -> String {
        var s = "# made up\nTITLE \"x\"\n" + extra + "LUT_3D_SIZE \(size)\n" + (domain ? "DOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n" : "")
        for b in 0..<size { for g in 0..<size { for r in 0..<size {
            let o = transform(V(Float(r), Float(g), Float(b)) / Float(size - 1))
            s += "\(o.x) \(o.y) \(o.z)\n"
        } } }
        return crlf ? s.replacingOccurrences(of: "\n", with: "\r\n") : s
    }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testParse() throws {
        let lut = try CubeLUT.parse(cubeText(4, crlf: true, domain: true))
        XCTAssertEqual(lut.size, 4)
        let o = lut.sample(V(0.3, 0.6, 0.9))
        XCTAssertEqual(o.x, 0.3, accuracy: 0.001)
        XCTAssertEqual(o.z, 0.9, accuracy: 0.001)
        // Red changes fastest.
        let ordered = try CubeLUT.parse("LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n")
        XCTAssertEqual(ordered.sample(V(1, 0, 0)), V(1, 0, 0))
        XCTAssertEqual(ordered.sample(V(0, 0, 1)), V(0, 0, 1))
        // A domain.
        let wide = try CubeLUT.parse("LUT_3D_SIZE 2\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 2 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n")
        XCTAssertEqual(wide.sample(V(1, 1, 1)).x, 0.5, accuracy: 0.001)
        for (bad, why) in [
            ("LUT_1D_SIZE 4\n0 0 0\n", "1D"), ("0 0 0\n", "no size"), ("LUT_3D_SIZE 1\n0 0 0\n", "size 1"), ("LUT_3D_SIZE 66\n", "size 66"),
            ("LUT_3D_SIZE 2\n0 0 0\n", "few rows"), ("LUT_3D_SIZE 2\n" + String(repeating: "0 0 0\n", count: 9), "many rows"),
            ("LUT_3D_SIZE 2\n" + String(repeating: "0 x 0\n", count: 8), "words"), ("LUT_3D_SIZE 2\n" + String(repeating: "0 0 nan\n", count: 8), "nan"),
            ("LUT_3D_SIZE 2\nDOMAIN_MAX 0 0 0\n" + String(repeating: "0 0 0\n", count: 8), "domain"), ("", "empty"), ("\u{0}\u{1}\u{2}", "binary"),
        ] {
            XCTAssertThrowsError(try CubeLUT.parse(bad), why) { XCTAssertFalse(($0 as? RecorderError)?.message.isEmpty ?? true, why) }
        }
    }

    func testFilesAreSafe() throws {
        let a = try file("Warm.cube", cubeText(3, transform: { $0 * V(1, 0.9, 0.8) }))
        XCTAssertEqual(try LUTs.add(a), "Warm.cube")
        XCTAssertEqual(try LUTs.add(a), "Warm.cube")  // the same bytes
        // A different file with the same name is kept apart.
        let other = dir.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let b = other.appendingPathComponent("Warm.cube")
        try Data(cubeText(3, transform: { $0 * V(0.8, 0.9, 1) }).utf8).write(to: b)
        XCTAssertEqual(try LUTs.add(b), "Warm 2.cube")
        XCTAssertEqual(try LUTs.add(b), "Warm 2.cube")
        XCTAssertEqual(LUTs.names, ["Warm 2.cube", "Warm.cube"])
        XCTAssertEqual(try String(contentsOf: LUTs.folder.appendingPathComponent("Warm.cube"), encoding: .utf8), cubeText(3, transform: { $0 * V(1, 0.9, 0.8) }))
        XCTAssertThrowsError(try LUTs.add(try file("bad.cube", "hello")))
        XCTAssertThrowsError(try LUTs.add(dir.appendingPathComponent("nothing.cube")))
        XCTAssertEqual(LUTs.names.count, 2)
        // Saved looks.
        let saved = try LUTs.save(cubeText(2), named: "../../Evil/Name: one")
        XCTAssertFalse(saved.contains("/") || saved.contains(".."), saved)
        XCTAssertEqual(try LUTs.save(cubeText(2), named: "../../Evil/Name: one"), saved)
        XCTAssertNotEqual(try LUTs.save(cubeText(3), named: "../../Evil/Name: one"), saved)
        XCTAssertThrowsError(try LUTs.save("nope", named: "x"))
        XCTAssertFalse(try LUTs.save(cubeText(2), named: "///").contains("/"))
        XCTAssertEqual(try LUTs.save(cubeText(2), named: "..."), "Look.cube")
        XCTAssertEqual(LUTs.url("Warm.cube")?.deletingLastPathComponent().path, LUTs.folder.path)
        // A name from a saved edit never leaves the folder.
        let secret = dir.appendingPathComponent("secret.cube")
        try Data(cubeText(2).utf8).write(to: secret)
        for name in ["../secret.cube", "../../secret.cube", "/\(secret.path)", "a/../../secret.cube", "..", ".", "", ".hidden.cube", "sub/Warm.cube", "Warm.cube/../x"] {
            XCTAssertNil(LUTs.url(name), name)
            XCTAssertNil(LUTs.load(name), name)
            var g = Grade()
            g.lut = name
            XCTAssertNil(LUTs.palette(name))
            XCTAssertNoThrow(through(g, gray(0.5)))
        }
        // A missing LUT is not applied.
        var g = Grade()
        g.lut = "Gone.cube"
        XCTAssertEqual(through(g, V(0.3, 0.5, 0.7)), V(0.3, 0.5, 0.7))
        XCTAssertFalse(g.isNone)
        XCTAssertEqual(GradeTools.cube(g)?.count, 33 * 33 * 33 * 16)
    }

    func testIdentityLUTChangesNothing() throws {
        let name = try LUTs.add(try file("Plain.cube", cubeText(17)))
        var g = Grade()
        g.lut = name
        let data = try XCTUnwrap(GradeTools.cube(g)), floats = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        var worst: Float = 0, i = 0
        for b in 0..<33 { for gr in 0..<33 { for r in 0..<33 {
            let want = V(Float(r), Float(gr), Float(b)) / 32
            worst = max(worst, abs(floats[i] - want.x), abs(floats[i + 1] - want.y), abs(floats[i + 2] - want.z))
            i += 4
        } } }
        XCTAssertLessThan(worst, 0.002)
        // A real one is applied, and by its intensity.
        let tint = try LUTs.add(try file("Blue.cube", cubeText(9, transform: { V($0.x * 0.5, $0.y, $0.z) })))
        g.lut = tint
        XCTAssertEqual(through(g, gray(0.8)).x, 0.4, accuracy: 0.01)
        g.intensity = 0.5
        XCTAssertEqual(through(g, gray(0.8)).x, 0.6, accuracy: 0.01)
    }

    func testBakedCubeRoundTrips() throws {
        var g = Grade()
        g.look = .golden
        g.exposure = 0.2
        g.contrast = 0.3
        let text = GradeTools.cubeText(g), lut = try CubeLUT.parse(text)
        XCTAssertEqual(lut.size, 33)
        for c in [V(0.2, 0.4, 0.6), V(0.8, 0.7, 0.2), gray(0.5)] { XCTAssertLessThan(simd_distance(lut.sample(c), through(g, c)), 0.01) }
        XCTAssertEqual(lut.palette?.count, 5)
        let name = try LUTs.save(text, named: "Golden")
        let colors = try XCTUnwrap(LUTs.palette(name))
        for (a, b) in zip(colors, Grade.Look.golden.swatches) { for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 0.001) } }
        // Garbage in the comment is not a palette.
        let junk = try file("junk.cube", "# PALETTE 1 2 x\n" + cubeText(2))
        XCTAssertNil(try LUTs.palette(LUTs.add(junk)))
        // An identity grade is still valid text.
        XCTAssertNoThrow(try CubeLUT.parse(GradeTools.cubeText(Grade())))
    }

    // MARK: Auto and Match

    func testAutoFixesADarkBluePicture() throws {
        let bad = portrait(cast: V(0.8, 0.92, 1.18), gain: 0.46)
        var seed = Grade()
        seed.look = .film
        seed.intensity = 0.6
        let before = stats(bad, seed)
        XCTAssertLessThan(before.median, 0.3)
        let g = GradeTools.auto(bad, from: seed)
        XCTAssertEqual(g.look, .film)
        XCTAssertEqual(g.intensity, 0.6)
        XCTAssertGreaterThan(g.exposure, 0.3)
        XCTAssertGreaterThan(g.warmth, 0.1)
        let after = stats(bad, g)
        XCTAssertGreaterThan(after.median, 0.32)
        XCTAssertLessThan(after.median, 0.62)
        let wall = through(g, V(0.60, 0.60, 0.60) * V(0.8, 0.92, 1.18) * 0.46), lab = GradeTools.lab(wall), was = GradeTools.lab(V(0.60, 0.60, 0.60) * V(0.8, 0.92, 1.18) * 0.46)
        XCTAssertLessThan(abs(lab.z), 7, "blue is gone: \(lab)")
        XCTAssertLessThan(abs(lab.z), abs(was.z) * 0.8, "\(lab) \(was) \(g)")
        // Skin is still skin.
        let skin = through(g, V(0.86, 0.65, 0.54) * V(0.8, 0.92, 1.18) * 0.46)
        XCTAssertGreaterThan(skin.x, skin.z)
    }

    func testAutoLeavesAGoodPictureAlone() {
        let good = portrait()
        let g = GradeTools.auto(good, from: Grade())
        for (name, key) in sliders where name != "saturation" { XCTAssertEqual(g[keyPath: key], 0, accuracy: 0.12, name) }
        // And a picture with a colored wall isn't pushed around.
        let green = GradeTools.auto(portrait(wall: V(0.25, 0.6, 0.3)), from: Grade())
        XCTAssertLessThan(abs(green.tint), 0.45)
        XCTAssertLessThan(abs(green.warmth), 0.45)
        let red = GradeTools.auto(portrait(wall: V(0.75, 0.2, 0.18)), from: Grade())
        XCTAssertLessThan(abs(red.tint), 0.45)
        XCTAssertLessThan(abs(red.warmth), 0.45)
    }

    func testMatchBringsPicturesTogether() {
        let dull = portrait(cast: V(0.9, 0.96, 1.1), gain: 0.72)
        let goal = portrait(cast: V(1.05, 1.0, 0.93), gain: 0.95, wall: V(0.7, 0.6, 0.5))
        let g = GradeTools.match(dull, with: Grade(), to: goal)
        let want = GradeTools.Stats(GradeTools.pixels(goal)), was = stats(dull, Grade()), got = stats(dull, g)
        XCTAssertLessThan(abs(got.median - want.median), 0.05)
        XCTAssertLessThan(abs(got.median - want.median), abs(was.median - want.median) / 3)
        XCTAssertLessThan(abs((got.p90 - got.p10) - (want.p90 - want.p10)), 0.1)
        XCTAssertLessThan(abs(got.a - want.a), abs(was.a - want.a) * 0.5 + 1)
        XCTAssertLessThan(abs(got.b - want.b), abs(was.b - want.b) * 0.7 + 1)
        XCTAssertEqual(got.chroma / want.chroma, 1, accuracy: 0.25)
        XCTAssertEqual(g.highlights, 0)
    }

    func testMatchCubeGivesAFrameThePhotosColor() throws {
        let frame = portrait(cast: V(0.8, 0.92, 1.2), gain: 0.6), photo = portrait(cast: V(1.12, 1.0, 0.82), wall: V(0.7, 0.6, 0.5))
        let text = GradeTools.matchCube(frame, to: photo), lut = try CubeLUT.parse(text)
        XCTAssertEqual(lut.size, 33)
        XCTAssertEqual(lut.palette?.count, 5)
        for (a, b) in zip(GradeTools.palette(of: photo), try XCTUnwrap(lut.palette)) { for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 0.0001) } }
        func lab(_ image: CGImage, _ f: (V) -> V = { $0 }) -> (l: Float, a: Float, b: Float, sl: Float) {
            let v = GradeTools.pixels(image).map { GradeTools.lab(f($0)) }, n = Float(v.count)
            let m = v.reduce(V.zero, +) / n
            return (m.x, m.y, m.z, sqrtf(v.reduce(0) { $0 + ($1.x - m.x) * ($1.x - m.x) } / n))
        }
        let goal = lab(photo), was = lab(frame), now = lab(frame) { lut.sample($0) }
        XCTAssertLessThan(abs(now.l - goal.l), abs(was.l - goal.l) * 0.4)
        XCTAssertLessThan(abs(now.sl - goal.sl), 8)
        XCTAssertLessThan(abs(now.a - goal.a), abs(was.a - goal.a) * 0.6 + 1)
        XCTAssertLessThan(abs(now.b - goal.b), abs(was.b - goal.b) * 0.6 + 1)
        // A gray ramp stays in order.
        var last: Float = -1
        for i in 0...255 {
            let y = GradeTools.luma(GradeTools.linear(lut.sample(gray(Float(i) / 255))))
            XCTAssertGreaterThanOrEqual(y, last - 1e-5, "\(i)")
            last = y
        }
        let top = lut.sample(gray(1)), bottom = lut.sample(gray(0))
        XCTAssertLessThan(simd_length(bottom), 0.12)
        XCTAssertGreaterThan(top.min(), 0.8)
        XCTAssertTrue(lut.data.allSatisfy { $0.x.isFinite && $0.min() >= 0 && $0.max() <= 1 })
        // Skin moves less than the rest, and never goes orange or green.
        let skin = V(0.86, 0.65, 0.54), blue = V(0.2, 0.3, 0.7), grass = V(0.2, 0.6, 0.3)
        func moved(_ c: V) -> Float { let a = GradeTools.lab(c), b = GradeTools.lab(lut.sample(c)); return hypotf(b.y - a.y, b.z - a.z) }
        XCTAssertLessThan(moved(skin), moved(blue))
        XCTAssertLessThan(moved(skin), moved(grass))
        let hue = { (c: V) -> Float in let l = GradeTools.lab(c); return atan2f(l.z, l.y) * 180 / .pi }
        XCTAssertLessThan(abs(hue(lut.sample(skin)) - hue(skin)), 15)
        // The same again, the same colors.
        XCTAssertEqual(text, GradeTools.matchCube(frame, to: photo))
        // Saved as a LUT and used, it does the same.
        var g = Grade()
        g.lut = try LUTs.save(text, named: "Photo")
        XCTAssertLessThan(simd_distance(through(g, skin), lut.sample(skin)), 0.01)
    }

    func testPalette() throws {
        let colors = GradeTools.palette(of: portrait())
        XCTAssertEqual(colors.count, 5)
        XCTAssertTrue(colors.allSatisfy { $0.count == 3 && $0.allSatisfy { $0 >= 0 && $0 <= 1 } })
        let ys = colors.map { 0.2126 * $0[0] + 0.7152 * $0[1] + 0.0722 * $0[2] }
        XCTAssertEqual(ys, ys.sorted())
        XCTAssertEqual(colors, GradeTools.palette(of: portrait()))
        XCTAssertGreaterThan(ys[4] - ys[0], 0.3)
    }

    // MARK: Video

    private func buffer(_ w: Int, _ h: Int, _ r: Double, _ g: Double, _ b: Double) -> CVPixelBuffer {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        CIContext().render(CIImage(color: CIColor(red: r, green: g, blue: b)).cropped(to: CGRect(x: 0, y: 0, width: w, height: h)), to: out!)
        return out!
    }

    private func write(_ url: URL, _ image: CVPixelBuffer, times: [Double], end: Double) async throws {
        let w = ScreenWriter(url: url)
        for t in times {
            w.append(image, at: CMTime(seconds: t, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(2))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: end) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }

    private func pixel(_ image: CGImage, _ x: Double, _ y: Double) -> V {
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: -Double(image.width) * x, y: -Double(image.height) * (1 - y), width: Double(image.width), height: Double(image.height)))
        return V(Float(p[0]), Float(p[1]), Float(p[2])) / 255
    }

    private func frames(_ session: AVAssetExportSession, _ times: [Double], _ at: [(Double, Double)]) async throws -> [[V]] {
        XCTAssertEqual(session.status, .completed, String(describing: session.error))
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: session.outputURL!))
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        var out: [[V]] = []
        for t in times {
            let image = try await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
            out.append(at.map { pixel(image, $0.0, $0.1) })
        }
        return out
    }

    /// Camera 1 and camera 2 are both mid gray, with a green screen in the top right and a blur at the bottom. Camera 2 plays from 2 to 3.5.
    func testExportShowsTheGrade() async throws {
        let folder = dir.appendingPathComponent("Course")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let movie = folder.appendingPathComponent("REC_1.mov"), second = folder.appendingPathComponent("REC_1_cam2.mov")
        let times = (0..<180).map { Double($0) / 30 }
        try await write(movie, buffer(640, 360, 0.5, 0.5, 0.5), times: times, end: 6)
        try await write(second, buffer(640, 360, 0.5, 0.5, 0.5), times: times, end: 6)
        try await write(SceneFile.screenURL(for: movie), buffer(800, 450, 0.1, 0.8, 0.2), times: [0, 0.1, 5], end: 6)
        try SceneFile(changes: [.init(at: 0, scene: SceneLayout(mode: .overlay, box: .init(x: 0.8, y: 0.25, width: 0.3)))]).save(for: movie)
        var media = try await EditMedia.open(movie: movie, wav: nil)
        media.fills[second.lastPathComponent] = try await EditMedia.open(movie: second, wav: nil)
        let host = movie.lastPathComponent
        var t = Timeline()
        t.angles = [host: [.init(file: second.lastPathComponent, offset: 0, length: 6)]]
        t.angleRanges = [host: [.init(start: 2, end: 3.5)]]
        t.blurs = [Blur(.box, box: .init(x: 0.4, y: 0.8, width: 0.2, height: 0.15), from: 0, to: 6)]
        let probes = [(0.15, 0.8), (0.8, 0.25), (0.5, 0.9)]  // camera, screen, blur
        let seconds = [1.0, 2.5, 4.5, 5.5]

        let plain = try ExportKind.hevc.session(media, t)
        await plain.export()
        let base = try await frames(plain, seconds, probes)
        // The compositor alone doesn't move colors: the same as the file itself.
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        let source = pixel(try await gen.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image, 0.15, 0.8)
        XCTAssertLessThan(simd_distance(base[0][0], source), 0.03, "\(base[0][0]) \(source)")

        // Neutral color through the compositor: nothing moves.
        var same = t
        same.grade = Grade()
        same.grade?.lut = try LUTs.add(try file("Plain.cube", cubeText(9)))
        let neutral = try ExportKind.hevc.session(media, same)
        await neutral.export()
        let flat = try await frames(neutral, seconds, probes)
        for (a, b) in zip(base, flat) { for (x, y) in zip(a, b) { XCTAssertLessThan(simd_distance(x, y), 0.03) } }

        t.grade = slider(\.exposure, 0.7)
        t.grade2 = slider(\.warmth, 1)
        t.gradeParts = [host: [.init(range: .init(start: 4, end: 5), grade: slider(\.exposure, -0.9))]]
        XCTAssertTrue(t.hasColor)
        let session = try ExportKind.hevc.session(media, t)
        await session.export()
        let got = try await frames(session, seconds, probes)
        XCTAssertGreaterThan(got[0][0].x, base[0][0].x + 0.1)  // camera 1 is brighter
        XCTAssertGreaterThan(got[1][0].x - got[1][0].z, 0.08)  // camera 2 is warm
        XCTAssertLessThan(abs(got[0][0].x - got[0][0].z), 0.03)  // and camera 1 is not
        XCTAssertLessThan(got[2][0].x, base[2][0].x - 0.1)  // the part's own color, in its range
        XCTAssertGreaterThan(got[3][0].x, base[3][0].x + 0.1)  // and not outside it
        for i in 0..<seconds.count {
            XCTAssertLessThan(simd_distance(got[i][1], base[i][1]), 0.04, "the screen at \(seconds[i])")
            XCTAssertLessThan(simd_distance(got[i][2], got[i][0]), 0.04, "graded once under a blur at \(seconds[i])")
        }
    }

    /// Only the camera: no color, no composition. Color, and the compositor is there.
    func testNoColorNoComposition() async throws {
        let movie = dir.appendingPathComponent("REC_2.mov")
        try await write(movie, buffer(320, 180, 0.4, 0.5, 0.6), times: (0..<60).map { Double($0) / 30 }, end: 2)
        let media = try await EditMedia.open(movie: movie, wav: nil)
        var t = Timeline()
        XCTAssertNil(try media.build(t, pieces: media.pieces(t), picture: true, voice: false).video)
        t.grade = slider(\.contrast, 0.4)
        t.grade2 = slider(\.contrast, 0.4)
        XCTAssertNotNil(try media.build(t, pieces: media.pieces(t), picture: true, voice: false).video)
        // Only a camera 2 color, and no camera 2: nothing to change.
        var two = Timeline()
        two.grade2 = slider(\.contrast, 0.4)
        XCTAssertNil(try media.build(two, pieces: media.pieces(two), picture: true, voice: false).video)
        t.grade = nil
        t.grade2 = nil
        XCTAssertNil(try media.build(t, pieces: media.pieces(t), picture: true, voice: false).video)
        // A color from another recording's parts, moved here, and a cut: the runs split where the color does.
        let runs = EditMedia.colorRuns(t, file: "a.mov", camera2: false, in: .init(start: 0, end: 10), at: 5)
        XCTAssertEqual(runs.count, 1)
        XCTAssertNil(runs[0].grade)
        t.grade = slider(\.exposure, 0.3)
        t.gradeParts = ["a.mov": [.init(range: .init(start: 2, end: 4), grade: slider(\.exposure, -0.3)), .init(range: .init(start: 3, end: 6), grade: Grade())]]
        let split = EditMedia.colorRuns(t, file: "a.mov", camera2: false, in: .init(start: 1, end: 8), at: 5)
        XCTAssertEqual(split.map(\.at), [5, 6, 7, 10])
        XCTAssertEqual(split.map { $0.grade?.exposure }, [0.3, -0.3, nil, 0.3])
        XCTAssertEqual(EditMedia.colorRuns(t, file: "b.mov", camera2: true, in: .init(start: 0, end: 2), at: 0).first?.grade, nil)
        // A camera shot of the take, at the take's time.
        let shot = await media.cameraFrame(t, at: 1, camera: 1)
        let frame = try XCTUnwrap(shot)
        XCTAssertLessThanOrEqual(frame.width, 640)
        XCTAssertEqual(frame.width, 320)
        let c = pixel(frame, 0.5, 0.5)
        XCTAssertEqual(c.z, 0.6, accuracy: 0.05)  // as filmed, with no grade
        let none = await media.cameraFrame(t, at: 1, camera: 2)
        XCTAssertNil(none)
        // A recording that goes on in a second file: the take's time runs through both.
        let next = dir.appendingPathComponent("REC_on.mov")
        try await write(next, buffer(320, 180, 0.8, 0.2, 0.1), times: (0..<60).map { Double($0) / 30 }, end: 2)
        let other = try await EditMedia.open(movie: next, wav: nil)
        var both = media
        both.more = [(other.ownLength, other)]
        let later = await both.cameraFrame(Timeline(), at: media.ownLength + 1, camera: 1)
        XCTAssertGreaterThan(pixel(try XCTUnwrap(later), 0.5, 0.5).x, 0.6)
        let named = await both.cameraFrame(Timeline(), file: "REC_on.mov", at: 1, camera: 1)
        XCTAssertGreaterThan(pixel(try XCTUnwrap(named), 0.5, 0.5).x, 0.6)
    }

    func testRawPackageKeepsOriginalsAndWritesColor() async throws {
        let movie = dir.appendingPathComponent("REC_3.mov")
        try await write(movie, buffer(320, 180, 0.4, 0.5, 0.6), times: (0..<60).map { Double($0) / 30 }, end: 2)
        let media = try await EditMedia.open(movie: movie, wav: nil)
        var t = Timeline()
        let name = movie.lastPathComponent
        XCTAssertNil(try media.raw(t, name: "REC_3", title: "REC_3", words: nil).write(in: dir.appendingPathComponent("none")).appendingPathComponent("color.json").existsOrNil)
        t.grade = slider(\.warmth, 0.5)
        t.gradeParts = [name: [.init(range: .init(start: 0, end: 1), grade: slider(\.exposure, 0.2))]]
        let before = try Data(contentsOf: movie)
        let folder = try media.raw(t, name: "REC_3", title: "REC_3", words: nil).write(in: dir.appendingPathComponent("out"))
        XCTAssertEqual(try Data(contentsOf: movie), before)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("Video/\(name)")), before)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("color.json"))) as? [String: Any]
        XCTAssertEqual(json?["schema"] as? String, "freethecam.color/1")
        XCTAssertNotNil(json?["camera1"])
        XCTAssertNil(json?["camera2"])
        XCTAssertEqual((json?["cubes"] as? [String: String])?["camera1"], "color-camera-1.cube")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("color-camera-2.cube").path))
        let lut = try CubeLUT.parse(String(contentsOf: folder.appendingPathComponent("color-camera-1.cube"), encoding: .utf8))
        XCTAssertGreaterThan(lut.sample(gray(0.5)).x, lut.sample(gray(0.5)).z)
        XCTAssertTrue(try String(contentsOf: folder.appendingPathComponent("README.txt"), encoding: .utf8).contains("color.json"))
    }

    func testOldEditsStillLoad() throws {
        func timeline(_ extra: [String: Any]) throws -> Timeline {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Timeline())) as? [String: Any])
            json.merge(extra) { $1 }
            return try JSONDecoder().decode(Timeline.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let t = try timeline([:])
        XCTAssertNil(t.grade)
        XCTAssertFalse(t.hasColor)
        // Color from a newer version: a look nobody knows is no look, unknown fields are ignored.
        let n = try timeline(["grade": ["look": "vaporwave", "exposure": 0.4, "extra": 1],
                              "gradeParts": ["a.mov": [["range": ["start": 1, "end": 2], "grade": ["look": "film", "intensity": 2]]]]])
        XCTAssertNil(n.grade?.look)
        XCTAssertEqual(n.grade?.exposure, 0.4)
        XCTAssertEqual(n.gradeParts?["a.mov"]?.first?.grade.intensity, 1)
        let round = try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(n))
        XCTAssertEqual(round.grade, n.grade)
        // The first palettes' older names are no look.
        XCTAssertNil(try timeline(["grade": ["look": "punchy"]]).grade?.look)
        // A take without color saves without it.
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(Timeline()), as: UTF8.self).contains("grade"))
    }

    func testAgentsCanChangeColor() throws {
        var g = Grade()
        g.look = .film
        var note = AgentNote(take: "x", from: "Claude", apply: true, color: .init(camera: 1, grade: g))
        var t = Timeline()
        XCTAssertEqual(note.put(in: &t, length: 10, cut: false), 0)
        XCTAssertNil(t.grade)
        XCTAssertEqual(note.put(in: &t, length: 10, cut: true), 1)
        XCTAssertEqual(t.grade?.look, .film)
        XCTAssertEqual(note.step(cut: true), "Claude: Change Color")
        note.color = .init(camera: 1, grade: nil)
        _ = note.put(in: &t, length: 10, cut: true)
        XCTAssertNil(t.grade)
        let back = try JSONDecoder().decode(AgentNote.self, from: JSONEncoder().encode(AgentNote(take: "x", from: "y", color: .init(camera: 2, grade: g))))
        XCTAssertEqual(back.color?.grade?.look, .film)
    }

    // MARK: The contact sheet

    func testContactSheet() throws {
        guard let shots = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { return }
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try XCTUnwrap(CGImageSourceCreateWithURL((ProcessInfo.processInfo.environment["RECORDER_FRAME"].map { URL(fileURLWithPath: $0) } ?? here.appendingPathComponent("docs/images/1.28/cam1.png")) as CFURL, nil))
        let photo = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let tile = CGSize(width: 320, height: 180), label: CGFloat = 22, gap: CGFloat = 6
        var cells: [(String, Grade)] = [("original", Grade())]
        for look in Grade.Look.allCases { var g = Grade(); g.look = look; cells.append((look.name, g)) }
        for (name, key) in sliders { for v in [-1.0, 1.0] { cells.append(("\(name) \(v > 0 ? "+" : "-")1", slider(key, v))) } }
        let bad = GradeTools.auto(photo, from: Grade())
        cells.append(("auto", bad))
        let columns = 6, rows = (cells.count + columns - 1) / columns
        let width = Int(CGFloat(columns) * (tile.width + gap) + gap), height = Int(CGFloat(rows) * (tile.height + label + gap) + gap)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let sheet = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        sheet.setFillColor(CGColor(gray: 0.1, alpha: 1))
        sheet.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let context = CIContext()
        let input = CIImage(cgImage: photo)
        for (i, (name, g)) in cells.enumerated() {
            let x = gap + CGFloat(i % columns) * (tile.width + gap), y = CGFloat(height) - (gap + CGFloat(i / columns + 1) * (tile.height + label + gap)) + gap + 0
            let out = GradeTools.apply(g.isNone ? nil : g, to: input)
            let scale = tile.width / CGFloat(photo.width)
            let small = out.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            if let image = context.createCGImage(small, from: CGRect(x: 0, y: 0, width: tile.width, height: tile.height), format: .RGBA8, colorSpace: space) {
                sheet.draw(image, in: CGRect(x: x, y: y, width: tile.width, height: tile.height))
            }
            let text = NSAttributedString(string: name, attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 13, nil), .foregroundColor: CGColor(gray: 0.9, alpha: 1)])
            sheet.textPosition = CGPoint(x: x + 2, y: y + tile.height + 5)
            CTLineDraw(CTLineCreateWithAttributedString(text), sheet)
        }
        let out = URL(fileURLWithPath: shots).appendingPathComponent("looks.png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(sheet.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}

private extension URL {
    var existsOrNil: Bool? { FileManager.default.fileExists(atPath: path) ? true : nil }
}
