@testable import Agents
import Assist
import AVFoundation
import SQLite3
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

/// Made-up videos with made-up sound, all written to files. Nothing is played.
final class ImportTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private struct Random: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 {
            s &+= 0x9E37_79B9_7F4A_7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// Bursts of noise, about as long as syllables. 48 kHz.
    private func talk(_ seconds: Double, seed: UInt64) -> [Float] {
        var r = Random(s: seed), out: [Float] = []
        while out.count < Int(seconds * 48000) {
            let n = Int.random(in: 2500...14000, using: &r), loud = Float.random(in: 0.05...0.5, using: &r), rest = Int.random(in: 500...9000, using: &r)
            for i in 0..<n { out.append(Float.random(in: -1...1, using: &r) * loud * sin(.pi * Float(i) / Float(n))) }
            out += [Float](repeating: 0, count: rest)
        }
        return Array(out.prefix(Int(seconds * 48000)))
    }

    /// As another mic hears it: quieter, duller, with hiss.
    private func heard(_ v: [Float], seed: UInt64) -> [Float] {
        var r = Random(s: seed), last: Float = 0
        return v.map { last += ($0 - last) * 0.4; return last * 0.3 + Float.random(in: -0.004...0.004, using: &r) }
    }

    /// One color a second: the color's red is 40 * second, so a frame says when it is.
    private func movie(_ name: String, _ width: Int, _ height: Int, green: UInt8, sound: [Float]?, seconds: Double, type: AVFileType = .mov, picture: [UInt8]? = nil) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let w = try AVAssetWriter(outputURL: url, fileType: type)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let adapt = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        v.expectsMediaDataInRealTime = true  // or it waits for the other track
        w.add(v)
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000])
        a.expectsMediaDataInRealTime = true
        if sound != nil { w.add(a) }
        XCTAssertTrue(w.startWriting())
        w.startSession(atSourceTime: .zero)
        var format: CMAudioFormatDescription?
        var basic = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                                mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &basic, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        for i in 0..<Int(seconds * 30) {
            while !v.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adapt.pixelBufferPool!, &out)
            CVPixelBufferLockBaseAddress(out!, [])
            let base = CVPixelBufferGetBaseAddress(out!)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(out!)
            let red = UInt8(min(255, 20 + i / 30 * 20))
            if let picture {
                for y in 0..<height { picture.withUnsafeBufferPointer { _ = memcpy(base + y * row, $0.baseAddress! + y * width * 4, width * 4) } }
            } else {
                for y in 0..<height { for x in 0..<width { let p = y * row + x * 4; base[p] = 0; base[p + 1] = green; base[p + 2] = red; base[p + 3] = 255 } }
            }
            CVPixelBufferUnlockBaseAddress(out!, [])
            XCTAssertTrue(adapt.append(out!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
            if let sound {
                let from = i * 1600, part = Array(sound[min(from, sound.count)..<min(from + 1600, sound.count)])
                guard !part.isEmpty else { continue }
                var block: CMBlockBuffer?, sample: CMSampleBuffer?
                CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: part.count * 4, blockAllocator: nil, customBlockSource: nil,
                                                   offsetToData: 0, dataLength: part.count * 4, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
                _ = part.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: $0.count) }
                CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: format!, sampleCount: part.count,
                                                                     presentationTimeStamp: CMTime(value: CMTimeValue(from), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sample)
                while !a.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
                XCTAssertTrue(a.append(sample!))
            }
        }
        v.markAsFinished()
        if sound != nil { a.markAsFinished() }
        await w.finishWriting()
        XCTAssertEqual(w.status, .completed, "\(String(describing: w.error))")
        return url
    }

    private func color(_ built: EditMedia.Built, at t: Double) async throws -> (red: Int, green: Int, size: CGSize) {
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        maker.appliesPreferredTrackTransform = true
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        let image = try await maker.image(at: EditMedia.time(t)).image
        var p = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Int(p[0]), Int(p[1]), CGSize(width: image.width, height: image.height))
    }

    func testLoudnessMatch() throws {
        let all = talk(40, seed: 7)
        func level(_ v: [Float]) -> [Float] { stride(from: 0, to: v.count - 47, by: 48).map { i in (v[i..<i + 48].reduce(0) { $0 + $1 * $1 } / 48).squareRoot() } }
        let a = level(Array(all[(48 * 5000)..<(48 * 25000)])), b = level(heard(all, seed: 8))
        XCTAssertEqual(try XCTUnwrap(LineUp.offset(a, b)), 5, accuracy: 0.003)
        XCTAssertEqual(try XCTUnwrap(LineUp.offset(b, a)), -5, accuracy: 0.003)
        // They only share a part.
        let late = level(heard(Array(all[(48 * 18000)...]), seed: 9))
        XCTAssertEqual(try XCTUnwrap(LineUp.offset(a, late)), -13, accuracy: 0.003)
        for seed in 20..<30 { XCTAssertNil(LineUp.offset(a, level(heard(talk(40, seed: UInt64(seed)), seed: 3)))) }
        XCTAssertNil(LineUp.offset(a, [Float](repeating: 0, count: 30000)))
        XCTAssertNil(LineUp.offset([], a))
    }

    func testImport() async throws {
        let sound = talk(4, seed: 1)
        let source = try await movie("DJI_20261203093206_0001_D.MP4", 640, 360, green: 200, sound: sound, seconds: 4, type: .mp4)
        let before = try Data(contentsOf: source)
        let root = dir.appendingPathComponent("root"), folder = Package.url("Talk", in: root).appendingPathComponent("media")
        let made = try await Importer.bring(source, into: folder)
        XCTAssertEqual(try Data(contentsOf: source), before)
        XCTAssertEqual(made.lastPathComponent, "REC_20261203_093206.mov")
        let (takes, _) = await TakeLibrary.scan(root)
        let take = try XCTUnwrap(takes.first)
        XCTAssertEqual(takes.count, 1)
        XCTAssertEqual(take.title, "DJI_20261203093206_0001_D")
        XCTAssertEqual(take.project, "Talk")
        XCTAssertEqual(take.length, 4, accuracy: 0.1)
        XCTAssertEqual([take.width, take.height], [640, 360])
        XCTAssertNotNil(take.wav)
        XCTAssertEqual(try TakeStore.read(made).media?.count, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: Package.of(made)!.appendingPathComponent("cache").path).filter { $0.hasPrefix("import") }, [])
        // The WAV is in step with the picture's own sound.
        let same = try await LineUp.loudness(of: take.wav!), own = try await LineUp.loudness(of: source)
        XCTAssertEqual(try XCTUnwrap(LineUp.offset(same, own)), 0, accuracy: 0.003)
        // Again, and a .mov, and one with no sound. Nothing is replaced.
        let again = try await Importer.bring(source, into: folder)
        XCTAssertNotEqual(again, made)
        let quiet = try await movie("plain.mov", 320, 240, green: 9, sound: nil, seconds: 1)
        let third = try await Importer.bring(quiet, into: folder)
        XCTAssertNil(EditMedia.wav(of: third))
        XCTAssertEqual(try Data(contentsOf: third), try Data(contentsOf: quiet))
        let (media, _) = try await EditorModel.opened(await TakeLibrary.item(third))
        XCTAssertFalse(media.hasVoice)
        // Not a video.
        let bad = dir.appendingPathComponent("bad.mp4")
        try Data("hello".utf8).write(to: bad)
        do { _ = try await Importer.bring(bad, into: folder); XCTFail("It should refuse") } catch {}
        let count = await TakeLibrary.scan(root).0.count
        XCTAssertEqual(count, 3)
        XCTAssertEqual(Set(Importer.videos(in: [dir.appendingPathComponent("root"), quiet])).count, 4)
    }

    func testReplacePicture() async throws {
        let all = talk(12, seed: 4), folder = Package.url("P", in: dir).appendingPathComponent("media")
        // The take is 10 seconds. The camera filmed from 2 seconds in to 8.5, bigger, with its own clock.
        let host = try await movie("host.mov", 320, 180, green: 0, sound: Array(all[..<480_000]), seconds: 10)
        let other = try await movie("cam.mp4", 640, 360, green: 200, sound: heard(Array(all[96_000..<408_000]), seed: 5), seconds: 6.5, type: .mp4)
        let movie = try await Importer.bring(host, into: folder)
        let part = try await Importer.bring(other, into: folder, partOf: movie.deletingPathExtension().lastPathComponent)
        let one = try await LineUp.loudness(of: EditMedia.wav(of: movie)!), two = try await LineUp.loudness(of: other)
        let offset = try XCTUnwrap(LineUp.offset(one, two))
        XCTAssertEqual(offset, -2, accuracy: 0.003)

        var edit = try Edit.load(for: movie), t = Timeline()
        _ = t.addCut(4, 5, why: "Cut", in: 10)
        edit.timeline = t
        edit.step("Replace Picture")
        t.pictures = [movie.lastPathComponent: [.init(file: part.lastPathComponent, offset: offset)]]
        edit.timeline = t
        try edit.save(for: movie)
        let (takes, _) = await TakeLibrary.scan(dir)
        let take = try XCTUnwrap(takes.first { $0.movie.lastPathComponent == movie.lastPathComponent })
        XCTAssertEqual(take.parts, [part.lastPathComponent])
        XCTAssertEqual(take.needs, [part.lastPathComponent])

        let (media, saved) = try await EditorModel.opened(take)
        XCTAssertEqual(saved, t)
        XCTAssertEqual(media.frameSize(t), CGSize(width: 640, height: 360))
        XCTAssertEqual(media.length, 10, accuracy: 0.1)
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: true)
        XCTAssertEqual(built.asset.duration.seconds, 9, accuracy: 0.1)
        let camera = try await EditMedia.open(movie: part, wav: nil)
        var shape = Timeline()
        shape.frame = .wide  // drawn the same way
        let alone = try camera.build(shape, pieces: camera.pieces(shape), picture: true, voice: false)
        // Before it, during it, after the cut, and after it.
        for (at, theirs, own) in [(1.5, 0.0, true), (3.5, 1.5, false), (5.5, 4.5, false), (8.5, 0, true)] {
            let c = try await color(built, at: at)
            XCTAssertEqual(c.size, CGSize(width: 640, height: 360), "\(at)")
            XCTAssertEqual(c.green > 100, !own, "\(at): \(c)")
            if !own {
                let there = try await color(alone, at: theirs).red
                XCTAssertEqual(c.red, there, accuracy: 4, "\(at)")
            }
        }
        // The raw package plays the same.
        let raw = media.raw(t, name: "x", title: "x", words: nil)
        XCTAssertEqual(raw.videos.count, 2)
        XCTAssertEqual(raw.parts.map(\.video), [movie, part, part, movie].map(\.lastPathComponent))
        XCTAssertEqual(raw.parts.map { $0.videoShift ?? 0 }, [0, offset, offset, 0])
        XCTAssertTrue(raw.parts.allSatisfy { $0.audio == movie.deletingPathExtension().lastPathComponent + ".WAV" && $0.audioShift == nil })
        XCTAssertEqual(raw.parts.reduce(0) { $0 + $1.end - $1.start }, 9, accuracy: 0.1)
        let doc = try XMLDocument(xmlString: raw.fcpxml())
        XCTAssertEqual(try doc.nodes(forXPath: "//spine/asset-clip[2]/@start").first?.stringValue, "0s")
        // With the camera's sound.
        t.pictures?[movie.lastPathComponent]?[0].sound = true
        let loud = try media.build(t, pieces: media.pieces(t), picture: true, voice: true)
        let session = try XCTUnwrap(AVAssetExportSession(asset: loud.asset, presetName: AVAssetExportPresetAppleM4A))
        session.outputURL = dir.appendingPathComponent("out.m4a")
        session.outputFileType = .m4a
        await session.export()
        XCTAssertEqual(session.status, .completed)
        let out = try await LineUp.loudness(of: session.outputURL!)
        XCTAssertEqual(try XCTUnwrap(LineUp.offset(Array(one[..<4000]), out)), 0, accuracy: 0.005)
        // The whole thing is the old picture again.
        let plain = try media.build(Timeline(), pieces: media.pieces(Timeline()), picture: true, voice: false)
        let c = try await color(plain, at: 4)
        XCTAssertEqual(c.size, CGSize(width: 320, height: 180))
        XCTAssertNil(plain.video)
        // It survives saving, and undo takes it away.
        XCTAssertEqual(try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t)), t)
        XCTAssertEqual(edit.undo(), "Replace Picture")
        XCTAssertNil(edit.timeline?.pictures)
        XCTAssertEqual(edit.files, [part.lastPathComponent])
    }

    func testFootage() throws {
        let home = dir.appendingPathComponent("home"), volumes = dir.appendingPathComponent("vols"), fm = FileManager.default
        for p in ["inbox/a1", "thumbs"] { try fm.createDirectory(at: home.appendingPathComponent(p), withIntermediateDirectories: true) }
        try Data("library_volume_name = \"Lib\"\narchive_volume_name = \"Arc\"\n[cameras.sd]\nlabel = \"Osmo\"\n[cameras.x]\nlabel = \"X\"\n".utf8).write(to: home.appendingPathComponent("config.toml"))
        try Data(#"{"id":"a1","name":"DJI_1.MP4","duration":12.5,"captured_at":"2026-12-03T09:32:06","device":"sd","pulled_at":"2026-12-03T18:05:28"}"#.utf8).write(to: home.appendingPathComponent("inbox/a1/clip.json"))
        try Data().write(to: home.appendingPathComponent("inbox/a1/DJI_1.MP4"))
        try Data().write(to: home.appendingPathComponent("thumbs/a1.jpg"))
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(home.appendingPathComponent("library.db").path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, """
            CREATE TABLE clips (id TEXT, rel_path TEXT, volume_uuid TEXT, size INTEGER, duration REAL, captured_at TEXT, device TEXT, original_name TEXT, source_path TEXT, imported_at TEXT, status TEXT, location TEXT);
            INSERT INTO clips VALUES ('b','2026/b.MP4','',1,3,'2026-12-04T10:00:00','x','b.MP4','','2026-12-04T11:00:00','inbox','library');
            INSERT INTO clips VALUES ('c','2026/c.MP4','',1,3,'2026-11-04T10:00:00','zz','c.MP4','','2026-12-04T11:00:00','archive','archive');
            """, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        var clips = FootageLibrary.clips(in: home, volumes: volumes)
        XCTAssertEqual(clips.map(\.id), ["b", "a1", "c"])
        XCTAssertEqual(clips.map(\.camera), ["X", "Osmo", "zz"])
        XCTAssertEqual(clips.map(\.drive), ["Lib", nil, "Arc"])
        XCTAssertEqual(clips.map { $0.file != nil }, [false, true, false])
        XCTAssertNotNil(clips[1].picture)
        try fm.createDirectory(at: volumes.appendingPathComponent("Lib/Footage Library/2026"), withIntermediateDirectories: true)
        try Data().write(to: volumes.appendingPathComponent("Lib/Footage Library/2026/b.MP4"))
        clips = FootageLibrary.clips(in: home, volumes: volumes)
        XCTAssertNotNil(clips[0].file)
        XCTAssertEqual(FootageLibrary.clips(in: dir.appendingPathComponent("none"), volumes: volumes), [])
    }

    /// Footage hears about a take that is new, gone, moved or renamed, and about nothing else.
    @MainActor func testWhenFootageIsToldOfTakes() {
        let root = URL(fileURLWithPath: "/r")
        func take(_ name: String, title: String = "", in project: String = "Inbox", cuts: Int = 0) -> TakeItem {
            TakeItem(name: name, movie: root.appendingPathComponent("\(project).ftc/media/\(name).mov"), wav: nil, project: nil, title: title, date: Date(),
                     length: 1, bytes: 1, width: 0, height: 0, marks: [], cuts: cuts, stars: 0)
        }
        func key(_ takes: [TakeItem], live: String? = nil) -> [String] { AppModel.listKey(takes, root: root, live: live) }
        let before = key([take("a"), take("b")])
        XCTAssertEqual(before, key([take("b"), take("a", cuts: 3)]))
        XCTAssertEqual(before, key([take("a"), take("b"), take("c")], live: "c"))  // still recording
        XCTAssertNotEqual(before, key([take("a"), take("b"), take("c")]))
        XCTAssertNotEqual(before, key([take("a")]))
        XCTAssertNotEqual(before, key([take("a", title: "Named"), take("b")]))
        XCTAssertNotEqual(before, key([take("a", in: "Course"), take("b")]))
        // A take of this app's own is never offered as a new clip or as a camera's file.
        func clip(_ take: String?) -> FootageClip {
            .init(id: "1", name: "x.mov", filmed: nil, imported: Date(), length: 1, camera: "", file: root, drive: nil, picture: nil, take: take)
        }
        XCTAssertEqual(AppModel.fresh([clip("x"), clip(nil)], since: .distantPast).count, 1)
    }

    /// Footage's own list, as `footage clips --json` prints it.
    func testFootageList() throws {
        let json = #"""
            {"schema":"footage.clips/1","clips":[
             {"id":"b","name":"b.MP4","take":null,"where":"library","drive":"Lib","file":null,"captured_at":"2026-12-04T10:00:00","imported_at":"2026-12-04T11:00:00","duration":3,"device":"x","camera":"X","thumbnail":"/t/b.jpg","preview":"/p/b.mp4","later":1},
             {"id":"a","name":"REC_1.mov","take":"REC_1","where":"inbox","drive":null,"file":"/i/REC_1.mov","captured_at":null,"imported_at":null,"duration":null,"device":null,"camera":null,"thumbnail":null,"preview":null},
             {"id":"n","name":"notes.txt","take":null,"file":null,"drive":null}]}
            """#
        let clips = try XCTUnwrap(FootageLibrary.listed(Data(json.utf8)))
        XCTAssertEqual(clips.map(\.id), ["b", "a"])
        XCTAssertEqual(clips[0].preview?.path, "/p/b.mp4")
        XCTAssertNil(clips[0].file)
        XCTAssertEqual(clips[0].drive, "Lib")
        XCTAssertEqual(clips[0].camera, "X")
        XCTAssertEqual(clips[0].length, 3)
        XCTAssertNotNil(clips[0].filmed)
        XCTAssertEqual(clips[1].take, "REC_1")
        XCTAssertEqual(clips[1].file?.path, "/i/REC_1.mov")
        XCTAssertNil(clips[1].preview)
        // A list from a Footage this app does not know, or no list at all: the caller reads the files instead.
        XCTAssertNil(FootageLibrary.listed(Data(#"{"schema":"footage.clips/2","clips":[]}"#.utf8)))
        XCTAssertNil(FootageLibrary.listed(Data("Usage: footage".utf8)))
        // With no Footage installed, the files are read.
        XCTAssertEqual(FootageLibrary.clips(tool: URL(fileURLWithPath: "/nonexistent/footage")).count, FootageLibrary.clips(in: FootageLibrary.home).count)
    }

    /// The sheet, from picking a file to the new picture, and back.
    @MainActor func testLineUpSheet() async throws {
        _ = NSApplication.shared
        let all = talk(10, seed: 14), folder = Package.url("Q", in: dir).appendingPathComponent("media")
        let host = try await movie("host.mov", 320, 180, green: 30, sound: all, seconds: 10)
        let other = try await movie("cam.mov", 640, 360, green: 200, sound: heard(Array(all[96_000...]), seed: 5), seconds: 8)
        let wrong = try await movie("wrong.mov", 320, 180, green: 90, sound: talk(8, seed: 77), seconds: 8)
        let movie = try await Importer.bring(host, into: folder)
        let edit = EditorModel(await TakeLibrary.item(movie))
        XCTAssertTrue(edit.player.isMuted)
        let line = LineUpModel(edit)
        func settle() async throws { for _ in 0..<200 where line.step == .listening || line.step == .copying { try await Task.sleep(for: .milliseconds(100)) } }
        line.use(wrong)
        try await settle()
        guard case let .failed(why) = line.step else { return XCTFail("\(line.step)") }
        XCTAssertTrue(why.hasPrefix("No match"), why)
        line.use(other)
        try await settle()
        XCTAssertEqual(line.step, .found)
        XCTAssertTrue(line.summary.contains("2.00 seconds after"), line.summary)
        line.move(3)
        try await Task.sleep(for: .seconds(1))
        XCTAssertNotNil(line.mine)
        XCTAssertNotNil(line.theirs)
        if let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] {
            for (name, view) in [("lineup", AnyView(LineUpSheet(model: .shared, line: line))), ("lineup-pick", AnyView(LineUpSheet(model: .shared, line: LineUpModel(edit)))), ("footage", AnyView(FootageSheet(model: .shared)))] {
                let host = NSHostingView(rootView: view.preferredColorScheme(.dark).background(Color.black).environment(\.colorScheme, .dark))
                host.frame = NSRect(origin: .zero, size: host.fittingSize)
                let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                try await Task.sleep(for: .seconds(1))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("sheet-\(name).png"))
            }
        }
        var done = false
        line.confirm { done = true }
        try await settle()
        XCTAssertTrue(done, "\(line.step)")
        let p = try XCTUnwrap(edit.timeline.pictures?[movie.lastPathComponent]?.first)
        XCTAssertEqual(p.offset, -2 + 0.1, accuracy: 0.005)
        XCTAssertFalse(edit.cameraSound)
        edit.toggleCameraSound()
        XCTAssertTrue(edit.cameraSound)
        XCTAssertEqual(try Edit.load(for: movie).timeline, edit.timeline)
        XCTAssertEqual(edit.frameSize, CGSize(width: 640, height: 360))
        edit.undo()
        XCTAssertEqual(edit.undo(), "Replace Picture")
        XCTAssertEqual(edit.frameSize, CGSize(width: 320, height: 180))
        edit.redo()
        XCTAssertNotNil(edit.timeline.pictures)
        edit.originalPicture()
        XCTAssertNil(edit.timeline.pictures)
        let shown = await TakeLibrary.scan(dir).0
        XCTAssertEqual(shown.first { $0.movie.lastPathComponent == p.file }?.partOf, movie.deletingPathExtension().lastPathComponent)
        edit.close()
    }

    /// An AI program asks for an import, and for a camera file to be attached.
    @MainActor func testAgentFiles() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared
        model.library.use(dir)
        defer { model.closeEditor(); model.lineUp = nil; model.importing = nil; UserDefaults.standard.removeObject(forKey: "recordingsFolder") }
        try Package.create(Package.url("Q", in: dir))
        for _ in 0..<50 where !model.library.projects.contains("Q") { try await Task.sleep(for: .milliseconds(100)) }
        let all = talk(10, seed: 14)
        let host = try await movie("host.mov", 320, 180, green: 30, sound: all, seconds: 10), cam = try await movie("cam.mov", 640, 360, green: 200, sound: heard(Array(all[96_000...]), seed: 5), seconds: 8)
        let wrong = try await movie("wrong.mov", 320, 180, green: 90, sound: talk(8, seed: 77), seconds: 8)
        let originals = try [host, cam].map { try Data(contentsOf: $0) }
        func ask(_ what: AgentRequest.What, _ url: URL, take: String? = nil, project: String? = nil, cut: Bool = false) async -> AgentAnswer {
            await model.answer(.init(from: "Claude", what: what, until: Date(), project: project, take: take, path: url.path), mayRecord: false, mayCut: cut)
        }
        let none = await ask(.bring, dir.appendingPathComponent("none.mov"), project: "Q"), nowhere = await ask(.bring, host, project: "Nope")
        XCTAssertFalse(none.ok)
        XCTAssertTrue(!nowhere.ok && nowhere.message.contains("Nope"))
        let brought = await ask(.bring, host, project: "Q")
        XCTAssertTrue(brought.ok, brought.message)
        XCTAssertNil(model.edit, "The editor isn't opened under the person")
        let id = try XCTUnwrap(brought.take)
        XCTAssertTrue(id.hasPrefix("Q/"), id)

        let bad = await ask(.attach, wrong, take: id, cut: true)
        XCTAssertTrue(!bad.ok && bad.message.hasPrefix("No match"), bad.message)
        XCTAssertNil(model.lineUp)
        // Editing directly is off: the person has to say yes.
        let waits = await ask(.attach, cam, take: id)
        XCTAssertTrue(waits.ok, waits.message)
        XCTAssertEqual(waits.applied, false)
        XCTAssertEqual(waits.pieces?.map(\.match), ["sure"])
        XCTAssertEqual(waits.pieces?.first?.cameraStart ?? -1, 0, accuracy: 0.05)
        XCTAssertEqual(model.lineUp?.step, .found)
        XCTAssertNil(model.edit?.timeline.pictures)
        let busy = await ask(.attach, cam, take: id)
        XCTAssertFalse(busy.ok)
        model.lineUp = nil
        let done = await ask(.attach, cam, take: id, cut: true)
        XCTAssertEqual(done.applied, true, done.message)
        XCTAssertNil(model.lineUp)
        XCTAssertNotNil(model.edit?.timeline.pictures)
        XCTAssertEqual(model.edit?.undo(), "Replace Picture")
        XCTAssertEqual(try [host, cam].map { try Data(contentsOf: $0) }, originals)

        // One that wasn't found, or not surely, is never put in by itself.
        func part(_ offset: Double?, _ sure: Bool) -> LineUpModel.Part { .init(id: 0, host: host, start: 1, end: 5, range: 1...5, offset: offset, sure: sure) }
        XCTAssertEqual(AppModel.pieces([part(2, true), part(2, false), part(nil, false)]).map(\.match), ["sure", "check", "none"])
    }

    /// The take was paused twice. The camera kept running.
    @MainActor func testPauses() async throws {
        _ = NSApplication.shared
        let all = talk(26, seed: 31), folder = Package.url("Q", in: dir).appendingPathComponent("media")
        func cut(_ a: Double, _ b: Double) -> [Float] { Array(all[Int(a * 48000)..<Int(b * 48000)]) }
        // 0 to 5 is 1 to 6 in the camera's video, 5 to 8 is 9 to 12, and 8 to 14 is 19 to 25.
        let host = try await movie("host.mov", 320, 180, green: 30, sound: cut(1, 6) + cut(9, 12) + cut(19, 25), seconds: 14)
        let cam = try await movie("cam.mov", 640, 360, green: 200, sound: heard(all, seed: 5), seconds: 26)
        let movie = try await Importer.bring(host, into: folder)
        try TakeStore.update(movie) { $0.recording?.segments = [(0.0, 5.0), (5, 8), (8, 14)].map { .init(start: $0.0, end: $0.1, firstLine: nil, lastLine: nil) } }
        XCTAssertEqual(Take.load(for: movie)?.segments.count, 3)
        let edit = EditorModel(await TakeLibrary.item(movie)), line = LineUpModel(edit)
        func settle() async throws { for _ in 0..<300 where line.step == .listening || line.step == .copying { try await Task.sleep(for: .milliseconds(100)) } }
        line.use(cam)
        try await settle()
        XCTAssertEqual(line.step, .found)
        XCTAssertEqual(line.parts.count, 3)
        for (p, wanted) in zip(line.parts, [1.0, 4, 11]) { XCTAssertEqual(p.offset ?? -1, wanted, accuracy: 0.01, "\(p)") }
        line.pick(2)
        line.move(3)
        XCTAssertEqual(line.parts.map(\.nudge), [0, 0, 3])
        line.together = true
        line.move(-3)
        XCTAssertEqual(line.parts.map(\.nudge), [-3, -3, 0])
        line.move(3)
        XCTAssertEqual(line.parts.map(\.nudge), [0, 0, 3])
        if let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] {
            try await Task.sleep(for: .seconds(1))
            let host = NSHostingView(rootView: LineUpSheet(model: .shared, line: line).preferredColorScheme(.dark).background(Color.black).environment(\.colorScheme, .dark))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("sheet-pauses.png"))
        }
        // As 1.9 did it, with one place for all of it. Again, with the same file: nothing is copied.
        let own = try await Importer.bring(cam, into: folder, partOf: movie.deletingPathExtension().lastPathComponent)
        try await edit.replacePicture(with: own, at: [.init(host: movie.lastPathComponent, offset: 11, start: nil, end: nil)], sound: false, from: "cam")
        let wrong = await TakeLibrary.item(movie)
        XCTAssertEqual(wrong.misfit?.file, own.lastPathComponent)
        line.use(own, called: "cam")
        try await settle()
        line.pick(2)
        line.move(3)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).count
        line.confirm {}
        try await settle()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, files)
        let right = await TakeLibrary.item(movie)
        XCTAssertNil(right.misfit)
        let t = edit.timeline, pictures = try XCTUnwrap(t.pictures?[movie.lastPathComponent]), media = try XCTUnwrap(edit.media)
        XCTAssertEqual(pictures.map { $0.start ?? -1 }, [-1, 5, 8])
        XCTAssertEqual(pictures.map { $0.end ?? -1 }, [5, 8, -1])
        XCTAssertEqual(pictures[2].offset, 11.1, accuracy: 0.01)
        let shots = media.shots(t, of: media, in: .init(start: 0, end: 14))
        XCTAssertEqual(shots.map { ($0.shift).rounded() }, [1, 4, 11])
        XCTAssertEqual(shots.map(\.range.start), [0, 5, 8])
        // Each second of the camera's video has its own color.
        let camera = try await EditMedia.open(movie: cam, wav: nil), alone = try camera.build(Timeline(), pieces: camera.pieces(Timeline()), picture: true, voice: false)
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: true)
        XCTAssertEqual(built.asset.duration.seconds, 14, accuracy: 0.1)
        for (at, theirs) in [(0.5, 1.5), (4.5, 5.5), (5.5, 9.5), (7.5, 11.5)] {
            let a = try await color(built, at: at), b = try await color(alone, at: theirs)
            XCTAssertGreaterThan(a.green, 100)
            XCTAssertEqual(a.red, b.red, accuracy: 4, "\(at)")
        }
        // Nothing more is needed from the camera. Without the middle part, it is.
        var saved = Edit(timeline: t)
        saved.waiting = [.init(file: movie.lastPathComponent, length: 14)]
        XCTAssertEqual(saved.missing(movie.lastPathComponent), [])
        saved.timeline?.pictures?[movie.lastPathComponent]?.remove(at: 1)
        XCTAssertEqual(saved.missing(movie.lastPathComponent).count, 1)
        XCTAssertEqual(edit.undo(), "Replace Picture")
        XCTAssertEqual(edit.timeline.pictures?[movie.lastPathComponent]?.count, 1)
        edit.close()
    }

    /// The words to get right reach the editor's words, change with the list, and leave the saved transcript and the cuts alone.
    @MainActor func testWordsToGetRightInTheEditor() async throws {
        _ = NSApplication.shared
        let suite = "words-" + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!, before = WordsToGetRight.home
        WordsToGetRight.home = defaults
        defer { WordsToGetRight.home = before; defaults.removePersistentDomain(forName: suite) }
        let source = try await movie("talk.mov", 320, 180, green: 30, sound: talk(9, seed: 5), seconds: 9)
        let take = try await Importer.bring(source, into: Package.url("W", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        let raw = RepeatsTests.words("ask cloth about fishing today / and then cloth again")
        Transcript.save(raw, for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        WordsToGetRight.save([.init(word: "Claude", alsoHeard: "cloth")])
        let edit = EditorModel(await TakeLibrary.item(take))
        defer { edit.close() }
        for _ in 0..<100 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(edit.said.map(\.text), ["ask", "Claude", "about", "fishing", "today", "and", "then", "Claude", "again"])
        XCTAssertEqual(edit.said.count, raw.count)
        // A cut made on the corrected words is a time, and stays on the same words when the list changes.
        edit.cut([1..<2], why: "Words")
        let cutTimes = edit.timeline.cuts.map { [$0.start, $0.end] }
        XCTAssertTrue(edit.timeline.isCut(edit.said[1]))
        WordsToGetRight.save([.init(word: "Claude", alsoHeard: "cloth"), .init(word: "phishing", alsoHeard: "fishing")])
        XCTAssertEqual(edit.said.map(\.text), ["ask", "Claude", "about", "phishing", "today", "and", "then", "Claude", "again"])
        XCTAssertEqual(edit.timeline.cuts.map { [$0.start, $0.end] }, cutTimes)
        XCTAssertEqual(edit.said.map(\.text).indices.filter { edit.timeline.isCut(edit.said[$0]) }, [1])
        WordsToGetRight.save([])
        XCTAssertEqual(edit.said.map(\.text), raw.map(\.text), "With nothing listed it is as heard")
        XCTAssertEqual(Transcript.saved(for: wav), raw, "The saved transcript is never rewritten")
    }

    /// The editor gives its transcript to the pauses: ticks in a silence don't break it up (ARI-622).
    @MainActor func testPausesUseTheWordsInTheEditor() async throws {
        _ = NSApplication.shared
        // Speech, four seconds with faint ticks closer together than a lone click may be, then speech.
        var sound = [Float](repeating: 0, count: 9 * 48000)
        for i in sound.indices where i < 3 * 48000 || i >= 7 * 48000 { sound[i] = 0.4 * sin(Float(i) * 0.03) }
        for tick in stride(from: 3.4, to: 6.7, by: 0.12) { for i in 0..<960 { sound[Int(tick * 48000) + i] = 0.06 * sin(Float(i) * 0.1) } }
        let source = try await movie("ticks.mov", 320, 180, green: 30, sound: sound, seconds: 9)
        let take = try await Importer.bring(source, into: Package.url("P", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        let starts: [Double] = [0, 0.5, 1, 1.5, 2, 2.5, 7, 7.5, 8, 8.5]
        let words = starts.map { Word(text: "a", start: $0, end: $0 + 0.5) }
        Transcript.save(words, for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let edit = EditorModel(await TakeLibrary.item(take))
        defer { edit.close() }
        for _ in 0..<100 { if case .ready = edit.words, !edit.peaks.isEmpty { break }; try await Task.sleep(for: .milliseconds(100)) }
        let found = edit.pauses(.init(atLeast: 0.3, leave: 0.2))
        XCTAssertEqual(found.count, 1, "\(found)")
        XCTAssertEqual(found.first?.length ?? 0, 3.8, accuracy: 0.1)
    }

    @MainActor func testRepeatsInTheEditor() async throws {
        _ = NSApplication.shared
        let source = try await movie("talk.mov", 320, 180, green: 30, sound: talk(9, seed: 3), seconds: 9)
        let take = try await Importer.bring(source, into: Package.url("T", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        Transcript.save(RepeatsTests.words("The first rule is sleep. / The first rule is to sleep more. / Then go outside."), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let edit = EditorModel(await TakeLibrary.item(take))
        for _ in 0..<100 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(edit.cutRepeats(.init()), 1)
        XCTAssertEqual(edit.cutRepeats(.init()), 0, "it is cut already")
        XCTAssertEqual(edit.count(.repeats), 1)
        let cut = try XCTUnwrap(edit.items(.repeats).first?.cut), id = cut.id
        XCTAssertTrue(cut.on)
        XCTAssertEqual(try Edit.load(for: take).timeline, edit.timeline)
        edit.show(.repeats)
        if let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] {
            let host = NSHostingView(rootView: ItemsPanel(model: .shared, edit: edit).preferredColorScheme(.dark).environment(\.colorScheme, .dark))
            host.frame = NSRect(x: 0, y: 0, width: 300, height: 420)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("items-repeats.png"))
        }
        XCTAssertTrue(edit.player.isMuted)
        edit.play(try XCTUnwrap(cut.hint?.keep))
        XCTAssertTrue(edit.playing)
        for _ in 0..<60 where edit.playing { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(edit.playing)
        let kept = try XCTUnwrap(cut.hint?.keep)
        edit.keepInstead(id)
        XCTAssertEqual(edit.items(.repeats).first?.cut?.start, kept.start)
        XCTAssertEqual(edit.undo(), "Keep This One")
        edit.dontCut([id])
        XCTAssertEqual(edit.count(.repeats), 0)
        XCTAssertEqual(edit.undo(), "Don't Cut")
        XCTAssertEqual(edit.count(.repeats), 1)
        XCTAssertEqual(edit.undo(), "Cut Repeats")
        XCTAssertEqual(edit.timeline.cuts, [])
        edit.close()
    }

    @MainActor func testCleanUpInTheEditor() async throws {
        _ = NSApplication.shared
        let source = try await movie("clean.mov", 320, 180, green: 30, sound: talk(12, seed: 4), seconds: 12)
        let take = try await Importer.bring(source, into: Package.url("T", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        let before = try Data(contentsOf: take)
        Transcript.save(RepeatsTests.words("The first rule is sleep. / The first rule is to sleep more. / Is this camera on? / My dog is loud. / Then go outside."), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let edit = EditorModel(await TakeLibrary.item(take)), cleaner = edit.cleaner
        for _ in 0..<100 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(100)) }
        var answers = Cleaner.Source(ask: { _, q in q.contains("camera on") || q.contains("about the speaker's dog") && q.contains("My dog") }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.connected = { nil }
        answers.log = dir.appendingPathComponent("clean-up.log")
        func run(_ wish: String, _ with: CleanUpWith = .mac) async throws {
            cleaner.start(wish, uses: .both(with), for: edit, answers)
            for _ in 0..<600 where cleaner.done != nil { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertNil(cleaner.done)
        }
        let clean = edit.timeline
        var interrupted = answers
        interrupted.log = dir.appendingPathComponent("interrupted.log")
        interrupted.gateway = { _, _, _ in nil }
        interrupted.chatgpt = { _ in { _, _, _ in try await Task.sleep(for: .seconds(10)); return Data() } }
        cleaner.start("", uses: .both(.chatgpt), for: edit, interrupted)
        try await Task.sleep(for: .milliseconds(80))
        cleaner.stop()
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: interrupted.log.path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(try String(contentsOf: interrupted.log, encoding: .utf8).contains("Stopped before applying cuts."))
        XCTAssertEqual(edit.timeline, clean)
        try await run("")
        XCTAssertEqual(edit.count(.repeats), 1)
        XCTAssertEqual(edit.items(.slips).count, 1, "the filming")
        XCTAssertTrue(edit.timeline.cuts.allSatisfy(\.on), "a clean up cuts")
        XCTAssertTrue(cleaner.note.hasPrefix("Cut 1 repeat"), cleaner.note)
        XCTAssertEqual(try Edit.load(for: take).timeline, edit.timeline)
        edit.show(.slips)
        if let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] {
            let host = NSHostingView(rootView: ItemsPanel(model: .shared, edit: edit).preferredColorScheme(.dark).environment(\.colorScheme, .dark))
            host.frame = NSRect(x: 0, y: 0, width: 300, height: 640)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("items-cuts.png"))
            edit.show(.pauses)
            try await Task.sleep(for: .seconds(1))
            let second = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: second)
            try second.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("items-pauses.png"))
            edit.show(.slips)
        }
        XCTAssertEqual(edit.undo(), "Clean Up")
        XCTAssertEqual(edit.timeline, clean, "one undo takes back all of it")
        // Only what was asked for.
        try await run("cut everything about my dog")
        XCTAssertEqual(edit.timeline.cuts.count, 1)
        XCTAssertEqual(edit.undo(), "Clean Up")
        // Fillers, with another strength from what was read already.
        answers.run = { _ in { _, text, _ in text.contains("0:The") ? Data(#"{"fillers":[{"first":0,"last":0,"reason":"a","level":1},{"first":2,"last":2,"reason":"b","level":3}]}"#.utf8) : Data() } }
        let picks = UserDefaults(suiteName: "finds-" + UUID().uuidString)!
        picks.set("plan", forKey: "cleanUpWith")
        answers.defaults = picks
        for (strength, count) in [(Fillers.Strength.light, 1), (.tight, 2)] {
            picks.set(strength.rawValue, forKey: "fillerStrength")
            edit.lookAgain(.fillers, answers)
            for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
            let found = edit.found(.fillers).filter { ["a", "b"].contains($0.hint?.reason) }
            XCTAssertEqual(found.count, count, edit.finder.note)
            XCTAssertFalse(edit.timeline.cuts.contains { $0.on && ["a", "b"].contains($0.hint?.reason) }, "finding cuts nothing")
            edit.accept(found.map(\.id))
            XCTAssertEqual(edit.undo(), "Cut")
        }
        while edit.undo() != nil {}
        edit.dontCut(edit.found(.fillers).map(\.id))
        XCTAssertEqual(edit.timeline.withoutNo, clean)
        // Claude, without a key and without the internet: it says so, and what was there stays.
        try await run("", .claude)
        XCTAssertTrue(cleaner.note.contains("Settings, AI, Connections"), cleaner.note)
        answers.key = { "k" }
        try await run("", .claude)
        XCTAssertEqual(cleaner.note, "offline")
        XCTAssertEqual(edit.timeline.withoutNo, clean)
        // Without Apple's model, it still finds what it can.
        answers.problem = { "No AI here." }
        try await run("")
        XCTAssertEqual(edit.count(.repeats), 1)
        XCTAssertTrue(cleaner.note.contains("No AI here."))
        XCTAssertEqual(try Data(contentsOf: take), before)
        edit.close()
    }

    /// What was said twice in the three ways that were missed, cut through Clean Up with a made-up ChatGPT.
    @MainActor func testSaidTwiceInTheEditor() async throws {
        _ = NSApplication.shared
        let source = try await movie("twice.mov", 320, 180, green: 30, sound: talk(30, seed: 5), seconds: 30)
        let take = try await Importer.bring(source, into: Package.url("T2", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        let text = "The third thing is tools get tricked. And the third thing is just tools doing what they think they should. / So the main thing I want people to know and then there's the main thing people need to know today is practice. / Just making another another mess."
        Transcript.save(RepeatsTests.words(text), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let edit = EditorModel(await TakeLibrary.item(take)), cleaner = edit.cleaner
        for _ in 0..<100 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(100)) }
        let said = edit.said, plain = said.map { $0.text.lowercased().filter { $0.isLetter || $0 == "'" } }
        func at(_ phrase: String, after: Int = 0) -> Int { let p = phrase.split(separator: " ").map(String.init); return (after..<plain.count).first { i in i + p.count <= plain.count && Array(plain[i..<i + p.count]) == p }! }
        let a = at("the third thing is tools"), a2 = at("and the third thing"), aEnd = at("they should") + 1
        let b = at("so the main thing"), b2 = at("the main thing people"), bEnd = at("is practice") + 1
        let c = at("another another"), cEnd = at("mess")
        func one(_ f: Int, _ l: Int, _ kf: Int, _ kl: Int, _ why: String) -> String { #"{"first":\#(f),"last":\#(l),"keepFirst":\#(kf),"keepLast":\#(kl),"kind":"retake","confidence":"sure","reason":"\#(why)"}"# }
        let proposed = [one(a, a2 - 1, a2, aEnd, "Rephrased restart"), one(b, b2 - 1, b2, bEnd, "Restart in a long run"), one(c, c, c + 1, cEnd, "Said twice")]
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.connected = { nil }
        answers.log = dir.appendingPathComponent("said-twice.log")
        answers.info = { _, _ in ("gpt-x", "high") }
        answers.chatgpt = { _ in { system, text, _ in
            if system.contains("checking cuts") { return Data(#"{"checks":["#.utf8) + Data((0..<3).map { #"{"number":\#($0),"verdict":"keep","first":-1,"last":-1}"# }.joined(separator: ",").utf8) + Data("]}".utf8) }
            if system.contains("experienced video editor, cutting") { return Data(("{\"retakes\":[" + proposed.joined(separator: ",") + "]}").utf8) }
            return Data(system.contains("You find filler") ? #"{"fillers":[]}"#.utf8 : #"{"cuts":[]}"#.utf8)
        } }
        cleaner.start("", uses: .both(.chatgpt), for: edit, answers)
        for _ in 0..<200 where cleaner.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNil(cleaner.done)
        XCTAssertTrue(cleaner.note.contains("Read by ChatGPT (gpt-x, high)."), cleaner.note)
        let t = edit.timeline
        for i in [a, a + 3, b, b + 4, c] { XCTAssertTrue(t.isCut(said[i]), "word \(i) \(said[i].text) is cut") }
        for i in [a2, aEnd, b2, bEnd, c + 1, cEnd] { XCTAssertFalse(t.isCut(said[i]), "word \(i) \(said[i].text) stays") }
        XCTAssertTrue(t.cuts.filter(\.on).contains { $0.hint?.reason == "Rephrased restart" && $0.hint?.keep != nil })
        let log = try String(contentsOf: answers.log, encoding: .utf8)
        XCTAssertTrue(log.contains("Clean Up") && log.contains("model: gpt-x, effort: high") && log.contains("Rephrased restart | The third thing is tools get tricked."), log)
        XCTAssertFalse(log.contains("/Users"))
        // The same through Check again on Repeats, and with Apple's AI left out: only the rules.
        while edit.undo() != nil {}
        let picks = UserDefaults(suiteName: "finds-" + UUID().uuidString)!
        picks.set("chatgpt", forKey: "cleanUpWith")
        answers.defaults = picks
        edit.lookAgain(.repeats, answers)
        for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(edit.timeline.isCut(said[b]), "finding cuts nothing")
        XCTAssertTrue(edit.found(.repeats).contains { $0.start <= said[b].start && $0.end >= said[b].end }, edit.finder.note)
        XCTAssertTrue(edit.finder.note.hasPrefix("Found "), edit.finder.note)
        edit.accept(edit.found(.repeats).map(\.id))
        XCTAssertTrue(edit.timeline.isCut(said[b]))
        XCTAssertEqual(edit.finds?.ai, edit.fingerprint)
        while edit.undo() != nil {}
        picks.set("mac", forKey: "cleanUpWith")
        edit.lookAgain(.repeats, answers)
        for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(edit.found(.repeats).contains { $0.start <= said[b].start && $0.end >= said[b].end }, "the rules alone miss the rephrased one")
        XCTAssertTrue((try String(contentsOf: answers.log, encoding: .utf8)).contains("Check again"))
        edit.close()
    }

    /// Each page's AI reads its own part, an Ollama that isn't open stops the run, and an old pick of Apple's AI sends nothing by itself.
    @MainActor func testPagesAndConsent() async throws {
        _ = NSApplication.shared
        let source = try await movie("pages.mov", 320, 180, green: 30, sound: talk(30, seed: 6), seconds: 30)
        let take = try await Importer.bring(source, into: Package.url("T9", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        Transcript.save(RepeatsTests.words("Most people think you need a big camera. / Most people think you need an expensive camera. / Um, and that is the whole story of my day."), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let calls = Calls()
        func answer(_ who: String) -> (String?) -> ClaudeCode.Run {
            { _ in { system, _, _ in
                if system.contains("experienced video editor, cutting") { calls.add(who + " retakes"); return Data(#"{"retakes":[]}"#.utf8) }
                if system.contains("checking cuts") { calls.add(who + " checks"); return Data(#"{"checks":[]}"#.utf8) }
                if system.contains("You find filler") { calls.add(who + " fillers"); return Data(#"{"fillers":[]}"#.utf8) }
                calls.add(who + " general")
                return Data(#"{"cuts":[]}"#.utf8)
            } }
        }
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.log = dir.appendingPathComponent("pages.log")
        answers.run = answer("plan")
        answers.ollama = answer("ollama")
        answers.info = { e, f in e == .ollama ? (f == .fillers ? "llama3" : "qwen", nil) : ("opus", "high") }
        let picks = UserDefaults(suiteName: "pages-" + UUID().uuidString)!
        picks.set("plan", forKey: AIRoute.engineKey(.cleanUp))
        picks.set("ollama", forKey: AIRoute.engineKey(.fillers))
        answers.defaults = picks
        answers.connected = { [.plan, .ollama] }
        let edit = EditorModel(await TakeLibrary.item(take)), cleaner = edit.cleaner
        edit.mayFind = { false }
        for _ in 0..<100 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(100)) }
        func run() async throws {
            cleaner.start("", for: edit, answers)
            for _ in 0..<200 where cleaner.done != nil { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertNil(cleaner.done)
        }
        // Clean up's AI reads the slips, Fillers and repeats' reads the fillers and what was said twice.
        try await run()
        XCTAssertEqual(calls["plan general"], 1, cleaner.note)
        XCTAssertEqual(calls["plan fillers"] + calls["plan retakes"], 0, "fillers and retakes never reach Claude")
        XCTAssertGreaterThan(calls["ollama fillers"], 0)
        XCTAssertGreaterThan(calls["ollama retakes"], 0)
        XCTAssertEqual(calls["ollama general"], 0)
        XCTAssertTrue(cleaner.note.contains("Read by Claude (opus, high) and Ollama (llama3)."), cleaner.note)
        XCTAssertTrue(try String(contentsOf: answers.log, encoding: .utf8).contains("fillers and repeats: Ollama (llama3)"), "the fillers page's own Ollama model")
        while edit.undo() != nil {}
        // Fillers and repeats off: only Clean up's AI read, and only it is named.
        picks.set(false, forKey: CleanUpKinds.fillersKey)
        picks.set(false, forKey: CleanUpKinds.repeatsKey)
        let logged = try String(contentsOf: answers.log, encoding: .utf8).count
        try await run()
        XCTAssertTrue(cleaner.note.contains("Read by Claude (opus, high)."), cleaner.note)
        XCTAssertFalse(cleaner.note.contains("Ollama"), "Ollama didn't read: " + cleaner.note)
        XCTAssertFalse(String(try String(contentsOf: answers.log, encoding: .utf8).dropFirst(logged)).contains("fillers and repeats:"))
        while edit.undo() != nil {}
        // Only pauses: no AI read, so none is named.
        picks.set(false, forKey: CleanUpKinds.slipsKey)
        try await run()
        XCTAssertFalse(cleaner.note.contains("Read by"), cleaner.note)
        while edit.undo() != nil {}
        for key in [CleanUpKinds.fillersKey, CleanUpKinds.repeatsKey, CleanUpKinds.slipsKey] { picks.removeObject(forKey: key) }
        // Ollama picked and not open: nothing runs, and nothing goes to Claude in its place.
        let closed = UserDefaults(suiteName: "pages-" + UUID().uuidString)!
        closed.set("ollama", forKey: AIRoute.defaultKey)
        answers.defaults = closed
        answers.connected = { [.plan] }
        let before = calls["plan general"]
        try await run()
        XCTAssertTrue(cleaner.note.hasPrefix("Ollama isn't open"), cleaner.note)
        XCTAssertEqual(calls["plan general"], before)
        // Apple's AI picked before there were pages, Claude signed in: a find by itself sends nothing.
        let apple = UserDefaults(suiteName: "pages-" + UUID().uuidString)!
        apple.set("mac", forKey: "cleanUpWith")
        answers.defaults = apple
        answers.connected = { [.plan] }
        let sent = calls["plan general"] + calls["plan retakes"]
        edit.mayFind = { true }
        edit.finderSource = answers
        edit.autoFind()
        try await Task.sleep(for: .milliseconds(100))
        for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(calls["plan general"] + calls["plan retakes"], sent, "nothing was sent by itself")
        XCTAssertFalse(edit.found(.repeats).isEmpty, "the rules still find the plain repeat")
        XCTAssertNil(edit.finds?.ai, "Apple's AI read in place of Claude, so a click still asks Claude")
        edit.close()
    }

    /// A find by itself where only one page's AI may read: the other part is left for a click, and nothing is marked as read.
    @MainActor func testPartialFindLeavesTheRestForAClick() async throws {
        _ = NSApplication.shared
        let source = try await movie("partial.mov", 320, 180, green: 30, sound: talk(30, seed: 7), seconds: 30)
        let take = try await Importer.bring(source, into: Package.url("T10", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        Transcript.save(RepeatsTests.words("Most people think you need a big camera. / Most people think you need an expensive camera. / Um, and that is the whole story of my day."), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let calls = Calls()
        func answer(_ who: String) -> (String?) -> ClaudeCode.Run {
            { _ in { system, _, _ in
                if system.contains("experienced video editor, cutting") { calls.add(who + " retakes"); return Data(#"{"retakes":[]}"#.utf8) }
                if system.contains("checking cuts") { return Data(#"{"checks":[]}"#.utf8) }
                if system.contains("You find filler") { calls.add(who + " fillers"); return Data(#"{"fillers":[]}"#.utf8) }
                calls.add(who + " general")
                return Data(#"{"cuts":[]}"#.utf8)
            } }
        }
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.log = dir.appendingPathComponent("partial.log")
        answers.run = answer("plan")
        answers.ollama = answer("ollama")
        // Clean up falls to the Claude plan by order, never picked; Fillers and repeats is Ollama, picked.
        let picks = UserDefaults(suiteName: "partial-" + UUID().uuidString)!
        picks.set("ollama", forKey: AIRoute.engineKey(.fillers))
        answers.defaults = picks
        answers.connected = { [.plan, .ollama] }
        let edit = EditorModel(await TakeLibrary.item(take)), cleaner = edit.cleaner
        edit.mayFind = { true }
        edit.finderSource = answers
        for _ in 0..<100 where !(edit.said.count > 0 && !edit.peaks.isEmpty) { try await Task.sleep(for: .milliseconds(100)) }
        edit.autoFind()
        try await Task.sleep(for: .milliseconds(100))
        for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(calls["plan general"] + calls["plan retakes"], 0, "Claude was never picked or used")
        XCTAssertGreaterThan(calls["ollama retakes"], 0)
        XCTAssertNil(edit.finds?.ai, "Clean up's part was not read, so it is not marked as read")
        XCTAssertFalse(edit.found(.slips).isEmpty && edit.found(.repeats).isEmpty, "the rules' finds stay")
        // Clean up with only Fillers on doesn't count as using Clean up's AI.
        for kind in ["Repeats", "Slips", "Pauses"] { picks.set(false, forKey: "cleanUp\(kind)") }
        cleaner.start("", for: edit, answers)
        for _ in 0..<200 where cleaner.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(Cleaner.mayReadByItself(.plan, .cleanUp, answers), "Claude read nothing, so it isn't used yet")
        // Before the first check, nothing that wasn't picked is guessed, and nothing is marked as read.
        let unknown = UserDefaults(suiteName: "partial-" + UUID().uuidString)!
        answers.defaults = unknown
        answers.connected = { nil }
        XCTAssertNil(Cleaner.autoEngine(.cleanUp, answers), "not checked and not picked: wait")
        unknown.set("plan", forKey: AIRoute.defaultKey)
        XCTAssertEqual(Cleaner.autoEngine(.cleanUp, answers), .plan, "a pick runs before the check")
        edit.close()
    }

    final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var n: [String: Int] = [:]
        func add(_ what: String) { lock.withLock { n[what, default: 0] += 1 } }
        subscript(_ what: String) -> Int { lock.withLock { n[what] ?? 0 } }
    }

    /// Finds that run by themselves, and are kept with the take, and are not asked twice.
    @MainActor func testFindsByThemselves() async throws {
        _ = NSApplication.shared
        let source = try await movie("finds.mov", 320, 180, green: 30, sound: talk(30, seed: 5), seconds: 30)
        let take = try await Importer.bring(source, into: Package.url("T3", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        let text = "Most people think you need a big camera. / Most people think you need an expensive camera. / Um, and that is the whole story of my day."
        Transcript.save(RepeatsTests.words(text), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let picks = UserDefaults(suiteName: "finds-" + UUID().uuidString)!
        picks.set("chatgpt", forKey: "cleanUpWith")
        let calls = Calls()
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.connected = { nil }
        answers.log = dir.appendingPathComponent("finds.log")
        answers.defaults = picks
        answers.chatgpt = { _ in { system, _, _ in
            if system.contains("experienced video editor, cutting") { calls.add("retakes"); return Data(#"{"retakes":[]}"#.utf8) }
            calls.add("other")
            return Data(system.contains("You find filler") ? #"{"fillers":[]}"#.utf8 : #"{"cuts":[]}"#.utf8)
        } }
        func open() async throws -> EditorModel {
            let edit = EditorModel(await TakeLibrary.item(take))
            edit.mayFind = { true }
            edit.finderSource = answers
            for _ in 0..<100 where !(edit.said.count > 0 && !edit.peaks.isEmpty) { try await Task.sleep(for: .milliseconds(100)) }
            return edit
        }
        func settle(_ edit: EditorModel) async throws {
            try await Task.sleep(for: .milliseconds(100))
            for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        }
        // The switch is off: a model that sends text asks nothing, and the rules still find.
        picks.set(false, forKey: "findRepeatsAuto")
        var edit = try await open()
        edit.autoFind()
        try await settle(edit)
        XCTAssertEqual(calls["retakes"], 0)
        XCTAssertNotNil(edit.finds?.local)
        XCTAssertNil(edit.finds?.ai)
        XCTAssertFalse(edit.found(.repeats).isEmpty, "the rules found the plain repeat")
        let fillers = edit.found(.fillers).count
        XCTAssertGreaterThan(fillers, 0)
        // On: it asks once, quietly, and cuts nothing.
        picks.set(true, forKey: "findRepeatsAuto")
        edit.autoFind()
        try await settle(edit)
        XCTAssertEqual(calls["retakes"], 1)
        XCTAssertEqual(edit.finds?.ai, edit.fingerprint)
        XCTAssertEqual(edit.found(.fillers).count, fillers, "the AI's answer leaves the fillers in the list")
        XCTAssertEqual(edit.finds?.by, "ChatGPT plan")
        XCTAssertFalse(edit.timeline.cuts.contains(where: \.on))
        XCTAssertFalse(edit.canUndo, "finding is not a step")
        XCTAssertNil(edit.finder.note.nilIfEmpty, "it stays quiet")
        let kept = edit.found(.repeats).map { [$0.start, $0.end] }
        XCTAssertFalse(kept.isEmpty)
        XCTAssertEqual(edit.left(.repeats), kept.count)
        edit.autoFind()
        try await settle(edit)
        XCTAssertEqual(calls["retakes"], 1, "not asked twice")
        edit.close()
        // Kept with the take.
        XCTAssertEqual(try Edit.load(for: take).finds?.ai, edit.fingerprint)
        edit = try await open()
        XCTAssertEqual(edit.found(.repeats).map { [$0.start, $0.end] }, kept)
        edit.autoFind()
        try await settle(edit)
        XCTAssertEqual(calls["retakes"], 1, "not asked again when the take is opened")
        // Clean up uses what was found, and cuts all of it.
        let cleaner = edit.cleaner
        cleaner.start("", uses: .both(.chatgpt), for: edit, answers)
        for _ in 0..<200 where cleaner.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(calls["retakes"], 1, "Clean up reused it")
        XCTAssertTrue(edit.found(.repeats).isEmpty)
        XCTAssertEqual(edit.cutOnes(.repeats).map { [$0.start, $0.end] }, kept)
        XCTAssertEqual(edit.undo(), "Clean Up")
        XCTAssertEqual(edit.found(.repeats).map { [$0.start, $0.end] }, kept, "one undo gives the finds back")
        // Put back: what was found goes back to the list.
        edit.accept([edit.found(.repeats)[0].id])
        let id = try XCTUnwrap(edit.cutOnes(.repeats).first).id
        edit.putBack([id])
        XCTAssertEqual(edit.found(.repeats).count, kept.count)
        // A pause is cut one at a time, and put back by Undo.
        edit.cutPause(.init(places: [.recording(.init(start: 20, end: 21))], length: 1))
        XCTAssertEqual(edit.cutOnes(.pauses).count, 1)
        XCTAssertEqual(edit.undo(), "Cut Pause")
        edit.cutPause(.init(places: [.recording(.init(start: 20, end: 21))], length: 1))
        edit.putBack(edit.cutOnes(.pauses).map(\.id))
        XCTAssertTrue(edit.cutOnes(.pauses).isEmpty, "a pause is found again by the sound, not kept in the list")
        // A change in the words makes the finds out of date.
        let before = edit.fingerprint
        XCTAssertNotEqual(before, Edit.Finds.fingerprint(["other"]))
        edit.close()
    }

    /// Loud all the way, with silence between `quiet` seconds, 48 kHz.
    private func steady(_ seconds: Double, quiet: [ClosedRange<Double>], seed: UInt64) -> [Float] {
        var r = Random(s: seed)
        return (0..<Int(seconds * 48000)).map { i in
            let t = Double(i) / 48000
            return quiet.contains { $0.contains(t) } ? 0 : Float.random(in: -0.3...0.3, using: &r)
        }
    }

    /// A take with a transcript, in a folder of its own, and an editor on it.
    @MainActor private func retakeEditor(_ name: String, _ text: String, sound: [Float], seconds: Double, answers: Cleaner.Source) async throws -> (EditorModel, URL) {
        _ = NSApplication.shared
        let source = try await movie(name + ".mov", 320, 180, green: 30, sound: sound, seconds: seconds)
        let take = try await Importer.bring(source, into: Package.url(name, in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        Transcript.save(RepeatsTests.words(text), for: wav)
        let edit = EditorModel(await TakeLibrary.item(take))
        edit.mayFind = { true }
        edit.finderSource = answers
        for _ in 0..<100 where !(edit.said.count > 0 && !edit.peaks.isEmpty) { try await Task.sleep(for: .milliseconds(100)) }
        return (edit, wav)
    }

    /// Waits until the look by itself has put its finds in the lists. The look scans the sound for hums too, which takes a while on a busy Mac,
    /// so it gets a minute; one that never ends fails here, not as an empty list later.
    @MainActor private func finished(_ edit: EditorModel, file: StaticString = #filePath, line: UInt = #line) async throws {
        let end = Date().addingTimeInterval(60)
        while edit.finder.done != nil || edit.finds?.local == nil {
            guard Date() < end else { return XCTFail("The look for finds did not finish in a minute.", file: file, line: line) }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func mac(_ picks: UserDefaults, ask: @escaping @Sendable (String, String) async -> Bool = { _, _ in false }) -> Cleaner.Source {
        picks.set("mac", forKey: "cleanUpWith")
        var answers = Cleaner.Source(ask: ask, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        // Checked, and nothing but Apple's AI is there.
        answers.connected = { [] }
        answers.log = dir.appendingPathComponent("retakes.log")
        answers.defaults = picks
        return answers
    }

    /// Three tries at one line are one row, before they are cut and after, and Keep this one works in both.
    @MainActor func testRetakeGroupsInTheEditor() async throws {
        let picks = UserDefaults(suiteName: "groups-" + UUID().uuidString)!
        let answers = mac(picks)
        let (edit, wav) = try await retakeEditor("G", "The first rule is to sleep. / The first rule is sleep. / The first rule is to sleep more. / Then go outside and walk for a while. / Most people think you need a big camera. / Most people think you need an expensive camera.",
                                                  sound: talk(40, seed: 8), seconds: 40, answers: answers)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let learning = Learning(file: dir.appendingPathComponent("learning.jsonl"), defaults: picks)
        edit.learning = learning
        edit.autoFind()
        try await finished(edit)
        XCTAssertEqual(edit.found(.repeats).count, 3, "three cuts, two lines")
        let rows = edit.foundRows(.repeats)
        XCTAssertEqual(rows.count, 2, "two rows")
        XCTAssertEqual(edit.left(.repeats), 2, "the chip counts rows")
        guard rows.count == 2, case let .group(three) = rows[0], case let .group(two) = rows[1] else { return XCTFail("groups") }
        XCTAssertEqual(three.title, "Said 3 times, kept the last")
        XCTAssertEqual(two.title, "Said twice, kept the last")
        // Keep this one before cutting: a find changes in the list, and it is not a step to undo.
        let steps = edit.history.past.count
        edit.keepInstead(three.cuts[0].id)
        XCTAssertEqual(edit.history.past.count, steps)
        guard case let .group(swapped) = edit.foundRows(.repeats)[0] else { return XCTFail("still a group") }
        XCTAssertEqual(swapped.tries.map(\.kept), [true, false, false])
        XCTAssertEqual(swapped.title, "Said 3 times, kept the first")
        XCTAssertEqual(edit.left(.repeats), 2)
        XCTAssertEqual(learning.all().filter { $0.choice == .swapped }.count, 1, "the choice is remembered")
        XCTAssertEqual(edit.timeline.cuts.filter(\.on).count, 0)
        // Cut the group: one step, and the others are cut.
        let before = edit.timeline
        edit.accept(swapped.cuts.map(\.id))
        XCTAssertEqual(edit.cutOnes(.repeats).count, 2)
        XCTAssertEqual(edit.left(.repeats), 1, "one group left")
        guard case let .group(done) = edit.cutRows(.repeats)[0] else { return XCTFail("a group in Already cut") }
        XCTAssertEqual(done.tries.map(\.kept), [true, false, false])
        XCTAssertFalse(edit.timeline.isCut(edit.said[0]), "the first try plays")
        XCTAssertTrue(edit.timeline.isCut(edit.said[12]), "the last try is cut")
        // Hearing a try that is cut plays it from the original, and afterwards the video is as it was.
        XCTAssertTrue(edit.player.isMuted)
        let gone = try XCTUnwrap(done.tries.first { !$0.kept }), edited = edit.timeline
        edit.playOriginal(gone.range)
        XCTAssertTrue(edit.original && edit.playing)
        XCTAssertEqual(edit.timeline, edited)
        edit.pause()
        XCTAssertFalse(edit.original || edit.playing, "Show original is not left on")
        XCTAssertEqual(edit.timeline, edited)
        edit.playOriginal(gone.range)
        edit.seek(0)
        XCTAssertFalse(edit.original, "moving away ends it")
        // Keep another one after cutting: one undo step, and the cuts move.
        let cutSteps = edit.history.past.count, last = try XCTUnwrap(done.cuts.first { $0.end > 8 })
        edit.keepInstead(last.id)
        XCTAssertEqual(edit.history.past.count, cutSteps + 1)
        guard case let .group(again) = edit.cutRows(.repeats)[0] else { return XCTFail("still one group") }
        XCTAssertEqual(again.tries.map(\.kept), [false, false, true], "the last one stays again")
        XCTAssertEqual(edit.cutOnes(.repeats).count, 2)
        XCTAssertFalse(edit.timeline.isCut(edit.said[12]))
        XCTAssertTrue(edit.timeline.isCut(edit.said[0]))
        XCTAssertEqual(edit.left(.repeats), 1, "swapping what is cut makes no find come back")
        XCTAssertEqual(edit.undo(), "Keep This One")
        XCTAssertTrue(edit.timeline.isCut(edit.said[12]))
        XCTAssertEqual(edit.left(.repeats), 1)
        XCTAssertEqual(edit.undo(), "Cut")
        XCTAssertEqual(edit.timeline.cuts.filter(\.on).count, before.cuts.filter(\.on).count)
        XCTAssertEqual(edit.left(.repeats), 2)
        // Don't cut acts on the group, and Undo all gives it back.
        guard case let .group(g) = edit.foundRows(.repeats)[0] else { return XCTFail() }
        edit.dontCut(g.cuts.map(\.id))
        XCTAssertEqual(edit.left(.repeats), 1)
        XCTAssertEqual(edit.undo(), "Don't Cut")
        edit.close()
    }

    /// The gear next to Clean up: each kind on or off, in order, and nothing that was said no to or cut by hand.
    @MainActor func testCleanUpKindsInTheEditor() async throws {
        let picks = UserDefaults(suiteName: "kinds-" + UUID().uuidString)!
        let answers = mac(picks, ask: { _, q in q.contains("camera on") || q.contains("about the speaker's dog") && q.contains("My dog") })
        let text = "Most people think you need a big camera. / Most people think you need an expensive camera. / Is this camera on? / Um okay so the light is good. / My dog is loud. / Then go outside."
        // About 14 seconds of words, then a silence of 3 seconds.
        let (edit, wav) = try await retakeEditor("K", text, sound: steady(30, quiet: [18...21], seed: 3), seconds: 30, answers: answers)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let cleaner = edit.cleaner, clean = edit.timeline
        func run(_ wish: String = "") async throws {
            cleaner.start(wish, uses: .both(.mac), for: edit, answers)
            for _ in 0..<600 where cleaner.done != nil { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertNil(cleaner.done)
        }
        func counts() -> [ItemKind: Int] { Dictionary(uniqueKeysWithValues: ItemKind.cutting.filter { $0 != .cuts }.map { ($0, edit.cutOnes($0).count) }) }
        XCTAssertEqual(CleanUpKinds.read(picks), CleanUpKinds(), "all on at first")
        // All on is what it always was, in this order, as one undo step.
        try await run()
        let all = counts()
        XCTAssertEqual(all[.repeats], 1)
        XCTAssertEqual(all[.slips], 1)
        XCTAssertGreaterThan(all[.fillers] ?? 0, 0)
        XCTAssertGreaterThan(all[.pauses] ?? 0, 0)
        let order = ["repeat", "slip", "filler", "pause"].compactMap { cleaner.note.range(of: $0)?.lowerBound }
        XCTAssertEqual(order.count, 4, cleaner.note)
        XCTAssertEqual(order, order.sorted(), "repeats, slips, fillers, pauses: " + cleaner.note)
        XCTAssertEqual(edit.undo(), "Clean Up")
        XCTAssertEqual(edit.timeline, clean, "one undo takes it all back")
        // Each switch, alone.
        for (kind, key) in [(ItemKind.repeats, CleanUpKinds.repeatsKey), (.slips, CleanUpKinds.slipsKey), (.fillers, CleanUpKinds.fillersKey), (.pauses, CleanUpKinds.pausesKey)] {
            picks.set(false, forKey: key)
            let line = CleanUpKinds.read(picks).line
            XCTAssertEqual(line, kind.label + " off")
            try await run()
            let n = counts()
            XCTAssertEqual(n[kind], 0, "\(kind) is off: " + cleaner.note)
            for other in [ItemKind.repeats, .slips, .fillers, .pauses] where other != kind { XCTAssertGreaterThan(n[other] ?? 0, 0, "\(other) stays on") }
            XCTAssertEqual(edit.undo(), "Clean Up")
            picks.removeObject(forKey: key)
        }
        XCTAssertEqual(CleanUpKinds(repeats: true, slips: true, fillers: false, pauses: false).line, "Fillers and pauses off")
        XCTAssertEqual(CleanUpKinds(repeats: false, slips: false, fillers: false, pauses: false).line, "Everything is off")
        XCTAssertEqual(CleanUpKinds(repeats: false, slips: false, fillers: true, pauses: false).line, "Repeats, slips and pauses off")
        // Everything off cuts nothing, and says so.
        for key in [CleanUpKinds.repeatsKey, CleanUpKinds.slipsKey, CleanUpKinds.fillersKey, CleanUpKinds.pausesKey] { picks.set(false, forKey: key) }
        try await run()
        XCTAssertEqual(edit.timeline, clean)
        XCTAssertTrue(cleaner.note.contains("Everything is off"), cleaner.note)
        // What was typed is not about the switches.
        try await run("cut everything about my dog")
        XCTAssertTrue(edit.timeline.cuts.filter(\.on).contains { $0.why == "Clean up" } && !edit.timeline.cuts.contains { $0.on && $0.why == "Pause" }, "it cuts what was asked, whatever the switches say: " + cleaner.note)
        while edit.undo() != nil {}
        for key in [CleanUpKinds.repeatsKey, CleanUpKinds.slipsKey, CleanUpKinds.fillersKey, CleanUpKinds.pausesKey] { picks.removeObject(forKey: key) }
        // The strength of a kind is the one saved for it: a longer pause leaves this one in.
        picks.set(5.0, forKey: "pauseLength")
        try await run()
        XCTAssertEqual(counts()[.pauses], 0, "pauses of 5 seconds or more only")
        XCTAssertGreaterThan(counts()[.repeats] ?? 0, 0)
        XCTAssertEqual(edit.undo(), "Clean Up")
        picks.removeObject(forKey: "pauseLength")
        // A cut by hand and a find that was declined stay as they are.
        let words = edit.said, handStart = words[0].start, handEnd = words[2].end
        edit.change("Cut") { $0.cuts.append(.init(start: handStart, end: handEnd, why: "By hand")) }
        let hand = try XCTUnwrap(edit.timeline.cuts.first { $0.why == "By hand" })
        edit.autoFind()
        try await finished(edit)
        let slip = try XCTUnwrap(edit.found(.slips).first)
        edit.dontCut([slip.id])
        let declined = edit.timeline.declined
        try await run()
        XCTAssertEqual(edit.timeline.cuts.first { $0.id == hand.id }, hand, "the hand cut is as it was")
        XCTAssertEqual(edit.timeline.declined, declined)
        XCTAssertEqual(counts()[.slips], 0, "the slip was declined")
        let others = edit.timeline.cuts.filter { $0.on && $0.id != hand.id && $0.fill == nil }
        XCTAssertFalse(others.isEmpty)
        for c in others { XCTAssertFalse(c.start < hand.end - 0.001 && c.end > hand.start + 0.001, "\(c.why) \(c.start)-\(c.end) is over the hand cut \(hand.start)-\(hand.end)") }
        XCTAssertEqual(edit.undo(), "Clean Up")
        edit.close()
    }

    /// A find at a join has no try to keep: it is a row of its own with its reason, counted, cut by Cut all, declined by Don't cut, and left alone by Clean up when its kind is off.
    @MainActor func testJoinFindsNextToGroups() async throws {
        let picks = UserDefaults(suiteName: "joinrows-" + UUID().uuidString)!
        let answers = mac(picks)
        let text = "Put the phone by a window every time. / Then we talk about the sound in the room."
        let (edit, wav) = try await retakeEditor("J", text, sound: talk(12, seed: 6), seconds: 12, answers: answers)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let end = edit.said[6].end
        edit.change("Insert") { $0.cuts.append(.init(start: end + 0.2, end: end + 0.2, why: "Added", fill: .init(file: Timeline.Fill.here, parts: [.init(start: 0, end: end + 0.1)]))) }
        for _ in 0..<40 { try await Task.sleep(for: .milliseconds(50)) }
        guard case let .one(join)? = edit.foundRows(.repeats).first else { return XCTFail("a plain row") }
        XCTAssertEqual(edit.foundRows(.repeats).count, 1)
        XCTAssertNil(join.hint?.keep)
        XCTAssertEqual(join.hint?.join, true)
        XCTAssertTrue(edit.item(join).detail.contains("Said again after the insert"), edit.item(join).detail)
        XCTAssertEqual(edit.left(.repeats), 1, "counted in Repeats")
        // Clean up with Repeats and Slips off leaves it. With Repeats on it is cut, as one undo.
        let cleaner = edit.cleaner
        func run() async throws {
            cleaner.start("", uses: .both(.mac), for: edit, answers)
            for _ in 0..<600 where cleaner.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        }
        for key in [CleanUpKinds.repeatsKey, CleanUpKinds.slipsKey] { picks.set(false, forKey: key) }
        try await run()
        XCTAssertFalse(edit.timeline.cuts.contains { $0.on && $0.hint?.join == true }, "its kind is off: " + cleaner.note)
        XCTAssertEqual(edit.left(.repeats), 1)
        picks.removeObject(forKey: CleanUpKinds.slipsKey)
        picks.set(false, forKey: CleanUpKinds.repeatsKey)
        try await run()
        XCTAssertFalse(edit.timeline.cuts.contains { $0.on && $0.hint?.join == true }, "Repeats is off, and this is a repeat")
        picks.removeObject(forKey: CleanUpKinds.repeatsKey)
        try await run()
        XCTAssertEqual(edit.cutOnes(.repeats).count, 1, cleaner.note)
        XCTAssertEqual(edit.undo(), "Clean Up")
        // Cut all and Don't cut act on it.
        edit.accept(edit.found(.repeats).map(\.id))
        XCTAssertEqual(edit.cutRows(.repeats).count, 1)
        XCTAssertEqual(edit.left(.repeats), 0)
        XCTAssertEqual(edit.undo(), "Cut")
        edit.dontCut(edit.found(.repeats).map(\.id))
        XCTAssertEqual(edit.left(.repeats), 0)
        edit.close()
    }

    /// Pictures of a group of tries and of the gear next to Clean up, when RECORDER_SHOTS names a folder.
    @MainActor func testRetakePanelShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        let picks = UserDefaults(suiteName: "retake-shots-" + UUID().uuidString)!
        let answers = mac(picks)
        let (edit, wav) = try await retakeEditor("S", "The first rule is to sleep. / The first rule is sleep. / The first rule is to sleep more. / Then go outside and walk for a while. / Most people think you need a big camera. / Most people think you need an expensive camera.",
                                                  sound: talk(40, seed: 8), seconds: 40, answers: answers)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        edit.autoFind()
        try await finished(edit)
        func shot<V: View>(_ view: V, _ name: String, _ width: Double, _ height: Double = 600) async throws {
            let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
        func panel(_ open: Bool = false) -> some View { ItemsPanel(model: .shared, edit: edit, cutsOpen: open) }
        edit.show(.repeats)
        guard case let .group(three) = edit.foundRows(.repeats)[0] else { return XCTFail("a group") }
        try await shot(panel(), "r1-group-found", 294)
        try await shot(panel(), "r1-group-found-narrow", 220)
        // One try was heard: it offers Keep this one. And a note from the AI.
        var store = try XCTUnwrap(edit.finds)
        for i in store.cuts?.indices ?? 0..<0 where store.cuts?[i].hint?.keep != nil { store.cuts?[i].hint?.better = "The first try is shorter and clearer" }
        edit.keep(finds: store)
        guard case let .group(noted) = edit.foundRows(.repeats)[0] else { return XCTFail("a group") }
        for width in [294.0, 220.0] {
            try await shot(RetakeGroupRow(edit: edit, group: noted, done: false, heard: noted.tries[0].id).padding(10).frame(width: width).background(Color.black), "r2-group-heard-\(Int(width))", width, 330)
        }
        edit.accept(three.cuts.map(\.id))
        guard case let .group(done) = edit.cutRows(.repeats)[0] else { return XCTFail("a group") }
        try await shot(panel(true), "r3-group-cut", 294)
        for width in [294.0, 220.0] {
            try await shot(RetakeGroupRow(edit: edit, group: done, done: true, heard: done.tries.first { !$0.kept }?.id).padding(10).frame(width: width).background(Color.black), "r4-group-cut-heard-\(width == 294 ? "294" : "220")", width, 300)
        }
        try await shot(panel(true), "r3-group-cut-narrow", 220)
        // The gear.
        picks.set(false, forKey: CleanUpKinds.pausesKey)
        for (name, opened) in [("r5-gear", Set<String>()), ("r5-gear-open", Set(["Repeats", "Fillers", "Pauses"]))] {
            try await shot(CleanUpGear(request: .constant(""), opened: opened).frame(maxHeight: .infinity, alignment: .top).background(Color.black), name, 280, opened.isEmpty ? 330 : 900)
        }
        edit.close()
    }

    /// Pictures of the panel, when RECORDER_SHOTS names a folder.
    @MainActor func testPanelShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let source = try await movie("shots.mov", 320, 180, green: 30, sound: talk(30, seed: 5), seconds: 30)
        let take = try await Importer.bring(source, into: Package.url("T4", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        let text = "Most people think you need a big camera. / Most people think you need an expensive camera. / Um so the thing is I like um light. / Actually the light by a window is the best light for your face. / Actually the light by a window is the best light for your whole face and that is all. / Um okay."
        Transcript.save(RepeatsTests.words(text), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let picks = UserDefaults(suiteName: "finds-" + UUID().uuidString)!
        picks.set("mac", forKey: "cleanUpWith")
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.connected = { nil }
        answers.log = dir.appendingPathComponent("shots.log")
        answers.defaults = picks
        let edit = EditorModel(await TakeLibrary.item(take))
        edit.finderSource = answers
        for _ in 0..<100 where !(edit.said.count > 0 && !edit.peaks.isEmpty) { try await Task.sleep(for: .milliseconds(100)) }
        func shot(_ name: String, _ width: Double, open: Bool = false) async throws {
            let host = NSHostingView(rootView: ItemsPanel(model: .shared, edit: edit, cutsOpen: open).environment(\.colorScheme, .dark))
            host.frame = NSRect(x: 0, y: 0, width: width, height: 600)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
        edit.show(.repeats)
        try await shot("1-nothing-found", 294)
        edit.mayFind = { true }
        edit.autoFind()
        try await finished(edit)
        try await shot("2-finds-left", 294)
        try await shot("2-finds-left-narrow", 220)
        edit.show(.fillers)
        try await shot("2-fillers-left", 294)
        edit.show(.pauses)
        try await shot("2-pauses-left", 294)
        edit.show(.repeats)
        edit.accept([edit.found(.repeats)[0].id])
        try await shot("3-one-cut-open", 294, open: true)
        edit.accept(edit.found(.repeats).map(\.id))
        try await shot("4-all-cut", 294)
        try await shot("4-all-cut-open", 294, open: true)
        try await shot("4-all-cut-open-narrow", 220, open: true)
        edit.close()
    }

    /// The pictures in the README: the whole editor with made-up words and a drawn person, and the whole AI tab with made-up states.
    @MainActor func testReadmeShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(here.appendingPathComponent("docs/images/1.28/cam1.png") as CFURL, nil))
        let drawn = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = 960, height = 540
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let paint = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        paint.draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height))
        let text = "Hi everyone, today I want to talk about lighting. / Most people think you need a big camera. / Most people think you need an expensive camera. / Um so the thing is I like um natural light. / Actually the light by a window is the best light for your face. / Actually the light by a window is the best light for your whole face and that is all. / Um okay so here are three rules. / One, face the window. / Two, never sit with the window behind you. / Um three, keep it simple."
        let words = RepeatsTests.words(text)
        // Sound only where a word is said, so the gaps are real pauses.
        var sound = [Float](repeating: 0, count: 48000 * 60), r = Random(s: 11)
        for w in words { for i in Int(w.start * 48000)..<min(sound.count, Int(w.end * 48000)) { sound[i] = Float.random(in: -1...1, using: &r) * 0.3 } }
        let file = try await movie("Lighting tips.mov", width, height, green: 0, sound: sound, seconds: 42, picture: pixels)
        let take = try await Importer.bring(file, into: Package.url("T5", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        Transcript.save(words, for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let picks = UserDefaults(suiteName: "readme-" + UUID().uuidString)!
        picks.set("mac", forKey: "cleanUpWith")
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.connected = { nil }
        answers.log = dir.appendingPathComponent("readme.log")
        answers.defaults = picks
        let edit = EditorModel(await TakeLibrary.item(take))
        edit.finderSource = answers
        for _ in 0..<100 where !(edit.said.count > 0 && !edit.peaks.isEmpty) { try await Task.sleep(for: .milliseconds(100)) }
        edit.mayFind = { true }
        edit.autoFind()
        try await finished(edit)
        edit.change("Cut") { $0.cuts.append(.init(start: 30, end: 31.5, why: "Cut")) }
        edit.change("Cut") { $0.cuts.append(.init(start: 35, end: 36, why: "Cut")) }
        edit.show(.repeats)
        edit.seek(7)
        /// At twice the size. The video itself is not drawn by a hosting view, so `picture` is laid over where it plays.
        func render(_ view: some View, _ size: CGSize, _ name: String, wait: Double, picture: CGRect? = nil) async throws {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.orderBack(nil)
            try await Task.sleep(for: .seconds(wait))
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = size
            host.cacheDisplay(in: host.bounds, to: rep)
            if let picture, let context = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                let fit = min(picture.width / 16, picture.height / 9), box = CGRect(x: picture.midX - fit * 8, y: size.height - picture.midY - fit * 4.5, width: fit * 16, height: fit * 9)
                context.cgContext.draw(drawn, in: box)
                NSGraphicsContext.restoreGraphicsState()
            }
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
            window.orderOut(nil)
        }
        let size = CGSize(width: 1440, height: 900)
        try await render(EditorView(model: .shared, edit: edit).environment(\.fit, Fit.of(size)), size, "readme-editor", wait: 3, picture: CGRect(x: 0, y: 41, width: 1139, height: 664))
        let stub = UserDefaults(suiteName: "readme-ai-" + UUID().uuidString)!
        stub.set("plan", forKey: "cleanUpWith")
        try await render(AISettings(height: 920, width: 860).environment(\.stubbed, stub).defaultAppStorage(stub).background(Color(white: 0.15)), CGSize(width: 860, height: 920), "readme-ai", wait: 1.5)
        edit.close()
    }

    /// Don't cut sticks, a find under a cut is not left, and undo never loses a find.
    @MainActor func testDeclinedAndCovered() async throws {
        let source = try await movie("sticks.mov", 320, 180, green: 30, sound: talk(30, seed: 5), seconds: 30)
        let take = try await Importer.bring(source, into: Package.url("T6", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        Transcript.save(RepeatsTests.words("Most people think you need a big camera. / Most people think you need an expensive camera. / Um so the thing is I like um light. / Actually the light by a window is the best light for your face. / Actually the light by a window is the best light for your whole face and that is all."), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let picks = UserDefaults(suiteName: "sticks-" + UUID().uuidString)!
        picks.set("mac", forKey: "cleanUpWith")
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.connected = { nil }
        answers.log = dir.appendingPathComponent("sticks.log")
        answers.defaults = picks
        let edit = EditorModel(await TakeLibrary.item(take))
        defer { edit.close() }
        edit.finderSource = answers
        for _ in 0..<100 where !(edit.said.count > 0 && !edit.peaks.isEmpty) { try await Task.sleep(for: .milliseconds(100)) }
        edit.mayFind = { true }
        edit.autoFind()
        try await finished(edit)
        let first = try XCTUnwrap(edit.found(.repeats).first), n = edit.left(.repeats)
        XCTAssertGreaterThan(n, 1)
        // Said no to: gone, and still gone after another look, and Undo brings it back.
        edit.dontCut([first.id])
        XCTAssertEqual(edit.left(.repeats), n - 1)
        XCTAssertEqual(edit.declinedCount(.repeats), 1)
        edit.lookAgain(.repeats, answers)
        for _ in 0..<100 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(edit.left(.repeats), n - 1)
        edit.showDeclined(.repeats)
        XCTAssertEqual(edit.left(.repeats), n)
        edit.undo()
        XCTAssertEqual(edit.declinedCount(.repeats), 1)
        XCTAssertEqual(edit.left(.repeats), n - 1)
        edit.undo()
        XCTAssertEqual(edit.left(.repeats), n)
        // A hand cut over a find hides it. Undoing the cut brings it back.
        let again = try XCTUnwrap(edit.found(.repeats).first)
        edit.change("Cut") { $0.cuts.append(.init(start: again.start, end: again.end, why: "Cut")) }
        XCTAssertEqual(edit.left(.repeats), n - 1)
        edit.undo()
        XCTAssertEqual(edit.left(.repeats), n)
        // Undo past a find loses nothing.
        edit.change("Cut") { $0.cuts.append(.init(start: 0, end: 0.5, why: "Cut")) }
        edit.undo()
        XCTAssertEqual(edit.left(.repeats), n)
        XCTAssertNotNil(edit.finds?.cuts)
        // Saved with the take, and old files without it are fine.
        var t = Timeline()
        t.decline(1, 2, "Pause")
        let back = try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back.declined, [.init(start: 1, end: 2, why: "Pause")])
        XCTAssertNil(try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(Timeline())).declined)
    }

    @MainActor func testWhoReadsByItself() {
        let d = UserDefaults(suiteName: "finds-" + UUID().uuidString)!
        let source = { () -> Cleaner.Source in var s = Cleaner.Source(); s.defaults = d; s.connected = { nil }; return s }()
        XCTAssertTrue(Cleaner.automatic(d), "the switch starts on")
        XCTAssertTrue(Cleaner.mayReadByItself(.mac, .cleanUp, source))
        XCTAssertTrue(Cleaner.mayReadByItself(.ollama, .cleanUp, source))
        XCTAssertFalse(Cleaner.mayReadByItself(.plan, .cleanUp, source), "nobody picked it yet")
        d.set("plan", forKey: "cleanUpWith")
        XCTAssertTrue(Cleaner.mayReadByItself(.plan, .cleanUp, source))
        let fresh = UserDefaults(suiteName: "finds-" + UUID().uuidString)!
        var other = Cleaner.Source()
        other.connected = { nil }
        other.defaults = fresh
        XCTAssertFalse(Cleaner.mayReadByItself(.chatgpt, .cleanUp, other), "never picked, never used")
        Cleaner.markUsed(.chatgpt, other)
        XCTAssertTrue(Cleaner.mayReadByItself(.chatgpt, .cleanUp, other), "used once")
        XCTAssertFalse(Cleaner.mayReadByItself(.plan, .cleanUp, other), "only the one that was used")
        fresh.set("ollama", forKey: AIRoute.defaultKey)
        fresh.set("plan", forKey: AIRoute.engineKey(.scripts))
        XCTAssertFalse(Cleaner.mayReadByItself(.plan, .cleanUp, other), "picked for Scripts only")
        XCTAssertTrue(Cleaner.mayReadByItself(.plan, .scripts, other), "picked for that page")
        d.set(false, forKey: "findRepeatsAuto")
        XCTAssertFalse(Cleaner.mayReadByItself(.plan, .cleanUp, source))
        XCTAssertTrue(Cleaner.mayReadByItself(.mac, .cleanUp, source), "nothing leaves this Mac")
        XCTAssertEqual(Edit.Finds.fingerprint(["a", "b"]), Edit.Finds.fingerprint(["a", "b"]))
        XCTAssertNotEqual(Edit.Finds.fingerprint(["a", "b"]), Edit.Finds.fingerprint(["a", "c"]))
    }

    func testFindsFile() throws {
        var e = Edit(timeline: Timeline())
        let plain = try JSONEncoder().encode(e)
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("finds"), "old files and old apps see nothing new")
        XCTAssertNil(try JSONDecoder().decode(Edit.self, from: plain).finds)
        e.finds = .init(local: "a", ai: "b", by: "Claude plan")
        XCTAssertEqual(try JSONDecoder().decode(Edit.self, from: JSONEncoder().encode(e)).finds, e.finds)
    }

    func testPiecesThatDoNotMatch() {
        func level(_ v: [Float]) -> [Float] { stride(from: 0, to: v.count - 47, by: 48).map { i in (v[i..<i + 48].reduce(0) { $0 + $1 * $1 } / 48).squareRoot() } }
        let all = talk(60, seed: 41), other = level(heard(all, seed: 2))
        // The second part was recorded with the camera off.
        let a = level(Array(all[..<480_000]) + talk(8, seed: 99) + Array(all[1_920_000..<2_400_000]))
        let found = LineUp.pieces(a, other, pauses: [10, 18])
        XCTAssertEqual(found[0].offset ?? -1, 0, accuracy: 0.01)
        XCTAssertNil(found[1].offset)
        XCTAssertEqual(found[2].offset ?? -1, 22, accuracy: 0.01)
        XCTAssertEqual(LineUp.pieces([], other, pauses: [3]).compactMap(\.offset), [])
        XCTAssertEqual(LineUp.pieces(a, [], pauses: [10]).compactMap(\.offset), [])
    }

    func testClipTimes() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        func clip(_ id: String, _ at: Double, _ length: Double, imported: Double = 0) -> FootageClip {
            .init(id: id, name: id + ".MP4", filmed: start + at, imported: start + imported, length: length, camera: "", file: dir, drive: nil, picture: nil)
        }
        let all = [clip("before", -2000, 100), clip("around", -100, 900), clip("near", 700, 10), clip("after", 5000, 10)]
        XCTAssertEqual(LineUpModel.overlap(all, start, 600).map(\.id), ["around", "near"])
        XCTAssertEqual(AppModel.fresh([clip("a", 0, 1, imported: 5), clip("b", 0, 1, imported: -5), clip("REC_1", 0, 1, imported: 5)], since: start).map(\.id), ["a"])
    }

    /// What the person decides about the finds is kept as plain words, once, and undo takes it back.
    @MainActor func testDecisionsAreKept() async throws {
        _ = NSApplication.shared
        let source = try await movie("decide.mov", 320, 180, green: 30, sound: talk(30, seed: 7), seconds: 30)
        let take = try await Importer.bring(source, into: Package.url("T9", in: dir).appendingPathComponent("media")), wav = try XCTUnwrap(EditMedia.wav(of: take))
        Transcript.save(RepeatsTests.words("Most people think you need a big camera. / Most people think you need an expensive camera. / And that is the whole story of my day."), for: wav)
        defer { try? FileManager.default.removeItem(at: Transcript.cache(for: wav)) }
        let picks = UserDefaults(suiteName: "decide-" + UUID().uuidString)!
        picks.set("mac", forKey: "cleanUpWith")
        var answers = Cleaner.Source(ask: { _, _ in false }, problem: { nil }, send: { _ in throw Trouble("offline") }, key: { nil })
        answers.connected = { nil }
        answers.log = dir.appendingPathComponent("decide.log")
        answers.defaults = picks
        let edit = EditorModel(await TakeLibrary.item(take))
        edit.mayFind = { true }
        edit.finderSource = answers
        let learning = Learning(file: dir.appendingPathComponent("learning.jsonl"), defaults: picks)
        edit.learning = learning
        for _ in 0..<100 where !(edit.said.count > 0 && !edit.peaks.isEmpty) { try await Task.sleep(for: .milliseconds(100)) }
        edit.autoFind()
        try await finished(edit)
        let id = try XCTUnwrap(edit.found(.repeats).first).id
        XCTAssertEqual(learning.all(), [], "finding decides nothing")
        // Cut keeps it, and Cmd Z takes it back.
        edit.accept([id])
        var all = learning.all()
        XCTAssertEqual(all.map(\.choice), [.kept])
        XCTAssertEqual(all[0].action, "repeats")
        XCTAssertTrue(all[0].words.hasPrefix("Most people think"), all[0].words)
        XCTAssertEqual(edit.undo(), "Cut")
        XCTAssertEqual(learning.all(), [])
        // Put back from Already cut is a no.
        edit.accept([id])
        edit.putBack(edit.cutOnes(.repeats).map(\.id))
        XCTAssertEqual(learning.all().map(\.choice), [.declined], "the same stretch, decided again")
        edit.dontCut([id])
        XCTAssertEqual(learning.all().map(\.choice), [.declined], "once")
        XCTAssertEqual(edit.undo(), "Don't Cut")
        XCTAssertEqual(learning.all(), [], "undo takes back what that step kept")
        // Keeping the other try is remembered with both tries.
        let swap = try XCTUnwrap(edit.found(.repeats).first)
        XCTAssertNotNil(swap.hint?.keep)
        edit.keepInstead(swap.id)
        all = learning.all()
        XCTAssertEqual(all.filter { $0.choice == .swapped }.count, 1)
        let swapped = try XCTUnwrap(all.first { $0.choice == .swapped })
        XCTAssertTrue(swapped.words.contains("an expensive") || swapped.words.contains("a big"), swapped.words)
        XCTAssertNotNil(swapped.other)
        XCTAssertEqual(all.count, 1, "the same stretch again: one line")
        // Words cut in the transcript are a decision by hand.
        edit.cut([17..<22], why: "Words")
        let hand = try XCTUnwrap(learning.all().first { $0.choice == .byHand })
        XCTAssertEqual(hand.words, edit.said[17..<22].map(\.text).joined(separator: " "))
        XCTAssertEqual(edit.undo(), "Cut Words")
        XCTAssertFalse(learning.all().contains { $0.choice == .byHand })
        // Off: nothing is kept.
        picks.set(false, forKey: Learning.key)
        edit.cut([17..<22], why: "Words")
        edit.dontCut(edit.found(.repeats).map(\.id))
        XCTAssertFalse(learning.all().contains { $0.choice == .byHand })
        XCTAssertEqual(learning.all().count, 1)
        // The Clean up log says which instructions and About you were used, and never what they say.
        let guide = AIGuide(folder: dir.appendingPathComponent("instructions"), defaults: picks, spellings: { ["OpenCam"] })
        guide.save("Private words for repeats.", for: .repeats)
        picks.set("Private note about me.", forKey: AIGuide.aboutKey)
        let heard = Calls()
        answers.guide = guide
        answers.chatgpt = { _ in { system, _, _ in
            if system.contains("Private words for repeats.") && system.contains("Private note about me.") && system.contains("OpenCam") { heard.add("edited") }
            return Data((system.contains("You find filler") ? #"{"fillers":[]}"# : system.contains("experienced video editor, cutting") ? #"{"retakes":[]}"# : #"{"cuts":[]}"#).utf8)
        } }
        picks.set("chatgpt", forKey: "cleanUpWith")
        edit.finderSource = answers
        edit.lookAgain(.repeats, answers)
        for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(heard["edited"], 1, "Repeats got its edit, About you and the spellings")
        edit.lookAgain(.fillers, answers)
        for _ in 0..<200 where edit.finder.done != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(heard["edited"], 1, "Fillers is not edited")
        let log = try String(contentsOf: answers.log, encoding: .utf8)
        XCTAssertTrue(log.contains("instructions: Repeats edited. about you: used"), log)
        XCTAssertTrue(log.contains("instructions: Fillers default. about you: used"), log)
        XCTAssertFalse(log.contains("Private"))
        // The real file was never touched.
        XCTAssertNotEqual(edit.learning.file, Learning.live.file)
        edit.close()
    }

    /// A real camera's file, only read.
    func testRealFile() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_IMPORT"] else { throw XCTSkip("no RECORDER_IMPORT") }
        let source = URL(fileURLWithPath: path), folder = Package.url("R", in: dir).appendingPathComponent("media"), start = Date()
        let movie = try await Importer.bring(source, into: folder)
        print("IMPORTED in \(Date().timeIntervalSince(start)) s")
        let take = await TakeLibrary.item(movie), (media, t) = try await EditorModel.opened(take)
        print("TAKE \(take.title) \(take.date) \(take.length) \(take.width)x\(take.height) \(media.fps) \(media.size)")
        let b = try await LineUp.loudness(of: source)
        for other in [source.deletingPathExtension().appendingPathExtension("WAV"), take.wav].compactMap({ $0 }) where FileManager.default.fileExists(atPath: other.path) {
            let a = try await LineUp.loudness(of: other)
            XCTAssertEqual(try XCTUnwrap(LineUp.offset(Array(a.dropFirst(7000).prefix(30000)), b)), 7, accuracy: 0.1, other.lastPathComponent)
        }
        let built = try media.build(t, pieces: media.pieces(t), picture: true, voice: true)
        _ = try await color(built, at: take.length / 2)
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

private extension Timeline {
    /// Without what was said no to, which stays by design.
    var withoutNo: Timeline { var t = self; t.declined = nil; return t }
}
