import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

final class SceneTests: XCTestCase {
    private func buffer(_ w: Int, _ h: Int, _ color: CIColor) -> CVPixelBuffer {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        CIContext().render(CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: w, height: h)), to: out!)
        return out!
    }

    private func write(_ url: URL, _ image: CVPixelBuffer, times: [Double], end: Double) async throws {
        let w = ScreenWriter(url: url)
        for t in times {
            w.append(image, at: CMTime(seconds: t, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(5))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: end) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }

    func testPlacement() {
        let cam = CGSize(width: 3840, height: 2160), scr = CGSize(width: 2880, height: 1800)
        XCTAssertEqual(FrameShape.native.size(camera: cam), cam)
        XCTAssertEqual(FrameShape.wide.size(camera: cam), cam)
        let tall = FrameShape.tall.size(camera: cam)
        XCTAssertEqual(tall.width / tall.height, 9.0 / 16, accuracy: 0.002)
        for shape in FrameShape.allCases {
            let frame = shape.size(camera: cam)
            for mode in SceneLayout.Mode.allCases {
                for box in [SceneLayout.box(for: mode, shape), .init(x: 9, y: -9, width: 5)] {
                    let place = SceneLayout(mode: mode, box: box).place(in: frame, camera: cam, screen: scr)
                    XCTAssertEqual(place.screen == nil, mode == .camera)
                    // What floats never leaves the picture.
                    if let front = place.front(mode) { XCTAssert(CGRect(origin: .zero, size: frame).insetBy(dx: -1, dy: -1).contains(front)) }
                }
            }
        }
    }

    /// A tall window in a wide file: the box is tall, and shows no black.
    func testCropFollowsTheWindow() throws {
        let file = CGSize(width: 2000, height: 1000)
        let look = ScreenCapture.look(frame: file, content: CGRect(x: 375, y: 0, width: 250, height: 500), scale: 2, zoom: 0.5)
        XCTAssertEqual(look.native, CGSize(width: 1000, height: 2000))
        let crop = try XCTUnwrap(look.crop)
        XCTAssertEqual(crop.midX, 0.5, accuracy: 0.001)
        XCTAssertEqual(crop.width, 0.25, accuracy: 0.002)
        // All of it, given or take a pixel, and nonsense.
        XCTAssertNil(ScreenCapture.look(frame: file, content: CGRect(x: 0, y: 0, width: 999.5, height: 500), scale: 2, zoom: 1).crop)
        XCTAssertNil(ScreenCapture.look(frame: file, content: CGRect(x: 0, y: 0, width: 9000, height: 500), scale: 2, zoom: 1).crop)
        XCTAssertNil(ScreenCapture.look(frame: file, content: .zero, scale: 2, zoom: 1).crop)

        let cam = CGSize(width: 1920, height: 1080)
        let scene = SceneLayout(mode: .overlay, box: .init(x: 0.5, y: 0.5, width: 0.3), crop: crop)
        let r = try XCTUnwrap(scene.place(in: cam, camera: cam, screen: file).screen)
        XCTAssertEqual(r.width / r.height, 0.5, accuracy: 0.01)
        let white = CIImage(color: .white).cropped(to: CGRect(x: 750, y: 0, width: 500, height: 1000))
        let screen = white.composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: file)))
        let out = SceneCompositor.draw(scene, size: cam, camera: CIImage(color: .red).cropped(to: CGRect(origin: .zero, size: cam)), screen: screen)
        func pixel(_ x: CGFloat, _ y: CGFloat) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: 4)
            CIContext().render(out, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: x.rounded(), y: y.rounded(), width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            return p
        }
        for x in [r.minX + 2, r.midX, r.maxX - 3] { XCTAssertGreaterThan(pixel(x, 540)[1], 200, "\(x)") }
        XCTAssertLessThan(pixel(r.minX - 4, 540)[1], 60)
        XCTAssertLessThan(pixel(r.maxX + 4, 540)[1], 60)

        // Saved, and older files still open.
        let back = try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(scene))
        XCTAssertEqual(back.crop?.midX ?? 0, crop.midX, accuracy: 0.0001)
        XCTAssertNil(try JSONDecoder().decode(SceneLayout.self, from: Data(#"{"mode":"overlay","box":{"x":0,"y":0,"width":1}}"#.utf8)).crop)
    }

    func testFill() throws {
        let cam = CGSize(width: 1920, height: 1080), scr = CGSize(width: 1000, height: 2000)
        let fit = try XCTUnwrap(SceneLayout(mode: .background).place(in: cam, camera: cam, screen: scr).screen)
        let fill = try XCTUnwrap(SceneLayout(mode: .background, fill: true).place(in: cam, camera: cam, screen: scr).screen)
        XCTAssertEqual(fit.height, 1080, accuracy: 0.1)
        XCTAssertEqual(fill.width, 1920, accuracy: 0.1)
        XCTAssertEqual(fill.midY, 540, accuracy: 0.1)
    }

    func testVerticalStack() throws {
        let frame = CGSize(width: 360, height: 640), source = CGSize(width: 640, height: 360)
        var scene = SceneLayout(mode: .overlay, stack: .init())
        var placement = scene.place(in: frame, camera: source, screen: source)
        let top = try XCTUnwrap(placement.screenClip), bottom = try XCTUnwrap(placement.cameraClip)
        XCTAssertEqual(top, CGRect(x: 0, y: 0, width: 360, height: 202.5))
        XCTAssertEqual(bottom, CGRect(x: 0, y: 202.5, width: 360, height: 437.5))
        XCTAssertEqual(placement.screen, top, "The full screen fits at its native aspect")
        XCTAssertEqual(placement.camera.width / placement.camera.height, 16.0 / 9, accuracy: 0.0001)

        scene.stack = .init(height: 0.5, screenPan: CGPoint(x: 1, y: 0), cameraPan: CGPoint(x: -1, y: 0))
        placement = scene.place(in: frame, camera: source, screen: source)
        XCTAssertEqual(placement.screen?.maxX, 360)
        XCTAssertEqual(placement.camera.minX, 0)
        XCTAssertEqual(placement.screenClip?.height, 320)
        XCTAssertEqual(placement.screen?.width ?? 0, 320 * 16.0 / 9, accuracy: 0.001)

        let extent = CGRect(origin: .zero, size: source)
        let screen = CIImage(color: .blue).cropped(to: CGRect(x: 320, y: 0, width: 320, height: 360))
            .composited(over: CIImage(color: .white).cropped(to: extent))
        let camera = CIImage(color: .red).cropped(to: extent)
        func color(_ image: CIImage, x: CGFloat, y: CGFloat) -> [UInt8] {
            var pixel = [UInt8](repeating: 0, count: 4)
            CIContext().render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            return pixel
        }
        for mode in [SceneLayout.Mode.overlay, .background] {
            scene.mode = mode
            let out = SceneCompositor.draw(scene, size: frame, camera: camera, screen: screen)
            let screenY: CGFloat = mode == .overlay ? 639 : 0, cameraY: CGFloat = mode == .overlay ? 0 : 639
            for x: CGFloat in [0, 359] {
                XCTAssertEqual(color(out, x: x, y: cameraY), [255, 0, 0, 255])
                XCTAssertGreaterThan(color(out, x: x, y: screenY)[2], 240)
            }
            XCTAssertEqual(color(out, x: 359, y: screenY), [0, 0, 255, 255], "The pan is applied to the source image")
        }
        XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(scene)), scene)
        let old = try JSONDecoder().decode(SceneLayout.self, from: Data(#"{"mode":"overlay","box":{"x":0.5,"y":0.2,"width":0.88}}"#.utf8))
        XCTAssertNil(old.place(in: frame, camera: source, screen: source).screenClip)
    }

    /// Fine lines shrunk to a third turn to even gray instead of a false pattern, the way unreadable text starts.
    func testShrinksTextCleanly() {
        let size = CGSize(width: 640, height: 360), big = CGSize(width: 1920, height: 1080)
        let lines = CIFilter(name: "CIStripesGenerator", parameters: ["inputWidth": 1.4, "inputSharpness": 1.0])!.outputImage!.cropped(to: CGRect(origin: .zero, size: big))
        let out = SceneCompositor.draw(SceneLayout(mode: .background, box: .init(x: 0.9, y: 0.9, width: 0.1)), size: size,
                                       camera: CIImage(color: .red).cropped(to: CGRect(origin: .zero, size: size)), screen: lines)
        func spread(_ image: CIImage) -> Int {
            var p = [UInt8](repeating: 0, count: 4 * 200)
            CIContext().render(image, toBitmap: &p, rowBytes: 800, bounds: CGRect(x: 100, y: 200, width: 200, height: 1), format: .RGBA8, colorSpace: nil)
            let g = stride(from: 1, to: 800, by: 4).map { Int(p[$0]) }
            return g.max()! - g.min()!
        }
        let plain = spread(lines.transformed(by: CGAffineTransform(scaleX: 1 / 3, y: 1 / 3)))
        XCTAssertLessThan(spread(out), plain)
        XCTAssertEqual(ScreenWriter.bits(CGSize(width: 1920, height: 1080)), 20_000_000)
        XCTAssertGreaterThan(ScreenWriter.bits(CGSize(width: 3456, height: 2234)), 30_000_000)
    }

    func testChangingItLater() {
        let on = SceneLayout(mode: .overlay), back = SceneLayout(mode: .background)
        var f = SceneFile(changes: [.init(at: 0, scene: SceneLayout()), .init(at: 2, scene: on), .init(at: 3, scene: SceneLayout(mode: .overlay, box: .init(x: 0.1, y: 0.1, width: 0.2))), .init(at: 5, scene: SceneLayout())])
        func ranges() -> [[Double]] { f.shown(in: 10).map { [$0.range.start, $0.range.end] } }
        XCTAssertEqual(ranges(), [[2, 5]])
        f.move(f.shown(in: 10)[0], start: true, to: 1, in: 10)
        XCTAssertEqual(ranges(), [[1, 5]])
        f.move(f.shown(in: 10)[0], start: true, to: 2.5, in: 10)
        XCTAssertEqual(ranges(), [[2.5, 5]])
        f.move(f.shown(in: 10)[0], start: false, to: 7, in: 10)
        XCTAssertEqual(ranges(), [[2.5, 7]])
        XCTAssertEqual(f.scene(at: 6).box.x, 0.1)
        f.move(f.shown(in: 10)[0], start: false, to: 4, in: 10)
        XCTAssertEqual(ranges(), [[2.5, 4]])
        f.put(back, from: 8, to: 10)
        XCTAssertEqual(ranges(), [[2.5, 4], [8, 10]])
        f.set(.background, in: f.shown(in: 10)[0])
        XCTAssertEqual(f.shown(in: 10).map(\.scene.mode), [.background, .background])
        f.set(.camera, in: f.shown(in: 10)[0])
        XCTAssertEqual(ranges(), [[8, 10]])
        // On from the very start.
        var g = SceneFile(changes: [.init(at: 0, scene: on)])
        g.move(g.shown(in: 4)[0], start: true, to: 1, in: 4)
        XCTAssertEqual(g.shown(in: 4).map(\.range), [.init(start: 1, end: 4)])
    }

    /// Switching to a screen of another size, while recording.
    func testEachSizeHasItsOwnFile() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("REC_1.mov")
        let capture = ScreenCapture(), start = CMClockGetTime(CMClockGetHostTimeClock())
        func now() -> CMTime { CMClockGetTime(CMClockGetHostTimeClock()) - start }
        var told: [(Int, Double)] = []
        capture.onSource = { n, t, _ in told.append((n, t)) }
        let small = try buffer(800, 800, .blue), big = try buffer(2000, 1200, .green)
        await MainActor.run { capture.begin({ SceneFile.screenURL(for: movie, $0) }, time: now) }
        for image in [small, big, big, small] {
            capture.onQueue { capture.got(image) }
            try await Task.sleep(for: .milliseconds(500))
        }
        let end = now().seconds
        let problem: String? = await withCheckedContinuation { c in DispatchQueue.main.async { capture.finish(at: end) { why, _ in c.resume(returning: why) } } }
        XCTAssertNil(problem)
        XCTAssertEqual(told.map(\.0), [1, 2])
        let files = SceneFile.screenURLs(for: movie)
        XCTAssertEqual(files.map(\.lastPathComponent), ["REC_1.screen.mov", "REC_1.2.screen.mov", "REC_1.3.screen.mov"])
        var sizes: [CGSize] = [], ends: [Double] = []
        for f in files {
            let loaded = try await AVURLAsset(url: f).loadTracks(withMediaType: .video).first
            let track = try XCTUnwrap(loaded)
            sizes.append(try await track.load(.naturalSize))
            let range = try await track.load(.timeRange)
            XCTAssertEqual(range.start.seconds, 0, accuracy: 0.05)
            ends.append(range.end.seconds)
        }
        XCTAssertEqual(sizes, [CGSize(width: 800, height: 800), CGSize(width: 2000, height: 1200), CGSize(width: 800, height: 800)])
        for (got, want) in zip(ends, told.map(\.1) + [end]) { XCTAssertEqual(got, want, accuracy: 0.05) }
    }

    func testUsingAnotherFile() {
        let crop = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        var f = SceneFile(changes: [.init(at: 0, scene: SceneLayout(mode: .overlay)), .init(at: 5.1, scene: SceneLayout(mode: .background))])
        f.use(1, crop: crop, from: 5)
        XCTAssertEqual(f.scene(at: 4.9), SceneLayout(mode: .overlay))
        XCTAssertEqual(f.scene(at: 5), SceneLayout(mode: .overlay, crop: crop, source: 1))
        XCTAssertEqual(f.scene(at: 6), SceneLayout(mode: .background, crop: crop, source: 1))
        XCTAssertEqual(f.sources(in: .init(start: 2, end: 9)).map(\.source), [0, 1])
        XCTAssertEqual(f.sources(in: .init(start: 2, end: 9)).map(\.range), [.init(start: 2, end: 5), .init(start: 5, end: 9)])
        XCTAssertEqual(f.sources(in: .init(start: 6, end: 9)).map(\.source), [1])
    }

    /// A wide blue screen, then a tall one: the finished video shows each in its own shape.
    func testTwoScreensExport() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let movie = dir.appendingPathComponent("Two.ftc/media/REC_1.mov")
        try Package.create(dir.appendingPathComponent("Two.ftc"))
        defer { try? FileManager.default.removeItem(at: dir) }
        try await write(movie, buffer(1280, 720, .red), times: (0..<120).map { Double($0) / 30 }, end: 4)
        try await write(SceneFile.screenURL(for: movie), buffer(1600, 800, .blue), times: [0, 1, 1.9], end: 2)
        try await write(SceneFile.screenURL(for: movie, 1), buffer(500, 1000, .blue), times: [0, 1.9, 2, 3, 3.9], end: 4)
        let box = SceneLayout.Box(x: 0.5, y: 0.5, width: 0.5)
        try SceneFile(changes: [.init(at: 0, scene: SceneLayout(mode: .overlay, box: box)), .init(at: 2, scene: SceneLayout(mode: .overlay, box: box, source: 1))]).save(for: movie)
        let names = await TakeLibrary.scan(dir).0.map(\.name)
        XCTAssertEqual(names, ["REC_1"])
        let media = try await EditMedia.open(movie: movie, wav: nil)
        XCTAssertEqual(media.screens.compactMap { $0?.size.width }, [1600, 500])
        let t = Timeline(), built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
        let gen = AVAssetImageGenerator(asset: built.asset)
        gen.videoComposition = built.video
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        func blue(_ at: Double, _ x: Double, _ y: Double) async throws -> Bool {
            let image = try await gen.image(at: CMTime(seconds: at, preferredTimescale: 600)).image
            let rep = NSBitmapImageRep(cgImage: image), c = try XCTUnwrap(rep.colorAt(x: Int(Double(image.width) * x), y: Int(Double(image.height) * y)))
            return c.blueComponent > 0.45 && c.redComponent < 0.35
        }
        for (at, wide, tall) in [(1.0, true, false), (1.9, true, false), (2.1, false, true), (3.0, false, true)] {
            let side = try await blue(at, 0.3, 0.5), top = try await blue(at, 0.5, 0.1), middle = try await blue(at, 0.5, 0.5)
            XCTAssertEqual(side, wide, "side at \(at)")
            XCTAssertEqual(top, tall, "top at \(at)")
            XCTAssertTrue(middle, "middle at \(at)")
        }
        let raw = media.raw(t, name: "REC_1", title: "Two", words: nil)

        XCTAssertEqual(raw.parts.map(\.screen), ["REC_1.screen.mov", "REC_1.2.screen.mov"])
        XCTAssertEqual(raw.screens.count, 2)
    }

    func testChanges() {
        var file = SceneFile()
        file.add(SceneLayout(), at: 0)
        XCTAssertTrue(file.isPlain)
        file.add(SceneLayout(), at: 1)
        XCTAssertEqual(file.changes.count, 1)
        for i in 0..<1000 { file.add(SceneLayout(mode: .overlay, box: .init(x: Double(i) / 1000, y: 0, width: 0.4)), at: 2 + Double(i) / 1000) }
        XCTAssertLessThan(file.changes.count, 35)
        XCTAssertEqual(file.scene(at: 1.9).mode, .camera)
        XCTAssertEqual(file.scene(at: 9).box.x, 0.999)
    }

    /// Red camera, blue screen: every layout, across a cut, in the exported video.
    func testExport() async throws { try await export(in: "Course") }

    func testExportInProject() async throws { try await export(in: "Course.ftc/media") }

    private func export(in folder: String) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("\(folder)/REC_1.mov")
        try FileManager.default.createDirectory(at: movie.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await write(movie, buffer(1280, 720, .red), times: (0..<180).map { Double($0) / 30 }, end: 6)
        if let package = Package.of(movie) { try Package.create(package) }
        // Picked a second in, and still for a long time.
        try await write(SceneFile.screenURL(for: movie), buffer(1600, 1000, .blue), times: [1, 1.1, 4], end: 6)
        let file = SceneFile(changes: [
            .init(at: 0, scene: SceneLayout()), .init(at: 2, scene: SceneLayout(mode: .overlay, box: .init(x: 0.5, y: 0.25, width: 0.4))),
            .init(at: 4, scene: SceneLayout(mode: .background, box: .init(x: 0.5, y: 0.85, width: 0.3))),
        ])
        try file.save(for: movie)
        let takes = await TakeLibrary.scan(dir).0
        XCTAssertEqual(takes.map(\.name), ["REC_1"])

        let media = try await EditMedia.open(movie: movie, wav: nil)
        for (shape, size, stack) in [(FrameShape.native, CGSize(width: 1280, height: 720), false),
                                     (.tall, CGSize(width: 1080, height: 1920), false),
                                     (.tall, CGSize(width: 1080, height: 1920), true)] {
            var t = Timeline()
            t.frame = shape
            t.cuts = [.init(start: 2.5, end: 3.5, why: "Scrap")]  // so the last change is at 3
            // Changed later: the screen shows half a second sooner.
            var later = media.layouts(t)
            later.move(later.shown(in: 6)[0], start: true, to: 1.5, in: 6)
            if stack {
                for i in later.changes.indices where later.changes[i].scene.mode != .camera {
                    later.changes[i].scene.stack = .init(height: 0.5)
                }
            }
            t.scenes = ["REC_1.mov": later.changes]
            let session = try ExportKind.mp4.session(media, t)
            await session.export()
            XCTAssertEqual(session.status, .completed, String(describing: session.error))
            XCTAssertEqual(session.outputURL?.deletingLastPathComponent().lastPathComponent, Package.of(movie) == nil ? "Course" : "exports")
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: session.outputURL!))
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = .zero
            func look(_ at: Double, _ x: Double, _ y: Double, _ want: String, line: UInt = #line) async throws {
                let image = try await gen.image(at: CMTime(seconds: at, preferredTimescale: 600)).image
                XCTAssertEqual(CGSize(width: image.width, height: image.height), size)
                var p = [UInt8](repeating: 0, count: 4)
                let ctx = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                let px = Double(image.width) * x, py = Double(image.height) * (1 - y)
                ctx.draw(image, in: CGRect(x: -px, y: -py, width: Double(image.width), height: Double(image.height)))
                let got = p[0] > 120 && p[2] < 90 ? "red" : p[2] > 120 && p[0] < 90 ? "blue" : "\(p)"
                XCTAssertEqual(got, want, "\(shape) at \(at), \(x) \(y)", line: line)
            }
            try await look(1, 0.5, 0.25, "red")
            try await look(1.7, 0.5, 0.25, "blue")
            try await look(2.2, 0.5, 0.25, "blue")
            try await look(2.2, 0.5, 0.8, "red")
            try await look(2.8, 0.5, 0.25, "blue")
            if stack {
                for x in [0.005, 0.995] {
                    try await look(2.2, x, 0.25, "blue")
                    try await look(2.2, x, 0.85, "red")
                    try await look(3.5, x, 0.2, "red")
                    try await look(3.5, x, 0.85, "blue")
                }
                continue
            }
            try await look(3.5, 0.5, 0.2, "blue")
            try await look(3.5, 0.5, 0.85, "red")
            if shape == .native { try await look(3.5, 0.2, 0.85, "blue") }
            // Rounded corner: the camera shows through at the very corner.
            if shape == .native {
                let box = SceneLayout(mode: .overlay, box: .init(x: 0.5, y: 0.25, width: 0.4)).place(in: size, camera: size, screen: CGSize(width: 1600, height: 1000)).screen!
                try await look(2.2, Double((box.minX + 2) / size.width), Double((box.maxY - 2) / size.height), "red")
            }
        }
    }

    /// A picture of the bar.
    @MainActor func testBarFits() throws {
        XCTAssertLessThanOrEqual(NSHostingController(rootView: SceneBar(model: .shared, scene: AppModel.shared.scene)).sizeThatFits(in: NSSize(width: 940, height: 38)).width, 940)
    }

    @MainActor func testVerticalBarFits() async throws {
        let oldFrame = UserDefaults.standard.object(forKey: "frame")
        let scene = SceneModel()
        defer {
            scene.screen.onChange?(nil, nil)
            UserDefaults.standard.set(oldFrame, forKey: "frame")
        }
        scene.frame = .tall
        scene.screen.onChange?(CGSize(width: 1920, height: 1080), nil)
        scene.set(.overlay)
        let view = SceneBar(model: .shared, scene: scene)
        let size = NSHostingController(rootView: view).sizeThatFits(in: NSSize(width: 940, height: 38))
        XCTAssertLessThanOrEqual(size.width, 940)
        if let path = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] {
            let host = NSHostingView(rootView: view.padding(8).background(.black).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 960, height: max(60, size.height + 16)), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = host
            window.appearance = NSAppearance(named: .darkAqua)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent("vertical-screen-bar.png"))
        }
    }
}
