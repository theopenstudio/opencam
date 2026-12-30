import AVFoundation
import XCTest
@testable import Capture
@testable import Document
@testable import Recorder
@testable import Render

/// What is left of a take when something goes wrong in the middle of it. No camera is opened and nothing is played.
final class CutShortTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")
    private let base = CMTime(seconds: 1000, preferredTimescale: 48000)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func at(_ s: Double) -> CMTime { base + CMTime(seconds: s, preferredTimescale: 48000) }

    private func frame(_ s: Double) -> CMSampleBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        var fmt: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb!, formatDescriptionOut: &fmt)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: at(s), decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb!, formatDescription: fmt!, sampleTiming: &timing, sampleBufferOut: &sb)
        return sb!
    }

    /// Sound to the end, and a picture only where `picture` says.
    private func feed(_ take: TakeWriter, to end: Double, picture: (Double) -> Bool) {
        for i in 0..<Int(end * 30) {
            let t = Double(i) / 30
            if picture(t) { take.appendVideo(frame(t)) }
            let tone = (0..<1600).map { (n: Int) -> Float in
                let phase: Double = Double(i * 1600 + n) * 2 * Double.pi * 440 / 48000
                return Float(sin(phase)) * 0.25
            }
            take.appendAudio(tone, channels: 1, pts: at(t))
            usleep(4000)
        }
    }

    private func finish(_ take: TakeWriter) async -> TakeWriter.Summary {
        await withCheckedContinuation { c in take.finish { c.resume(returning: $0) } }
    }

    private func length(_ url: URL, _ type: AVMediaType) async throws -> Double {
        let track = try await AVURLAsset(url: url).loadTracks(withMediaType: type).first
        return try await XCTUnwrap(track).load(.timeRange).end.seconds
    }

    /// The camera froze at 2 seconds, and the person talked on to 6.
    func testSoundAfterAFrozenCameraIsInTheVideo() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        feed(take, to: 6) { $0 < 2 }
        take.pause(at: at(6))
        let s = await finish(take)
        XCTAssertNil(s.problem)
        XCTAssertEqual(s.duration, 6, accuracy: 0.1)
        let (video, sound, wav) = (try await length(files.movie, .video), try await length(files.movie, .audio), try await length(files.wav, .audio))
        XCTAssertEqual(video, 6, accuracy: 0.1)
        XCTAssertEqual(sound, 6, accuracy: 0.1)
        XCTAssertEqual(wav, 6, accuracy: 0.1)
    }

    /// It froze from 2 to 5 and came back: nothing is out of place.
    func testACameraThatComesBackStaysInTime() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        feed(take, to: 7) { $0 < 2 || $0 >= 5 }
        take.pause(at: at(7))
        let s = await finish(take)
        XCTAssertNil(s.problem)
        XCTAssertEqual(s.duration, 7, accuracy: 0.1)
        let sound = try await length(files.movie, .audio), video = try await length(files.movie, .video)
        XCTAssertEqual(sound, 7, accuracy: 0.1)
        XCTAssertEqual(video, 7, accuracy: 0.1)
    }

    /// The mic stopped at 2 seconds and the camera went on. The movie on the disk has to keep growing, or a crash takes the rest.
    func testAMicThatStopsDoesNotHoldTheMovieBack() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        for i in 0..<300 {
            let t = Double(i) / 30
            take.appendVideo(frame(t))
            if t < 2 || t >= 9 { take.appendAudio([Float](repeating: 0.25, count: 1600), channels: 1, pts: at(t)) }
            usleep(12000)
            if i == 260 {  // what a crash would leave here
                try await Task.sleep(for: .seconds(1))
                let copy = dir.appendingPathComponent("copy.mov")
                try FileManager.default.copyItem(at: files.movie, to: copy)
                let left = await CutShort.measure(copy)
                XCTAssertGreaterThan(left?.seconds ?? 0, 5)
            }
        }
        take.pause(at: at(10))
        let s = await finish(take)
        XCTAssertNil(s.problem)
        XCTAssertEqual(s.duration, 10, accuracy: 0.1)
        let sound = try await length(files.movie, .audio), wav = try await length(files.wav, .audio)
        XCTAssertEqual(sound, 10, accuracy: 0.1)
        XCTAssertEqual(wav, 10, accuracy: 0.1)
        // What was said after it came back is where it was said.
        let file = try AVAudioFile(forReading: files.wav), buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let heard = try XCTUnwrap(buffer.floatChannelData)[0]
        XCTAssertEqual([1, 5, 8.9, 9.1].map { heard[Int($0 * 48000)] > 0.1 }, [true, false, false, true])
    }

    // MARK: Finishing it at the next start

    /// What is on the disk when the app goes away: a movie that plays for `seconds`, and the take as it was last saved.
    private func leave(_ seconds: Double, saved: Double? = nil, folder: URL? = nil, _ change: (inout LiveFacts) -> Void = { _ in }) async throws -> TakeFiles {
        let files = try CaptureEngine.newFiles(root: dir, date: Date(), folder: folder)
        let take = TakeWriter(files: files, codec: .hevc, fps: 30, channels: 1)
        feed(take, to: seconds) { _ in true }
        take.pause(at: at(seconds))
        _ = await finish(take)
        if let saved { _ = try TakeFileWriter(files).save(self.take(files, saved)) }
        var facts = LiveFacts(movie: "", startedAt: Date(timeIntervalSince1970: 1_790_000_000), camera: "Cam", mic: "Mic", codec: "hevc", fps: 30)
        change(&facts)
        _ = try LiveNote(facts, movie: files.movie, in: dir)  // let go of at once, as macOS does for an app that is gone
        return files
    }

    private func take(_ files: TakeFiles, _ length: Double, marks: [Mark] = [], mutes: [Take.Span] = []) -> Take {
        Take(startedAt: Date(timeIntervalSince1970: 1_790_000_000), duration: length,
             video: .init(file: files.movie.lastPathComponent, width: 320, height: 180, fps: 30, codec: "hevc", droppedFrames: 0),
             audio: .init(file: files.wav.lastPathComponent, device: "Mic", sampleRate: 48000), camera: "Cam",
             segments: [.init(start: 0, end: length, firstLine: nil, lastLine: nil)], mutes: mutes, marks: marks, lineTimes: [])
    }

    private var notes: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(".recording_") } }

    /// The take file was 2 seconds behind the video.
    func testATakeThatWasCutShortIsFinished() async throws {
        let files = try await leave(4, saved: 2)
        let found = await CutShort.find(in: dir)
        XCTAssertEqual(found.map(\.name), [files.baseName])
        let take = try XCTUnwrap(Take.load(for: files.movie))
        XCTAssertEqual(take.duration, 4, accuracy: 0.1)
        XCTAssertEqual(take.segments.count, 1)
        XCTAssertEqual(take.segments[0].end, take.duration)
        XCTAssertEqual(notes.count, 1, "stays until the app is done with it")
        found.forEach { $0.note.done() }
        XCTAssertEqual(notes, [])
        let again = await CutShort.find(in: dir)
        XCTAssertTrue(again.isEmpty)
    }

    /// It went before the take was saved once.
    func testATakeWithNoTakeFileGetsOne() async throws {
        let files = try await leave(1)
        let found = await CutShort.find(in: dir)
        XCTAssertEqual(found.count, 1)
        let take = try XCTUnwrap(Take.load(for: files.movie))
        XCTAssertEqual(take.duration, 1, accuracy: 0.1)
        XCTAssertEqual([take.camera, take.audio.device], ["Cam", "Mic"])
        XCTAssertEqual(take.video.width, 320)
    }

    func testATakeInAProjectIsFinishedThere() async throws {
        let project = dir.appendingPathComponent("My project")
        let files = try await leave(2, saved: 1, folder: project)
        let found = await CutShort.find(in: dir)
        XCTAssertEqual(found.first?.movie.standardizedFileURL, files.movie.standardizedFileURL)
        XCTAssertEqual(found.first?.take.duration ?? 0, 2, accuracy: 0.1)
    }

    /// Another copy of the app is recording it now.
    func testATakeThatIsBeingRecordedIsLeftAlone() async throws {
        let files = try CaptureEngine.newFiles(root: dir, date: Date())
        let note = try LiveNote(.init(movie: "", startedAt: Date(), camera: "", mic: "", codec: "hevc", fps: 30), movie: files.movie, in: dir)
        let found = await CutShort.find(in: dir)
        XCTAssertTrue(found.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: note.url.path))
    }

    /// Nothing that plays was written, or it is already in the older take.
    func testNothingToFinishTakesTheNoteAway() async throws {
        let files = try await leave(1, saved: 1)
        var edit = Edit(title: "")
        edit.partOf = "REC_older"
        try edit.save(for: files.movie)
        let gone = dir.appendingPathComponent("gone.mov")
        _ = try LiveNote(.init(movie: "", startedAt: Date(), camera: "", mic: "", codec: "hevc", fps: 30), movie: gone, in: dir)
        XCTAssertEqual(notes.count, 2)
        let found = await CutShort.find(in: dir)
        XCTAssertTrue(found.isEmpty)
        XCTAssertEqual(notes, [])
    }

    func testTheSecondCameraIsFoundToo() async throws {
        let other = try await leave(2)
        try FileManager.default.removeItem(at: dir.appendingPathComponent(try XCTUnwrap(notes.first)))
        _ = try await leave(3, saved: 2) {
            $0.second = LiveNote.path(other.movie, in: self.dir)
            $0.secondOffset = 0.5
        }
        let found = await CutShort.find(in: dir)
        let second = try XCTUnwrap(found.first?.second)
        XCTAssertEqual(second.offset, 0.5)
        XCTAssertEqual(second.duration, 2, accuracy: 0.1)
    }

    /// What the take says when its video is shorter or longer than what was last saved.
    func testATakeEndsWhereItsVideoDoes() throws {
        let files = TakeFiles(movie: dir.appendingPathComponent("a.mov"), wav: dir.appendingPathComponent("a.WAV"), folder: dir, baseName: "a")
        let was = take(files, 10, marks: [.cut(start: 2, end: 3, reason: .scrap, lines: nil), .cut(start: 8, end: 10, reason: .scrap, lines: nil), .keeper(at: 9.5)], mutes: [.init(start: 9, end: 10)])
        let long = was.ending(at: 13)
        XCTAssertEqual(long.segments.map(\.end), [13])
        XCTAssertEqual(long.marks, was.marks, "a cut never takes out more than what was marked")
        XCTAssertEqual(long.mutes, was.mutes)
        let short = was.ending(at: 9)
        XCTAssertEqual(short.duration, 9)
        XCTAssertEqual(short.segments.map(\.end), [9])
        XCTAssertEqual(short.marks, [.cut(start: 2, end: 3, reason: .scrap, lines: nil), .cut(start: 8, end: 9, reason: .scrap, lines: nil), .keeper(at: 9)])
        XCTAssertEqual(short.mutes, [])
    }

    /// A network disk, say. The app that wrote the note tells whether the take is still going.
    func testADiskThatCantLockFiles() async throws {
        LiveNote.locks = false
        defer { LiveNote.locks = true }
        let files = try await leave(1, saved: 1)
        let note = dir.appendingPathComponent(try XCTUnwrap(notes.first))
        let live = await CutShort.find(in: dir)
        XCTAssertTrue(live.isEmpty, "this app still runs")
        XCTAssertEqual(notes.count, 1)

        var facts = try JSONDecoder().decode(LiveFacts.self, from: Data(contentsOf: note))
        facts.app = "/gone"
        try JSONEncoder().encode(facts).write(to: note)
        let found = await CutShort.find(in: dir)
        XCTAssertEqual(found.map(\.name), [files.baseName])

        facts.mac = "another"
        XCTAssertFalse(LiveNote.isLive(facts), "started long ago")
        facts.startedAt = Date()
        XCTAssertTrue(LiveNote.isLive(facts))
    }

    /// The sound file says it is shorter than it is.
    func testTheEndOfTheSoundIsNotLost() async throws {
        let files = try await leave(3, saved: 2)
        let whole = try Data(contentsOf: files.wav)
        let file = try FileHandle(forUpdating: files.wav)
        try file.seek(toOffset: 40)
        try file.write(contentsOf: withUnsafeBytes(of: UInt32(2 * 48000 * 3).littleEndian) { Data($0) })
        try file.close()
        let short = try await length(files.wav, .audio)
        XCTAssertEqual(short, 2, accuracy: 0.01)
        _ = await CutShort.find(in: dir)
        XCTAssertEqual(try Data(contentsOf: files.wav), whole)
        WavFile.mend(files.wav)
        XCTAssertEqual(try Data(contentsOf: files.wav), whole, "a good one stays as it is")
    }

    /// Stop was pressed on a full disk. Only the take's file was missing, so nothing is announced or done over.
    func testATakeThatWasStoppedOnlyGetsItsFile() async throws {
        let files = try await leave(2) { $0.stopped = true }
        let found = await CutShort.find(in: dir)
        XCTAssertTrue(found.isEmpty)
        XCTAssertEqual(notes, [])
        XCTAssertEqual(Take.load(for: files.movie)?.duration ?? 0, 2, accuracy: 0.1)
    }

    /// The app went away right after the older take was saved with the new part in it.
    func testAPartThatGotInIsNotATakeOfItsOwn() async throws {
        let host = try await leave(1, saved: 1)
        try FileManager.default.removeItem(at: dir.appendingPathComponent(try XCTUnwrap(notes.first)))
        let part = try await leave(1, saved: 1) { $0.into = "Intro"; $0.host = LiveNote.path(host.movie, in: self.dir) }
        var edit = Edit()
        edit.more = [.init(file: part.movie.lastPathComponent, length: 1)]
        try edit.save(for: host.movie)
        let found = await CutShort.find(in: dir)
        XCTAssertTrue(found.isEmpty)
        XCTAssertEqual(try Edit.load(for: part.movie).partOf, host.baseName)
        XCTAssertEqual(notes, [])
    }

    /// What the app does with one when it opens. Nothing is sent anywhere.
    @MainActor
    func testTheAppFinishesATakeAsStopWouldHave() async throws {
        let model = AppModel.shared, was = (model.afterTake, model.autoFootage, model.showTakes, model.problem)
        defer { (model.afterTake, model.autoFootage, model.showTakes, model.problem) = was }
        (model.afterTake, model.autoFootage, model.showTakes) = (.nothing, false, false)
        model.library.use(dir)
        defer { UserDefaults.standard.removeObject(forKey: "recordingsFolder") }

        for folder in [Package.url("Reels", in: dir).appendingPathComponent("media"), nil] {
            let other = try await leave(2, folder: folder)
            try FileManager.default.removeItem(at: dir.appendingPathComponent(try XCTUnwrap(notes.first)))
            let files = try await leave(3, saved: 2, folder: folder) {
                $0.second = LiveNote.path(other.movie, in: self.dir)
                $0.secondOffset = 0.5
                $0.secondName = "Side"
                $0.mirrored = true
                $0.title = "Intro"
            }
            await model.finishCutShort(in: dir)

            let edit = try Edit.load(for: files.movie)
            XCTAssertEqual(edit.title, "Intro")
            XCTAssertEqual(edit.timeline?.angles?[files.movie.lastPathComponent]?.first?.file, other.movie.lastPathComponent)
            XCTAssertEqual(try Edit.load(for: other.movie).partOf, files.baseName)
            XCTAssertEqual(edit.timeline?.flipped, true)
            XCTAssertEqual(notes, [])
            XCTAssertTrue(model.showTakes)
            XCTAssertTrue(model.problem?.hasPrefix("Your last recording was cut short.") == true, model.problem ?? "nothing said")
        }
    }

    func testWhatIsSaid() {
        XCTAssertEqual(AppModel.cutShortText([(763, nil, nil)]), "Your last recording was cut short. It's saved up to where it stopped, \(clockText(763)) long, in \(TakeLibrary.unsorted).")
        XCTAssertTrue(AppModel.cutShortText([(5, "Reels", "Intro")]).hasSuffix("in Reels. It was going into Intro, and is a take of its own for now."))
        XCTAssertTrue(AppModel.cutShortText([(5, nil, nil), (6, nil, nil)]).hasPrefix("2 recordings were cut short."))
    }
}
