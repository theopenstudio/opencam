import AppKit
import AVFoundation
import Combine
import SwiftUI
import XCTest
@testable import Agents
@testable import Capture
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

/// Sound: the value a take keeps for how its voice sounds. Nothing is played.
final class SoundTests: XCTestCase {
    func testSoundSavesAndOlderFilesHaveNone() throws {
        var t = Timeline(); t.sound = Sound.builtIn[0]
        let back = try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back.sound, Sound.builtIn[0])
        let data = try JSONEncoder().encode(Timeline())
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        obj.removeValue(forKey: "sound")
        let old = try JSONDecoder().decode(Timeline.self, from: JSONSerialization.data(withJSONObject: obj))
        XCTAssertNil(old.sound)
    }

    func testFingerprintIgnoresTheName() {
        var a = Sound.builtIn[0], b = a; b.name = "Mine"
        XCTAssertEqual(a.fingerprint, b.fingerprint)
        a.strength = 0.5
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    func testBuiltInSounds() {
        XCTAssertEqual(Sound.builtIn.map(\.name), ["Bright and even", "Lean", "Warm"])
        XCTAssertEqual(Sound.builtIn.map(\.evenness), [1, 0.33, 0])
        XCTAssertTrue(Sound.builtIn.allSatisfy { $0.hasTone && $0.loudness == -14 && $0.strength == 1 })
        XCTAssertEqual(Sound.builtIn[0].target[Sound.bands.firstIndex(of: 3150)!], -1.8)
    }

    func testAWrongTargetHasNoTone() throws {
        let s = try JSONDecoder().decode(Sound.self, from: Data(#"{"target":[1,2,3]}"#.utf8))
        XCTAssertFalse(s.hasTone)
        XCTAssertEqual(s.adjust, Sound.Adjust())
    }

    /// What docs/superpowers/specs/2026-12-09-sound-tab-research/fixture.py prints for the same signal.
    private let expected: [Double] = [-5.0, -0.1, -5.0, 0.8, 15.6, 42.2, -0.6, -9.7, 1.4, 47.1, -1.4, -13.8, -10.1, 43.6, -6.9, -15.5, -23.3, -21.2, 35.7, -20.6, -27.4, 27.1, -20.8, -30.0, -33.3, -35.7]

    func testToneMatchesMeasurePy() throws {
        let x = SoundFixture.signal()
        let tone = try XCTUnwrap(VoiceTone.tone(x, rate: 48000))
        XCTAssertEqual(tone.count, Sound.bands.count)
        for (got, want) in zip(tone, expected) { XCTAssertEqual(got, want, accuracy: 0.2) }
        XCTAssertEqual(try XCTUnwrap(VoiceTone.spread(x, rate: 48000)), 0.0, accuracy: 0.2)
        XCTAssertEqual(VoiceTone.speechSeconds(x, rate: 48000), 30, accuracy: 0.5)
    }

    /// Three 60 s windows with spreads worked out by hand. Each window has 150 blocks of 400 ms; every 5th is silent, so 120 are speech.
    /// Window 1 ramps down 0.1 dB a block (spread 0.8 * 119 * 0.1 = 9.52 dB, which needs the percentile to interpolate).
    /// Window 2 is 24 dB quieter than the others and steady (spread 0). Window 3 is half at 0 dB and half at -6 dB (spread 6).
    /// The middle value is 6. With one gate over the whole signal, window 2 would count as silence and the answer would be 9.52.
    private func spreadSignal() -> [Float] {
        let rate = 48000, block = 19200
        var x = [Float](repeating: 0, count: rate * 180)
        for n in 0..<x.count {
            let b = n / block, w = b / 150, k = b % 150
            var v = 0.0002 * sin(2 * .pi * 60 * Double(n) / Double(rate))
            if k % 5 != 4 {
                let j = k - k / 5
                let db: Double
                switch w {
                case 0: db = -0.1 * Double(j)
                case 1: db = -24
                default: db = j < 60 ? 0 : -6
                }
                v += 0.2 * pow(10, db / 20) * sin(2 * .pi * 1000 * Double(n) / Double(rate))
            }
            x[n] = Float(v)
        }
        return x
    }

    func testSpreadIsTheMiddleOfTheWindows() throws {
        let x = spreadSignal(), win = 48000 * 60
        let each = (0..<3).map { try? XCTUnwrap(VoiceTone.spread(Array(x[($0 * win)..<(($0 + 1) * win)]), rate: 48000)) }
        // 0.01 tells linear interpolation (9.52) from nearest rank (9.50) and from lower or higher (9.60).
        XCTAssertEqual(try XCTUnwrap(each[0]), 9.52, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(each[1]), 0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(each[2]), 6, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(VoiceTone.spread(x, rate: 48000)), 6, accuracy: 0.1)
        // A take under 60 s is measured whole: the first 40 s of window 1 is 100 blocks, 80 of them speech, so 0.8 * 79 * 0.1 = 6.32 dB.
        XCTAssertEqual(try XCTUnwrap(VoiceTone.spread(Array(x[0..<(48000 * 40)]), rate: 48000)), 6.32, accuracy: 0.01)
    }

    func testSilenceHasNoTone() {
        XCTAssertNil(VoiceTone.tone([Float](repeating: 0, count: 48000 * 10), rate: 48000))
        XCTAssertNil(VoiceTone.tone(Array(SoundFixture.signal().prefix(48000 * 3)), rate: 48000))
    }

    func testEvennessFromSpread() {
        XCTAssertEqual(VoiceTone.evenness(spread: 4.3), 1)
        XCTAssertEqual(VoiceTone.evenness(spread: 8.0), 0.3, accuracy: 0.001)
        XCTAssertEqual(VoiceTone.evenness(spread: 9.7), 0)
    }

    func testReadGivesMonoSamplesOfAFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let x = Array(SoundFixture.signal().prefix(48000 * 2))
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(x.count)))
        buffer.frameLength = AVAudioFrameCount(x.count)
        x.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
        do { let file = try AVAudioFile(forWriting: url, settings: format.settings); try file.write(from: buffer) }
        let back = try VoiceTone.read(url)
        XCTAssertEqual(back.count, x.count, accuracy: 2)
        XCTAssertEqual(back[24000], x[24000], accuracy: 0.001)
        XCTAssertThrowsError(try VoiceTone.read(FileManager.default.temporaryDirectory.appendingPathComponent("nothing-here.wav")))
    }

    // MARK: Making the processed voice

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let dir {
            SoundFixture.clearCaches(for: dir)
            try? FileManager.default.removeItem(at: dir)
        }
    }

    // MARK: A sound for every new take

    /// The default's settings in a suite of their own, and the presets folder in `dir`, both put back by the returned closure.
    private func ownDefaults() -> () -> Void {
        let was = SoundDefaults.store, folder = ownPresets()
        SoundDefaults.store = SoundFixture.scratchDefaults()
        return {
            SoundFixture.dropScratchDefaults()
            SoundDefaults.store = was
            folder()
        }
    }

    func testNewTakesGetTheDefaultAsACopy() throws {
        let back = ownDefaults(); defer { back() }
        let movie = try SoundFixture.takeOnDisk(in: dir)
        _ = try Sounds.save(Sound.builtIn[0], named: "Mine")
        SoundDefaults.name = "Mine"
        SoundDefaults.apply(to: movie, marks: [])
        let t = try XCTUnwrap(Edit.load(for: movie).timeline)
        XCTAssertTrue(t.clean); XCTAssertEqual(t.sound?.target, Sound.builtIn[0].target); XCTAssertEqual(t.sound?.name, "Mine")
        XCTAssertEqual(t.voiceChoice.sound?.target, Sound.builtIn[0].target)
        _ = try Sounds.delete("Mine"); SoundDefaults.deleted("Mine")
        XCTAssertNil(SoundDefaults.name)
        XCTAssertEqual(try Edit.load(for: movie).timeline?.sound?.target, Sound.builtIn[0].target)
    }

    func testANewTakeKeepsItsSplitsAndRemovedCutsWhenTheEditorsDocumentIsMade() throws {
        let back = ownDefaults(); defer { back() }
        let movie = try SoundFixture.takeOnDisk(in: dir)
        _ = try Sounds.save(Sound.builtIn[0], named: "Mine")
        SoundDefaults.name = "Mine"
        SoundDefaults.apply(to: movie, marks: [], splits: [4], removed: [.cut(start: 1, end: 2, reason: .manual, lines: nil)])
        let t = try XCTUnwrap(Edit.load(for: movie).timeline)
        XCTAssertEqual(t.splits, [4])
        XCTAssertEqual(t.cuts.count, 1)
        XCTAssertEqual(t.cuts.first?.on, false)
        _ = try Sounds.delete("Mine"); SoundDefaults.deleted("Mine")
    }

    func testRenameFollowsAndNoDefaultChangesNothing() throws {
        let back = ownDefaults(); defer { back() }
        SoundDefaults.name = "Lean"; SoundDefaults.renamed("Lean", to: "x")
        XCTAssertEqual(SoundDefaults.name, "Lean")  // built-in names never change
        _ = try Sounds.save(Sound.builtIn[1], named: "Mine")
        SoundDefaults.name = "Mine"
        let new = try Sounds.rename("Mine", to: "Better"); SoundDefaults.renamed("Mine", to: new)
        XCTAssertEqual(SoundDefaults.name, "Better")
        SoundDefaults.name = nil
        let movie = try SoundFixture.takeOnDisk(in: dir)
        SoundDefaults.apply(to: movie, marks: [])
        XCTAssertNil(try Edit.load(for: movie).timeline?.sound)
        XCTAssertFalse(FileManager.default.fileExists(atPath: Edit.url(for: movie).path), "nothing written when there is no default")
    }

    func testATakeThatHasASoundKeepsItAndAGoneNameIsNoDefault() throws {
        let back = ownDefaults(); defer { back() }
        let movie = try SoundFixture.takeOnDisk(in: dir)
        SoundDefaults.name = "Warm"
        var own = Timeline(marks: []); own.sound = Sound.builtIn[1]; own.clean = true
        try Edit(timeline: own).save(for: movie)
        SoundDefaults.apply(to: movie, marks: [])
        XCTAssertEqual(try Edit.load(for: movie).timeline?.sound?.target, Sound.builtIn[1].target)
        SoundDefaults.store.set("Not a preset", forKey: SoundDefaults.key)
        XCTAssertNil(SoundDefaults.name)
        XCTAssertNil(SoundDefaults.store.string(forKey: SoundDefaults.key), "a gone name is forgotten")
    }

    func testAGonePresetStaysGoneWhenOneIsSavedUnderItsNameAgain() throws {
        let back = ownDefaults(); defer { back() }
        _ = try Sounds.save(Sound.builtIn[0], named: "Mine")
        SoundDefaults.name = "Mine"
        let bytes = try Sounds.delete("Mine")  // gone outside the app, so `deleted` is never called
        XCTAssertNil(SoundDefaults.name)
        _ = try Sounds.restore(bytes, named: "Mine")
        XCTAssertNil(SoundDefaults.name, "not the default again unasked")
    }

    func testATakeWithNoVoiceGetsNoSound() throws {
        let back = ownDefaults(); defer { back() }
        SoundDefaults.name = "Warm"
        let silent = try SoundFixture.takeOnDisk(in: dir, voice: false)
        SoundDefaults.apply(to: silent, marks: [])
        XCTAssertNil(try Edit.load(for: silent).timeline?.sound)
        XCTAssertFalse(FileManager.default.fileExists(atPath: Edit.url(for: silent).path))
        let voiced = try SoundFixture.takeOnDisk(in: dir)
        SoundDefaults.apply(to: voiced, marks: [])
        XCTAssertEqual(try Edit.load(for: voiced).timeline?.sound?.name, "Warm")
    }

    @MainActor func testTheSwitchFollowsThePresetThroughRenameAndDelete() async throws {
        let back = ownDefaults(); defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        XCTAssertFalse(edit.useForNewTakes)
        edit.choose(sound: Sound.builtIn[2])
        XCTAssertFalse(edit.useForNewTakes)
        edit.useForNewTakes = true
        XCTAssertEqual(SoundDefaults.name, "Warm")
        XCTAssertTrue(edit.useForNewTakes)
        edit.useForNewTakes = false
        XCTAssertNil(SoundDefaults.name)
        let saved = try edit.savePreset(named: "Mine")
        var mine = try XCTUnwrap(Sounds.load(saved)); mine.name = saved
        edit.choose(sound: mine)
        edit.useForNewTakes = true
        XCTAssertEqual(SoundDefaults.name, saved)
        let renamed = try edit.renamePreset(saved, to: "Better")
        XCTAssertEqual(SoundDefaults.name, renamed)
        XCTAssertTrue(edit.useForNewTakes)
        try edit.deletePreset(renamed)
        XCTAssertNil(SoundDefaults.name)
        try edit.undoDelete()
        XCTAssertEqual(SoundDefaults.name, renamed, "undo makes it the default again")
        edit.choose(sound: nil)
        XCTAssertFalse(edit.useForNewTakes)
    }

    func testEqIsCappedSmoothedAndLeavesTheEndsAlone() {
        var s = Sound.builtIn[0]; s.target = Sound.bands.map { $0 == 1000 ? 30 : 0 }
        let g = VoiceSound.eq(s, tone: Array(repeating: 0, count: 26))
        XCTAssertEqual(g.max()!, 6, accuracy: 0.001)
        XCTAssertEqual(g[Sound.bands.firstIndex(of: 800)!], 6, accuracy: 0.001)  // smoothed into the neighbour
        XCTAssertEqual(g[0], 0); XCTAssertEqual(g[25], 0)
        XCTAssertEqual(VoiceSound.eq(s, tone: nil), Array(repeating: 0, count: 26))
    }

    func testEqAddsStrengthAndAdjust() {
        var s = Sound.builtIn[0]; s.target = Array(repeating: 4, count: 26); s.strength = 0.5
        s.adjust.air = 3; s.adjust.rumble = -5; s.adjust.box = 20
        let g = VoiceSound.eq(s, tone: Array(repeating: 0, count: 26))
        func at(_ f: Double) -> Double { g[Sound.bands.firstIndex(of: f)!] }
        XCTAssertEqual(at(1000), 2, accuracy: 0.001)
        XCTAssertEqual(at(6300), 5, accuracy: 0.001)
        XCTAssertEqual(at(63), -5, accuracy: 0.001)
        XCTAssertEqual(at(400), 12, accuracy: 0.001)  // held to 12 after the adjust
        XCTAssertEqual(at(16000), 0)
        XCTAssertEqual(VoiceSound.eq(s, tone: nil)[Sound.bands.firstIndex(of: 6300)!], 3, accuracy: 0.001)
    }

    func testAFlatFilterChangesNothing() {
        let x = Array(SoundFixture.speechLike().prefix(48000 * 5))
        let flat = VoiceSound.convolve(x, VoiceSound.design(taps: VoiceSound.taps, rate: 48000) { _ in 1 })
        XCTAssertEqual(flat.count, x.count)
        XCTAssertLessThan(zip(flat, x).map { abs($0 - $1) }.max()!, 1e-4)
        let half = VoiceSound.convolve(x, VoiceSound.design(taps: 255, rate: 48000) { _ in 0.5 })
        XCTAssertLessThan(zip(half, x).map { abs($0 - $1 / 2) }.max()!, 1e-4)
    }

    func testReachableTargetLandsWithin1_5dB() throws {
        let shift = SoundFixture.reachableShift
        XCTAssertTrue(shift.allSatisfy { abs($0) <= 5 })
        XCTAssertTrue(zip(shift, shift.dropFirst()).allSatisfy { abs($0 - $1) <= 2 })
        let x = SoundFixture.speechLike()      // pink-ish formula signal, on and off like speech, 60 s
        let tone = try XCTUnwrap(VoiceTone.tone(x, rate: 48000))
        var s = Sound.builtIn[0]; s.target = zip(tone, shift).map(+)  // every shift within ±5 dB
        var y = x; VoiceSound.process(&y, rate: 48000, sound: s, tone: tone)
        let got = try XCTUnwrap(VoiceTone.tone(y, rate: 48000))
        for (i, f) in Sound.bands.enumerated() where f >= 125 && f <= 10000 { XCTAssertEqual(got[i], s.target[i], accuracy: 1.5, "\(f) Hz") }
    }

    func testSameLengthInSyncAndUnderTheCeiling() throws {
        var x = SoundFixture.speechLike(); x[48000 * 7] = 0.9   // a click to find again
        var y = x; VoiceSound.process(&y, rate: 48000, sound: Sound.builtIn[0], tone: VoiceTone.tone(x, rate: 48000))
        XCTAssertEqual(y.count, x.count)
        XCTAssertEqual(SoundFixture.loudestNear(y, 48000 * 7, within: 480), 48000 * 7, accuracy: 2)
        XCTAssertLessThan(SoundFixture.truePeakDB(y), -1)   // 4x oversampled
        XCTAssertEqual(try XCTUnwrap(VoiceCleaner.loudness(y, 48000)), -14, accuracy: 1)
    }

    func testRenderNeverTouchesTheOriginal() throws {
        let src = try SoundFixture.wav(SoundFixture.speechLike(), in: dir), before = try Data(contentsOf: src)
        let out = dir.appendingPathComponent("out.wav")
        try VoiceSound.render(src, to: out, sound: Sound.builtIn[0], tone: nil)
        XCTAssertEqual(try Data(contentsOf: src), before)
        XCTAssertEqual(try AVAudioFile(forReading: out).length, try AVAudioFile(forReading: src).length)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)  // no temp left
        // An existing file is never replaced.
        let made = try Data(contentsOf: out)
        try VoiceSound.render(src, to: out, sound: Sound.builtIn[2], tone: nil)
        XCTAssertEqual(try Data(contentsOf: out), made)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)
    }

    func testSSoundsAreNoHarsherThanBefore() {
        let x = SoundFixture.speechLike(hiss: true)   // 6 to 9 kHz bursts
        var y = x; VoiceSound.process(&y, rate: 48000, sound: Sound.builtIn[0], tone: VoiceTone.tone(x, rate: 48000))
        XCTAssertLessThanOrEqual(SoundFixture.sibilance(y), SoundFixture.sibilance(x) + 1)  // dB over loudness, 10 ms windows
    }

    /// Each "s" against the same voice with no boost: none rises more than 1 dB, at any of its three levels.
    /// The air between them is the guard's to leave alone: it moves by at least `airMovesAtLeast`.
    private func assertEachSHeld(_ adjust: Sound.Adjust, airMovesAtLeast: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        let x = SoundFixture.speechLike(hiss: true)
        let tone = try XCTUnwrap(VoiceTone.tone(x, rate: 48000))
        var s = Sound.builtIn[0]; s.target = tone; s.adjust = adjust
        var y = x; VoiceSound.process(&y, rate: 48000, sound: s, tone: tone)
        let before = SoundFixture.bursts(SoundFixture.hissBaseline), after = SoundFixture.bursts(y)
        XCTAssertEqual(before.count, 40, file: file, line: line)
        for (i, (b, a)) in zip(before, after).enumerated() { XCTAssertLessThanOrEqual(a - b, 1, "burst \(i)", file: file, line: line) }
        let air = SoundFixture.airBetween(y) - SoundFixture.airBetween(SoundFixture.hissBaseline)
        XCTAssertGreaterThan(air, airMovesAtLeast, file: file, line: line)
    }

    func testEachSRisesNoMoreThan1dBWithTheAirRaised() throws {
        var a = Sound.Adjust(); a.air = 6
        try assertEachSHeld(a, airMovesAtLeast: 2.5)  // the air between the "s" sounds is raised (3.1 dB, after the loudness)
    }

    func testPresenceRaisedIsGuardedToo() throws {
        var a = Sound.Adjust(); a.presence = 6
        try assertEachSHeld(a, airMovesAtLeast: -1)  // presence is mostly under 4 kHz; the air is not cut
    }

    func testAFailedMoveLeavesNoTemp() throws {
        let src = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 2)), in: dir)
        let out = dir.appendingPathComponent(String(repeating: "a", count: 300) + ".wav")  // too long a name: the move fails
        XCTAssertThrowsError(try VoiceSound.render(src, to: out, sound: Sound.builtIn[0], tone: nil))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["in.wav"])
    }

    /// Two writers made the same voice at once (Save to media while the editor makes it): the second finds it there and is done.
    func testAVoiceAlreadyMadeByAnotherWriterCountsAsDone() throws {
        let target = dir.appendingPathComponent("made.wav"), temp = dir.appendingPathComponent("temp.wav")
        try Data("first".utf8).write(to: target)
        try Data("second".utf8).write(to: temp)
        XCTAssertNoThrow(try VoiceCleaner.place(temp, at: target))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path), "the second copy is removed")
        XCTAssertEqual(try Data(contentsOf: target), Data("first".utf8), "the first stays as it was")
        // A move that fails with nothing at the target is still an error, and leaves nothing behind.
        try Data("third".utf8).write(to: temp)
        XCTAssertThrowsError(try VoiceCleaner.place(temp, at: dir.appendingPathComponent("no folder/made.wav")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        // The sound and Clean both finish onto a voice that is there already.
        let src = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 2)), in: dir)
        XCTAssertNoThrow(try VoiceSound.render(src, to: target, sound: Sound.builtIn[0], tone: nil))
        XCTAssertNoThrow(try VoiceCleaner.clean(src, to: target))
        XCTAssertEqual(try Data(contentsOf: target), Data("first".utf8))
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)), ["in.wav", "made.wav"])
    }

    /// From a recording reads at most its first 20 minutes, so an episode of hours is not all in memory.
    func testReadStopsAtItsLimit() throws {
        let url = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 3)), in: dir)
        XCTAssertEqual(try VoiceTone.read(url, seconds: 1).count, 48000, accuracy: 2)
        XCTAssertEqual(try VoiceTone.read(url, seconds: 10).count, 48000 * 3, accuracy: 2, "a shorter file is read whole")
        XCTAssertEqual(try VoiceTone.read(url).count, 48000 * 3, accuracy: 2)
        XCTAssertEqual(Sounds.longest, 20 * 60)
    }

    func testNearlySilentVoiceStillWorks() {
        var y = [Float](repeating: 0.0001, count: 48000 * 3)
        VoiceSound.process(&y, rate: 48000, sound: Sound.builtIn[0], tone: VoiceTone.tone(y, rate: 48000))
        XCTAssertTrue(y.allSatisfy(\.isFinite))
        var silence = [Float](repeating: 0, count: 48000 * 3)
        VoiceSound.process(&silence, rate: 48000, sound: Sound.builtIn[0], tone: nil)
        XCTAssertEqual(silence.map { abs($0) }.max(), 0)
    }
}


