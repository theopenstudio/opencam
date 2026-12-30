import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

final class RawPackageTests: XCTestCase {
    private func sample(fps: Double = 30) -> RawPackage {
        func source(_ f: String, _ w: Int = 0) -> RawPackage.Source { .init(file: f, url: URL(fileURLWithPath: "/x/\(f)"), length: 10, width: w, height: w * 9 / 16) }
        return RawPackage(
            name: "REC_1", title: "Me & <you>", fps: fps, size: CGSize(width: 1920, height: 1080),
            videos: [source("a 1.mov", 1920), source("b.mov", 1920)], audios: [source("a 1.WAV")], screens: [source("a 1.screen.mov", 1600)],
            parts: [
                .init(video: "a 1.mov", audio: "a 1.WAV", screen: "a 1.screen.mov", start: 1, end: 3, at: 0, heard: [.init(start: 1, end: 1.5), .init(start: 2, end: 3)]),
                .init(video: "b.mov", audio: nil, screen: nil, start: 0, end: 1, at: 2, heard: [.init(start: 0, end: 1)]),
            ], edit: Timeline(), transcript: nil)
    }

    func testFormats() throws {
        for fps in [30, 29.97, 23.976, 25, 59.94, 60] as [Double] {
            let p = sample(fps: fps)
            for text in [p.fcpxml(), p.premiere(in: URL(fileURLWithPath: "/tmp/x y"))] { XCTAssertNoThrow(try XMLDocument(xmlString: text)) }
        }
        XCTAssertTrue(sample(fps: 29.97).ntsc)
        XCTAssertFalse(sample(fps: 30.0003).ntsc)
        let doc = try XMLDocument(xmlString: sample().fcpxml())
        func all(_ path: String) throws -> [String] { try doc.nodes(forXPath: path).map { $0.stringValue ?? "" } }
        XCTAssertEqual(try all("//spine/asset-clip/@offset"), ["0s", "6000/3000s"])
        XCTAssertEqual(try all("//spine/asset-clip/@start"), ["3000/3000s", "0s"])
        XCTAssertEqual(try all("//spine/asset-clip[1]/asset-clip[@lane='-1']/@duration"), ["1500/3000s", "3000/3000s"])
        XCTAssertEqual(try all("//media-rep/@src").first, "./Video/a%201.mov")
        XCTAssertEqual(Set(try all("//asset-clip/@ref")).subtracting(try all("//asset/@id")), [])
        let edl = sample().edl()
        XCTAssertTrue(edl.contains("001  AX       V     C        00:00:01:00 00:00:03:00 01:00:00:00 01:00:02:00\n* FROM CLIP NAME: a 1.mov"), edl)
        XCTAssertTrue(edl.contains("A     C        00:00:02:00 00:00:03:00 01:00:01:00 01:00:02:00"), edl)
        let x = try XMLDocument(xmlString: sample().premiere(in: URL(fileURLWithPath: "/tmp/x y")))
        XCTAssertEqual(try x.nodes(forXPath: "//audio/track/clipitem/start").map(\.stringValue), ["0", "30"])
        XCTAssertEqual(try x.nodes(forXPath: "//file/pathurl").first?.stringValue, "file:///tmp/x%20y/Video/a%201.mov")
    }

