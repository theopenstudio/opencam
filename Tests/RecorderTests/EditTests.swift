import AVFoundation
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

final class EditTests: XCTestCase {
    private func r(_ a: Double, _ b: Double) -> Timeline.Range { .init(start: a, end: b) }

    func testCutsLeaveWhatIsKept() {
        var t = Timeline(marks: [.cut(start: 2, end: 4, reason: .scrap, lines: nil), .cut(start: 3, end: 5, reason: .manual, lines: nil),
                                 .keeper(at: 7)])
        XCTAssertEqual(t.kept(in: 10), [r(0, 2), r(5, 10)])
        XCTAssertEqual(t.stars, [7])
        t.splits = [1, 3, 8]
        XCTAssertEqual(t.clips(in: 10), [r(0, 1), r(1, 2), r(5, 8), r(8, 10)])
        t.cuts[1].on = false
        XCTAssertEqual(t.kept(in: 10), [r(0, 2), r(4, 10)])
        _ = t.addCut(99, -1, why: "", in: 10)
        XCTAssertEqual(t.kept(in: 10), [])
    }

    func testTimesMapBothWays() {
        let kept = [r(0, 2), r(5, 10)].map { Timeline.Piece($0) }
        for (source, output) in [(0.0, 0.0), (1, 1), (5, 2), (7, 4), (3, 2)] {
            XCTAssertEqual(Timeline.output(source, kept), output)
        }
        XCTAssertEqual(Timeline.source(1, kept), 1)
        XCTAssertEqual(Timeline.source(2, kept), 5)
        XCTAssertEqual(Timeline.source(99, kept), 10)
        XCTAssertEqual(Timeline.source(0, []), 0)
    }

    func testQuietPlaysThePictureOn() {
        var t = Timeline()
        _ = t.addCut(2, 5, why: "", in: 10)
        t.toggleQuiet(r(6, 7), in: 10)
        XCTAssertEqual(t.audible(t.pieces(in: 10), in: 10), [r(0, 2), r(2, 3), r(4, 7)])
        t.toggleQuiet(r(6, 7), in: 10)
        XCTAssertEqual(t.quiet, [])
    }

    func testAppendKeepsPausedEdits() {
        var timeline = Timeline(marks: [.keeper(at: 2)], splits: [3])
        timeline.append([.cut(start: 1, end: 2, reason: .manual, lines: nil), .keeper(at: 4)],
                        splits: [2.5], removed: [.cut(start: 3, end: 3.5, reason: .scrap, lines: nil)], at: 10)
        XCTAssertEqual(timeline.splits, [3, 12.5])
        XCTAssertEqual(timeline.stars, [2, 14])
        XCTAssertEqual(timeline.cuts.map(\.start), [11, 13])
        XCTAssertEqual(timeline.cuts.map(\.on), [true, false])
    }

    func testRecordOver() {
        var t = Timeline()
        t.recordOver(r(2, 4), with: .init(file: "new.mov", parts: [r(1, 2), r(3, 6)]), in: 10)
        XCTAssertEqual(t.pieces(in: 10).map(\.length), [2, 6])  // no file, just a cut
        let p = t.pieces(in: 10, files: ["new.mov"])
        XCTAssertEqual(p.map(\.length), [2, 4, 6])
        for (source, output) in [(1.0, 1.0), (2, 2), (3, 4), (4, 6), (10, 12)] {
            XCTAssertEqual(Timeline.output(source, p), output)
            XCTAssertEqual(Timeline.source(output, p), source)
        }
        t.toggleQuiet(r(1, 5), in: 10)  // silences the original, not the new part
        XCTAssertEqual(t.audible(p, in: 10), [r(0, 1), r(2, 3), r(3, 6), r(7, 12)])
        t.recordOver(r(2, 4), with: .init(file: "newer.mov", parts: [r(0, 1)]), in: 10)
        XCTAssertEqual(t.cuts.map { $0.fill?.file }, ["newer.mov"])
        t.cuts[0].on = false
        XCTAssertEqual(t.pieces(in: 10, files: ["newer.mov"]).map(\.length), [10])
    }

