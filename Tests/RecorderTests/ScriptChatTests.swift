@testable import Assist
import AppKit
import Capture
import Document
@testable import Recorder
import SwiftUI
import XCTest

/// The chat about the open script, with every outside thing stubbed: no AI is asked and nothing of the person's is touched.
@MainActor
final class ScriptChatTests: XCTestCase {
    private var dir = URL(fileURLWithPath: "/")
    private var suite = ""
    private var defaults = UserDefaults.standard
    private let calls = Calls()
    /// The script as the fake app has it, when a test has no real one.
    private var text = ""
    private var connected = true
    private var slow = false

    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var _all: [(system: String, text: String)] = [], _answer = "", _fails: String?
        var all: [(system: String, text: String)] { lock.withLock { _all } }
        var answer: String { get { lock.withLock { _answer } } set { lock.withLock { _answer = newValue } } }
        var fails: String? { get { lock.withLock { _fails } } set { lock.withLock { _fails = newValue } } }
        func ran(_ system: String, _ text: String) { lock.withLock { _all.append((system, text)) } }
    }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ftc-chat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        suite = "ftc-chat-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        calls.answer = answer("Try this.", [(["Two."], ["Better."])])
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
    }

    private func answer(_ reply: String, _ changes: [([String], [String])] = []) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: ["reply": reply, "suggestions": changes.map { ["old": $0.0, "new": $0.1] }]), as: UTF8.self)
    }

    private var store: ScriptChatStore { ScriptChatStore(root: dir.appendingPathComponent("chats")) }
    private var url: URL { dir.appendingPathComponent("Desk.md") }

    private func model(library: ContentLibrary = .init(folder: nil)) -> ScriptChatModel {
        let calls = calls, slow = slow
        let chat = ScriptChatModel(source: .init(
            run: { { system, text, _ in
                calls.ran(system, text)
                if slow { try await Task.sleep(for: .seconds(30)) }
                if let why = calls.fails { throw Trouble(why) }
                return Data(calls.answer.utf8)
            } },
            reader: { "plan" }, connected: { [unowned self] in connected }, library: { library }, defaults: defaults, store: store,
            today: { Date(timeIntervalSince1970: 1_800_000_000) }, trash: { try FileManager.default.removeItem(at: $0) }))
        // Stands in for the app: the same path a line edit takes, without the window.
        chat.change = { [unowned self, unowned chat] make in
            text = try make(text)
            chat.open(PrompterScript(text: text, title: "Desk", url: url))
        }
        return chat
    }

    private func open(_ chat: ScriptChatModel, _ words: String = "One.\n\nTwo.\n\nThree.\n") {
        text = words
        chat.open(PrompterScript(text: words, title: "Desk", url: url))
    }

    private func ask(_ chat: ScriptChatModel, _ words: String) async throws {
        chat.message = words
        chat.send()
        try await settle(chat)
    }

    private func settle(_ chat: ScriptChatModel) async throws {
        for _ in 0..<300 where chat.working { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(chat.working)
    }

    private var versions: [String] {
        let all = FileManager.default.enumerator(at: store.root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return all.filter { $0.lastPathComponent.hasPrefix("before ") }.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    // MARK: Asking

    func testAnAnswerKnowsTheScriptAndTheChat() async throws {
        let chat = model()
        open(chat, "---\nsecret: top\n---\nOne.\n\nTwo.")
        try await ask(chat, "Is it clear?")
        XCTAssertEqual(chat.chat.lines.map(\.who), [.person, .ai])
        XCTAssertEqual(chat.chat.lines[1].text, "Try this.")
        XCTAssertEqual(chat.message, "")
        XCTAssertTrue(calls.all[0].text.contains("One.") && calls.all[0].text.contains("Two."))
        XCTAssertFalse(calls.all[0].text.contains("secret"), "what is at the top of the file isn't sent")
        XCTAssertTrue(calls.all[0].system.contains(ScriptPartner.builtIn))
        try await ask(chat, "And now?")
        XCTAssertTrue(calls.all[1].text.contains("Is it clear?") && calls.all[1].text.contains("Try this."))
        XCTAssertEqual(calls.all[1].text.components(separatedBy: "And now?").count, 2, "the message is sent once")
        XCTAssertEqual(text, "---\nsecret: top\n---\nOne.\n\nTwo.", "asking changes nothing")
        XCTAssertTrue(versions.isEmpty)
    }

    func testTheLibrarysOwnFilesAreReadByLength() async throws {
        let root = dir.appendingPathComponent("library"), partner = root.appendingPathComponent("_Playbook/script-partner")
        try FileManager.default.createDirectory(at: partner, withIntermediateDirectories: true)
        try Data("OWN WAY".utf8).write(to: partner.appendingPathComponent("AGENTS.md"))
        try Data("## Short scripts\n- s.md\n## Long scripts\n- l.md".utf8).write(to: partner.appendingPathComponent("reads.md"))
        try Data("FOR SHORT".utf8).write(to: root.appendingPathComponent("s.md"))
        try Data("FOR LONG".utf8).write(to: root.appendingPathComponent("l.md"))
        let chat = model(library: .init(folder: root))
        open(chat)
        try await ask(chat, "x")
        XCTAssertTrue(calls.all[0].system.contains("OWN WAY") && calls.all[0].system.contains("FOR SHORT") && !calls.all[0].system.contains("FOR LONG"))
        open(chat, Array(repeating: "Word word word word word.", count: 46).joined(separator: "\n"))
        try await ask(chat, "x")
        XCTAssertTrue(calls.all[1].system.contains("FOR LONG") && !calls.all[1].system.contains("FOR SHORT"))
    }

    func testAFailedAnswerKeepsTheQuestion() async throws {
        let chat = model()
        open(chat)
        calls.fails = "The plan is used up."
        try await ask(chat, "Hello?")
        XCTAssertEqual(chat.problem, "The plan is used up.")
        XCTAssertEqual(chat.chat.lines.map(\.text), ["Hello?"])
        XCTAssertTrue(chat.unanswered)
        calls.fails = nil
        chat.askAgain()
        try await settle(chat)
        XCTAssertNil(chat.problem)
        XCTAssertEqual(chat.chat.lines.map(\.who), [.person, .ai])
        XCTAssertFalse(chat.unanswered)
    }

    func testTooLongAMessageIsNotCut() async throws {
        let chat = model()
        open(chat)
        try await ask(chat, String(repeating: "a", count: ScriptPartner.largestMessage + 1))
        XCTAssertTrue(calls.all.isEmpty)
        XCTAssertNotNil(chat.problem)
        XCTAssertEqual(chat.message.count, ScriptPartner.largestMessage + 1)
    }

    func testWhatItCantDoIsSaid() async throws {
        let chat = model()
        XCTAssertEqual(chat.block, .noScript)
        chat.open(PrompterScript(text: "", title: "", url: nil))
        XCTAssertEqual(chat.block, .noScript, "an empty script is none")
        open(chat)
        XCTAssertNil(chat.block)
        connected = false
        XCTAssertEqual(chat.block, .noAI)
        try await ask(chat, "x")
        XCTAssertTrue(calls.all.isEmpty)
        XCTAssertEqual(chat.message, "x", "what was typed stays")
    }

    /// The paid key is used only when the person picked it.
    func testTheKeyIsNeverUsedByItself() throws {
        XCTAssertThrowsError(try ScriptMaker.Source.routed(defaults, connected: [.claude, .ollama, .mac], key: { "k" }, label: ScriptChatModel.job))
        XCTAssertFalse(ScriptChatModel.Source.canAsk(defaults, connected: [.claude, .ollama, .mac]))
        XCTAssertTrue(ScriptChatModel.Source.canAsk(defaults, connected: nil), "not checked yet is not a no")
        XCTAssertTrue(ScriptChatModel.Source.canAsk(defaults, connected: [.chatgpt]))
        defaults.set("claude", forKey: AIRoute.engineKey(.scripts))
        XCTAssertEqual(try ScriptMaker.Source.routed(defaults, connected: [.claude], key: { "k" }, label: ScriptChatModel.job).engine, .claude)
    }

    /// AI jobs gets that it ran, and never what was said.
    func testTheJobHoldsNoWords() async throws {
        let jobs = dir.appendingPathComponent("jobs")
        try await AIActivity.$root.withValue(jobs) {
            let chat = model()
            open(chat)
            try await ask(chat, "PRIVATE QUESTION")
        }
        let files = (FileManager.default.enumerator(at: jobs, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).filter { $0.lastPathComponent == "run.json" }
        XCTAssertEqual(files.count, 1)
        let kept = try String(contentsOf: XCTUnwrap(files.first), encoding: .utf8)
        XCTAssertTrue(kept.contains(ScriptChatModel.job))
        for words in ["PRIVATE", "Try this", "Better"] { XCTAssertFalse(kept.contains(words)) }
    }

    // MARK: Suggestions

    func testUseThisAndUndo() async throws {
        let chat = model()
        open(chat)
        try await ask(chat, "x")
        let one = try XCTUnwrap(chat.chat.lines.last?.suggestions.first)
        XCTAssertEqual(text, "One.\n\nTwo.\n\nThree.\n", "nothing changes before Use this")
        chat.use(one.id)
        XCTAssertEqual(text, "One.\n\nBetter.\n\nThree.\n")
        XCTAssertEqual(chat.suggestion(one.id)?.state, .used)
        XCTAssertEqual(versions, ["One.\n\nTwo.\n\nThree.\n"], "the version from before is kept")
        chat.undo(one.id)
        XCTAssertEqual(text, "One.\n\nTwo.\n\nThree.\n")
        XCTAssertEqual(chat.suggestion(one.id)?.state, .open)
        XCTAssertEqual(versions.count, 2, "and so is the one that was undone")
        chat.leave(one.id)
        XCTAssertEqual(chat.suggestion(one.id)?.state, .left)
        XCTAssertEqual(text, "One.\n\nTwo.\n\nThree.\n")
    }

    func testASuggestionForLinesThatChangedSaysSo() async throws {
        let chat = model()
        open(chat)
        try await ask(chat, "x")
        let one = try XCTUnwrap(chat.chat.lines.last?.suggestions.first)
        open(chat, "One.\n\nTwo, by hand.\n")
        chat.use(one.id)
        XCTAssertEqual(text, "One.\n\nTwo, by hand.\n")
        XCTAssertEqual(chat.why[one.id], ScriptChange.gone.errorDescription)
        XCTAssertEqual(chat.suggestion(one.id)?.state, .open)
        open(chat, "Two.\n\nTwo.\n")
        chat.use(one.id)
        XCTAssertEqual(text, "Two.\n\nTwo.\n")
        XCTAssertEqual(chat.why[one.id], ScriptChange.twice.errorDescription)
        XCTAssertTrue(versions.isEmpty)
    }

    func testTheVersionIsKeptBeforeAnythingChanges() async throws {
        let chat = model()
        open(chat)
        try await ask(chat, "x")
        let one = try XCTUnwrap(chat.chat.lines.last?.suggestions.first)
        // The folder can't be written, so the old version can't be kept.
        let folder = store.folder(.init(url: url, title: "Desk"))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        chat.use(one.id)
        XCTAssertEqual(text, "One.\n\nTwo.\n\nThree.\n")
        XCTAssertNotNil(chat.why[one.id])
    }

    // MARK: The camera

    func testBlockedWhileRollingAndNotWhilePaused() async throws {
        let chat = model()
        open(chat)
        try await ask(chat, "x")
        let one = try XCTUnwrap(chat.chat.lines.last?.suggestions.first)
        chat.engine(.recording)
        XCTAssertEqual(chat.block, .rolling)
        try await ask(chat, "during")
        XCTAssertEqual(calls.all.count, 1)
        XCTAssertEqual(chat.message, "during")
        chat.use(one.id)
        XCTAssertEqual(text, "One.\n\nTwo.\n\nThree.\n")
        XCTAssertEqual(chat.chat.lines.count, 2, "it can still be read")
        chat.engine(.finishing)
        XCTAssertEqual(chat.block, .saving)
        chat.engine(.paused)
        XCTAssertNil(chat.block)
        chat.use(one.id)
        XCTAssertEqual(text, "One.\n\nBetter.\n\nThree.\n")
        chat.engine(.recording)
        chat.undo(one.id)
        XCTAssertEqual(text, "One.\n\nBetter.\n\nThree.\n")
    }

    func testAnAnswerIsStoppedWhenTheCameraRolls() async throws {
        slow = true
        for before in [EngineState.idle, .paused] {
            let chat = model()
            open(chat)
            chat.engine(before)
            let asked = calls.all.count, had = chat.chat.lines.count
            chat.message = "x"
            chat.send()
            for _ in 0..<200 where calls.all.count == asked { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(chat.working)
            chat.engine(.recording)
            XCTAssertFalse(chat.working)
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertEqual(chat.chat.lines.count, had + 1)
            XCTAssertTrue(chat.unanswered)
        }
    }

    // MARK: Kept

    func testTheChatIsThereAfterARestart() async throws {
        let first = model()
        open(first)
        try await ask(first, "Hello")
        first.use(try XCTUnwrap(first.chat.lines.last?.suggestions.first).id)
        first.isOpen = true
        let second = model()
        XCTAssertTrue(second.isOpen)
        second.open(PrompterScript(text: text, title: "Desk", url: url))
        XCTAssertEqual(second.chat.lines.map(\.text), ["Hello", "Try this."])
        second.undo(try XCTUnwrap(second.chat.lines.last?.suggestions.first).id)
        XCTAssertEqual(text, "One.\n\nTwo.\n\nThree.\n", "Undo works after a restart too")
    }

    func testEachScriptHasItsOwnChat() async throws {
        let chat = model()
        open(chat)
        try await ask(chat, "About the desk")
        let other = PrompterScript(text: "Other.", title: "Other", url: dir.appendingPathComponent("Other.md"))
        chat.open(other)
        XCTAssertTrue(chat.chat.lines.isEmpty)
        open(chat)
        XCTAssertEqual(chat.chat.lines.count, 2)
        // A new name keeps the chat.
        let renamed = PrompterScript(text: text, title: "Table", url: dir.appendingPathComponent("Table.md"))
        chat.follow(renamed)
        chat.open(renamed)
        XCTAssertEqual(chat.chat.lines.count, 2)
        open(chat)
        XCTAssertTrue(chat.chat.lines.isEmpty)
        chat.open(nil)
        XCTAssertTrue(chat.chat.lines.isEmpty)
        XCTAssertEqual(chat.block, .noScript)
    }

    func testClearAndBringItBack() async throws {
        let chat = model()
        open(chat)
        try await ask(chat, "Hello")
        chat.clear()
        XCTAssertTrue(chat.chat.lines.isEmpty)
        XCTAssertTrue(chat.hasCleared)
        let after = model()
        open(after)
        XCTAssertTrue(after.hasCleared, "also after a restart")
        after.bringBack()
        XCTAssertEqual(after.chat.lines.count, 2)
        XCTAssertFalse(after.hasCleared)
    }

    // MARK: In the app

    /// Use this goes the way a line edit does: the file is changed, the reader's place is kept, and nothing is written over.
    func testUseThisInTheApp() throws {
        let app = AppModel.shared, before = app.scripts.folder
        app.scripts.folder = dir
        defer {
            app.endScriptEdit(keep: false)
            app.prompter.clear()
            app.scripts.folder = before
        }
        let file = try ScriptFile.create(title: "Desk", text: "---\ntitle: Two.\n---\nOne.\n\nTwo.\n\nThree.\n", in: dir)
        app.prompter.load(try PrompterScript.load(file))
        app.prompter.jump(to: 2, how: .key)
        try app.changeScript { now in try ScriptChange.swap(["Two."], for: ["Two and a half.", "Nearly three."], in: now, from: PrompterScript.start(of: now)).text }
        XCTAssertEqual(try ScriptFile(file).text, "---\ntitle: Two.\n---\nOne.\n\nTwo and a half.\n\nNearly three.\n\nThree.\n")
        XCTAssertEqual(app.prompter.script?.lines, ["One.", "Two and a half.", "Nearly three.", "Three."])
        XCTAssertEqual(app.prompter.currentLine, 3)
        XCTAssertThrowsError(try app.changeScript { _ in "---\ntitle: x\n---\n" }, "nothing left to read")
        XCTAssertThrowsError(try app.changeScript { _ in throw ScriptChange.gone })
        XCTAssertEqual(app.prompter.script?.lines.count, 4)
        // An idea's script has no file until its first change, which makes one. The chat goes along.
        let chats = ScriptChatStore.standard, idea = ScriptChatStore.Key(url: nil, title: "Idea"), first = ScriptChatStore.Key(url: dir.appendingPathComponent("Idea.md"), title: "Idea")
        defer { for key in [idea, first] { try? FileManager.default.removeItem(at: chats.folder(key)) } }
        var kept = ScriptChat()
        kept.lines = [.init(who: .person, text: "About the idea")]
        try chats.save(kept, for: idea)
        app.prompter.load(PrompterScript(text: "An idea.", title: "Idea", url: nil))
        XCTAssertEqual(app.scriptChat.chat.lines.count, 1)
        try app.changeScript { _ in "A better idea." }
        XCTAssertEqual(app.scriptChat.chat.lines.count, 1)
        XCTAssertEqual(chats.load(first).lines.count, 1)
        XCTAssertTrue(chats.load(idea).lines.isEmpty)
        XCTAssertEqual(app.prompter.script?.url?.lastPathComponent, "Idea.md")
        XCTAssertEqual(try ScriptFile(dir.appendingPathComponent("Idea.md")).text, "A better idea.")
        app.prompter.clear()
        XCTAssertThrowsError(try app.changeScript { $0 })
    }

    func testWhereTheScriptStarts() {
        for (text, rest) in [("One.", "One."), ("---\na: b\n---\nOne.", "One."), ("---\r\na: b\r\n---\r\nOne.", "One."), ("---\n\nOne.\n\n---\nTwo.", "---\n\nOne.\n\n---\nTwo.")] {
            XCTAssertEqual(String(text.dropFirst(PrompterScript.start(of: text))), rest)
        }
    }

    /// Typing in the box: Return sends, and opening the app doesn't take the recording keys.
    func testReturnSends() async throws {
        _ = NSApplication.shared
        let chat = model()
        open(chat)
        func window(_ chat: ScriptChatModel) async throws -> NSWindow {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ScriptChatView(chat: chat, pause: {}))
            for _ in 0..<10 { window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(50)) }
            return window
        }
        let quiet = try await window(chat)
        XCTAssertFalse(quiet.firstResponder is NSText)
        quiet.close()
        chat.wantsTyping = true
        let typing = try await window(chat)
        defer { typing.close() }
        XCTAssertFalse(chat.wantsTyping, "asked for once")
        // SwiftUI moves the cursor only in a window that is shown, and tests show none.
        func field(_ v: NSView) -> NSTextField? { v.subviews.lazy.compactMap { ($0 as? NSTextField).flatMap { $0.acceptsFirstResponder ? $0 : nil } ?? field($0) }.first }
        typing.makeFirstResponder(try XCTUnwrap(typing.contentView.flatMap(field)))
        let box = try XCTUnwrap(typing.firstResponder as? NSTextView)
        box.insertText("Is it clear?", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(chat.message, "Is it clear?")
        box.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await Task.sleep(for: .milliseconds(100))
        try await settle(chat)
        XCTAssertEqual(chat.chat.lines.map(\.text), ["Is it clear?", "Try this."])
        XCTAssertEqual(chat.message, "")
        // The camera rolls: the keys go back to recording.
        chat.engine(.recording)
        for _ in 0..<10 { typing.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(typing.firstResponder is NSText)
    }

    // MARK: Pictures

    /// `RECORDER_SHOTS=<folder>`: the chat in each state, drawn offscreen. No window is shown.
    func testPictures() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("RECORDER_SHOTS is not set") }
        _ = NSApplication.shared
        let app = AppModel.shared
        let words = "# Your desk\n\nYour desk is a mess, and you know it.\n\nEvery morning you look for the same three things.\n\nYou lose a few minutes each time.\n\nPut those three things in one tray.\n\nThat is the whole trick."
        let script = PrompterScript(text: words, title: "The desk that works", url: url)
        text = words
        app.prompter.load(script)
        let size = app.prompter.fontSize
        app.prompter.fontSize = 26
        defer { app.prompter.clear(); app.prompter.fontSize = size }
        func shot(_ name: String, _ chat: ScriptChatModel, _ size: NSSize) async throws {
            let view = VStack(spacing: 0) {
                PrompterHeader(model: app, chat: chat)
                PrompterView(model: app.prompter, overlay: false, chat: chat)
            }
            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous)).glass()
            let host = NSHostingView(rootView: view.preferredColorScheme(.dark).environment(\.colorScheme, .dark).environment(\.windowSize, size).background(Color(white: 0.16)))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.frame.size = size
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(500))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("chat-\(name).png"))
            window.close()
        }
        func fresh() -> ScriptChatModel {
            let chat = model()
            chat.isOpen = true
            chat.open(script)
            return chat
        }
        let narrow = NSSize(width: 340, height: 760), wide = NSSize(width: 860, height: 620)
        let empty = fresh()
        try await shot("empty-narrow", empty, narrow)
        try await shot("empty-wide", empty, wide)
        try await shot("smallest", empty, NSSize(width: 240, height: 620))
        let none = model()
        none.isOpen = true
        app.prompter.clear()
        try await shot("no-script", none, narrow)
        app.prompter.load(script)
        connected = false
        try await shot("no-ai", empty, narrow)
        connected = true
        let said = fresh()
        calls.answer = answer("The start is clear. The third line is the weak one: \"a few minutes\" doesn't make anybody feel it. How long does it take you on a bad day?")
        try await ask(said, "Is the start clear enough?")
        try await shot("answer-narrow", said, narrow)
        try await shot("answer-wide", said, wide)
        calls.answer = answer("This says what it costs, and leaves a gap for your own number.", [(["You lose a few minutes each time."], ["That costs you [your number] minutes.", "Every single day."])])
        try await ask(said, "Make the third line hit harder")
        try await shot("suggestion-narrow", said, narrow)
        try await shot("suggestion-wide", said, wide)
        said.engine(.recording)
        try await shot("rolling-narrow", said, narrow)
        try await shot("rolling-wide", said, wide)
        said.engine(.idle)
        text = words
        said.use(try XCTUnwrap(said.chat.lines.last?.suggestions.first).id)
        app.prompter.load(PrompterScript(text: text, title: script.title, url: url))
        try await shot("used-wide", said, wide)
        app.prompter.load(script)
        said.clear()
        try await shot("cleared-narrow", said, narrow)
        calls.fails = "Claude is out of messages until 15:00."
        try await ask(said, "One more thing")
        try await shot("failed-narrow", said, narrow)
        calls.fails = nil
        slow = true
        let waiting = fresh()
        waiting.message = "And the end?"
        waiting.send()
        try await shot("waiting-narrow", waiting, narrow)
        waiting.stop()
        // Settings, AI, Scripts: what is read and what is not.
        let library = dir.appendingPathComponent("Content"), partner = library.appendingPathComponent("_Playbook/script-partner")
        try FileManager.default.createDirectory(at: partner, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: library.appendingPathComponent("voice"), withIntermediateDirectories: true)
        try Data("Be kind.".utf8).write(to: partner.appendingPathComponent("AGENTS.md"))
        try Data("- voice/how-i-talk.md\n- voice/gone.md\n- ../outside.md\n## Short scripts\n- voice/reels.md\n## Long scripts\n- voice/lessons.md".utf8).write(to: partner.appendingPathComponent("reads.md"))
        for name in ["how-i-talk", "reels", "lessons"] { try Data("x".utf8).write(to: library.appendingPathComponent("voice/\(name).md")) }
        for (name, folder) in [("settings-files", library.path), ("settings-none", "")] {
            defaults.set(folder, forKey: ContentLibrary.key)
            defaults.set(AIPage.scripts.rawValue, forKey: AIPage.key)
            let host = NSHostingView(rootView: AISettings().environment(\.stubbed, defaults).defaultAppStorage(defaults).preferredColorScheme(.dark).environment(\.colorScheme, .dark).background(Color(white: 0.16)))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(700))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("chat-\(name).png"))
            window.close()
        }
    }
}
