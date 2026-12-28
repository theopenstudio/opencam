import AVFoundation
@testable import Agents
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
import XCTest

/// A take with several monitors recorded at once: how it plays and exports, and that its files are known everywhere.
final class MonitorTakeTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("monitors-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Made-up movies

    /// Which color channels are lit: each source has its own, and how bright says which second it is.
    private enum Hue { case red, green, blue, yellow, cyan }
    private static func rgb(_ hue: Hue, _ second: Int) -> [Double] {
        let l = 0.35 + 0.1 * Double(second)
        let on: [Bool] = switch hue { case .red: [true, false, false]; case .green: [false, true, false]; case .blue: [false, false, true]; case .yellow: [true, true, false]; case .cyan: [false, true, true] }
        return on.map { $0 ? l : 0.05 }
    }

    /// The first movie written in each color, which says what that color reads as once it went through a video file.
    private var written: [Hue: URL] = [:]

    private func write(_ url: URL, _ hue: Hue, seconds: Double, size: CGSize = CGSize(width: 640, height: 360)) async throws {
        if written[hue] == nil, seconds >= 4 { written[hue] = url }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, context = CIContext()
        for i in 0..<Int((seconds * 10).rounded()) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var made: CVPixelBuffer?
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
            let frame = try XCTUnwrap(made), c = Self.rgb(hue, i / 10)
            context.render(CIImage(color: CIColor(red: c[0], green: c[1], blue: c[2], colorSpace: space)!).cropped(to: CGRect(origin: .zero, size: size)), to: frame, bounds: CGRect(origin: .zero, size: size), colorSpace: space)
            adaptor.append(frame, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }

    /// The camera and, beside it, each monitor's file.
    private func take(seconds: Double = 4, camera: Bool = true, screen: Double? = 4, second: Double? = 4, third: Double? = nil) async throws -> URL {
        let movie = dir.appendingPathComponent("REC_1.mov")
        if camera { try await write(movie, .red, seconds: seconds) }
        if let screen { try await write(SceneFile.screenURL(for: movie), .green, seconds: screen) }
        if let second { try await write(SceneFile.monitorURL(for: movie, 1), .blue, seconds: second) }
        if let third { try await write(SceneFile.monitorURL(for: movie, 2), .yellow, seconds: third) }
        return movie
    }

    private static let two: [CardSource] = [.me, .screen(0), .screen(1)]

    private func lay(_ a: Arrangement, main: Int = 0, has: [CardSource] = two, face: Bool = true) -> SceneLayout {
        let s = SceneLayout().arranged(a, has: has, main: .screen(main), .native)
        return face ? s : s.hiding(.me, has: has, .native)
    }

    private func timeline(_ changes: [(Double, SceneLayout)], smooth: Bool? = nil, cuts: [Mark] = []) -> Timeline {
        var t = Timeline(marks: cuts)
        t.scenes = ["REC_1.mov": changes.map { .init(at: $0.0, scene: $0.1) }]
        t.smooth = smooth
        return t
    }

    // MARK: Looking at pictures

    private func pictures(_ media: EditMedia, _ t: Timeline, _ times: [Double], file: Bool = false) async throws -> [CGImage] {
        let maker: AVAssetImageGenerator
        if file {
            let session = try ExportKind.mp4.session(media, t)
            await session.export()
            XCTAssertEqual(session.status, .completed, session.error?.localizedDescription ?? "")
            maker = AVAssetImageGenerator(asset: AVURLAsset(url: try XCTUnwrap(session.outputURL)))
        } else {
            let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
            maker = AVAssetImageGenerator(asset: built.asset)
            maker.videoComposition = built.video
        }
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [CGImage] = []
        for t in times { out.append(try await maker.image(at: CMTime(seconds: t, preferredTimescale: 600)).image) }
        return out
    }

    /// The color at a point, counted from the top left.
    private func color(_ image: CGImage, _ p: CGPoint) -> [Double] {
        var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let c = CGContext(data: &out, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let i = (Int(p.y) * image.width + Int(p.x)) * 4
        return [Double(out[i]) / 255, Double(out[i + 1]) / 255, Double(out[i + 2]) / 255]
    }

    private func reference(_ hue: Hue, _ second: Int) async throws -> [Double] {
        if written[hue] == nil { try await write(dir.appendingPathComponent("color-\(hue).mov"), hue, seconds: 5) }
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: try XCTUnwrap(written[hue])))
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        let image = try await maker.image(at: CMTime(seconds: Double(second) + 0.5, preferredTimescale: 600)).image
        return color(image, CGPoint(x: image.width / 2, y: image.height / 2))
    }

    private func check(_ image: CGImage, _ p: CGPoint, _ hue: Hue, _ second: Int, _ what: String, line: UInt = #line) async throws {
        let got = color(image, p), want = try await reference(hue, second)
        XCTAssertTrue(zip(got, zip(want, Self.rgb(hue, second))).allSatisfy { got, w in w.1 < 0.1 ? got < 0.3 : abs(got - w.0) < 0.06 }, "\(what) at \(p): \(got.map { ($0 * 100).rounded() / 100 }), not \(hue) of second \(second) \(want)", line: line)
    }

    /// Where each source is drawn in a layout, and the middle of it.
    private func middles(_ scene: SceneLayout, _ media: EditMedia, _ t: Timeline) -> [CardSource: CGPoint] {
        var sizes: [CardSource: CGSize] = [.me: media.size]
        for n in 0...media.monitors.count { sizes[.screen(n)] = media.file(of: n, in: scene)?.size }
        return Dictionary(scene.places(in: media.frameSize(t)) { sizes[$0] }.map { ($0.source, CGPoint(x: $0.box.midX, y: $0.box.midY)) }) { $1 }
    }

    private static let hues: [CardSource: Hue] = [.me: .red, .screen(0): .green, .screen(1): .blue, .screen(2): .yellow]

    // MARK: Playing and exporting

    func testEachWayShowsEverySourceInItsPlace() async throws {
        let media = try await EditMedia.open(movie: try await take(third: 4), wav: nil)
        XCTAssertEqual(media.screenSources, [.screen(0), .screen(1), .screen(2)])
        let has: [CardSource] = [.me, .screen(0), .screen(1), .screen(2)]
        let layouts = [lay(.round, main: 1, has: has), lay(.monitors, has: has), lay(.staggered, main: 2, has: has), lay(.monitors, has: has, face: false)]
        let t = timeline(layouts.enumerated().map { (Double($0.offset), $0.element) })
        XCTAssertEqual(layouts.map { Set($0.shownCards) }, [[.me, .screen(1)], Set(has), Set(has), Set(has.dropFirst())])
        for file in [false, true] {
            let shots = try await pictures(media, t, [0.5, 1.5, 2.5, 3.5], file: file)
            for (i, (scene, image)) in zip(layouts, shots).enumerated() {
                let at = middles(scene, media, t)
                XCTAssertEqual(Set(at.keys), Set(scene.shownCards))
                for (source, p) in at { try await check(image, p, Self.hues[source]!, i, "layout \(i) \(source.word) file \(file)") }
            }
        }
    }

    func testFollowChangesMonitorAtTheMoment() async throws {
        let media = try await EditMedia.open(movie: try await take(), wav: nil)
        let first = lay(.round, main: 0), second = lay(.round, main: 1)
        // A change a hair after a frame belongs to that frame, so the new picture has to be there already.
        for smooth in [false, true] {
            let t = timeline([(0, first), (2.0004, second), (3, first)], smooth: smooth)
            let shots = try await pictures(media, t, [1.9, 2.0, 2.9, 3.5])
            let at = middles(first, media, t)[.screen(0)]!
            try await check(shots[0], at, .green, 1, "before, smooth \(smooth)")
            if !smooth { try await check(shots[1], at, .blue, 2, "at the change") }
            try await check(shots[2], at, .blue, 2, "after, smooth \(smooth)")
            try await check(shots[3], at, .green, 3, "back, smooth \(smooth)")
            // Nothing is ever black while one monitor becomes the other.
            for (i, image) in try await pictures(media, t, [2.05, 2.1, 2.2, 3.05, 3.2]).enumerated() {
                XCTAssertGreaterThan(color(image, at).max()!, 0.3, "frame \(i), smooth \(smooth)")
            }
        }
    }

    func testAMonitorThatIsNeverShownHasNoTrack() async throws {
        let media = try await EditMedia.open(movie: try await take(third: 4), wav: nil)
        let has: [CardSource] = [.me, .screen(0), .screen(1), .screen(2)]
        func tracks(_ scenes: [(Double, SceneLayout)]) throws -> Int {
            let t = timeline(scenes)
            return try media.build(t, pieces: media.pieces(t), picture: true, voice: false).asset.tracks.count
        }
        XCTAssertEqual(try tracks([(0, lay(.round, has: has))]), 2)
        XCTAssertEqual(try tracks([(0, lay(.round, has: has)), (2, lay(.round, main: 1, has: has))]), 3)
        XCTAssertEqual(try tracks([(0, lay(.monitors, has: has))]), 4)
    }

    func testACutKeepsEveryMonitorInStepWithTheCamera() async throws {
        let media = try await EditMedia.open(movie: try await take(seconds: 5, screen: 5, second: 5), wav: nil)
        let scene = lay(.monitors), t = timeline([(0, scene)], cuts: [.cut(start: 1, end: 3, reason: .manual, lines: [])])
        let at = middles(scene, media, t)
        let shots = try await pictures(media, t, [0.5, 1.5, 2.5])
        for (image, second) in zip(shots, [0, 3, 4]) {
            for (source, p) in at { try await check(image, p, Self.hues[source]!, second, "second \(second) \(source.word)") }
        }
    }

    func testATakeRecordedAfterKeepsItsMonitors() async throws {
        var media = try await EditMedia.open(movie: try await take(), wav: nil)
        let other = dir.appendingPathComponent("REC_2.mov")
        try await write(other, .red, seconds: 2)
        try await write(SceneFile.monitorURL(for: other, 1), .cyan, seconds: 2)
        media.more = [(2, try await EditMedia.open(movie: other, wav: nil))]
        let scene = lay(.monitors)
        var t = timeline([(0, scene)])
        t.scenes!["REC_2.mov"] = [.init(at: 0, scene: scene)]
        let shots = try await pictures(media, t, [3.5, 5.5])
        let at = middles(scene, media, t)
        try await check(shots[0], at[.screen(1)]!, .blue, 3, "the first recording")
        // In the second one there is no first screen, and its monitor shows.
        var sizes: [CardSource: CGSize] = [.me: media.size]
        sizes[.screen(1)] = CGSize(width: 640, height: 360)
        let place = try XCTUnwrap(scene.places(in: media.frameSize(t)) { sizes[$0] }.first { $0.source == .screen(1) })
        try await check(shots[1], CGPoint(x: place.box.midX, y: place.box.midY), .cyan, 1, "the second recording")
    }

    func testAMonitorWithTwoSizes() async throws {
        let movie = try await take()
        try await write(SceneFile.monitorURL(for: movie, 1, 1), .cyan, seconds: 4, size: CGSize(width: 400, height: 400))
        let media = try await EditMedia.open(movie: movie, wav: nil)
        XCTAssertEqual(media.monitors[0].count, 2)
        var after = lay(.monitors)
        after.use(file: 1, of: 1)
        let t = timeline([(0, lay(.monitors)), (2, after)])
        let shots = try await pictures(media, t, [1.5, 2.5])
        try await check(shots[0], middles(lay(.monitors), media, t)[.screen(1)]!, .blue, 1, "first size")
        try await check(shots[1], middles(after, media, t)[.screen(1)]!, .cyan, 2, "second size")
        XCTAssertEqual(media.cardSizes(t, file: "REC_1.mov", from: 0, to: 2)[.screen(1)], CGSize(width: 640, height: 360))
        XCTAssertEqual(media.cardSizes(t, file: "REC_1.mov", from: 2, to: 4)[.screen(1)], CGSize(width: 400, height: 400))
    }

    func testAMonitorUnplugged() async throws {
        let media = try await EditMedia.open(movie: try await take(second: 2), wav: nil)
        let scene = lay(.monitors), t = timeline([(0, scene)])
        XCTAssertEqual(media.length, 4, accuracy: 0.05)
        XCTAssertNil(media.cardSizes(t, file: "REC_1.mov", from: 3, to: 3.5)[.screen(1)])
        // The same while playing and in the file: no frozen picture of the one that is gone.
        let playing = try await pictures(media, t, [3.5])[0]
        let shots = try await pictures(media, t, [1.5, 3.5], file: true)
        try await check(shots[0], middles(scene, media, t)[.screen(1)]!, .blue, 1, "while it was there")
        // The others share the frame, to the end.
        let rest = scene.places(in: media.frameSize(t)) { $0 == .screen(1) ? nil : CGSize(width: 640, height: 360) }
        for image in [playing, shots[1]] {
            for p in rest { try await check(image, CGPoint(x: p.box.midX, y: p.box.midY), Self.hues[p.source]!, 3, p.source.word) }
        }
        let session = try ExportKind.mp4.session(media, t)
        await session.export()
        let length = try await AVURLAsset(url: try XCTUnwrap(session.outputURL)).load(.duration).seconds
        XCTAssertEqual(length, 4, accuracy: 0.1)
    }

    /// The files of the monitors stop a moment apart: the picture stays to the last frame.
    func testAMonitorThatStopsAMomentEarlyStays() async throws {
        let media = try await EditMedia.open(movie: try await take(screen: 3.8, second: 3.7), wav: nil)
        let scene = lay(.monitors), t = timeline([(0, scene)])
        XCTAssertNotNil(media.cardSizes(t, file: "REC_1.mov", from: 3.8, to: 3.9)[.screen(1)])
        for file in [false, true] {
            let image = try await pictures(media, t, [3.9], file: file)[0]
            for (source, p) in middles(scene, media, t) { try await check(image, p, Self.hues[source]!, 3, source.word) }
        }
    }

    func testOnlyTheSecondMonitorIsLeft() async throws {
        let media = try await EditMedia.open(movie: try await take(screen: nil), wav: nil)
        XCTAssertEqual(media.screenSources, [.screen(1)])
        let scene = lay(.round, main: 1), t = timeline([(0, scene)])
        let shot = try await pictures(media, t, [1.5], file: true)[0]
        for (source, p) in middles(scene, media, t) { try await check(shot, p, Self.hues[source]!, 1, source.word) }
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
        XCTAssertEqual(built.asset.tracks.count, 2)
        XCTAssertTrue(built.asset.tracks.allSatisfy { !$0.segments.isEmpty })
    }

    func testOneScreenBuildsAsBefore() async throws {
        let media = try await EditMedia.open(movie: try await take(second: nil), wav: nil)
        XCTAssertTrue(media.monitors.isEmpty)
        let t = timeline([(0, lay(.beside, has: [.me, .screen(0)])), (2, SceneLayout())])
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: false)
        XCTAssertEqual(built.asset.tracks.count, 2)
        let video = try XCTUnwrap(built.video)
        XCTAssertEqual(video.instructions.count, 1)
        let one = try XCTUnwrap(video.instructions.first as? SceneInstruction)
        XCTAssertEqual(one.requiredSourceTrackIDs?.count, 2)
        XCTAssertTrue(one.cards.isEmpty)
        XCTAssertEqual(one.screen, built.asset.tracks[1].trackID)
    }

    func testTheSizeChoicesLookAtTheBiggestMonitorShown() async throws {
        let movie = try await take(second: nil)
        try await write(SceneFile.monitorURL(for: movie, 1), .blue, seconds: 4, size: CGSize(width: 2560, height: 1440))
        let media = try await EditMedia.open(movie: movie, wav: nil)
        let small = media.sizeGain(timeline([(0, lay(.solo, main: 0))])), big = media.sizeGain(timeline([(0, lay(.solo, main: 1))]))
        XCTAssertNil(small.best)
        XCTAssertFalse(small.screenIsSharper)
        XCTAssertNotNil(big.best)
        XCTAssertTrue(big.screenIsSharper)
    }

    /// A mask over a part of a monitor is on that monitor in each of the three ways.
    func testMasksFollowAMonitor() async throws {
        let media = try await EditMedia.open(movie: try await take(), wav: nil)
        let follow = lay(.round, main: 1), t = timeline([(0, follow)])
        let frame = media.frameSize(t), sizes = media.cardSizes(t, file: "REC_1.mov", from: 0, to: 4)
        XCTAssertEqual(Set(sizes.keys), [.screen(1)])
        func space(_ s: SceneLayout) -> MaskSpace { SceneCompositor.space(s, size: frame, camera: media.size, screen: CGSize(width: 640, height: 360), others: sizes, room: nil, flipped: false) }
        let home = try XCTUnwrap(space(follow).places.first { $0.source == .screen(1) }).picture
        // A tenth of the monitor's picture, near its top left.
        let box = Blur.Box(x: (home.minX + home.width * 0.2) / frame.width, y: (home.minY + home.height * 0.2) / frame.height, width: home.width * 0.1 / frame.width, height: home.height * 0.1 / frame.height)
        var mask = Blur(.box, box: box, from: 0, to: 4)
        mask.follows = .init(layouts: ["REC_1.mov": [.init(at: 0, scene: follow)]], start: 0, end: 4)
        for now in [lay(.monitors), lay(.staggered, main: 0), lay(.staggered, main: 1), lay(.monitors, face: false)] {
            let parts = try XCTUnwrap(mask.parts(at: 1, was: follow, now: now, all: [.init(at: 0, scene: follow)], space: space))
            let part = try XCTUnwrap(parts.first { $0.source == .screen(1) }, "\(now.way!)")
            let picture = try XCTUnwrap(space(now).places.first { $0.source == .screen(1) }).picture
            XCTAssertEqual((part.box.x * frame.width - picture.minX) / picture.width, 0.2, accuracy: 0.01)
            XCTAssertEqual((part.box.y * frame.height - picture.minY) / picture.height, 0.2, accuracy: 0.01)
            XCTAssertEqual(part.box.width * frame.width / picture.width, 0.1, accuracy: 0.01)
        }
    }

    // MARK: Its files

    func testScreenFileNames() {
        for name in ["REC_1.screen.mov", "REC_1.2.screen.mov", "REC_1.monitor2.screen.mov", "REC_1.monitor2.2.screen.mov", "REC_1.monitor10.screen.mov"] { XCTAssertTrue(SceneFile.isScreenFile(name), name) }
        for name in ["REC_1.mov", "screen.mov", "REC_1.monitor.mov", "REC_1.monitor2.mov", "My monitor2.mov", "REC_1.monitor2.WAV", "REC_1_edit_v1.mov"] { XCTAssertFalse(SceneFile.isScreenFile(name), name) }
        XCTAssertEqual(SceneFile.screenNumber(ofFile: "REC_1.2.screen.mov"), 0)
        XCTAssertEqual(SceneFile.screenNumber(ofFile: "REC_1.monitor3.2.screen.mov"), 2)
        XCTAssertTrue(["REC_1.monitor2.screen.mov", "REC_1.monitor2.2.screen.mov"].allSatisfy { $0.hasSuffix(".screen.mov") }, "Versions before 1.119 know a screen by this ending")
    }

    /// Lists for counting, moving and throwing away, the list of takes, and the take's document.
    func testEveryFileOfATakeIsKnown() async throws {
        let package = Package.url("Inbox", in: dir), folder = package.appendingPathComponent("media")
        try Package.create(package)
        let movie = folder.appendingPathComponent("REC_1.mov")
        try await write(movie, .red, seconds: 1)
        let urls = [SceneFile.screenURL(for: movie), SceneFile.monitorURL(for: movie, 1), SceneFile.monitorURL(for: movie, 1, 1), SceneFile.monitorURL(for: movie, 3)]
        for url in urls { try await write(url, .blue, seconds: 1) }
        XCTAssertEqual(SceneFile.allScreenURLs(for: movie).map(\.lastPathComponent), urls.map(\.lastPathComponent))
        // The one in the middle without files keeps its place.
        XCTAssertEqual(SceneFile.monitorURLs(for: movie).map(\.count), [2, 0, 1])
        let listed = try TakeLibrary.files(of: movie).map(\.lastPathComponent)
        XCTAssertTrue(urls.allSatisfy { listed.contains($0.lastPathComponent) }, "\(listed)")
        let takes = await TakeLibrary.beside(movie)
        XCTAssertEqual(takes.map(\.name), ["REC_1"])
        let item = await TakeLibrary.item(movie)
        let all = try ([movie] + urls).reduce(Int64(0)) { $0 + Int64(try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        XCTAssertEqual(item.bytes, all)
        try TakeStore.register(movie)
        let noted = try XCTUnwrap(TakeStore.read(movie).media)
        XCTAssertEqual(noted.filter { $0.role == .screen }.map(\.file), urls.map(\.lastPathComponent))
        XCTAssertEqual(try TakeStore.read(movie).media, noted)
        try Edit().save(for: movie)
        XCTAssertEqual(AgentLibrary(root: dir).takes().map(\.movie.lastPathComponent), ["REC_1.mov"])
        XCTAssertEqual(Timeline().cards(for: movie), [.me, .screen(0), .screen(1), .screen(3)])
    }

    func testOtherEditorsGetEveryMonitor() async throws {
        let movie = try await take(third: 2)
        try Edit().save(for: movie)
        let tracks = try await TakeTracks.of(movie).tracks.filter { $0.kind == .screen }
        XCTAssertEqual(tracks.map(\.name), ["Screen", "Screen 2", "Screen 3"])
        XCTAssertEqual(tracks.map { $0.pieces.map(\.url.lastPathComponent) }, [["REC_1.screen.mov"], ["REC_1.monitor2.screen.mov"], ["REC_1.monitor3.screen.mov"]])
        let media = try await EditMedia.open(movie: movie, wav: nil)
        let t = timeline([(0, lay(.monitors))])
        let raw = media.raw(t, name: "REC_1", title: "Test", words: nil)
        XCTAssertEqual(raw.screens.map(\.file), ["REC_1.screen.mov", "REC_1.monitor2.screen.mov", "REC_1.monitor3.screen.mov"])
        XCTAssertEqual(raw.parts.first?.monitors, ["REC_1.monitor2.screen.mov", "REC_1.monitor3.screen.mov"])
        XCTAssertEqual(raw.parts.first?.screen, "REC_1.screen.mov")
        let folder = try raw.write(in: dir.appendingPathComponent("out"))
        for file in raw.screens.map(\.file) { XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Screen/\(file)").path), file) }
        let fcp = try XMLDocument(contentsOf: folder.appendingPathComponent("edit.fcpxml"))
        XCTAssertEqual(try fcp.nodes(forXPath: "//spine/asset-clip/asset-clip/@name").compactMap(\.stringValue), ["REC_1.screen.mov", "REC_1.monitor2.screen.mov", "REC_1.monitor3.screen.mov"])
        let premiere = try XMLDocument(contentsOf: folder.appendingPathComponent("edit-premiere.xml"))
        XCTAssertEqual(try premiere.nodes(forXPath: "//video/track").count, 4)
        // The one that was unplugged is only as long as its file.
        XCTAssertEqual(try premiere.nodes(forXPath: "//video/track[4]/clipitem/end").map(\.stringValue), ["20"])
        XCTAssertTrue(raw.readme().contains("Each monitor was recorded whole."))
    }

    // MARK: The layouts themselves

    func testTurnedShowingAndWays() throws {
        let has: [CardSource] = [.me, .screen(0), .screen(1), .screen(2)]
        let size: (CardSource) -> CGSize? = { _ in CGSize(width: 1920, height: 1080) }
        let frame = CGSize(width: 1920, height: 1080)
        let follow = lay(.round, main: 0, has: has)
        XCTAssertEqual(follow.way, .follow)
        XCTAssertEqual(lay(.monitors, has: has).way, .side)
        XCTAssertEqual(lay(.staggered, has: has).way, .staggered)
        XCTAssertNil(SceneLayout().way)
        let other = follow.turned(to: .screen(2))
        XCTAssertEqual(other.mainScreen, .screen(2))
        XCTAssertEqual(Set(other.shownCards), [.me, .screen(2)])
        XCTAssertEqual(other.turned(to: .screen(2)), other)
        let all = lay(.staggered, main: 0, has: has).turned(to: .screen(1))
        XCTAssertEqual(all.mainScreen, .screen(1))
        XCTAssertEqual(Set(all.shownCards), Set(has))
        for way in MonitorWay.allCases {
            let new = other.showing(way, has: has, .native, in: frame, size: size)
            XCTAssertEqual(new.way, way)
            XCTAssertEqual(new.mainScreen, .screen(2))
            XCTAssertTrue(new.shows(.me))
            let alone = other.hiding(.me, has: has, .native).showing(way, has: has, .native, in: frame, size: size)
            XCTAssertFalse(alone.shows(.me))
        }
        // One screen: there is no other way.
        let one = lay(.round, has: [.me, .screen(0)])
        XCTAssertEqual(one.showing(.side, has: [.me, .screen(0)], .native, in: frame, size: size), one)
        var scene = SceneLayout()
        XCTAssertEqual(scene.file(of: 2), 0)
        scene.use(file: 1, of: 2)
        XCTAssertEqual([scene.file(of: 1), scene.file(of: 2)], [0, 1])
        XCTAssertEqual(try JSONDecoder().decode(SceneLayout.self, from: JSONEncoder().encode(scene)).files, [0, 1])
        scene.use(file: 0, of: 2)
        XCTAssertNil(scene.files)
    }

    func testEveryLayoutStaysInsideTheFrame() {
        for frame in [CGSize(width: 1920, height: 1080), CGSize(width: 1080, height: 1920), CGSize(width: 1080, height: 1080)] {
            for count in 2...4 {
                let has: [CardSource] = [.me] + (0..<count).map { .screen($0) }
                for way in [Arrangement.round, .monitors, .staggered] {
                    let places = lay(way, main: 1, has: has).places(in: frame) { $0 == .screen(0) ? CGSize(width: 1440, height: 900) : CGSize(width: 1920, height: 1080) }
                    XCTAssertEqual(places.count, way == .round ? 2 : count + 1)
                    let inside = CGRect(origin: .zero, size: frame).insetBy(dx: -0.5, dy: -0.5)
                    for p in places { XCTAssertTrue(inside.contains(p.box) && p.box.width > 20 && p.box.height > 20, "\(way) \(count) \(frame) \(p.source.word) \(p.box)") }
                    // Your face is over the main one.
                    if way != .round, let main = places.first(where: { $0.source == .screen(1) }), let me = places.first(where: { $0.source == .me }) {
                        XCTAssertTrue(main.box.insetBy(dx: -0.5, dy: -0.5).contains(me.box), "\(way) \(count) \(frame)")
                    }
                }
            }
        }
    }

    func testAnOlderTakesLayoutsAreWrittenAsTheyWere() throws {
        let old = #"{"changes":[{"at":0,"scene":{"box":{"width":0.4,"x":0.5,"y":0.5},"mode":"camera"}},{"at":2.5,"scene":{"arrangement":"beside","box":{"width":0.4,"x":0.5,"y":0.5},"cards":[{"source":"me"},{"source":"screen:0"}],"mode":"background","source":1}}],"frame":"wide","schema":"recorder.scene\/2"}"#
        let file = try JSONDecoder().decode(SceneFile.self, from: Data(old.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(data: try encoder.encode(file), encoding: .utf8), old)
    }
}
