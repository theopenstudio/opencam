@testable import Assist
import AppKit
import Capture
@testable import Document
@testable import Editing
@testable import Recorder
import SwiftUI
import Transcription
import XCTest

/// The script chat in the editor: which script it is about, that it and Record's stay apart, and that it changes a script and never a video.
/// No AI is asked, and everything is in a temporary folder.
@MainActor
final class EditorChatTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")
    private var suite = ""
    private var defaults = UserDefaults.standard
    private let calls = Calls()
    private var app: AppModel!
    private var edits: [EditorModel] = []
    private var window: NSWindow?
    private let keys = ["editorChatOpen", "footageOpen", "editTab", EditorTileStore.key(tall: false), EditorTileStore.key(tall: true)]
    private var was: [Any?] = []

    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var _all: [(system: String, text: String)] = [], _answer = "", _held = false
        var all: [(system: String, text: String)] { lock.withLock { _all } }
        var answer: String { get { lock.withLock { _answer } } set { lock.withLock { _answer = newValue } } }
        /// Answers wait until it is false.
        var held: Bool { get { lock.withLock { _held } } set { lock.withLock { _held = newValue } } }
        func ran(_ system: String, _ text: String) { lock.withLock { _all.append((system, text)) } }
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("editor-chat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        suite = "editor-chat-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        was = keys.map { UserDefaults.standard.object(forKey: $0) }
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        calls.answer = answer("Try this.", [(["Two."], ["Better."])])
        app = AppModel(engine: PretendEngine(), chats: source)
        app.scripts.folder = dir
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
        app.edit = nil
        app.prompter.clear()
        app = nil
        edits.forEach { $0.close() }
        edits = []
        for (k, v) in zip(keys, was) { UserDefaults.standard.set(v, forKey: k) }
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
    }

    private var store: ScriptChatStore { ScriptChatStore(root: dir.appendingPathComponent("chats")) }

    private var source: ScriptChatModel.Source {
        let calls = calls
        return .init(
            run: { { system, text, _ in
                calls.ran(system, text)
                let answer = calls.answer
                while calls.held { try await Task.sleep(for: .milliseconds(10)) }
                return Data(answer.utf8)
            } },
            reader: { "plan" }, connected: { true }, library: { .init(folder: nil) }, defaults: defaults, store: store,
            today: { Date(timeIntervalSince1970: 1_800_000_000) }, trash: { try FileManager.default.removeItem(at: $0) })
    }

    private func answer(_ reply: String, _ changes: [([String], [String])] = []) -> String {
        let all: [String: Any] = ["reply": reply, "suggestions": changes.map { ["old": $0.0, "new": $0.1] }]
        return String(decoding: try! JSONSerialization.data(withJSONObject: all), as: UTF8.self)
    }

    private static let text = "---\ntitle: Desk\n---\nOne.\n\nTwo.\n\nThree.\n"
    private func file(_ name: String = "Desk", _ text: String = text) throws -> URL { try ScriptFile.create(title: name, text: text, in: dir) }

    /// A take with this script, open in the editor. `words: false`: nothing was said.
    @discardableResult
    private func open(_ script: Take.Script?, take n: Int = 1, words: Bool = true, wide: Bool = true) async throws -> EditorModel {
        let movie = try await DrawnTakes.make(dir, n, title: "Take \(n)", wide: wide, seconds: 6)
        if !words { Transcript.save([], for: movie.deletingPathExtension().appendingPathExtension("WAV")) }
        try TakeStore.register(movie)
        try TakeStore.update(movie) {
            $0.recording = Take(startedAt: Date(timeIntervalSince1970: 1_800_000_000), duration: 6, video: .init(file: movie.lastPathComponent, width: 1280, height: 720, fps: 2, codec: "h264", droppedFrames: 0),
                                audio: .init(file: movie.deletingPathExtension().lastPathComponent + ".WAV", device: "Mic", sampleRate: 48000), camera: "Camera", script: script, segments: [], mutes: [], marks: [], lineTimes: [])
        }
        let edit = EditorModel(await TakeLibrary.item(movie))
        edits.append(edit)
        for _ in 0..<200 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
        for _ in 0..<100 { if case .ready = edit.words { break }; try await Task.sleep(for: .milliseconds(20)) }
        app.edit = edit
        return edit
    }

    private func script(_ url: URL?, _ title: String = "Desk", _ lines: [String] = ["One.", "Two.", "Three."]) -> Take.Script { .init(path: url?.path, title: title, lines: lines) }

    private var chat: ScriptChatModel { app.editorChat.model }

    private func ask(_ chat: ScriptChatModel, _ words: String) async throws {
        chat.message = words
        chat.send()
        try await settle(chat)
    }
    private func settle(_ chat: ScriptChatModel) async throws {
        for _ in 0..<500 where chat.working { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(chat.working)
    }

    // MARK: Which script it is about

    func testTheFileWhileItIsThere() async throws {
        let url = try file()
        // Changed since the take: the chat is about the script as it is now.
        try ScriptFile(url).save("One.\n\nTwo.\n\nFour.\n")
        try await open(script(url))
        XCTAssertNil(chat.script, "nothing is read before the chat is open")
        app.toggleEditorChat()
        XCTAssertEqual(chat.kind, .script)
        XCTAssertEqual(chat.script?.lines, ["One.", "Two.", "Four."])
        XCTAssertNil(chat.block)
        XCTAssertTrue(chat.canChange)
        XCTAssertTrue(calls.all.isEmpty, "opening it sends nothing")
        chat.message = "Typed, not sent"
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(calls.all.isEmpty, "and neither does typing")
        chat.send()
        try await settle(chat)
        XCTAssertEqual(calls.all.count, 1)
        XCTAssertTrue(calls.all[0].text.contains("Four."))
        XCTAssertEqual(store.load(.init(url: url, title: "Desk")).lines.count, 2, "kept with the script, where Record looks")
    }

    func testTheFileIsGone() async throws {
        let url = try file()
        try await open(script(url))
        app.toggleEditorChat()
        try await ask(chat, "While it is there")
        let one = try XCTUnwrap(chat.chat.lines.last?.suggestions.first)
        try FileManager.default.removeItem(at: url)
        chat.message = "And now?"
        app.editorChat.readIfShown()
        XCTAssertEqual(chat.kind, .recorded)
        XCTAssertEqual(chat.script?.lines, ["One.", "Two.", "Three."])
        XCTAssertEqual(chat.chat.lines.count, 2, "the same conversation")
        XCTAssertEqual(chat.message, "And now?", "and the same question")
        XCTAssertNil(chat.block)
        // Nothing to use it on, and no file is made.
        XCTAssertFalse(chat.canChange)
        chat.use(one.id)
        XCTAssertEqual(chat.suggestion(one.id)?.state, .open)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        chat.send()
        try await settle(chat)
        XCTAssertEqual(chat.chat.lines.count, 4)
        XCTAssertTrue(calls.all[1].text.contains("Two."))
        // It comes back, for example from the Trash.
        try Data(Self.text.utf8).write(to: url)
        app.editorChat.readIfShown()
        XCTAssertEqual(chat.kind, .script)
        XCTAssertEqual(chat.chat.lines.count, 4)
        chat.use(one.id)
        XCTAssertEqual(try ScriptFile(url).text, Self.text.replacingOccurrences(of: "Two.", with: "Better."))
    }

    func testOnlyLines() async throws {
        try await open(script(nil, "Idea"), take: 1)
        app.toggleEditorChat()
        XCTAssertEqual(chat.kind, .recorded)
        XCTAssertEqual(chat.script?.lines.count, 3)
        XCTAssertFalse(chat.canChange)
        try await ask(chat, "About the idea")
        XCTAssertEqual(store.load(.init(url: nil, title: "Idea")).lines.count, 2, "an idea's script has one chat")
        // Without a title there is no telling them apart, so each take has its own.
        try await open(script(nil, ""), take: 2)
        XCTAssertEqual(chat.kind, .recorded, "it is still open in the next take")
        XCTAssertTrue(chat.chat.lines.isEmpty)
        try await ask(chat, "Second")
        try await open(script(nil, "", ["Else."]), take: 3)
        XCTAssertTrue(chat.chat.lines.isEmpty)
        XCTAssertEqual(chat.script?.lines, ["Else."])
    }

    func testNoScriptIsAboutWhatWasSaid() async throws {
        let edit = try await open(nil)
        app.toggleEditorChat()
        XCTAssertEqual(chat.kind, .said)
        XCTAssertFalse(chat.canChange)
        XCTAssertNil(chat.block)
        XCTAssertEqual(chat.script?.lines.first, "Okay so um the first camera I bought was the wrong one.")
        // A cut is not said in the video.
        guard case let .ready(words) = edit.words else { return XCTFail("no words") }
        edit.seek(0); edit.markIn(); edit.seek(words[4].start - 0.01); edit.markOut()
        try await ask(chat, "Is it clear?")
        let sent = try XCTUnwrap(calls.all.first?.text)
        XCTAssertFalse(sent.contains("Okay so um"), "looked at again when it is sent")
        XCTAssertTrue(sent.contains("camera I bought"))
        XCTAssertEqual(store.load(.init(take: edit.take.name)).lines.count, 2)
    }

    func testNoScriptAndNoWords() async throws {
        try await open(nil, words: false)
        app.toggleEditorChat()
        XCTAssertNil(chat.script)
        XCTAssertEqual(chat.block, .noScript)
        try await ask(chat, "Hello?")
        XCTAssertTrue(calls.all.isEmpty)
    }

    func testAnEmptyFileIsNoScript() async throws {
        let url = try file("Empty", "---\ntitle: x\n---\n")
        try await open(script(url))
        app.toggleEditorChat()
        XCTAssertEqual(chat.kind, .recorded, "the lines it was recorded with")
        XCTAssertFalse(chat.canChange)
    }

    // MARK: Record's and the editor's

    func testTwoScriptsStayApart() async throws {
        let desk = try file(), other = try file("Other", "Uno.\n\nTwo.\n")
        app.prompter.load(try PrompterScript.load(other))
        try await open(script(desk))
        app.toggleEditorChat()
        app.scriptChat.message = "Typed in Record"
        chat.message = "Typed in the editor"
        calls.held = true
        calls.answer = answer("About the desk.")
        chat.send()
        for _ in 0..<200 where calls.all.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(chat.working)
        XCTAssertFalse(app.scriptChat.working)
        XCTAssertEqual(app.scriptChat.message, "Typed in Record")
        // Another script in Record, another take in the editor, and no take at all: the answer still finds its chat, and only that one.
        app.prompter.load(try PrompterScript.load(try file("Third", "Tre.")))
        try await open(script(other), take: 2)
        XCTAssertFalse(chat.working)
        XCTAssertTrue(chat.chat.lines.isEmpty)
        calls.held = false
        for _ in 0..<200 where store.load(.init(url: desk, title: "")).lines.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.load(.init(url: desk, title: "")).lines.map(\.text), ["Typed in the editor", "About the desk."])
        XCTAssertTrue(store.load(.init(url: other, title: "")).lines.isEmpty)
        XCTAssertTrue(chat.chat.lines.isEmpty)
        XCTAssertTrue(app.scriptChat.chat.lines.isEmpty)
        // Back to the first script in Record: what was typed there is still there.
        app.prompter.load(try PrompterScript.load(other))
        XCTAssertEqual(app.scriptChat.message, "Typed in Record")
        app.edit = edits[0]
        XCTAssertEqual(chat.chat.lines.count, 2)
    }

    func testTheSameScriptIsOneChat() async throws {
        let url = try file()
        app.prompter.load(try PrompterScript.load(url))
        app.prompter.jump(to: 2, how: .key)
        try await open(script(url))
        app.toggleEditorChat()
        app.scriptChat.message = "Half a question"
        calls.held = true
        chat.message = "From the editor"
        chat.send()
        XCTAssertTrue(app.scriptChat.working, "Record sees that an answer is on its way")
        XCTAssertEqual(app.scriptChat.message, "Half a question", "each has its own box")
        calls.held = false
        try await settle(chat)
        calls.answer = answer("Second.")
        try await ask(app.scriptChat, "From Record")
        XCTAssertEqual(chat.chat, app.scriptChat.chat)
        XCTAssertEqual(store.load(.init(url: url, title: "")).lines.map(\.text), ["From the editor", "Try this.", "From Record", "Second."], "neither wrote over the other")
        // Used in the editor: the script in Record changes too, at the same line. Undone in Record.
        let one = try XCTUnwrap(chat.chat.lines[1].suggestions.first)
        chat.use(one.id)
        XCTAssertEqual(app.prompter.script?.lines, ["One.", "Better.", "Three."])
        XCTAssertEqual(app.prompter.currentLine, 2)
        XCTAssertEqual(app.scriptChat.suggestion(one.id)?.state, .used)
        app.scriptChat.undo(one.id)
        XCTAssertEqual(try ScriptFile(url).text, Self.text)
        XCTAssertEqual(chat.suggestion(one.id)?.state, .open)
        XCTAssertEqual(chat.script?.lines, ["One.", "Two.", "Three."], "the editor's has it as it is now")
    }

    func testARenamedScriptKeepsBothOnOneChat() async throws {
        let url = try file()
        app.prompter.load(try PrompterScript.load(url))
        try await open(script(url))
        app.toggleEditorChat()
        try await ask(chat, "Before")
        app.renameScript("Table")
        XCTAssertEqual(app.scriptChat.chat.lines.count, 2)
        // The take knows only the old name.
        app.editorChat.readIfShown()
        XCTAssertEqual(chat.kind, .recorded)
        XCTAssertFalse(chat.canChange)
        try await ask(chat, "After")
        XCTAssertEqual(app.scriptChat.chat.lines.map(\.text), ["Before", "Try this."], "not mixed up")
        XCTAssertNil(app.problem)
    }

    // MARK: Use this

    func testUseThisAndUndoChangeOnlyTheScript() async throws {
        let url = try file(), edit = try await open(script(url)), timeline = edit.timeline, words = edit.words
        let movie = try Data(contentsOf: edit.take.movie), document = try TakeStore.read(edit.take.movie)
        app.toggleEditorChat()
        try await ask(chat, "Better?")
        let one = try XCTUnwrap(chat.chat.lines.last?.suggestions.first)
        XCTAssertEqual(try ScriptFile(url).text, Self.text, "nothing before Use this")
        chat.use(one.id)
        XCTAssertNil(chat.why[one.id])
        XCTAssertEqual(try ScriptFile(url).text, Self.text.replacingOccurrences(of: "Two.", with: "Better."))
        XCTAssertEqual(chat.script?.lines, ["One.", "Better.", "Three."])
        XCTAssertTrue(chat.hasVersions)
        XCTAssertEqual(edit.timeline, timeline)
        XCTAssertEqual(edit.words, words)
        XCTAssertEqual(try TakeStore.read(edit.take.movie), document, "the take keeps the lines it was recorded with")
        XCTAssertEqual(try Data(contentsOf: edit.take.movie), movie)
        XCTAssertFalse(edit.canUndo, "the editor's own Undo is about the video")
        XCTAssertNil(app.prompter.script, "nothing is opened in Record")
        chat.undo(one.id)
        XCTAssertEqual(try ScriptFile(url).text, Self.text)
        let versions = try FileManager.default.contentsOfDirectory(atPath: XCTUnwrap(chat.versions).path).filter { $0.hasPrefix("before ") }
        XCTAssertEqual(versions.count, 2)
    }

    func testAScriptChangedElsewhereIsReadAgain() async throws {
        let url = try file()
        try await open(script(url))
        app.toggleEditorChat()
        try await ask(chat, "Better?")
        let one = try XCTUnwrap(chat.chat.lines.last?.suggestions.first)
        // By another app, a moment ago: what it wrote stays.
        try Data("Zero.\n\nTwo.\n".utf8).write(to: url)
        chat.use(one.id)
        XCTAssertEqual(try ScriptFile(url).text, "Zero.\n\nBetter.\n")
        chat.undo(one.id)
        try Data("Only this.\n".utf8).write(to: url)
        chat.use(one.id)
        XCTAssertEqual(try ScriptFile(url).text, "Only this.\n")
        XCTAssertEqual(chat.why[one.id], ScriptChange.gone.errorDescription)
        XCTAssertEqual(chat.script?.lines, ["Only this."])
        XCTAssertThrowsError(try app.changeScript(at: url) { _ in "\n" }, "nothing left to read")
        XCTAssertThrowsError(try app.changeScript(at: dir.appendingPathComponent("No.md")) { $0 + "x" })
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("No.md").path))
    }

    /// A line of it is being edited in Record. That is saved first, and both changes are kept.
    func testALineBeingEditedInRecordIsSavedFirst() async throws {
        let url = try file()
        app.prompter.load(try PrompterScript.load(url))
        try await open(script(url))
        app.toggleEditorChat()
        try await ask(chat, "Better?")
        app.editScript(at: 0)
        let draft = try XCTUnwrap(app.prompter.draft)
        draft.text = draft.text.replacingOccurrences(of: "One.", with: "First.")
        chat.use(try XCTUnwrap(chat.chat.lines.last?.suggestions.first).id)
        XCTAssertNil(app.prompter.draft)
        XCTAssertEqual(try ScriptFile(url).text, Self.text.replacingOccurrences(of: "One.", with: "First.").replacingOccurrences(of: "Two.", with: "Better."))
        XCTAssertEqual(app.prompter.script?.lines, ["First.", "Better.", "Three."])
    }

    func testNotWhileTheCameraRolls() async throws {
        let url = try file()
        try await open(script(url))
        app.toggleEditorChat()
        try await ask(chat, "Better?")
        chat.engine(.recording)
        XCTAssertEqual(chat.block, .rolling)
        chat.use(try XCTUnwrap(chat.chat.lines.last?.suggestions.first).id)
        XCTAssertEqual(try ScriptFile(url).text, Self.text)
    }

    // MARK: The panel

    func testItStaysOpen() async throws {
        let url = try file(), edit = try await open(script(url))
        XCTAssertNotEqual(edit.inspector, .chat, "closed until someone opens it")
        app.toggleEditorChat()
        XCTAssertEqual(edit.inspector, .chat)
        XCTAssertTrue(edit.showsInspector)
        edit.change("Add") { $0.addLayers([Layer(.zoom, start: 1, end: 2)]) }
        edit.selectLayer(try XCTUnwrap(edit.timeline.layers?.first).id)
        XCTAssertEqual(edit.inspector, .layers, "a click shows its settings")
        edit.clearSelection()
        XCTAssertEqual(edit.inspector, .chat, "and it comes back")
        let next = EditorModel(edit.take)
        XCTAssertEqual(next.inspector, .chat, "remembered")
        next.close()
        // One or the other.
        edit.toggleFootage()
        XCTAssertEqual(edit.inspector, .footage)
        XCTAssertFalse(EditorModel.chatStays)
        app.toggleEditorChat()
        XCTAssertEqual(edit.inspector, .chat)
        XCTAssertFalse(EditorModel.footageStays)
        app.toggleEditorChat()
        XCTAssertFalse(edit.showsInspector && edit.inspector == .chat)
        XCTAssertFalse(EditorModel.chatStays)
        XCTAssertNil(EditorModel.stays)
    }

    /// What 1.114 wrote. The chat is in the side panel, so nothing about it changed.
    func testALayoutFrom1114StillLoads() throws {
        let saved = #"{"version":1,"tiles":{"rows":[{"tiles":["picture","inspector"],"even":true},{"tiles":["words","timeline"],"even":false},{"tiles":["tools"],"even":false}],"sizes":{"tools":{"small":{}},"words":{"points":{"_0":420}}}}}"#
        defaults.set(saved, forKey: EditorTileStore.key(tall: false))
        let t = EditorTileStore.load(tall: false, defaults)
        XCTAssertEqual(t.rows.map(\.tiles), [[.picture, .inspector], [.words, .timeline], [.tools]])
        XCTAssertEqual(t.sizes, [.tools: .small, .words: .points(420)])
        XCTAssertEqual(EditorPart.allCases.count, 5)
    }

    // MARK: Keys

    func testTypingIsNotTheEditorsKeys() async throws {
        let url = try file(), edit = try await open(script(url)), size = CGSize(width: 1300, height: 860)
        app.toggleEditorChat()
        let view = FirstMouse(rootView: EditorView(model: app, edit: edit).frame(width: size.width, height: size.height).environment(\.fit, Fit.of(size)).preferredColorScheme(.dark))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        self.window = window
        app.window = window
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(700))
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        let field = try XCTUnwrap(all(view).compactMap { $0 as? NSTextField }.first { "\($0.placeholderString ?? "") \($0.placeholderAttributedString?.string ?? "")".contains("Ask about your script") }, "the chat's box is in the editor: \(all(view).compactMap { ($0 as? NSTextField).map { "\(type(of: $0)) \($0.placeholderString ?? "-") \($0.accessibilityLabel() ?? "-") \($0.isEditable)" } })")
        func key(_ text: String, _ code: UInt16) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
        }
        edit.seek(2)
        window.makeFirstResponder(field)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(window.firstResponder is NSTextView)
        let before = edit.timeline
        for (text, code) in [("s", UInt16(1)), ("i", 34), ("o", 31), ("m", 46), (" ", 49), ("\u{7f}", 51), ("\u{F702}", 123), ("r", 15)] {
            XCTAssertFalse(app.handleKey(try key(text, code)), "\(text) goes to the box")
        }
        XCTAssertEqual(edit.timeline, before)
        XCTAssertNil(edit.selection)
        XCTAssertEqual(edit.player.rate, 0)
        XCTAssertNotNil(app.edit)
        // A click on the picture: the keys are the editor's again.
        let player = try XCTUnwrap(all(view).first { String(describing: type(of: $0.layer ?? CALayer())).contains("PlayerLayer") }), at = player.convert(CGPoint(x: player.bounds.midX, y: player.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            // As the app gets it, so what listens for clicks hears it.
            NSApp.postEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)), atStart: false)
            if let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp], until: Date(timeIntervalSinceNow: 1), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            try await Task.sleep(for: .milliseconds(100))
        }
        for _ in 0..<40 where window.firstResponder is NSText { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(window.firstResponder is NSText, "the box let go")
        edit.seek(2)
        let parts = edit.timeline
        XCTAssertTrue(app.handleKey(try key("s", 1)))
        XCTAssertNotEqual(edit.timeline, parts, "S splits")
        XCTAssertEqual(chat.message, "", "and nothing went in the box")
    }

    // MARK: Pictures

    /// `TILE_SHOTS=<folder>`: the chat in the editor, at every size and in each case, drawn offscreen. No window is shown.
    func testPictures() async throws {
        guard let folder = ProcessInfo.processInfo.environment["TILE_SHOTS"] else { throw XCTSkip("no TILE_SHOTS") }
        let out = URL(fileURLWithPath: folder), big = CGSize(width: 1400, height: 880), small = Fit.smallest
        let lines = ["The first camera I bought was the wrong one.", "Nobody tells you that the light matters more.", "Before you spend anything, turn your desk to face a window.", "Film ten takes there."]
        let url = try file("Light before lens", lines.joined(separator: "\n\n"))
        app.room = .cutting
        UserDefaults.standard.set("transcript", forKey: "editTab")
        defer { app.room = .record }
        func shoot(_ name: String, _ edit: EditorModel, _ size: CGSize, _ tiles: EditorTiles? = nil) async throws {
            for tall in [false, true] { if let tiles { EditorTileStore.save(tiles, tall: tall) } }
            defer { for tall in [false, true] { EditorTileStore.reset(tall: tall) } }
            app.edit = edit
            if edit.inspector != .chat { app.toggleEditorChat() }
            chat.wantsTyping = false
            let host = NSHostingView(rootView: MainView(model: app, prompter: app.prompter).environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(450))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
            window.close()
        }
        let wide = try await open(script(url, "Light before lens", lines)), tall = try await open(script(url, "Light before lens", lines), take: 2, wide: false)
        for (name, size) in [("large", big), ("800", small)] { try await shoot("empty-\(name)", wide, size) }
        calls.answer = answer("The start is clear. The second line is the weak one: it tells, and doesn't show.", [([lines[1]], ["I had it for a week before I saw it: the picture was fine, and the light was not."])])
        try await ask(chat, "Which line is the weak one?")
        for (name, tiles) in TileShots.layouts { for (kind, edit) in [("wide", wide), ("tall", tall)] where name.hasSuffix("2") == (kind == "tall") {
            try await shoot("\(name)-\(kind)-large", edit, big, tiles)
            try await shoot("\(name)-\(kind)-800", edit, small, tiles)
        } }
        for (kind, edit) in [("wide", wide), ("tall", tall)] { for (name, size) in [("large", big), ("800", small)] { try await shoot("usual-\(kind)-\(name)", edit, size) } }
        app.edit = wide
        chat.use(try XCTUnwrap(chat.chat.lines.last?.suggestions.first).id)
        try await shoot("used-large", wide, big)
        try FileManager.default.removeItem(at: url)
        app.editorChat.readIfShown()
        try await shoot("file-gone-large", wide, big)
        try await shoot("file-gone-800", wide, small)
        try await shoot("said-large", try await open(nil, take: 3), big)
        try await shoot("said-800", edits[2], small)
        try await shoot("nothing-large", try await open(nil, take: 4, words: false), big)
        try await shoot("nothing-800", edits[3], small)
    }

    func testTheWordsOfIt() {
        XCTAssertNotNil(HelpCatalog.target(EditorChat.help))
    }
}
