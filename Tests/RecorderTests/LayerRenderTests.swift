import AVFoundation
import CoreImage
import ImageIO
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Render

/// Layers drawn over a made-up take, played and exported. Nothing is heard: sound is only read from files.
final class LayerRenderTests: XCTestCase {
    static let size = CGSize(width: 1280, height: 720)
    /// The take's picture: one flat color, so anything else is a layer. RGB.
    static let ground: [Double] = [60, 90, 140]

    static func buffer(_ size: CGSize, _ draw: @escaping (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> CVPixelBuffer {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        CVPixelBufferLockBaseAddress(out!, [])
        let base = CVPixelBufferGetBaseAddress(out!)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(out!)
        for y in 0..<Int(size.height) { for x in 0..<Int(size.width) {
            let c = draw(x, y), i = y * row + x * 4
            (base[i], base[i + 1], base[i + 2], base[i + 3]) = (c.2, c.1, c.0, c.3)
        } }
        CVPixelBufferUnlockBaseAddress(out!, [])
        return out!
    }

    static func movie(_ url: URL, size: CGSize, codec: AVVideoCodecType, seconds: Double, fps: Int = 30, _ frame: @escaping (Int) -> CVPixelBuffer) async throws {
        let w = try AVAssetWriter(url: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        let to = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        w.add(input)
        XCTAssertTrue(w.startWriting())
        w.startSession(atSourceTime: .zero)
        for i in 0..<Int(seconds * Double(fps)) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            to.append(frame(i), withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await w.finishWriting()
        XCTAssertEqual(w.status, .completed, String(describing: w.error))
    }

    /// A tone in a file. It is never played.
    static func tone(_ url: URL, seconds: Double, level: Float) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        let n = AVAudioFrameCount(seconds * 48000), b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
        b.frameLength = n
        for i in 0..<Int(n) { b.floatChannelData![0][i] = level * sin(Float(i) * 2 * .pi * 1000 / 48000) }
        try file.write(from: b)
    }

    private var dir: URL!
    private var movie: URL { dir.appendingPathComponent("REC_1.mov") }
    private var assets: URL { dir.appendingPathComponent("jobs/j1/assets") }

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("layers-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let g = Self.ground.map { UInt8($0) }, flat = Self.buffer(Self.size) { _, _ in (g[0], g[1], g[2], 255) }
        try await Self.movie(movie, size: Self.size, codec: .hevc, seconds: 6) { _ in flat }
        try Self.tone(dir.appendingPathComponent("REC_1.WAV"), seconds: 6, level: 0.001)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func open(_ layers: [Layer], original: Bool = false, library: any LayerAssets = NoLayerAssets()) async throws -> (EditMedia, Timeline) {
        var t = Timeline()
        t.layers = layers
        var media = try await EditMedia.open(movie: movie, wav: dir.appendingPathComponent("REC_1.WAV"))
        await media.openLayers(t, original: original, assets: library)
        return (media, t)
    }

    private func layer(_ kind: Layer.Kind, _ start: Double, _ end: Double, _ file: String? = nil, box: Layer.Box? = nil) -> Layer {
        var l = Layer(kind, start: start, end: end, by: "j1")
        if let file { l.asset = .init(job: "j1", file: file) }
        if let box { l.box = box }
        return l
    }

    /// One frame as the editor plays it.
    private func played(_ media: EditMedia, _ t: Timeline, at seconds: Double) async throws -> CGImage {
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: true)
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await maker.image(at: EditMedia.time(seconds)).image
    }

    private func export(_ media: EditMedia, _ t: Timeline) async throws -> URL {
        let session = try ExportKind.hevc.session(media, t)
        await session.export()
        XCTAssertEqual(session.status, .completed, String(describing: session.error))
        return session.outputURL!
    }

    private func frame(_ url: URL, at seconds: Double) async throws -> CGImage {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await maker.image(at: EditMedia.time(seconds)).image
    }

    /// RGB, 0 to 255, at a share of the frame from its top left.
    private func color(_ image: CGImage, _ x: Double, _ y: Double) -> [Double] {
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .none
        let w = Double(image.width), h = Double(image.height)
        c.draw(image, in: CGRect(x: -(w * x).rounded(.down), y: -(h * (1 - y)).rounded(.down), width: w, height: h))
        return p.prefix(3).map(Double.init)
    }

    private func same(_ a: [Double], _ b: [Double], _ slack: Double = 7, _ what: String = "", line: UInt = #line) {
        for (x, y) in zip(a, b) where abs(x - y) > slack { return XCTFail("\(what) \(a) is not \(b)", line: line) }
    }

    private func save(_ image: CGImage, _ name: String) {
        guard let to = ProcessInfo.processInfo.environment["LAYER_SHOTS"] else { return }
        let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: to).appendingPathComponent(name + ".png") as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, image, nil)
        CGImageDestinationFinalize(d)
    }

    // MARK: See-through clips

    /// A bright ramp from clear to solid, over a colored picture, in both formats a clip can come in. Every step must be exactly between the two colors:
    /// a dark edge means its color was dimmed twice, a bright one that it never was.
    func testSeeThroughClipsHaveCleanEdges() async throws {
        let clip = CGSize(width: 640, height: 360)
        // Color as it is beside how see-through it is: what both formats are given.
        let ramp = Self.buffer(clip) { x, _ in (250, 200, 40, UInt8(x * 255 / 639)) }
        CVBufferSetAttachment(ramp, kCVImageBufferAlphaChannelModeKey, kCVImageBufferAlphaChannelMode_StraightAlpha, .shouldPropagate)
        for (codec, name) in [(AVVideoCodecType.proRes4444, "prores"), (.hevcWithAlpha, "hevc")] {
            try await Self.movie(assets.appendingPathComponent(name + ".mov"), size: clip, codec: codec, seconds: 2) { _ in ramp }
            let (media, t) = try await open([layer(.graphic, 1, 3, name + ".mov", box: .init(x: 0.25, y: 0.25, width: 0.5, height: 0.5))])
            XCTAssertEqual(media.layerProblems(t), [])
            let shown = try await played(media, t, at: 2), file = try await export(media, t), made = try await frame(file, at: 2)
            save(shown, "ramp-\(name)-preview")
            save(made, "ramp-\(name)-export")
            let before = try await played(media, t, at: 0.5), after = try await frame(file, at: 3.5)
            same(color(before, 0.5, 0.5), Self.ground, 4, "before it")
            same(color(after, 0.5, 0.5), Self.ground, 4, "after it")
            for (image, what) in [(shown, "preview"), (made, "export")] {
                same(color(image, 0.1, 0.5), Self.ground, 4, "\(name) \(what) beside it")
                for k in [0.1, 0.25, 0.5, 0.75, 0.9] {
                    let want = zip([250.0, 200, 40], Self.ground).map { $0 * k + $1 * (1 - k) }
                    same(color(image, 0.25 + 0.5 * k, 0.5), want, 9, "\(name) \(what) at \(k)")
                }
            }
        }
    }

    /// The real thing: a clip HyperFrames rendered. Only with its path in LAYER_PROOF.
    func testAHyperFramesClip() async throws {
        guard let clip = ProcessInfo.processInfo.environment["LAYER_PROOF"] else { throw XCTSkip("No clip given") }
        try FileManager.default.copyItem(at: URL(fileURLWithPath: clip), to: assets.appendingPathComponent("graphic.mov"))
        let checks = Self.buffer(Self.size) { x, y in (x / 80 + y / 80) % 2 == 0 ? (225, 215, 195, 255) : (40, 60, 90, 255) }
        try FileManager.default.removeItem(at: movie)
        try await Self.movie(movie, size: Self.size, codec: .hevc, seconds: 6) { _ in checks }
        let (media, t) = try await open([layer(.graphic, 1, 3, "graphic.mov", box: .init(x: 0.1, y: 0.05, width: 0.8, height: 0.9))])
        save(try await played(media, t, at: 2), "hyperframes-preview")
        save(try await frame(export(media, t), at: 2), "hyperframes-export")
    }

    // MARK: Each kind

    private static func png(_ url: URL, _ size: CGSize, _ draw: @escaping (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) throws {
        let image = CIImage(cvPixelBuffer: buffer(size, draw))
        try CIContext().writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    private struct Library: LayerAssets {
        var small: URL?, original: URL?
        func clip(_ id: String, original real: Bool) async -> LayerSource {
            if real { return original.map { .file($0, small: false) } ?? .missing("Plug in the drive called Trips.") }
            return small.map { .file($0, small: true) } ?? .missing("Plug in the drive called Trips.")
        }
    }

    /// The left half red and the right half green, one second, then the right half blue.
    private func clip(_ name: String, sound: Bool = false) async throws -> URL {
        let a = Self.buffer(.init(width: 640, height: 360)) { x, _ in x < 320 ? (220, 30, 30, 255) : (30, 200, 60, 255) }
        let b = Self.buffer(.init(width: 640, height: 360)) { x, _ in x < 320 ? (220, 30, 30, 255) : (30, 60, 220, 255) }
        let url = assets.appendingPathComponent(name)
        try await Self.movie(url, size: .init(width: 640, height: 360), codec: .hevc, seconds: 2) { $0 < 30 ? a : b }
        return url
    }

    /// From video's curve, as macOS reads it, to a picture file's.
    private static func asPicture(_ v: Double) -> Double {
        let light = pow(v / 255, 1.961)
        return 255 * (light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055)
    }

    private func isGreen(_ c: [Double]) -> Bool { c[1] > 150 && c[2] < 110 }
    private func isBlue(_ c: [Double]) -> Bool { c[2] > 170 && c[1] < 110 }

    func testBrollPlaysItsPartAndHoldsItsLastFrame() async throws {
        let url = try await clip("road.mov")
        var l = Layer(.broll, start: 1, end: 5, by: "j1")
        l.clip = "clip-1"
        l.from = 0.5
        let (media, t) = try await open([l], original: true, library: Library(original: url))
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: true)
        XCTAssertEqual(built.asset.tracks(withMediaType: .video).count, 2)
        XCTAssertEqual((built.video?.instructions as? [SceneInstruction])?.map { $0.requiredSourceTrackIDs?.count ?? 0 }, [0, 2, 0], "its file is only read while it shows, and the rest is passed through")
        for (what, image) in [("preview", { try await self.played(media, t, at: $0) }), ("export", try await { let f = try await export(media, t); return { try await self.frame(f, at: $0) } }())] as [(String, (Double) async throws -> CGImage)] {
            same(color(try await image(0.5), 0.75, 0.5), Self.ground, 5, what)
            let first = try await image(1.2), next = try await image(1.8), last = try await image(4.8)
            XCTAssertTrue(isGreen(color(first, 0.75, 0.5)), what)
            XCTAssertTrue(isBlue(color(next, 0.75, 0.5)), what)
            XCTAssertTrue(isBlue(color(last, 0.75, 0.5)), "\(what): longer than its clip, so the last frame stays")
            same(color(try await image(5.2), 0.75, 0.5), Self.ground, 5, what)
        }
    }

    /// Nothing is left out of a video, or put in small, without a word.
    func testAnExportRefusesWhatIsMissingOrOnlySmall() async throws {
        let url = try await clip("road.mov")
        var l = Layer(.broll, start: 1, end: 3, by: "j1")
        l.clip = "clip-1"
        l.name = "Dirt road"
        func why(_ media: EditMedia, _ t: Timeline) -> String? { do { _ = try ExportKind.hevc.session(media, t); return nil } catch { return error.localizedDescription } }
        var (media, t) = try await open([l], library: Library(small: url))
        let light = try await played(media, t, at: 1.2)
        XCTAssertTrue(isGreen(color(light, 0.75, 0.5)), "the light copy is fine to look at")
        XCTAssertEqual(why(media, t), "\u{201C}Dirt road\u{201D} can't be exported. Only a small copy of it is here. Connect the drive its original is on.")
        await media.openLayers(t, original: true, assets: Library(small: url))
        XCTAssertEqual(why(media, t), "\u{201C}Dirt road\u{201D} can't be exported. Plug in the drive called Trips.")
        let shown = try await played(media, t, at: 1.2)
        save(shown, "missing")
        XCTAssertGreaterThan(zip(color(shown, 0.05, 0.05), Self.ground).map { abs($0 - $1) }.max()!, 15, "it is shown as missing")
        // Cut away, or only the voice: it isn't in the video, so it's in nobody's way.
        XCTAssertNoThrow(try ExportKind.voice.session(media, t))
        t.cuts = [.init(start: 0.5, end: 3.5, why: "Cut")]
        XCTAssertNil(why(media, t))
        (media, t) = try await open([layer(.graphic, 1, 2, "gone.mov")], original: true)
        XCTAssertTrue(why(media, t)?.contains("gone.mov, is not in the job's folder any more") == true)
    }

    func testZoomPictureAndCaption() async throws {
        // Something to zoom in on: a white square at the middle right.
        let marks = Self.buffer(Self.size) { x, y in (900..<1000).contains(x) && (310..<410).contains(y) ? (240, 240, 240, 255) : (60, 90, 140, 255) }
        try FileManager.default.removeItem(at: movie)
        try await Self.movie(movie, size: Self.size, codec: .hevc, seconds: 6) { _ in marks }
        try Self.png(assets.appendingPathComponent("chart.png"), .init(width: 400, height: 200)) { _, _ in (200, 60, 200, 255) }
        var zoom = layer(.zoom, 0, 2), words = layer(.caption, 4, 6, box: .init(x: 0.1, y: 0.7, width: 0.8, height: 0.2)), chart = layer(.picture, 2, 4, "chart.png", box: .init(x: 0, y: 0, width: 0.5, height: 0.5))
        (zoom.amount, zoom.x, zoom.y) = (2, 950.0 / 1280, 0.5)
        words.words = "the second question"
        words.style = "Glow serif"
        chart.enter = .fade
        let (media, t) = try await open([words, chart, zoom])
        let file = try await export(media, t)
        for (what, image) in [("preview", { try await self.played(media, t, at: $0) }), ("export", { try await self.frame(file, at: $0) })] as [(String, (Double) async throws -> CGImage)] {
            let big = try await image(1)
            // Twice as large, with the square in the middle: from 0.42 to 0.58.
            same(color(big, 0.5, 0.5), [240, 240, 240], 8, "\(what) zoomed")
            same(color(big, 0.435, 0.5), [240, 240, 240], 8, "\(what) zoomed, twice as wide")
            same(color(big, 0.41, 0.5), Self.ground, 8, "\(what) zoomed, and no wider")
            same(color(big, 0.742, 0.2), Self.ground, 8, "\(what) zoomed")
            let pic = try await image(3)
            // Video has another curve than a picture file. A player turns it back, so it looks like the file did.
            same(color(pic, 0.25, 0.25).map(Self.asPicture), [200, 60, 200], 5, "\(what) picture")
            same(color(pic, 0.25, 0.02), Self.ground, 8, "\(what) picture: kept to its shape")
            let half = color(try await image(2.04), 0.25, 0.25)
            XCTAssertTrue(half[0] > 70 && half[0] < 195, "\(what) coming in \(half)")
            let text = try await image(5)
            save(text, "caption-\(what)")
            let white = stride(from: 0.1, to: 0.9, by: 0.004).filter { color(text, $0, 0.8).min()! > 200 }.count
            XCTAssertGreaterThan(white, 8, "\(what) words")
            same(color(text, 0.5, 0.3), Self.ground, 6, "\(what) words only in their place")
        }
    }

    /// A picture and a caption in the same place: the one on top is what is seen, in the preview and in the export.
    func testAPictureGoesOverACaptionAndBackUnder() async throws {
        try Self.png(assets.appendingPathComponent("card.png"), .init(width: 400, height: 200)) { _, _ in (200, 60, 200, 255) }
        let box = Layer.Box(x: 0.1, y: 0.5, width: 0.8, height: 0.45)
        var words = layer(.caption, 0, 4, box: box), card = layer(.picture, 0, 4, "card.png", box: box)
        (words.words, words.style) = ("the second question", "Glow serif")
        (card.enter, words.enter) = (.cut, .cut)
        func white(_ image: CGImage) -> Int {
            stride(from: 0.26, to: 0.74, by: 0.004).filter { x in stride(from: 0.6, to: 0.85, by: 0.02).contains { color(image, x, $0).min()! > 200 } }.count
        }
        var (media, t) = try await open([words, card])
        for over in [false, true, false] {
            if over { XCTAssertTrue(t.restack(card.id, .forward)) } else if t.layer(card.id)?.z != nil { XCTAssertTrue(t.restack(card.id, .backward)) }
            await media.openLayers(t)
            let file = try await export(media, t)
            for (what, image) in [("preview", try await played(media, t, at: 2)), ("export", try await frame(file, at: 2))] {
                save(image, "order-\(over ? "picture" : "caption")-on-top-\(what)")
                if over { XCTAssertEqual(white(image), 0, "\(what): the picture hides the words") } else { XCTAssertGreaterThan(white(image), 8, "\(what): the words are over the picture") }
                same(color(image, 0.5, 0.52).map(Self.asPicture), [200, 60, 200], 6, "\(what): the picture shows either way")
            }
        }
    }

    func testACaptionWhoseWordsChangedIsWrittenByTheApp() async throws {
        _ = try await clip("cap.mov")
        var l = layer(.caption, 0, 4, "cap.mov", box: .init(x: 0.2, y: 0.2, width: 0.6, height: 0.6))
        (l.words, l.style) = ("ten jobs", "Glow serif")
        l.madeWith = ("ten jobs", "Glow serif")
        var (media, t) = try await open([l])
        let own = try await played(media, t, at: 0.5)
        XCTAssertTrue(isGreen(color(own, 0.7, 0.3)), "its own clip")
        t.changeLayer(l.id) { $0.words = "two jobs" }
        await media.openLayers(t)
        same(color(try await played(media, t, at: 0.5), 0.7, 0.22), Self.ground, 8, "the old words are gone")
        XCTAssertEqual(media.layerProblems(t), [])
    }

    func testSoundsAreInTheMix() async throws {
        try Self.tone(assets.appendingPathComponent("pop.wav"), seconds: 1, level: 0.8)
        var quiet = layer(.sound, 3, 4, "pop.wav")
        quiet.volume = 0.25
        let (media, t) = try await open([layer(.sound, 1, 1.5, "pop.wav"), quiet])
        let file = try await export(media, t)
        let tracks = try await AVURLAsset(url: file).loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let peaks = try EditMedia.peaks(of: file)
        func top(_ a: Double, _ b: Double) -> Float { peaks[Int(a * 100)..<Int(b * 100)].max()! }
        XCTAssertLessThan(top(0.2, 0.9), 0.02)
        XCTAssertEqual(top(1.1, 1.4), 0.8, accuracy: 0.08)
        XCTAssertGreaterThan(top(1.0, 1.04), 0.6, "its first hit is whole")
        XCTAssertLessThan(top(1.6, 2.9), 0.02, "cut off where the layer ends")
        XCTAssertEqual(top(3.1, 3.9), 0.2, accuracy: 0.04)
        // The video alone, with Voice off, keeps them. The voice alone has none.
        var off = t
        off.voiceOn = false
        let built = try media.build(off, pieces: media.pieces(off), picture: true, voice: false)
        XCTAssertEqual(built.asset.tracks(withMediaType: .audio).count, 1)
        XCTAssertNotNil(built.mix)
        XCTAssertEqual(try media.build(t, pieces: media.pieces(t), picture: false, voice: true).asset.tracks.count, 1)
    }

    /// Layers over each other need a track each, and ones after each other share.
    func testTracksAreShared() async throws {
        _ = try await clip("a.mov")
        let (media, t) = try await open([layer(.graphic, 0, 1, "a.mov"), layer(.graphic, 1, 2, "a.mov"), layer(.graphic, 1.5, 3, "a.mov"), layer(.graphic, 4, 5, "a.mov")])
        XCTAssertEqual(try media.build(t, pieces: media.pieces(t), picture: true, voice: false).asset.tracks(withMediaType: .video).count, 3)
    }
}

final class CaptionKitTests: XCTestCase {
    private func ranges(in plain: String, _ found: [NSRange]) -> [String] { found.map { (plain as NSString).substring(with: $0) } }

    func testAccentsAreStarredWordsAndNumbers() {
        let (plain, found) = LayerDraw.accents(in: "a video *editor* makes $10 an hour")
        XCTAssertEqual(plain, "a video editor makes $10 an hour")
        XCTAssertEqual(ranges(in: plain, found), ["editor", "$10"])
        XCTAssertEqual(found.first, NSRange(location: 8, length: 6))
        let (more, other) = LayerDraw.accents(in: "Up 30% in 2026, 1.5M views. *Wow*!")
        XCTAssertEqual(ranges(in: more, other), ["30%", "2026", "1.5M", "Wow"])
    }

    func testStarsAreNeverDrawnAndOldStylesKeepNoAccents() {
        let (plain, found) = LayerDraw.accents(in: "an *open star and 5", numbers: false)
        XCTAssertEqual(plain, "an open star and 5")
        XCTAssertEqual(found, [])
        XCTAssertEqual(LayerDraw.accents(in: "no marks").ranges, [])
        XCTAssertNil(CaptionStyle.clean.accent)
        XCTAssertNil(CaptionStyle.glowSerif.accent)
        XCTAssertNil(CaptionStyle.big.accent)
    }

    func testSavedStyleNamesStillMap() {
        XCTAssertEqual(CaptionStyle("Glow serif"), .glowSerif)
        XCTAssertEqual(CaptionStyle("Clean"), .clean)
        XCTAssertEqual(CaptionStyle("Big"), .big)
        XCTAssertEqual(CaptionStyle(nil), .clean)
        XCTAssertEqual(CaptionStyle("Claude's own"), .clean)
        for (name, style) in [("Editorial", CaptionStyle.editorial), ("Magazine", .magazine), ("Soft pill", .softPill), ("Warm serif", .warmSerif), ("Fun", .fun)] { XCTAssertEqual(CaptionStyle(name), style) }
    }

    func testEveryStyleDrawsASampleBox() {
        let size = CGSize(width: 1280, height: 720)
        for style in CaptionStyle.allCases {
            var l = Layer(.caption, start: 0, end: 2, by: "j1")
            l.box = .init(x: 0.1, y: 0.7, width: 0.8, height: 0.2)
            l.words = "a video *editor* makes $10 an hour"
            l.style = style.rawValue
            let image = LayerDraw.words(l, size: size)
            XCTAssertNotNil(image, style.rawValue)
            XCTAssertEqual(image?.extent.width, 1024, style.rawValue)
        }
    }

    private func words(_ s: String) -> [SpokenCaption.Token] { SpokenCaption.tokens(s) }

    func testStrongWordsAreStarsNumbersAndPowerWords() {
        XCTAssertEqual(words("a video *editor* makes $10, an hour.").filter(\.strong).map(\.text), ["editor", "$10"])
        XCTAssertEqual(words("You can never stop").filter(\.strong).map(\.text), ["never", "stop"])
        XCTAssertEqual(words("I opened the restaurant in").filter(\.strong).map(\.text), ["restaurant"], "the longest word when nothing else stands out")
        XCTAssertEqual(words("and it is on").filter(\.strong), [])
        XCTAssertEqual(words("\u{201C}Wow,\u{201D} he said. Really?").map(\.text), ["Wow", "he", "said", "Really?"])
    }

    private func caption(_ text: String, _ show: CaptionShow, style: String = "Editorial") -> Layer {
        var l = Layer(.caption, start: 0, end: 4)
        l.words = text
        CaptionLook(show: show, size: .medium, style: style).put(on: &l, aspect: 16.0 / 9, keepPlace: false)
        return l
    }

    func testOneWordAtATimeAndNeverMoreThanFiveRows() throws {
        let times = [0, 0.5, 1, 1.5, 2, 2.5, 3]
        let one = try XCTUnwrap(SpokenCaption(caption("one two three four five six seven", .word), size: LayerRenderTests.size, times: times))
        XCTAssertEqual(one.shown(at: 0), 0..<1)
        XCTAssertEqual(one.shown(at: 1.2), 2..<3)
        XCTAssertEqual(one.shown(at: nil).count, 1)
        let rows = try XCTUnwrap(SpokenCaption(caption("one two three four five six seven", .rows), size: LayerRenderTests.size, times: times))
        XCTAssertEqual(rows.shown(at: 1.2), 0..<3)
        XCTAssertEqual(rows.shown(at: 2), 0..<5)
        XCTAssertEqual(rows.shown(at: 2.6), 5..<6, "the sixth starts over")
        XCTAssertEqual(rows.shown(at: nil), 0..<5)
    }

    func testWordsComeWhenTheyAreSaid() throws {
        let heard = [Word(text: " So", start: 1, end: 1.2), Word(text: " money,", start: 2, end: 2.4), Word(text: " never", start: 3, end: 3.2), Word(text: " sleeps", start: 3.5, end: 3.9)]
        var l = Layer(.caption, start: 1, end: 4.5)
        l.words = "so money *never* sleeps"
        XCTAssertEqual(SpokenCaption.said(l, in: heard), [1, 2, 3, 3.5])
        l.words = "so cash never sleeps"
        XCTAssertEqual(SpokenCaption.said(l, in: heard), [1, 2, 3, 3.5], "a fixed word comes between its neighbors")
        l.words = "something else entirely here"
        XCTAssertNil(SpokenCaption.said(l, in: heard))
        // 2.2 to 3 is cut, so what comes after it comes sooner.
        let clock = Timeline.clock([.init(.init(start: 0, end: 2.2)), .init(.init(start: 3, end: 6))])
        for (a, b) in zip(clock(l, [1, 2, 3, 3.5]), [0, 1, 1.2, 1.7]) { XCTAssertEqual(a, b, accuracy: 0.001) }
    }

    func testCaptionsForAWholeTake() {
        let text = ["One", "two", "three.", "Four", "five", "six", "seven", "eight", "nine", "gone", "ten"]
        let said = text.enumerated().map { Word(text: " " + $1, start: Double($0), end: Double($0) + 0.8) }
        let all = Timeline().captions(from: said, look: .init(show: .rows, size: .large, style: "Magazine"), aspect: 1, length: 11) { $0.text == " gone" }
        XCTAssertEqual(all.map(\.words), ["One two three.", "Four five six seven eight", "nine", "ten"])
        XCTAssertEqual(all[0].end, 3, "stays until the next")
        XCTAssertTrue(all.allSatisfy { $0.show == .rows && $0.textSize == .large && $0.style == "Magazine" && $0.by == Layer.you })
        XCTAssertTrue(zip(all, all.dropFirst()).allSatisfy { $0.end <= $1.start })
    }

    func testOldCaptionsStayAsTheyWere() throws {
        var l = Layer(.caption, start: 0, end: 1)
        l.words = "as it was"
        XCTAssertNil(l.showsWords)
        l.style = "Clean"
        XCTAssertNil(SpokenCaption(l, size: LayerRenderTests.size))
        XCTAssertNotNil(LayerDraw.words(l, size: LayerRenderTests.size))
        l.show = .rows
        l.textSize = .large
        let back = try JSONDecoder().decode(Layer.self, from: JSONEncoder().encode(l))
        XCTAssertEqual(back, l)
        XCTAssertNotNil(SpokenCaption(back, size: LayerRenderTests.size), "an older style can show words too")
    }

    private let drawer = CIContext()

    /// The pixels, 4 bytes each, rows from the top.
    private func pixels(_ i: CIImage) throws -> (p: [UInt8], w: Int, h: Int) {
        let g = try XCTUnwrap(drawer.createCGImage(i, from: i.extent)), w = g.width, h = g.height
        var p = [UInt8](repeating: 0, count: w * h * 4)
        CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(g, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (p, w, h)
    }

    /// Where the letters are, without their shadow.
    private func inked(_ i: CIImage) throws -> CGRect {
        let (p, w, h) = try pixels(i)
        var (x1, y1, x2, y2) = (w, h, -1, -1)
        for y in 0..<h { for x in 0..<w where p[(y * w + x) * 4 + 3] > 200 { (x1, y1, x2, y2) = (min(x1, x), min(y1, y), max(x2, x), max(y2, y)) } }
        return CGRect(x: x1, y: y1, width: x2 - x1 + 1, height: y2 - y1 + 1)
    }

    /// How many pixels are this color, give or take a little.
    private func count(_ hex: Int, in i: CIImage) throws -> Int {
        let (p, w, h) = try pixels(i), want = [hex >> 16 & 255, hex >> 8 & 255, hex & 255]
        return (0..<w * h).filter { n in p[n * 4 + 3] > 250 && (0..<3).allSatisfy { abs(Int(p[n * 4 + $0]) - want[$0]) < 6 } }.count
    }

    /// Each size is larger, in every style, shape and way of showing, and nothing touches the edge of its box.
    func testEverySizeInEveryStyleAndShape() throws {
        for size in [CGSize(width: 640, height: 360), .init(width: 360, height: 640)] { for style in CaptionStyle.allCases where style.accent != nil { for show in CaptionShow.allCases {
            var last = 0.0
            for s in CaptionSize.allCases {
                var l = Layer(.caption, start: 0, end: 2)
                l.words = "you can make $10 today"
                CaptionLook(show: show, size: s, style: style.rawValue).put(on: &l, aspect: size.width / size.height, keepPlace: false)
                let image = try XCTUnwrap(LayerDraw.words(l, size: size)), ink = try inked(image), what = "\(style) \(show) \(s) \(size)"
                XCTAssertGreaterThan(ink.height, last * 1.15, what)
                XCTAssertTrue(ink.minX > 0 && ink.minY > 0 && ink.maxX < image.extent.width - 1 && ink.maxY < image.extent.height - 1, "\(what) \(ink) in \(image.extent)")
                last = ink.height
            }
        } } }
    }

    /// A name macOS doesn't find quietly gives another font.
    func testEveryFontOfTheKitsIsThere() {
        CaptionFonts.register()
        for style in CaptionStyle.allCases { for font in [style.font, style.accent?.font].compactMap({ $0 }) {
            XCTAssertEqual(CTFontCopyPostScriptName(CTFontCreateWithName(font as CFString, 40, nil)) as String, font, style.rawValue)
        } }
        XCTAssertEqual(CaptionStyle.fun.font, "CaveatRoman-Bold")
        XCTAssertEqual(CaptionStyle.fun.accent?.font, "PermanentMarker-Regular")
    }

    /// Handwriting hangs low and the marker is wide. Every letter stays inside its box, in every size and place.
    func testFunIsNeverCutOff() throws {
        let size = CGSize(width: 640, height: 360), tall = CGSize(width: 360, height: 640)
        let texts = ["jumpy fig *gypsy* quay fly", "*WWWMMWWW* *Qgjpqy* fjord", "*extraordinarily* jiggly", "The quick brown fox jumps", "over *THE* lazy dog $1,750,000", "\u{00C5}ngstr\u{00F6}m *\u{00C9}t\u{00E9}* \u{00E7}a"]
        let scene = CaptionPlace.Scene(faces: [[.init(x: 0.4, y: 0.22, width: 0.2, height: 0.3)]])
        for frame in [size, tall] { for show in CaptionShow.allCases { for s in CaptionSize.allCases { for place in CaptionPlace.allCases { for text in texts {
            var l = Layer(.caption, start: 0, end: 2)
            l.words = text
            CaptionLook(show: show, size: s, style: "Fun").put(on: &l, aspect: frame.width / frame.height, keepPlace: false)
            l.box = place.box(show, s, aspect: frame.width / frame.height, in: scene)
            let spoken = try XCTUnwrap(SpokenCaption(l, size: frame))
            for t in show == .word ? spoken.times.map(Optional.some) : [nil] {
                let image = try XCTUnwrap(spoken.image(at: t)), ink = try inked(image)
                XCTAssertTrue(ink.minX > 0 && ink.minY > 0 && ink.maxX < image.extent.width - 1 && ink.maxY < image.extent.height - 1, "\(text) \(show) \(s) \(place) \(frame) \(ink) in \(image.extent)")
            }
        } } } } }
    }

    func testFunIsWhiteAndGold() throws {
        let image = try XCTUnwrap(LayerDraw.words(caption("never trade time for money", .rows, style: "Fun"), size: .init(width: 1280, height: 720)))
        XCTAssertGreaterThan(try count(0xFFFFFF, in: image), 200)
        XCTAssertGreaterThan(try count(0xE8C27A, in: image), 200)
    }

    // MARK: Your own colors

    func testYourOwnColorsInEveryStyleAndWay() throws {
        for style in CaptionStyle.allCases { for show in [CaptionShow.word, .rows, nil] {
            var l = caption("*never* trade time", show ?? .rows, style: style.rawValue)
            l.show = show
            l.textColor = "#20C0FF"
            l.accentColor = "#FF5080"
            let what = "\(style) \(String(describing: show))", size = CGSize(width: 1280, height: 720)
            let strong = try XCTUnwrap(LayerDraw.words(l, size: size, at: show == .word || l.showsWords == .word ? 0 : nil))
            XCTAssertGreaterThan(try count(0xFF5080, in: strong), 100, what)
            let plain = try XCTUnwrap(LayerDraw.words(l, size: size, at: show == .word || l.showsWords == .word ? 1.8 : nil))
            XCTAssertGreaterThan(try count(0x20C0FF, in: plain), 100, what)
            XCTAssertEqual(try count(0xFFFFFF, in: plain), 0, what)
        } }
    }

    func testWordsOnAPillStayReadable() throws {
        let pill = CaptionStyle.softPill
        XCTAssertEqual(pill.accentColor(), pill.accent?.pill)
        let pink = try XCTUnwrap(pill.accent("#FF9EC4")), navy = try XCTUnwrap(pill.accent("#101840"))
        XCTAssertEqual(pink.pill, pill.accentColor("#FF9EC4"))
        XCTAssertEqual(pink.color, pill.accent?.color, "dark words, as before")
        XCTAssertEqual(navy.color, CaptionStyle.clean.color(), "white on a pill too dark for them")
    }

    func testColorsAreKeptAndOldFilesHaveNone() throws {
        let old = try JSONDecoder().decode(Layer.self, from: Data(#"{"kind":"caption","id":"a","start":0,"end":1,"text":"as *it* was","style":"Magazine","show":"rows"}"#.utf8))
        XCTAssertNil(old.textColor)
        XCTAssertNil(old.accentColor)
        XCTAssertEqual(CaptionStyle.magazine.color(old.textColor), CaptionStyle.magazine.color())
        var l = old
        (l.textColor, l.accentColor) = ("#20C0FF", "#ff5080")
        let back = try JSONDecoder().decode(Layer.self, from: JSONEncoder().encode(l))
        XCTAssertEqual(back, l)
        XCTAssertEqual(back.textColor, "#20C0FF")
        XCTAssertEqual(back.accentColor, "#FF5080")
        (l.textColor, l.accentColor) = (nil, nil)
        XCTAssertEqual(l, old, "a reset leaves nothing behind")
        let odd = try JSONDecoder().decode(Layer.self, from: Data(#"{"kind":"caption","id":"a","start":0,"end":1,"text":"x","textColor":"red","accentColor":7}"#.utf8))
        XCTAssertNil(odd.textColor)
        XCTAssertNil(odd.accentColor)
        XCTAssertNil(HexColor.read("#12345"))
        XCTAssertNil(HexColor.read("+12345"))
        XCTAssertEqual(HexColor.write(red: 1.2, green: 0.5, blue: -1), "#FF8000")
    }

    /// A clip keeps the colors it was made in, so the app writes the words once there are others.
    func testAColorTakesOverFromAClip() {
        var l = Layer(.caption, start: 0, end: 1, by: "j1")
        (l.words, l.style, l.asset) = ("Hi", "Clean", .init(job: "j1", file: "a.mov"))
        l.madeWith = ("Hi", "Clean")
        XCTAssertTrue(l.clipIsCurrent)
        l.textColor = "#20C0FF"
        XCTAssertFalse(l.clipIsCurrent)
        l.textColor = nil
        XCTAssertTrue(l.clipIsCurrent)
    }

    /// Pictures of every style and size, when a folder for them is given.
    func testPicturesOfEveryStyle() throws {
        guard let out = ProcessInfo.processInfo.environment["CAPTION_SHOTS"] else { throw XCTSkip("CAPTION_SHOTS is not set") }
        let size = CGSize(width: 1280, height: 1376), back = CIImage(color: CIColor(red: 0.2, green: 0.22, blue: 0.265)).cropped(to: CGRect(origin: .zero, size: size))
        func save(_ l: Layer, _ name: String, at t: Double? = nil) throws {
            let box = l.box, words = try XCTUnwrap(LayerDraw.words(l, size: size, at: t))
            let image = words.transformed(by: .init(translationX: box.x * size.width, y: (1 - box.y - box.height) * size.height)).composited(over: back)
            try NSBitmapImageRep(cgImage: XCTUnwrap(drawer.createCGImage(image, from: back.extent))).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
        for style in CaptionStyle.allCases where style.accent != nil { for s in CaptionSize.allCases {
            for (name, text) in [("gold", "*money*"), ("white", "*x* trade")] {
                var one = Layer(.caption, start: 0, end: 2)
                one.words = text
                CaptionLook(show: .word, size: s, style: style.rawValue).put(on: &one, aspect: size.width / size.height, keepPlace: false)
                one.box.y = 0.5 - one.box.height / 2
                try save(one, "\(style.rawValue)-word-\(name)-\(s.rawValue)", at: name == "gold" ? 0 : 1.9)
            }
            var rows = Layer(.caption, start: 0, end: 2)
            rows.words = "never trade time for money"
            CaptionLook(show: .rows, size: s, style: style.rawValue).put(on: &rows, aspect: size.width / size.height, keepPlace: false)
            rows.box.y = 0.5 - rows.box.height / 2
            try save(rows, "\(style.rawValue)-rows-\(s.rawValue)")
            (rows.textColor, rows.accentColor) = ("#BDEBFF", "#FF7AA8")
            try save(rows, "\(style.rawValue)-own-\(s.rawValue)")
        } }
    }
}
