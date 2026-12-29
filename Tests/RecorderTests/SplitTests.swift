import AVFoundation
import XCTest
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render

/// Splitting one thing or everything. A split changes nothing in the video. Short made-up takes, and nothing is heard.
final class SplitTests: XCTestCase {
    private var dir: URL!
    private var movie: URL { dir.appendingPathComponent("REC_1.mov") }
    private var wav: URL { dir.appendingPathComponent("REC_1.WAV") }
    private var assets: URL { dir.appendingPathComponent("jobs/j1/assets") }
    private static let size = CGSize(width: 640, height: 360)

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("split-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func layer(_ kind: Layer.Kind, _ start: Double, _ end: Double, id: String? = nil) -> Layer { Layer(kind, start: start, end: end, by: "j1", id: id ?? kind.rawValue) }
    private var whole: [Timeline.Piece] { [.init(.init(start: 0, end: 5))] }
    private func times(_ l: Layer) -> [Double] { CaptionTimes.recorded(l, said: []) }

    // MARK: What is split

    func testTheVoiceAndThePictureTogetherAndAlone() {
        var t = Timeline()
        let all = [Timeline.Range(start: 0, end: 5)]
        XCTAssertFalse(t.splitBoth(at: 0.01, in: all), "too short on one side")
        XCTAssertFalse(t.splitBoth(at: 4.99, in: all))
        XCTAssertTrue(t.split(.voice, at: 2, in: all))
        XCTAssertFalse(t.split(.voice, at: 2.01, in: all), "already split there")
        XCTAssertEqual(t.voiceSplits, [2])
        XCTAssertNil(t.pictureSplits)
        XCTAssertEqual(t.splits, [])
        XCTAssertTrue(t.splitBoth(at: 2, in: all))
        XCTAssertNil(t.voiceSplits, "one split is enough for both")
        XCTAssertFalse(t.split(.picture, at: 2, in: all))
        XCTAssertTrue(t.split(.picture, at: 3, in: all))
        t.join(.picture, .init(start: 3, end: 5), in: 5)
        XCTAssertNil(t.pictureSplits)
        XCTAssertTrue(t.split(.voice, at: 3, in: all))
        t.quiet = [.init(start: 2, end: 3)]
        t.join(.voice, .init(start: 3, end: 5), in: 5)
        XCTAssertEqual(t.quiet, [.init(start: 2, end: 5)], "silent, as what is before it")
        t.quiet = []

        t.toggleDark(.init(start: 1, end: 2), in: 5)
        XCTAssertEqual(t.dark, [.init(start: 1, end: 2)])
        XCTAssertEqual(t.quiet, [], "the voice plays on")
        t.toggleDark(.init(start: 1, end: 2), in: 5)
        XCTAssertNil(t.dark)
    }

    func testNewFieldsAreKeptAndAnOldFileIsAsItWas() throws {
        var t = Timeline()
        let old = try JSONEncoder().encode(t)
        let written = try JSONSerialization.jsonObject(with: old) as? [String: Any]
        let names = try XCTUnwrap(written)
        for name in ["voiceSplits", "pictureSplits", "dark"] { XCTAssertNil(names[name]) }
        XCTAssertEqual(try JSONDecoder().decode(Timeline.self, from: old), t)
        (t.voiceSplits, t.pictureSplits, t.dark) = ([1], [2], [.init(start: 2, end: 3)])
        XCTAssertEqual(try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t)), t)
    }

    func testALayerIsTwoThatGoOn() throws {
        var t = Timeline()
        var sound = layer(.sound, 1, 4)
        sound.asset = .init(job: "j1", file: "a.wav")
        sound.from = 0.5
        sound.answered = Note("a pop", start: 1, x: 0.5, y: 0.5)
        sound.note = sound.answered?.id
        sound.z = 3
        t.layers = [sound, layer(.transition, 1, 4)]
        XCTAssertNil(t.splitLayer("sound", at: 1.05, pieces: whole, times: times), "too short")
        XCTAssertNil(t.splitLayer("sound", at: 4.5, pieces: whole, times: times), "not there")
        XCTAssertNil(t.splitLayer("transition", at: 2, pieces: whole, times: times))
        let id = try XCTUnwrap(t.splitLayer("sound", at: 2, pieces: whole, times: times))
        let one = try XCTUnwrap(t.layer("sound")), two = try XCTUnwrap(t.layer(id))
        XCTAssertEqual([one.start, one.end, two.start, two.end], [1, 2, 2, 4])
        XCTAssertEqual([one.from, two.from], [0.5, 1.5])
        XCTAssertNotNil(one.answered)
        XCTAssertNil(two.answered)
        XCTAssertNil(two.note)
        XCTAssertEqual(two.z, 3)
        XCTAssertEqual(t.layers?.map(\.id), ["sound", id, "transition"])
        XCTAssertEqual(t.joinedLayers.first { $0.id == "sound" }?.end, 4, "they play as one")

        // Moved away, each is a layer of its own again.
        t.changeLayer(id) { ($0.start, $0.end) = (2.5, 4.5) }
        XCTAssertEqual(t.joinedLayers.count, 3)
        // Changed, too.
        t.changeLayer(id) { ($0.start, $0.end) = (2, 4); $0.volume = 0.2 }
        XCTAssertEqual(t.joinedLayers.count, 3)
    }

    func testACaptionNeedsAWordOnEachSide() throws {
        var t = Timeline()
        var one = layer(.caption, 1, 4), many = layer(.caption, 1, 4, id: "many")
        (one.words, many.words) = ("hello", "*one two* three four")
        t.layers = [one, many]
        XCTAssertNil(t.splitLayer("caption", at: 2, pieces: whole, times: times), "one word")
        let id = try XCTUnwrap(t.splitLayer("many", at: 2, pieces: whole, times: times))
        XCTAssertEqual(CaptionSplit.words(t.layer("many")?.words ?? "") + CaptionSplit.words(t.layer(id)?.words ?? ""), ["one", "two", "three", "four"])
        XCTAssertEqual(t.joinedLayers.map(\.words), ["hello", "*one two* three four"])
        // Split again, the first half.
        XCTAssertNotNil(t.splitLayer("many", at: 1.5, pieces: whole, times: times))
        XCTAssertEqual(t.joinedLayers.map(\.words), ["hello", "*one two* three four"])
        // A word changed makes them captions of their own.
        t.changeLayer(id) { $0.words = "something else" }
        XCTAssertEqual(t.joinedLayers.count, 3)
    }

    func testAMovingMaskKeepsItsPathAndANoteIsTwo() throws {
        var t = Timeline()
        var blur = Blur(.box, box: .init(x: 0.1, y: 0.1, width: 0.2, height: 0.2), from: 1, to: 4)
        blur.moves = true
        blur.keys.append(.init(at: 3, box: .init(x: 0.5, y: 0.5, width: 0.2, height: 0.2)))
        t.blurs = [blur]
        XCTAssertNil(t.splitBlur(blur.id, at: 3.95))
        let id = try XCTUnwrap(t.splitBlur(blur.id, at: 2))
        let one = try XCTUnwrap(t.blur(blur.id)), two = try XCTUnwrap(t.blur(id))
        for k in [1.0, 1.5, 1.99] { XCTAssertEqual(one.box(at: k).x, blur.box(at: k).x, accuracy: 1e-9) }
        for k in [2.0, 2.5, 3, 3.9] { XCTAssertEqual(two.box(at: k).x, blur.box(at: k).x, accuracy: 1e-9) }
        for k in [1.9, 1.999, 2.0, 2.001, 2.1] { XCTAssertEqual([one, two].filter { $0.covers(k) }.count, 1, "at \(k)") }

        var note = Note("here", start: 1, x: 0.5, y: 0.5)
        t.notes = [note]
        XCTAssertNil(t.splitNote(note.id, at: 2), "no end")
        note.end = 4
        t.notes = [note]
        let second = try XCTUnwrap(t.splitNote(note.id, at: 2))
        XCTAssertEqual(t.notes?.map { [$0.start, $0.end ?? 0] }, [[1, 2], [2, 4]])
        XCTAssertNotEqual(second, note.id)
    }

    func testAHiddenPictureGoesWithACopyOfItsPart() {
        var t = Timeline()
        t.splits = [2]
        t.toggleDark(.init(start: 0, end: 2), in: 5)
        XCTAssertNotNil(t.duplicate(.clip(.init(start: 0, end: 2)), in: 5))
        XCTAssertEqual(t.blacked(t.pieces(in: 5, files: []), in: 5), [.init(start: 0, end: 4)], "both of them")
    }

    func testAnItemsBarBreaksWhereTheViewWasSplit() {
        let has: [CardSource] = [.me, .screen(0)], scene = SceneLayout().arranged(.round, has: has, main: .screen(0), .wide)
        let layout = [SceneFile.Shown(range: .init(start: 0, end: 2), scene: scene), .init(range: .init(start: 2, end: 5), scene: scene)]
        let recorded: [CardSource: [Timeline.Range]] = [.me: [.init(start: 0, end: 5)], .screen(0): [.init(start: 0, end: 5)]]
        XCTAssertEqual(ItemRows.rows(layout, recorded: recorded)[.me]?.count, 1)
        XCTAssertEqual(ItemRows.rows(layout, recorded: recorded, breaks: [2])[.me]?.map(\.range), [.init(start: 0, end: 2), .init(start: 2, end: 5)])
    }

    // MARK: The video is the same

    /// A picture that differs from place to place and from frame to frame, so anything that shifts shows.
    private func pattern(_ url: URL, seconds: Double, tint: Int) async throws {
        try await LayerRenderTests.movie(url, size: Self.size, codec: .h264, seconds: seconds) { i in
            LayerRenderTests.buffer(Self.size) { x, y in
                let square: Int = ((x + i * 4) / 40 + y / 40) % 2
                let blue = UInt8(square * 160 + 40), green = UInt8((i * 3 + tint) % 250), red = UInt8(y * 250 / 360)
                return (blue, green, red, 255)
            }
        }
    }

    private func everything() async throws -> (EditMedia, Timeline) {
        try await pattern(movie, seconds: 5, tint: 0)
        try LayerRenderTests.tone(wav, seconds: 5, level: 0.1)
        try await pattern(assets.appendingPathComponent("anim.mov"), seconds: 5, tint: 90)
        try LayerRenderTests.tone(assets.appendingPathComponent("pop.wav"), seconds: 5, level: 0.2)
        var zoom = layer(.zoom, 1, 4), broll = layer(.broll, 1, 4), picture = layer(.graphic, 1, 4), spoken = layer(.caption, 1, 4), still = layer(.caption, 1, 4, id: "still"), sound = layer(.sound, 1, 4)
        (zoom.amount, zoom.enter) = (1.8, .pop)
        (broll.box, broll.enter, broll.asset) = (.init(x: 0.05, y: 0.05, width: 0.3, height: 0.3), .fade, .init(job: "j1", file: "anim.mov"))
        (picture.box, picture.enter, picture.asset) = (.init(x: 0.6, y: 0.05, width: 0.3, height: 0.3), .slide, .init(job: "j1", file: "anim.mov"))
        (spoken.words, spoken.style, spoken.show, spoken.box) = ("one two three four five six seven", "Editorial", .rows, .init(x: 0.05, y: 0.4, width: 0.4, height: 0.55))
        (still.words, still.style, still.box, still.enter) = ("all of *these words* at once", "Soft pill", .init(x: 0.5, y: 0.7, width: 0.45, height: 0.25), .pop)
        still.show = .rows
        sound.asset = .init(job: "j1", file: "pop.wav")
        var blur = Blur(.box, box: .init(x: 0.4, y: 0.2, width: 0.15, height: 0.3), from: 1, to: 4)
        blur.moves = true
        blur.keys.append(.init(at: 3.5, box: .init(x: 0.7, y: 0.5, width: 0.15, height: 0.3)))
        var t = Timeline()
        (t.layers, t.blurs) = ([zoom, broll, picture, spoken, still, sound], [blur])
        var media = try await EditMedia.open(movie: movie, wav: wav)
        await media.openLayers(t)
        XCTAssertEqual(media.layerProblems(t), [])
        return (media, t)
    }

    private func split(_ t: Timeline, at: [Double], _ media: EditMedia) -> Timeline {
        var t = t
        for s in at {
            t.splitBoth(at: s, in: t.clips(in: media.length))
            t.splitOverlays(at: s, pieces: media.pieces(t), times: times)
        }
        return t
    }

    private func pixels(_ media: EditMedia, _ t: Timeline, at seconds: [Double]) async throws -> [[UInt8]] {
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: true)
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        var out: [[UInt8]] = []
        for s in seconds {
            let image = try await maker.image(at: EditMedia.time(s)).image
            var p = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let c = CGContext(data: &p, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            out.append(p)
        }
        return out
    }

    private func apart(_ a: [UInt8], _ b: [UInt8]) -> Int { a.count == b.count ? zip(a, b).filter { abs(Int($0) - Int($1)) > 3 }.count : .max }

    /// The mix as samples in memory. Nothing is played.
    private func samples(_ media: EditMedia, _ t: Timeline) async throws -> [Float] {
        let built = try media.build(t, pieces: media.pieces(t), picture: false, voice: true)
        let reader = try AVAssetReader(asset: built.asset)
        let out = AVAssetReaderAudioMixOutput(audioTracks: try await built.asset.loadTracks(withMediaType: .audio), audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1])
        out.audioMix = built.mix
        reader.add(out)
        XCTAssertTrue(reader.startReading())
        var all: [Float] = []
        while let next = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(next) else { continue }
            var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            _ = part.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
            all += part
        }
        return all
    }

    func testSplittingEverythingChangesNothing() async throws {
        let (media, t) = try await everything()
        // Early, while things are still coming in, and in the middle.
        let cut = split(t, at: [1.1, 2], media)
        XCTAssertEqual(cut.layers?.count, 18, "six layers, each in three")
        XCTAssertEqual(cut.blurs?.count, 3)
        XCTAssertEqual(cut.splits, [1.1, 2])
        let frame = 1.0 / 30
        let moments: [Double] = [1, 1 + 2 * frame, 1.1 - frame, 1.1, 1.1 + frame, 1.2, 2 - frame, 2, 2 + frame, 3, 3.9]
        let before = try await pixels(media, t, at: moments), after = try await pixels(media, cut, at: moments)
        for (i, s) in moments.enumerated() { XCTAssertLessThan(apart(before[i], after[i]), 20, "at \(s)") }
        // The check does see a difference.
        var other = t
        other.changeLayer("zoom") { $0.amount = 1.6 }
        let changed = try await pixels(media, other, at: [2])
        XCTAssertGreaterThan(apart(before[7], changed[0]), 1000)

        let heard = try await samples(media, t), now = try await samples(media, cut)
        XCTAssertEqual(heard.count, now.count)
        XCTAssertGreaterThan(heard.map(abs).max() ?? 0, 0.1)
        XCTAssertLessThan(zip(heard, now).map { abs($0 - $1) }.max() ?? 1, 0.002)
    }

    func testAHiddenPictureIsBlackUnderTheCaptionAndTheVoicePlaysOn() async throws {
        let (media, t) = try await everything()
        var dark = t
        dark.toggleDark(.init(start: 2, end: 3), in: media.length)
        let shown = try await pixels(media, t, at: [1.5, 2.5, 3.5]), hidden = try await pixels(media, dark, at: [1.5, 2.5, 3.5])
        XCTAssertLessThan(apart(shown[0], hidden[0]), 20)
        XCTAssertLessThan(apart(shown[2], hidden[2]), 20)
        let w = Int(Self.size.width), corner = (Int(Self.size.height) - 5) * w * 4 + (w - 5) * 4, top = 4 * (w / 2)
        for i in [corner, top] { XCTAssertEqual(Array(hidden[1][i..<i + 3]).filter { $0 < 8 }.count, 3, "black where the picture was") }
        let white = stride(from: 0, to: hidden[1].count, by: 4).filter { hidden[1][$0] > 230 && hidden[1][$0 + 1] > 230 && hidden[1][$0 + 2] > 230 }.count
        XCTAssertGreaterThan(white, 100, "the captions are still there")
        let a = try media.build(t, pieces: media.pieces(t), picture: true, voice: true), b = try media.build(dark, pieces: media.pieces(dark), picture: true, voice: true)
        XCTAssertEqual(a.asset.duration, b.asset.duration)
        let one = try await samples(media, t), two = try await samples(media, dark)
        XCTAssertEqual(one, two)

        // With nothing else to draw, the picture is composed only for this.
        var plain = Timeline()
        plain.toggleDark(.init(start: 2, end: 3), in: media.length)
        let black = try await pixels(media, plain, at: [1.5, 2.5])
        XCTAssertGreaterThan(black[0].enumerated().filter { $0.offset % 4 != 3 && $0.element > 30 }.count, 1000)
        XCTAssertEqual(black[1].enumerated().filter { $0.offset % 4 != 3 && $0.element > 8 }.count, 0)
        XCTAssertNil(try media.build(Timeline(), pieces: media.pieces(Timeline()), picture: true, voice: true).video, "without it, as before")

        let session = try ExportKind.hevc.session(media, plain)
        await session.export()
        XCTAssertEqual(session.status, .completed)
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: try XCTUnwrap(session.outputURL)))
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.zero, .zero)
        let image = try await maker.image(at: EditMedia.time(2.5)).image
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: -100, y: -100, width: image.width, height: image.height))
        XCTAssertLessThan(p[0..<3].max() ?? 255, 8)
    }

    // MARK: In the editor

    @MainActor
    private func open(_ t: Timeline) async throws -> EditorModel {
        let movie = try await SizedTakes.make(dir, camera: Self.size, screen: nil, seconds: 8, codec: .h264)
        var saved = try Edit.load(for: movie)
        saved.timeline = t
        try saved.save(for: movie)
        let e = EditorModel(await TakeLibrary.item(movie))
        XCTAssertTrue(e.player.isMuted, "tests make no sound")
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    private func full() -> Timeline {
        var t = Timeline()
        var words = layer(.caption, 1, 6)
        words.words = "one two three four five six"
        var note = Note("here", start: 1, x: 0.5, y: 0.5)
        note.end = 6
        t.layers = [layer(.zoom, 1, 6), words]
        t.blurs = [Blur(.box, box: .init(x: 0.1, y: 0.1, width: 0.2, height: 0.2), from: 1, to: 6)]
        t.notes = [note]
        return t
    }

    @MainActor
    func testCSplitsEverythingInOneStepAndTheKeys() async throws {
        let e = try await open(full()), model = AppModel.shared, room = model.room
        defer { model.edit = nil; model.room = room; e.close() }
        model.edit = e
        model.room = .cutting
        func press(_ text: String, _ code: UInt16) throws -> Bool {
            model.act(try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
        }
        let was = e.timeline
        e.seek(3)
        XCTAssertTrue(try press("c", 8))
        XCTAssertEqual(e.timeline.splits.count, 1)
        XCTAssertEqual(e.timeline.layers?.count, 4)
        XCTAssertEqual(e.timeline.blurs?.count, 2)
        XCTAssertEqual(e.timeline.notes?.count, 2)
        XCTAssertEqual(e.history.past.map(\.name), ["Split"])
        e.undo()
        XCTAssertEqual(e.timeline, was, "one step undoes all of it")
        XCTAssertFalse(e.canUndo)

        e.seek(4)
        XCTAssertTrue(try press("s", 1))
        XCTAssertEqual(e.timeline.splits.count, 1)
        XCTAssertEqual(e.timeline.layers?.count, 4)
        XCTAssertTrue(try press("u", 32))
        XCTAssertTrue(e.original)
        XCTAssertTrue(try press("u", 32))
        XCTAssertFalse(e.original)
        XCTAssertEqual(AppModel.pausedCommand(key: "c", keyCode: 8, paused: true, over: false), .split)
        XCTAssertNil(AppModel.pausedCommand(key: "c", keyCode: 8, paused: false, over: false))
    }

    /// Also where only you show, and nothing else says so.
    @MainActor
    func testTheViewRowShowsItsSplit() async throws {
        let movie = try await SizedTakes.make(dir, camera: Self.size, screen: Self.size, seconds: 6, codec: .h264)
        let e = EditorModel(await TakeLibrary.item(movie))
        defer { e.close() }
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(e.viewGaps.count, 1)
        e.seek(3)
        e.splitScreen()
        XCTAssertEqual(e.viewGaps.count, 2)
        XCTAssertEqual(e.viewGaps.last?.start ?? 0, 3, accuracy: 0.05)
        XCTAssertEqual(e.timeline.splits, [], "only the view")
        e.joinScreen(at: 4)
        XCTAssertEqual(e.viewGaps.count, 1)
    }

    @MainActor
    func testOneThingAtATime() async throws {
        let e = try await open(full())
        defer { e.close() }
        e.seek(3)
        e.splitRow(.voice)
        XCTAssertEqual(e.timeline.voiceSplits?.count, 1)
        XCTAssertEqual(e.timeline.layers?.count, 2, "only the voice")
        guard case let .voice(second)? = e.selection else { return XCTFail("the second half is selected") }
        XCTAssertEqual(second.start, 3, accuracy: 0.05)
        XCTAssertNil(e.rowStretch(.picture, at: 5), "the picture is still one")
        XCTAssertEqual(e.rowStretch(.voice, at: 5), second)
        XCTAssertTrue(e.canSilence)
        e.deleteSelection()
        XCTAssertTrue(e.isSilent(second))
        XCTAssertEqual(e.timeline.cuts, [], "silenced, not deleted")
        e.silence()
        XCTAssertFalse(e.isSilent(second))

        e.seek(5)
        e.splitRow(.picture)
        guard case let .picture(last)? = e.selection else { return XCTFail() }
        e.deleteSelection()
        XCTAssertTrue(e.isPictureHidden(last))
        XCTAssertEqual(e.timeline.quiet, [])
        e.joinRow(.picture, last)
        XCTAssertNil(e.timeline.pictureSplits)
        XCTAssertNil(e.timeline.dark, "one with the part before it, which shows")
        XCTAssertNil(e.selection, "the stretch is gone")

        e.splitLayer("zoom", at: 3)
        guard case .layer? = e.selection else { return XCTFail() }
        XCTAssertEqual(e.timeline.layers?.count, 3)
        XCTAssertEqual(e.timeline.blurs?.count, 1)
    }
}
