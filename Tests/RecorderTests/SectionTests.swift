import AppKit
import AVFoundation
import Document
import Editing
@testable import Interop
import Render
import SwiftUI
import XCTest
@testable import Recorder

final class SectionTests: XCTestCase {
    func testPressActions() {
        for spot in [PressAction.Spot.part, .partEdge, .elsewhere] {
            for keys: NSEvent.ModifierFlags in [[], .command, .shift, [.command, .shift], .option, .control] {
                let moves = spot == .part && !keys.isDisjoint(with: [.command, .shift])
                let expected: PressAction = spot == .partEdge ? .trim : moves ? .move : .scrub
                XCTAssertEqual(PressAction.at(spot, keys), expected, "\(spot) \(keys)")
            }
        }
    }

    private func r(_ a: Double, _ b: Double) -> Timeline.Range { .init(start: a, end: b) }

    /// What plays, in recording time.
    private func plays(_ t: Timeline, _ length: Double = 10) -> [Timeline.Range] {
        t.pieces(in: length).flatMap { $0.fill?.parts ?? [$0.span] }
    }

    private func order(_ t: Timeline) -> [Timeline.Section] { t.sections(in: 10, t.axis(in: 10)).map(\.section) }

    func testMove() {
        var t = Timeline()
        t.splits = [2, 5]
        XCTAssertEqual(order(t), [.clip(r(0, 2)), .clip(r(2, 5)), .clip(r(5, 10))])
        // Last to first, first to last, and to between two others.
        var a = t
        a.move(.clip(r(5, 10)), before: .clip(r(0, 2)), in: 10)
        XCTAssertEqual(plays(a), [r(5, 10), r(0, 5)])
        a = t
        let id = a.move(.clip(r(0, 2)), before: nil, in: 10)!
        XCTAssertEqual(plays(a), [r(2, 10), r(0, 2)])
        XCTAssertEqual(a.axis(in: 10).total, 10)
        XCTAssertEqual(order(a), [.clip(r(2, 5)), .clip(r(5, 10)), .part(id)])
        // Again, and what is beside it keeps its order.
        a.move(.part(id), before: .clip(r(5, 10)), in: 10)
        XCTAssertEqual(plays(a), [r(2, 5), r(0, 2), r(5, 10)])
        let two = a.move(.clip(r(2, 5)), before: .clip(r(5, 10)), in: 10)!
        XCTAssertEqual(plays(a), [r(0, 2), r(2, 5), r(5, 10)])
        a.move(.part(two), before: .part(id), in: 10)
        XCTAssertEqual(plays(a), [r(2, 5), r(0, 2), r(5, 10)])
        // To where it already is.
        XCTAssertNil(a.move(.part(id), before: .part(id), in: 10))
        // Around a cut.
        var c = Timeline()
        _ = c.addCut(3, 6, why: "Cut", in: 10)
        c.move(.clip(r(6, 10)), before: .clip(r(0, 3)), in: 10)
        XCTAssertEqual(plays(c), [r(6, 10), r(0, 3)])
        // It is saved and read as it was.
        XCTAssertEqual(try JSONDecoder().decode(Timeline.self, from: JSONEncoder().encode(c)), c)
        XCTAssertEqual(c.files, [])
    }

    func testDuplicate() {
        var t = Timeline()
        t.splits = [2, 5]
        let one = t.duplicate(.clip(r(2, 5)), in: 10)!
        XCTAssertEqual(plays(t), [r(0, 5), r(2, 5), r(5, 10)])
        let two = t.duplicate(.clip(r(2, 5)), in: 10)!  // right after the original, before the first copy
        XCTAssertEqual(order(t), [.clip(r(0, 2)), .clip(r(2, 5)), .part(two), .part(one), .clip(r(5, 10))])
        let three = t.duplicate(.part(two), in: 10)!
        XCTAssertEqual(order(t)[2...4], [.part(two), .part(three), .part(one)])
        XCTAssertEqual(t.axis(in: 10).total, 19)
        // Copies are trimmed on their own.
        t.trim(.part(three), start: true, by: 1, in: 10, room: 10)
        t.trim(.part(one), start: false, by: 2, in: 10, room: 10)
        XCTAssertEqual(plays(t), [r(0, 5), r(2, 5), r(3, 5), r(2, 7), r(5, 10)])
        // The last one, at the end.
        var e = Timeline()
        e.duplicate(.clip(r(0, 10)), in: 10)
        XCTAssertEqual(plays(e), [r(0, 10), r(0, 10)])
    }

