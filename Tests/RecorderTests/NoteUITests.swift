import AVFoundation
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render

@MainActor
final class NoteUITests: XCTestCase {
    private func movie(_ url: URL) async throws {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        let w = ScreenWriter(url: url)
        for i in 0..<180 {
            w.append(out!, at: CMTime(seconds: Double(i) / 30, preferredTimescale: 600))
            try await Task.sleep(for: .milliseconds(5))
        }
        let problem: String? = await withCheckedContinuation { c in w.finish(at: 6) { c.resume(returning: $0) } }
        XCTAssertNil(problem)
    }

    private func open() async throws -> (EditorModel, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("Test.ftc/media/REC_1.mov")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await movie(url)
        try Package.create(dir.appendingPathComponent("Test.ftc"))
        let edit = EditorModel(await TakeLibrary.item(url))
        try await Task.sleep(for: .seconds(2))
        return (edit, dir)
    }

    func testResize() {
        var n = Note("x", start: 0, x: 0.2, y: 0.2, width: 0.3, height: 0.1)
        n.resize(corner: 1, 1, to: CGPoint(x: 0.9, y: 0.5))
        XCTAssertEqual([n.x, n.y, n.width, n.height].map { ($0 * 100).rounded() }, [20, 20, 70, 30])
        n.resize(corner: 0, 0, to: CGPoint(x: 5, y: -1))  // can't pass the other corner
        XCTAssertEqual(n.x, 0.9 - Note.smallest, accuracy: 1e-9)
        XCTAssertEqual(n.y, 0, accuracy: 1e-9)
        XCTAssertEqual(n.x + n.width, 0.9, accuracy: 1e-9)
        XCTAssertEqual(Note.rows([Note(start: 0, end: 2, x: 0, y: 0), Note(start: 1, x: 0, y: 0), Note(start: 3, x: 0, y: 0)], length: 6).map(\.row), [0, 1, 0])
    }