    /// A vertical frame from a 4:3 camera: the edit files scale the camera to fill it, as the app does. Without that, editing programs show the whole 4:3 picture with bars.
    func testEditFilesFillTheFrame() throws {
        func pack(_ frame: CGSize, _ camera: (Int, Int)) -> RawPackage {
            RawPackage(name: "REC_1", title: "Me", fps: 60, size: frame,
                       videos: [.init(file: "a.mov", url: URL(fileURLWithPath: "/x/a.mov"), length: 10, width: camera.0, height: camera.1)],
                       audios: [.init(file: "a.WAV", url: URL(fileURLWithPath: "/x/a.WAV"), length: 10)],
                       screens: [.init(file: "s.mov", url: URL(fileURLWithPath: "/x/s.mov"), length: 10, width: 1600, height: 900)],
                       parts: [.init(video: "a.mov", audio: "a.WAV", screen: "s.mov", start: 0, end: 3, at: 0, heard: [.init(start: 0, end: 3)])], edit: Timeline(), transcript: nil)
        }
        let tall = CGSize(width: 1080, height: 1920), place = URL(fileURLWithPath: "/tmp/x")
        func final(_ p: RawPackage) throws -> [Double] {
            let doc = try XMLDocument(xmlString: p.fcpxml())
            // Final Cut wants these before the clips on top, and only on the camera.
            XCTAssertEqual(try doc.nodes(forXPath: "//asset-clip/asset-clip/adjust-transform").count, 0)
            guard let scale = try doc.nodes(forXPath: "//spine/asset-clip/adjust-transform/@scale").first?.stringValue else { return [] }
            let names = try XCTUnwrap(try doc.nodes(forXPath: "//spine/asset-clip").first?.children).compactMap(\.name)
            XCTAssertEqual(Array(names.prefix(3)), ["adjust-conform", "adjust-transform", "asset-clip"])
            XCTAssertEqual(try doc.nodes(forXPath: "//spine/asset-clip/adjust-conform/@type").first?.stringValue, "fit")
            return scale.split(separator: " ").compactMap { Double($0) }
        }
        func premiere(_ p: RawPackage) throws -> [Double] {
            try XMLDocument(xmlString: p.premiere(in: place)).nodes(forXPath: "//clipitem/filter/effect[effectid='basic']/parameter[parameterid='scale']/value").compactMap { Double($0.stringValue ?? "") }
        }
        // Fitted, 1920x1440 is 1080x810. It has to be 2560x1920 to fill.
        let four = pack(tall, (1920, 1440))
        XCTAssertEqual(try final(four), [1920.0 / 810, 1920.0 / 810].map { ($0 * 10000).rounded() / 10000 })
        XCTAssertEqual(try premiere(four).count, 1, "the camera, not the screen")
        XCTAssertEqual(try XCTUnwrap(premiere(four).first), 1920.0 / 1440 * 100, accuracy: 0.001)
        // 4K, filmed wide: Premiere has to make it smaller.
        XCTAssertEqual(try XCTUnwrap(premiere(pack(tall, (3840, 2160))).first), 1920.0 / 2160 * 100, accuracy: 0.001)
        // The camera's own frame: nothing to say.
        let own = pack(CGSize(width: 1920, height: 1440), (1920, 1440))
        XCTAssertEqual(try final(own), [])
        XCTAssertEqual(try premiere(own), [])
        // The README says these are not the finished video, and why they look different.
        XCTAssertTrue(four.readme().contains("This is not the finished video."))
        XCTAssertTrue(four.readme().contains("1080x1920"))
        XCTAssertTrue(own.readme().contains("This is not the finished video."))
        XCTAssertFalse(own.readme().contains("1920x1440"))
    }

    func testTranscript() {
        let w = "a b c d e".split(separator: " ").enumerated().map { Word(text: String($1), start: Double($0) / 2, end: Double($0) / 2 + 0.4) }
            + [Word(text: "f", start: 70, end: 70.4), Word(text: "g", start: 70.5, end: 70.9)]
        var t = Timeline()
        t.cutWords(1..<3, of: w, why: "", in: 80)
        t.cutWords(6..<7, of: w, why: "", in: 80)
        XCTAssertEqual(RawPackage.transcript(w, t, t.pieces(in: 80)), "00:00  a [b c] d e\n\n01:09  f [g]\n")
    }

