import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI
import XCTest
@testable import Capture
@testable import Recorder

/// A real recording with the pen in it, read back pixel by pixel. Only with PEN_CAPTURE=1, on a Mac that lets the tests record the screen.
/// Nothing shows: every window here is under the desktop picture, only that small piece is recorded, every other app is left out of it,
/// and the file is deleted. macOS shows its own sign in the menu bar while it records.
@MainActor
final class PenCaptureTests: XCTestCase {
    /// The piece that is recorded, from the top left of the main monitor.
    private static let part = CGRect(x: 240, y: 220, width: 520, height: 360)

    func testThePenIsRecordedAndTheRestOfOpenCamIsNot() async throws {
        guard ProcessInfo.processInfo.environment["PEN_CAPTURE"] == "1" else { throw XCTSkip("no PEN_CAPTURE") }
        _ = NSApplication.shared
        guard CGPreflightScreenCaptureAccess() else { throw XCTSkip("macOS doesn't let the tests record the screen") }
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let monitor = try XCTUnwrap(screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID), bounds = CGDisplayBounds(monitor)
        let part = Self.part, over = part.offsetBy(dx: bounds.minX, dy: bounds.minY)
        let desktop = Int(CGWindowLevelForKey(.desktopWindow)), under = NSWindow.Level(desktop - 2)
        /// From the top left of the piece to where a window goes.
        func place(_ r: CGRect) -> NSRect { NSRect(x: screen.frame.minX + part.minX + r.minX, y: screen.frame.maxY - part.minY - r.maxY, width: r.width, height: r.height) }

        struct Seen { var pid: pid_t, layer: Int, frame: CGRect, owner: String }
        func windows() throws -> [Seen] {
            let all = try XCTUnwrap(CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]])
            return all.compactMap { w in
                guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let layer = w[kCGWindowLayer as String] as? Int, let box = w[kCGWindowBounds as String] as? NSDictionary,
                      let frame = CGRect(dictionaryRepresentation: box) else { return nil }
                return Seen(pid: pid, layer: layer, frame: frame, owner: w[kCGWindowOwnerName as String] as? String ?? "")
            }
        }
        // Only when the desktop picture covers the piece is what we put under it unseen.
        guard try windows().contains(where: { $0.layer > desktop - 2 && $0.layer <= desktop && $0.frame.contains(over) }) else { throw XCTSkip("no desktop picture over that piece") }

        let me = ProcessInfo.processInfo.processIdentifier
        let all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let others = Set(all.windows.filter { $0.isOnScreen && $0.frame.intersects(over) && $0.owningApplication?.processID != me }.compactMap { $0.owningApplication?.bundleIdentifier }.filter { !$0.isEmpty })
        let known = Set(all.applications.filter { others.contains($0.bundleIdentifier) }.map(\.processID)).union([me])
        func strangers() throws -> Set<String> {
            Set(try windows().filter { !known.contains($0.pid) && $0.owner != "Window Server" && $0.layer > desktop - 2 && $0.frame.intersects(over) }.map(\.owner))
        }
        let before = try strangers()
        guard before.isEmpty else { throw XCTSkip("a window that can't be left out is there: \(before)") }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pen-capture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var open: [NSWindow] = []
        defer {
            open.forEach { $0.orderOut(nil) }
            try? FileManager.default.removeItem(at: folder)
        }
        let model = AppModel(engine: PretendEngine())
        func put(_ window: NSWindow, _ r: CGRect, level: NSWindow.Level = under) {
            window.level = level
            window.setFrame(place(r), display: true)
            window.orderFrontRegardless()
            open.append(window)
        }
        // The pen's window over the whole piece, with a red line low on the left.
        func pen(_ r: CGRect, _ color: PenColor) -> PenPanel {
            let panel = PenPanel(PenCanvas(monitor, model.present.pen))
            put(panel, r)
            panel.canvas.frame = CGRect(origin: .zero, size: r.size)
            panel.canvas.show([.init(id: 1, monitor: monitor, color: color, width: .thick, points: [CGPoint(x: 20, y: 40), CGPoint(x: r.width.rounded() / 2, y: 40)])])
            return panel
        }
        let first = pen(CGRect(origin: .zero, size: part.size), .red)
        // Two windows of ours that must not be in the picture: the pill, set so that only the filter keeps it out, and a plain one.
        let pill = model.present.windows.makePill()
        pill.sharingType = .readOnly
        put(pill, CGRect(x: 250, y: 30, width: 240, height: 70))
        let plain = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        plain.isReleasedWhenClosed = false
        plain.backgroundColor = .magenta
        put(plain, CGRect(x: 360, y: 230, width: 130, height: 100))

        // A click: with the pen on its window takes it, also where nothing is drawn. Off, it goes through. Nothing is clicked.
        let ceiling = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        ceiling.isReleasedWhenClosed = false
        ceiling.isOpaque = false
        ceiling.backgroundColor = .clear
        put(ceiling, CGRect(origin: .zero, size: part.size), level: NSWindow.Level(desktop - 1))
        let clear = CGPoint(x: place(.zero).minX + 120, y: screen.frame.maxY - part.minY - 170)
        func hit() -> Int { NSWindow.windowNumber(at: clear, belowWindowWithWindowNumber: ceiling.windowNumber) }
        first.takesMouse = true
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(hit(), first.windowNumber, "On, a click on a clear spot is the pen's")
        first.takesMouse = false
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotEqual(hit(), first.windowNumber, "Off, it goes through")
        ceiling.orderOut(nil)

        let board = HideBoard(), recorder = SnippetRecorder(), movie = folder.appendingPathComponent("pen.mov")
        board.isApp = { NSRunningApplication(processIdentifier: $0) != nil }
        board.list = HideList(apps: others)
        board.ink = [CGWindowID(first.windowNumber)]
        recorder.board = board
        var troubles: [String] = []
        recorder.onTrouble = { troubles.append($0) }
        try await recorder.start(.area(monitor, part), files: TakeFiles(movie: movie, wav: folder.appendingPathComponent("pen.wav"), folder: folder, baseName: "pen"), face: nil, sound: false, hide: [])
        for _ in 0..<100 where recorder.state != .recording { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(recorder.state, .recording)
        var seen = Set<String>()
        func wait(_ seconds: Double) async throws { for _ in 0..<Int(seconds * 20) { seen.formUnion(try strangers()); try await Task.sleep(for: .milliseconds(50)) } }
        try await wait(1)
        // A second pen window in the middle of the recording, as for a monitor that is added: its green line is high on the left.
        let second = pen(CGRect(x: 0, y: 30, width: 220, height: 90), .green)
        board.ink = [CGWindowID(first.windowNumber), CGWindowID(second.windowNumber)]
        try await wait(1.5)
        // The control: let in the same way as the pen, the other two show. So it was the filter that kept them out.
        let shut = Date()
        board.ink = [first, second, pill, plain].reduce(into: []) { $0.insert(CGWindowID($1.windowNumber)) }
        try await wait(1.5)
        print("pen capture: let in for \(-shut.timeIntervalSinceNow) seconds")
        let done = expectation(description: "closed")
        recorder.onFinish = { _ in done.fulfill() }
        recorder.stop()
        await fulfillment(of: [done], timeout: 20)
        XCTAssertEqual(troubles, [])
        guard seen.isEmpty else { return XCTFail("Another window came there, so nothing is read: \(seen)") }

        let asset = AVURLAsset(url: movie), pictures = AVAssetImageGenerator(asset: asset)
        (pictures.requestedTimeToleranceBefore, pictures.requestedTimeToleranceAfter) = (.zero, .zero)
        let length = try await asset.load(.duration).seconds
        XCTAssertGreaterThan(length, 3.5)
        /// A picture of the file as sRGB, read at points from the top left of the piece.
        func picture(at seconds: Double) async throws -> (CGPoint) -> (r: Int, g: Int, b: Int) {
            let image = try await pictures.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
            let w = image.width, h = image.height, scale = Double(w) / part.width
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            try XCTUnwrap(CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
                .draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            print("pen capture: \(w) by \(h), at \(seconds)")
            return { p in
                let at = (Int(p.y * scale) * w + Int(p.x * scale)) * 4
                return (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
            }
        }
        // The red line is 40 above the foot of the piece, the green one 40 above the foot of the second window.
        let redLine = CGPoint(x: 140, y: part.height - 40), greenLine = CGPoint(x: 66, y: 30 + 90 - 40)
        let pillSpots = stride(from: 270.0, through: 470, by: 25).map { CGPoint(x: $0, y: 65) }
        let early = try await picture(at: 0.5), late = try await picture(at: 2), control = try await picture(at: length - 0.1)
        for (name, image) in [("early", early), ("late", late)] {
            let red = image(redLine), magenta = image(CGPoint(x: 425, y: 280))
            print("pen capture: \(name): line \(red), where the plain window is \(magenta), where the pill is \(pillSpots.map { image($0).r })")
            XCTAssertTrue(red.r > 200 && red.g < 120 && red.b < 120, "The line is in the recording: \(red)")
            XCTAssertLessThan(magenta.r + magenta.g + magenta.b, 90, "A window of ours that is not the pen is not")
            for spot in pillSpots {
                let c = image(spot)
                XCTAssertLessThan(c.r + c.g + c.b, 90, "Nor the pill, at \(spot): \(c)")
            }
        }
        XCTAssertLessThan(early(greenLine).g, 60, "Not there yet")
        let green = late(greenLine)
        XCTAssertTrue(green.g > 150 && green.r < 120, "A pen window that came during the recording is in it: \(green)")
        let magenta = control(CGPoint(x: 425, y: 280)), glass = pillSpots.map { control($0) }.map { $0.r + $0.g + $0.b }
        print("pen capture: control: where the plain window is \(magenta), where the pill is \(glass)")
        XCTAssertTrue(magenta.r > 200 && magenta.b > 200, "The plain window can be recorded: \(magenta)")
        XCTAssertGreaterThan(glass.max() ?? 0, 90, "The pill can be recorded: \(glass)")
    }
}
