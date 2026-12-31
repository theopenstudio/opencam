@testable import Agents
@testable import Document
@testable import Editing
@testable import Recorder
@testable import Transcription
import SwiftUI
import XCTest

final class AgentTests: XCTestCase {
    private let fm = FileManager.default
    private var root = URL(fileURLWithPath: "/"), notes = URL(fileURLWithPath: "/"), movie = URL(fileURLWithPath: "/"), wav = URL(fileURLWithPath: "/")

    /// A take with a transcript, in a folder of its own. The movie is empty, so nothing plays.
    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        notes = root.appendingPathComponent("Notes.d/in")
        let project = root.appendingPathComponent("takes/Trip.ftc"), name = "REC_" + UUID().uuidString
        try fm.createDirectory(at: project.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Package.create(project)
        movie = project.appendingPathComponent("media/\(name).mov")
        wav = project.appendingPathComponent("media/\(name).WAV")
        try Data().write(to: movie)
        try Data("x".utf8).write(to: wav)
        let text = "Hello there friends. Is this thing on? We went to Spain."
        Transcript.save(text.split(separator: " ").enumerated().map { Word(text: String($1), start: Double($0), end: Double($0) + 0.8) }, for: wav)
    }

    override func tearDown() {
        try? fm.removeItem(at: Transcript.cache(for: wav))
        try? fm.removeItem(at: root)
    }

    private func server(mayCut: Bool = false) -> AgentServer {
        let takes = root.appendingPathComponent("takes")
        return AgentServer(library: { AgentLibrary(root: takes) }, folder: notes, mayCut: { mayCut }, patience: 0)
    }