// MARK: In the editor

extension SoundTests {
    func testVoiceURLFollowsTheSoundNotItsName() {
        let wav = URL(fileURLWithPath: "/x/REC_1.WAV")
        var a = Sound.builtIn[0]; let b = { var s = a; s.name = "Other"; return s }()
        let url = EditorModel.voiceURL(for: wav, bytes: 10, .init(clean: true, sound: a))
        XCTAssertEqual(url, EditorModel.voiceURL(for: wav, bytes: 10, .init(clean: true, sound: b)))
        a.strength = 0.4
        XCTAssertNotEqual(url, EditorModel.voiceURL(for: wav, bytes: 10, .init(clean: true, sound: a)))
        XCTAssertTrue(url.lastPathComponent.hasPrefix("REC_1-10-sound1-"))
        XCTAssertTrue(EditorModel.voiceURL(for: wav, bytes: 10, .init(clean: true, sound: nil)).lastPathComponent.hasSuffix("-voice1.wav"))
        XCTAssertEqual(EditorModel.voiceURL(for: wav, bytes: 10, .init(clean: false, sound: nil)), wav)
    }

    func testAToneIsMeasuredOnceAndKept() async throws {
        let wav = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 8)), in: dir, name: SoundFixture.stem(dir) + "_1.WAV")
        let bytes = Int64(try XCTUnwrap(wav.resourceValues(forKeys: [.fileSizeKey]).fileSize))
        let measured = await EditorModel.tone(of: wav, bytes: bytes)
        let tone = try XCTUnwrap(measured)
        XCTAssertEqual(tone.count, Sound.bands.count)
        let kept = EditorModel.voiceURL(for: wav, bytes: bytes, .init(clean: true, sound: nil)).deletingLastPathComponent()
            .appendingPathComponent(SoundFixture.stem(dir) + "_1-\(bytes)-tone1.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
        // Read back from the file, not measured again.
        try Data(#"{"tone":[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26]}"#.utf8).write(to: kept)
        let again = await EditorModel.tone(of: wav, bytes: bytes)
        XCTAssertEqual(again?.first, 1)
        // Too little speech: nothing to measure, and that is kept too.
        let quiet = try SoundFixture.wav([Float](repeating: 0, count: 48000 * 2), in: dir, name: SoundFixture.stem(dir) + "_2.WAV")
        let none = await EditorModel.tone(of: quiet, bytes: 7)
        XCTAssertNil(none)
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.deletingLastPathComponent().appendingPathComponent(SoundFixture.stem(dir) + "_2-7-tone1.json").path))
    }

    /// One tone per take: a part of 2 s has too little speech for a tone of its own, so it gets the same EQ as the take around it.
    func testAShortPartGetsTheTakesTone() async throws {
        let stem = SoundFixture.stem(dir)
        let main = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 8)), in: dir, name: stem + "_1.WAV")
        let part = try SoundFixture.wav(Array(SoundFixture.speechLike().suffix(48000 * 2)), in: dir, name: stem + "_2.WAV")
        func bytes(_ url: URL) throws -> Int64 { Int64(try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)) }
        let own = await EditorModel.tone(of: part, bytes: try bytes(part))
        XCTAssertNil(own, "too little speech of its own")
        let measured = await EditorModel.tone(of: main, bytes: try bytes(main))
        let tone = try XCTUnwrap(measured)
        let sound = Sound.builtIn[2]
        let cleaned = try await EditorModel.cleaned(part, voice: .init(clean: true, sound: sound), main: main)
        let made = try XCTUnwrap(cleaned)
        XCTAssertTrue(made.lastPathComponent.hasSuffix("-sound1-\(sound.fingerprint)-on-\(stem)_1-\(try bytes(main)).wav"), made.lastPathComponent)
        var expected = try VoiceTone.read(part)
        VoiceSound.process(&expected, rate: 48000, sound: sound, tone: tone)
        let got = try VoiceTone.read(made)
        XCTAssertEqual(got.count, expected.count)
        XCTAssertLessThan(zip(got, expected).map { abs($0 - $1) }.max() ?? 1, 0.001, "the take's EQ, not none")
        var plain = try VoiceTone.read(part)
        VoiceSound.process(&plain, rate: 48000, sound: sound, tone: nil)
        XCTAssertGreaterThan(zip(got, plain).map { abs($0 - $1) }.max() ?? 0, 0.01, "without the take's tone there would be no EQ")
        // The take's own recording is named as before, and a part with no main falls back to its own name and tone.
        let ownMain = try await EditorModel.cleaned(main, voice: .init(clean: true, sound: sound), main: main)
        XCTAssertFalse(try XCTUnwrap(ownMain).lastPathComponent.contains("-on-"))
        XCTAssertFalse(EditorModel.voiceURL(for: part, bytes: 1, .init(clean: true, sound: sound), main: nil).lastPathComponent.contains("-on-"))
    }

    /// Only the voices made with other sounds for these recordings in this take go: never Clean's, the tone, another take's, or anything else.
    func testPruningRemovesOnlyOtherSoundsOfTheseRecordings() throws {
        let stem = SoundFixture.stem(dir), caches = EditorModel.caches
        let main = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000)), in: dir, name: stem + "_1.WAV")
        let part = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 / 2)), in: dir, name: stem + "_2.WAV")
        func bytes(_ url: URL) throws -> Int64 { Int64(try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)) }
        let m = "\(stem)_1-\(try bytes(main))", p = "\(stem)_2-\(try bytes(part))"
        let keep = Sound.builtIn[0], saved = Sound.builtIn[1]
        let names = [
            "\(m)-sound1-\(keep.fingerprint).wav", "\(m)-sound1-\(saved.fingerprint).wav", "\(m)-sound1-abc123.wav", "\(m)-sound1-def456.wav",
            "\(p)-sound1-\(keep.fingerprint)-on-\(m).wav", "\(p)-sound1-abc123-on-\(m).wav",
            "\(p)-sound1-abc123.wav", "\(p)-sound1-abc123-on-REC_9-10.wav", "\(m)-sound1-abc123-on-REC_9-10.wav",
            "\(m)-voice1.wav", "\(p)-voice1.wav", "\(m)-tone1.json", "\(m)-sound1-notes.txt", "\(stem)_3-5-sound1-abc123.wav",
        ]
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        for name in names { try Data().write(to: caches.appendingPathComponent(name)) }
        EditorModel.prune([main, part], main: main, keeping: [.init(clean: true, sound: keep), .init(clean: true, sound: saved), .init(clean: true, sound: nil)])
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: caches.path).filter { $0.hasPrefix(stem) })
        let gone: Set = ["\(m)-sound1-abc123.wav", "\(m)-sound1-def456.wav", "\(p)-sound1-abc123-on-\(m).wav"]
        XCTAssertEqual(left, Set(names).subtracting(gone))
    }

    /// A voice file an export is reading is kept when the sound changes, and goes once the export has let go.
    @MainActor func testPruningWaitsForARunningExport() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        await edit.pruning?.value
        let held = edit.media!.voiceFiles[0]
        XCTAssertTrue(FileManager.default.fileExists(atPath: held.path))
        let release = EditorModel.hold([held])
        edit.choose(sound: Sound.builtIn[1])
        try await edit.voiceReady()
        await edit.pruning?.value
        XCTAssertNotEqual(edit.media!.voiceFiles[0], held)
        XCTAssertTrue(FileManager.default.fileExists(atPath: held.path), "the export's file survives")
        release(); release()
        edit.pruneSounds()
        await edit.pruning?.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: held.path), "pruned once the export is done")
    }

    /// A take with no recording of its own names its parts like those recordings' own takes, so none are its to remove.
    func testPruningATakeWithNoRecordingOfItsOwnRemovesNothing() throws {
        let stem = SoundFixture.stem(dir)
        let part = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 / 2)), in: dir, name: stem + "_2.WAV")
        let name = "\(stem)_2-\(try Int64(XCTUnwrap(part.resourceValues(forKeys: [.fileSizeKey]).fileSize)))-sound1-abc123.wav"
        let file = EditorModel.caches.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: EditorModel.caches, withIntermediateDirectories: true)
        try Data().write(to: file)
        EditorModel.prune([part], main: nil, keeping: [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    /// Each slider let go makes a new voice; the ones for sounds the take no longer has go, when one is put in place and when the editor closes.
    @MainActor func testOldSoundsAreRemovedFromTheCaches() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        let stem = SoundFixture.stem(dir)
        func made() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: EditorModel.caches.path).filter { $0.hasPrefix(stem) && $0.contains("-sound1-") }.sorted()
        }
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        await edit.pruning?.value
        edit.dragSound { $0.strength = 0.5 }
        edit.endSound("Strength")
        try await edit.voiceReady()
        await edit.pruning?.value
        let now = try XCTUnwrap(edit.timeline.sound)
        XCTAssertEqual(try made(), [edit.media!.voiceFiles[0].lastPathComponent], "only the one in use")
        XCTAssertTrue(try made()[0].contains(now.fingerprint))
        let stray = edit.media!.voiceFiles[0].deletingLastPathComponent().appendingPathComponent(try made()[0].replacingOccurrences(of: now.fingerprint, with: "abc123"))
        try Data().write(to: stray)
        let take = dir.appendingPathComponent("\(stem)_1.WAV"), before = try Data(contentsOf: take)
        edit.close()
        await edit.pruning?.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: stray.path), "closing removes it")
        XCTAssertEqual(try made().count, 1, "the saved sound's voice stays")
        XCTAssertEqual(try Data(contentsOf: take), before, "the recording is never touched")
        XCTAssertEqual(try Edit.load(for: edit.take.movie).timeline?.sound, now)
    }

    /// With Voice off no sound can be picked, but the voice file keeps the take's sound, so a voice-only export sounds like the take.
    @MainActor func testVoiceOffMeansNoSoundAndOnBringsItBack() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        edit.toggleVoice()
        XCTAssertFalse(edit.timeline.voiceOn)
        XCTAssertFalse(edit.canSound)
        XCTAssertEqual(edit.timeline.sound, Sound.builtIn[0], "the take keeps its sound")
        XCTAssertEqual(edit.wantedVoice.sound, Sound.builtIn[0])
        let file = edit.media!.voiceFiles[0], made = try Data(contentsOf: file)
        try await edit.voiceReady()
        XCTAssertEqual(edit.media!.voiceFiles[0], file, "turning Voice off changes no voice file")
        XCTAssertEqual(try Data(contentsOf: file), made)
        XCTAssertTrue(file.lastPathComponent.contains(Sound.builtIn[0].fingerprint))
        edit.choose(sound: Sound.builtIn[2])
        XCTAssertEqual(edit.timeline.sound, Sound.builtIn[0], "no pick while Voice is off")
        edit.peekSound(true)
        XCTAssertFalse(edit.soundPeeking)
        XCTAssertFalse(edit.cleaning, "nothing is made")
        edit.toggleVoice()
        XCTAssertTrue(edit.canSound)
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.contains(Sound.builtIn[0].fingerprint))
        XCTAssertNil(edit.problem)
    }

    @MainActor func testPickingASoundTurnsCleanOnAndOffTurnsBothOff() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        XCTAssertTrue(edit.canSound)
        XCTAssertFalse(edit.timeline.clean)
        edit.choose(sound: Sound.builtIn[0])
        XCTAssertTrue(edit.timeline.clean); XCTAssertEqual(edit.timeline.sound, Sound.builtIn[0])
        XCTAssertEqual(edit.undoName, "Sound Bright and even")
        try await edit.voiceReady()
        edit.toggleClean()
        XCTAssertFalse(edit.timeline.clean); XCTAssertNil(edit.timeline.sound)
        XCTAssertEqual(edit.told, "Sound is off too. It needs Remove noise.")
        edit.undo()
        XCTAssertTrue(edit.timeline.clean); XCTAssertEqual(edit.timeline.sound, Sound.builtIn[0])
        try await edit.voiceReady()
        edit.choose(sound: nil)
        XCTAssertEqual(edit.undoName, "No Sound")
        XCTAssertTrue(edit.timeline.clean, "Clean stays on")
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-voice1.wav"))
    }

    @MainActor func testEveryRecordingGetsTheSound() async throws {
        let edit = try await SoundFixture.editor(in: dir, withAddedPart: true)
        defer { edit.close() }
        XCTAssertEqual(edit.media!.voiceFiles.count, 3, "the take, a part inserted and a part recorded after")
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        XCTAssertNil(edit.problem)
        let files = edit.media!.voiceFiles
        XCTAssertEqual(files.count, 3)
        XCTAssertTrue(files.allSatisfy { $0.lastPathComponent.contains("-sound1-") }, "\(files)")
        // Each is as long as its own recording, so the joins stay in sync.
        for file in files {
            let stem = file.lastPathComponent.components(separatedBy: "-").first!
            let original = dir.appendingPathComponent(stem + ".WAV")
            XCTAssertEqual(try AVAudioFile(forReading: file).length, try AVAudioFile(forReading: original).length, stem)
        }
        // What is exported is what plays.
        let (media, _) = try await EditorModel.opened(edit.take)
        XCTAssertEqual(Set(media.voiceFiles), Set(files))
    }

    @MainActor func testTheLastPickWins() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        var played: [String] = []
        let watch = edit.$media.sink { played += $0?.voiceFiles.map(\.lastPathComponent) ?? [] }
        defer { watch.cancel() }
        edit.choose(sound: Sound.builtIn[0]); edit.choose(sound: Sound.builtIn[2])
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.contains(Sound.builtIn[2].fingerprint))
        XCTAssertFalse(played.contains { $0.contains(Sound.builtIn[0].fingerprint) }, "the older pick never plays: \(played)")
        edit.choose(sound: Sound.builtIn[1]); edit.choose(sound: Sound.builtIn[2])
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.contains(Sound.builtIn[2].fingerprint), "back to the one in use")
    }

    @MainActor func testNoVoiceMeansNoSound() async throws {
        let edit = try await SoundFixture.editor(in: dir, wav: false)
        defer { edit.close() }
        XCTAssertFalse(edit.canSound)
        edit.choose(sound: Sound.builtIn[0])
        XCTAssertNil(edit.timeline.sound)
        XCTAssertNil(edit.undoName)
        XCTAssertFalse(edit.cleaning)
        edit.peekSound(true)
        XCTAssertFalse(edit.soundPeeking)
        XCTAssertNil(edit.problem)
    }

    @MainActor func testClosingWhileProcessingLeavesNoTempFiles() async throws {
        let edit = try await SoundFixture.editor(in: dir, withAddedPart: true)
        let caches = EditorModel.voiceURL(for: dir.appendingPathComponent("x.WAV"), bytes: 1, .init(clean: true, sound: nil)).deletingLastPathComponent()
        let temp = { Set((try? FileManager.default.contentsOfDirectory(atPath: caches.path)) ?? []).filter { UUID(uuidString: String($0.prefix(36))) != nil } }
        let before = temp()
        edit.choose(sound: Sound.builtIn[0])
        XCTAssertTrue(edit.cleaning)
        edit.close()
        try await edit.voiceReady()
        XCTAssertEqual(temp().subtracting(before), [])
        XCTAssertNil(edit.problem)
        let made = (try FileManager.default.contentsOfDirectory(atPath: caches.path)).filter { $0.hasPrefix(SoundFixture.stem(dir)) && $0.contains("-sound1-") }
        XCTAssertLessThan(made.count, 3, "it stops once the editor is closed")
    }

    @MainActor func testAPeekEndsWhenTheSoundGoesAway() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        let raw = SoundFixture.stem(dir) + "_1.WAV"
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        let sounded = edit.media!.voiceFiles[0]
        func peek() async throws {
            edit.peekSound(true)
            try await edit.voiceReady()
            XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-voice1.wav"))
            XCTAssertFalse(edit.ready)
        }

        // Undo of the pick while peeking: Clean was off before it, so the voice is as recorded.
        try await peek()
        edit.undo()
        XCTAssertNil(edit.timeline.sound); XCTAssertFalse(edit.timeline.clean)
        XCTAssertFalse(edit.soundPeeking)
        try await edit.voiceReady()
        XCTAssertEqual(edit.media!.voiceFiles[0].lastPathComponent, raw)
        XCTAssertTrue(edit.ready, "no key-up needed")

        // Redo: the sound, not the peek.
        edit.redo()
        try await edit.voiceReady()
        XCTAssertEqual(edit.media!.voiceFiles[0], sounded)
        XCTAssertTrue(edit.ready)

        // Clean off while peeking: both off, and the voice as recorded, not Clean's.
        try await peek()
        edit.toggleClean()
        XCTAssertFalse(edit.soundPeeking)
        try await edit.voiceReady()
        XCTAssertEqual(edit.media!.voiceFiles[0].lastPathComponent, raw)
        XCTAssertTrue(edit.ready)

        // No Sound while peeking: Clean stays, and so does its voice.
        edit.undo()
        try await edit.voiceReady()
        XCTAssertEqual(edit.media!.voiceFiles[0], sounded)
        try await peek()
        edit.choose(sound: nil)
        XCTAssertFalse(edit.soundPeeking)
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-voice1.wav"))
        XCTAssertTrue(edit.ready)
        edit.peekSound(false)  // the late key-up changes nothing
        XCTAssertFalse(edit.cleaning)
    }

    @MainActor func testAPartAddedWithASoundOnGetsItToo() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        let sound = Sound.builtIn[1]
        edit.choose(sound: sound)
        try await edit.voiceReady()
        // Inserted at 2 s, then recorded after the end: each shows in the open editor as it lands.
        let two = try await SoundFixture.take(2, in: dir)
        try await EditorModel.record(.init(take: edit.take, start: 2, kind: .insert), with: two, marks: [])
        await edit.landed(two.lastPathComponent, after: 6) {}
        let three = try await SoundFixture.take(3, in: dir)
        try await EditorModel.record(.init(take: edit.take, start: 0, kind: .more), with: three, marks: [])
        await edit.landed(three.lastPathComponent, after: 6) {}
        try await edit.voiceReady()
        XCTAssertNil(edit.problem)
        let files = edit.media!.voiceFiles
        XCTAssertEqual(files.count, 3)
        XCTAssertTrue(files.allSatisfy { $0.lastPathComponent.contains("-sound1-\(sound.fingerprint)") }, "\(files)")
        for file in files {
            let stem = file.lastPathComponent.components(separatedBy: "-").first!
            XCTAssertEqual(try AVAudioFile(forReading: file).length, try AVAudioFile(forReading: dir.appendingPathComponent(stem + ".WAV")).length, stem)
        }
        XCTAssertTrue(edit.ready)
    }

    @MainActor func testPeekingPlaysTheCleanVoiceAndADragIsMadeOnce() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.choose(sound: Sound.builtIn[0])
        try await edit.voiceReady()
        let sounded = edit.media!.voiceFiles[0]
        edit.peekSound(true)
        XCTAssertTrue(edit.soundPeeking)
        try await edit.voiceReady()
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.hasSuffix("-voice1.wav"))
        XCTAssertFalse(edit.ready, "no export while peeking")
        XCTAssertEqual(edit.timeline.sound, Sound.builtIn[0], "a peek is never saved")
        edit.peekSound(false)
        try await edit.voiceReady()
        XCTAssertEqual(edit.media!.voiceFiles[0], sounded)
        XCTAssertTrue(edit.ready)

        for v in stride(from: 0.0, through: 4, by: 0.5) {
            edit.dragSound { $0.adjust.presence = v }
            XCTAssertFalse(edit.cleaning, "nothing is made while dragging")
        }
        XCTAssertEqual(edit.timeline.sound?.adjust.presence, 4)
        edit.endSound("Presence")
        XCTAssertEqual(edit.undoName, "Presence")
        try await edit.voiceReady()
        XCTAssertNotEqual(edit.media!.voiceFiles[0], sounded)
        XCTAssertTrue(edit.media!.voiceFiles[0].lastPathComponent.contains(edit.timeline.sound!.fingerprint))
        edit.undo()
        XCTAssertEqual(edit.timeline.sound?.adjust.presence, 0)
        edit.dragSound { $0.strength = 0.5 }
        edit.endSound("Strength")
        edit.resetSound()
        XCTAssertEqual(edit.undoName, "Reset Sound")
        XCTAssertEqual(edit.timeline.sound, Sound.builtIn[0])
        try await edit.voiceReady()
        XCTAssertEqual(edit.media!.voiceFiles[0], sounded)
    }

    // MARK: The Sound tab

    /// Presets go to a folder in the test's own, and the Trash is a folder there too.
    private func ownPresets() -> () -> Void {
        let wasFolder = Sounds.folder, wasTrash = Sounds.trash, bin = dir.appendingPathComponent("Trash")
        Sounds.folder = dir.appendingPathComponent("Sounds")
        Sounds.trash = { file in
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: file, to: bin.appendingPathComponent(UUID().uuidString + file.lastPathComponent))
        }
        return { Sounds.folder = wasFolder; Sounds.trash = wasTrash }
    }

    @MainActor func testPresetsAndUndoDelete() async throws {
        let back = ownPresets()
        defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        XCTAssertEqual(edit.presets.map(\.name), ["Bright and even", "Lean", "Warm"], "None is not a preset")
        XCTAssertThrowsError(try edit.savePreset(named: "Mine"), "no sound to save")
        edit.choose(sound: Sound.builtIn[0])
        try edit.savePreset(named: "Mine")
        XCTAssertEqual(edit.presets.map(\.name), ["Bright and even", "Lean", "Warm", "Mine"])
        XCTAssertEqual(edit.presets.map(\.mine), [false, false, false, true])
        XCTAssertEqual(edit.presets[3].sound.target, Sound.builtIn[0].target)
        XCTAssertNil(edit.deletedPreset)
        try edit.deletePreset("Mine")
        XCTAssertEqual(edit.deletedPreset, "Mine")
        XCTAssertFalse(edit.presets.contains { $0.name == "Mine" })
        XCTAssertEqual(edit.timeline.sound?.target, Sound.builtIn[0].target)   // the take keeps its copy
        try edit.undoDelete()
        XCTAssertNil(edit.deletedPreset)
        XCTAssertTrue(edit.presets.contains { $0.name == "Mine" })
        XCTAssertThrowsError(try edit.undoDelete(), "only the last delete, once")
        XCTAssertThrowsError(try edit.renamePreset("Lean", to: "x"))
        XCTAssertThrowsError(try edit.deletePreset("Warm"))
        try edit.renamePreset("Mine", to: "Ours")
        XCTAssertEqual(edit.presets.map(\.name).last, "Ours")
        XCTAssertEqual(edit.timeline.sound?.name, "Bright and even", "a take on another preset keeps its name")
        // The open take on the renamed preset: only its name follows, as one undo step.
        let ours = try XCTUnwrap(edit.presets.last)
        edit.choose(sound: ours.sound)
        edit.dragSound { $0.adjust.air = 2 }
        edit.endSound("Air")
        let before = try XCTUnwrap(edit.timeline.sound)
        try edit.renamePreset("Ours", to: "Theirs")
        XCTAssertEqual(edit.timeline.sound?.name, "Theirs")
        var same = before; same.name = "Theirs"
        XCTAssertEqual(edit.timeline.sound, same, "the take keeps its values")
        XCTAssertEqual(edit.undoName, "Rename Sound")
        // Undo puts the old name back on the take while the file keeps the new one: the take still finds its preset by its target.
        edit.undo()
        XCTAssertEqual(edit.timeline.sound, before)
        XCTAssertEqual(edit.linkedPreset?.name, "Theirs", "the check stays on its tile")
        edit.putBack(\.adjust.air, "Air")
        XCTAssertEqual(edit.timeline.sound?.adjust.air, 0)
        edit.undo()
        edit.resetSound()
        XCTAssertEqual(edit.timeline.sound, edit.presets.first { $0.name == "Theirs" }?.sound, "Reset gives the preset's values and name")
        try edit.renamePreset("Theirs", to: "Ours")
        XCTAssertEqual(edit.timeline.sound?.name, "Ours")
        // Undo is only while the panel is open.
        try edit.deletePreset("Ours")
        edit.forgetDelete()
        XCTAssertNil(edit.deletedPreset)
        XCTAssertThrowsError(try edit.undoDelete())
    }

    /// Undo of a delete makes the preset the default again only when no other one was chosen since.
    @MainActor func testUndoOfADeleteKeepsANewerDefault() async throws {
        let back = ownDefaults()
        defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        _ = try Sounds.save(Sound.builtIn[0], named: "Mine")
        SoundDefaults.name = "Mine"
        try edit.deletePreset("Mine")
        XCTAssertNil(SoundDefaults.name)
        SoundDefaults.name = "Warm"
        try edit.undoDelete()
        XCTAssertEqual(SoundDefaults.name, "Warm", "the newer choice stays")
        SoundDefaults.name = "Mine"
        try edit.deletePreset("Mine")
        try edit.undoDelete()
        XCTAssertEqual(SoundDefaults.name, "Mine", "with none chosen since, it is the default again")
    }

    /// A name that is no preset any more links by the target; with no match, nothing is linked.
    @MainActor func testANameThatPointsNowhereLinksByItsTarget() async throws {
        let back = ownPresets()
        defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        var gone = Sound.builtIn[1]
        gone.name = "Gone"; gone.evenness = 0.9; gone.loudness = -19
        edit.choose(sound: gone)
        XCTAssertEqual(edit.linkedPreset?.name, "Lean")
        edit.putBack(\.loudness, "Loudness")
        XCTAssertEqual(edit.timeline.sound?.loudness, Sound.builtIn[1].loudness)
        edit.resetSound()
        XCTAssertEqual(edit.timeline.sound, Sound.builtIn[1])
        // The person's own come first when both have the target.
        try edit.savePreset(named: "Mine")
        gone.name = "Also gone"
        edit.choose(sound: gone)
        XCTAssertEqual(edit.linkedPreset?.name, "Mine")
        var lost = gone
        lost.target = lost.target.map { $0 + 1 }
        edit.choose(sound: lost)
        XCTAssertNil(edit.linkedPreset)
        edit.resetSound()
        XCTAssertEqual(edit.timeline.sound?.loudness, -14, "no preset: the plain values")
        XCTAssertEqual(edit.timeline.sound?.evenness, 0.9, "evenness is kept with no preset to take it from")
    }

    /// Reset and a double-click after the picked preset was renamed still find its own values.
    @MainActor func testResetAfterRenamingThePickedPreset() async throws {
        let back = ownPresets()
        defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        var mine = Sound.builtIn[1]
        mine.evenness = 0.6; mine.loudness = -17; mine.adjust.body = 1.5
        edit.choose(sound: mine)
        try edit.savePreset(named: "Mine")
        let saved = try XCTUnwrap(edit.presets.first { $0.name == "Mine" })
        edit.choose(sound: saved.sound)
        edit.dragSound { $0.evenness = 0.1; $0.loudness = -12; $0.adjust.body = -4 }
        edit.endSound("Drag")
        try edit.renamePreset("Mine", to: "Renamed")
        edit.putBack(\.loudness, "Loudness")
        XCTAssertEqual(edit.timeline.sound?.loudness, -17)
        edit.resetSound()
        XCTAssertEqual(edit.timeline.sound?.evenness, 0.6)
        XCTAssertEqual(edit.timeline.sound?.loudness, -17)
        XCTAssertEqual(edit.timeline.sound?.adjust.body, 1.5)
        XCTAssertEqual(edit.timeline.sound?.name, "Renamed")
    }

    /// The presets and their curves are read once and kept until a preset or the measured voice changes.
    @MainActor func testPresetsAreKeptUntilTheyChange() async throws {
        let back = ownPresets()
        defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        XCTAssertEqual(edit.presets.count, 3)
        // A file put in the folder behind the app's back is not read on every draw.
        try FileManager.default.createDirectory(at: Sounds.folder, withIntermediateDirectories: true)
        _ = try Sounds.save(Sound.builtIn[2], named: "Elsewhere")
        XCTAssertEqual(edit.presets.count, 3)
        edit.choose(sound: Sound.builtIn[0])
        edit.dragSound { $0.adjust.air = 1 }
        XCTAssertEqual(edit.presets.count, 3, "not during a drag either")
        edit.endSound("Air")
        try edit.savePreset(named: "Mine")
        XCTAssertEqual(edit.presets.map(\.name), ["Bright and even", "Lean", "Warm", "Elsewhere", "Mine"])
        XCTAssertEqual(edit.presets[0].curve, edit.curve(for: Sound.builtIn[0]))
        let flatShape = edit.presets[0].curve
        await edit.measureTone()
        let tone = try XCTUnwrap(edit.takeTone)
        XCTAssertEqual(edit.presets[0].curve, VoiceSound.eq(Sound.builtIn[0], tone: tone), "the curves follow the measured voice")
        XCTAssertNotEqual(edit.presets[0].curve, flatShape)
    }

    @MainActor func testOneSliderDragIsOneUndoStep() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.choose(sound: Sound.builtIn[0])
        for v in stride(from: 0.0, through: 4, by: 0.5) { edit.dragSound { $0.adjust.presence = v } }
        edit.endSound("Presence")
        edit.undo()
        XCTAssertEqual(edit.timeline.sound?.adjust.presence, 0)
    }

    @MainActor func testAPresetFromARecording() async throws {
        let back = ownPresets()
        defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        let short = try SoundFixture.wav(Array(SoundFixture.speechLike().prefix(48000 * 5)), in: dir, name: "Short one.wav")
        do {
            try await edit.addPreset(from: short)
            XCTFail("too little talking")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("30 seconds"), error.localizedDescription)
        }
        XCTAssertEqual(edit.presets.count, 3, "nothing saved")
        let long = try SoundFixture.wav(SoundFixture.speechLike(), in: dir, name: "A voice I like.wav")
        try await edit.addPreset(from: long)
        XCTAssertEqual(edit.presets.last?.name, "A voice I like")
        XCTAssertEqual(edit.timeline.sound?.name, "A voice I like", "it is used right away")
        XCTAssertTrue(edit.timeline.sound?.hasTone == true)
        XCTAssertTrue(edit.timeline.clean)
    }

    @MainActor func testACurveForEachTile() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        let bright = Sound.builtIn[0]
        // Before the take is measured: the target's own shape.
        XCTAssertEqual(edit.curve(for: bright), VoiceSound.eq(bright, tone: Array(repeating: 0, count: Sound.bands.count)))
        XCTAssertEqual(edit.curve(for: Sound()), Array(repeating: 0, count: Sound.bands.count))
        await edit.measureTone()
        let tone = try XCTUnwrap(edit.takeTone)
        XCTAssertEqual(edit.curve(for: bright), VoiceSound.eq(bright, tone: tone))
        XCTAssertNotEqual(edit.curve(for: bright), edit.curve(for: Sound.builtIn[2]))
    }

    @MainActor func testASliderPutBackAndThePresetsOwnValues() async throws {
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        edit.choose(sound: Sound.builtIn[0])
        edit.dragSound { $0.evenness = 0.2; $0.loudness = -18; $0.adjust.air = 3; $0.strength = 0.4 }
        edit.endSound("Drag")
        edit.putBack(\.evenness, "Evenness")
        XCTAssertEqual(edit.undoName, "Reset Evenness")
        XCTAssertEqual(edit.timeline.sound?.evenness, Sound.builtIn[0].evenness)
        edit.putBack(\.loudness, "Loudness")
        XCTAssertEqual(edit.timeline.sound?.loudness, -14)
        edit.putBack(\.adjust.air, "Air")
        XCTAssertEqual(edit.timeline.sound?.adjust.air, 0)
        edit.putBack(\.strength, "Strength")
        XCTAssertEqual(edit.timeline.sound?.strength, 1)
    }

    /// Opening Sound makes Clean's voice ahead, so a peek has it ready.
    @MainActor func testTheCleanVoiceIsMadeAheadForAPeek() async throws {
        let edit = try await SoundFixture.editor(in: dir, withAddedPart: true)
        defer { edit.close() }
        edit.choose(sound: Sound.builtIn[0])
        edit.prepareClean()
        try await edit.voiceReady()
        await edit.cleanPrepared()
        let clean = EditorModel.voiceFiles(edit.media!, .init(clean: true, sound: nil))
        XCTAssertEqual(clean.count, 3, "the take, a part inserted and a part recorded after")
        for file in clean { XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), file.lastPathComponent) }
        let made = try clean.map { try XCTUnwrap(FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }
        edit.peekSound(true)
        try await edit.voiceReady()
        XCTAssertTrue(EditorModel.same(edit.media!.voiceFiles, clean))
        XCTAssertEqual(try clean.map { try XCTUnwrap(FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }, made, "not made again")
        edit.peekSound(false)
    }

    /// The editor with Sound open fits at the smallest window and full size. With RECORDER_SHOTS set, pictures of it go there.
    @MainActor func testSoundPanelShots() async throws {
        _ = NSApplication.shared
        let back = ownPresets()
        defer { back() }
        let edit = try await SoundFixture.editor(in: dir)
        defer { edit.close() }
        let long = try SoundFixture.wav(SoundFixture.speechLike(), in: dir, name: "Like my favorite show.wav")
        try await edit.addPreset(from: long)
        edit.choose(sound: Sound.builtIn[0])
        edit.dragSound { $0.adjust.presence = 2; $0.adjust.box = -2; $0.strength = 0.8 }
        edit.endSound("Drag")
        await edit.measureTone()
        try await edit.voiceReady()
        let wasStore = SoundDefaults.store
        SoundDefaults.store = SoundFixture.scratchDefaults()
        defer { SoundFixture.dropScratchDefaults(); SoundDefaults.store = wasStore }
        edit.useForNewTakes = true
        let wasAdvanced = UserDefaults.standard.object(forKey: "soundAdvanced"), wasPanel = UserDefaults.standard.object(forKey: "editTab")
        defer {
            UserDefaults.standard.set(wasAdvanced, forKey: "soundAdvanced")
            UserDefaults.standard.set(wasPanel, forKey: "editTab")
        }
        let model = AppModel.shared
        let library = TakeLibrary(root: dir)
        for (size, name) in [(NSSize(width: 1512, height: 982), "sound-panel-1512"), (Fit.smallest, "sound-panel-800")] {
            for advanced in [false, true] {
                UserDefaults.standard.set(advanced, forKey: "soundAdvanced")
                UserDefaults.standard.set("sound", forKey: "editTab")
                let view = VStack(spacing: 1) {
                    HStack(spacing: 1) {
                        TakesList(model: model, library: library).frame(width: 240)
                        EditorView(model: model, edit: edit)
                    }
                    EditorBar(model: model, edit: edit)
                }
                .environment(\.fit, Fit.of(size))
                let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
                XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, "\(size)")
                XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, "\(size)")
                guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { continue }
                let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark).background(Color.black))
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(1.5))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name)\(advanced ? "-advanced" : "").png"))
            }
        }
    }
}

