import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

final class TranscriptTests: XCTestCase {
    /// Half a second a word, the first four fifths of it spoken.
    private func words(_ text: String) -> [Word] {
        text.split(separator: " ").enumerated().map { Word(text: String($1), start: Double($0) / 2, end: Double($0) / 2 + 0.4) }
    }

    func testSplitAndTidy() {
        let w = Transcript.split(" Hello there ", start: 1, end: 2)
        XCTAssertEqual(w.map(\.text), ["Hello", "there"])
        XCTAssertEqual(w[1].start, 1.5, accuracy: 0.001)
        XCTAssertEqual(w[1].end, 2, accuracy: 0.001)
        XCTAssertEqual(Transcript.split(" ", start: 0, end: 1), [])
        XCTAssertEqual(Transcript.tidy([Word(text: ",", start: 1, end: 1.1), Word(text: "So", start: 0, end: 1)]).map(\.text), ["So,"])
    }

    func testSilenceIsNotPartOfAWord() {
        // Voice from 2 to 2.4 and from 5 to 5.5, a click at 4, a quiet room.
        let loud = Loudness(levels: (0..<700).map { i in (200..<240).contains(i) || (500..<550).contains(i) || (400..<403).contains(i) ? 0.2 : 0.002 })
        let out = loud.tighten([Word(text: "Um,", start: 0, end: 2.5), Word(text: "so", start: 2.5, end: 5.52), Word(text: "quiet", start: 5.7, end: 6.4)])
        XCTAssertEqual(out[0].start, 1.94, accuracy: 0.02)
        XCTAssertEqual(out[0].end, 2.48, accuracy: 0.02)
        XCTAssertEqual(out[1].start, 4.94, accuracy: 0.02)
        XCTAssertEqual(out[1].end, 5.52, accuracy: 0.001)
        XCTAssertEqual(out[2], Word(text: "quiet", start: 5.7, end: 6.4))
        let silent = [Word(text: "a", start: 0, end: 1)]
        XCTAssertEqual(Loudness(levels: [Float](repeating: 0, count: 100)).tighten(silent), silent)
    }

