import AppKit
import SwiftUI
import XCTest
@testable import Capture
@testable import Document
@testable import Editing
@testable import Interop
@testable import Recorder
@testable import Render
@testable import Transcription

final class ScriptFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testNewScriptNeverOverwrites() throws {
        let a = try ScriptFile.create(title: "Take/one", text: "First.", in: folder)
        let b = try ScriptFile.create(title: "Take/one", text: "Second.", in: folder)
        XCTAssertEqual(a.lastPathComponent, "Take-one.md")
        XCTAssertEqual(b.lastPathComponent, "Take-one 2.md")
        XCTAssertEqual(try ScriptFile(a).text, "First.")
        XCTAssertEqual(ScriptFile.fileName(" .. "), "Untitled script")
    }

    func testSavesBackThroughALink() throws {
        let real = try ScriptFile.create(title: "real", text: "One.", in: folder)
        let link = folder.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        try ScriptFile(link).save("Two.")
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8), "Two.")
        XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: link.path))
    }

    func testRefusesToSaveOverSomeoneElsesChange() throws {
        let url = try ScriptFile.create(title: "x", text: "One.", in: folder)
        let file = try ScriptFile(url)
        try Data("Theirs.".utf8).write(to: url)
        XCTAssertThrowsError(try file.save("Mine."))
        XCTAssertEqual(try ScriptFile(url).text, "Theirs.")
    }

    func testPlaceIsKept() {
        let old = ["a", "b", "c", "d"]
        XCTAssertEqual(ScriptFile.place(of: 2, from: old, to: old), 2)
        XCTAssertEqual(ScriptFile.place(of: 2, from: old, to: ["new", "a", "b", "c", "d"]), 3)
        XCTAssertEqual(ScriptFile.place(of: 2, from: old, to: ["a", "b", "new", "c", "d"]), 3)
        XCTAssertEqual(ScriptFile.place(of: 2, from: old, to: ["b", "c", "d"]), 1)
        XCTAssertEqual(ScriptFile.place(of: 2, from: old, to: ["a", "b", "C!", "d"]), 2)
        XCTAssertEqual(ScriptFile.place(of: 3, from: old, to: ["a"]), 0)
    }

    /// Typing in the panel itself: new, saved by clicking away, reverted by Esc, and the reader's place kept.
    @MainActor
    func testEditInThePanel() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, before = model.scripts.folder, oldWindow = model.window
        model.scripts.folder = folder
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PrompterView(model: model.prompter, overlay: false))
        model.window = window
        defer {
            model.endScriptEdit(keep: false)
            model.prompter.clear()
            model.scripts.folder = before
            model.window = oldWindow
            window.close()
        }
        func box() async throws -> ScriptTextView {
            for _ in 0..<40 {
                window.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(50))
                if let view = window.firstResponder as? ScriptTextView { return view }
            }
            return try XCTUnwrap(nil, "The cursor is not in the script")
        }
        func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                             characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        }
        model.newScript()
        var view = try await box()
        view.insertText("First line.\nSecond line.\nThird line.", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(view.performKeyEquivalent(with: key(36, "\r", .command)))
        XCTAssertNil(model.prompter.draft)
        XCTAssertEqual(model.prompter.script?.lines, ["First line.", "Second line.", "Third line."])
        let url = try XCTUnwrap(model.prompter.script?.url)
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, folder.lastPathComponent)

        model.prompter.jump(to: 2, how: .key)
        model.editScript(at: 1)
        view = try await box()
        XCTAssertEqual(view.selectedRange().location, 12)
        // What is heard while typing moves nothing.
        model.prompter.jump(to: 0, how: .voice)
        XCTAssertEqual(model.prompter.currentLine, 2)
        view.insertText("New line.\n", replacementRange: NSRange(location: NSNotFound, length: 0))
        window.makeFirstResponder(nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(model.prompter.draft)
        XCTAssertEqual(try ScriptFile(url).text, "First line.\nNew line.\nSecond line.\nThird line.")
        XCTAssertEqual(model.prompter.currentLine, 3)

        model.editScript()
        view = try await box()
        view.insertText("Oops", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.keyDown(with: key(53, "\u{1b}"))
        XCTAssertNil(model.prompter.draft)
        XCTAssertEqual(model.prompter.script?.lines.count, 4)

        // Someone else changed the file: both versions are kept.
        model.editScript()
        view = try await box()
        try Data("Theirs.".utf8).write(to: url)
        view.insertText("Mine. ", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertTrue(model.endScriptEdit(keep: true))
        XCTAssertEqual(try ScriptFile(url).text, "Theirs.")
        XCTAssertNotEqual(model.prompter.script?.url, url)
        XCTAssertEqual(model.prompter.script?.lines.first, "Mine.")
        model.renameScript("Better name")
        XCTAssertEqual(model.prompter.script?.url?.lastPathComponent, "Better name.md")
        model.problem = nil
    }

    func testFindsTheLineInTheFile() {
        let text = "---\ntitle: x\n---\n# Hello there\nSome **bold** words. And more words here.\nHello there again."
        let lines = PrompterScript(text: text, title: "", url: nil).lines
        func after(_ i: Int) -> String { (text as NSString).substring(from: ScriptDraft.find(i, of: lines, in: text)) }
        XCTAssertTrue(after(0).hasPrefix("Hello there\n"), after(0))
        XCTAssertTrue(after(2).hasPrefix("And more"), after(2))
        XCTAssertTrue(after(3).hasPrefix("Hello there again"), after(3))
    }

    func testEditsDuringATakeKeepWhatWasSaid() {
        let info = TakeSession.Info(startedAt: Date(), movieFile: "", wavFile: "", width: 0, height: 0, fps: 30, codec: "", droppedFrames: 0, camera: "", mic: "", sampleRate: 48000)
        let s = TakeSession(info: info, script: .init(path: nil, title: "", lines: ["a", "b", "c"]))
        s.moved(to: 1, at: 2)
        s.edited(.init(path: nil, title: "", lines: ["new", "a", "B!", "c"]), line: 2, at: 4)
        s.moved(to: 3, at: 5)
        XCTAssertEqual(s.lineTimes.map { s.script!.lines[$0.line] }, ["a", "b", "B!", "c"])
        // Back to the reworded line: from when it was first said.
        XCTAssertTrue(s.retake(from: 3, to: 2, at: 6))
        XCTAssertEqual(s.span(of: .mark(0), now: 6), 2...6)
        XCTAssertFalse(s.retake(from: 3, to: 0, at: 6))
        s.edited(.init(path: nil, title: "", lines: []), line: 0, at: 7)
        s.moved(to: 0, at: 8)
        XCTAssertEqual(s.lineTimes.count, 4)
        let late = TakeSession(info: info, script: nil)
        late.edited(.init(path: nil, title: "t", lines: ["x"]), line: 0, at: 1)
        XCTAssertEqual(late.lineTimes, [.init(line: 0, at: 1)])
    }

    func testDocsCarryTheHelpText() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let docs = try String(contentsOf: root.appendingPathComponent("docs/CAPABILITIES.md"), encoding: .utf8)
        // Through a file: a message this long loses pieces on its way out of the test runner.
        if let out = ProcessInfo.processInfo.environment["HELP_OUT"] { try HelpCatalog.markdown.write(toFile: out, atomically: true, encoding: .utf8) }
        XCTAssertTrue(docs.contains(HelpCatalog.markdown), "The How to card and docs/CAPABILITIES.md are not the same. Run scripts/sync-help.sh.")
        XCTAssertNil(HelpCatalog.markdown.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2013}\u{2014};")))
    }

    @MainActor
    func testMarkSettingsPersist() {
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let a = MarkSettings(defaults: defaults)
        XCTAssertEqual(a.scrap, ScrapRule())
        a.scrap.gap = 0.8
        a.cutOutBack = 1
        a.backLines = 3
        let b = MarkSettings(defaults: defaults)
        XCTAssertEqual(b.scrap, ScrapRule(window: 30, fallback: 10, gap: 0.8))
        XCTAssertEqual([b.cutInBack, b.cutOutBack, Double(b.backLines)], [0, 1, 3])
    }

    /// Writes pictures of the views when RECORDER_SHOTS names a folder.
    @MainActor
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        let model = AppModel.shared
        var extra: [(String, AnyView, NSSize)] = []
        if let path = ProcessInfo.processInfo.environment["RECORDER_TAKE"] {
            let (takes, _) = await TakeLibrary.scan(URL(fileURLWithPath: path))
            let edit = EditorModel(try XCTUnwrap(takes.first))
            try await Task.sleep(for: .seconds(4))
            edit.seek(1); edit.markIn(); edit.seek(2.5); edit.markOut()
            edit.seek(4); edit.split(); edit.seek(5); edit.star(); edit.select(at: 5); edit.silence()
            XCTAssertNil(edit.problem)
            XCTAssertEqual(edit.editedLength, edit.length - 1.5, accuracy: 0.05)
            XCTAssertTrue(edit.player.isMuted, "tests make no sound")
            edit.togglePlay()
            try await Task.sleep(for: .seconds(1.5))
            XCTAssertGreaterThan(edit.head.time, 5.5)
            edit.pause()
            edit.seek(0.5); edit.togglePlay()
            try await Task.sleep(for: .seconds(1.5))  // plays over the cut
            XCTAssertGreaterThan(edit.head.time, 2.5)
            edit.pause()
            edit.toggleClean()
            try await Task.sleep(for: .seconds(3))
            XCTAssertTrue(edit.ready)
            XCTAssertNil(edit.problem)
            let (media, t) = try await EditorModel.opened(edit.take)  // what Save to Media exports
            XCTAssertEqual(media.pieces(t).reduce(0) { $0 + $1.length }, edit.editedLength, accuracy: 0.05)
            XCTAssertEqual(media.voiceURL, edit.media?.voiceURL)
            let library = TakeLibrary(root: URL(fileURLWithPath: path))
            library.reload()
            try await Task.sleep(for: .seconds(2))
            extra = [("edit", AnyView(VStack(spacing: 1) {
                HStack(spacing: 1) {
                    TakesList(model: model, library: library).frame(width: 240)
                    EditorView(model: model, edit: edit)
                }
                EditorBar(model: model, edit: edit)
            }), NSSize(width: 1500, height: 820))]
            // The whole window fits at every size, in the editor and the recorder.
            edit.seek(5.5)
            edit.addNote(x: 0.7, y: 0.2); edit.finishNote("Photo of the desk")
            if let id = edit.selectedNote?.id { edit.tagNote(id, .photo) }
            edit.addNote(x: 0.7, y: 0.4); edit.finishNote("Logo bottom left")
            XCTAssertEqual(edit.timeline.notes?.count, 2)
            edit.seek(6); edit.addBlur(.box, .init(x: 0.2, y: 0.2, width: 0.2, height: 0.2))
            edit.renamed("A take with quite a long name for a small window")
            model.edit = edit
            for size in [Fit.smallest, NSSize(width: 900, height: 600), NSSize(width: 1180, height: 920), NSSize(width: 1280, height: 800), NSSize(width: 1512, height: 982), NSSize(width: 2560, height: 1440)] {
                for editing in ["edit", "over", "continue", "record"] {
                    model.edit = editing == "record" ? nil : edit
                    model.room = editing == "record" ? .record : .cutting
                    if editing == "over" {  // only the countdown: the camera never starts
                        (model.clock.width, model.clock.height) = (edit.take.width, edit.take.height)
                        model.recordInto(.init(take: edit.take, start: edit.head.time, place: edit.here))
                        XCTAssertNotNil(model.over)
                        XCTAssertNotNil(edit.growing)
                    } else if editing == "continue" {
                        model.room = .cutting
                        model.recordMore()
                        XCTAssertEqual(model.room, .record)
                        XCTAssertEqual(model.over?.kind, .more)
                        XCTAssertEqual(model.over?.take.id, edit.take.id)
                        XCTAssertEqual(model.before, edit.length)
                        XCTAssertNil(model.count, "the Recorder waits for the person to start")
                        XCTAssertEqual(model.state, .idle)
                    }
                    let view = MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size))
                    let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
                    XCTAssertLessThanOrEqual(needs.width, size.width + 0.5, "\(size) \(editing)")
                    XCTAssertLessThanOrEqual(needs.height, size.height + 0.5, "\(size) \(editing)")
                    let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).preferredColorScheme(.dark))
                    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                    window.appearance = NSAppearance(named: .darkAqua)
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .seconds(0.7))
                    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("fit-\(Int(size.width))-\(editing).png"))
                    model.cancelOver()
                    XCTAssertNil(edit.growing)
                    if editing == "continue" { XCTAssertEqual(model.room, .cutting); XCTAssertNil(model.over) }
                }
            }
            model.edit = nil
            extra.append(("takes-small", AnyView(TakesList(model: model, library: library).environment(\.fit, 0.6)), NSSize(width: 150, height: 400)))
        }
        let name = UUID().uuidString, help = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { help.removePersistentDomain(forName: name) }
        help.set("Set up AI", forKey: "helpSection")
        // Each AI page scrolls, so the tab fits a small screen.
        XCTAssertLessThan(NSHostingController(rootView: AISettings()).sizeThatFits(in: NSSize(width: 780, height: 2000)).height, 720)
        let views: [(String, AnyView, NSSize)] = [
            ("howto", AnyView(HowToOverlay(model: model)), NSSize(width: 1500, height: 920)),
            ("howto-small", AnyView(HowToOverlay(model: model)), NSSize(width: 1180, height: 720)),
            ("howto-ai", AnyView(HowToOverlay(model: model).defaultAppStorage(help)), NSSize(width: 1500, height: 920)),
            ("settings-general", AnyView(SettingsView(model: model, library: model.library, scripts: model.scripts).general), NSSize(width: 640, height: 520)),
            ("settings-ai", AnyView(AISettings()), NSSize(width: 780, height: 620)),
            ("scrap", AnyView(MarkSettingsView(settings: model.markSettings, panel: .scrap)), NSSize(width: 330, height: 200)),
            ("header", AnyView(PrompterHeader(model: model)), NSSize(width: 420, height: 38)),
            ("script-empty", AnyView(PrompterView(model: model.prompter, overlay: false)), NSSize(width: 420, height: 500)),
        ]
        for (name, view, size) in views + extra {
            let host = NSHostingView(rootView: view.preferredColorScheme(.dark).background(Color.black))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.frame.size = size
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(0.5))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("\(name).png"))
        }
    }

    /// Every tooltip leads somewhere, and the ? key finds it.
    @MainActor
    func testHelpLinks() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/App")
        var found = 0
        for case let file as URL in FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)! where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for m in text.matches(of: #/(?:\.howTo\(|HelpCatalog\.tip\(|help: )"([^"]+)"/#) {
                found += 1
                XCTAssertNotNil(HelpCatalog.section(of: String(m.1)), "\(file.lastPathComponent): \(m.1)")
            }
        }
        XCTAssertGreaterThan(found, 40)
        let names = HelpCatalog.sections.flatMap(\.entries).map(\.name)
        XCTAssertEqual(names.count, Set(names).count, "Two entries with one name")
    }
}