/// Samples built from a formula, the same as fixture.py, so Swift and Python measure the same thing.
enum SoundFixture {
    /// Where a take's movie would be in `dir`. Its edit file is read and written there; nothing else is needed.
    /// With `voice`, a mic file beside it (an empty stand-in: only that it is there matters); without, a take with no voice.
    static func takeOnDisk(in dir: URL, voice: Bool = true) throws -> URL {
        let movie = dir.appendingPathComponent("\(UUID().uuidString).mov")
        if voice { try Data().write(to: movie.deletingPathExtension().appendingPathExtension("WAV")) }
        return movie
    }

    /// 48 kHz, 40 s: tones at 150, 400, 1000, 3000 and 7000 Hz, on for 1.2 s and off for 0.4 s, over a quiet 60 Hz floor.
    static func signal() -> [Float] {
        let rate = 48000, tones: [(Double, Double)] = [(150, 0.2), (400, 0.3), (1000, 0.2), (3000, 0.08), (7000, 0.03)]
        return (0..<(rate * 40)).map { n in
            let t = Double(n) / Double(rate)
            var v = 0.001 * sin(2 * .pi * 60 * t)
            if n % Int(Double(rate) * 1.6) < Int(Double(rate) * 1.2) { for (f, a) in tones { v += a * sin(2 * .pi * f * t) } }
            return Float(v)
        }
    }