    func testTrim() {
        var t = Timeline()
        t.splits = [4]
        t.trim(.clip(r(0, 4)), start: false, by: -1, in: 10, room: 10)
        XCTAssertEqual(plays(t), [r(0, 3), r(4, 10)])
        XCTAssertEqual(t.cuts.map(\.why), ["Trim"])
        t.trim(.clip(r(0, 3)), start: false, by: 0.5, in: 10, room: 10)
        XCTAssertEqual(plays(t), [r(0, 3.5), r(4, 10)])
        t.trim(.clip(r(0, 3.5)), start: false, by: 9, in: 10, room: 10)
        XCTAssertEqual(t.cuts, [])  // all of it is back
        t.trim(.clip(r(0, 4)), start: true, by: 1, in: 10, room: 10)
        t.trim(.clip(r(4, 10)), start: false, by: -2, in: 10, room: 10)
        XCTAssertEqual(plays(t), [r(1, 8)])
        t.trim(.clip(r(4, 8)), start: false, by: -90, in: 10, room: 10)  // never nothing
        XCTAssertEqual(t.kept(in: 10).last?.end ?? 0, 4.1, accuracy: 0.001)
        // A copy beside the edge stays after it.
        var d = Timeline()
        _ = d.addCut(4, 6, why: "Cut", in: 10)
        d.duplicate(.clip(r(0, 4)), in: 10)
        d.trim(.clip(r(0, 4)), start: false, by: 1, in: 10, room: 10)
        XCTAssertEqual(plays(d), [r(0, 5), r(0, 4), r(6, 10)])
        // What was moved away does not come back by dragging.
        var m = Timeline()
        m.splits = [4]
        m.move(.clip(r(4, 10)), before: .clip(r(0, 4)), in: 10)
        m.trim(.clip(r(0, 4)), start: false, by: 3, in: 10, room: 10)
        XCTAssertEqual(plays(m), [r(4, 10), r(0, 4)])
    }

    func testInsideAPart() {
        var t = Timeline()
        let id = t.duplicate(.clip(r(0, 10)), in: 10)!
        let second = t.splitPart(id, at: 4)!
        XCTAssertEqual(plays(t), [r(0, 10), r(0, 4), r(4, 10)])
        t.cutPart(second, from: 1, to: 2)
        XCTAssertEqual(plays(t), [r(0, 10), r(0, 4), r(4, 5), r(6, 10)])
        t.deletePart(id, in: 10)
        XCTAssertEqual(plays(t), [r(0, 10), r(4, 5), r(6, 10)])
        XCTAssertNil(t.splitPart(second, at: 0))
    }

    /// Blurs and silences go with what they cover, wherever it plays.
    func testBlursFollow() {
        var t = Timeline()
        t.splits = [4]
        t.quiet = [r(5, 6)]
        t.move(.clip(r(4, 10)), before: .clip(r(0, 4)), in: 10)
        let p = t.pieces(in: 10)
        XCTAssertEqual([0, 1.5, 5.9, 6, 9].map { Timeline.recorded($0, p) }, [4, 5.5, 9.9, 0, 3])
        XCTAssertEqual(t.audible(p, in: 10), [r(0, 1), r(2, 6), r(6, 10)])
        // Something recorded later is not this take.
        var o = Timeline()
        o.insert(.init(file: "x", parts: [r(0, 3)]), at: 2)
        XCTAssertEqual(Timeline.recorded(3, o.pieces(in: 10, files: ["x"])), 2)
    }