    func testAddEndDeleteUndo() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(1)
        edit.addNote(x: 0.5, y: 0.5)
        XCTAssertNotNil(edit.typing)
        XCTAssertNil(edit.timeline.notes, "a new note is only kept once it has words")
        edit.finishNote("   ")
        XCTAssertNil(edit.timeline.notes)
        XCTAssertFalse(edit.canUndo)
        edit.addNote(x: 0.5, y: 0.5)
        edit.cancelNote()
        XCTAssertNil(edit.timeline.notes)
        edit.addNote(x: 0.5, y: 0.5)
        edit.finishNote("Hello")
        let id = try XCTUnwrap(edit.selectedNote?.id)
        XCTAssertEqual(edit.selectedNote?.start, 1)
        XCTAssertNil(edit.selectedNote?.end)
        XCTAssertEqual(try XCTUnwrap(edit.selectedNote).x, 0.35, accuracy: 0.001)
        // A second one is not on top of the first.
        edit.addNote(x: 0.5, y: 0.5)
        edit.finishNote("Again")
        XCTAssertEqual(edit.timeline.notes?.count, 2)
        XCTAssertNotEqual(edit.timeline.notes?[1].x, edit.timeline.notes?[0].x)
        edit.undo()
        XCTAssertEqual(edit.timeline.notes?.count, 1)
        // X after it started sets the end and keeps it.
        edit.seek(3)
        edit.selection = .note(id)
        XCTAssertTrue(edit.endNote(id))
        XCTAssertEqual(try XCTUnwrap(edit.note(id)?.end), 3, accuracy: 0.05)
        XCTAssertNotNil(edit.told)
        edit.undo()
        XCTAssertNil(edit.note(id)?.end)
        // The Delete key does the same.
        edit.selection = .note(id)
        edit.deleteSelection()
        XCTAssertNotNil(edit.note(id)?.end)
        // Right after the start, or before it, it was a mistake and goes.
        edit.seek(1.2)
        XCTAssertTrue(edit.endNote(id))
        XCTAssertNil(edit.note(id))
        XCTAssertNil(edit.timeline.notes)
        XCTAssertNil(edit.selection)
        edit.undo()
        XCTAssertNotNil(edit.note(id))
        edit.deleteNote(id)
        XCTAssertNil(edit.timeline.notes)
        edit.undo()
        edit.tagNote(id, .logo)
        XCTAssertEqual(edit.note(id)?.tag, .logo)
        edit.undo()
        XCTAssertNil(edit.note(id)?.tag)
        XCTAssertEqual(try TakeStore.read(dir.appendingPathComponent("Test.ftc/media/REC_1.mov")).edit?.timeline?.notes?.count, 1)
    }

    func testOverlappingTimelineNotes() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(edit.player.isMuted)
        edit.seek(1)
        edit.addNote()
        edit.finishNote("Map")
        let first = try XCTUnwrap(edit.selectedNote)
        edit.addNote(view: 2)
        XCTAssertEqual(edit.typing?.start, 2)
        XCTAssertEqual(edit.head.recorded, 2, accuracy: 0.05)
        edit.finishNote("Trail")
        let second = try XCTUnwrap(edit.selectedNote)
        // W and the Note button both call the no-argument action.
        edit.addNote()
        XCTAssertTrue(edit.typingNew)
        edit.cancelNote()
        XCTAssertEqual(edit.timeline.notes, [first, second])
        edit.addNote()
        edit.finishNote("Distance")
        let third = try XCTUnwrap(edit.selectedNote)
        let timeline = EditTimeline(edit: edit)
        for (i, n) in [first, second, third].enumerated() {
            let p = CGPoint(x: 300, y: timeline.height - (2.5 - Double(i)) * EditTimeline.blurRow)
            timeline.dragged(p, p, 600, keys: [])
            timeline.dropped(p, p, 600)
            XCTAssertEqual(edit.selectedNote?.id, n.id)
        }
        edit.editNote(second.id)
        edit.finishNote("Trail name")
        XCTAssertEqual(edit.note(second.id)?.text, "Trail name")
        edit.undo()
        XCTAssertEqual(edit.note(second.id), second)
        edit.editNote(second.id)
        edit.finishNote("Trail name")
        edit.seek(3)
        edit.endNoteHere(first.id)
        edit.seek(4)
        edit.endNoteHere(second.id)
        edit.undo()
        XCTAssertNil(edit.note(second.id)?.end)
        edit.endNoteHere(second.id)
        let notes = try XCTUnwrap(TakeStore.read(dir.appendingPathComponent("Test.ftc/media/REC_1.mov")).edit?.timeline?.notes)
        XCTAssertEqual(notes.map(\.id), [first.id, second.id, third.id])
        XCTAssertEqual(notes.map(\.text), ["Map", "Trail name", "Distance"])
        XCTAssertEqual(notes.map(\.end), [3, 4, nil])
        XCTAssertEqual(notes.filter { $0.shows(at: 2.5) }.count, 3)
    }

    func testDrag() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(2)
        edit.addNote(x: 0.5, y: 0.5)
        edit.finishNote("Move me")
        let id = try XCTUnwrap(edit.selectedNote?.id)
        edit.dragNote(id) { $0.x += 0.1 }
        edit.dragNote(id) { $0.x += 0.2 }
        edit.endDrag("Move Note")
        XCTAssertEqual(try XCTUnwrap(edit.note(id)).x, 0.55, accuracy: 0.001)
        edit.undo()
        XCTAssertEqual(try XCTUnwrap(edit.note(id)).x, 0.35, accuracy: 0.001)
        // Its edges on the timeline.
        edit.drag { EditorModel.with(note: id, in: &$0) { $0.end = 4 } }
        edit.drag { EditorModel.with(note: id, in: &$0) { $0.start = 1; $0.end = 4 } }
        edit.endDrag("Move Note")
        XCTAssertEqual([edit.note(id)?.start, edit.note(id)?.end], [1, 4])
        edit.undo()
        XCTAssertEqual(edit.note(id)?.start, 2)
        XCTAssertNil(edit.note(id)?.end)
        // Resized with a corner.
        edit.dragNote(id) { $0.resize(corner: 1, 1, to: CGPoint(x: 0.9, y: 0.9)) }
        edit.endDrag("Resize Note")
        XCTAssertEqual(try XCTUnwrap(edit.note(id)).width, 0.55, accuracy: 0.001)
        edit.undo()
        XCTAssertEqual(try XCTUnwrap(edit.note(id)).width, 0.3, accuracy: 0.001)
    }

    func testClearScreen() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(1)
        edit.addNote(x: 0.3, y: 0.3); edit.finishNote("One")
        edit.addNote(x: 0.7, y: 0.7); edit.finishNote("Two")
        edit.seek(2)
        XCTAssertEqual(edit.showing.count, 2)
        edit.clearScreen()
        XCTAssertEqual(edit.timeline.notes?.compactMap(\.end).count, 2)
        XCTAssertTrue(edit.showing.isEmpty)
        edit.undo()
        XCTAssertEqual(edit.showing.count, 2)
    }

    // MARK: Typing, bars, menu

    private func shot(_ view: some View, _ size: CGSize, _ name: String, wait: Double = 0.6) async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { return }
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        try await Task.sleep(for: .seconds(wait))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
    }

    func testNotesPages() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.syncGeneral()
        let page = NSHostingView(rootView: GeneralNotesPage(edit: edit, kits: edit.kits, general: edit.general))
        XCTAssertEqual(page.fittingSize.width, 540, accuracy: 1)
        XCTAssertLessThan(page.fittingSize.height, 600)
        try await shot(GeneralNotesPage(edit: edit, kits: edit.kits, general: edit.general).background(Color(white: 0.2)), CGSize(width: 540, height: 460), "notes-general")
        try await shot(NotesSettings(kits: edit.kits).background(Color(white: 0.2)), CGSize(width: 640, height: 600), "notes-settings")
    }

    func testTypingWraps() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(1)
        edit.addNote(x: 0.5, y: 0.9)
        let long = "Put the photo of the beach here and keep it up while I talk about the trip, then Supercalifragilisticexpialidocious_and_a_very_long_word_with_no_spaces_at_all and one more line."
        edit.finishNote(long)
        let id = try XCTUnwrap(edit.selectedNote?.id)
        XCTAssertEqual(edit.note(id)?.height ?? 0, 0.12, accuracy: 1e-9, "no height given, none grown")
        // The words need more than the box: taller, and still in the picture.
        let v = CGRect(x: 0, y: 0, width: 640, height: 360)
        let need = NoteText.height(long, width: 0.3 * v.width, picture: v.height)
        XCTAssertGreaterThan(need, 0.12 * v.height * 2)
        XCTAssertEqual(NoteText.height("", width: 200, picture: 360), NoteText.height("A", width: 200, picture: 360))
        XCTAssertLessThan(NoteText.height("one two", width: 200, picture: 360), NoteText.height("one two\nthree\nfour", width: 200, picture: 360))
        edit.editNote(id)
        try await shot(NoteLayer(edit: edit).background(Color(white: 0.25)), CGSize(width: 640, height: 360), "note-typing-long")
        // Enter keeps it with the height the words needed, inside the picture, as one step.
        edit.finishNote(long, height: need / v.height)
        let n = try XCTUnwrap(edit.note(id))
        XCTAssertEqual(n.height, need / v.height, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(n.y + n.height, 1 + 1e-9)
        XCTAssertGreaterThan(n.height, 0.12)
        XCTAssertEqual(n.text, long)
        edit.undo()
        XCTAssertEqual(edit.note(id)?.height ?? 0, 0.12, accuracy: 1e-9)
        XCTAssertEqual(edit.note(id)?.text, long, "the undo was one step: the first, before the box grew, is what is left")
        // More than the whole picture is capped at the picture.
        var big = Note("x", start: 0, x: 0.5, y: 0.8)
        big.fit(height: 4)
        XCTAssertEqual(big.height, 1)
        XCTAssertEqual(big.y, 0)
        // A small picture.
        XCTAssertGreaterThanOrEqual(NoteText.size(100), 10)
        XCTAssertLessThanOrEqual(NoteText.size(2000), 20)
        try await shot(NoteLayer(edit: edit).background(Color(white: 0.25)), CGSize(width: 320, height: 180), "note-typing-small")
    }

    func testBarsAndMenu() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        let words = ["Photo of the beach with the whole family in it", "Screenshot of the article", "Logo", "Chart of the numbers going up", "Big words: it works", "Name and title of the guest", "Other video", "Music swells", "Move in on the screen", "No tag, just a note to whoever edits this, with many words that run on and on", "Open it with a bar door"]
        for (i, t) in ([nil] + Note.Tag.allCases.map { Optional($0) }).enumerated() {
            edit.addNote(x: 0.5, y: 0.5)
            edit.finishNote(words[i])
            let id = try XCTUnwrap(edit.selectedNote?.id)
            edit.tagNote(id, t)
            edit.dragNote(id) { $0.start = Double(i) * 0.45; $0.end = Double(i) * 0.45 + (i % 3 == 0 ? 0.12 : 1.4) }
            edit.endDrag("Move Note")
        }
        XCTAssertEqual(edit.timeline.notes?.count, 11)
        edit.seek(1)
        let wide = edit.timeline.notes![0].id
        try await shot(EditTimeline(edit: edit).background(Color.black), CGSize(width: 800, height: 330), "notes-row")
        edit.selection = .note(try XCTUnwrap(edit.timeline.notes?[1].id))
        edit.grip.tip = (edit.timeline.notes![1].id, 300)
        try await shot(EditTimeline(edit: edit).background(Color.black), CGSize(width: 800, height: 330), "notes-row-tip", wait: 1)
        edit.grip.tip = nil
        _ = wide
    }

    func testEndHereAndDuplicate() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(1)
        edit.addNote(x: 0.5, y: 0.5); edit.finishNote("Hello")
        let id = try XCTUnwrap(edit.selectedNote?.id)
        // At its very start: none.
        XCTAssertFalse(edit.canEndNoteHere(id))
        edit.endNoteHere(id)
        XCTAssertNil(edit.note(id)?.end)
        // Before it: none.
        edit.seek(0.5)
        XCTAssertFalse(edit.canEndNoteHere(id))
        // Inside: ends it, one undo step, never removes it.
        edit.seek(3)
        XCTAssertTrue(edit.canEndNoteHere(id))
        edit.endNoteHere(id)
        XCTAssertEqual(try XCTUnwrap(edit.note(id)?.end), 3, accuracy: 0.05)
        XCTAssertFalse(edit.canEndNoteHere(id), "not past its end")
        edit.undo()
        XCTAssertNil(edit.note(id)?.end)
        XCTAssertNotNil(edit.note(id))
        // With a cut between the start and the playhead it still ends where the playhead is.
        edit.seek(2)
        edit.change("Cut") { _ = $0.addCut(1.4, 1.8, why: "Cut", in: edit.length) }
        edit.seek(4)
        XCTAssertTrue(edit.canEndNoteHere(id))
        edit.endNoteHere(id)
        XCTAssertEqual(try XCTUnwrap(edit.note(id)?.end), edit.head.recorded, accuracy: 1e-9)
        edit.undo()

        // Duplicate.
        edit.tagNote(id, .zoom)
        edit.seek(2)
        edit.duplicateNote(id)
        XCTAssertEqual(edit.timeline.notes?.count, 2)
        let copy = try XCTUnwrap(edit.selectedNote)
        let first = try XCTUnwrap(edit.note(id))
        XCTAssertNotEqual(copy.id, id)
        XCTAssertEqual([copy.text, copy.tag?.rawValue], [first.text, "zoom"])
        XCTAssertEqual([copy.width, copy.height], [first.width, first.height])
        XCTAssertEqual(copy.start, 2, accuracy: 0.05)
        XCTAssertNil(copy.end, "no end stays none")
        XCTAssertNotEqual(copy.x, first.x)
        XCTAssertLessThanOrEqual(copy.x + copy.width, 1 + 1e-9)
        XCTAssertLessThanOrEqual(copy.y + copy.height, 1 + 1e-9)
        edit.undo()
        XCTAssertEqual(edit.timeline.notes?.count, 1)
        // A note with an end keeps its length, clamped to the take.
        edit.dragNote(id) { $0.start = 1; $0.end = 3 }
        edit.endDrag("Move Note")
        edit.seek(edit.length)
        edit.duplicateNote(id)
        let late = try XCTUnwrap(edit.selectedNote)
        XCTAssertLessThan(late.start, edit.length, "starts early enough to show")
        XCTAssertLessThanOrEqual(try XCTUnwrap(late.end), edit.length + 0.11)
        XCTAssertGreaterThan(try XCTUnwrap(late.end), late.start)
        // Near the corner it still stays inside.
        edit.dragNote(id) { $0.x = 1 - $0.width; $0.y = 1 - $0.height }
        edit.endDrag("Move Note")
        edit.duplicateNote(id)
        let corner = try XCTUnwrap(edit.selectedNote)
        XCTAssertLessThanOrEqual(corner.x + corner.width, 1 + 1e-9)
        XCTAssertLessThanOrEqual(corner.y + corner.height, 1 + 1e-9)
        XCTAssertNotEqual([corner.x, corner.y], [edit.note(id)!.x, edit.note(id)!.y])
    }

    func testTipsAndBarLine() {
        let kit = NoteKit.standard
        for t in Note.Tag.allCases {
            XCTAssertFalse(kit.tip(t).isEmpty)
            let words = kit.label(t) + kit.tip(t)
            XCTAssertFalse(words.contains(";") || words.contains("\u{2014}") || words.contains("\u{2013}"), t.rawValue)
        }
        XCTAssertEqual(Set(Note.Tag.allCases.map { kit.tip($0) }).count, 10)
        XCTAssertEqual(kit.tip(nil), noTagTip)
        XCTAssertEqual(kit.tip(.photo), "Put a photo here.")
        // A bar's words are one line that fits, with an ellipsis.
        XCTAssertEqual(NoteText.line("Hi", width: 100), "Hi")
        let cut = NoteText.line("A long long long long note text that cannot fit", width: 80)
        XCTAssertTrue(cut.hasSuffix("\u{2026}"), cut)
        XCTAssertLessThan(cut.count, 20)
        XCTAssertEqual(NoteText.line("one\ntwo", width: 200), "one two")
        XCTAssertEqual(NoteText.line("Wide", width: 4), "")
        XCTAssertGreaterThanOrEqual(NoteTip.cardWidth("Hi", row: 800), 130)
        XCTAssertLessThanOrEqual(NoteTip.cardWidth(String(repeating: "word ", count: 80), row: 800), 320)
        XCTAssertLessThanOrEqual(NoteTip.cardWidth(String(repeating: "word ", count: 80), row: 200), 192)
    }

    func testTagWhileTyping() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(1)
        edit.addNote(x: 0.5, y: 0.5)
        edit.tagNote(edit.typing!.id, .sound)
        edit.finishNote("Music here")
        XCTAssertEqual(edit.selectedNote?.tag, .sound)
        XCTAssertEqual(edit.timeline.notes?.count, 1)
        edit.undo()
        XCTAssertNil(edit.timeline.notes, "words and tag were one step")
    }

    func testPlacementAndLink() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(1)
        edit.addNote(x: 0.5, y: 0.5); edit.finishNote("Article")
        let id = try XCTUnwrap(edit.selectedNote?.id)
        XCTAssertNil(edit.note(id)?.placement, "You decide is nothing saved")
        edit.placeNote(id, .full)
        XCTAssertEqual(edit.note(id)?.placement, .full)
        edit.placeNote(id, nil)
        XCTAssertNil(edit.note(id)?.placement)
        edit.undo()
        XCTAssertEqual(edit.note(id)?.placement, .full)
        edit.undo()
        XCTAssertNil(edit.note(id)?.placement)
        // A link: a bad one changes nothing, a good one is kept as a web address, blank takes it off.
        XCTAssertFalse(edit.setLink(id, "not a link"))
        XCTAssertNil(edit.note(id)?.link)
        XCTAssertTrue(edit.setLink(id, " example.com/story "))
        XCTAssertEqual(edit.note(id)?.link, "https://example.com/story")
        edit.undo()
        XCTAssertNil(edit.note(id)?.link)
        XCTAssertTrue(edit.setLink(id, "https://example.com/story"))
        XCTAssertTrue(edit.setLink(id, "https://example.com/story"), "the same is no new step")
        XCTAssertTrue(edit.setLink(id, ""))
        XCTAssertNil(edit.note(id)?.link)
        // The small field is for one selected note, and goes when the selection does.
        edit.seek(5)
        edit.dragNote(id) { $0.end = 2 }
        edit.endDrag("Move Note")
        edit.editLink(id)
        XCTAssertEqual(edit.linkNote, id)
        XCTAssertEqual(edit.selectedNote?.id, id)
        XCTAssertEqual(edit.head.recorded, 1, accuracy: 0.05, "The playhead goes to the note, so it is on the picture")
        edit.clearSelection()
        XCTAssertNil(edit.linkNote)
        edit.editLink(id)
        XCTAssertTrue(edit.setLink(id, "example.com/a"))
        XCTAssertNil(edit.linkNote, "Done closes it")
        // A copy keeps both.
        edit.placeNote(id, .beside)
        edit.duplicateNote(id)
        let copy = try XCTUnwrap(edit.selectedNote)
        XCTAssertEqual([copy.placement?.rawValue, copy.link], ["beside", "https://example.com/a"])
        edit.undo()
        // Typing: the placement and the link are kept with the words, as one step.
        edit.seek(3)
        edit.addNote(x: 0.5, y: 0.8)
        let typingID = try XCTUnwrap(edit.typing?.id)
        edit.placeNote(typingID, .on)
        XCTAssertTrue(edit.setLink(typingID, "example.org/photo"))
        edit.finishNote("Photo")
        let made = try XCTUnwrap(edit.selectedNote)
        XCTAssertEqual([made.placement?.rawValue, made.link], ["on", "https://example.org/photo"])
        edit.undo()
        XCTAssertNil(edit.timeline.notes?.first { $0.text == "Photo" })
        // Editing the words of one that is there keeps them too.
        edit.editNote(id)
        edit.placeNote(id, .full)
        edit.finishNote("Article")
        XCTAssertEqual(edit.note(id)?.placement, .full)
        XCTAssertEqual(try TakeStore.read(dir.appendingPathComponent("Test.ftc/media/REC_1.mov")).edit?.timeline?.notes?.first?.placement, .full)
    }

    func testMinimumInSettingsAndHint() async throws {
        let name = "test-notes-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NoteKitStore(defaults: defaults)
        XCTAssertEqual(store.kit.minimumNoteLength, 2)
        store.setMinimum(3)
        XCTAssertEqual(NoteKitStore(defaults: defaults).kit.minimumNoteLength, 3)
        store.setMinimum(-1)
        XCTAssertEqual(store.kit.minimumNoteLength, 0)
        store.setMinimum(500)
        XCTAssertEqual(store.kit.minimumNoteLength, NoteKit.longestMinimum)
        store.setMinimum(.nan)
        XCTAssertEqual(store.kit.minimumNoteLength, 2)
        try await shot(NotesSettings(kits: store).background(Color(white: 0.2)), CGSize(width: 640, height: 600), "notes-settings-minimum")
    }

    func testPlacementShots() async throws {
        let (edit, dir) = try await open()
        defer { edit.close(); try? FileManager.default.removeItem(at: dir) }
        edit.seek(1)
        edit.addNote(x: 0.4, y: 0.35); edit.finishNote("Article about the lake trip")
        let id = try XCTUnwrap(edit.selectedNote?.id)
        edit.tagNote(id, .screenshot)
        edit.placeNote(id, .beside)
        edit.setLink(id, "https://example.com/the-lake-trip")
        edit.dragNote(id) { $0.start = 0.8; $0.end = 1.4 }
        edit.endDrag("Move Note")
        edit.seek(1)
        edit.selection = .note(id)
        let back = Color(white: 0.2)
        for (w, h) in [(640.0, 360.0), (480.0, 270.0), (560.0, 315.0)] {
            try await shot(NoteLayer(edit: edit).background(back), CGSize(width: w, height: h), "note-chips-\(Int(w))")
        }
        edit.editLink(id)
        try await shot(NoteLayer(edit: edit).background(back), CGSize(width: 640, height: 360), "note-link-field")
        edit.closeLink()
        // A note low in the picture has them above it.
        edit.dragNote(id) { $0.y = 0.85 }
        edit.endDrag("Move Note")
        try await shot(NoteLayer(edit: edit).background(back), CGSize(width: 560, height: 315), "note-chips-low")
        // The row, with the short note's dashed end, and the card.
        edit.seek(1)
        edit.grip.tip = (id, 120)
        try await shot(EditTimeline(edit: edit).background(Color.black), CGSize(width: 800, height: 330), "notes-row-short", wait: 1)
        edit.grip.tip = nil
        XCTAssertTrue(try XCTUnwrap(edit.note(id)).isShort(edit.kits.kit.minimumNoteLength, length: edit.length))
    }
}
