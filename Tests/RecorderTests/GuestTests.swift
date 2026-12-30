import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render

/// The other person in a podcast take. Made-up sound, only ever written to files. No camera, mic or call is opened.
final class GuestTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")
    private let base = CMTime(value: 48_000_000, timescale: 48_000)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Holding the camera

    private final class Camera: HoldableCamera {
        var isInUseByAnotherApplication = false
        var locks = 0, most = 0, refuses = false
        func lockForConfiguration() throws {
            if refuses { throw RecorderError("busy") }
            locks += 1
            most = max(most, locks)
        }
        func unlockForConfiguration() { locks -= 1 }
    }

    func testTheCameraIsHeldOnceAndLetGo() throws {
        let hold = CameraHold(), a = Camera(), b = Camera()
        XCTAssertNil(hold.take(a))
        XCTAssertNil(hold.take(a), "A pause or a second call doesn't lock it again")
        XCTAssertEqual(a.locks, 1)
        var ran = 0
        try hold.with(a) { ran += 1 }
        XCTAssertEqual([ran, a.locks, a.most], [1, 1, 1], "Our own changes use the lock that is held")
        try hold.with(b) { ran += 1; XCTAssertEqual(b.locks, 1) }
        XCTAssertEqual([ran, b.locks], [2, 0])
        b.isInUseByAnotherApplication = true
        XCTAssertEqual(hold.take(b), "Shared with another app; holding its settings")
        XCTAssertEqual([a.locks, b.locks], [0, 1], "Another camera lets go of the first")
        hold.release()
        hold.release()
        XCTAssertEqual(b.locks, 0)
        a.refuses = true
        XCTAssertNotNil(hold.take(a))
        XCTAssertFalse(hold.isHeld, "The take goes on without it")
        XCTAssertThrowsError(try hold.with(a) { ran += 1 })
        hold.release()
        XCTAssertEqual([a.locks, ran], [0, 2])
    }

    // MARK: What is a call

    func testWhatIsACall() {
        for (app, title, call) in [
            ("us.zoom.xos", "Zoom Meeting", true), ("com.apple.FaceTime", nil, true), ("com.google.Chrome", "Meet - abc-defg-hij", true),
            ("com.apple.Safari", "Riverside.fm", true), ("com.google.Chrome", "Meeting notes - Google Docs", false), ("com.google.Chrome", nil, false),
            ("com.apple.TextEdit", "Zoom", false), (nil, "Zoom", false),
        ] as [(String?, String?, Bool)] { XCTAssertEqual(ScreenPick(app: app, title: title).isCall, call, "\(app ?? "-") \(title ?? "-")") }
    }

    // MARK: The call's sound

    private func frame(_ i: Int) -> CMSampleBuffer {
        var pb: CVPixelBuffer?, fmt: CMVideoFormatDescription?, sb: CMSampleBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb!, formatDescriptionOut: &fmt)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: base + CMTime(value: CMTimeValue(i), timescale: 30), decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb!, formatDescription: fmt!, sampleTiming: &timing, sampleBufferOut: &sb)
        return sb!
    }

    /// The first sample that isn't silence, from `from` on.
    private func starts(_ x: [Float], from: Int) -> Int? { x[min(from, x.count)...].firstIndex { abs($0) > 0.05 } }

    private func samples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        XCTAssertEqual(file.fileFormat.sampleRate, 48_000)
        XCTAssertEqual(file.fileFormat.channelCount, 1)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    /// Both hear the same bursts. There is a pause from 3 to 4 seconds, and the call sends nothing from 5 to 5.5.
    func testTheCallLinesUpWithTheMicThroughAPause() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        let url = Guest.voiceURL(for: files.movie), call = VoiceWriter(url: url, take: main)
        func sound(_ from: Int, _ n: Int) -> [Float] { 
            (from..<from + n).map { i -> Float in
                let at = i % 48_000
                return at >= 12_000 && at < 21_600 ? 0.5 * Float(sin(Double(i) * 0.0654)) : 0
            }
        }
        for i in 0..<240 {
            let from = i * 1600, pts = base + CMTime(value: CMTimeValue(from), timescale: 48_000)
            if i == 90 { main.pause(at: pts) }
            if i == 120 { main.resume(at: pts) }
            // The call's sound is there before the first picture.
            if i < 150 || i >= 165 { call.append(sound(from, 1600), pts: pts) }
            main.appendVideo(frame(i))
            main.appendAudio(sound(from, 1600), channels: 1, pts: pts)
            usleep(5000)
        }
        main.pause(at: base + CMTime(value: 8 * 48_000, timescale: 48_000))
        let done = await withCheckedContinuation { c in main.finish { c.resume(returning: $0) } }
        XCTAssertNil(done.problem)
        XCTAssertNil(call.finish(at: done.duration))
        XCTAssertEqual(done.duration, 7, accuracy: 0.1)
        let mine = try samples(files.wav), theirs = try samples(url)
        XCTAssertEqual(Double(theirs.count) / 48_000, done.duration, accuracy: 0.001, "As long as the take")
        // Bursts at 0.25 of each second. The second that was paused is gone. In the one at 5 the call was quiet.
        for second in [0, 1, 2, 3, 5, 6] {
            let a = try XCTUnwrap(starts(mine, from: second * 48_000)), b = try XCTUnwrap(starts(theirs, from: second * 48_000))
            XCTAssertEqual(a, b, accuracy: 1600, "Second \(second)")
            XCTAssertEqual(a, second * 48_000 + 12_000, accuracy: 1600)
        }
        XCTAssertNotNil(starts(Array(mine[4 * 48_000..<5 * 48_000]), from: 0))
        XCTAssertNil(starts(Array(theirs[4 * 48_000..<4 * 48_000 + 22_000]), from: 0), "Nothing came, so it's silence")
    }

    func testNoSoundIsNoFile() throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let main = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1), url = Guest.voiceURL(for: files.movie)
        let call = VoiceWriter(url: url, take: main)
        XCTAssertNil(call.finish(at: 5))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(try Guest.attach(to: files.movie, length: 5, marks: []))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Edit.url(for: files.movie).path), "A take of one person is left as it is")
    }

    // MARK: On disk

    func testRoundTripAndOldTakes() throws {
        var t = Timeline()
        let old = try JSONEncoder().encode(Edit(timeline: t))
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("guests"))
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("turns"))
        t.addCall("a.guest-1.WAV", for: "a.mov", length: 5)
        t.addCall("b.guest-1.WAV", for: "b.mov", length: 2)
        XCTAssertEqual(t.guests?.count, 1, "One person in both recordings")
        let id = try XCTUnwrap(t.guests?.first?.id)
        t.changeGuest(id) { $0.name = "Dana"; $0.volume = 1.5; $0.quiet = [.init(start: 1, end: 2)]; $0.clean = true; $0.sound = Sound.builtIn.first; $0.pictures = ["a.mov": [.init(file: "dana.mov", offset: 3)]] }
        var edit = Edit(timeline: t)
        edit.turns = ["a.mov": [.init(who: Turn.me, start: 0, end: 1), .init(who: id, start: 1, end: 2)]]
        let back = try JSONDecoder().decode(Edit.self, from: JSONEncoder().encode(edit))
        XCTAssertEqual(back, edit)
        XCTAssertEqual(Set(back.files), ["a.guest-1.WAV", "b.guest-1.WAV", "dana.mov"], "They count as used")
        XCTAssertEqual(t.guest(id)?.card, .guest(id))
        for (volume, want) in [(nil, 1), (9, 2), (-1, 0), (Double.nan, 1)] as [(Double?, Double)] {
            t.changeGuest(id) { $0.volume = volume }
            XCTAssertEqual(t.guest(id)?.gain, want)
        }
    }

    // MARK: In the video

    private func tone(_ hz: Double, _ seconds: Double, on: (Double) -> Bool = { _ in true }) -> [Float] {
        (0..<Int(seconds * 48_000)).map { i -> Float in
            let t = Double(i) / 48_000
            return on(t) ? Float(0.3 * sin(2 * .pi * hz * t)) : 0
        }
    }

    /// How much of one pitch there is, 0.3 for all of a tone from above.
    private func level(_ x: [Float], _ hz: Double, _ from: Double, _ to: Double) -> Double {
        let part = x[Int(from * 48_000)..<min(x.count, Int(to * 48_000))]
        var a = 0.0, b = 0.0
        for (i, v) in part.enumerated() { let p = 2 * .pi * hz * Double(i) / 48_000; a += Double(v) * cos(p); b += Double(v) * sin(p) }
        return 2 * (a * a + b * b).squareRoot() / Double(part.count)
    }

    private func render(_ built: EditMedia.Built, only: Int? = nil) async throws -> [Float] {
        let reader = try AVAssetReader(asset: built.asset)
        let tracks = try await built.asset.loadTracks(withMediaType: .audio)
        let out = AVAssetReaderAudioMixOutput(audioTracks: only.map { [tracks[$0]] } ?? tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
        out.audioMix = built.mix
        reader.add(out)
        XCTAssertTrue(reader.startReading())
        var x: [Float] = []
        while let sb = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
            var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            _ = part.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
            x += part
        }
        XCTAssertEqual(reader.status, .completed)
        return x
    }

    /// A take of 6 seconds: you are 440 Hz, the call is 880 Hz.
    private func take() async throws -> (movie: URL, t: Timeline, id: String) {
        let movie = dir.appendingPathComponent("REC_1.mov")
        try await SoundFixture.movie(movie, seconds: 6)
        _ = try SoundFixture.wav(tone(440, 6), in: dir, name: "REC_1.WAV")
        _ = try SoundFixture.wav(tone(880, 6), in: dir, name: "REC_1.guest-1.WAV")
        XCTAssertTrue(try Guest.attach(to: movie, length: 6, marks: []))
        let t = try XCTUnwrap(try Edit.load(for: movie).timeline)
        return (movie, t, try XCTUnwrap(t.guests?.first?.id))
    }

    private func open(_ movie: URL, _ t: Timeline) async throws -> EditMedia {
        var media = try await EditMedia.open(movie: movie, wav: EditMedia.wav(of: movie))
        media.guests = try await EditorModel.openGuests(EditorModel.guestVoices(t), near: movie)
        XCTAssertEqual(Set(media.guests.keys), Set(t.guestFiles))
        return media
    }

    func testEachVoiceHasItsOwnTrack() async throws {
        var (movie, t, id) = try await take()
        let media = try await open(movie, t)
        func sound(_ only: Int? = nil) async throws -> [Float] { try await render(try media.build(t, pieces: media.pieces(t), picture: false, voice: true), only: only) }
        var built = try media.build(t, pieces: media.pieces(t), picture: false, voice: true)
        let tracks = try await built.asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 2)
        var pitches: [Double] = []
        for i in 0..<2 {
            let x = try await render(built, only: i), a = level(x, 440, 1, 5), b = level(x, 880, 1, 5)
            XCTAssertLessThan(min(a, b), 0.002, "Only their own voice")
            XCTAssertEqual(max(a, b), 0.3, accuracy: 0.02)
            pitches.append(a > b ? 440 : 880)
        }
        XCTAssertEqual(Set(pitches), [440, 880])
        var x = try await sound()
        XCTAssertEqual(level(x, 440, 1, 5), 0.3, accuracy: 0.02)
        XCTAssertEqual(level(x, 880, 1, 5), 0.3, accuracy: 0.02)
        // Silent for them only, and half as loud.
        t.changeGuest(id) { $0.quiet = [.init(start: 2, end: 3)]; $0.volume = 0.5 }
        x = try await sound()
        XCTAssertLessThan(level(x, 880, 2.1, 2.9), 0.002)
        XCTAssertEqual(level(x, 440, 2.1, 2.9), 0.3, accuracy: 0.02)
        XCTAssertEqual(level(x, 880, 4, 5), 0.15, accuracy: 0.02)
        // A silence of yours isn't theirs.
        t.quiet = [.init(start: 4, end: 5)]
        x = try await sound()
        XCTAssertLessThan(level(x, 440, 4.1, 4.9), 0.002)
        XCTAssertEqual(level(x, 880, 4.1, 4.9), 0.15, accuracy: 0.02)
        // A cut takes both.
        _ = t.addCut(0, 2, why: "Cut", in: 6)
        x = try await sound()
        XCTAssertEqual(Double(x.count) / 48_000, 4, accuracy: 0.1)
        XCTAssertLessThan(level(x, 880, 0.1, 0.9), 0.002, "Their silence moved with it")
        // Off.
        t.changeGuest(id) { $0.muted = true }
        built = try media.build(t, pieces: media.pieces(t), picture: false, voice: true)
        let left = try await built.asset.loadTracks(withMediaType: .audio).count
        XCTAssertEqual(left, 1)
        x = try await sound()
        XCTAssertEqual(level(x, 440, 0.2, 1.8), 0.3, accuracy: 0.02)
        // Never added: as before guests were there.
        t.guests = nil
        let plain = try media.build(t, pieces: media.pieces(t), picture: false, voice: true)
        let one = try await plain.asset.loadTracks(withMediaType: .audio).count
        XCTAssertEqual(one, 1)
    }

    func testRawPackageKeepsTheVoicesApart() async throws {
        var (movie, t, id) = try await take()
        t.changeGuest(id) { $0.name = "Dana & Co."; $0.quiet = [.init(start: 4, end: 5)] }
        let media = try await open(movie, t)
        let words = [Word(text: "Hello", start: 0.5, end: 0.8), Word(text: "there", start: 0.9, end: 1.2), Word(text: "Hi", start: 1.3, end: 1.5, who: id)]
        let raw = media.raw(t, name: "x", title: "x", words: words)
        XCTAssertEqual(raw.parts.count, 1)
        let guest = try XCTUnwrap(raw.parts.first?.guests?.first)
        XCTAssertEqual(guest.audio, "REC_1.guest-1.WAV")
        XCTAssertEqual(guest.heard.map(\.start), [0, 5])
        XCTAssertEqual(raw.audios.map(\.file).sorted(), ["REC_1.WAV", "REC_1.guest-1.WAV"])
        XCTAssertTrue(raw.missing.isEmpty)
        let final = try XMLDocument(xmlString: raw.fcpxml())
        XCTAssertEqual(try final.nodes(forXPath: "//asset-clip[@lane='-2']").count, 2)
        XCTAssertEqual(try final.nodes(forXPath: "//asset-clip[@lane='-2']/@audioRole").first?.stringValue, "dialogue.Dana & Co ")
        let premiere = try XMLDocument(xmlString: raw.premiere(in: dir))
        XCTAssertEqual(try premiere.nodes(forXPath: "//sequence/media/audio/track").count, 2)
        let text = RawPackage.transcript(words, t, media.pieces(t))
        XCTAssertTrue(text.contains("You: Hello there"), text)
        XCTAssertTrue(text.contains("Dana & Co.: Hi"), text)
        let out = try raw.write(in: dir)
        for f in ["REC_1.WAV", "REC_1.guest-1.WAV"] { XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("Audio/\(f)").path), f) }
        // Nobody else: not a word about it.
        t.guests = nil
        let plain = media.raw(t, name: "y", title: "y", words: [words[0]])
        XCTAssertNil(plain.parts.first?.guests)
        XCTAssertFalse(plain.fcpxml().contains("audioRole"))
        XCTAssertFalse(RawPackage.transcript([words[0]], t, media.pieces(t)).contains("Me:"))
    }

    // MARK: Who talks when

    func testTurns() {
        func voice(_ spans: [(Double, Double)], _ loud: Float, bleed: [(Double, Double)] = []) -> [Float] {
            (0..<2000).map { i in
                let t = Double(i) / 100
                return spans.contains { t >= $0.0 && t < $0.1 } ? loud : bleed.contains { t >= $0.0 && t < $0.1 } ? loud * 0.2 : 0.001
            }
        }
        let found = Turns.find([("me", voice([(1, 4), (4.4, 6), (12, 14)], 0.5, bleed: [(7, 11)])), ("g", voice([(7, 11), (13, 15), (17, 17.1)], 0.05))], rate: 100)
        XCTAssertEqual(found.map(\.who), ["me", "g", "me", "g"], "\(found)")
        for (turn, want) in zip(found, [(1.0, 6.0), (7, 11), (12, 14), (13, 15)]) {
            XCTAssertEqual(turn.start, want.0, accuracy: 0.06)
            XCTAssertEqual(turn.end, want.1, accuracy: 0.06)
        }
        XCTAssertTrue(Turns.find([("me", []), ("g", [Float](repeating: 0.001, count: 500))], rate: 100).isEmpty)
    }

    func testTurnsFromATake() async throws {
        var (movie, _, id) = try await take()
        try FileManager.default.removeItem(at: dir.appendingPathComponent("REC_1.WAV"))
        try FileManager.default.removeItem(at: dir.appendingPathComponent("REC_1.guest-1.WAV"))
        _ = try SoundFixture.wav(tone(440, 6) { $0 < 2 || $0 >= 5 }, in: dir, name: "REC_1.WAV")
        _ = try SoundFixture.wav(tone(880, 6) { $0 >= 2.5 && $0 < 4.5 }, in: dir, name: "REC_1.guest-1.WAV")
        let turns = try XCTUnwrap(Turns.hear(try Edit.load(for: movie), movie)?["REC_1.mov"])
        XCTAssertEqual(turns.map(\.who), [Turn.me, id, Turn.me])
        XCTAssertEqual(turns[1].start, 2.5, accuracy: 0.1)
        XCTAssertEqual(turns[1].end, 4.5, accuracy: 0.1)
        XCTAssertNil(Turns.hear(Edit(timeline: Timeline()), movie), "Only one person")
        id = ""
    }

    func testTheClap() throws {
        var v = (0..<5000).map { i in Float(0.05 + 0.04 * sin(Double(i) / 90)) }
        for i in 3000..<3040 { v[i] = 0.9 }
        XCTAssertEqual(try XCTUnwrap(LineUp.clap(v)), 3, accuracy: 0.005)
        XCTAssertNil(LineUp.clap([Float](repeating: 0, count: 3000)))
        XCTAssertNil(LineUp.clap([]))
    }

    // MARK: In the editor

    @MainActor private func ready(_ edit: EditorModel) async throws {
        for _ in 0..<150 where edit.media == nil || !edit.guestsReady { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(edit.media)
        XCTAssertTrue(edit.guestsReady)
    }

    @MainActor func testAGuestInTheEditor() async throws {
        _ = NSApplication.shared
        let (movie, t, id) = try await take()
        var item = await TakeLibrary.item(movie)
        item.podcast = true
        let edit = EditorModel(item)
        XCTAssertTrue(edit.player.isMuted)
        try await ready(edit)
        XCTAssertEqual(edit.guests, t.guests)
        edit.renameGuest(id, to: "  Dana ")
        XCTAssertEqual(edit.name(of: id), "Dana")
        edit.renameGuest(id, to: " ")
        XCTAssertEqual(edit.name(of: id), Guest.unnamed)
        edit.selection = .clip(.init(start: 0, end: 6))
        edit.silenceGuest(id)
        XCTAssertEqual(edit.guests.first?.quiet, [.init(start: 0, end: 6)])
        XCTAssertTrue(edit.timeline.quiet.isEmpty)
        XCTAssertEqual(edit.undo(), "Silence Guest")
        // Their file: their picture and voice, in place of the call's.
        let file = dir.appendingPathComponent("dana.mov")
        try await SoundFixture.movie(file, seconds: 6)
        _ = try SoundFixture.wav(tone(1320, 6), in: dir, name: "dana.WAV")
        try await edit.addGuest(with: file, at: [.init(host: "REC_1.mov", offset: 0, start: nil, end: nil)], name: "Dana")
        try await ready(edit)
        let guest = try XCTUnwrap(edit.guests.first)
        XCTAssertEqual(edit.guests.count, 1)
        XCTAssertEqual(guest.name, "Dana")
        XCTAssertEqual(guest.card, .guest(id))
        let media = try XCTUnwrap(edit.media)
        XCTAssertTrue(edit.cards(media).contains(.guest(id)))
        XCTAssertTrue(media.layouts(edit.timeline).scene(at: 1).shows(.guest(id)))
        let x = try await render(try media.build(edit.timeline, pieces: media.pieces(edit.timeline), picture: true, voice: true))
        XCTAssertEqual(level(x, 1320, 1, 5), 0.3, accuracy: 0.02)
        XCTAssertLessThan(level(x, 880, 1, 5), 0.002, "Not both")
        XCTAssertEqual(level(x, 440, 1, 5), 0.3, accuracy: 0.02)
        let last = try Edit.load(for: movie)
        XCTAssertEqual(last.timeline, edit.timeline)
        // Away, and back.
        edit.removeGuest(id)
        XCTAssertTrue(edit.guests.isEmpty)
        XCTAssertNil(edit.timeline.guests)
        XCTAssertFalse(media.layouts(edit.timeline).scene(at: 1).shows(.guest(id)))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(edit.undo(), "Remove Guest")
        XCTAssertEqual(edit.guests.first, guest)
        XCTAssertEqual(edit.undo(), "Add Guest")
        XCTAssertNil(edit.guests.first?.pictures)
        try await ready(edit)
        edit.close()
    }

    /// Guest calls are only for new guests. A take that has one needs nothing from them.
    @MainActor func testATakeWithAGuestOpensAndExportsWithCallsOff() async throws {
        _ = NSApplication.shared
        let suite = "calls-off-" + UUID().uuidString, settings = UserDefaults(suiteName: suite)!, was = AddOnStore.shared
        AddOnStore.shared = AddOnStore(settings: settings)
        defer { AddOnStore.shared = was; settings.removePersistentDomain(forName: suite) }
        AddOnStore.shared.remove(.calls)
        XCTAssertFalse(AddOnStore.shared.isHere(.calls))
        let (movie, t, id) = try await take()
        let edit = EditorModel(await TakeLibrary.item(movie))
        defer { edit.close() }
        try await ready(edit)
        XCTAssertEqual(edit.guests.map(\.id), [id])
        let session = try ExportKind.mp4.session(try await open(movie, t), t, size: .camera)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        let made = AVURLAsset(url: try XCTUnwrap(session.outputURL))
        defer { try? FileManager.default.removeItem(at: made.url) }
        let sounds = try await made.loadTracks(withMediaType: .audio).count
        XCTAssertEqual(sounds, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("REC_1.guest-1.WAV").path))
    }

    // MARK: While recording

    @MainActor func testACallIsLaidOutOnceAndHeardOnlyInThePodcastRoom() {
        let scene = SceneModel(), size = CGSize(width: 1600, height: 1000)
        // In the Record room it's a window like any other.
        scene.screen.onPicked?(ScreenPick(app: "us.zoom.xos"))
        scene.screen.onChange?(size, nil)
        XCTAssertNil(scene.arrangement)
        XCTAssertFalse(scene.recordsSound)
        XCTAssertFalse(scene.screen.sound)
        // In the Podcast room it's your guest.
        scene.podcast = true
        XCTAssertEqual(scene.arrangement, .side)
        XCTAssertEqual(scene.scene.shownCards, [.me, .screen(0)])
        XCTAssertTrue(scene.recordsSound)
        XCTAssertTrue(scene.screen.sound)
        scene.use(scene.scene.arranged(.speaker, has: scene.sources, .wide))
        scene.screen.onChange?(CGSize(width: 1200, height: 1000), nil)
        XCTAssertEqual(scene.arrangement, .speaker, "Only once, then it's yours")
        scene.toggleSound()
        XCTAssertFalse(scene.screen.sound)
        scene.toggleSound()
        scene.podcast = false
        XCTAssertFalse(scene.screen.sound)
        XCTAssertNil(scene.arrangement)
        // Something that isn't a call.
        scene.podcast = true
        scene.screen.onPicked?(ScreenPick(app: "com.apple.Keynote"))
        XCTAssertFalse(scene.recordsSound)
        scene.toggleSound()
        XCTAssertTrue(scene.recordsSound)
        scene.screen.onChange?(nil, nil)
        XCTAssertFalse(scene.wantsSound)
        XCTAssertFalse(scene.recordsSound)
    }

    // MARK: Lining up

    private func bursts(_ seconds: Double, seed: UInt64) -> [Float] {
        var s = seed, out: [Float] = []
        func next(_ range: ClosedRange<Double>) -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return range.lowerBound + Double(s >> 33) / Double(1 << 31) * (range.upperBound - range.lowerBound) }
        while out.count < Int(seconds * 48_000) {
            let n = Int(next(2500...14000)), loud = next(0.05...0.5)
            for i in 0..<n { out.append(Float(next(-1...1) * loud * sin(.pi * Double(i) / Double(n)))) }
            out += [Float](repeating: 0, count: Int(next(500...9000)))
        }
        return Array(out.prefix(Int(seconds * 48_000)))
    }

    @MainActor private func shoot(_ name: String, _ view: some View, _ size: CGSize) async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { return }
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).foregroundStyle(.white).background(Color(white: 0.15)).environment(\.colorScheme, .dark))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        try await Task.sleep(for: .seconds(1))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        window.close()
    }

    /// Your mic has only you. The call has your guest, and so has the video they made, which started two seconds later.
    @MainActor func testTheirFileIsLinedUpAgainstTheCall() async throws {
        _ = NSApplication.shared
        let mine = bursts(12, seed: 3), theirs = bursts(12, seed: 8), media = Package.url("P", in: dir).appendingPathComponent("media")
        try Package.create(Package.url("P", in: dir))
        let movie = media.appendingPathComponent("REC_1.mov")
        try await SoundFixture.movie(movie, seconds: 12)
        _ = try SoundFixture.wav(mine, in: media, name: "REC_1.WAV")
        _ = try SoundFixture.wav(theirs.map { $0 * 0.4 }, in: media, name: "REC_1.guest-1.WAV")
        try Guest.attach(to: movie, length: 12, marks: [])
        // Their video, with its sound inside.
        let picture = dir.appendingPathComponent("p.mov"), sound = try SoundFixture.wav(Array(theirs[96_000...]), in: dir, name: "s.WAV"), file = dir.appendingPathComponent("dana.mov")
        try await SoundFixture.movie(picture, seconds: 10)
        let both = AVMutableComposition()
        for (url, type) in [(picture, AVMediaType.video), (sound, .audio)] {
            let asset = AVURLAsset(url: url), loaded = try await asset.loadTracks(withMediaType: type)
            let from = try XCTUnwrap(loaded.first), range = try await from.load(.timeRange)
            try both.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(range, of: from, at: .zero)
        }
        let session = try XCTUnwrap(AVAssetExportSession(asset: both, presetName: AVAssetExportPresetPassthrough))
        session.outputURL = file
        session.outputFileType = .mov
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(String(describing: session.error))")
        var item = await TakeLibrary.item(movie)
        item.podcast = true
        let edit = EditorModel(item)
        try await ready(edit)
        let line = LineUpModel(edit, guest: true)
        func settle() async throws { for _ in 0..<200 where line.step == .listening || line.step == .copying { try await Task.sleep(for: .milliseconds(100)) } }
        line.use(file)
        try await settle()
        XCTAssertEqual(line.step, .found)
        XCTAssertEqual(line.parts.first?.sure, true)
        XCTAssertEqual(try XCTUnwrap(line.parts.first?.offset), -2, accuracy: 0.02)
        let waves = line.waves(4, 200)
        XCTAssertEqual(waves.mine.count, 200)
        XCTAssertGreaterThan(zip(waves.mine, waves.theirs).filter { abs($0 - $1) < 0.15 }.count, 180, "They fit")
        line.slide(0.5, from: 0)
        XCTAssertEqual(line.nudge, -Int((0.5 * line.fps).rounded()))
        line.slide(0, from: 0)
        try await shoot("guest-lineup", LineUpSheet(model: .shared, line: line), CGSize(width: 740, height: 540))
        line.name = "Dana"
        var done = false
        line.confirm { done = true }
        try await settle()
        XCTAssertTrue(done, "\(line.step)")
        try await ready(edit)
        let guest = try XCTUnwrap(edit.guests.first)
        XCTAssertEqual(edit.guests.count, 1)
        XCTAssertEqual(guest.name, "Dana")
        // The call goes on where their video has nothing.
        let opened = try XCTUnwrap(edit.media), shots = opened.guestVoice(guest, of: opened, in: .init(start: 0, end: 12))
        XCTAssertEqual(shots.map(\.range.start), [0, 2].suffix(shots.count).map { Double($0) }, "\(shots.map(\.range))")
        XCTAssertEqual(shots.last?.media.movie.lastPathComponent, guest.pictures?["REC_1.mov"]?.first?.file)
        try await shoot("guest-editor", EditorView(model: .shared, edit: edit), CGSize(width: 1300, height: 820))
        edit.close()
    }
}
