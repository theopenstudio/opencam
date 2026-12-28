import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import Document
@testable import Recorder
@testable import Render

/// Clear voice. Most of it runs with a stand-in for deep-filter that copies its input, so it needs no download.
/// Made-up sound only, and nothing is played.
final class ClearVoiceTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try standIn("cp \"$6\" \"$5/\"")
    }

    override func tearDownWithError() throws {
        VoiceClear.programForTests = nil
        SoundFixture.clearCaches(for: dir)
        try? FileManager.default.removeItem(at: dir)
    }

    /// Called as `-D -a 24 -o folder file`.
    private func standIn(_ body: String) throws {
        let url = dir.appendingPathComponent("stand-in-\(UUID().uuidString).sh")
        try "#!/bin/sh\n[ \"$1 $2 $3 $4\" = \"-D -a 24 -o\" ] || exit 9\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        VoiceClear.programForTests = .some(url)
    }

    private func bytes(_ url: URL) throws -> Int64 { Int64(try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)) }

    private func leftovers() -> Set<String> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []).filter { $0.hasPrefix("OpenCam-clear-") })
    }

    // MARK: The engine

    func testSameLengthInSyncAndTheRecordingIsNotTouched() throws {
        let x = Array(SoundFixture.speechLike().prefix(48000 * 7 + 123))
        let wav = try SoundFixture.wav(x, in: dir), before = try Data(contentsOf: wav), out = dir.appendingPathComponent("out.wav"), were = leftovers()
        try VoiceClear.clear(wav, to: out)
        let (y, rate) = try VoiceClear.mono(out)
        XCTAssertEqual(rate, 48000)
        XCTAssertEqual(y.count, x.count)
        XCTAssertLessThan(zip(x, y).map { abs($0 - $1) }.max() ?? 1, 0.0005, "same place, same level")
        XCTAssertEqual(try Data(contentsOf: wav), before)
        XCTAssertEqual(leftovers(), were)
    }

    /// A long take is cut in pieces. They meet without a step, and nothing moves.
    func testPiecesMeetWithoutAStep() throws {
        let one = SoundFixture.speechLike(), x = one + one + Array(one.prefix(48000 * 13 + 7))
        let pieces = VoiceClear.pieces(x.count)
        XCTAssertEqual(pieces.count, 2)
        XCTAssertEqual(pieces.map(\.use.lowerBound), [0, 60 * 48000])
        XCTAssertEqual(pieces.last?.use.upperBound, x.count)
        XCTAssertEqual(pieces[1].from, 54 * 48000)
        XCTAssertEqual(VoiceClear.pieces(48000 * 119).count, 1)
        let out = dir.appendingPathComponent("out.wav")
        try VoiceClear.clear(SoundFixture.wav(x, in: dir), to: out)
        let (y, _) = try VoiceClear.mono(out)
        XCTAssertEqual(y.count, x.count)
        XCTAssertLessThan(zip(x, y).map { abs($0 - $1) }.max() ?? 1, 0.0005)
    }

    func testTwoChannelsAreAveragedAndOtherRatesKeepTheirLength() throws {
        for (rate, channels) in [(48000.0, 2), (44100.0, 1)] {
            let n = Int(rate * 3) + 11
            let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: AVAudioChannelCount(channels), interleaved: false))
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)))
            buffer.frameLength = AVAudioFrameCount(n)
            for c in 0..<channels { for i in 0..<n { buffer.floatChannelData![c][i] = Float(sin(2 * .pi * 300 * Double(i) / rate)) * (c == 0 ? 0.4 : 0.2) } }
            let url = dir.appendingPathComponent("\(Int(rate)).wav"), out = dir.appendingPathComponent("\(Int(rate))-out.wav")
            do { try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer) }
            try VoiceClear.clear(url, to: out)
            let (y, madeRate) = try VoiceClear.mono(out), file = try AVAudioFile(forReading: out)
            XCTAssertEqual(madeRate, rate)
            XCTAssertEqual(y.count, n)
            XCTAssertEqual(file.fileFormat.channelCount, 1)
            let want: Float = channels == 2 ? 0.3 : 0.4
            for i in stride(from: Int(rate), to: Int(rate * 2), by: 97) {
                XCTAssertEqual(y[i], Float(sin(2 * .pi * 300 * Double(i) / rate)) * want, accuracy: 0.004)
            }
        }
    }

    func testSilenceStaysSilent() throws {
        let out = dir.appendingPathComponent("out.wav")
        try VoiceClear.clear(SoundFixture.wav([Float](repeating: 0, count: 48000), in: dir), to: out)
        XCTAssertEqual(try VoiceClear.mono(out).samples, [Float](repeating: 0, count: 48000))
    }

    func testStoppingEndsTheProgramAndLeavesNothing() throws {
        let note = dir.appendingPathComponent("pid")
        try standIn("echo $$ > '\(note.path)'; exec sleep 60")
        let wav = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 2)), in: dir)
        let folder = dir.appendingPathComponent("made"), were = leftovers(), stop = VoiceSound.Stop()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        DispatchQueue.global().async {
            for _ in 0..<500 where !FileManager.default.fileExists(atPath: note.path) { usleep(10_000) }
            usleep(50_000)
            stop.stop()
        }
        let started = Date()
        XCTAssertThrowsError(try VoiceClear.clear(wav, to: folder.appendingPathComponent("out.wav"), stop: stop)) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
        let pid = try XCTUnwrap(Int32(try String(contentsOf: note, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        XCTAssertNotEqual(kill(pid, 0), 0, "the program is gone")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
        XCTAssertEqual(leftovers(), were)
    }

    func testAProgramThatFailsSaysSo() throws {
        let wav = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000)), in: dir), were = leftovers()
        for body in ["exit 3", "true", "head -c 2000 \"$6\" > \"$5/x.wav\""] {
            try standIn(body)
            XCTAssertThrowsError(try VoiceClear.clear(wav, to: dir.appendingPathComponent("out.wav")), body) { XCTAssertTrue($0 is VoiceClear.Failure, "\($0)") }
            XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("out.wav").path))
        }
        VoiceClear.programForTests = .some(nil)
        XCTAssertThrowsError(try VoiceClear.clear(wav, to: dir.appendingPathComponent("out.wav"))) { XCTAssertEqual($0.localizedDescription, VoiceClear.missing) }
        XCTAssertEqual(leftovers(), were)
    }

    /// Tones with the pitch and steps of a voice, on for 1.2 s and off for 0.4 s, and the same with white noise over all of it.
    private func voiceInNoise(_ seconds: Int, noise: Float = 0.02) -> (clean: [Float], noisy: [Float]) {
        var seed: UInt32 = 7
        let clean = (0..<48000 * seconds).map { n -> Float in
            let t = Double(n) / 48000, on = n % 76800 < 57600
            guard on else { return 0 }
            let pitch = 2 * Double.pi * (130 * t - 3 * cos(2 * .pi * 1.7 * t))
            return Float((1...24).reduce(0.0) { $0 + sin(Double($1) * pitch) / Double($1) } * 0.1 * (0.6 + 0.4 * sin(2 * .pi * 4 * t)))
        }
        let noisy = clean.map { v -> Float in
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            return v + Float(Double(seed) / Double(UInt32.max) * 2 - 1) * noise
        }
        return (clean, noisy)
    }

    /// The real program: the noise goes down under the words and between them, and the voice stays where it was.
    func testTheRealProgramTakesNoiseOut() throws {
        VoiceClear.programForTests = nil
        guard VoiceClear.isHere else { throw XCTSkip("deep-filter isn't in .build/tools. scripts/get-deep-filter.sh gets it.") }
        let (clean, noisy) = voiceInNoise(12)
        let out = dir.appendingPathComponent("out.wav")
        try VoiceClear.clear(SoundFixture.wav(noisy, in: dir), to: out)
        let y = try VoiceClear.mono(out).samples
        XCTAssertEqual(y.count, noisy.count)
        func level(_ x: [Float], _ on: Bool) -> Double {
            let part = x.indices.filter { $0 > 96000 && ($0 % 76800 < 50000) == on && ($0 % 76800 < 50000 || $0 % 76800 > 64000) }.map { Double(x[$0]) }
            return 10 * log10(part.reduce(0) { $0 + $1 * $1 } / Double(part.count) + 1e-12)
        }
        XCTAssertLessThan(level(y, false), level(noisy, false) - 10, "between the words")
        // In sync: the best match with the clean voice is at no shift.
        let from = 200_000, probe = Array(clean[from..<from + 24000])
        func match(_ shift: Int) -> Float { zip(probe, y[(from + shift)...]).reduce(0) { $0 + $1.0 * $1.1 } }
        let best = try XCTUnwrap(stride(from: -480, through: 480, by: 8).max { match($0) < match($1) })
        XCTAssertLessThanOrEqual(abs(best), 48, "in sync within a millisecond")
    }

    /// The real program: a long take made in pieces sounds as it does made in one, also just after they meet.
    func testTheRealProgramsPiecesMeet() throws {
        VoiceClear.programForTests = nil
        guard VoiceClear.isHere else { throw XCTSkip("deep-filter isn't in .build/tools. scripts/get-deep-filter.sh gets it.") }
        // Little noise: in more, the program takes much of these plain tones for noise too, and what is left of them wavers.
        let noisy = voiceInNoise(125, noise: 0.002).noisy, wav = try SoundFixture.wav(noisy, in: dir)
        XCTAssertEqual(VoiceClear.pieces(noisy.count).count, 2)
        XCTAssertEqual(VoiceClear.pieces(noisy.count, seconds: 1000).count, 1)
        let cut = dir.appendingPathComponent("cut.wav"), whole = dir.appendingPathComponent("whole.wav")
        try VoiceClear.clear(wav, to: cut)
        try VoiceClear.clear(wav, to: whole, pieceSeconds: 1000)
        let a = try VoiceClear.mono(cut).samples, b = try VoiceClear.mono(whole).samples
        XCTAssertEqual(a.count, b.count)
        func level(_ x: ArraySlice<Float>) -> Double { 10 * log10(x.reduce(0.0) { $0 + Double($1 * $1) } / Double(x.count) + 1e-12) }
        // Each 0.1 s within 2 s of the join that is all talking.
        let join = 60 * 48000, blocks = stride(from: join - 96000, to: join + 96000, by: 4800).filter { $0 % 76800 + 4800 <= 57600 }
        XCTAssertGreaterThan(blocks.count, 20)
        for t in blocks { XCTAssertEqual(level(a[t..<t + 4800]), level(b[t..<t + 4800]), accuracy: 1, "\(Double(t - join) / 48000) s from the join") }
    }

    /// Silent, on a copy of a real take named by CLEAR_TAKE: what each choice does to it, with a sound made from the recordings in
    /// CLEAR_LIKE (paths with ":" between them, newest first), and how a take made in pieces compares with one made whole.
    func testARealTake() async throws {
        VoiceClear.programForTests = nil
        let env = ProcessInfo.processInfo.environment
        guard let path = env["CLEAR_TAKE"], VoiceClear.isHere else { throw XCTSkip("set CLEAR_TAKE to a copy of a recording's WAV") }
        let wav = URL(fileURLWithPath: path), raw = try VoiceClear.mono(wav).samples, rate = 48000.0
        /// Each 20 ms in dB, without the rumble.
        func levels(_ x: [Float]) -> [Double] {
            var cut = VoiceCleaner.Biquad.highPass(80, rate), y = x
            for i in y.indices { y[i] = cut.run(y[i]) }
            return stride(from: 0, to: y.count - 959, by: 960).map { t in 10 * log10(y[t..<t + 960].reduce(0.0) { $0 + Double($1 * $1) } / 960 + 1e-12) }
        }
        func report(_ name: String, _ x: [Float]) {
            let l = levels(x).sorted(), tone = VoiceTone.tone(x, rate: rate) ?? [], high = Sound.bands.indices.filter { (5000...10000).contains(Sound.bands[$0]) }
            // The best match with the recording, on the loudest 2 s.
            let at = stride(from: 4800, to: raw.count - 100_800, by: 48000).max { a, b in raw[a..<a + 96000].reduce(0) { $0 + $1 * $1 } < raw[b..<b + 96000].reduce(0) { $0 + $1 * $1 } }!
            let probe = Array(raw[at..<at + 96000])
            func match(_ shift: Int) -> Float { var sum: Float = 0; for i in 0..<96000 { sum += probe[i] * x[at + shift + i] }; return abs(sum) }
            let lag = (-960...960).max { match($0) < match($1) }!
            print(String(format: "CLEAR %@: over pauses %.1f dB, 5-10 kHz %@, %.1f LUFS, true peak %.1f dB, %d samples (%+d), lag %d",
                         name, l[l.count * 9 / 10] - l[l.count / 10], high.map { tone.isEmpty ? "?" : String(format: "%.1f", tone[$0]) }.joined(separator: " "),
                         VoiceCleaner.loudness(x, rate) ?? -99, SoundFixture.truePeakDB(x), x.count, x.count - raw.count, lag))
        }
        let quick = dir.appendingPathComponent("clear.wav"), whole = dir.appendingPathComponent("whole.wav")
        var started = Date()
        try VoiceClear.clear(wav, to: quick)
        let took = Date().timeIntervalSince(started)
        started = Date()
        try VoiceClear.clear(wav, to: whole, pieceSeconds: 100_000)
        print(String(format: "CLEAR %.0f s of sound took %.1f s in %d pieces, %.1f s whole", Double(raw.count) / rate, took, VoiceClear.pieces(raw.count).count, Date().timeIntervalSince(started)))
        let a = levels(try VoiceClear.mono(quick).samples), b = levels(try VoiceClear.mono(whole).samples), loud = b.sorted()[b.count / 2]
        for p in VoiceClear.pieces(raw.count).dropFirst() {
            let join = p.use.lowerBound / 960, near = (max(0, join - 25)..<min(a.count, join + 100))
            func worst(_ talking: Bool) -> Double { near.filter { (b[$0] > loud) == talking }.map { abs(a[$0] - b[$0]) }.max() ?? 0 }
            print(String(format: "CLEAR join at %d s: off by up to %.2f dB talking, %.2f dB quiet", p.use.lowerBound / 48000, worst(true), worst(false)))
        }
        let liked = (env["CLEAR_LIKE"] ?? "").split(separator: ":").compactMap { try? Sounds.fromRecording(URL(fileURLWithPath: String($0))) }.prefix(TakeSound.most)
        print("CLEAR sound made from \(liked.count) takes")
        report("recording", raw)
        var choices: [(String, VoiceChoice)] = [("Remove noise", .init(clean: true, sound: nil)), ("Clear voice", .init(clean: true, sound: nil, clear: true))]
        if let sound = TakeSound.average(Array(liked)) { choices.append(("Clear voice and the sound", .init(clean: true, sound: sound, clear: true))) }
        for (name, choice) in choices {
            let made = try await EditorModel.cleaned(wav, voice: choice, main: wav)
            report(name, try VoiceClear.mono(XCTUnwrap(made)).samples)
        }
    }

    // MARK: Names, saving, settings

    func testNamesWithAndWithoutIt() throws {
        let wav = URL(fileURLWithPath: "/x/REC_1.WAV"), sound = Sound.builtIn[0]
        func name(_ c: VoiceChoice) -> String { EditorModel.voiceURL(for: wav, bytes: 10, c).lastPathComponent }
        XCTAssertEqual(name(.init(clean: true, sound: nil)), "REC_1-10-voice1.wav")
        XCTAssertEqual(name(.init(clean: true, sound: sound)), "REC_1-10-sound1-\(sound.fingerprint).wav")
        XCTAssertEqual(name(.init(clean: true, sound: nil, clear: true)), "REC_1-10-clear1-voice1.wav")
        XCTAssertEqual(name(.init(clean: true, sound: sound, clear: true)), "REC_1-10-clear1-sound1-\(sound.fingerprint).wav")
        XCTAssertEqual(EditorModel.clearURL(for: wav, bytes: 10).lastPathComponent, "REC_1-10-clear1.wav")
    }

    func testPruningKnowsBothKinds() throws {
        let stem = SoundFixture.stem(dir), caches = EditorModel.caches, sound = Sound.builtIn[0]
        let wav = try SoundFixture.wav([Float](repeating: 0, count: 480), in: dir, name: stem + "_1.WAV")
        let m = "\(stem)_1-\(try bytes(wav))"
        let names = ["\(m)-clear1.wav", "\(m)-clear1-voice1.wav", "\(m)-clear1-sound1-\(sound.fingerprint).wav", "\(m)-clear1-sound1-abc123.wav", "\(m)-sound1-\(sound.fingerprint).wav", "\(m)-voice1.wav"]
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        for n in names { try Data().write(to: caches.appendingPathComponent(n)) }
        EditorModel.prune([wav], main: wav, keeping: [.init(clean: true, sound: sound, clear: true)])
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: caches.path).filter { $0.hasPrefix(stem) })
        XCTAssertEqual(left, Set(names).subtracting(["\(m)-clear1-sound1-abc123.wav", "\(m)-sound1-\(sound.fingerprint).wav"]))
    }

    func testOldTakesHaveNoneAndItCountsOnlyWithRemoveNoise() throws {
        let plain = try JSONEncoder().encode(Timeline())
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("clearVoice"), "a take without it is saved as before")
        XCTAssertNil(try JSONDecoder().decode(Timeline.self, from: plain).clearVoice)
        var t = Timeline()
        t.clearVoice = true
        XCTAssertEqual(t.voiceChoice, .init(clean: false, sound: nil))
        t.clean = true
        XCTAssertEqual(t.voiceChoice, .init(clean: true, sound: nil, clear: true))
        XCTAssertEqual(try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t)).clearVoice, true)
        VoiceClear.programForTests = .some(nil)
        XCTAssertEqual(t.voiceChoice, .init(clean: true, sound: nil), "without the program, plain Remove noise")
        XCTAssertEqual(t.clearVoice, true, "and the take still asks for it")
    }

    func testNewTakesGetIt() throws {
        let was = SoundDefaults.store
        SoundDefaults.store = SoundFixture.scratchDefaults()
        defer { SoundFixture.dropScratchDefaults(); SoundDefaults.store = was }
        XCTAssertFalse(SoundDefaults.clear, "off at first")
        let before = try SoundFixture.takeOnDisk(in: dir)
        SoundDefaults.apply(to: before, marks: [])
        XCTAssertNil(try Edit.load(for: before).timeline)
        SoundDefaults.clear = true
        let take = try SoundFixture.takeOnDisk(in: dir)
        SoundDefaults.apply(to: take, marks: [], splits: [4])
        let t = try XCTUnwrap(Edit.load(for: take).timeline)
        XCTAssertEqual(t.clearVoice, true); XCTAssertTrue(t.clean); XCTAssertNil(t.sound); XCTAssertEqual(t.splits, [4])
        SoundDefaults.name = "Warm"
        let both = try SoundFixture.takeOnDisk(in: dir)
        SoundDefaults.apply(to: both, marks: [])
        XCTAssertEqual(try Edit.load(for: both).timeline?.sound?.name, "Warm")
        XCTAssertEqual(try Edit.load(for: both).timeline?.clearVoice, true)
        let silent = try SoundFixture.takeOnDisk(in: dir, voice: false)
        SoundDefaults.apply(to: silent, marks: [])
        XCTAssertNil(try Edit.load(for: silent).timeline, "no voice, nothing to clear")
        VoiceClear.programForTests = .some(nil)
        XCTAssertFalse(SoundDefaults.clear)
    }

    func testTheMiddleOfAFewTakes() throws {
        XCTAssertNil(TakeSound.average([]))
        var a = Sound.builtIn[0], b = a
        a.target = Array(repeating: 1, count: 26); a.evenness = 0.2
        b.target = Array(repeating: 2.5, count: 26); b.evenness = 0.6
        let s = try XCTUnwrap(TakeSound.average([a, b]))
        XCTAssertEqual(s.target, Array(repeating: 1.8, count: 26)); XCTAssertEqual(s.evenness, 0.4); XCTAssertNil(s.name)
    }

    func testNoTakesWithTheMicSaysSo() async throws {
        do { _ = try await TakeSound.make(mic: "Some mic", in: dir); XCTFail("nothing to make it from") } catch {
            XCTAssertEqual(error.localizedDescription, "No take recorded with Some mic has 30 seconds of clear talking yet.")
        }
    }

    // MARK: In the editor

    @MainActor func testOnAndOffInTheEditor() async throws {
        let edit = try await SoundFixture.editor(in: dir, withAddedPart: true)
        defer { edit.close() }
        edit.setClear(true)
        XCTAssertTrue(edit.timeline.clean, "it needs Remove noise")
        XCTAssertEqual(edit.timeline.clearVoice, true)
        XCTAssertEqual(edit.undoName, "Clear Voice")
        XCTAssertTrue(edit.clearUpdating)
        XCTAssertNotNil(edit.notReady, "exports wait")
        try await edit.voiceReady()
        XCTAssertNil(edit.problem); XCTAssertFalse(edit.clearUpdating)
        XCTAssertEqual(edit.media!.voiceFiles.count, 3)
        XCTAssertTrue(edit.media!.voiceFiles.allSatisfy { $0.lastPathComponent.hasSuffix("-clear1-voice1.wav") }, "\(edit.media!.voiceFiles)")
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles.allSatisfy { $0.lastPathComponent.contains("-clear1-sound1-") }, "\(edit.media!.voiceFiles)")
        for file in edit.media!.voiceFiles {
            let original = dir.appendingPathComponent(file.lastPathComponent.components(separatedBy: "-").first! + ".WAV")
            XCTAssertEqual(try AVAudioFile(forReading: file).length, try AVAudioFile(forReading: original).length)
        }
        // What is exported is what plays.
        let (media, _) = try await EditorModel.opened(edit.take)
        XCTAssertEqual(Set(media.voiceFiles), Set(edit.media!.voiceFiles))
        edit.toggleClean()
        XCTAssertFalse(edit.timeline.clean); XCTAssertNil(edit.timeline.clearVoice); XCTAssertNil(edit.timeline.sound)
        XCTAssertEqual(edit.told, "Sound and Clear voice are off too. They need Remove noise.")
        edit.undo()
        XCTAssertEqual(edit.timeline.clearVoice, true, "one undo")
        XCTAssertEqual(edit.timeline.sound, Sound.builtIn[0])
        edit.setClear(false)
        XCTAssertNil(edit.timeline.clearVoice); XCTAssertTrue(edit.timeline.clean, "Remove noise stays")
        try await edit.voiceReady()
        XCTAssertFalse(edit.media!.voiceFiles.contains { $0.lastPathComponent.contains("-clear1") })
        XCTAssertNil(edit.problem)
    }

    /// A change of sound while the noise is being taken out doesn't start that again: it is the long part.
    @MainActor func testAChangeOfSoundKeepsTheClearing() async throws {
        let log = dir.appendingPathComponent("runs")
        try standIn("echo run >> '\(log.path)'; sleep 1; cp \"$6\" \"$5/\"")
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.setClear(true)
        try await Task.sleep(for: .milliseconds(300))
        edit.choose(sound: Sound.builtIn[0])
        try await Task.sleep(for: .milliseconds(200))
        edit.choose(sound: Sound.builtIn[2])
        try await edit.voiceReady()
        XCTAssertNil(edit.problem)
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.contains("-clear1-sound1-\(Sound.builtIn[2].fingerprint)"))
        XCTAssertEqual(try String(contentsOf: log, encoding: .utf8), "run\n")
    }

    @MainActor func testAFailureSaysSoAndLeavesRemoveNoise() async throws {
        try standIn("exit 3")
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.setClear(true)
        try await edit.voiceReady()
        XCTAssertTrue(try XCTUnwrap(edit.problem).hasPrefix("Could not make Clear voice"), edit.problem ?? "")
        XCTAssertNil(edit.timeline.clearVoice); XCTAssertTrue(edit.timeline.clean)
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-voice1.wav"))
    }

    @MainActor func testWithoutTheProgramATakeKeepsAsking() async throws {
        VoiceClear.programForTests = .some(nil)
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.setClear(true)
        XCTAssertNil(edit.timeline.clearVoice, "the switch is off")
        edit.change("Test") { $0.clean = true; $0.clearVoice = true }
        try await edit.voiceReady()
        XCTAssertTrue(edit.clearMissing); XCTAssertNil(edit.problem)
        XCTAssertEqual(edit.timeline.clearVoice, true)
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-voice1.wav"))
    }

    func testTheWholeVoiceTakesOverAtOnceWhenItIsClearedOrNot() {
        let sound = Sound.builtIn[0], plain = VoiceChoice(clean: true, sound: sound), clear = VoiceChoice(clean: true, sound: sound, clear: true)
        XCTAssertTrue(EditorModel.swapsLater(playing: true, original: false, made: clear, item: clear))
        XCTAssertFalse(EditorModel.swapsLater(playing: true, original: false, made: clear, item: plain))
        XCTAssertFalse(EditorModel.swapsLater(playing: true, original: false, made: plain, item: clear))
    }

    /// With RECORDER_SHOTS set, pictures of the Settings page and the Sound tab, with the program and without it.
    @MainActor func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let was = SoundDefaults.store, folder = Sounds.folder, tab = UserDefaults.standard.string(forKey: SettingsTab.key)
        SoundDefaults.store = SoundFixture.scratchDefaults()
        Sounds.folder = dir.appendingPathComponent("Sounds")
        defer {
            SoundFixture.dropScratchDefaults(); SoundDefaults.store = was; Sounds.folder = folder
            UserDefaults.standard.set(tab, forKey: SettingsTab.key)
        }
        let edit = try await SoundFixture.editor(in: dir), model = AppModel.shared, stand = VoiceClear.programForTests
        defer { edit.close() }
        edit.setClear(true)
        try await edit.voiceReady()
        SoundDefaults.clear = true
        SettingsTab.sound.pick()
        for here in [true, false] {
            VoiceClear.programForTests = here ? stand : .some(nil)
            let views: [(String, AnyView, NSSize?)] = [
                ("clear-settings", AnyView(SettingsView(model: model, library: model.library, scripts: model.scripts).environment(\.stubbed, .standard)), nil),
                ("clear-tab", AnyView(SoundPanel(edit: edit).padding(12).background(Color(white: 0.16))), NSSize(width: 300, height: 520)),
            ]
            for (name, view, size) in views {
                let host = NSHostingView(rootView: view.preferredColorScheme(.dark))
                host.frame.size = size ?? host.fittingSize
                let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                try await Task.sleep(for: .seconds(1))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name)\(here ? "" : "-missing").png"))
                window.close()
            }
        }
    }
}