    /// 60 s of pink noise from a fixed formula, shaped like speech: phrases of 2.4 s with 0.6 s between, four syllables a second,
    /// phrases up to 4 dB apart, over a quiet room. With `hiss`, two 120 ms bursts of 6 to 9 kHz in each phrase stand in for "s" sounds,
    /// louder than the voice in that band but quieter overall, the way an "s" is. The bursts take turns at three levels, 3.5 dB apart.
    static func speechLike(hiss: Bool = false) -> [Float] { hiss ? hissy : plain }
    private static let plain = makeSpeech(hiss: false), hissy = makeSpeech(hiss: true)

    private static func makeSpeech(hiss: Bool) -> [Float] {
        let rate = 48000, n = rate * 60
        var seed: UInt32 = 0x9E37_79B9
        func white() -> Float {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            return Float(Double(seed) / Double(UInt32.max) * 2 - 1)
        }
        // Paul Kellet's pink filter.
        var b0: Float = 0, b1: Float = 0, b2: Float = 0
        var x = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let w = white()
            b0 = 0.99765 * b0 + w * 0.0990460; b1 = 0.96300 * b1 + w * 0.2965164; b2 = 0.57000 * b2 + w * 1.0526913
            let pink = (b0 + b1 + b2 + w * 0.1848) * 0.045
            let t = Double(i) / Double(rate), phrase = Int(t / 3), at = t - Double(phrase) * 3
            var voice = 0.0, s = 0.0
            if at < 2.4 {
                let syllable = 0.55 + 0.45 * pow(sin(.pi * 4 * at), 2)
                let level = pow(10, 4 * sin(Double(phrase) * 1.7) / 20)
                voice = syllable * level * min(1, at / 0.02, (2.4 - at) / 0.02)
                if hiss {
                    for (b, start) in [0.9, 1.9].enumerated() where at >= start && at < start + 0.12 {
                        let strength = [0.5, 0.75, 1.125][(phrase * 2 + b) % 3]
                        let e = pow(sin(.pi * (at - start) / 0.12), 2)
                        voice *= 1 - 0.7 * e
                        var sum = 0.0
                        for k in 0...30 { sum += sin(2 * .pi * (6000 + 100 * Double(k)) * t + 0.7 * Double(k * k)) }
                        s = e * level * strength * 0.08 * sum / sqrt(31.0 / 2)
                    }
                }
            }
            x[i] = pink * Float(voice) + Float(s) + white() * 0.0003
        }
        return x
    }

    /// Shifts for each band, in dB: a smooth wave, each within 5 dB of 0, neighbours within 2 dB, averaging 0 from 300 Hz to 3 kHz
    /// so a measured tone can hold it. It raises 5 to 10 kHz, so the "s" guard must let a real boost through.
    static let reachableShift: [Double] = {
        let wave = (0..<26).map { i -> Double in 3.5 * sin(2 * Double.pi * Double(i) / 12 + 4) }
        let mid = Sound.bands.indices.filter { Sound.bands[$0] >= 300 && Sound.bands[$0] <= 3000 }
        let mean = mid.map { wave[$0] }.reduce(0, +) / Double(mid.count)
        return wave.map { $0 - mean }
    }()

    /// A 32-bit float WAV of `x` at 48 kHz in `dir`.
    static func wav(_ x: [Float], in dir: URL, name: String = "in.wav") throws -> URL {
        let url = dir.appendingPathComponent(name)
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(x.count)))
        buffer.frameLength = AVAudioFrameCount(x.count)
        x.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
        do { let file = try AVAudioFile(forWriting: url, settings: format.settings); try file.write(from: buffer) }
        return url
    }

    /// Where the loudest sample within `within` of `at` is.
    static func loudestNear(_ x: [Float], _ at: Int, within: Int) -> Int {
        (max(0, at - within)...min(x.count - 1, at + within)).max { abs(x[$0]) < abs(x[$1]) }!
    }

    /// The true peak in dBFS, from 4x oversampling with a windowed sinc. Only near loud samples, where it can matter.
    static func truePeakDB(_ x: [Float]) -> Double {
        let reach = 24
        func kernel(_ d: Double) -> [Double] {
            (-reach + 1...reach).map { k in
                let u = Double(k) - d, sinc = u == 0 ? 1 : sin(.pi * u) / (.pi * u)
                return sinc * (0.5 + 0.5 * cos(.pi * u / Double(reach)))
            }
        }
        let phases = [0.25, 0.5, 0.75].map(kernel)
        var peak = Double(x.map { abs($0) }.max() ?? 0)
        for i in reach..<(x.count - reach) where max(abs(x[i]), abs(x[i + 1])) > Float(peak) * 0.5 {
            for p in phases {
                var v = 0.0
                for (j, c) in p.enumerated() { v += c * Double(x[i - reach + 1 + j]) }
                peak = max(peak, abs(v))
            }
        }
        return 20 * log10(max(peak, 1e-12))
    }

    /// The hissy voice through Bright and even with its own tone as the target: the same chain with no boost.
    static let hissBaseline: [Float] = {
        let x = speechLike(hiss: true), tone = VoiceTone.tone(x, rate: 48000)
        var s = Sound.builtIn[0]; s.target = tone ?? []
        var y = x; VoiceSound.process(&y, rate: 48000, sound: s, tone: tone)
        return y
    }()

    /// The 4 to 10 kHz band in the middle 40 ms of each "s" burst, in dB over the voice's loudness, in order.
    static func bursts(_ x: [Float]) -> [Double] {
        let band = hissBand(x), loudness = VoiceCleaner.loudness(x, 48000) ?? -70
        return (0..<20).flatMap { p in [0.9, 1.9].map { start in
            let from = Int((Double(p) * 3 + start + 0.04) * 48000)
            return level(band[from..<(from + 1920)]) - loudness
        } }
    }

    /// The 4 to 10 kHz band in the speech between the bursts (0.2 to 0.8 s into each phrase), in dB over the voice's loudness.
    static func airBetween(_ x: [Float]) -> Double {
        let band = hissBand(x)
        var sum: Float = 0, count = 0
        for p in 0..<20 {
            let slice = band[Int((Double(p) * 3 + 0.2) * 48000)..<Int((Double(p) * 3 + 0.8) * 48000)]
            sum += slice.reduce(0) { $0 + $1 * $1 }; count += slice.count
        }
        return 10 * log10(Double(sum) / Double(count)) - (VoiceCleaner.loudness(x, 48000) ?? -70)
    }

    private static func level(_ a: ArraySlice<Float>) -> Double {
        10 * log10(Double(a.reduce(0) { $0 + $1 * $1 }) / Double(a.count) + 1e-20)
    }

    /// How loud the "s" sounds are: the loudest 10 ms of the 4 to 10 kHz band, in dB over the voice's loudness.
    static func sibilance(_ x: [Float]) -> Double {
        let band = hissBand(x)
        var loudest: Float = 0
        for start in stride(from: 0, to: band.count - 480, by: 480) {
            let sum = band[start..<(start + 480)].reduce(0) { $0 + $1 * $1 }
            loudest = max(loudest, sqrt(sum / 480))
        }
        return 20 * log10(Double(max(loudest, 1e-9))) - (VoiceCleaner.loudness(x, 48000) ?? -70)
    }

    /// The 4 to 10 kHz band: two 4 kHz high-passes and two 10 kHz low-passes.
    private static func hissBand(_ x: [Float]) -> [Float] {
        let rate = 48000.0
        func biquad(_ low: Bool, _ f: Double) -> (Float) -> Float {
            let w = 2 * Double.pi * f / rate, c = cos(w), alpha = sin(w) / (2 * 0.7071)
            let a0 = 1 + alpha, a1 = -2 * c / a0, a2 = (1 - alpha) / a0
            let b = (low ? [(1 - c) / 2, 1 - c, (1 - c) / 2] : [(1 + c) / 2, -(1 + c), (1 + c) / 2]).map { $0 / a0 }
            var z1 = 0.0, z2 = 0.0
            return { s in
                let v = Double(s), y = b[0] * v + z1
                z1 = b[1] * v - a1 * y + z2
                z2 = b[2] * v - a2 * y
                return Float(y)
            }
        }
        let stages = [biquad(false, 4000), biquad(false, 4000), biquad(true, 10000), biquad(true, 10000)]
        return x.map { s in stages.reduce(s) { $1($0) } }
    }
}

