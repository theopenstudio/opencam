import AppKit
import Assist
@testable import Agents
@testable import Interop
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Render
@testable import Transcription
import XCTest

/// The readable transcript, and when it is made. Made-up people and takes, in a temporary folder.
/// No speech model runs, nothing is downloaded and nothing makes a sound.
final class TakeTranscriptTests: XCTestCase {
    private let fm = FileManager.default
    private var dir = URL(fileURLWithPath: "/"), movie = URL(fileURLWithPath: "/"), mine = URL(fileURLWithPath: "/")

    override func setUp() async throws {
        dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir.appendingPathComponent("takes"), withIntermediateDirectories: true)
        Transcript.folder = dir.appendingPathComponent("words")
        WordsToGetRight.home = try XCTUnwrap(UserDefaults(suiteName: "transcript-tests"))
        WordsToGetRight.home.removePersistentDomain(forName: "transcript-tests")
        movie = dir.appendingPathComponent("takes/REC_1.mov")
        try await SoundFixture.movie(movie, seconds: 20)
        mine = try tone("REC_1.WAV", 20)
    }

    override func tearDown() {
        Transcript.folder = Caches.folder
        WordsToGetRight.home = .standard
        try? fm.removeItem(at: dir)
    }

    private func tone(_ name: String, _ seconds: Double) throws -> URL {
        try SoundFixture.wav((0..<Int(seconds * 48_000)).map { Float(0.3 * sin(Double($0) * 0.05)) }, in: movie.deletingLastPathComponent(), name: name)
    }

    /// Words half a second long, one after another from `at`, in the file's own time.
    private func words(_ text: String, from at: Double) -> [Word] {
        text.split(separator: " ").enumerated().map { Word(text: String($1), start: at + Double($0) / 2, end: at + Double($0) / 2 + 0.4) }
    }

    /// A guest's own recording, beside the take.
    private func theirs(_ name: String, seconds: Double) async throws -> URL {
        try await SoundFixture.movie(movie.deletingLastPathComponent().appendingPathComponent("\(name).mov"), seconds: seconds)
        return try tone("\(name).WAV", seconds)
    }

    private func save(guests: [Guest], podcast: Bool = true) throws {
        var take = Take(startedAt: ISO8601DateFormatter().date(from: "2026-12-29T14:05:00Z")!, duration: 20,
                        video: .init(file: "REC_1.mov", width: 160, height: 96, fps: 30, codec: "hevc", droppedFrames: 0),
                        audio: .init(file: "REC_1.WAV", device: "Mic", sampleRate: 48_000), camera: "Camera", segments: [], mutes: [], marks: [], lineTimes: [])
        take.podcast = podcast
        try take.jsonData().write(to: movie.deletingPathExtension().appendingPathExtension("take.json"))
        var edit = try Edit.load(for: movie)
        edit.title = "Weekly call"
        var t = Timeline()
        t.guests = guests.isEmpty ? nil : guests
        edit.timeline = t
        try edit.save(for: movie)
    }

    private func sam(_ shots: [Timeline.Picture]) -> Guest { Guest(id: "guest-sam", name: "Sam", voices: ["REC_1.mov": shots]) }

    private func body(_ text: String) -> [String] { text.components(separatedBy: "\n").filter { $0.hasPrefix("[") } }

    // MARK: Turns

    func testTwoPeopleInTurnsAndOverEachOther() async throws {
        let their = try await theirs("sam", seconds: 20)
        try save(guests: [sam([.init(file: "sam.mov", offset: 0, length: 20)])])
        Transcript.save(words("So welcome. Tell me what you build all day.", from: 1) + words("That is great.", from: 9), for: mine)
        // The second sentence starts while you are still asking.
        Transcript.save(words("Yes.", from: 3.2) + words("Mostly small tools for cloth.", from: 6), for: their)
        WordsToGetRight.save([.init(word: "Claude", alsoHeard: "cloth")])
        let read = try await TakeTranscript.read(movie)
        XCTAssertTrue(read.made)
        XCTAssertEqual(body(read.text), [
            "[00:01] You: So welcome. Tell me what you build all day.",
            "[00:03] Sam: Yes.",
            "[00:06] Sam: Mostly small tools for Claude.",
            "[00:09] You: That is great.",
        ], read.text)
    }

    func testAGuestWhoCameLateAndOneWithAGap() async throws {
        let their = try await theirs("sam", seconds: 8)
        let again = try await theirs("sam2", seconds: 4)
        // Came at 6 s, dropped at 10, back at 14. Each file starts at its own zero.
        try save(guests: [sam([.init(file: "sam.mov", offset: -6, length: 8, start: 6, end: 10), .init(file: "sam2.mov", offset: -14, length: 4, start: 14, end: 18)])])
        Transcript.save(words("Waiting for Sam. Still there?", from: 1) + words("You dropped.", from: 11), for: mine)
        // What the first file has after it dropped isn't in the take.
        Transcript.save(words("Sorry I am late.", from: 0.5) + words("Never heard.", from: 5), for: their)
        Transcript.save(words("Back again.", from: 1), for: again)
        let read = try await TakeTranscript.read(movie)
        XCTAssertEqual(body(read.text), ["[00:01] You: Waiting for Sam. Still there?", "[00:06] Sam: Sorry I am late.", "[00:11] You: You dropped.", "[00:15] Sam: Back again."], read.text)
        XCTAssertEqual(read.wavs.count, 3)
    }

    func testAMissingRecordingIsSaid() async throws {
        try save(guests: [sam([.init(file: "gone.mov", offset: 0, length: 20)])])
        Transcript.save(words("Hello.", from: 1), for: mine)
        let text = try await TakeTranscript.read(movie).text
        XCTAssertTrue(text.contains("Sam's recording can't be found"), text)
    }

    func testTheHeaderAndTheChat() async throws {
        _ = try await theirs("sam", seconds: 20)
        try save(guests: [sam([.init(file: "sam.mov", offset: 0, length: 20)])])
        Transcript.save(words("Hello.", from: 1), for: mine)
        var chat = ChatTrack()
        let now = Date()
        chat.lines = [
            .init(t: 4, at: now, from: "guest-sam", to: nil, name: "Sam", text: "the link\nis in the doc", only: false),
            .init(t: 5, at: now, from: nil, to: "guest-sam", name: "Ann", text: "can you hear me", only: true),
            .init(t: 3700, at: now, from: "guest-sam", to: nil, name: "Sam", text: "only for the host", only: true),
            .init(t: 3701, at: now, from: "guest-lee", to: nil, name: "Lee", text: "bye", only: false),
        ]
        try chat.save(for: movie)
        let read = try await TakeTranscript.read(movie)
        XCTAssertEqual(read.people, ["Sam", "Lee"], "Somebody who only wrote was there too")
        XCTAssertFalse(read.made, "Sam's recording hasn't been listened to")
        let lines = read.text.components(separatedBy: "\n")
        XCTAssertEqual(Array(lines.prefix(4)), ["Weekly call", lines[1], "Length: 00:20", "Who was there: You (recorded it), Sam, Lee"])
        XCTAssertTrue(lines[1].hasPrefix("29 December 2026, "), lines[1])
        XCTAssertEqual(Array(lines.suffix(6)), [
            "Chat",
            "[00:04] Sam: the link is in the doc",
            "[00:05] You to Sam (only you): can you hear me",
            "[1:01:40] Sam (only you): only for the host",
            "[1:01:41] Lee: bye",
            "",
        ])
    }

    func testATakeWithNoGuests() async throws {
        try save(guests: [], podcast: false)
        Transcript.save(words("Just me today.", from: 2), for: mine)
        let text = try await TakeTranscript.read(movie).text
        XCTAssertTrue(text.contains("Who was there: You (recorded it)\n"), text)
        XCTAssertEqual(body(text), ["[00:02] You: Just me today."])
        XCTAssertFalse(text.contains("Chat"))
        let by = await TranscriptMaker.withPeople(movie)
        XCTAssertFalse(by, "Nothing is made by itself")
    }

    func testTwoGuestsWithoutNamesAreToldApart() async throws {
        _ = try await theirs("a", seconds: 20)
        _ = try await theirs("b", seconds: 20)
        try save(guests: [Guest(id: "a", voices: ["REC_1.mov": [.init(file: "a.mov", offset: 0, length: 20)]]), Guest(id: "b", voices: ["REC_1.mov": [.init(file: "b.mov", offset: 0, length: 20)]])])
        let people = try await TakeTranscript.read(movie).people
        XCTAssertEqual(people, ["Guest", "Guest 2"])
    }

    // MARK: Names

    func testEachLineHasTheNameTheyCameInWithAndARenameWins() async throws {
        _ = try await theirs("sam", seconds: 20)
        try save(guests: [])
        try Guest.attachLink(to: movie, id: "guest-sam", name: "Sam Page", [.init(file: "sam.mov", offset: 0, length: 20)], color: 3)
        Transcript.save(words("Hello.", from: 1), for: mine)
        Transcript.save(words("Hi.", from: 3), for: dir.appendingPathComponent("takes/sam.WAV"))
        var chat = ChatTrack()
        chat.lines = [.init(t: 5, at: Date(), from: "guest-sam", to: nil, name: "Sam Page", text: "hey", only: false)]
        try chat.save(for: movie)
        var text = try await TakeTranscript.read(movie, host: "Ann").text
        XCTAssertTrue(text.contains("Who was there: Ann (recorded it), Sam Page\n"), text)
        XCTAssertEqual(body(text), ["[00:01] Ann: Hello.", "[00:03] Sam Page: Hi.", "[00:05] Sam Page: hey"])
        var edit = try Edit.load(for: movie)
        XCTAssertEqual(edit.timeline?.guests?.first?.color, 3, "Their color in the chat is kept")
        edit.timeline?.changeGuest("guest-sam") { $0.name = "Samira" }
        try edit.save(for: movie)
        text = try await TakeTranscript.read(movie, host: "Ann").text
        XCTAssertEqual(body(text), ["[00:01] Ann: Hello.", "[00:03] Samira: Hi.", "[00:05] Samira: hey"])
    }

    func testOneNameTwiceAndNoNameAreToldApart() {
        var t = Timeline()
        t.guests = [Guest(id: "a", name: "Sam"), Guest(id: "b", name: "Sam"), Guest(id: "c", name: " "), Guest(id: "d", name: "Your guest"), Guest(id: "e", name: "Ann")]
        XCTAssertEqual(t.speakers(host: "Ann"), ["a": "Sam", "b": "Sam 2", "c": "Guest", "d": "Guest 2", "e": "Ann 2"])
    }

    func testAloneYourNameIsTheSpeaker() async throws {
        try save(guests: [], podcast: false)
        Transcript.save(words("Just me.", from: 2), for: mine)
        let text = try await TakeTranscript.read(movie, host: "Ann").text
        XCTAssertEqual(body(text), ["[00:02] Ann: Just me."])
        let suite = try XCTUnwrap(UserDefaults(suiteName: "transcript-tests"))
        suite.set("  Ann Lee ", forKey: "call.name")
        XCTAssertEqual(Speaker.host(suite), "Ann Lee", "The name in Settings, Calls")
    }

    func testPackagesSayWhoForEveryWord() {
        var t = Timeline()
        t.guests = [Guest(id: "a", name: "Sam")]
        let said = words("Hello there.", from: 1) + [Word(text: "Hi.", start: 2.2, end: 2.6, who: "a")]
        let pieces = [Timeline.Piece(.init(start: 0, end: 20))]
        var finished = FinishedPackage(name: "REC_1", title: "Call", timeline: t, pieces: pieces, words: said, notes: [])
        finished.host = "Ann"
        XCTAssertEqual(finished.spoken.map(\.speaker), ["Ann", "Ann", "Sam"])
        XCTAssertEqual(FinishedPackage.readable(finished.spoken), "00:01  Ann: Hello there.\n\n00:02  Sam: Hi.\n")
        XCTAssertEqual(RawPackage.spoken(said, t, pieces, host: "Ann").map(\.speaker), ["Ann", "Ann", "Sam"])
        XCTAssertEqual(RawPackage.transcript(said, t, pieces, host: "Ann"), "00:01  Ann: Hello there.\n\n00:02  Sam: Hi.\n")
    }

    // MARK: Making it

    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var files: [String] { lock.withLock { all } }
        func add(_ name: String) { lock.withLock { all.append(name) } }
    }

    @MainActor private func maker(_ heard: Heard, slow: Duration = .zero) -> TranscriptMaker {
        let maker = TranscriptMaker()
        maker.queue = TranscriptQueue()
        maker.wait = .milliseconds(10)
        maker.ready = { .yes }
        maker.ear = { wav, _, _ in
            heard.add(wav.lastPathComponent)
            try await Task.sleep(for: slow)
            return [Word(text: "Hi.", start: 1, end: 1.4)]
        }
        return maker
    }

    private func room() async throws {
        _ = try await theirs("sam", seconds: 20)
        try save(guests: [sam([.init(file: "sam.mov", offset: 0, length: 20)])])
    }

    @MainActor func testMeetingWaitsForGuestsAndConsentAndKeepsNotes() async throws {
        try await room()
        let suite = UUID().uuidString, d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let heard = Heard(), maker = maker(heard), book = MeetingBook(maker)
        maker.host = { "Casey" }
        book.source.defaults = d
        book.source.connected = { [.chatgpt] }
        var coming = true, requests: [String] = []
        maker.coming = { _ in coming }
        book.summarize = { _, speech in requests.append(speech); return "Two greetings" }
        book.start(movie)
        book.update(movie) { $0.notes = "Keep this" }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(heard.files.isEmpty)
        coming = false
        await book.tasks[movie]?.value
        let first = try XCTUnwrap(Meeting.read(movie))
        XCTAssertEqual(first.participants, ["Casey", "Sam"])
        XCTAssertTrue(first.transcript.contains("Sam: Hi."), first.transcript)
        XCTAssertTrue(first.transcript.contains("Casey: Hi."))
        XCTAssertTrue(requests.isEmpty)
        d.set(try XCTUnwrap(book.route).destination, forKey: MeetingRoute.key)
        book.start(movie)
        await book.tasks[movie]?.value
        XCTAssertEqual(requests, [first.transcript])
        XCTAssertEqual(try Meeting.read(movie)?.summary, "Two greetings")
        XCTAssertEqual(try Meeting.read(movie)?.notes, "Keep this")
        XCTAssertFalse(MeetingRoute(.plan, defaults: d).allowed(d))
        d.set(true, forKey: Gateway.onKey)
        XCTAssertFalse(MeetingRoute(.chatgpt, defaults: d).allowed(d))
        XCTAssertTrue(Meeting.assets(movie).contains { $0.lastPathComponent == "sam.WAV" })
    }

    @MainActor func testMeetingResumesAfterRestartAndMovesWithTake() async throws {
        try save(guests: [], podcast: false)
        Transcript.save(words("Project update.", from: 2), for: mine)
        try Meeting.change(movie) { $0.notes = "Written before quitting" }
        let item = await TakeLibrary.item(movie)
        XCTAssertTrue(item.hasMeeting)
        let book = MeetingBook(TranscriptMaker())
        book.source.connected = { [] }
        book.load([movie])
        await book.tasks[movie]?.value
        let saved = try XCTUnwrap(Meeting.read(movie))
        XCTAssertFalse(saved.pending)
        XCTAssertTrue(saved.transcript.contains("Project update."))
        XCTAssertEqual(saved.notes, "Written before quitting")
        let files = try TakeLibrary.files(of: movie)
        XCTAssertTrue(files.contains { TakeLibrary.same($0, Meeting.url(movie)) })
        let scanned = try XCTUnwrap(files.first { $0.lastPathComponent == movie.lastPathComponent })
        XCTAssertEqual(book[scanned], saved)
        let moved = dir.appendingPathComponent("New project")
        try fm.moveItem(at: movie.deletingLastPathComponent(), to: moved)
        let newMovie = moved.appendingPathComponent(movie.lastPathComponent)
        XCTAssertEqual(try Meeting.read(newMovie), saved)
        XCTAssertTrue(Meeting.assets(newMovie).contains(newMovie))
    }

    @MainActor func testMeetingSummaryChecksPermissionBetweenSections() async throws {
        let speech = String(repeating: "a", count: 12000) + "End"
        let run: ClaudeCode.Run = { _, text, _ in
            try JSONEncoder().encode(["summary": text == "End" ? "Second" : "First"])
        }
        let summary = try await MeetingBook.summary(speech, run: run) { true }
        XCTAssertEqual(summary, "First\n\nSecond")
        var checks = 0
        do {
            _ = try await MeetingBook.summary(speech, run: run) { checks += 1; return checks == 1 }
            XCTFail("The second section needs permission too")
        } catch { XCTAssertEqual(checks, 2) }
    }

    @MainActor func testSoloMeetingReusesWordsWithoutDownload() async throws {
        try save(guests: [], podcast: false)
        Transcript.save(words("Just me today.", from: 2), for: mine)
        let maker = TranscriptMaker(), book = MeetingBook(maker)
        maker.ready = { XCTFail("Cached transcript"); return .no }
        book.source.connected = { [] }
        book.start(movie)
        await book.tasks[movie]?.value
        XCTAssertEqual(try Meeting.read(movie)?.transcript, "[00:02] You: Just me today.")
        let original = Data("damaged".utf8)
        try original.write(to: Meeting.url(movie))
        XCTAssertThrowsError(try Meeting.change(movie) { $0.notes = "Replacement" })
        XCTAssertEqual(try Data(contentsOf: Meeting.url(movie)), original)
    }

    @MainActor func testAfterACallEachVoiceIsHeardByItself() async throws {
        try await room()
        let heard = Heard(), maker = maker(heard)
        var coming = true
        maker.coming = { _ in coming }
        maker.later(movie)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(heard.files, [], "Waits for the guest's own recording")
        coming = false
        await maker.working?.value
        XCTAssertEqual(heard.files.sorted(), ["REC_1.WAV", "sam.WAV"])
        let made = try await TakeTranscript.read(movie).made
        XCTAssertTrue(made)
        // A second time, nothing is listened to again.
        maker.later(movie)
        await maker.working?.value
        XCTAssertEqual(heard.files.count, 2)
    }

    @MainActor func testWithNoSpeechModelNothingIsListenedToOrDownloaded() async throws {
        try await room()
        for ready in [Transcriber.Ready.needsDownload, .no] {
            let heard = Heard(), maker = maker(heard)
            maker.ready = { ready }
            maker.later(movie)
            await maker.working?.value
            XCTAssertEqual(heard.files, [])
        }
    }

    @MainActor func testARecordingStopsItAndItGoesOnAfter() async throws {
        try await room()
        let heard = Heard(), maker = maker(heard, slow: .milliseconds(150))
        var recording = false
        maker.busy = { recording }
        maker.later(movie)
        while heard.files.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        recording = true
        maker.stop()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(heard.files.count, 1, "Nothing is listened to while recording")
        XCTAssertNil(Transcript.saved(for: mine), "Stopped, so nothing is half saved")
        recording = false
        await maker.working?.value
        XCTAssertEqual(heard.files.count, 3, "The one that was stopped, again, and then the other")
        let made = try await TakeTranscript.read(movie).made
        XCTAssertTrue(made)
    }

    func testAFileAskedForTwiceIsHeardOnce() async throws {
        let heard = Heard(), queue = TranscriptQueue(), wav = mine
        let ear: TranscriptQueue.Ear = { _, _, _ in
            heard.add("x")
            try await Task.sleep(for: .milliseconds(50))
            return []
        }
        async let one: Void = queue.hear(wav, with: ear)
        async let two: Void = queue.hear(wav, with: ear)
        _ = try await (one, two)
        XCTAssertEqual(heard.files.count, 1)
        try await queue.hear(wav, again: true, with: ear)
        XCTAssertEqual(heard.files.count, 2)
    }

    // MARK: Copy and save

    private var item: TakeItem {
        TakeItem(name: "REC_1", movie: movie, wav: mine, project: nil, title: "Weekly call", date: Date(), length: 20, bytes: 1, width: 160, height: 96, marks: [], cuts: 0, stars: 0)
    }

    @MainActor private func app(_ heard: Heard) -> (AppModel, NSPasteboard) {
        let app = AppModel(), board = NSPasteboard.withUniqueName()
        app.transcriptBoard = board
        let fake = maker(heard)
        app.transcripts.queue = fake.queue
        app.transcripts.ear = fake.ear
        app.transcripts.ready = { .yes }
        app.transcripts.host = { "You" }
        return (app, board)
    }

    @MainActor private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done())
    }

    @MainActor func testCopyMakesItFirstAndSaysSo() async throws {
        try await room()
        let heard = Heard(), (app, board) = app(heard)
        defer { board.releaseGlobally() }
        app.copyTranscript(item)
        try await wait { board.string(forType: .string) != nil }
        XCTAssertEqual(heard.files.count, 2)
        XCTAssertTrue(board.string(forType: .string)?.contains("[00:01] Sam: Hi.") == true)
        XCTAssertEqual(app.overlayNotice?.text, "Copied the transcript of Weekly call.")
        // Made: copied at once, and saved where picked.
        let file = dir.appendingPathComponent("out.txt")
        app.pickTranscriptFile = { _ in file }
        app.saveTranscript(item)
        try await wait { self.fm.fileExists(atPath: file.path) }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), board.string(forType: .string))
        XCTAssertEqual(heard.files.count, 2)
    }

    @MainActor func testCopyAsksBeforeADownload() async throws {
        try await room()
        let heard = Heard(), (app, board) = app(heard)
        defer { board.releaseGlobally() }
        app.transcripts.ready = { .needsDownload }
        var asked = 0
        app.askForSpeechModel = { _ in asked += 1 }
        app.copyTranscript(item)
        try await wait { asked == 1 }
        XCTAssertEqual(heard.files, [])
        XCTAssertNil(board.string(forType: .string))
        XCTAssertTrue(app.transcribing.isEmpty, "Cancel, and it can be asked again")
    }

    // MARK: An AI program

    func testTheAgentToolGivesTheSameTextWithNamesAndChat() async throws {
        let project = dir.appendingPathComponent("takes")
        let their = try await theirs("sam", seconds: 20)
        try save(guests: [sam([.init(file: "sam.mov", offset: 0, length: 20)])])
        Transcript.save(words("How are you?", from: 1), for: mine)
        Transcript.save(words("Fine thanks.", from: 3), for: their)
        var chat = ChatTrack()
        chat.lines = [.init(t: 2, at: Date(), from: "guest-sam", to: nil, name: "Sam", text: "hi", only: true)]
        try chat.save(for: movie)
        // The list of takes finds it in a folder of its own, as older takes are.
        let folder = project.appendingPathComponent("Calls")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for url in try fm.contentsOfDirectory(at: project, includingPropertiesForKeys: nil) where url.lastPathComponent != "Calls" { try fm.moveItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent)) }
        movie = folder.appendingPathComponent("REC_1.mov")
        let server = AgentServer(library: { AgentLibrary(root: project) }, folder: dir.appendingPathComponent("notes"), mayCut: { false }, patience: 0, host: { "Ann" })
        func ask(_ given: [String: Any]) async throws -> String {
            let line = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "get_transcript", "arguments": given]])
            let answer = await server.answer(String(decoding: line, as: UTF8.self))
            let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(answer).utf8)) as? [String: Any])
            return try XCTUnwrap(((all["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String)
        }
        let id = "Calls/REC_1"
        let text = try await ask(["take": id, "as_text": true]), same = try await TakeTranscript.read(movie, host: "Ann").text
        XCTAssertEqual(text, same)
        let all = try await ask(["take": id])
        let full = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(all.utf8)) as? [String: Any])
        XCTAssertEqual((full["lines"] as? [[String: Any]])?.map { $0["speaker"] as? String }, ["Ann", "Sam"])
        XCTAssertEqual(full["people"] as? [String], ["Ann", "Sam"])
        let each = try await ask(["take": id, "words": true])
        let listed = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(each.utf8)) as? [String: Any])?["words"] as? [[Any]])
        XCTAssertEqual(listed.map { $0.last as? String }, ["Ann", "Ann", "Ann", "Sam", "Sam"])
        XCTAssertEqual((full["chat"] as? [[String: Any]])?.first?["only_you"] as? Bool, true)
    }
}
