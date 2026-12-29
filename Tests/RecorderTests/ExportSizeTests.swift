import AppKit
import AVFoundation
@testable import Document
@testable import Interop
@testable import Recorder
@testable import Render
import SwiftUI
import XCTest

/// Same as camera, 1080p and 4K: the same video, drawn again at each size from the recordings. Set SIZE_SHOTS to a folder to look at the pictures.
@MainActor
final class ExportSizeTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("sizes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    nonisolated private static let hd = CGSize(width: 1920, height: 1080), sharp = CGSize(width: 2880, height: 1800), key = "REC_1.mov"

    private func timeline(_ frame: FrameShape, _ scene: SceneLayout) -> Timeline {
        var t = Timeline(); t.frame = frame; t.scenes = [Self.key: [.init(at: 0, scene: scene)]]
        return t
    }
    private func export(_ media: EditMedia, _ t: Timeline, _ size: ExportSize, _ kind: ExportKind = .mp4) async throws -> URL {
        let session = try kind.session(media, t, size: size)
        await session.export()
        XCTAssertEqual(session.status, .completed, "\(size) \(String(describing: session.error))")
        return try XCTUnwrap(session.outputURL)
    }
    private func save(_ image: CGImage, _ name: String) throws {
        guard let out = ProcessInfo.processInfo.environment["SIZE_SHOTS"] else { return }
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
    /// How far apart two pictures are when both are made small: the average, and the share of pixels that are clearly another color. 0 to 255.
    private func apart(_ a: CGImage, _ b: CGImage) -> (mean: Double, off: Double) {
        let w = 320, h = max(2, 320 * a.height / a.width), x = SizedTakes.bytes(a, w, h), y = SizedTakes.bytes(b, w, h)
        var sum = 0, off = 0
        for i in stride(from: 0, to: x.count, by: 4) {
            let d = max(abs(Int(x[i]) - Int(y[i])), abs(Int(x[i + 1]) - Int(y[i + 1])), abs(Int(x[i + 2]) - Int(y[i + 2])))
            sum += d; if d > 60 { off += 1 }
        }
        return (Double(sum) / Double(w * h), Double(off) / Double(w * h))
    }
    /// Pixels in the colors of the two checkerboards.
    private func secrets(_ image: CGImage) -> Int {
        let w = 960, h = w * image.height / image.width, p = SizedTakes.bytes(image, w, h)
        var n = 0
        for i in stride(from: 0, to: p.count, by: 4) {
            let r = Int(p[i]), g = Int(p[i + 1]), b = Int(p[i + 2])
            if r > 190 && b > 190 && g < 90 || g > 190 && r < 90 && b < 90 || r > 190 && g > 190 && b < 90 || b > 190 && r < 90 && g < 90 { n += 1 }
        }
        return n
    }

    // MARK: Sizes

    func testTheSizes() {
        func s(_ w: Double, _ h: Double) -> CGSize { CGSize(width: w, height: h) }
        for (frame, hd, uhd) in [(s(1920, 1080), s(1920, 1080), s(3840, 2160)), (s(1080, 1920), s(1080, 1920), s(2160, 3840)), (s(1080, 1080), s(1080, 1080), s(2160, 2160)),
                                 (s(1440, 1080), s(1440, 1080), s(2880, 2160)), (s(3840, 2160), s(1920, 1080), s(3840, 2160)), (s(1280, 720), s(1920, 1080), s(3840, 2160)),
                                 (s(2560, 1080), s(1920, 810), s(3840, 1620)), (s(1920, 1296), s(1600, 1080), s(3200, 2160))] {
            XCTAssertEqual(ExportSize.camera.size(of: frame), frame)
            XCTAssertEqual(ExportSize.hd.size(of: frame), hd)
            XCTAssertEqual(ExportSize.uhd.size(of: frame), uhd)
        }
        for w in stride(from: 300.0, to: 5000, by: 137) { for h in stride(from: 300.0, to: 5000, by: 171) { for size in [ExportSize.hd, .uhd] {
            let out = size.size(of: s(w, h)), long = size == .hd ? 1920.0 : 3840
            XCTAssertEqual(out.width.truncatingRemainder(dividingBy: 2), 0); XCTAssertEqual(out.height.truncatingRemainder(dividingBy: 2), 0)
            XCTAssertLessThanOrEqual(max(out.width, out.height), long); XCTAssertLessThanOrEqual(min(out.width, out.height), long * 9 / 16)
            XCTAssertEqual(out.width / out.height, w / h, accuracy: w / h * 0.012, "its shape is kept")
        } } }
    }

    func testItIsRememberedAndStartsAsTheCamera() throws {
        let name = "sizes-\(UUID().uuidString)", d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        XCTAssertEqual(ExportSize.saved(d), .camera)
        for s in ExportSize.allCases { s.save(d); XCTAssertEqual(ExportSize.saved(d), s) }
        d.set("8K from later", forKey: ExportSize.key)
        XCTAssertEqual(ExportSize.saved(d), .camera, "one this version doesn't know")
    }

    /// An edit with nothing drawn is still passed through as it is, and a size the camera already has changes nothing about how it's made.
    func testSameAsCameraIsMadeAsBefore() async throws {
        let movie = try await SizedTakes.make(dir, camera: Self.hd, screen: nil, seconds: 1), (media, t) = try await SizedTakes.open(movie, Timeline())
        func built(_ s: ExportSize) throws -> EditMedia.Built { try media.build(t, pieces: media.pieces(t), picture: true, voice: true, size: s) }
        XCTAssertNil(try built(.camera).video); XCTAssertNil(try built(.hd).video)
        XCTAssertEqual(try built(.uhd).video?.renderSize, CGSize(width: 3840, height: 2160))
        XCTAssertEqual(try ExportKind.mp4.session(media, t).videoComposition?.renderSize, nil)
        XCTAssertNil(try ExportKind.voice.session(media, t, size: .uhd).videoComposition)
    }

    // MARK: The same picture at every size

    /// Every frame shape and kind of layout, with captions, a picture, a round mask, a zoom and a transition. The video has exactly the size that was picked, and looks the same made small.
    func testEveryShapeLooksTheSameAtEverySize() async throws {
        let has: [CardSource] = [.me, .screen(0)]
        for (name, camera, shape) in [("wide", Self.hd, FrameShape.wide), ("vertical", Self.hd, .tall), ("vertical-camera", CGSize(width: 1080, height: 1920), .native), ("square", CGSize(width: 1080, height: 1080), .native)] {
            let d = dir.appendingPathComponent(name), movie = try await SizedTakes.make(d, camera: camera, screen: Self.sharp, seconds: 4)
            try SizedTakes.logo(d)
            for (layout, scene) in [("over", SceneLayout().inMode(.overlay, shape)), ("behind", SceneLayout().inMode(.background, shape)), ("beside", SceneLayout().arranged(.beside, has: has, shape)), ("round", SceneLayout().arranged(.round, has: has, shape))] {
                var t = timeline(shape, scene)
                t.layers = SizedTakes.layers()
                t.blurs = [Blur(.oval, box: .init(x: 0.35, y: 0.45, width: 0.25, height: 0.2), from: 0, to: 4)]
                let (media, u) = try await SizedTakes.open(movie, t)
                let first = try await export(media, u, .camera)
                for size in [ExportSize.hd, .uhd] {
                    let url = try await export(media, u, size), want = size.size(of: media.frameSize(u))
                    for at in [1.0, 2.5, 3.3] {
                        let a = try await SizedTakes.frame(first, at), b = try await SizedTakes.frame(url, at), d = apart(a, b)
                        XCTAssertEqual(CGSize(width: b.width, height: b.height), want, "\(name) \(layout)")
                        XCTAssertEqual(want, media.videoSize(u, size))
                        // The Mac's encoder rounds plain areas a little differently each time: 2.5 mostly, up to 4.4 seen. A wrong moment is 95 and more, and a move of half a percent fails `off`.
                        XCTAssertLessThan(d.mean, 5.5, "\(name) \(layout) \(size) \(at)"); XCTAssertLessThan(d.off, 0.004, "\(name) \(layout) \(size) \(at)")
                        if at == 1 { try save(a, "\(name)-\(layout)-camera") }
                        try save(b, "\(name)-\(layout)-\(size)-\(at)")
                    }
                }
            }
        }
    }

    /// A frame expansion, lying and standing: the same picture, and the take's own picture inside it as sharp as it shows.
    func testFrameExpansions() async throws {
        for (name, camera, tall) in [("room-wide", Self.hd, false), ("room-vertical", CGSize(width: 1080, height: 1920), true)] {
            let d = dir.appendingPathComponent(name), movie = try await SizedTakes.make(d, camera: camera, screen: Self.sharp, seconds: 4)
            try SizedTakes.logo(d)
            var t = timeline(.native, SceneLayout().inMode(.overlay, .native))
            t.layers = SizedTakes.layers(); t.blurs = [Blur(.box, box: .init(x: 0.35, y: 0.35, width: 0.2, height: 0.2), from: 0, to: 4)]
            let (media, u) = try await SizedTakes.open(movie, t, room: SizedTakes.room(tall: tall))
            XCTAssertNotNil(media.room(u))
            let first = try await SizedTakes.frame(try await export(media, u, .camera), 1)
            try save(first, "\(name)-camera")
            for size in [ExportSize.hd, .uhd] {
                let b = try await SizedTakes.frame(try await export(media, u, size), 1), d = apart(first, b)
                XCTAssertEqual(CGSize(width: b.width, height: b.height), size.size(of: RoomCanvas.size(tall: tall)))
                XCTAssertLessThan(d.mean, 2.5, "\(name) \(size)"); XCTAssertLessThan(d.off, 0.004, "\(name) \(size)")
                try save(b, "\(name)-\(size)")
            }
        }
    }

    // MARK: Detail

    /// How far a part of an exported picture is from the screen as it was recorded, 0 to 255. `shown`: where the whole screen is in the frame, as shares of it.
    private func lost(_ image: CGImage, _ part: CGRect, _ shown: CGRect) throws -> Double {
        let w = Int(part.width * 3840), h = Int(part.height * 2160)
        func cut(_ i: CGImage, _ r: CGRect) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: w * h * 4)
            let c = CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.interpolationQuality = .high
            let kx = Double(w) / r.width, ky = Double(h) / r.height
            c.draw(i, in: CGRect(x: -r.minX * kx, y: -(1 - r.maxY) * ky, width: kx, height: ky))
            return p
        }
        let a = cut(image, part), b = cut(SizedTakes.screen(Self.sharp), CGRect(x: (part.minX - shown.minX) / shown.width, y: (part.minY - shown.minY) / shown.height, width: part.width / shown.width, height: part.height / shown.height))
        var sum = 0.0
        for i in stride(from: 1, to: a.count, by: 4) { let d = Double(a[i]) - Double(b[i]); sum += d * d }
        return (sum / Double(w * h)).squareRoot()
    }

    /// A 1080p camera and a screen of 2880 x 1800, full of small text: 4K is much closer to what was recorded, so it is drawn from the recording and not from a small picture made larger.
    func testFourKKeepsTheScreensText() async throws {
        let movie = try await SizedTakes.make(dir, camera: Self.hd, screen: Self.sharp, seconds: 2)
        for (name, room) in [("text", nil), ("text-room", SizedTakes.room())] as [(String, RoomLook?)] {
            var scene = SceneLayout().inMode(room == nil ? .background : .overlay, .wide)
            scene.box = room == nil ? .init(x: 0.9, y: 0.88, width: 0.16) : .init(x: 0.5, y: 0.5, width: 0.9)
            let (media, t) = try await SizedTakes.open(movie, timeline(.wide, scene), room: room)
            var shown = try XCTUnwrap(scene.places(in: Self.hd) { $0 == .me ? Self.hd : Self.sharp }.first { $0.source.isScreen }).picture
            shown = CGRect(x: shown.minX / 1920, y: shown.minY / 1080, width: shown.width / 1920, height: shown.height / 1080)
            if let room { let a = SceneCompositor.roomArea(camera: Self.hd, place: room.place, size: room.size); shown = CGRect(x: a.minX + shown.minX * a.width, y: a.minY + shown.minY * a.height, width: shown.width * a.width, height: shown.height * a.height) }
            // On the text alone.
            let part = CGRect(x: shown.minX + shown.width * 0.1, y: shown.minY + shown.height * 0.1, width: shown.width * 0.4, height: shown.height * 0.3)
            var got: [ExportSize: Double] = [:]
            for size in ExportSize.allCases {
                let image = try await SizedTakes.frame(try await export(media, t, size), 1)
                got[size] = try lost(image, part, shown)
                let r = CGRect(x: part.minX * Double(image.width), y: part.minY * Double(image.height), width: part.width * Double(image.width) / 2, height: part.height * Double(image.height) / 2).integral
                try save(try XCTUnwrap(image.cropping(to: r)), "\(name)-crop-\(size)"); try save(image, "\(name)-\(size)")
            }
            print("DETAIL", name, got.map { "\($0.key) \($0.value)" }.sorted())
            XCTAssertLessThan(got[.uhd]!, got[.camera]! * (room == nil ? 0.6 : 0.92), "\(name): in a frame expansion it shows only 1.2 times as big")
            if room == nil { XCTAssertEqual(got[.hd]!, got[.camera]!, accuracy: 0.5, "the camera is 1080p already") }
        }
    }

    /// Over text on the screen and over the face, plain and following a changed layout, in every shape: nothing shows at any size, and without them it does.
    func testMasksCoverAtEverySize() async throws {
        for (name, camera, shape) in [("wide", Self.hd, FrameShape.wide), ("vertical", Self.hd, .tall), ("square", CGSize(width: 1080, height: 1080), .native)] {
            let d = dir.appendingPathComponent("m-" + name), movie = try await SizedTakes.make(d, camera: camera, screen: Self.sharp, seconds: 2)
            let old = SceneLayout().arranged(.beside, has: [.me, .screen(0)], shape), new = SceneLayout().arranged(.beside, has: [.me, .screen(0)], shape).with(.screen(0)) { $0.box = .init(x: 0.45, y: 0.4, width: 0.8) }
            for room in [false, true] {
                // In a frame expansion the take's layout has you behind the screen.
                let floating = SceneLayout().inMode(.overlay, shape), was = room ? floating : old, now = room ? floating : new
                let look = room ? SizedTakes.room() : nil
                if room, shape != .wide { continue }
                let (media, t) = try await SizedTakes.open(movie, timeline(shape, now), room: look)
                let area = room ? camera : media.frameSize(t), places = was.places(in: area) { $0 == .me ? camera : Self.sharp }
                func over(_ s: CardSource) throws -> Blur {
                    let p = try XCTUnwrap(places.first { $0.source == s }).picture, r = (s == .me ? SizedTakes.onMe : SizedTakes.onScreen).insetBy(dx: -0.02, dy: -0.02)
                    var b = Blur(.box, box: .init(x: (p.minX + r.minX * p.width) / area.width, y: (p.minY + r.minY * p.height) / area.height, width: r.width * p.width / area.width, height: r.height * p.height / area.height), from: 0, to: 2)
                    if !room { b.follows = .init(layouts: [Self.key: [.init(at: 0, scene: was)]], start: 0, end: 2) }
                    return b
                }
                var masked = t
                masked.blurs = [try over(.me), try over(.screen(0))]
                for size in ExportSize.allCases {
                    let bare = try await SizedTakes.frame(try await export(media, t, size), 1), image = try await SizedTakes.frame(try await export(media, masked, size), 1)
                    XCTAssertGreaterThan(secrets(bare), 300, "\(name) \(size) \(room): it is there without the mask")
                    XCTAssertLessThan(secrets(image), 5, "\(name) \(size) \(room)")
                    try save(image, "masks-\(name)\(room ? "-room" : "")-\(size)")
                }
            }
        }
    }

    // MARK: What it says

    func testItOnlyPromisesDetailThatIsThere() async throws {
        func gain(_ name: String, _ camera: CGSize, _ screen: CGSize?, _ scene: SceneLayout, _ shape: FrameShape = .wide, room: RoomLook? = nil) async throws -> SizeGain {
            let d = dir.appendingPathComponent(name), movie = try await SizedTakes.make(d, camera: camera, screen: screen, seconds: 1)
            let (media, u) = try await SizedTakes.open(movie, timeline(shape, scene), room: room)
            return media.sizeGain(u)
        }
        let behind = SceneLayout().inMode(.background, .wide), over = SceneLayout().inMode(.overlay, .wide), uhd = CGSize(width: 3840, height: 2160)
        let sharper = try await gain("a", Self.hd, Self.sharp, behind)
        XCTAssertEqual(sharper.line, "Your screen is sharper than your camera. 4K keeps its text sharper."); XCTAssertEqual(sharper.best, .uhd)
        let hidden = try await gain("b", Self.hd, Self.sharp, SceneLayout())
        XCTAssertEqual(hidden.line, "Nothing in this take has more detail. 4K only makes the file bigger.", "the screen isn't shown"); XCTAssertNil(hidden.best)
        let none = try await gain("c", Self.hd, nil, SceneLayout())
        XCTAssertEqual(none.line, hidden.line)
        let small = try await gain("d", CGSize(width: 1280, height: 720), nil, SceneLayout(), .native)
        XCTAssertEqual(small.line, "Nothing in this take has more detail. 1080p and 4K only make the file bigger.")
        let enough = try await gain("e", uhd, Self.sharp, behind)
        XCTAssertFalse(enough.helpsScreen, "at the camera's 4K all of the screen shows already")
        let shrunk = try await gain("f", Self.hd, Self.hd, over)
        XCTAssertEqual(shrunk.line, "Your screen shows smaller than it was recorded. 4K keeps its text sharper.")
        let some = try await gain("g", CGSize(width: 1280, height: 720), Self.hd, behind, .native)
        XCTAssertEqual(some.line, "Your screen is sharper than your camera. 1080p keeps its text sharper.")
        let same = try await gain("h", uhd, nil, SceneLayout())
        XCTAssertNil(same.line, "4K already, and there is nothing to say")
        let expanded = try await gain("i", Self.hd, Self.sharp, over, room: SizedTakes.room())
        XCTAssertTrue(expanded.helpsScreen, "made at the camera's size first, unless a size is picked")
        XCTAssertEqual(ExportSizeMenu.words(.uhd, sharper.frame), "4K, 3840 x 2160")
        XCTAssertEqual(ExportSizeMenu.words(.camera, sharper.frame), "Same as camera, 1920 x 1080")
        try shot(sharper, "menu-sharper-screen"); try shot(hidden, "menu-nothing-more"); try shot(small, "menu-small-camera")
    }

    /// The rows of the Size menu, drawn as a list, because a menu can't be drawn without opening it on the screen.
    private func shot(_ gain: SizeGain, _ name: String) throws {
        for picked in [ExportSize.camera, .uhd] {
            let view = VStack(alignment: .leading, spacing: 8) {
                Text("Size: \(ExportSizeMenu.words(picked, gain.frame))").bold()
                ForEach(ExportSize.allCases) { Text(($0 == picked ? "\u{2713} " : "    ") + ExportSizeMenu.words($0, gain.frame)) }
                if let line = gain.line { Divider(); Text(line).foregroundStyle(.secondary) }
            }
            .padding(14).frame(width: 480, alignment: .leading).background(Color(white: 0.16)).environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: view); r.scale = 2
            try save(try XCTUnwrap(r.cgImage), "\(name)-\(picked)")
        }
    }

    // MARK: Ending early

    private func ended(_ job: ExportJob) async throws { for _ in 0..<1200 where job.running { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertFalse(job.running) }

    func testACancelledExportLeavesNothing() async throws {
        let movie = try await SizedTakes.make(dir, camera: Self.hd, screen: Self.sharp, seconds: 20), (media, t) = try await SizedTakes.open(movie, timeline(.wide, SceneLayout().inMode(.background, .wide)))
        let before = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        let job = ExportJob(try ExportKind.mp4.session(media, t, size: .uhd), name: "REC_1")
        for _ in 0..<200 where job.progress < 0.05 && job.running { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(job.running, "it is under way")
        job.cancel()
        try await ended(job)
        XCTAssertEqual(job.problem, "Export cancelled."); XCTAssertNil(job.done)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(), before, "nothing half made is left, and the recordings are there")
        let again = ExportJob(try ExportKind.mp4.session(media, t), name: "REC_1")
        try await ended(again)
        XCTAssertNotNil(again.done, "and it can be made after that")
    }

    /// On a disk of its own, a file of 3 MB, that is full before the video is done.
    func testADiskWithoutRoomSaysSo() async throws {
        let movie = try await SizedTakes.make(dir.appendingPathComponent("t"), camera: Self.hd, screen: Self.sharp, seconds: 12)
        var t = timeline(.wide, SceneLayout().inMode(.background, .wide)); t.scenes?[Self.key] = (0..<60).map { i in .init(at: Double(i) / 5, scene: SceneLayout().inMode(i % 2 == 0 ? .background : .overlay, .wide)) }
        let (media, u) = try await SizedTakes.open(movie, t)
        let image = dir.appendingPathComponent("small.dmg"), disk = dir.appendingPathComponent("disk")
        func run(_ arguments: [String]) throws -> Int32 {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = arguments
            (p.standardOutput, p.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
            try p.run(); p.waitUntilExit(); return p.terminationStatus
        }
        try XCTSkipUnless(try run(["create", "-size", "3m", "-fs", "HFS+", "-volname", "small", image.path]) == 0, "this Mac can't make a small disk")
        try XCTSkipUnless(try run(["attach", image.path, "-nobrowse", "-noautoopen", "-mountpoint", disk.path]) == 0, "this Mac can't open a small disk")
        defer { _ = try? run(["detach", disk.path, "-force"]) }
        let before = try FileManager.default.contentsOfDirectory(atPath: disk.path).sorted(), session = try ExportKind.mp4.session(media, u, size: .uhd)
        session.outputURL = disk.appendingPathComponent("out.mp4")
        let job = ExportJob(session, name: "REC_1")
        try await ended(job)
        XCTAssertNil(job.done)
        XCTAssertEqual(job.problem, "There isn't enough room on that disk for the video. Nothing was saved.", String(describing: session.error))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: disk.path).sorted(), before, "nothing half made is left")
    }

    // MARK: Every way to make a finished video

    /// The app's own export, and Everyone together in Separate Tracks, are made at the size that was picked.
    func testEveryFinishedVideoHasTheSize() async throws {
        let movie = try await DrawnTakes.make(dir, 1, title: "Mine", wide: true, seconds: 3)
        let model = AppModel.shared, picked = model.exportSize
        // The notice of a finished save would lie over the picture in the tests after this one.
        defer { model.exportSize = picked; model.saving = nil; model.export = nil }
        model.exportSize = .hd
        XCTAssertEqual(ExportSize.saved(.standard), .hd)
        let tracks = try await AppModel.tracks(of: movie)
        XCTAssertEqual(tracks.tracks.first { $0.kind == .everyone }?.size, Self.hd, "the list says what you'll get")
        XCTAssertEqual(tracks.tracks.first { $0.kind == .camera }?.size, CGSize(width: 1280, height: 720), "the camera's file is as recorded")
        let out = dir.appendingPathComponent("saved"); try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        model.saveTo([await TakeLibrary.item(movie)], folder: out, listed: false)
        for _ in 0..<600 where model.saving?.running != false { try await Task.sleep(for: .milliseconds(50)) }
        let url = try XCTUnwrap(model.saving?.done.first, "\(String(describing: model.saving?.problems))"), image = try await SizedTakes.frame(url, 1)
        XCTAssertEqual(CGSize(width: image.width, height: image.height), Self.hd)
    }
}