    /// Listens to a real recording. RECORDER_WAV names it.
    func testListen() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_WAV"] else { throw XCTSkip("no RECORDER_WAV") }
        let start = Date()
        let words = try await Transcriber.words(of: URL(fileURLWithPath: path))
        print("LISTENED", Date().timeIntervalSince(start), words.map { "\($0.text)[\(String(format: "%.2f-%.2f", $0.start, $0.end))]" }.joined(separator: " "))
        XCTAssertFalse(words.isEmpty)
    }

    func testBarkWordsStayApart() {
        let w = [Word(text: "a", start: 0, end: 0.5), Word(text: "b", start: 0.4, end: 0.6), Word(text: "c", start: 1, end: 1.2)]
        XCTAssertEqual(Bark.apart(w).map(\.end), [0.4, 0.6, 1.2])
        XCTAssertEqual(Bark.apart([]), [])
    }

    func testFind() {
        let w = words("Um, I like this. You know, uh the THING is, you knew")
        XCTAssertEqual(Transcript.fillers(in: w), [.init(words: 0..<1, sure: true), .init(words: 2..<3, sure: false), .init(words: 4..<6, sure: false), .init(words: 6..<7, sure: true)])
        XCTAssertEqual(Transcript.find("the thi", in: w), [7..<9])
        XCTAssertEqual(Transcript.find("you", in: w).count, 2)
        XCTAssertEqual(Transcript.find("  ", in: w), [])
        let t = Timeline(), p = t.pieces(in: 10)
        XCTAssertEqual(t.word(at: 1.2, p, in: w), 2)
        XCTAssertEqual(t.word(at: 9, p, in: w), w.count - 1)
    }

    func testWordCutIndexMatchesIndividualChecks() {
        var t = Timeline()
        let fill = Timeline.Fill(file: "part", parts: [.init(start: 1, end: 2), .init(start: 3, end: 4)])
        let part = Timeline.Cut(start: 5, end: 5, why: "Insert", fill: fill)
        t.cuts = [
            .init(start: 1, end: 2, why: "Words"),
            .init(start: 0.5, end: 3, why: "Cut"),
            .init(start: 3, end: 4, why: "Pause", gone: true),
            .init(start: 4, end: 5, why: "Cut", on: false, gone: true),
            part, .init(start: 5, end: 6, why: "Retake", settled: true),
            .init(start: 6, end: 7, why: "Deleted", gone: true)
        ]
        let indexed = t.wordCuts()
        let main = (0...28).map { i in Word(text: String(i), start: Double(i) / 4, end: Double(i) / 4) }
        for id in [nil, part.id, UUID()] {
            for var word in main.reversed() {
                word.cut = id
                XCTAssertEqual(indexed(word), t.isCut(word), word.text)
            }
        }
        XCTAssertEqual(t.transcript(main.reversed(), parts: [:]), main.filter { $0.middle < 5 || $0.middle >= 7 })
        t.cuts.removeAll()
        XCTAssertTrue(indexed(main[2]))
        XCTAssertFalse(t.wordCuts()(main[2]))
    }

    func testCutAndPutBack() {
        let w = words("a b c d e f g h")
        var t = Timeline()
        t.cutWords(2..<6, of: w, why: "Words", in: 4)
        XCTAssertEqual(w.map(t.isCut), [false, false, true, true, true, true, false, false])
        XCTAssertEqual(t.cuts[0].start, 1)
        XCTAssertEqual(t.cuts[0].end, 3, accuracy: 0.001)  // up to the next word, not into it
        t.restoreWords(3..<4, of: w)
        XCTAssertEqual(w.map(t.isCut), [false, false, true, false, true, true, false, false])
        t.restoreWords(0..<8, of: w)
        XCTAssertEqual(t.cuts, [])
        // Retakes come back whole, and added parts stay.
        t.recordOver(.init(start: 1, end: 3), with: .init(file: "x", parts: [.init(start: 0, end: 1)]), in: 4)
        t.insert(.init(file: "y", parts: [.init(start: 0, end: 1)]), at: 1.5)
        t.restoreWords(2..<3, of: w)
        XCTAssertEqual(t.cuts.map(\.on), [false, true])
    }

    /// A retake, an added part and a deleted part.
    func testParts() {
        let main = words("a b c d e f g h"), one = words("x y z"), two = words("p q")
        var t = Timeline()
        t.recordOver(.init(start: 1, end: 2), with: .init(file: "1", parts: [.init(start: 0, end: 1.5)]), in: 4)
        t.insert(.init(file: "2", parts: [.init(start: 0, end: 1)]), at: 3)
        t.delete(.init(start: 0, end: 0.5), in: 4)
        func all() -> [Word] { t.transcript(main, parts: ["1": one, "2": two]) }
        var w = all()
        XCTAssertEqual(w.map(\.text).joined(), "bcdxyzefpqgh")
        XCTAssertEqual(w.filter { !t.isCut($0) }.map(\.text).joined(), "bxyzefpqgh")
        func pieces() -> [Timeline.Piece] { t.pieces(in: 4, files: ["1", "2"]) }
        // The cut video: b 0 to 0.5, xyz to 2, ef to 3, pq to 4, gh to 5.
        for (i, at) in [(0, 0), (3, 0.5), (5, 1.5), (6, 2), (8, 3), (9, 3.5), (10, 4)] as [(Int, Double)] {
            XCTAssertEqual(t.output(of: w[i], pieces()), at, accuracy: 0.001)
            XCTAssertEqual(t.word(at: at + 0.01, pieces(), in: w), i)
        }
        // Across both: the end of the retake and the start of what follows.
        t.cutWords(5..<7, of: w, why: "Words", in: 4)
        XCTAssertEqual(w.filter { !t.isCut($0) }.map(\.text).joined(), "bxyfpqgh")
        XCTAssertEqual(all().map(\.text), w.map(\.text))
        t.restoreWords(5..<7, of: w)
        XCTAssertEqual(w.filter { !t.isCut($0) }.map(\.text).joined(), "bxyzefpqgh")
        t.cuts[t.cuts.firstIndex { $0.fill?.file == "1" }!].settled = true
        w = all()
        XCTAssertEqual(w.map(\.text).joined(), "bxyzefpqgh")
    }

    @MainActor
    func testInTheEditor() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["RECORDER_TAKE"] else { throw XCTSkip("no RECORDER_TAKE") }
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let all = await TakeLibrary.scan(URL(fileURLWithPath: path)).0
        let source = try XCTUnwrap(all.first)
        let files = try CaptureEngine.newFiles(root: root, date: Date(), folder: root.appendingPathComponent("Test.ftc/media"))
        try fm.copyItem(at: source.movie, to: files.movie)
        try fm.copyItem(at: XCTUnwrap(source.wav), to: files.wav)
        let w = words("So um this is what I wanted to say today")
        Transcript.save(w, for: files.wav)
        defer { try? fm.removeItem(at: Transcript.cache(for: files.wav)) }
        let edit = EditorModel(await TakeLibrary.item(files.movie))
        defer { edit.close() }
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(edit.words, .ready(w))
        edit.wordPick = 1..<2
        edit.deleteSelection()
        XCTAssertNil(edit.wordPick)
        XCTAssertTrue(edit.timeline.isCut(w[1]))
        XCTAssertEqual(try TakeStore.read(files.movie).edit?.timeline?.cuts.map(\.why), ["Words"])
        edit.undo()
        XCTAssertFalse(edit.timeline.isCut(w[1]))
        edit.cut([1..<2, 5..<7], why: "Filler")
        edit.seek(4)
        guard let out = env["RECORDER_SHOTS"] else { return }
        let suite = UUID().uuidString, preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let host = NSHostingView(rootView: TranscriptPanel(model: .shared, edit: edit).defaultAppStorage(preferences).padding(12).preferredColorScheme(.dark).background(Color.black))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        edit.seek(3.1)
        try await Task.sleep(for: .seconds(0.5))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("transcript.png"))

        func find(_ v: NSView) -> WordsView? { v as? WordsView ?? v.subviews.lazy.compactMap(find).first }
        let text = try XCTUnwrap(find(host)).textStorage
        func size() -> CGFloat? { (text?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize }
        XCTAssertEqual(size(), 16.5)
        func crossedOut(_ word: String) throws -> Bool {
            let storage = try XCTUnwrap(text)
            let at = (storage.string as NSString).range(of: word).location
            guard at != NSNotFound else { XCTFail("Missing word " + word); return false }
            return storage.attribute(.strikethroughStyle, at: at, effectiveRange: nil) != nil
        }
        XCTAssertTrue(try crossedOut("um"))
        XCTAssertFalse(try crossedOut("this"))
        XCTAssertTrue(try crossedOut("wanted"))
        preferences.set(10.0, forKey: "transcript.size")
        try await Task.sleep(for: .seconds(0.5))
        XCTAssertEqual(size(), 10)
    }

    /// Tests never write in the person's ~/Library/Caches/Recorder: heard words, voices, tones and the library's view of them all go to the run's own folder.
    func testCachesStayOutOfTheLibraryInTests() {
        let library = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Recorder").standardizedFileURL
        XCTAssertNotEqual(Caches.folder.standardizedFileURL, library)
        XCTAssertTrue(Caches.folder.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        XCTAssertEqual(Transcript.cache(for: URL(fileURLWithPath: "/tmp/REC_x.wav")).deletingLastPathComponent().path, Caches.folder.path)
        XCTAssertEqual(TakeLibrary.cache, Caches.folder)
        XCTAssertEqual(EditorModel.caches, Caches.folder)
    }
}
