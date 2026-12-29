import AppKit
import AVFoundation
@testable import Call
@testable import Capture
@testable import Document
@testable import Recorder
import SwiftUI
import Transcription
import XCTest

/// Made-up takes with a drawn person, so pictures of the window show nobody real.
enum DrawnTakes {
    static let words = "Okay so um the first camera I bought was the wrong one. That's the, that's the thing nobody tells you. Nobody tells you the light matters more. So before you spend anything, turn your desk to face a window, and film ten takes there. You know, then watch them back with the sound off. If you still look good, keep the camera you have."

    static func make(_ dir: URL, _ n: Int, title: String, wide: Bool, seconds: Double = 24, project: String = "Inbox", draw: ((CGContext, CGSize, Double) -> Void)? = nil) async throws -> URL {
        let package = Package.url(project, in: dir), media = package.appendingPathComponent("media")
        if !FileManager.default.fileExists(atPath: package.path) { try Package.create(package) }
        let name = String(format: "REC_202612%02d_0912%02d", 1 + n % 14, n % 60), movie = media.appendingPathComponent("\(name).mov")
        let size = wide ? CGSize(width: 1280, height: 720) : CGSize(width: 720, height: 1280)
        let w = try AVAssetWriter(outputURL: movie, fileType: .mov)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        let adapt = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
        w.add(v)
        // A writer that stopped has a pool that crashes, and a crash skips every test after it. This way only one test fails, and says why.
        func working() throws { if w.status != .writing { throw w.error ?? CocoaError(.fileWriteUnknown) } }
        w.startWriting()
        try working()
        w.startSession(atSourceTime: .zero)
        for i in 0..<Int(seconds * 2) {
            while !v.isReadyForMoreMediaData { try working(); try await Task.sleep(for: .milliseconds(1)) }
            try working()
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adapt.pixelBufferPool), &out)
            let frame = try XCTUnwrap(out)
            CVPixelBufferLockBaseAddress(frame, [])
            let c = try XCTUnwrap(CGContext(data: CVPixelBufferGetBaseAddress(frame), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                            bytesPerRow: CVPixelBufferGetBytesPerRow(frame), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
            if let draw { draw(c, size, Double(i) / 2) } else { person(c, size, hue: Double((n * 37) % 100) / 100, sway: sin(Double(i) / 3) * 6) }
            CVPixelBufferUnlockBaseAddress(frame, [])
            adapt.append(frame, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 2))
        }
        v.markAsFinished()
        w.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        await w.finishWriting()
        XCTAssertEqual(w.status, .completed)
        var sound: [Float] = []
        for i in 0..<Int(seconds * 48000) {
            let t = Double(i) / 48000, loud = max(0, sin(t * 2.1)) * abs(sin(t * 9))
            sound.append(Float(0.3 * sin(t * 900) * loud))
        }
        let wav = try SoundFixture.wav(sound, in: media, name: "\(name).WAV")
        let all = words.split(separator: " ").map(String.init), each = (seconds - 1) / Double(all.count)
        var said: [Word] = []
        for (i, text) in all.enumerated() {
            let start: Double = 0.4 + Double(i) * each
            said.append(Word(text: text, start: start, end: start + each * 0.85))
        }
        Transcript.save(said, for: wav)
        var edit = Edit()
        edit.title = title
        try edit.save(for: movie)
        return movie
    }

    /// Someone with a face that a face finder finds, drawn with their chin at `chin`, from the top left, and a face `tall`, as shares of the picture.
    enum Who { case first, second }

    static func face(_ c: CGContext, _ s: CGSize, chin: CGPoint, tall: Double, as who: Who = .first) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, a])! }
        func shade(_ a: CGColor, _ b: CGColor) -> CGGradient { CGGradient(colorsSpace: space, colors: [a, b] as CFArray, locations: nil)! }
        c.drawLinearGradient(shade(who == .first ? color(0.16, 0.2, 0.27) : color(0.36, 0.22, 0.2), who == .first ? color(0.42, 0.47, 0.52) : color(0.72, 0.52, 0.42)), start: .zero, end: CGPoint(x: s.width, y: s.height), options: [])
        let f = tall * s.height * 1.25, x = chin.x * s.width, y = (1 - chin.y) * s.height, w = f * 0.72
        func at(_ dx: Double, _ dy: Double, _ rw: Double, _ rh: Double) -> CGRect { CGRect(x: x + dx * w - rw * w / 2, y: y + dy * f - rh * f / 2, width: rw * w, height: rh * f) }
        // Shoulders, neck, hair behind.
        let hair = who == .first ? color(0.17, 0.11, 0.08) : color(0.1, 0.07, 0.08)
        if who == .second { c.setFillColor(hair); c.addPath(CGPath(roundedRect: at(0, 0.32, 1.34, 1.5), cornerWidth: w * 0.6, cornerHeight: w * 0.6, transform: nil)); c.fillPath() }
        c.setFillColor(who == .first ? color(0.13, 0.3, 0.36) : color(0.86, 0.66, 0.3))
        c.addPath(CGPath(roundedRect: CGRect(x: x - w * 1.35, y: y - f * 2.6, width: w * 2.7, height: f * 2.35), cornerWidth: w * 0.6, cornerHeight: w * 0.6, transform: nil)); c.fillPath()
        c.setFillColor(color(0.66, 0.46, 0.36)); c.fill(at(0, -0.12, 0.46, 0.5))
        c.setFillColor(hair); c.fillEllipse(in: at(0, 0.62, 1.16, 1.0))
        // The face, lit from one side.
        c.saveGState()
        let oval = CGMutablePath()
        oval.addEllipse(in: at(0, 0.5, 1, 1))
        c.addPath(oval); c.clip()
        c.drawLinearGradient(shade(color(0.93, 0.74, 0.62), color(0.74, 0.53, 0.42)), start: CGPoint(x: x - w / 2, y: y + f), end: CGPoint(x: x + w / 2, y: y), options: [.drawsAfterEndLocation])
        c.setFillColor(hair); c.fillEllipse(in: at(-0.08, 1.02, 1.1, 0.42))
        c.restoreGState()
        for side in [-1.0, 1.0] {
            c.setFillColor(color(0.55, 0.36, 0.28, 0.35)); c.fillEllipse(in: at(side * 0.22, 0.56, 0.3, 0.13))
            c.setFillColor(color(0.97, 0.96, 0.94)); c.fillEllipse(in: at(side * 0.22, 0.55, 0.22, 0.07))
            c.setFillColor(color(0.22, 0.13, 0.08)); c.fillEllipse(in: at(side * 0.22, 0.55, 0.1, 0.068))
            c.setFillColor(color(0.03, 0.02, 0.02)); c.fillEllipse(in: at(side * 0.22, 0.55, 0.05, 0.035))
            c.setStrokeColor(color(0.2, 0.12, 0.08)); c.setLineWidth(f * 0.022); c.setLineCap(.round)
            c.move(to: CGPoint(x: x + side * 0.1 * w, y: y + 0.63 * f)); c.addQuadCurve(to: CGPoint(x: x + side * 0.36 * w, y: y + 0.625 * f), control: CGPoint(x: x + side * 0.24 * w, y: y + 0.67 * f)); c.strokePath()
        }
        c.setStrokeColor(color(0.55, 0.35, 0.27)); c.setLineWidth(f * 0.014)
        c.move(to: CGPoint(x: x + 0.03 * w, y: y + 0.54 * f)); c.addLine(to: CGPoint(x: x + 0.08 * w, y: y + 0.36 * f)); c.addLine(to: CGPoint(x: x - 0.05 * w, y: y + 0.345 * f)); c.strokePath()
        c.setFillColor(color(0.5, 0.3, 0.24, 0.6)); c.fillEllipse(in: at(0, 0.35, 0.2, 0.025))
        c.setFillColor(color(0.7, 0.32, 0.3)); c.fillEllipse(in: at(0, 0.205, 0.36, 0.075))
        c.setStrokeColor(color(0.35, 0.13, 0.12)); c.setLineWidth(f * 0.01)
        c.move(to: CGPoint(x: x - 0.17 * w, y: y + 0.21 * f)); c.addQuadCurve(to: CGPoint(x: x + 0.17 * w, y: y + 0.21 * f), control: CGPoint(x: x, y: y + 0.185 * f)); c.strokePath()
    }

    static func person(_ c: CGContext, _ s: CGSize, hue: Double, sway: Double) {
        func color(_ h: Double, _ sat: Double, _ b: Double) -> CGColor { NSColor(hue: h.truncatingRemainder(dividingBy: 1), saturation: sat, brightness: b, alpha: 1).usingColorSpace(.sRGB)!.cgColor }
        let k = min(s.width, s.height) / 720, x = s.width / 2 + sway, base = s.height * 0.1
        c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [color(hue, 0.35, 0.35), color(hue + 0.08, 0.3, 0.72)] as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: s.width, y: s.height), options: [])
        c.setFillColor(color(hue + 0.12, 0.2, 0.9))  // a window
        c.fill(CGRect(x: s.width * 0.08, y: s.height * 0.5, width: s.width * 0.2, height: s.height * 0.36))
        c.setFillColor(color(hue + 0.5, 0.45, 0.45))
        c.addPath(CGPath(roundedRect: CGRect(x: x - 230 * k, y: -120 * k, width: 460 * k, height: base + 330 * k), cornerWidth: 150 * k, cornerHeight: 150 * k, transform: nil)); c.fillPath()
        c.setFillColor(color(0.07, 0.42, 0.78))
        c.fill(CGRect(x: x - 45 * k, y: base + 170 * k, width: 90 * k, height: 120 * k))
        c.fillEllipse(in: CGRect(x: x - 105 * k, y: base + 240 * k, width: 210 * k, height: 270 * k))
        c.setFillColor(color(0.06, 0.5, 0.2))
        c.addArc(center: CGPoint(x: x, y: base + 400 * k), radius: 116 * k, startAngle: 0, endAngle: .pi, clockwise: false); c.fillPath()
    }
}

