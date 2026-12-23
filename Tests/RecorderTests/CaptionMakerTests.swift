import AppKit
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
import SwiftUI
@testable import Transcription
import XCTest

/// Adding captions to a whole take in the editor, and what the preview then draws.
@MainActor
final class CaptionMakerTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("captions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: dir) }

    private func open(_ n: Int = 1) async throws -> EditorModel {
        let movie = try await DrawnTakes.make(dir, n, title: "Captions", wide: false)
        let cache = Transcript.cache(for: movie.deletingPathExtension().appendingPathExtension("WAV"))
        addTeardownBlock { try? FileManager.default.removeItem(at: cache) }
        let item = await TakeLibrary.item(movie), e = EditorModel(item)
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        for _ in 0..<60 { if case .ready = e.words { break }; try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(e.said.isEmpty)
        return e
    }

    func testAddAndChangeAllAreOneUndoEach() async throws {
        let e = try await open()
        defer { e.close() }
        let before = e.captions.count
        e.addCaptions(.init(show: .word, size: .large, style: "Magazine"))
        let added = e.captions.count - before
        XCTAssertGreaterThan(added, 5)
        XCTAssertTrue(e.captions.allSatisfy { ($0.words ?? "").split(separator: " ").count <= 5 })
        let heard = e.said.filter { $0.cut == nil && !e.timeline.isCut($0) }.map(\.text)
        XCTAssertEqual(e.captions.sorted { $0.start < $1.start }.flatMap { ($0.words ?? "").split(separator: " ").map(String.init) }, heard, "every word once, and none that is cut")
        XCTAssertEqual(try Edit.load(for: e.take.movie).timeline?.layers?.filter { $0.kind == .caption }.count, e.captions.count, "saved")

        let middles = e.captions.map { $0.box.y + $0.box.height / 2 }
        e.lookOfAllCaptions(.init(show: .word, size: .small, style: "Soft pill"))
        XCTAssertTrue(e.captions.allSatisfy { $0.textSize == .small && $0.style == "Soft pill" })
        for (a, b) in zip(middles, e.captions.map({ $0.box.y + $0.box.height / 2 })) { XCTAssertEqual(a, b, accuracy: 0.001, "where they were") }
        XCTAssertEqual(e.undo(), "Change All Captions")
        XCTAssertTrue(e.captions.allSatisfy { $0.textSize == .large })

        // Colors are part of the look, so they are given to all and kept by other changes.
        let one = e.captions[0].id
        e.changeLayer(one, "Change Caption Color") { ($0.textColor, $0.accentColor) = ("#20C0FF", "#FF5080") }
        XCTAssertNil(e.captions.first { $0.id != one }?.textColor, "only that one")
        e.lookOfAllCaptions(e.look(of: try XCTUnwrap(e.timeline.layer(one))))
        XCTAssertTrue(e.captions.allSatisfy { $0.textColor == "#20C0FF" && $0.accentColor == "#FF5080" && $0.style == "Magazine" })
        XCTAssertEqual(e.undo(), "Change All Captions")
        XCTAssertEqual(e.undo(), "Change Caption Color")
        XCTAssertTrue(e.captions.allSatisfy { $0.textColor == nil && $0.accentColor == nil })
        XCTAssertEqual(e.undo(), "Add Captions")
        XCTAssertEqual(e.captions.count, before)
    }

    /// Pictures of the controls, when a folder for them is given. No window is ever shown.
    func testPicturesOfTheControls() async throws {
        guard let out = ProcessInfo.processInfo.environment["CAPTION_SHOTS"] else { throw XCTSkip("CAPTION_SHOTS is not set") }
        let e = try await open(2)
        defer { e.close() }
        for name in ["add", "change"] {
            let host = NSHostingView(rootView: CaptionMaker(edit: e).padding(16).frame(width: 360).foregroundStyle(.white).background(Color(white: 0.13)))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(400))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("captions-\(name).png"))
            XCTAssertFalse(window.isVisible)
            window.close()
            if name == "add" { e.addCaptions(.init()) }
        }
    }
}