    func testInsert() {
        var t = Timeline()
        t.insert(.init(file: "new.mov", parts: [r(1, 4)]), at: 2)
        let p = t.pieces(in: 10, files: ["new.mov"])
        XCTAssertEqual(p.map(\.length), [2, 3, 8])
        for (source, output) in [(0.0, 0.0), (2, 2), (2.5, 5.5), (10, 13)] { XCTAssertEqual(Timeline.output(source, p), output) }
        for (output, source) in [(2.0, 2.0), (4.9, 2), (5, 2), (6, 3)] { XCTAssertEqual(Timeline.source(output, p), source) }
        XCTAssertEqual(t.audible(p, in: 10), [r(0, 2), r(2, 5), r(5, 13)])
        XCTAssertEqual(t.pieces(in: 10).map(\.length), [10])
        t.moveEdge(of: t.cuts[0].id, start: true, to: 0, in: 10)
        XCTAssertEqual(t.pieces(in: 10, files: ["new.mov"]).map(\.length), [3, 10])
        XCTAssertEqual(Timeline.output(0, t.pieces(in: 10, files: ["new.mov"])), 0)
        t.moveEdge(of: t.cuts[0].id, start: false, to: 99, in: 10)
        XCTAssertEqual(t.pieces(in: 10, files: ["new.mov"]).map(\.length), [10, 3])
    }

