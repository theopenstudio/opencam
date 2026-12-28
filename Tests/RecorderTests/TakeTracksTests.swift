import AVFoundation
import SwiftUI
import Transcription
import XCTest
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render

/// The list of what a take is made of, and saving each part. Made-up takes only; nothing is played, and no window is shown.
final class TakeTracksTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/"), out = URL(fileURLWithPath: "/")
    private let fm = FileManager.default

    override func setUpWithError() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("tracks-\(UUID().uuidString)")
        out = dir.appendingPathComponent("saved")
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
    }

    override func tearDown() { try? fm.removeItem(at: dir) }

    private var media: URL { dir.appendingPathComponent("Inbox.ftc/media") }

    private func take(_ n: Int, seconds: Double = 3, partOf: String? = nil) async throws -> URL {
        let movie = try await DrawnTakes.make(dir, n, title: "My talk", wide: true, seconds: seconds)
        try finish(movie, seconds: seconds, partOf: partOf)
        return movie
    }

    /// What the recorder writes about it.
    private func finish(_ movie: URL, seconds: Double, partOf: String? = nil, mic: String = "Desk mic") throws {
        try write(movie, seconds: seconds, mic: mic)
        if let partOf { var edit = try Edit.load(for: movie); edit.partOf = partOf; try edit.save(for: movie) }
        try TakeStore.register(movie)
    }

    private func write(_ movie: URL, seconds: Double, mic: String) throws {
        let name = movie.deletingPathExtension().lastPathComponent
        let files = TakeFiles(movie: movie, wav: movie.deletingPathExtension().appendingPathExtension("WAV"), folder: movie.deletingLastPathComponent(), baseName: name)
        _ = try TakeFileWriter(files).save(Take(startedAt: Date(), duration: seconds, video: .init(file: movie.lastPathComponent, width: 1280, height: 720, fps: 30, codec: "hevc", droppedFrames: 0),
            audio: .init(file: mic.isEmpty ? "" : "\(name).WAV", device: mic, sampleRate: 48000), camera: "Desk camera",
            segments: [.init(start: 0, end: seconds, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: []))
    }

    private func screen(_ movie: URL, seconds: Double = 3) async throws -> URL {
        let made = try await DrawnTakes.make(dir.appendingPathComponent("screens"), 1, title: "", wide: true, seconds: seconds, draw: Self.desktop)
        let to = SceneFile.screenURL(for: movie, SceneFile.screenURLs(for: movie).count)
        try fm.moveItem(at: made, to: to)
        try TakeStore.register(movie)
        return to
    }

    static func desktop(_ c: CGContext, _ s: CGSize, _ t: Double) {
        c.setFillColor(CGColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1)); c.fill(CGRect(origin: .zero, size: s))
        c.setFillColor(CGColor(red: 0.2, green: 0.35, blue: 0.75, alpha: 1)); c.fill(CGRect(x: 0, y: s.height * 0.9, width: s.width, height: s.height * 0.1))
        c.setFillColor(CGColor(red: 0.6, green: 0.65, blue: 0.75, alpha: 1))
        for i in 0..<7 { c.fill(CGRect(x: s.width * 0.08, y: s.height * (0.78 - Double(i) * 0.1), width: s.width * (0.5 + 0.05 * Double(i % 4)), height: s.height * 0.04)) }
    }

    /// Camera 2 as it is recorded: a hidden take of its own, with no sound.
    private func second(_ movie: URL, _ n: Int = 9) async throws -> URL {
        let made = try await DrawnTakes.make(dir, n, title: "", wide: true, seconds: 3), base = movie.deletingPathExtension()
        try fm.removeItem(at: made.deletingPathExtension().appendingPathExtension("WAV"))
        try fm.removeItem(at: try XCTUnwrap(TakeStore.url(for: made)))
        let to = base.deletingLastPathComponent().appendingPathComponent("\(base.lastPathComponent)_cam2.mov")
        try fm.moveItem(at: made, to: to)
        try write(to, seconds: 3, mic: "")
        var edit = try Edit.load(for: to)
        edit.partOf = base.lastPathComponent
        try edit.save(for: to)
        try TakeStore.register(to)
        var host = try Edit.load(for: movie), t = host.timeline ?? Timeline()
        t.angles = [movie.lastPathComponent: [.init(file: to.lastPathComponent, offset: 0, sound: false, length: 3)]]
        host.timeline = t
        try host.save(for: movie)
        return to
    }

    private func tracks(_ movie: URL) async throws -> TakeTracks { try await AppModel.tracks(of: movie) }
    private func names(_ t: TakeTracks) -> [String] { t.tracks.map(\.name) }
    private func track(_ name: String, _ t: TakeTracks) throws -> TakeTracks.Track { try XCTUnwrap(t.tracks.first { $0.name == name }, name) }
    private var left: [String] { ((try? fm.contentsOfDirectory(atPath: out.path)) ?? []).sorted() }
    private func same(_ a: URL, _ b: URL) -> Bool { fm.contentsEqual(atPath: a.path, andPath: b.path) }

    /// Every file of the takes, to see that nothing changed.
    private func everything() throws -> [String: Data] {
        let all = try XCTUnwrap(fm.enumerator(at: dir.appendingPathComponent("Inbox.ftc"), includingPropertiesForKeys: nil))
        var out: [String: Data] = [:]
        for case let url as URL in all where !url.hasDirectoryPath { out[url.path] = try Data(contentsOf: url) }
        return out
    }

    // MARK: The list

    func testCameraOnly() async throws {
        let movie = try await take(1), t = try await tracks(movie)
        XCTAssertEqual(names(t), ["Everyone together", "Camera", "Microphone", "Transcript"])
        let camera = try track("Camera", t), mic = try track("Microphone", t)
        XCTAssertEqual(camera.size, CGSize(width: 1280, height: 720))
        XCTAssertEqual(camera.length, 3, accuracy: 0.1)
        XCTAssertEqual(camera.bytes, (try fm.attributesOfItem(atPath: movie.path)[.size] as? Int64))
        XCTAssertEqual(mic.device, "Desk mic")
        XCTAssertEqual(mic.length, 3, accuracy: 0.05)
        XCTAssertTrue(t.tracks.allSatisfy { $0.canSave && $0.person == nil })
        XCTAssertTrue(try XCTUnwrap(track("Transcript", t).text).hasPrefix("00:00  Okay so um"))
    }

    func testCutsChangeOnlyWhatIsFinished() async throws {
        let movie = try await take(1)
        var edit = try Edit.load(for: movie), t = Timeline()
        t.cuts = [.init(start: 0, end: 1.5, why: "X")]
        edit.timeline = t
        try edit.save(for: movie)
        let all = try await tracks(movie)
        XCTAssertEqual(try track("Everyone together", all).length, 1.5, accuracy: 0.1)
        XCTAssertEqual(try track("Camera", all).length, 3, accuracy: 0.1)
        XCTAssertFalse(try XCTUnwrap(track("Transcript", all).text).contains("Okay"))
    }

    func testCameraScreenAndCameraTwo() async throws {
        let movie = try await take(1), shared = try await screen(movie), two = try await second(movie), t = try await tracks(movie)
        XCTAssertEqual(names(t), ["Everyone together", "Camera", "Camera 2", "Screen", "Microphone", "Transcript"])
        XCTAssertEqual(try track("Screen", t).pieces.map(\.url.lastPathComponent), [shared.lastPathComponent])
        XCTAssertEqual(try track("Camera 2", t).pieces.map(\.url.lastPathComponent), [two.lastPathComponent])
        XCTAssertFalse(try track("Camera 2", t).pieces[0].hasSound)
        XCTAssertEqual(Set(t.tracks.map(\.id)).count, t.tracks.count)
    }

    /// Someone who came by a link has their own recording and the call's copy of it. A call's sound is a guest with only a voice.
    func testEachGuest() async throws {
        let movie = try await take(1), sam = try await take(2, partOf: "REC_1"), file = movie.lastPathComponent
        try finish(sam, seconds: 3, partOf: movie.deletingPathExtension().lastPathComponent, mic: "")
        let voice = Guest.voiceURL(for: movie)
        try fm.copyItem(at: movie.deletingPathExtension().appendingPathExtension("WAV"), to: voice)
        var edit = try Edit.load(for: movie), t = Timeline()
        t.guests = [Guest(id: "guest-ab", name: "Sam", voices: [file: [.init(file: sam.lastPathComponent, offset: -1, length: 3)]], pictures: [file: [.init(file: sam.lastPathComponent, offset: -1, length: 3)]]),
                    Guest(id: "two", name: "Sam", voices: [file: [.init(file: voice.lastPathComponent, offset: 0, length: 3)]])]
        edit.timeline = t
        try edit.save(for: movie)
        let folder = dir.appendingPathComponent("Inbox.ftc/guests/take-1/guest-ab")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.copyItem(at: sam, to: folder.appendingPathComponent("backup-p1-s0.mp4"))
        // They dropped out and came back in the same part.
        try fm.copyItem(at: sam, to: folder.appendingPathComponent("backup-p1-s2.mp4"))
        let note = #"{"guest":"guest-ab","name":"Sam","room":"r","take":"take-1","movie":"\#(file)","parts":[{"part":1,"start":0.5,"clock":10}],"segments":[{"part":1,"segment":0,"backup":"backup-p1-s0.mp4"},{"part":1,"segment":1,"backup":"../guest.json"},{"part":1,"segment":2,"backup":"backup-p1-s2.mp4","backupAt":15}]}"#
        try Data(note.utf8).write(to: folder.appendingPathComponent("guest.json"))
        let all = try await tracks(movie)
        XCTAssertEqual(Array(names(all).prefix(3)), ["Everyone together", "Camera", "Microphone"], "yours first")
        XCTAssertEqual(try track("Sam, camera", all).pieces.map(\.url.lastPathComponent), [sam.lastPathComponent])
        XCTAssertEqual(try track("Sam, camera", all).pieces[0].start, 1)
        let copy = try track("Sam, call copy", all)
        XCTAssertEqual(copy.pieces.map(\.url.lastPathComponent), ["backup-p1-s0.mp4", "backup-p1-s2.mp4"], "nothing outside the guest's own folder")
        XCTAssertEqual(copy.pieces.map(\.start), [0.5, 5], "by the clock when it is known, else where the part starts")
        XCTAssertTrue(copy.canSave)
        XCTAssertTrue(all.tracks.contains { $0.who == "two" && $0.kind == .sound && $0.pieces.map(\.url.lastPathComponent) == [voice.lastPathComponent] })
        XCTAssertEqual(Set(all.tracks.map(\.id)).count, all.tracks.count, "two with the same name stay two")
    }

    /// Continued twice, and a part recorded over.
    private func pieces(_ n: Int = 1) async throws -> (URL, [URL]) {
        let movie = try await take(n), host = movie.deletingPathExtension().lastPathComponent
        let next = try await take(n + 1, seconds: 2, partOf: host), over = try await take(n + 2, seconds: 2, partOf: host)
        var edit = try Edit.load(for: movie), t = Timeline()
        edit.more = [.init(file: next.lastPathComponent, length: 2)]
        t.cuts = [.init(start: 1, end: 2, why: "Recorded over", fill: .init(file: over.lastPathComponent, parts: [.init(start: 0, end: 2)]))]
        edit.timeline = t
        try edit.save(for: movie)
        return (movie, [movie, next, over])
    }

    func testSeveralPieces() async throws {
        let (movie, all) = try await pieces(), t = try await tracks(movie), camera = try track("Camera", t)
        XCTAssertEqual(camera.pieces.map(\.url.lastPathComponent), all.map(\.lastPathComponent))
        XCTAssertEqual(camera.pieces.map(\.start), [0, 3, 1])
        XCTAssertEqual(camera.length, 7, accuracy: 0.2)
        XCTAssertEqual(try track("Microphone", t).pieces.count, 3)
        XCTAssertEqual(try track("Everyone together", t).length, 6, accuracy: 0.2)
        // Numbered files in a folder, each the same as what was recorded.
        let folder = try await TrackSaver(name: "My talk").save(camera, in: out)
        XCTAssertEqual(folder.lastPathComponent, "My talk - Camera")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).sorted(), ["Part 1.mov", "Part 2.mov", "Part 3.mov"])
        for (i, url) in all.enumerated() { XCTAssertTrue(same(url, folder.appendingPathComponent("Part \(i + 1).mov"))) }
    }

    /// From before projects: files side by side in an ordinary folder, and nothing about them but the take.
    func testAnOldTake() async throws {
        let made = try await take(1), folder = dir.appendingPathComponent("Old talks")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let movie = folder.appendingPathComponent(made.lastPathComponent)
        for ext in ["mov", "WAV"] { try fm.copyItem(at: made.deletingPathExtension().appendingPathExtension(ext), to: movie.deletingPathExtension().appendingPathExtension(ext)) }
        let t = try await tracks(movie)
        XCTAssertEqual(names(t), ["Everyone together", "Camera", "Microphone", "Transcript"])
        XCTAssertTrue(t.tracks.allSatisfy(\.canSave))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).count, 2, "nothing is written beside it")
    }

    func testMissingDamagedAndStillRecording() async throws {
        let movie = try await take(1), shared = try await screen(movie), wav = movie.deletingPathExtension().appendingPathExtension("WAV")
        try fm.removeItem(at: shared)
        try fm.removeItem(at: wav)
        var t = try await tracks(movie)
        for name in ["Screen", "Microphone"] {
            let gone = try track(name, t)
            XCTAssertEqual(gone.state, .missing)
            XCTAssertFalse(gone.canSave)
            XCTAssertTrue(try XCTUnwrap(TrackWords.wrong(gone)).contains("is missing"))
        }
        XCTAssertTrue(try track("Camera", t).canSave)
        XCTAssertEqual(TrackWords.wrong(try track("Everyone together", t), in: t), "Files are missing or damaged, so it won't have all of: Screen, Microphone.")
        // Cut off.
        let whole = try Data(contentsOf: movie)
        try whole.prefix(whole.count / 2).write(to: movie)
        t = try await tracks(movie)
        XCTAssertEqual(try track("Camera", t).state, .damaged)
        XCTAssertFalse(t.tracks.contains(where: \.canSave))
        try whole.write(to: movie)
        // The note the recorder leaves while it records. The list must know it by the name `LiveNote` gives it.
        let note = try LiveNote(LiveFacts(movie: "", startedAt: Date(), camera: "", mic: "", codec: "hevc", fps: 30), movie: movie, in: dir)
        t = try await tracks(movie)
        XCTAssertEqual(try track("Camera", t).state, .recording)
        XCTAssertFalse(t.tracks.contains(where: \.canSave))
        note.done()
        t = try await tracks(movie)
        XCTAssertTrue(try track("Camera", t).canSave)
    }

    func testOnePieceGone() async throws {
        let (movie, all) = try await pieces()
        try fm.removeItem(at: all[1])
        let camera = try track("Camera", try await tracks(movie))
        XCTAssertEqual(camera.pieces.map(\.state), [.ready, .missing, .ready])
        XCTAssertEqual(TrackWords.wrong(camera), "1 of 3 pieces is missing or damaged. Save gives you the rest.")
        let folder = try await TrackSaver(name: "My talk").save(camera, in: out)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).sorted(), ["Part 1.mov", "Part 3.mov"])
    }

    // MARK: Sound that has no file of its own

    func testSoundInsideTheVideoIsTakenOutAsItIs() async throws {
        let folder = dir.appendingPathComponent("Old talks")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let movie = folder.appendingPathComponent("REC_20200101_101010.mov")
        try await Self.talking(movie, seconds: 2)
        let t = try await tracks(movie)
        XCTAssertEqual(names(t), ["Everyone together", "Camera", "Sound"])
        let sound = try track("Sound", t)
        XCTAssertTrue(sound.pieces[0].inside)
        XCTAssertTrue(try XCTUnwrap(TrackWords.note(sound)).hasPrefix("There is no separate sound file."))
        let saved = try await TrackSaver(name: "Old").save(sound, in: out)
        XCTAssertEqual(saved.lastPathComponent, "Old - Sound.m4a")
        let before = try await Self.packets(movie), after = try await Self.packets(saved)
        XCTAssertFalse(before.isEmpty)
        XCTAssertEqual(before, after, "the same encoded sound, not made again")
    }

    /// The encoded sound of a file.
    private static func packets(_ url: URL) async throws -> Data {
        let asset = AVURLAsset(url: url), track = try await asset.loadTracks(withMediaType: .audio)
        let reader = try AVAssetReader(asset: asset), output = AVAssetReaderTrackOutput(track: try XCTUnwrap(track.first), outputSettings: nil)
        reader.add(output)
        reader.startReading()
        var out = Data()
        while let sample = output.copyNextSampleBuffer() { if let block = sample.dataBuffer { out += try block.dataBytes() } }
        return out
    }

    private static func talking(_ url: URL, seconds: Double) async throws {
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let adapt = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000])
        (v.expectsMediaDataInRealTime, a.expectsMediaDataInRealTime) = (true, true)
        w.add(v); w.add(a)
        w.startWriting(); w.startSession(atSourceTime: .zero)
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: true))
        for i in 0..<Int(seconds * 30) {
            while !v.isReadyForMoreMediaData || !a.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            var frame: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adapt.pixelBufferPool), &frame)
            adapt.append(try XCTUnwrap(frame), withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
            let samples = (0..<1600).map { Float(sin(Double(i * 1600 + $0) * 0.05)) * 0.3 }
            let block = try CMBlockBuffer(length: 6400)
            try samples.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
            a.append(try CMSampleBuffer(dataBuffer: block, formatDescription: format.formatDescription, numSamples: 1600, presentationTimeStamp: CMTime(value: CMTimeValue(i * 1600), timescale: 48000), packetDescriptions: []))
        }
        v.markAsFinished(); a.markAsFinished()
        await w.finishWriting()
        XCTAssertEqual(w.status, .completed)
    }

    /// Its sound was written out when it was brought in, so it is not called a mic.
    func testAVideoThatWasBroughtIn() async throws {
        let from = dir.appendingPathComponent("phone.mov")
        try await Self.talking(from, seconds: 2)
        let movie = try await Importer.bring(from, into: media), t = try await tracks(movie)
        XCTAssertEqual(names(t), ["Everyone together", "Camera", "Sound"])
        XCTAssertFalse(try track("Sound", t).pieces[0].inside)
        XCTAssertEqual(TrackWords.note(try track("Sound", t)), "The sound of the video that was brought in.")
        let saved = try await TrackSaver(name: "Phone").save(try track("Camera", t), in: out)
        XCTAssertTrue(same(from, saved))
    }

    // MARK: Saving

    func testSavedFilesAreTheSameAndNothingElseChanges() async throws {
        let movie = try await take(1)
        _ = try await screen(movie)
        _ = try await second(movie)
        let before = try everything(), t = try await tracks(movie)
        for clones in [true, false] {
            var saver = TrackSaver(name: "Copy \(clones)")
            saver.clones = clones
            for track in t.separate where track.text == nil {
                let saved = try await saver.save(track, in: out)
                XCTAssertTrue(same(track.pieces[0].url, saved), track.name)
                XCTAssertEqual(saved.lastPathComponent, "Copy \(clones) - \(track.name).\(track.pieces[0].url.pathExtension)")
            }
        }
        let folder = try await TrackSaver(name: "My talk").saveAll(t.separate, in: out)
        XCTAssertEqual(folder.lastPathComponent, "My talk - Separate tracks")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).sorted(), ["Camera 2.mov", "Camera.mov", "Microphone.WAV", "Screen.mov", "Transcript.txt"].map { "My talk - \($0)" })
        XCTAssertEqual(try everything(), before)
    }

    func testANameThatIsTakenGetsANumber() async throws {
        let t = try await tracks(try await take(1)), there = Data("mine".utf8)
        try there.write(to: out.appendingPathComponent("My talk - Camera.mov"))
        try there.write(to: out.appendingPathComponent("My talk - Separate tracks"))
        let saver = TrackSaver(name: "My talk")
        let one = try await saver.save(try track("Camera", t), in: out), two = try await saver.save(try track("Camera", t), in: out), all = try await saver.saveAll(t.separate, in: out)
        XCTAssertEqual([one, two, all].map(\.lastPathComponent), ["My talk - Camera 2.mov", "My talk - Camera 3.mov", "My talk - Separate tracks 2"])
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("My talk - Camera.mov")), there)
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("My talk - Separate tracks")), there)
    }

    func testASaveThatFailsMidwayLeavesNothing() async throws {
        let t = try await tracks(try await take(1)), before = try everything()
        var saver = TrackSaver(name: "My talk")
        saver.clones = false
        saver.wrote = { url, _ in if url.pathExtension == "WAV" { throw CocoaError(.fileWriteOutOfSpace) } }
        do { _ = try await saver.saveAll(t.separate, in: out); XCTFail("it should fail") } catch { XCTAssertEqual((error as? CocoaError)?.code, .fileWriteOutOfSpace) }
        XCTAssertEqual(left, [])
        saver.wrote = { _, _ in withUnsafeCurrentTask { $0?.cancel() } }
        let last = saver, folder = out
        let stopped = await Task { try await last.saveAll(t.separate, in: folder) }.result
        if case let .failure(why) = stopped { XCTAssertTrue(why is CancellationError) } else { XCTFail("it was stopped") }
        XCTAssertEqual(left, [])
        XCTAssertEqual(try everything(), before)
    }

    @MainActor
    func testTheAppSaysHowItWent() async throws {
        let t = try await tracks(try await take(1)), folder = out, camera = try track("Camera", t)
        var ended = 0
        let good = TrackSave(take: "x", what: "Camera") { try await TrackSaver(name: "My talk").save(camera, in: folder, progress: $0) } then: { _ in ended += 1 }
        XCTAssertTrue(good.running)
        for _ in 0..<200 where good.running { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(good.done?.lastPathComponent, "My talk - Camera.mov")
        let bad = TrackSave(take: "x", what: "Camera") { try await TrackSaver(name: "My talk").save(camera, in: folder.appendingPathComponent("gone"), progress: $0) } then: { _ in ended += 1 }
        for _ in 0..<200 where bad.running { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(try XCTUnwrap(bad.problem).hasPrefix("Could not save Camera: "))
        XCTAssertEqual(ended, 2)
        XCTAssertTrue(AppModel.isAmongTakes(media, dir))
        XCTAssertTrue(AppModel.isAmongTakes(dir, dir))
        XCTAssertFalse(AppModel.isAmongTakes(dir.appendingPathExtension("other"), dir))
    }

    /// The copies first, then the finished video by the ordinary export, all in one folder.
    @MainActor
    func testSaveAllInTheApp() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, movie = try await take(1), item = await TakeLibrary.item(movie), t = try await tracks(movie)
        let were = UserDefaults.standard.object(forKey: SaveLocations.key)
        defer { UserDefaults.standard.set(were, forKey: SaveLocations.key); model.saving = nil; model.trackSave = nil; model.export = nil }
        model.save(t.tracks, all: true, of: item, in: out)
        XCTAssertTrue(model.exporting)
        XCTAssertTrue(model.isExporting(item), "it can't be moved or thrown away meanwhile")
        for _ in 0..<600 where model.trackSave?.running == true || model.saving?.running != false { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(model.saving?.problems, [])
        let folder = out.appendingPathComponent("My talk - Separate tracks")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).sorted(), ["My talk - Camera.mov", "My talk - Microphone.WAV", "My talk - Transcript.txt", "My talk.mp4"])
        let length = try await AVURLAsset(url: folder.appendingPathComponent("My talk.mp4")).load(.duration).seconds
        XCTAssertEqual(length, 3, accuracy: 0.2)
        XCTAssertEqual(SaveLocations.load(.standard).first?.lastPathComponent, out.lastPathComponent, "the folder that was picked, not the one inside it")
        XCTAssertFalse(model.exporting)
    }

    // MARK: Pictures, when RECORDER_SHOTS names a folder

    @MainActor
    func testShots() async throws {
        guard let to = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel.shared
        let only = try await take(1, seconds: 24)
        let both = try await take(4, seconds: 24)
        _ = try await screen(both, seconds: 24)
        var scene = SceneFile()
        scene.changes = [.init(at: 0, scene: .init(mode: .background))]
        try TakeStore.update(both) { $0.scene = scene }
        let (many, all) = try await pieces5()
        let gone = try await take(8, seconds: 24)
        try fm.removeItem(at: try await screen(gone))
        try fm.removeItem(at: gone.deletingPathExtension().appendingPathExtension("WAV"))
        XCTAssertEqual(all, 3)
        for (name, movie) in [("camera-only", only), ("camera-and-screen", both), ("many-tracks", many), ("missing-file", gone)] {
            let item = await TakeLibrary.item(movie), t = try await tracks(movie)
            for (size, window) in [("small", CGSize(width: 800, height: 600)), ("large", CGSize(width: 1440, height: 900))] {
                for status in name == "camera-and-screen" && size == "large" ? ["", "-saving", "-failed"] : [""] {
                    model.trackSave = status == "-failed" ? TrackSave(take: "x", what: "Camera", problem: "Could not save Camera: There isn't enough room on that disk. It needs 4.2 GB.")
                        : status == "-saving" ? TrackSave(take: "x", what: "Camera") { $0(0.4); try await Task.sleep(for: .seconds(30)); throw CancellationError() } then: { _ in } : nil
                    let sheet = TracksSheet(model: model, take: item, tall: TracksSheet.tall(in: Double(window.height)), tracks: t).fixedSize().kitSheet().background { SheetBack() }
                    let needs = NSHostingView(rootView: sheet).fittingSize
                    XCTAssertLessThanOrEqual(needs.height, window.height - 28, "\(name) \(size)")
                    let view = ZStack { Color(white: 0.12); sheet.clipShape(RoundedRectangle(cornerRadius: 12)) }.frame(width: window.width, height: window.height).preferredColorScheme(.dark)
                    let host = NSHostingView(rootView: view), hidden = NSWindow(contentRect: NSRect(origin: .zero, size: window), styleMask: [.titled], backing: .buffered, defer: false)
                    hidden.isReleasedWhenClosed = false
                    hidden.appearance = NSAppearance(named: .darkAqua)
                    hidden.contentView = host
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .seconds(1.5))
                    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: to).appendingPathComponent("tracks-\(name)-\(size)\(status).png"))
                    hidden.close()
                    model.trackSave?.cancel()
                    model.trackSave = nil
                }
            }
        }
    }

    /// Continued, recorded over, two cameras and a screen.
    private func pieces5() async throws -> (URL, Int) {
        let (movie, all) = try await pieces(10)
        _ = try await screen(movie)
        _ = try await second(movie)
        return (movie, all.count)
    }
}