// MARK: Takes for the editor

extension SoundFixture {
    /// What the takes made in `dir` are called, so their voices in caches can be found and cleared.
    static func stem(_ dir: URL) -> String { "S" + dir.lastPathComponent.prefix(8) }

    /// Settings for a test, kept in a file in the temporary folder (a suite named by a full path is that file),
    /// so nothing is ever left in ~/Library/Preferences.
    static let scratchSuite = FileManager.default.temporaryDirectory.appendingPathComponent("RecorderTests-Sound-\(ProcessInfo.processInfo.processIdentifier)").path

    static func scratchDefaults() -> UserDefaults {
        dropScratchDefaults()
        return UserDefaults(suiteName: scratchSuite)!
    }

    /// Empties the settings and removes their file.
    static func dropScratchDefaults() {
        for key in [SoundDefaults.key, SoundDefaults.clearKey, AddOnStore.notLostKey] { UserDefaults(suiteName: scratchSuite)?.removeObject(forKey: key) }
        try? FileManager.default.removeItem(atPath: scratchSuite + ".plist")
    }

    static func clearCaches(for dir: URL) {
        let caches = EditorModel.caches
        for name in (try? FileManager.default.contentsOfDirectory(atPath: caches.path)) ?? [] where name.hasPrefix(stem(dir)) {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent(name))
        }
    }

    /// A picture-only movie, one gray frame after another.
    static func movie(_ url: URL, seconds: Double) async throws {
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 96])
        let adapt = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 96])
        w.add(v)
        XCTAssertTrue(w.startWriting())
        w.startSession(atSourceTime: .zero)
        for i in 0..<Int(seconds * 30) {
            while !v.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adapt.pixelBufferPool), &out)
            let frame = try XCTUnwrap(out)
            CVPixelBufferLockBaseAddress(frame, [])
            memset(CVPixelBufferGetBaseAddress(frame), Int32(40 + i % 100), CVPixelBufferGetBytesPerRow(frame) * 96)
            CVPixelBufferUnlockBaseAddress(frame, [])
            XCTAssertTrue(adapt.append(frame, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
        }
        v.markAsFinished()
        await w.finishWriting()
        XCTAssertEqual(w.status, .completed, "\(String(describing: w.error))")
    }

    /// Recording `n` in `dir`: 6 s of picture, and with `wav` its own mic file, a little quieter for each `n` so each is measured on its own.
    static func take(_ n: Int, in dir: URL, wav: Bool = true) async throws -> URL {
        let movie = dir.appendingPathComponent("\(stem(dir))_\(n).mov")
        try await Self.movie(movie, seconds: 6)
        if wav { _ = try Self.wav(speechLike().prefix(48000 * 6).map { $0 * (1 - 0.15 * Float(n - 1)) }, in: dir, name: "\(stem(dir))_\(n).WAV") }
        return movie
    }

    /// A take of 6 s with its mic file, open in the editor. With `withAddedPart`, a part inserted at 2 s and one recorded after it,
    /// each with its own mic file. Without `wav`, picture only.
    @MainActor static func editor(in dir: URL, withAddedPart: Bool = false, wav: Bool = true) async throws -> EditorModel {
        _ = NSApplication.shared
        func take(_ n: Int) async throws -> URL { try await Self.take(n, in: dir, wav: wav) }
        let one = try await take(1)
        if withAddedPart {
            try await EditorModel.record(.init(take: await TakeLibrary.item(one), start: 0, kind: .more), with: try await take(2), marks: [])
            try await EditorModel.record(.init(take: await TakeLibrary.item(one), start: 2, kind: .insert), with: try await take(3), marks: [])
        }
        let edit = EditorModel(await TakeLibrary.item(one))
        for _ in 0..<300 where edit.media == nil { try await Task.sleep(for: .milliseconds(50)) }
        _ = try XCTUnwrap(edit.media)
        XCTAssertNil(edit.problem)
        return edit
    }
}
