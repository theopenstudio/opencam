@testable import Recorder
import XCTest

/// `scripts/place.sh`: where a new build goes, with OpenCam closed and open. Made-up apps in a temporary folder: a shell script stands in for OpenCam.
final class PlaceTests: XCTestCase {
    private var dir: URL!
    private var running: [Process] = []
    private var app: URL { dir.appendingPathComponent("Apps/OpenCam.app") }
    private var built: URL { dir.appendingPathComponent("Built/OpenCam.app") }
    private var update: URL { dir.appendingPathComponent("Update") }
    private var waiting: URL { update.appendingPathComponent("OpenCam.app") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        for p in running where p.isRunning { p.terminate(); p.waitUntilExit() }
        running = []
        try? FileManager.default.removeItem(at: dir)
    }

    private func make(_ url: URL, _ version: String) throws {
        let fm = FileManager.default, program = url.appendingPathComponent("Contents/MacOS/Recorder")
        try? fm.removeItem(at: url)
        try fm.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        // It ends when its input does, so nothing is left running.
        try Data("#!/bin/bash\nread -r _\n".utf8).write(to: program)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        try (["CFBundleIdentifier": "x.y", "CFBundleShortVersionString": version] as NSDictionary).write(to: url.appendingPathComponent("Contents/Info.plist"))
    }

    private func version(_ url: URL) -> String? { NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }

    private func open() throws {
        let p = Process()
        p.executableURL = app.appendingPathComponent("Contents/MacOS/Recorder")
        p.standardInput = Pipe()
        try p.run()
        running.append(p)
        // Until the system lists it under its own name.
        for _ in 0..<50 { if try shell("source scripts/place.sh; is_open \"$1\"").code == 0 { return } else { usleep(100_000) } }
        XCTFail("It isn't listed as open")
    }

    private func shell(_ code: String) throws -> (code: Int32, said: String) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.currentDirectoryURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        p.arguments = ["-euc", code, "bash", app.path, built.path, update.path]
        p.standardOutput = out
        p.standardError = out
        try p.run()
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return (p.terminationStatus, said)
    }

    private func place() throws -> (code: Int32, said: String) { try shell("source scripts/place.sh; place_app \"$2\" \"$1\" \"$3\"") }

    func testClosedGoesInAtOnce() throws {
        try make(built, "1.10")
        XCTAssertEqual(try place().code, 0)
        XCTAssertEqual(version(app), "1.10", "The first one")
        // Also the same or an older one: nobody has it open. What waited and isn't newer goes.
        try make(built, "1.9")
        try make(waiting, "1.9")
        XCTAssertEqual(try place().code, 0)
        XCTAssertEqual(version(app), "1.9")
        XCTAssertNil(version(waiting))
        // A newer one that waits is kept.
        try make(waiting, "1.11")
        XCTAssertEqual(try place().code, 0)
        XCTAssertEqual(version(waiting), "1.11")
    }

    func testOpenWaits() throws {
        try make(app, "1.99")
        try open()
        try make(built, "1.117")
        let first = try place()
        XCTAssertEqual(first.code, 0, first.said)
        XCTAssertTrue(first.said.contains("Update ready, restart"), first.said)
        XCTAssertEqual(version(app), "1.99", "The open one is left alone")
        XCTAssertEqual(version(waiting), "1.117")
        // The next one takes its place, and nothing half copied stays.
        try make(built, "1.118")
        XCTAssertEqual(try place().code, 0)
        XCTAssertEqual(version(waiting), "1.118")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: update.path), ["OpenCam.app"])
        XCTAssertTrue(running[0].isRunning)
    }

    func testOpenAndNotNewerIsSaid() throws {
        try make(app, "1.99")
        try open()
        for version in ["1.99", "1.98"] {
            try make(built, version)
            let said = try place()
            XCTAssertEqual(said.code, 1, version)
            XCTAssertTrue(said.said.contains("isn't newer"), said.said)
            XCTAssertNil(self.version(waiting))
        }
        // Someone else's newer one is waiting.
        try make(waiting, "1.120")
        try make(built, "1.119")
        XCTAssertEqual(try place().code, 1)
        XCTAssertEqual(version(waiting), "1.120")
        XCTAssertEqual(version(app), "1.99")
    }

    /// What the script puts there is what OpenCam looks for.
    func testSamePlaceAsTheApp() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try String(contentsOf: root.appendingPathComponent("scripts/bundle.sh"), encoding: .utf8)
        let support = FileManager.default.homeDirectoryForCurrentUser.path
        XCTAssertTrue(bundle.contains("\"$HOME" + Updater.folder.path.replacingOccurrences(of: support, with: "") + "\""), Updater.folder.path)
        XCTAssertEqual(Updater.staged(update).path, waiting.path)
    }
}