    func testWords() {
        let w = ["a", "b", "c", "d"].enumerated().map { Word(text: $1, start: Double($0), end: Double($0) + 0.5) }
        var t = Timeline()
        t.splits = [2]
        let id = t.move(.clip(r(2, 10)), before: .clip(r(0, 2)), in: 10)!
        var said = t.transcript(w, parts: [:])
        XCTAssertEqual(said.map(\.text), ["c", "d", "a", "b"])
        XCTAssertEqual(said.map { t.output(of: $0, t.pieces(in: 10)) }, [0, 1, 8, 9])
        t.cutWords(0..<1, of: said, why: "Words", in: 10)
        XCTAssertTrue(t.isCut(said[0]))
        XCTAssertFalse(t.isCut(said[1]))
        t.duplicate(.part(id), in: 10)
        said = t.transcript(w, parts: [:])
        XCTAssertEqual(said.map(\.text), ["c", "d", "c", "d", "a", "b"])
        // The word being said is the one in the copy that plays.
        let p = t.pieces(in: 10), second = t.output(of: said[3], p)
        XCTAssertEqual(second, p[0].length + t.output(of: said[1], p), accuracy: 0.001)
        XCTAssertEqual(t.word(at: second + 0.1, p, in: said), 3)
        XCTAssertEqual(t.word(at: t.output(of: said[1], p) + 0.1, p, in: said), 1)
    }

    func testIndexedAxisAcrossHiddenCutsAndStackedInserts() {
        let gone = (0..<80).map { r(Double($0) + 0.25, Double($0) + 0.5) }
        let a = UUID(), b = UUID()
        let axis = Timeline.Axis(gone: gone, length: 80, inserts: [(UUID(), 74, 1), (a, 1.25, 2), (b, 1.25, 3)])
        XCTAssertEqual(axis.total, 66)
        XCTAssertEqual(axis.inside(1)?.part.id, a)
        XCTAssertEqual(axis.inside(3)?.part.id, b)
        XCTAssertEqual(axis.inside(3)?.seconds, 2)
        XCTAssertNil(axis.inside(6))
        XCTAssertEqual(axis.time(6), 1.5)
        let fractional = Timeline.Axis(gone: [r(0.3, 1.1)], length: 5, inserts: [(a, 0.3, 10)])
        XCTAssertEqual(fractional.time(10.3), 1.1)
        for t in stride(from: -0.125, through: 80.125, by: 0.125) {
            let removed = gone.reduce(0.0) { $0 + min(max(t - $1.start, 0), $1.length) }
            let added = axis.inserts.filter { $0.at < t }.reduce(0.0) { $0 + $1.length }
            XCTAssertEqual(axis.view(t), t - removed + added)
            let v = axis.view(t) + axis.added(at: t)
            let expected = gone.first { $0.contains(t) }?.end ?? t
            // An instant inside the first hidden range follows its inserts.
            XCTAssertEqual(axis.time(v), expected)
        }
    }

    func testHideCuts() {
        var t = Timeline()
        _ = t.addCut(2, 4, why: "Cut", in: 10)
        XCTAssertEqual(t.axis(in: 10).total, 10)
        let a = t.axis(in: 10, hide: true)
        XCTAssertEqual(a.total, 8)
        XCTAssertEqual(a.view(4), 2)
        XCTAssertEqual(a.time(2), 4)
        XCTAssertEqual(t.sections(in: 10, a).map(\.view), [0, 2])
        // What was recorded over a part is on the timeline in its place, as long as it is.
        t.recordOver(r(6, 8), with: .init(file: "x", parts: [r(0, 1)]), in: 10)
        let over = t.axis(in: 10, files: ["x"], hide: true)
        XCTAssertEqual(over.total, 7)
        XCTAssertEqual(over.inserts.map(\.view), [4])
        XCTAssertEqual(t.sections(in: 10, over).map(\.length), [2, 2, 1, 2])
        XCTAssertEqual(t.axis(in: 10).total, 10)  // its file is missing
    }