    private func ask(_ s: AgentServer, _ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        let line = String(decoding: try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 7, "method": method, "params": params]), as: UTF8.self)
        let answer = await s.answer(line)
        let text = try XCTUnwrap(answer)
        XCTAssertFalse(text.contains("\n"), "One message is one line")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    private func call(_ s: AgentServer, _ tool: String, _ given: [String: Any] = [:]) async throws -> (text: String, wrong: Bool) {
        let all = try await ask(s, "tools/call", ["name": tool, "arguments": given])
        let result = try XCTUnwrap(all["result"] as? [String: Any])
        return (try XCTUnwrap((result["content"] as? [[String: Any]])?.first?["text"] as? String), result["isError"] as? Bool ?? false)
    }

    private var id: String { AgentLibrary.id(movie) }
    private var item: TakeItem {
        TakeItem(name: movie.deletingPathExtension().lastPathComponent, movie: movie, wav: wav, project: "Trip", title: "Day one", date: Date(), length: 12, bytes: 1, width: 0, height: 0, marks: [], cuts: 0, stars: 0)
    }

    func testTalking() async throws {
        let s = server()
        let hello = try await ask(s, "initialize", ["protocolVersion": "2024-11-05", "clientInfo": ["name": "claude-code"]])
        XCTAssertEqual((hello["result"] as? [String: Any])?["protocolVersion"] as? String, "2024-11-05")
        XCTAssertEqual(hello["id"] as? Int, 7)
        let quiet = await s.answer(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        XCTAssertNil(quiet)
        let junk = await s.answer("hello")
        XCTAssertTrue(junk?.contains("-32700") == true)
        let odd = try await ask(s, "resources/list")
        XCTAssertEqual((odd["error"] as? [String: Any])?["code"] as? Int, -32601)
        let tools = try await ask(s, "tools/list")
        let names = ((tools["result"] as? [String: Any])?["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        XCTAssertEqual(names, ["list_projects", "list_takes", "list_meetings", "get_meeting_notes", "get_transcript", "suggest_cuts", "apply_cuts", "restore", "add_stars", "rename_take", "get_notes", "add_note", "get_color", "set_color",
                               "get_layers", "set_layers", "place_captions", "list_versions", "save_version", "switch_version", "start_recording", "pause_recording", "resume_recording", "stop_recording", "recording_status", "import_video", "attach_camera_file",
                               "list_ideas", "get_idea", "add_idea", "update_idea"])
    }

    /// What only the app can do is left for it, and taken back if it isn't open.
    func testRequests() async throws {
        let takes = root.appendingPathComponent("takes"), requests = AgentRequest.folder(in: notes), folder = notes
        func server(_ record: Bool, _ patience: Double) -> AgentServer { AgentServer(library: { AgentLibrary(root: takes) }, folder: folder, mayCut: { true }, mayRecord: { record }, patience: patience) }
        for tool in ["start_recording", "pause_recording", "resume_recording", "stop_recording"] {
            let r = try await call(server(false, 0), tool)
            XCTAssertTrue(r.wrong && r.text.contains("Let agents start recordings"), tool)
        }
        XCTAssertFalse(fm.fileExists(atPath: requests.path), "Off: the app isn't even asked")
        for (tool, given) in [("start_recording", [:]), ("recording_status", [:]), ("import_video", ["path": "/a.mov"]), ("attach_camera_file", ["take": id, "path": "~/a.mov"])] as [(String, [String: Any])] {
            let r = try await call(server(true, 0), tool, given)
            XCTAssertTrue(r.wrong && r.text.contains("isn't open"), "\(tool): \(r.text)")
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: requests.path), [], "Nothing is left to start later")
        for (tool, given) in [("start_recording", ["camera_mode": "x"]), ("import_video", ["path": "a.mov"]), ("import_video", [:]), ("attach_camera_file", ["take": "x", "path": "/a.mov"])] as [(String, [String: Any])] {
            let r = try await call(server(true, 0), tool, given)
            XCTAssertTrue(r.wrong && !r.text.contains("isn't open"), "\(tool): \(r.text)")
        }

        // The app, as far as the other program can tell.
        let app = Task { () -> AgentRequest? in
            while !Task.isCancelled {
                if let r = AgentRequest.claim(in: requests).first {
                    var a = AgentAnswer("Recording.")
                    a.state = "recording"
                    a.leave(for: r.id, in: requests)
                    return r
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return nil
        }
        let s = server(true, 5)
        _ = try await ask(s, "initialize", ["clientInfo": ["name": "claude-code"]])
        let r = try await call(s, "start_recording", ["project": "Trip", "title": "Day two", "camera_mode": "own_card"])
        XCTAssertTrue(!r.wrong && r.text.contains(#""state" : "recording""#), r.text)
        app.cancel()
        let got = await app.value
        XCTAssertEqual([got?.from, got?.project, got?.title, got?.camera], ["Claude", "Trip", "Day two", "own_card"])
        XCTAssertEqual(got?.what, .start)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: requests.path), [])

        // Too old, too far ahead, or junk: gone, and never done.
        for until in [-1.0, 3600] { _ = try AgentRequest(from: "x", what: .start, until: Date().addingTimeInterval(until)).leave(in: requests) }
        try Data("{}".utf8).write(to: requests.appendingPathComponent("x.json"))
        XCTAssertEqual(AgentRequest.claim(in: requests), [])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: requests.path), [])
    }

    /// The app says no by itself too. No camera: the app hasn't begun.
    @MainActor
    func testRecordingIsOff() async throws {
        _ = NSApplication.shared
        XCTAssertFalse(AppModel.agentsMayRecord, "Off until the person turns it on")
        let model = AppModel.shared
        func ask(_ what: AgentRequest.What, _ may: Bool) async -> AgentAnswer { await model.answer(.init(from: "Claude", what: what, until: Date()), mayRecord: may) }
        for what in [AgentRequest.What.start, .pause, .resume, .stop] {
            let off = await ask(what, false)
            XCTAssertTrue(!off.ok && off.message.contains("Let agents start recordings"), "\(what)")
            let on = await ask(what, true)
            XCTAssertFalse(on.ok, "\(what)")
        }
        let status = await ask(.status, false)
        XCTAssertTrue(status.ok && status.state == "idle" && status.mayRecord == false)
        XCTAssertFalse(model.engine.session.isRunning)
        // The countdown can be stopped from there.
        model.asked = .init(by: "Claude", count: 2)
        let counting = await ask(.status, true)
        XCTAssertEqual(counting.state, "countdown")
        let stopped = await ask(.stop, true)
        XCTAssertTrue(stopped.ok)
        XCTAssertNil(model.asked)
        // It fits, and covers the window.
        for size in [Fit.smallest, NSSize(width: 1280, height: 800)] {
            let view = AskedOverlay(asked: .init(by: "A program with quite a long name in it", count: 3)) {}.environment(\.fit, Fit.of(size))
            let needs = NSHostingController(rootView: view).sizeThatFits(in: size)
            XCTAssertEqual(needs.width, size.width, accuracy: 0.5)
            XCTAssertEqual(needs.height, size.height, accuracy: 0.5)
            guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { continue }
            let host = NSHostingView(rootView: MainView(model: model, prompter: model.prompter).overlay { view }.environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(0.7))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("asked-\(Int(size.width)).png"))
        }
    }

    @MainActor func testMeetingToolsOnlyReadExistingTakes() async throws {
        let s = server()
        let absent = try await call(s, "get_meeting_notes", ["take": id])
        XCTAssertTrue(absent.wrong)
        XCTAssertNil(try Meeting.read(movie))
        try Meeting.change(movie) { $0.notes = "Private draft"; $0.transcript = "Sam: Hello"; $0.summary = "A greeting" }
        let list = try await call(s, "list_meetings")
        XCTAssertTrue(list.text.contains(id))
        XCTAssertFalse(list.text.contains("Private draft"))
        let read = try await call(s, "get_meeting_notes", ["take": id])
        for value in ["Private draft", "Sam: Hello", "A greeting", movie.lastPathComponent, wav.lastPathComponent] {
            XCTAssertTrue(read.text.contains(value), read.text)
        }
        let bad = try await call(s, "get_meeting_notes", ["take": movie.path])
        XCTAssertTrue(bad.wrong)
        XCTAssertFalse(fm.fileExists(atPath: notes.path))
    }

    func testReading() async throws {
        let s = server()
        let projects = try await call(s, "list_projects")
        XCTAssertTrue(projects.text.contains("Trip"))
        let takes = try await call(s, "list_takes", ["project": "Trip"])
        XCTAssertTrue(takes.text.contains(id))
        XCTAssertTrue(takes.text.contains(#""exports_folder""#) && takes.text.contains(movie.lastPathComponent), "Where the take and its exports are")
        let none = try await call(s, "list_takes", ["project": "Other"])
        XCTAssertFalse(none.text.contains(id))
        let t = try await call(s, "get_transcript", ["take": id, "words": true])
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(t.text.utf8)) as? [String: Any])
        XCTAssertEqual((all["lines"] as? [[String: Any]])?.compactMap { $0["text"] as? String }, ["Hello there friends.", "Is this thing on?", "We went to Spain."])
        XCTAssertEqual((all["words"] as? [Any])?.count, 11)
        let some = try await call(s, "get_transcript", ["take": id, "from": 8])
        XCTAssertTrue(some.text.contains(#""line":2"#) && !some.text.contains("Hello"), some.text)
        let missing = try await call(s, "get_transcript", ["take": "../x"])
        XCTAssertTrue(missing.wrong)
        XCTAssertFalse(fm.fileExists(atPath: notes.path), "Reading leaves nothing behind")
    }

    func testBadCuts() async throws {
        let s = server()
        for cuts in [[], [["reason": "x"]], [["first_line": 9, "reason": "x"]], [["first_line": -1, "reason": "x"]], [["first_line": 1e300, "reason": "x"]], [["start": 3, "end": 2, "reason": "x"]], [["first_line": 0, "reason": "x"], ["start": 5, "reason": "x"]]] as [[[String: Any]]] {
            let r = try await call(s, "suggest_cuts", ["take": id, "cuts": cuts])
            XCTAssertTrue(r.wrong, "\(cuts)")
        }
        let r = try await call(s, "apply_cuts", ["take": id, "cuts": [["first_line": 1, "reason": "x"]]])
        XCTAssertTrue(r.wrong, "Cutting is off")
        XCTAssertEqual(AgentNote.waiting(in: notes).count, 0)
    }

    @MainActor
    func testSuggesting() async throws {
        let s = server(mayCut: true)
        _ = try await ask(s, "initialize", ["clientInfo": ["name": "claude-code"]])
        let before = try Data(contentsOf: wav)
        func suggest(_ more: [String: Any], _ tool: String = "suggest_cuts") async throws {
            let r = try await call(s, tool, ["take": id].merging(more) { $1 })
            XCTAssertFalse(r.wrong, r.text)
        }
        func pick(mayCut: Bool = false) -> [String] { AppModel.takeNotes(in: notes, for: [item], open: nil, mayCut: mayCut) }

        try await suggest(["cuts": [["first_line": 1, "reason": "About the filming"]]])
        XCTAssertNil(try Edit.load(for: movie).timeline, "Only the app changes a take")
        // Its project isn't there yet: the note waits.
        XCTAssertEqual(AppModel.takeNotes(in: notes, for: [], open: nil, mayCut: false), [])
        XCTAssertEqual(pick(), ["Claude suggested 1 cut for Day one. See Items."])
        XCTAssertEqual(AgentNote.waiting(in: notes).count, 0)
        var cuts = try XCTUnwrap(Edit.load(for: movie).timeline).cuts
        XCTAssertTrue(cuts.count == 1 && cuts[0].isSuggestion)
        XCTAssertEqual([cuts[0].start, cuts[0].end], [3, 6.95])
        XCTAssertEqual(cuts[0].hint?.reason, "About the filming")
        XCTAssertEqual(cuts[0].hint?.by, "Claude")

        // The same again changes nothing. Asked to cut, with that turned off since, it's a suggestion.
        try await suggest(["cuts": [["first_line": 1, "reason": "Again"]]])
        XCTAssertEqual(pick(), [])
        try await suggest(["cuts": [["start": 8, "end": 9, "reason": "Slow"]]], "apply_cuts")
        XCTAssertEqual(pick().count, 1)
        cuts = try XCTUnwrap(Edit.load(for: movie).timeline).cuts
        XCTAssertEqual(cuts.map(\.isSuggestion), [true, true])

        try await suggest(["replace": true, "cuts": [["start": 10, "end": 11, "reason": "End"]]])
        _ = pick()
        cuts = try XCTUnwrap(Edit.load(for: movie).timeline).cuts
        XCTAssertEqual(cuts.map(\.start), [10])

        try await suggest(["cuts": [["first_line": 0, "reason": "Slow"]]], "apply_cuts")
        XCTAssertEqual(pick(mayCut: true), ["Claude cut 1 part of Day one. Undo brings them back."])
        var edit = try Edit.load(for: movie)
        XCTAssertEqual(edit.timeline?.cuts.filter(\.on).map(\.start), [0])
        let t = try await call(s, "get_transcript", ["take": id])
        XCTAssertTrue(t.text.contains(#""cut":"all""#) && t.text.contains(#""line":2"#))
        XCTAssertEqual(edit.undo(), "Claude: Cut 1 Part")
        XCTAssertEqual(edit.timeline?.cuts.filter(\.on).count, 0)
        XCTAssertEqual(try Data(contentsOf: wav), before)

        // What isn't a note goes.
        try Data("{}".utf8).write(to: notes.appendingPathComponent("1.json"))
        XCTAssertEqual(pick(), [])
        XCTAssertEqual(AgentNote.waiting(in: notes).count, 0)
    }

    @MainActor
    func testEditing() async throws {
        let off = try await call(server(), "rename_take", ["take": id, "title": "x"])
        XCTAssertTrue(off.wrong)
        let s = server(mayCut: true)
        _ = try await ask(s, "initialize", ["clientInfo": ["name": "claude-code"]])
        func go(_ tool: String, _ more: [String: Any]) async throws {
            let r = try await call(s, tool, ["take": id].merging(more) { $1 })
            XCTAssertFalse(r.wrong, r.text)
            _ = AppModel.takeNotes(in: notes, for: [item], open: nil, mayCut: true)
        }
        try await go("apply_cuts", ["fillers": true, "cuts": [["first_word": 1, "last_word": 2, "reason": "Filler"]]])
        var edit = try Edit.load(for: movie)
        let cut = try XCTUnwrap(edit.timeline?.cuts.first)
        XCTAssertTrue(cut.on && cut.why == "Filler" && ItemKind(cut) == .fillers)
        XCTAssertGreaterThan(cut.start, 0.8)
        XCTAssertLessThan(cut.end, 3)
        try await go("restore", ["parts": [["first_word": 0, "last_word": 4]]])
        try await go("add_stars", ["seconds": [4.5, 4.6, 400]])
        try await go("rename_take", ["title": " Spain "])
        edit = try Edit.load(for: movie)
        XCTAssertEqual(edit.timeline?.cuts.count, 0)
        XCTAssertEqual(edit.timeline?.stars, [4.5])
        XCTAssertEqual(edit.title, "Spain")
        XCTAssertEqual(edit.undo(), "Claude: Star")
        XCTAssertEqual(edit.undo(), "Claude: Put Back")
        XCTAssertEqual(edit.undo(), "Claude: Cut 1 Filler")
        for bad in [["first_word": 99], ["first_word": 3, "last_word": 1]] {
            let r = try await call(s, "restore", ["take": id, "parts": [bad]])
            XCTAssertTrue(r.wrong)
        }
    }

    /// A note stays on top of the picture, so one that is done would hide the layer that was made for it.
    @MainActor
    func testANoteGoesWhenItsLayerLands() async throws {
        let first = Note("Logo", tag: .screenshot, start: 1, end: 3, x: 0.1, y: 0.1), second = Note("Quotes", start: 4, end: 8, x: 0.5, y: 0.2), third = Note("Not possible", start: 9, x: 0, y: 0)
        var t = Timeline()
        t.notes = [first, second, third]
        try Edit(timeline: t, more: [.init(file: "REC_more.mov", length: 12)]).save(for: movie)
        func set(_ layers: [[String: Any]]) async throws {
            let r = try await call(server(mayCut: true), "set_layers", ["take": id, "job": "job-1", "layers": layers])
            XCTAssertFalse(r.wrong, r.text)
            _ = AppModel.takeNotes(in: notes, for: [item], open: nil, mayCut: true)
        }
        func now() throws -> Timeline { try XCTUnwrap(try Edit.load(for: movie).timeline) }
        func layer(_ start: Double, _ note: UUID?) -> [String: Any] {
            var l: [String: Any] = ["kind": "caption", "text": "x", "start": start, "end": start + 1]
            l["note"] = note?.uuidString
            return l
        }
        let given = try await call(server(), "get_notes", ["take": id])
        XCTAssertTrue(given.text.contains(first.id.uuidString), given.text)

        // Two layers can be for one note. A note nobody names stays, and so does one with a layer over it.
        try await set([layer(1, first.id), layer(4, second.id), layer(6, second.id), layer(9, nil)])
        XCTAssertEqual(try now().notes, [third])
        var edit = try Edit.load(for: movie)
        XCTAssertEqual(edit.undo(), "An AI: Add 4 Layers")
        XCTAssertEqual(edit.timeline?.notes, [first, second, third])
        XCTAssertEqual(edit.timeline?.layers ?? [], [])

        // The job sends them again, also what get_layers gave it: the same notes are done, and one it no longer names is back.
        try await set([layer(1, first.id)])
        XCTAssertEqual(try now().notes, [third, second])
        try await set([layer(1, first.id), layer(4, UUID()).merging(["answered": ["text": "made up"]]) { $1 }])
        XCTAssertEqual(try now().notes, [third, second])
        XCTAssertEqual(try now().layers?.map(\.answered), [first, nil])

        // Taking the job's layers back, once for each note.
        try await set([layer(4, second.id), layer(6, second.id), layer(9, third.id), layer(1, first.id)])
        XCTAssertNil(try now().notes)
        var back = try now()
        back.removeLayers(by: "job-1")
        XCTAssertEqual(Set(back.notes?.map(\.text) ?? []), ["Logo", "Quotes", "Not possible"])
        XCTAssertEqual(back.notes?.count, 3)
        XCTAssertEqual(back.notes?.first { $0.id == first.id }, first)
    }

    @MainActor
    func testLayers() async throws {
        let project = try XCTUnwrap(Package.of(movie)), assets = project.appendingPathComponent("jobs/job-1/assets")
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        try Data([1]).write(to: assets.appendingPathComponent("list.mov"))
        try Data([1]).write(to: project.appendingPathComponent("secret.mov"))
        try fm.createSymbolicLink(at: assets.appendingPathComponent("link.mov"), withDestinationURL: project.appendingPathComponent("secret.mov"))
        try Edit(timeline: Timeline(), more: [.init(file: "REC_more.mov", length: 12)]).save(for: movie)
        func set(_ layers: Any, job: String = "job-1", on: Bool = true) async throws -> (text: String, wrong: Bool) {
            let r = try await call(server(mayCut: on), "set_layers", ["take": id, "job": job, "layers": layers])
            _ = AppModel.takeNotes(in: notes, for: [item], open: nil, mayCut: true)
            return r
        }
        func now() throws -> [Layer] { try Edit.load(for: movie).timeline?.layers ?? [] }
        let caption: [String: Any] = ["id": "c1", "kind": "caption", "start": 1, "end": 2, "text": "three things", "style": "Glow serif", "shine": 3]
        let graphic: [String: Any] = ["kind": "graphic", "start": 3, "end": 5, "asset": ["file": "list.mov"], "box": ["x": 0.1, "y": 0.1, "width": 0.5, "height": 0.5]]
        let off = try await set([caption], on: false)
        XCTAssertTrue(off.wrong && off.text.contains("Let agents edit directly"))
        for (bad, why) in [
            (["kind": "graphic", "start": 1, "end": 2, "asset": ["file": "../../../secret.mov"]], "no .."), (["kind": "graphic", "start": 1, "end": 2, "asset": ["file": "link.mov"]], "no links"),
            (["kind": "graphic", "start": 1, "end": 2, "asset": ["file": "/etc/hosts"]], "real file"), (["kind": "graphic", "start": 1, "end": 2, "asset": ["file": "nope.mov"]], "there is no nope.mov"),
            (["kind": "broll", "start": 1, "end": 2, "clip": "/Volumes/x/a.mov"], "not a path"), (["kind": "broll", "start": 1, "end": 2], "needs clip"), (["kind": "hologram", "start": 1, "end": 2], "kind is"),
            (["kind": "zoom", "start": 5, "end": 2], "later end"), (["kind": "zoom", "start": 50, "end": 60], "later end"), (["kind": "zoom", "start": 1, "end": 2, "amount": 9], "amount"), (["kind": "caption", "start": 1, "end": 2], "needs text"), (["kind": "caption", "start": 1, "end": 2, "text": "x", "accentColor": "gold"], "accentColor is a color"), (["kind": "caption", "start": 1, "end": 2, "text": "x", "textColor": 5], "textColor is a color"),
            (["kind": "caption", "start": 1, "end": 2, "text": "x", "box": ["x": 120, "y": 800, "width": 800, "height": 200]], "not in pixels"),
        ] as [([String: Any], String)] {
            let r = try await set([caption, bad])
            XCTAssertTrue(r.wrong && r.text.contains(why) && r.text.hasPrefix("Layer 2"), r.text)
        }
        let unsure = try await set([["kind": "zoom", "start": 1, "end": 2, "note": "the first one"]])
        XCTAssertTrue(unsure.wrong && unsure.text.contains("get_notes"), unsure.text)
        for job in ["", "you", "../job-1", ".hidden"] { let r = try await set([caption], job: job); XCTAssertTrue(r.wrong, job) }
        XCTAssertEqual(try now(), [])

        let ok = try await set([caption, graphic])
        XCTAssertFalse(ok.wrong, ok.text)
        XCTAssertEqual(try now().map(\.by), ["job-1", "job-1"])
        XCTAssertEqual(try now().last?.asset, .init(job: "job-1", file: "list.mov"))
        let read = try await call(server(), "get_layers", ["take": id])
        XCTAssertFalse(read.wrong)
        XCTAssertTrue(read.text.contains("freethecam.layers/1") && read.text.contains("shine"), read.text)

        // A second job and the person are left alone when the first one sends its layers again.
        var edit = try Edit.load(for: movie)
        edit.timeline?.addLayer(Layer(.zoom, start: 6, end: 7, id: "mine"))
        try edit.save(for: movie)
        _ = try await set([["kind": "zoom", "start": 8, "end": 9]], job: "job-2")
        _ = try await set([["id": "c1", "kind": "caption", "start": 1, "end": 2, "text": "four things"], ["id": "mine", "kind": "zoom", "start": 2, "end": 3]])
        XCTAssertEqual(try now().map(\.by), ["you", "job-2", "job-1", "job-1"])
        XCTAssertEqual(Set(try now().map(\.id)).count, 4)
        XCTAssertEqual(try now()[2].words, "four things")
        _ = try await set([] as [Any])
        XCTAssertEqual(try now().map(\.by), ["you", "job-2"])
        edit = try Edit.load(for: movie)
        XCTAssertEqual(edit.undo()?.hasSuffix("Take Layers Away"), true)
        XCTAssertEqual(edit.timeline?.layers?.count, 4)

        // Written straight into the folder, past the checks: a path out is still never opened.
        var out = Layer(.graphic, start: 1, end: 2, by: "you")
        out.asset = .init(job: "../..", file: "../../secret.mov")
        _ = try AgentNote(take: id, from: "x", apply: true).with(.init(job: "job-3", layers: [out])).leave(in: notes)
        _ = AppModel.takeNotes(in: notes, for: [item], open: nil, mayCut: true)
        let sneaked = try XCTUnwrap(try now().last)
        XCTAssertEqual(sneaked.by, "job-3")
        XCTAssertNil(Layer.find(try XCTUnwrap(sneaked.asset), near: movie))
    }

    /// While the take is open in the editor.
    @MainActor
    func testOpenTake() async throws {
        guard let path = ProcessInfo.processInfo.environment["RECORDER_TAKE"] else { throw XCTSkip("no RECORDER_TAKE") }
        let source = try await XCTUnwrapAsync(await TakeLibrary.scan(URL(fileURLWithPath: path)).0.first)
        try fm.removeItem(at: movie)
        try fm.copyItem(at: source.movie, to: movie)
        let take = await TakeLibrary.item(movie), e = EditorModel(take)
        defer { e.close() }
        _ = try AgentNote(take: id, from: "Claude", cuts: [.init(start: 0.2, end: 1, reason: "Slow start")]).leave(in: notes)
        for _ in 0..<100 where !e.isSettled { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(AppModel.takeNotes(in: notes, for: [take], open: e, mayCut: false).count, 1)
        XCTAssertEqual(e.items(.slips).filter { $0.cut?.isSuggestion == true }.count, 1)
        XCTAssertEqual(try Edit.load(for: movie).timeline?.cuts.count, 1)
        XCTAssertEqual(e.undo(), "Claude: Suggest 1 Cut")
        XCTAssertEqual(e.timeline.cuts.count, 0)
    }

    private func XCTUnwrapAsync<T>(_ x: T?) async throws -> T { try XCTUnwrap(x) }

    func testSetup() throws {
        // Its own entry comes and goes, and the rest stays.
        try fm.createDirectory(at: notes, withIntermediateDirectories: true)
        let file = notes.appendingPathComponent("settings.json"), was = Data(#"{"other":{"a":[1,true]},"mcpServers":{"x":{"command":"y"}}}"#.utf8)
        try was.write(to: file)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let now = Date()
        try AgentClient.rewrite(file, program: "/A b/mcp", now: now)
        XCTAssertEqual(AgentClient.connected(try Data(contentsOf: file)), "/A b/mcp")
        XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        let copies = try fm.contentsOfDirectory(at: notes, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("before-opencam") }
        XCTAssertEqual(try copies.map { try Data(contentsOf: $0) }, [was])
        try AgentClient.rewrite(file, program: nil, now: now)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary, try JSONSerialization.jsonObject(with: was) as? NSDictionary)
        // One from before the app's new name gives way to the new one.
        try Data(#"{"mcpServers":{"x":{"command":"y"},"free-the-cam":{"command":"/old"}}}"#.utf8).write(to: file)
        XCTAssertNil(AgentClient.connected(try Data(contentsOf: file)))
        XCTAssertEqual(AgentClient.connected(try Data(contentsOf: file), as: AgentClient.oldEntry), "/old")
        try AgentClient.rewrite(file, program: "/new", now: now)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary, ["mcpServers": ["x": ["command": "y"], "opencam": ["command": "/new", "args": [String]()] as [String: Any]]] as NSDictionary)
        XCTAssertEqual(try fm.contentsOfDirectory(at: notes, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("before-opencam") }.count, 3)
        // There is none yet.
        let new = notes.appendingPathComponent("new.json")
        try AgentClient.rewrite(new, program: "/m")
        XCTAssertEqual(AgentClient.connected(try Data(contentsOf: new)), "/m")
        // One that can't be read isn't touched.
        for bad in ["{", "[]", #"{"mcpServers":[]}"#] {
            try Data(bad.utf8).write(to: file)
            XCTAssertThrowsError(try AgentClient.rewrite(file, program: "/m"))
            XCTAssertEqual(try Data(contentsOf: file), Data(bad.utf8))
        }
    }
}

private extension AgentNote {
    func with(_ layers: LayerChange) -> AgentNote { var n = self; n.layers = layers; return n }
}