    func testRawPackageSaysTheSound() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        func real(_ f: String) -> RawPackage.Source {
            let url = src.appendingPathComponent(f)
            try? Data("x".utf8).write(to: url)
            return .init(file: f, url: url, length: 10, width: 1920, height: 1080)
        }
        func pack() -> RawPackage {
            RawPackage(name: "REC_1", title: "Me", fps: 30, size: CGSize(width: 1920, height: 1080), videos: [real("a.mov")], audios: [real("a.WAV")], screens: [],
                       parts: [.init(video: "a.mov", audio: "a.WAV", screen: nil, start: 0, end: 3, at: 0, heard: [.init(start: 0, end: 3)])], edit: Timeline(), transcript: nil)
        }
        var withSound = pack()
        withSound.edit.sound = Sound.builtIn[0]
        withSound.edit.clean = true
        let made = try withSound.write(in: dir)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: made.appendingPathComponent("sound.json"))) as? [String: Any])
        XCTAssertEqual(json["schema"] as? String, "freethecam.sound/1")
        XCTAssertEqual(json["take"] as? String, "REC_1")
        XCTAssertNotNil(json["sound"] as? [String: Any])
        XCTAssertTrue(try String(contentsOf: made.appendingPathComponent("README.txt"), encoding: .utf8).contains("sound.json says what was set"))
        let plain = try pack().write(in: dir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: plain.appendingPathComponent("sound.json").path))
        XCTAssertFalse(try String(contentsOf: plain.appendingPathComponent("README.txt"), encoding: .utf8).contains("sound.json"))
        // A sound with Remove noise off was never heard: the voice was as recorded, so no sound.json.
        var off = withSound
        off.edit.clean = false
        let unheard = try off.write(in: dir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: unheard.appendingPathComponent("sound.json").path))
        XCTAssertFalse(try String(contentsOf: unheard.appendingPathComponent("README.txt"), encoding: .utf8).contains("sound.json"))
    }

    func testFolder() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_TAKE"] else { throw XCTSkip("no RECORDER_TAKE") }
        let all = await TakeLibrary.scan(URL(fileURLWithPath: path)).0
        let take = try XCTUnwrap(all.first)
        let media = try await EditMedia.open(movie: take.movie, wav: take.wav)
        var t = Timeline()
        _ = t.addCut(1, 2, why: "Cut", in: media.length)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let raw = media.raw(t, name: take.name, title: "Test", words: [Word(text: "hi", start: 0, end: 1)])
        XCTAssertEqual(raw.parts.map(\.start), [0, 2])
        XCTAssertEqual(raw.parts.map(\.at), [0, 1])
        let one = try raw.write(in: dir), two = try raw.write(in: dir)
        XCTAssertEqual(one.lastPathComponent, "\(take.name)_raw_v1")
        XCTAssertEqual(two.lastPathComponent, "\(take.name)_raw_v2")
        let files = FileManager.default.enumerator(atPath: one.path)!.compactMap { $0 as? String }
        XCTAssertEqual(Set(files), ["Video", "Video/\(take.name).mov", "Audio", "Audio/\(take.name).WAV", "cuts.json", "edit.fcpxml", "edit-premiere.xml", "edit.edl", "transcript.txt", "transcript.json", "README.txt"])
        XCTAssertTrue(FileManager.default.contentsEqual(atPath: take.movie.path, andPath: one.appendingPathComponent("Video/\(take.name).mov").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)
        _ = try JSONDecoder().decode(RawPackage.CutList.self, from: Data(contentsOf: one.appendingPathComponent("cuts.json")))
    }

    /// The room folder goes into the package; a take whose room is gone gets no room folder. The real Rooms folder is never touched.
    func testRawPackageCopiesRoom() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let old = Rooms.folder
        Rooms.folder = temp.appendingPathComponent("Rooms")
        defer { Rooms.folder = old; try? fm.removeItem(at: temp) }
        let id = UUID()
        let dir = Rooms.folder.appendingPathComponent(id.uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for f in ["room.png", "desk.png", "matte.png", "reference.jpg"] { try Data(f.utf8).write(to: dir.appendingPathComponent(f)) }
        let room = Room(id: id, name: "Office", made: Date(timeIntervalSince1970: 1_800_000_000), frame: .init(x: 0.2, y: 0.17, width: 0.6, height: 0.6),
                        desk: 0.8, camera: .init(width: 1920, height: 1440), size: .medium, words: "An office", model: "nano-banana-2-1")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(room).write(to: dir.appendingPathComponent("room.json"))
        XCTAssertNotNil(Rooms.find(id))
        let movie = temp.appendingPathComponent("a.mov")
        try Data("m".utf8).write(to: movie)
        func package(room: UUID?) -> RawPackage {
            var t = Timeline()
            if let room { t.room = Timeline.RoomRef(id: room, name: "Office", at: 0) }
            let s = RawPackage.Source(file: "a.mov", url: movie, length: 10, width: 1920, height: 1080)
            return RawPackage(name: "REC_1", title: "T", fps: 30, size: CGSize(width: 1920, height: 1080), videos: [s], audios: [], screens: [],
                              parts: [.init(video: "a.mov", audio: nil, screen: nil, start: 0, end: 1, at: 0, heard: [])], edit: t, transcript: nil)
        }
        let out = temp.appendingPathComponent("out")
        let with = try package(room: id).write(in: out)
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: with.appendingPathComponent("room").path)), ["room.png", "desk.png", "matte.png", "room.json"])
        XCTAssertTrue(try String(contentsOf: with.appendingPathComponent("README.txt")).contains("room/ has the frame expansion"))
        XCTAssertEqual(try Data(contentsOf: with.appendingPathComponent("room/room.json")), try Data(contentsOf: dir.appendingPathComponent("room.json")))
        let gone = try package(room: UUID()).write(in: out)
        XCTAssertFalse(fm.fileExists(atPath: gone.appendingPathComponent("room").path))
        let none = try package(room: nil).write(in: out)
        XCTAssertFalse(fm.fileExists(atPath: none.appendingPathComponent("room").path))
    }

    /// A room file that cannot be copied is named under "Could not be found", and the readme only describes what landed.
    func testRoomReadmeOnlyDescribesWhatWasCopied() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let old = Rooms.folder
        Rooms.folder = temp.appendingPathComponent("Rooms")
        let id = UUID()
        let dir = Rooms.folder.appendingPathComponent(id.uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dir.appendingPathComponent("room.png").path)
            Rooms.folder = old
            try? fm.removeItem(at: temp)
        }
        for f in ["room.png", "desk.png"] { try Data(f.utf8).write(to: dir.appendingPathComponent(f)) }
        let room = Room(id: id, name: "Office", made: Date(timeIntervalSince1970: 1_800_000_000), frame: .init(x: 0.2, y: 0.17, width: 0.6, height: 0.6),
                        desk: 0.8, camera: .init(width: 1920, height: 1440), size: .medium, words: "An office", model: "nano-banana-2-1")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(room).write(to: dir.appendingPathComponent("room.json"))
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.appendingPathComponent("room.png").path)
        XCTAssertNotNil(Rooms.find(id))
        let movie = temp.appendingPathComponent("a.mov")
        try Data("m".utf8).write(to: movie)
        var t = Timeline()
        t.room = Timeline.RoomRef(id: id, name: "Office", at: 0)
        let s = RawPackage.Source(file: "a.mov", url: movie, length: 10, width: 1920, height: 1080)
        let package = RawPackage(name: "REC_1", title: "T", fps: 30, size: CGSize(width: 1920, height: 1080), videos: [s], audios: [], screens: [],
                                 parts: [.init(video: "a.mov", audio: nil, screen: nil, start: 0, end: 1, at: 0, heard: [])], edit: t, transcript: nil)
        let out = try package.write(in: temp.appendingPathComponent("out"))
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: out.appendingPathComponent("room").path)), ["desk.png", "room.json"])
        let readme = try String(contentsOf: out.appendingPathComponent("README.txt"))
        XCTAssertTrue(readme.contains("desk.png is the room's desk"), readme)
        XCTAssertTrue(readme.contains("room.json says how"), readme)
        XCTAssertFalse(readme.contains("room.png is the picture"), readme)
        XCTAssertTrue(readme.contains("Could not be found, and is not in here:\n    room/room.png"), readme)
    }
}