    /// Recording over from a place in the cut video replaces as much as was recorded, also parts that were put in.
    /// A take whose export lost nearly everything: a long part was selected, and 5 seconds were recorded over all of it.
    func testLeavesOutMostOfATake() {
        let length = 74.8, fill = Timeline.Fill(file: "x", parts: [r(0.8, 6)]), files: Set<String> = ["x"]
        var old = Timeline()
        old.recordOver(r(3.5, 71.4), with: fill, in: length)
        let out = old.leftOut(in: length, files: files)
        XCTAssertEqual(out.share, 67.9 / length, accuracy: 0.001)
        XCTAssertEqual(out.parts.map(\.range), [r(3.5, 71.4)])
        XCTAssertEqual(out.parts.map(\.why), ["Recorded over"])
        // Now only as much goes as was recorded.
        var new = Timeline()
        new.recordOver(at: 3.5, with: fill, in: length, files: files)
        XCTAssertEqual(new.leftOut(in: length, files: files).share, 5.2 / length, accuracy: 0.001)
        // A part that was moved still plays.
        var moved = Timeline()
        _ = moved.addCut(0, 60, why: "Moved", in: length)
        moved.insert(.init(file: ".", parts: [r(0, 60)]), at: length)
        XCTAssertEqual(moved.leftOut(in: length, files: []).share, 0, accuracy: 0.001)
        XCTAssertTrue(moved.leftOut(in: length, files: []).parts.isEmpty)
    }

    func testRecordOverFrom() {
        let files: Set<String> = ["x", "y"]
        func x(_ n: Double) -> Timeline.Fill { .init(file: "x", parts: [r(0, n)]) }
        func shape(_ t: Timeline) -> [String] { t.pieces(in: 10, files: files).map { p in
            (p.fill.map { f in f.file + f.parts.map { "\($0.start)-\($0.end)" }.joined(separator: ",") } ?? "\(p.span.start)-\(p.span.end)") } }
        var plain = Timeline()
        _ = plain.addCut(3, 4, why: "Pause", in: 10)
        plain.recordOver(at: 2, with: x(2), in: 10, files: files)
        XCTAssertEqual(shape(plain), ["0.0-2.0", "x0.0-2.0", "5.0-10.0"])  // the cut in it does not count
        XCTAssertEqual(plain.axis(in: 10, files: files).total, 9)
        plain.recordOver(at: 8, with: x(5), in: 10, files: files)  // past the end
        XCTAssertEqual(shape(plain), ["0.0-2.0", "x0.0-2.0", "5.0-9.0", "x0.0-5.0"])

        var part = Timeline()
        part.insert(.init(file: "y", parts: [r(0, 4)]), at: 5)
        var t = part
        t.recordOver(at: 6, with: x(2), in: 10, files: files)
        XCTAssertEqual(shape(t), ["0.0-5.0", "y0.0-1.0", "x0.0-2.0", "y3.0-4.0", "5.0-10.0"])
        t = part
        t.recordOver(at: 6, with: x(4), in: 10, files: files)
        XCTAssertEqual(shape(t), ["0.0-5.0", "y0.0-1.0", "x0.0-4.0", "6.0-10.0"])
        t = part
        t.recordOver(at: 5, with: x(1), in: 10, files: files)
        XCTAssertEqual(shape(t), ["0.0-5.0", "x0.0-1.0", "y1.0-4.0", "5.0-10.0"])
        t = part
        t.recordOver(at: 4, with: x(6), in: 10, files: files)
        XCTAssertEqual(shape(t), ["0.0-4.0", "x0.0-6.0", "6.0-10.0"])
        // Over something that was recorded over before.
        t.recordOver(at: 5, with: .init(file: "y", parts: [r(0, 2)]), in: 10, files: files)
        XCTAssertEqual(shape(t), ["0.0-4.0", "x0.0-1.0", "y0.0-2.0", "x3.0-6.0", "6.0-10.0"])
        t.recordOver(at: 5, with: .init(file: "y", parts: [r(0, 6)]), in: 10, files: files)
        XCTAssertEqual(shape(t), ["0.0-4.0", "x0.0-1.0", "y0.0-6.0", "7.0-10.0"])
    }