    func testAfterTake() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let from = dir.appendingPathComponent("My $(touch oops) 'Course'"), to = dir.appendingPathComponent("back up")
        for d in [from, to] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        let movie = from.appendingPathComponent("REC 1.mov")
        try Data("movie".utf8).write(to: movie)
        func run(_ after: AfterTake, folder: URL?, command: String = "") throws -> (Int32, String) {
            let words = try XCTUnwrap(after.words(movie: movie, wav: nil, take: nil, project: from.lastPathComponent, folder: folder, command: command, footage: nil))
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: words[0])
            p.arguments = Array(words.dropFirst())
            p.currentDirectoryURL = dir
            p.standardOutput = pipe
            try p.run()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        }
        XCTAssertEqual(try run(.copy, folder: to).0, 0)
        XCTAssertEqual(try run(.copy, folder: to).0, 0)  // again is fine
        let copy = to.appendingPathComponent(from.lastPathComponent)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: copy.path), ["REC 1.mov"])
        try Data("mine".utf8).write(to: copy.appendingPathComponent("REC 1.mov"))
        XCTAssertEqual(try run(.copy, folder: to).0, 1)  // never replaces
        XCTAssertEqual(try String(contentsOf: copy.appendingPathComponent("REC 1.mov"), encoding: .utf8), "mine")
        XCTAssertTrue(try run(.copy, folder: dir.appendingPathComponent("unplugged")).1.contains("plugged in"))
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("unplugged").path))
        XCTAssertEqual(try run(.command, folder: nil, command: "printf '%s|%s' {project} {video}").1, "\(from.lastPathComponent)|\(movie.path)")
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent("oops").path))
        XCTAssertNil(AfterTake.nothing.words(movie: movie, wav: nil, take: nil, project: nil, folder: nil, command: "", footage: nil))
        XCTAssertNil(AfterTake.footage.words(movie: movie, wav: nil, take: nil, project: nil, folder: nil, command: "", footage: nil))
        XCTAssertEqual(TakeLibrary.root(in: to).lastPathComponent, "OpenCam")
        XCTAssertEqual(TakeLibrary.root(in: dir.appendingPathComponent("new")).lastPathComponent, "new")
    }

    func testFillParts() {
        var peaks = [Float](repeating: 0.5, count: 500)
        for i in 0..<100 { peaks[i] = 0.001 }
        for i in 400..<500 { peaks[i] = 0.001 }
        let parts = Timeline.fillParts(marks: [.cut(start: 2, end: 3, reason: .scrap, lines: nil)], peaks: peaks, rate: 100, length: 5.1)
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0].start, 0.85, accuracy: 0.001)
        XCTAssertEqual(parts[0].end, 2, accuracy: 0.001)
        XCTAssertEqual(parts[1].start, 3, accuracy: 0.001)
        XCTAssertEqual(parts[1].end, 4.15, accuracy: 0.001)
    }

    /// Records a copy of the take over itself, then exports.
    func testRecordOverExports() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_TAKE"] else { throw XCTSkip("no RECORDER_TAKE") }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let found = await TakeLibrary.scan(URL(fileURLWithPath: path)).0
        let source = try XCTUnwrap(found.first)
        for (folder, name) in [("2026-12-06", "REC_1"), ("Course", "REC_2")] {  // found in another project too
            let to = root.appendingPathComponent(folder)
            try fm.createDirectory(at: to, withIntermediateDirectories: true)
            try fm.copyItem(at: source.movie, to: to.appendingPathComponent(name + ".mov"))
            try fm.copyItem(at: XCTUnwrap(source.wav), to: to.appendingPathComponent(name + ".WAV"))
        }
        let takes = await TakeLibrary.scan(root).0
        let one = try XCTUnwrap(takes.first { $0.name == "REC_1" }), two = try XCTUnwrap(takes.first { $0.name == "REC_2" })
        try await EditorModel.record(.init(take: one, start: 1), with: two.movie, marks: [.cut(start: 3, end: 99, reason: .scrap, lines: nil)])
        let t = try XCTUnwrap(Edit.load(for: one.movie).timeline)
        let fill = try XCTUnwrap(t.cuts.first?.fill)
        var media = try await EditMedia.open(movie: one.movie, wav: one.wav)
        XCTAssertEqual(EditMedia.find(fill.file, near: one.movie)?.path, two.movie.path)
        media.fills[fill.file] = try await EditMedia.open(movie: two.movie, wav: two.wav)
        let session = try ExportKind.mp4.session(media, t)
        await session.export()
        XCTAssertEqual(session.status, .completed, String(describing: session.error))
        let out = try await EditMedia.open(movie: session.outputURL!, wav: nil)
        XCTAssertEqual(out.length, media.length, accuracy: 0.06)
        XCTAssertGreaterThan(fill.length, 1.5)

        let edit = await EditorModel(one)
        try await Task.sleep(for: .seconds(3))
        let (problem, edited) = await (edit.problem, edit.editedLength)
        XCTAssertNil(problem)
        XCTAssertEqual(edited, media.length, accuracy: 0.01)
        await edit.seek(0.8)
        await edit.togglePlay()
        try await Task.sleep(for: .seconds(1.2))
        let (head, inside) = await (edit.head.time, edit.head.inside)
        XCTAssertEqual(head, 1, accuracy: 0.01)  // playing the new part
        XCTAssertGreaterThan(inside, 0.3)
        await edit.close()
        let listed = await TakeLibrary.item(one.movie)
        XCTAssertEqual(listed.parts, ["REC_2.mov"])

        // The open editor shows the new part, and can undo it.
        let next = await EditorModel(one)
        try await Task.sleep(for: .seconds(3))
        await next.seek(3)
        await next.lead(to: 3, seconds: 2)
        try await Task.sleep(for: .seconds(1))
        let leading = await next.playing
        XCTAssertTrue(leading)
        await next.pause()
        await next.seek(5)
        await next.grow(.insert)
        try await EditorModel.record(.init(take: one, start: 5, kind: .insert), with: two.movie, marks: [])
        let added = try XCTUnwrap(Edit.load(for: one.movie).timeline)
        await next.landed("REC_2.mov", after: 4) {}
        let (now1, growing, undo, longerNow) = await (next.timeline, next.growing, next.undoName, next.editedLength)
        XCTAssertEqual(now1, added)
        XCTAssertNil(growing)
        XCTAssertEqual(undo, "Insert")
        XCTAssertEqual(longerNow, media.length + added.cuts[1].fill!.length, accuracy: 0.01)
        await next.close()

        XCTAssertEqual(added.cuts.count, 2)
        let again = try ExportKind.mp4.session(media, added)
        await again.export()
        XCTAssertEqual(again.status, .completed, String(describing: again.error))
        let longer = try await EditMedia.open(movie: again.outputURL!, wav: nil)
        XCTAssertEqual(longer.length, media.length + added.cuts[1].fill!.length, accuracy: 0.08)
        let editor = await EditorModel(one)
        try await Task.sleep(for: .seconds(3))
        await editor.seek(4.9)
        for _ in 0..<4 { await editor.step(1) }  // steps through the added part, not stuck at it
        let now = await editor.head.time
        XCTAssertEqual(now, 5, accuracy: 0.01)
        for _ in 0..<6 { await editor.step(1) }
        let later = await editor.head.time
        XCTAssertGreaterThan(later, 6)
        await editor.close()

        // Keep recording: one video, cut across the join like any other.
        try fm.removeItem(at: Edit.url(for: one.movie))
        try await EditorModel.record(.init(take: one, start: 0, kind: .more), with: two.movie, marks: [.cut(start: 1, end: 2, reason: .scrap, lines: nil)])
        let whole = try Edit.load(for: one.movie)
        XCTAssertEqual(whole.timeline?.cuts.first?.start ?? 0, media.length + 1, accuracy: 0.001)
        let item = await TakeLibrary.item(one.movie)
        XCTAssertEqual(item.length, media.length * 2, accuracy: 0.1)
        let long = await EditorModel(item)
        try await Task.sleep(for: .seconds(4))
        let total = await long.length, wave = await long.peaks.count, trouble = await long.problem
        XCTAssertNil(trouble)
        XCTAssertEqual(total, media.length * 2, accuracy: 0.001)
        XCTAssertEqual(Double(wave) / EditMedia.peakRate, total, accuracy: 0.1)
        await long.seek(media.length - 0.5)
        await long.markIn()
        await long.seek(media.length + 0.5)
        await long.markOut()
        await long.seek(media.length + 2.5)
        await long.togglePlay()
        try await Task.sleep(for: .seconds(1))
        let playing = await long.head.time
        XCTAssertGreaterThan(playing, media.length + 2.8)
        let joined = await long.media!
        let cut = await long.timeline
        let out2 = try ExportKind.mp4.session(joined, cut)
        await out2.export()
        XCTAssertEqual(out2.status, .completed, String(describing: out2.error))
        let result = try await EditMedia.open(movie: out2.outputURL!, wav: nil)
        XCTAssertEqual(result.length, total - 2, accuracy: 0.08)
        await long.close()

        // From here: replaces as much as was said.
        try await EditorModel.record(.init(take: one, start: 2), with: two.movie, marks: [.cut(start: 2, end: 99, reason: .scrap, lines: nil)])
        let from = try XCTUnwrap(Edit.load(for: one.movie).timeline?.cuts.first { $0.fill != nil })
        XCTAssertEqual(from.start, 2)
        XCTAssertEqual(from.end - from.start, from.fill!.length, accuracy: 0.001)
    }

    func testPlainKeysNeverBeep() {
        for key in UInt16(0)...127 where key != 48 {
            for flags: NSEvent.ModifierFlags in [[], .shift, .option, .function] { XCTAssertTrue(AppModel.beeps(flags, key)) }
            XCTAssertFalse(AppModel.beeps(.command, key))
        }
        XCTAssertFalse(AppModel.beeps([], 48))
    }

    func testEdgesStayInOrder() {
        var t = Timeline()
        let id = t.addCut(2, 5, why: "", in: 10)!
        t.moveEdge(of: id, start: true, to: 9, in: 10)
        XCTAssertEqual(t.cuts[0].start, 5 - Timeline.shortest)
        t.moveEdge(of: id, start: false, to: 99, in: 10)
        XCTAssertEqual(t.cuts[0].end, 10)
    }

    func testPauses() {
        var peaks = [Float](repeating: 0.5, count: 1000)
        for i in 200..<400 { peaks[i] = 0.005 }
        for i in 600..<640 { peaks[i] = 0.005 }
        let found = Timeline.pauses(in: peaks, rate: 100, atLeast: 0.8)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].start, 2.15, accuracy: 0.001)
        XCTAssertEqual(found[0].end, 3.85, accuracy: 0.001)
        XCTAssertEqual(Timeline.pauses(in: [], rate: 100, atLeast: 1), [])
    }

    func testEditFileIsNotReplacedWhenUnreadable() throws {
        let movie = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        defer { try? FileManager.default.removeItem(at: Edit.url(for: movie)) }
        XCTAssertEqual(try Edit.load(for: movie), Edit())
        var edit = Edit()
        edit.title = "x"
        edit.timeline = Timeline(marks: [.keeper(at: 1)])
        try edit.save(for: movie)
        XCTAssertEqual(try Edit.load(for: movie), edit)
        try Data("{".utf8).write(to: Edit.url(for: movie))
        XCTAssertThrowsError(try Edit.load(for: movie))
    }

    @MainActor
    func testProjectsAndMoves() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let day = root.appendingPathComponent("2026-12-06")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        for name in ["REC_1.mov", "REC_1.WAV", "REC_1_edit_v1.mp4", "REC_1_edit_v2.mov", "REC_10.mov"] {
            try Data(name.utf8).write(to: day.appendingPathComponent(name))
        }
        let library = TakeLibrary(root: root)
        library.current = nil
        try library.addProject("Course")
        XCTAssertThrowsError(try library.addProject("course"))
        XCTAssertThrowsError(try library.addProject("Inbox"))
        XCTAssertThrowsError(try library.addProject("2026-01-01"))
        XCTAssertEqual(library.folder.path, root.appendingPathComponent("Course.ftc/media").path)
        library.current = nil
        var (takes, _) = await TakeLibrary.scan(root)
        XCTAssertEqual(Set(takes.map(\.name)), ["REC_1", "REC_10"])  // exports are not takes
        let one = try XCTUnwrap(takes.first { $0.name == "REC_1" })
        XCTAssertEqual(one.bytes, 18)
        try library.rename(one, to: "Intro")
        try library.move(one, to: "Course")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: day.path), ["REC_10.mov"])
        takes = await TakeLibrary.scan(root).0
        let moved = try XCTUnwrap(takes.first { $0.project == "Course" })
        XCTAssertEqual(moved.title, "Intro")
        // Refuses to land on another file, and leaves everything where it was.
        let back = root.appendingPathComponent(TakeLibrary.day(moved.date))
        try FileManager.default.createDirectory(at: back, withIntermediateDirectories: true)
        try Data("other".utf8).write(to: back.appendingPathComponent("REC_1.WAV"))
        XCTAssertThrowsError(try library.move(moved, to: nil))
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.movie.path))
        XCTAssertEqual(try String(contentsOf: back.appendingPathComponent("REC_1.WAV"), encoding: .utf8), "other")
    }

    @MainActor
    func testMoveSeveralAndBack() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), fm = FileManager.default
        defer { try? fm.removeItem(at: root); UserDefaults.standard.removeObject(forKey: "project") }
        let inbox = Package.url(TakeLibrary.inbox, in: root)
        try Package.create(inbox)
        for name in ["REC_1.mov", "REC_1.WAV", "REC_2.mov", "REC_3.mov"] { try Data(name.utf8).write(to: inbox.appendingPathComponent("media/\(name)")) }
        try Data("out".utf8).write(to: inbox.appendingPathComponent("exports/REC_1_edit_v1.mp4"))
        let part = inbox.appendingPathComponent("media/REC_2.mov")
        try Edit(partOf: "REC_1").save(for: part)
        func all() -> [String: Data] {
            var out: [String: Data] = [:]
            for case let url as URL in fm.enumerator(at: root, includingPropertiesForKeys: nil)! { if let d = try? Data(contentsOf: url) { out[String(url.resolvingSymlinksInPath().path.split(separator: "/").suffix(3).joined(separator: "/"))] = d } }
            return out
        }
        let library = TakeLibrary(root: root)
        library.current = nil
        XCTAssertThrowsError(try library.addProject("Unsorted"))
        try library.addProject("Course", open: false)
        XCTAssertNil(library.current)
        let before = all(), takes = await TakeLibrary.scan(root).0
        let one = try XCTUnwrap(takes.first { $0.name == "REC_1" })
        let with = [one] + TakeLibrary.parts(of: one, in: takes)
        XCTAssertEqual(with.map(\.name), ["REC_1", "REC_2"])
        let moved = try library.move(with, to: "Course")
        let after = await TakeLibrary.scan(root).0
        XCTAssertEqual(Set(after.filter { $0.project == "Course" }.map(\.name)), ["REC_1", "REC_2"])
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("Course.ftc/exports/REC_1_edit_v1.mp4").path))
        XCTAssertFalse(fm.fileExists(atPath: TakeLibrary.moving(root).path))
        try library.undo(moved)
        XCTAssertEqual(all(), before)

        // One that can't be moved stops all of them.
        try Data("other".utf8).write(to: root.appendingPathComponent("Course.ftc/media/REC_2.mov"))
        XCTAssertThrowsError(try library.move(with, to: "Course"))
        XCTAssertTrue(fm.fileExists(atPath: one.movie.path))
        try fm.removeItem(at: root.appendingPathComponent("Course.ftc/media/REC_2.mov"))

        // The Mac stopped halfway.
        let note = TakeLibrary.moving(root)
        try JSONEncoder().encode(moved).write(to: note)
        try fm.moveItem(at: moved[0].from, to: moved[0].to)
        TakeLibrary.mendMoves(root)
        XCTAssertTrue(fm.fileExists(atPath: moved[0].to.path), "a move that is happening now is left alone")
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: note.path)
        TakeLibrary.mendMoves(root)
        XCTAssertEqual(all(), before)
    }

    @MainActor
    func testHandoffPrompt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), fm = FileManager.default
        defer { try? fm.removeItem(at: root) }
        let package = Package.url("Course", in: root)
        try Package.create(package)
        let movie = package.appendingPathComponent("media/REC_1.mov"), document = package.appendingPathComponent("takes/REC_1.json"), exports = package.appendingPathComponent("exports")
        try Edit(title: "Intro").save(for: movie)
        func latest(_ words: Bool = false) -> String? { Handoff.latest("REC_1", in: exports, after: document, transcript: words)?.lastPathComponent }
        XCTAssertNil(latest())
        for (n, age) in [(1, 100.0), (2, -100)] {
            let raw = exports.appendingPathComponent("REC_1_raw_v\(n)")
            try fm.createDirectory(at: raw.appendingPathComponent("Video"), withIntermediateDirectories: true)
            try Data().write(to: raw.appendingPathComponent("cuts.json"))
            try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: raw.appendingPathComponent("cuts.json").path)
            XCTAssertEqual(latest(), n == 1 ? nil : "REC_1_raw_v2")  // the first is older than the edit
        }
        XCTAssertNil(latest(true))
        let raw = exports.appendingPathComponent("REC_1_raw_v2")
        try Data().write(to: raw.appendingPathComponent("transcript.txt"))
        XCTAssertNotNil(latest(true))
        let text = Handoff.prompt(title: "Intro", movie: movie, raw: raw)
        for piece in ["Intro", package.path, document.path, movie.path, raw.path, "(Video)", "edit.fcpxml", "edit.edl", "transcript.txt", "FORMAT.md"] { XCTAssertTrue(text.contains(piece), piece) }
        XCTAssertEqual(AppModel.free("REC_1_raw_v2", "x", in: exports).lastPathComponent, "REC_1_raw_v2.x")
        try Data().write(to: exports.appendingPathComponent("a.mp4"))
        XCTAssertEqual(AppModel.free("a", "mp4", in: exports).lastPathComponent, "a 2.mp4")
    }

    func testFootageOnlyWhenAsked() {
        XCTAssertEqual(AfterTake.saved(nil), .nothing)
        XCTAssertEqual(AfterTake.saved("footage"), .nothing)
        XCTAssertEqual(AfterTake.saved("copy"), .copy)
        XCTAssertFalse(AfterTake.choices.contains(.footage))
    }

    func testCleanVoice() {
        let rate = 48000.0
        // A second of speech-like tone, a second of room noise, over and over, far too quiet.
        var x = (0..<Int(rate * 8)).map { i -> Float in
            let talking = (i / Int(rate)).isMultiple(of: 2)
            let room = Float.random(in: -0.0008...0.0008)
            return room + (talking ? 0.02 * Float(sin(2 * Double.pi * 440 * Double(i) / rate)) : 0)
        }
        func rms(_ a: ArraySlice<Float>) -> Float { sqrt(a.reduce(0) { $0 + $1 * $1 } / Float(a.count)) }
        let talk = 100_000..<140_000, room = 60_000..<90_000
        let before = rms(x[talk]) / rms(x[room])
        let count = x.count
        VoiceCleaner.process(&x, rate: rate)
        XCTAssertEqual(x.count, count)
        XCTAssertEqual(VoiceCleaner.loudness(x, rate)!, -14, accuracy: 1.5)
        XCTAssertGreaterThan(rms(x[talk]) / rms(x[room]), before * 1.3)
        XCTAssertLessThanOrEqual(x.map { abs($0) }.max()!, 0.9)
        var silence = [Float](repeating: 0, count: 48000)
        VoiceCleaner.process(&silence, rate: rate)
        XCTAssertEqual(silence.max(), 0)
    }

    /// Cuts and exports a real file. RECORDER_TAKE names a folder with one synthetic take.
    func testExport() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_TAKE"] else { throw XCTSkip("no RECORDER_TAKE") }
        let files = try FileManager.default.subpathsOfDirectory(atPath: path).map { URL(fileURLWithPath: path).appendingPathComponent($0) }
        let movie = try XCTUnwrap(files.first { $0.pathExtension == "mov" && !$0.lastPathComponent.contains("_edit_") })
        let wav = try XCTUnwrap(files.first { $0.pathExtension == "WAV" })
        let cleaned = URL(fileURLWithPath: path).appendingPathComponent("clean.wav")
        try VoiceCleaner.clean(wav, to: cleaned)
        let media = try await EditMedia.open(movie: movie, wav: wav, voice: cleaned)
        XCTAssertEqual(media.voiceURL, cleaned)
        var t = Timeline()
        _ = t.addCut(1, 2.5, why: "", in: media.length)
        _ = t.addCut(3, 3.7, why: "", in: media.length)
        t.toggleQuiet(r(4, 5), in: media.length)
        let peaks = try EditMedia.peaks(of: wav)
        XCTAssertEqual(Double(peaks.count) / EditMedia.peakRate, media.length, accuracy: 0.1)
        var made: Set<URL> = []
        for kind in ExportKind.allCases {
            let session = try kind.session(media, t)
            await session.export()
            XCTAssertEqual(session.status, .completed, "\(kind) \(String(describing: session.error))")
            let url = session.outputURL!
            XCTAssertTrue(made.insert(url).inserted)
            let out = try await EditMedia.open(movie: url, wav: nil)
            XCTAssertEqual(out.length, media.length - 2.2, accuracy: 0.06, "\(kind)")
            XCTAssertEqual(out.hasPicture, kind != .voice)
            XCTAssertTrue(out.hasVoice)
        }
        // The silenced second is 4 to 5 in the recording, 1.8 to 2.8 in the video.
        let heard = try EditMedia.peaks(of: made.first { $0.pathExtension == "mp4" }!)
        XCTAssertLessThan(heard[190..<270].max()!, 0.01)
        XCTAssertGreaterThan(heard[290..<320].max()!, 0.05)
    }
}