/// Pictures of every room when RECORDER_SHOTS names a folder, and that each fits its window.
final class RoomShotsTests: XCTestCase {
    /// The Studio: alone, with a guest and a screen, waiting, the script, and the panel hidden. Each fits its window. The call is made up.
    @MainActor
    func testStudioShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel.shared, d = UserDefaults.standard, folder = FileManager.default.temporaryDirectory.appendingPathComponent("page-\(UUID().uuidString)")
        let was = [StudioPanel.tabKey, StudioPanel.hiddenKey, StudioPanel.widthKey, "studioBottom"].map { ($0, d.object(forKey: $0)) }, layout = model.prompter.layout
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("<!doctype html><body style='background:#345'>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let call = model.call, page = try XCTUnwrap(CallPage(files: folder)), root = folder.appendingPathComponent("takes"), before = (call.place, call.secret, call.hasSecret, call.ask, call.makePage), old = model.library.root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        call.place = { CallPlace(server: "wss://calls.example.com", key: "k", site: "https://guests.example.com") }
        (call.secret, call.hasSecret, call.ask, call.makePage) = ({ "hush" }, { true }, { _ in }, { _ in page })
        // Who is at the door of the room's link, as the call server would say.
        var atDoor: [String] = []
        // The first of them typed an email on the page, sealed for the host as the site does it.
        var typed: String?
        let read = model.rooms.read, copyText = model.rooms.copyText
        model.rooms.copyText = { _ in }
        model.rooms.read = { _ in
            await MainActor.run {
                let people = atDoor.enumerated().map { n, name in
                    let identity = "guest-AQIDBAUGBwg" + ["A", "Q", "g"][n]
                    var with = ["face": "aGk="]
                    if n == 0, let typed, let room = model.rooms.now?.room.id { with["mail"] = DoorSeal.seal(#"{"e":"\#(typed)"}"#, about: DoorSeal.about(room: room, identity: identity), secret: "hush") }
                    return ["identity": identity, "sid": "PA_\(n)", "name": name, "attributes": with] as [String: Any]
                }
                return try? JSONSerialization.data(withJSONObject: ["participants": people])
            }
        }
        model.library.use(root)
        defer {
            model.rooms.leave()
            call.leave()
            (model.rooms.read, model.rooms.copyText) = (read, copyText)
            (call.place, call.secret, call.hasSecret, call.ask, call.makePage) = before
            model.library.use(old)
            d.removeObject(forKey: "recordingsFolder")
            model.scene.screen.onChange?(nil, nil)
            model.prompter.layout = layout
            for (key, value) in was { d.set(value, forKey: key) }
            model.room = .record
            try? FileManager.default.removeItem(at: folder)
        }
        model.room = .podcast
        for (n, one) in ["Dana Levi", "Weekly show", "A very long name for a room with two guests", "Old room"].enumerated() {
            let id = try model.rooms.create(one)
            if n < 2 { _ = try model.rooms.add(email: "dana@example.com", name: "Dana Levi", to: id); _ = try model.rooms.add(email: "sam.with.a.long.address@example.com", name: "", to: id) }
            if n == 3 { model.rooms.close(id) }
        }
        let guests = [CallGuest(id: "a", name: "Dana Levi", quality: "poor"), CallGuest(id: "b", name: "Sam", camera: false, mic: false, canRecord: false)]
        for name in ["empty", "alone", "waiting", "guest", "script", "hidden", "narrow", "words", "folded", "asks", "back", "door", "calls"] {
            if name == "folded", let id = model.rooms.here {
                // The session log, by itself: a sheet isn't in the window's picture.
                model.rooms.rolls("REC_1"); model.rooms.paused(); model.rooms.stopped(thrown: false)
                model.call.onArrived(id, "a", "REC_1", false)
                let host = NSHostingView(rootView: SessionLogSheet(model: model, one: try XCTUnwrap(model.rooms.now)).kitSheet().background(Color(white: 0.15)).preferredColorScheme(.dark))
                host.frame = CGRect(origin: .zero, size: host.fittingSize)
                let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                try await Task.sleep(for: .seconds(0.5))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("studio-log.png"))
                window.close()
            }
            model.rooms.form = nil
            if name == "alone" { model.rooms.enter(try XCTUnwrap(model.rooms.all.first { $0.name == "Dana Levi" }?.id)) }
            if name == "guest" { guests.forEach { model.call.admit($0.id) } }
            if name == "waiting" || name == "guest" { model.call.page?.onMessage?(.state(CallState(room: .connected, guests: name == "guest" ? guests : []))) }
            if name == "asks", let here = model.rooms.now {
                // Dana is in, then drops out and is at the door again. Sam stays.
                let dana = here.room.invites[0], sam = here.room.invites[1], inside = CallGuest(id: sam.guest, name: "Sam", canRecord: true)
                for one in [dana, sam] { model.call.admit(one.guest) }
                model.call.page?.onMessage?(.state(CallState(room: .connected, guests: [CallGuest(id: dana.guest, name: "Dana Levi", canRecord: true), inside])))
                model.call.page?.onMessage?(.state(CallState(room: .connected, guests: [inside], waiting: [CallKnock(id: dana.guest, name: "Dana Levi", proof: GuestEmail.proof(dana.email, guest: dana.guest), visit: "PA_2")])))
                XCTAssertEqual(model.rooms.waiting.count, 1)
            }
            if name == "door", let here = model.rooms.here {
                model.rooms.copyLink(in: here)
                model.call.page?.onMessage?(.state(CallState(room: .connected, guests: model.call.state.guests)))
                atDoor = ["Sam", "", "Maximiliana von Hohenberg-Lichtenstein"]
                typed = "sam.someone@example.com"
                await model.rooms.lookAtDoor()
                for (n, one) in model.rooms.waiting.enumerated() where n != 1 {
                    let face = NSImage(size: NSSize(width: 160, height: 90), flipped: false) { area in
                        guard let c = NSGraphicsContext.current?.cgContext else { return false }
                        DrawnTakes.face(c, area.size, chin: CGPoint(x: 0.5, y: 0.75), tall: 0.5, as: n == 0 ? .first : .second)
                        return true
                    }
                    model.call.page?.onMessage?(.knock(guest: one.id, picture: try XCTUnwrap(face.tiffRepresentation)))
                }
                XCTAssertEqual(model.rooms.waiting.map(\.name), ["Sam", "Guest 1", "Maximiliana von Hohenberg-Lichtenstein"])
                XCTAssertEqual(model.rooms.says(model.rooms.waiting[0].id), typed)
                // What the room's menu has, as a list: an open menu isn't in a picture.
                let host = NSHostingView(rootView: VStack(alignment: .leading) { LinkItems(model: model, rooms: model.rooms, one: try! XCTUnwrap(model.rooms.now)) }.padding(20).background(Color(white: 0.9)))
                host.frame = CGRect(origin: .zero, size: host.fittingSize)
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("studio-menu.png"))
            }
            if name == "calls" { model.rooms.form = model.rooms.here.map { .calls($0) }; call.hasSecret = { false } }
            if name == "guest" { model.scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil) }
            d.set(name == "script" || name == "asks" ? "script" : "people", forKey: StudioPanel.tabKey)
            d.set(name == "hidden", forKey: StudioPanel.hiddenKey)
            d.set(name == "narrow" ? EditorColumns.least : 0, forKey: StudioPanel.widthKey)
            d.set(["words": 1, "folded": 2][name] ?? 0, forKey: "studioBottom")
            for size in [Fit.smallest, CGSize(width: 1440, height: 900)] {
                let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
                let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
                XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, "\(size) \(name)")
                XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, "\(size) \(name)")
                let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(0.7))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("studio-\(name)-\(Int(size.width)).png"))
                window.close()
            }
        }
    }

    @MainActor
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rooms-\(UUID().uuidString)"), model = AppModel.shared
        defer { try? FileManager.default.removeItem(at: dir); UserDefaults.standard.removeObject(forKey: "recordingsFolder") }
        let titles = ["The wrong first camera", "Desk by the window", "Why your takes feel slow, and the one thing that fixes it every time", "Ten takes a day", "Light before lens", "Talking to nobody", "The sound off test", "One idea per video", "Start in the middle", "Say it twice"]
        var first: URL?, wide: URL?
        for (n, title) in titles.enumerated() {
            let movie = try await DrawnTakes.make(dir, n + 1, title: title, wide: n % 4 == 1, seconds: n < 2 ? 24 : Double(4 + n * 3))
            if n == 0 { first = movie } else if n == 1 { wide = movie }
        }
        let exports = dir.appendingPathComponent("Inbox.ftc/exports")
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        for v in 1...2 { try Data().write(to: exports.appendingPathComponent("\(first!.deletingPathExtension().lastPathComponent)_edit_v\(v).mp4")) }
        model.library.use(dir)
        for _ in 0..<100 where model.library.pictures.count < titles.count { try await Task.sleep(for: .milliseconds(50)) }
        UserDefaults.standard.set("transcript", forKey: "editTab")
        defer { UserDefaults.standard.removeObject(forKey: "editTab"); model.edit = nil; model.room = .record; Look.shared.pick(.dusk) }
        let only = ProcessInfo.processInfo.environment["RECORDER_ROOM"]
        let all = ProcessInfo.processInfo.environment["RECORDER_ALL"] != nil
        var edits: [String: EditorModel] = [:]
        for (key, url) in [("edit", first!), ("wide", wide!)] {
            let edit = EditorModel(await TakeLibrary.item(url))
            for _ in 0..<200 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
            edit.seek(1); edit.markIn(); edit.seek(2.4); edit.markOut()
            edit.seek(5); edit.markIn(); edit.seek(6.5); edit.markOut()
            edit.seek(9)
            edits[key] = edit
        }
        // An export that went wrong, with a long reason.
        let session = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: try XCTUnwrap(model.library.shown.first).movie), presetName: AVAssetExportPresetPassthrough))
        session.outputURL = URL(fileURLWithPath: "/no/such/folder/video.mov")
        session.outputFileType = .mov
        let failed = ExportJob(session, name: "x")
        for _ in 0..<200 where failed.running { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertNotNil(failed.problem)
        defer { model.export = nil }
        for wallpaper in all ? Wallpaper.allCases.filter({ $0 != .own }) : [.dusk] {
            Look.shared.pick(wallpaper)
            for size in all && wallpaper == .dusk ? [Fit.smallest, CGSize(width: 1180, height: 760), CGSize(width: 1440, height: 900), CGSize(width: 2560, height: 1440)] : [CGSize(width: 1440, height: 900)] {
                for room in ["record", "podcast", "problem", "takes", "picked", "edit", "wide", "items", "color", "sound", "overlays", "export", "help"] where only == nil || only == room {
                    let tab = ["items": "cuts", "color": "color", "sound": "sound", "overlays": "overlays"][room]
                    UserDefaults.standard.set(tab ?? "transcript", forKey: "editTab")
                    model.edit = edits[tab == nil && room != "export" ? room : "wide"]
                    model.problem = room == "problem" ? "The camera stopped sending its picture. Your sound is still being saved." : nil
                    if room == "picked" { model.pickAll() } else { model.pickNone() }
                    model.room = room == "podcast" ? .podcast : ["record", "help", "problem"].contains(room) ? .record : .cutting
                    // With a call shared, as far as the room can tell.
                    if room == "podcast" { model.scene.screen.onPicked?(ScreenPick(app: "us.zoom.xos")); model.scene.screen.onChange?(CGSize(width: 1600, height: 1000), nil) }
                    model.showHelp = room == "help"
                    model.export = room == "export" ? failed : nil
                    let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
                    let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
                    XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, "\(size) \(room)")
                    XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, "\(size) \(room)")
                    let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
                    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    window.appearance = NSAppearance(named: .darkAqua)
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .seconds(0.9))
                    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("room-\(room)-\(wallpaper.rawValue)-\(Int(size.width)).png"))
                    window.close()
                    if room == "podcast" { model.scene.screen.onChange?(nil, nil) }
                }
            }
        }
        model.showHelp = false
        model.problem = nil
        model.pickNone()
        Look.shared.pick(.dusk)
        let was = UserDefaults.standard.string(forKey: SettingsTab.key)
        defer { UserDefaults.standard.set(was, forKey: SettingsTab.key) }
        for tab in [SettingsTab.general, .look, .ai, .notes] where only == nil || only == "settings" {
            tab.pick()
            let host = NSHostingView(rootView: SettingsView(model: model, library: model.library, scripts: model.scripts).environment(\.stubbed, .standard).preferredColorScheme(.dark))
            host.frame.size = host.fittingSize
            let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(0.9))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("settings-\(tab.rawValue).png"))
            window.close()
        }
    }

    /// What opens in a window of its own, on the dark glass it gets.
    @MainActor
    func testSheets() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel.shared
        let sheets: [(String, AnyView)] = [
            ("camera", AnyView(CameraPanel(model: model, clock: model.clock, scene: model.scene))),
            ("generate", AnyView(GenerateScriptSheet(model: model))),
            ("scrap", AnyView(MarkSettingsView(settings: model.markSettings, panel: .scrap))),
            ("asked", AnyView(AskedOverlay(asked: .init(by: "Claude", count: 3)) {}.frame(width: 900, height: 560))),
        ]
        for (name, view) in sheets {
            let host = NSHostingView(rootView: view.fixedSize().kitSheet().background { SheetBack() }.preferredColorScheme(.dark))
            host.frame.size = host.fittingSize
            let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("sheet-\(name).png"))
            window.close()
        }
    }

    /// Two hundred takes, and none.
    @MainActor
    func testManyAndNone() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rooms-\(UUID().uuidString)"), model = AppModel.shared
        defer { try? FileManager.default.removeItem(at: dir); UserDefaults.standard.removeObject(forKey: "recordingsFolder"); model.room = .record }
        let size = CGSize(width: 1440, height: 900)
        model.room = .cutting
        for name in ["none", "many"] {
            let here = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: here, withIntermediateDirectories: true)
            if name == "many" {
                let one = try await DrawnTakes.make(here, 1, title: "Take", wide: false, seconds: 1)
                for n in 0..<199 {
                    let day = Calendar.current.date(byAdding: .hour, value: -n, to: Date())!, stamp = DateFormatter()
                    stamp.dateFormat = "yyyyMMdd_HHmmss"
                    try FileManager.default.copyItem(at: one, to: one.deletingLastPathComponent().appendingPathComponent("REC_\(stamp.string(from: day)).\(one.pathExtension)"))
                }
            }
            model.library.use(here)
            for _ in 0..<200 where name == "many" && model.library.takes.count < 200 { try await Task.sleep(for: .milliseconds(50)) }
            if name == "many" { XCTAssertGreaterThanOrEqual(model.library.takes.count, 199) }
            let start = Date()
            let host = NSHostingView(rootView: MainView(model: model, prompter: model.prompter).environment(\.fit, 1).frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            print("\(name) opened in \(Date().timeIntervalSince(start)) s")
            try await Task.sleep(for: .seconds(2))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("room-\(name).png"))
            window.close()
        }
    }
}