    @MainActor
    func testInTheEditor() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["RECORDER_TAKE"] else { throw XCTSkip("no RECORDER_TAKE") }
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let found = await TakeLibrary.scan(URL(fileURLWithPath: path)).0
        let source = try XCTUnwrap(found.first)
        try Package.create(root.appendingPathComponent("Test.ftc"))
        let movie = root.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try fm.copyItem(at: source.movie, to: movie)
        try fm.copyItem(at: XCTUnwrap(source.wav), to: movie.deletingPathExtension().appendingPathExtension("WAV"))
        _ = NSApplication.shared
        let e = EditorModel(await TakeLibrary.item(movie))
        defer { e.close() }
        if e.hidesCuts { e.toggleCuts() }
        try await Task.sleep(for: .seconds(3))
        let length = e.length
        XCTAssertEqual(e.tallestPeak, e.peaks.max() ?? 0)
        XCTAssertEqual(e.blocks.count, 1)
        XCTAssertEqual(e.sections.count, 1)
        e.seek(1); e.markIn(); e.seek(2); e.markOut()
        XCTAssertEqual(e.axis.total, length, accuracy: 0.01)
        XCTAssertEqual(e.blocks.count, 3)
        e.toggleCuts()
        XCTAssertEqual(e.axis.total, length - 1, accuracy: 0.01)
        XCTAssertEqual(e.blocks.count, 2)
        e.toggleCuts()
        e.undo()
        XCTAssertEqual(e.blocks.count, 1)
        XCTAssertEqual(e.editedLength, length, accuracy: 0.01)
        e.seek(2); e.split(); e.seek(4); e.split()
        XCTAssertEqual(e.sections.count, 3)
        // Dropped near the start, near the end, and where it already is.
        let middle = e.sections[1].section
        XCTAssertEqual(e.drop(middle, at: 0.3)?.before, e.sections[0].section)
        XCTAssertEqual(e.drop(middle, at: length - 0.1)?.view ?? 0, length, accuracy: 0.01)
        XCTAssertNil(e.drop(middle, at: 2.5))
        e.move(middle, before: e.sections[0].section)
        XCTAssertEqual(e.editedLength, length, accuracy: 0.02)
        XCTAssertEqual(e.selectedSection, e.sections[0].section)
        XCTAssertEqual(e.head.recorded, 2, accuracy: 0.02)
        XCTAssertNil(e.problem)
        // A blur made in it is at the time it was recorded.
        e.scrub(to: 1)
        XCTAssertEqual(e.head.recorded, 3, accuracy: 0.02)
        e.addBlur(.box, .init(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(e.timeline.hidden.first?.start ?? 0, 3, accuracy: 0.02)
        XCTAssertEqual(e.views(.init(start: 2, end: 4), e.axis).map(\.start), [0])
        e.undo()
        // The playhead stays in it after a change.
        e.scrub(to: 1); e.star()
        XCTAssertEqual(e.axis.view(e.head.time) + e.head.inside, 1, accuracy: 0.02)
        e.undo()
        // Cutting inside it.
        e.scrub(to: 0.5); e.markIn(); e.scrub(to: 1); e.markOut()
        XCTAssertEqual(e.editedLength, length - 0.5, accuracy: 0.02)
        e.undo()
        e.duplicate(e.sections[0].section)
        XCTAssertEqual(e.sections.count, 4)
        XCTAssertEqual(e.editedLength, length + 2, accuracy: 0.02)
        XCTAssertEqual(e.axis.view(e.head.time) + e.head.inside, 2, accuracy: 0.02)
        // Both go into the raw package, as this take's own files.
        let raw = try XCTUnwrap(e.raw)
        XCTAssertEqual(raw.missing, [])
        XCTAssertEqual(raw.parts.map { ($0.start * 10).rounded() / 10 }, [2, 2, 0, 4])
        let media = try XCTUnwrap(e.media), pieces = media.pieces(e.timeline)
        let built = try media.build(e.timeline, pieces: pieces, picture: true, voice: true)
        XCTAssertEqual(built.asset.duration.seconds, length + 2, accuracy: 0.1)
        // Trimming its end is one step back.
        e.trim(e.sections[0].section, start: false, by: -0.5); e.trim(e.sections[0].section, start: false, by: -1)
        XCTAssertEqual(e.span, length + 2, accuracy: 0.02)  // the scale holds
        e.endDrag("Trim")
        XCTAssertEqual(e.editedLength, length + 1, accuracy: 0.02)
        XCTAssertEqual(e.undo(), "Trim")
        // It plays from one part into the next.
        e.scrub(to: 1.5); e.togglePlay()
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertGreaterThan(e.axis.view(e.head.time) + e.head.inside, 2.2)
        e.pause()
        // As it was saved.
        XCTAssertEqual(try TakeStore.read(movie).edit?.timeline, e.timeline)
        let back = EditorModel(await TakeLibrary.item(movie))
        try await Task.sleep(for: .seconds(2))
        XCTAssertNil(back.problem)
        XCTAssertEqual(back.editedLength, length + 2, accuracy: 0.02)
        back.close()
        // With the mouse: the first part to the end, then its left edge inward.
        do {
            let view = EditTimeline(edit: e), width = 900.0, per = e.axis.total / width
            func drag(_ from: Double, _ to: Double, y: Double = 60, keys: NSEvent.ModifierFlags = []) {
                let a = CGPoint(x: from / per, y: y)
                for i in 0...10 { view.dragged(a, CGPoint(x: a.x + (to - from) / per * Double(i) / 10, y: y), width, keys: keys) }
                view.dropped(a, CGPoint(x: to / per, y: y), width)
            }
            let first = e.sections[0].section, total = e.editedLength
            drag(1, 3)  // a plain drag over a part only moves the playhead
            XCTAssertEqual(e.sections[0].section, first)
            XCTAssertEqual(e.axis.view(e.head.time) + e.head.inside, 3, accuracy: 0.1)
            XCTAssertNotEqual(e.undoName, "Move")
            drag(1, e.axis.total - 0.3, keys: .command)
            XCTAssertEqual(e.sections.last?.section, first)
            XCTAssertEqual(e.editedLength, total, accuracy: 0.02)
            XCTAssertEqual(e.undo(), "Move")
            drag(2 + 3 * per, 2.5)  // the copy
            XCTAssertEqual(e.editedLength, total - 0.5, accuracy: 0.1)
            XCTAssertEqual(e.undo(), "Trim")
            // Clicking only selects, and dragging the ruler only moves the playhead.
            drag(5, 5)
            XCTAssertEqual(e.selectedSection, e.section(at: 5)?.section)
            drag(1, 3, y: 10)
            XCTAssertEqual(e.axis.view(e.head.time) + e.head.inside, 3, accuracy: 0.1)
            XCTAssertEqual(e.undoName, "Duplicate")
        }
        e.seek(4.5); e.markIn(); e.seek(5.5); e.markOut()
        for hidden in [false, true] {
            if hidden { e.toggleCuts() }
            if let out = env["RECORDER_SHOTS"] {
                let host = NSHostingView(rootView: EditTimeline(edit: e).preferredColorScheme(.dark))
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                try await Task.sleep(for: .seconds(1))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("sections-\(hidden).png"))
            }
        }
        e.toggleCuts()
    }
}
