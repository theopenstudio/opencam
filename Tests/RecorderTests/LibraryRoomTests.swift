import AVFoundation
import AppKit
import Document
import SwiftUI
import XCTest
@testable import Interop
@testable import Recorder

/// Stands in for Footage's command, with a made-up library.
final class FakeFootage: FootageAsking, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [[String]] = []
    private var answers: [String: ([String]) throws -> String] = [:]
    var wait = 0.0

    var calls: [[String]] { lock.withLock { asked } }
    func calls(_ command: String) -> [[String]] { calls.filter { $0.first == command } }
    func answer(_ command: String, _ with: @escaping ([String]) throws -> String) { lock.withLock { answers[command] = with } }
    func answer(_ command: String, _ text: String) { answer(command) { _ in text } }

    private(set) var inputs: [Data?] = []

    func ask(_ arguments: [String], input: Data?, limit: Double) async throws -> Data {
        let (wait, answer) = lock.withLock { () -> (Double, (([String]) throws -> String)?) in
            asked.append(arguments)
            inputs.append(input)
            return (self.wait, answers[arguments[0]])
        }
        if wait > limit { try await Task.sleep(for: .seconds(limit)); throw FootageTrouble.slow }
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        guard let answer else { throw FootageTrouble.old }
        return Data(try answer(arguments).utf8)
    }

    /// Clips a, b and c, one on a card, one of your own takes.
    static func made(_ pictures: [String: String] = [:], film: String = "/p/a.mp4") -> FakeFootage {
        let f = FakeFootage()
        func clip(_ id: String, _ more: String) -> String { #"{"id":"\#(id)","name":"\#(id).MP4","thumbnail":\#(pictures[id].map { "\"\($0)\"" } ?? "null"),\#(more)}"# }
        f.answer("clips", """
            {"schema":"footage.clips/1","sections":["B-roll","Talking","Drone"],"clips":[
            \(clip("a", #""where":"library","drive":"Films","file":null,"preview":"\#(film)","captured_at":"2026-03-02T10:00:00","duration":12.5,"size":4000000000,"camera":"Cam","title":"Harvest plan","summary":"Planning a dawn shoot.","status":"edit","idea":"farm-film","sections":["Talking"],"topics":["farm","dawn"],"tags":["keep"],"has_transcript":true,"speech":true,"used_in":["Spring film",{"title":"Short one"},7]"#)),
            \(clip("b", #""where":"library","drive":"Films","file":null,"preview":"/p/b.mp4","captured_at":"2026-03-03T10:00:00","duration":90,"size":1000,"camera":"Cam","title":"Café window","sections":["B-roll"],"topics":["city"],"used_in":[]"#)),
            \(clip("c", #""where":"inbox","file":"/i/c.mp4","captured_at":"2026-03-01T10:00:00","duration":3,"camera":"Phone","sections":["B-roll"],"used_in":["Spring film"]"#)),
            {"id":"t","name":"REC_1.mov","take":"REC_1","where":"recorder","file":"/r/REC_1.mov","captured_at":"2026-03-04T10:00:00","duration":60,"title":"My take"},
            {"name":"no id"},{"id":"n","name":"notes.txt"}],
            "elsewhere":[\(clip("k", #""where":"card","drive":"CARD01","file":"/v/k.mp4","captured_at":"2026-02-01T10:00:00","duration":5,"size":2000,"title":"Kept on the card""#))]}
            """)
        f.answer("transcript", #"{"transcripts":{"a":[{"start":0,"end":2,"text":"Good morning."},{"start":2,"end":5,"text":"We plant the"},{"start":5,"end":8,"text":"tomatoes first."},{"start":null}]}}"#)
        f.answer("photos", #"{"schema":"footage.photos/1","photos":[{"id":"p1","name":"P1.JPG","captured_at":"2026-03-02T09:00:00","where":"library","drive":"Films"},{"id":"p2","name":"P2.JPG","captured_at":"2026-03-01T09:00:00","where":"mac"}]}"#)
        f.answer("drives", drives(library: true))
        f.answer("ideas", #"{"ideas":[{"slug":"farm-film","title":"Farm film"}]}"#)
        f.answer("edit", #"{"notes":{}}"#)
        for what in ["move", "delete"] { f.answer(what, #"{"done":[{"id":"a","name":"a.MP4","size":1,"ok":true}]}"#) }
        f.answer("card", #"{"deleted":[],"kept":1,"failed":[]}"#)
        return f
    }

    /// The same, with clip z and photo p3 in an archive, and a and b whole on the library drive.
    static func archived(_ pictures: [String: String] = [:], library: Bool = true, archive: Bool, film: String = "/p/a.mp4") -> FakeFootage {
        let f = made(pictures, film: film)
        let clips = f.say("clips").replacingOccurrences(of: #""drive":"Films","file":null"#, with: library ? #""drive":"Films","file":"/v/x.mp4""# : #""drive":"Films","file":null"#)
            .replacingOccurrences(of: #"{"name":"no id"}"#, with: #"{"id":"z","name":"z.MP4","where":"archive","drive":"Vault","file":\#(archive ? "\"/a/z.mp4\"" : "null"),"preview":"/p/z.mp4","thumbnail":\#(pictures["z"].map { "\"\($0)\"" } ?? "null"),"captured_at":"2026-03-05T10:00:00","duration":7,"title":"Old harvest","sections":["B-roll","Drone"],"tags":["old"]},{"name":"no id"}"#)
        f.answer("clips", clips)
        f.answer("photos", f.say("photos").replacingOccurrences(of: "]}", with: #",{"id":"p3","name":"P3.JPG","captured_at":"2026-02-01T09:00:00","where":"archive","drive":"Vault"}]}"#))
        f.answer("drives", drives(library: library).replacingOccurrences(of: #""archive":false"#, with: "\"archive\":\(archive)").replacingOccurrences(of: #""archive":"Films""#, with: #""archive":"Vault""#))
        return f
    }

    private func say(_ command: String) -> String { (try? lock.withLock { answers[command] }?([command])) ?? "" }

    static func drives(library: Bool = false, importing: Bool = false, last: String = "Copying 1 of 2", ask: Bool = false, cards: [String] = ["CARD01"]) -> String {
        """
        {"schema":"footage.drives/1","drives":[
        {"role":"library","name":"Films","mounted":\(library),"clips":2,"free":5000000000,"total":9000000000},
        {"role":"card","name":"CARD01","mounted":true,"clips":1,"files":[
        {"key":"k1","name":"1.MP4","size":100,"status":"new","duration":4,"play":"/v/1.LRF","captured_at":"2026-03-05T10:00:00"},
        {"key":"k2","name":"2.MP4","size":100,"status":"new","duration":4},
        {"key":"k3","name":"3.MP4","size":100,"status":"waiting","duration":4},
        {"key":"k4","name":"4.MP4","size":100,"status":"safe","duration":4}]},
        {"role":"something else","name":"x"}],
        "import":{"running":\(importing),"last":"\(last)"},"ask":\(ask),"mounted":{"volumes":[],"library":\(library),"archive":false,"cards":[\(cards.map { "\"\($0)\"" }.joined(separator: ","))]},"library":"Films","archive":"Films"}
        """
    }
}

@MainActor
final class LibraryRoomTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("library-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: dir) }

    private func room(_ f: FakeFootage?, patience: Double = 5, old: [FootageClip] = []) async -> LibraryModel {
        let m = LibraryModel(find: { f }, old: { old }, patience: patience)
        m.show(.all)
        await m.settle()
        return m
    }

    private func take(_ name: String, _ title: String, project: URL? = nil) -> TakeItem {
        TakeItem(name: name, movie: (project ?? dir).appendingPathComponent(name + ".mov"), wav: nil, project: nil, title: title, date: Date(timeIntervalSince1970: 1_770_000_000), length: 30, bytes: 5, width: 1920, height: 1080, marks: [], cuts: 0, stars: 0)
    }

    private func yes(_ m: LibraryModel) async throws {
        let asked = try XCTUnwrap(m.question)
        m.answer(asked, PersonConfirmed(clickedIn: "a test"))
        for _ in 0..<200 where m.busy != nil || m.question != nil { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(30))
        await m.settle()
    }

    // MARK: Reading

    func testEveryClipIsInTheGridAndCountsMatch() async throws {
        let m = await room(.made())
        XCTAssertEqual(m.state, .ready)
        XCTAssertNil(m.trouble)
        XCTAssertFalse(m.isOld)
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["t", "b", "a", "c", "k"], "Newest first, with the one on the card, and one odd row empties nothing")
        XCTAssertEqual(LibraryPlace.allCases.map(m.count), [5, 2, 0, 2])
        XCTAssertEqual(m.rows(.broll).map(\.clip.id), ["b", "c"])
        XCTAssertEqual(m.sections(.all).map { "\($0.name) \($0.count)" }, ["B-roll 2", "Talking 1"])
        XCTAssertEqual(m.clip("a")?.usedIn, ["Spring film", "Short one"], "Names or objects, and anything else is left out")
        XCTAssertEqual(m.clip("a")?.plays?.path, "/p/a.mp4", "Its preview, with the drive out")
        XCTAssertEqual(m.clip("c")?.plays?.path, "/i/c.mp4")
        XCTAssertEqual(m.ideas.map(\.title), ["Farm film"])
        XCTAssertEqual(m.photos.map(\.waiting), [false, true])
    }

    func testBulkActionsOnlyReachVisibleClips() async {
        let model = await room(.made())
        let all = model.rows(.all).map(\.clip.id)
        model.pickAll(all)
        XCTAssertEqual(model.picked.count, all.count)
        model.filter.section = "B-roll"
        XCTAssertTrue(model.pickedClips.isEmpty)
        model.pickAll(all)
        XCTAssertEqual(model.picked, ["b", "c"])
        model.pickAll(["b"])
        XCTAssertEqual(model.picked, ["b"])
        model.query = "no such clip"
        XCTAssertTrue(model.picked.isEmpty)
        await model.settle()
        XCTAssertTrue(model.pickedClips.isEmpty)
    }

    func testFiltersAndSorts() async throws {
        let m = await room(.made())
        m.filter.section = "Talking"
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["a"])
        XCTAssertEqual(m.total(.all), 5, "The other pills keep their counts")
        m.filter.section = ""
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["t", "k"])
        m.filter = LibraryFilter(unused: true)
        XCTAssertEqual(m.rows(.broll).map(\.clip.id), ["b"], "Not used yet")
        m.filter = LibraryFilter(status: LibraryFilter.unsorted)
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["t", "b", "c", "k"])
        m.filter = LibraryFilter(place: "library", camera: "Cam", status: "edit")
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["a"])
        m.filter.section = "B-roll"
        XCTAssertTrue(m.rows(.all).isEmpty, "All four selectors combine")
        m.filter.status = nil
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["b"])
        m.filter = LibraryFilter()
        m.sort = .longest
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["b", "t", "a", "k", "c"])
        m.sort = .oldest
        XCTAssertEqual(m.rows(.all).first?.clip.id, "k")
    }

    func testExportsSelectedOriginalsAndEveryContinuationWithoutOverwriting() async throws {
        let fm = FileManager.default
        let movie = dir.appendingPathComponent("REC_1.mov"), part = dir.appendingPathComponent("REC_2.mov")
        let camera = dir.appendingPathComponent("camera.mp4"), preview = dir.appendingPathComponent("preview.mp4")
        for (file, contents) in [(movie, "first"), (part, "second"), (camera, "original"), (preview, "preview")] {
            try Data(contents.utf8).write(to: file)
        }
        let out = dir.appendingPathComponent("Exported", isDirectory: true)
        try fm.createDirectory(at: out, withIntermediateDirectories: false)
        let existing = out.appendingPathComponent("camera.mp4")
        try Data("existing".utf8).write(to: existing)
        let f = FakeFootage.made()
        f.answer("clips", """
            {"schema":"footage.clips/1","sections":[],"clips":[
            {"id":"t","name":"REC_1.mov","take":"REC_1","where":"recorder","file":"\(movie.path)","duration":2,"title":"My take"},
            {"id":"camera","name":"camera.mp4","file":"\(camera.path)","duration":4},
            {"id":"missing","name":"missing.mp4","file":"/not-here/missing.mp4","preview":"\(preview.path)","duration":4},
            {"id":"other","name":"other.mp4","file":"\(preview.path)","duration":4}]}
            """)
        let m = await room(f)
        var continued = take("REC_1", "My take")
        continued.more = [.init(file: part.lastPathComponent, length: 3)]
        m.use([continued])
        m.pickAll(["t", "camera", "missing"])
        await m.exportClips(m.pickedClips, to: out)
        XCTAssertNil(m.busy)
        XCTAssertTrue(m.told?.contains("Exported 2 clips") == true)
        XCTAssertTrue(m.problem?.contains("missing") == true)
        XCTAssertEqual(try Data(contentsOf: existing), Data("existing".utf8))
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("camera 2.mp4")), Data("original".utf8))
        let takeFolder = out.appendingPathComponent("REC_1 - My take", isDirectory: true)
        XCTAssertEqual(try Data(contentsOf: takeFolder.appendingPathComponent("01 - REC_1.mov")), Data("first".utf8))
        XCTAssertEqual(try Data(contentsOf: takeFolder.appendingPathComponent("02 - REC_2.mov")), Data("second".utf8))
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: out.path)), ["camera.mp4", "camera 2.mp4", "REC_1 - My take"])
        XCTAssertEqual(try Data(contentsOf: camera), Data("original".utf8), "The library file stays as it was")
    }

    func testSearchLandsOnTheMoment() async throws {
        let m = await room(.made())
        m.query = "TOMATOES"
        await m.settle()
        XCTAssertEqual(m.hits.map(\.clip.id), ["a"])
        XCTAssertEqual(m.hits.first?.moment?.start, 5)
        // Said over two lines: from where it starts.
        m.query = "plant the tomatoes"
        await m.settle()
        XCTAssertEqual(m.hits.first?.moment?.start, 2)
        // Words about the clip and words said in it count together.
        m.query = "harvest tomatoes"
        await m.settle()
        XCTAssertEqual(m.hits.map(\.clip.id), ["a"])
        m.query = "cafe"
        await m.settle()
        XCTAssertEqual(m.hits.map(\.clip.id), ["b"])
        XCTAssertNil(m.hits.first?.moment)
        m.query = "keep dawn"
        await m.settle()
        XCTAssertEqual(m.hits.map(\.clip.id), ["a"], "Tags and topics")
        m.query = "nothing like it"
        await m.settle()
        XCTAssertEqual(m.hits, [])
        m.query = ""
        XCTAssertEqual(m.hits.count, 5)
    }

    func testWithoutFootageYourOwnTakesAreTheLibrary() async throws {
        let media = dir.appendingPathComponent("P.ftc/media"), exports = dir.appendingPathComponent("P.ftc/exports")
        for d in [media, exports.appendingPathComponent("REC_1_reel_v1 - Short"), exports.appendingPathComponent("REC_1_raw_v1")] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        for f in ["REC_1_reel_v1 - Short/short.mp4", "REC_1_reel_v1 - Short/caption.md", "REC_1_raw_v1/raw.mov", "REC_1_edit_v1 - Long.mp4", "REC_1_edit_v2.m4a"] { try Data("x".utf8).write(to: exports.appendingPathComponent(f)) }
        let m = LibraryModel(find: { nil }, old: { XCTFail("asked for an old list"); return [] })
        m.use([take("REC_1", "First", project: media), take("REC_2", "Second", project: media)])
        m.show(.all)
        await m.settle()
        XCTAssertEqual(m.state, .alone)
        XCTAssertNil(m.trouble)
        XCTAssertNil(m.problem)
        XCTAssertNil(m.driveLine)
        XCTAssertEqual(Set(m.rows(.all).map(\.clip.label)), ["First", "Second"])
        XCTAssertNotNil(m.take(m.rows(.all)[0].clip))
        XCTAssertEqual(Set(m.finished.map(\.title)), ["Short", "Long"], "Not a raw package, and not sound alone")
        XCTAssertNotNil(m.finished.first { $0.title == "Short" }?.export.caption)
        XCTAssertEqual(m.count(.finished), 2)
        await m.checkNow()
        XCTAssertEqual(m.state, .alone)
    }

    func testPostedTakesStayDoneAcrossRoomsAndProjectMoves() async throws {
        let project = dir.appendingPathComponent("P.ftc")
        try Package.create(project)
        let raw = project.appendingPathComponent("media/REC_1.mov")
        let edited = project.appendingPathComponent("media/REC_2.mov")
        let legacy = dir.appendingPathComponent("Old/REC_3.mov")
        try FileManager.default.createDirectory(at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        for movie in [raw, edited, legacy] { try Data("original".utf8).write(to: movie) }
        try Data("sound".utf8).write(to: project.appendingPathComponent("exports/REC_1_edit_v1.m4a"))
        try Data("video".utf8).write(to: project.appendingPathComponent("exports/REC_2_edit_v1.mp4"))
        try Edit(title: "My edit").save(for: edited)
        let library = TakeLibrary(root: dir)
        let open = await TakeLibrary.item(raw), ready = await TakeLibrary.item(edited), old = await TakeLibrary.item(legacy)
        XCTAssertEqual(open.stage, .recorded)
        XCTAssertEqual(ready.stage, .edited)
        XCTAssertEqual(old.stage, .recorded)
        let model = await room(nil)
        model.use([open, ready, old])
        await model.settle()
        model.workflow = .editing
        XCTAssertTrue(model.rows(.all).isEmpty)
        model.workflow = .recorded
        XCTAssertEqual(Set(model.rows(.all).map(\.clip.take)), [open.name, old.name])
        model.workflow = .edited
        XCTAssertEqual(model.rows(.all).map(\.clip.take), [ready.name])
        XCTAssertEqual(model.visibleFinished.count, 1)

        try library.setPosted(true, for: [ready, old])
        let posted = await TakeLibrary.item(edited), postedOld = await TakeLibrary.item(legacy)
        XCTAssertEqual(posted.stage, .done)
        XCTAssertEqual(postedOld.stage, .done)
        XCTAssertNotNil(posted.progress.postedAt)
        XCTAssertEqual(try Edit.load(for: edited).title, "My edit")
        XCTAssertEqual(try String(contentsOf: edited, encoding: .utf8), "original")
        model.use([open, posted, postedOld])
        await model.settle()
        model.workflow = .current
        XCTAssertEqual(model.rows(.all).map(\.clip.take), [open.name])
        model.workflow = .done
        XCTAssertEqual(Set(model.rows(.all).map(\.clip.take)), [posted.name, postedOld.name])
        XCTAssertEqual(model.rows(.all, asSources: true).count, 3)
        XCTAssertTrue(model.visibleFinished.isEmpty)
        model.finishedWorkflow = .done
        XCTAssertEqual(model.visibleFinished.map(\.take.stage), [.done])

        if let out = ProcessInfo.processInfo.environment["RECORDER_WORKFLOW_SHOTS"] {
            _ = NSApplication.shared
            let app = AppModel.shared, size = CGSize(width: 900, height: 640)
            func shot(_ name: String, _ view: some View) throws {
                let host = NSHostingView(rootView: view.padding(16).frame(width: size.width, height: size.height).background(.black).foregroundStyle(.white).preferredColorScheme(.dark))
                host.frame = CGRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
            }
            let wasAll = library.all
            library.all = true
            defer { library.all = wasAll }
            for _ in 0..<100 where library.everyTake.count < 3 { try await Task.sleep(for: .milliseconds(25)) }
            library.workflow = .done
            try shot("cutting-done", TakesList(model: app, library: library))
            try shot("all-footage-done", ClipsRoom(model: app, library: model, place: .all))
            try shot("finished-done", FinishedRoom(model: app, library: model))
            model.finishedWorkflow = .current
            try shot("finished-current", FinishedRoom(model: app, library: model))
            model.finishedWorkflow = .done
        }

        try library.move(posted, to: "Done project")
        let moved = dir.appendingPathComponent("Done project.ftc/media/REC_2.mov")
        let reopened = await TakeLibrary.item(moved)
        XCTAssertEqual(reopened.stage, .done)
        XCTAssertEqual(reopened.progress, posted.progress)
        try library.setPosted(false, for: [reopened, postedOld])
        let returned = await TakeLibrary.item(moved), returnedOld = await TakeLibrary.item(legacy)
        XCTAssertEqual(returned.stage, .edited)
        XCTAssertEqual(returnedOld.stage, .recorded)
        XCTAssertTrue(try TakeLibrary.files(of: moved).contains { $0.standardizedFileURL.path == TakeProgress.url(for: moved).standardizedFileURL.path })
        model.use([open, returned, returnedOld])
        await model.settle()
        XCTAssertTrue(model.visibleFinished.isEmpty)
        model.workflow = .all
        XCTAssertEqual(model.rows(.all).count, 3)
        model.finishedWorkflow = .current
        XCTAssertEqual(model.visibleFinished.count, 1)
    }

    func testAnOlderFootage() async throws {
        // Its list has no titles, sections or anything else that is new.
        let f = FakeFootage()
        f.answer("clips", #"{"schema":"footage.clips/1","clips":[{"id":"a","name":"a.MP4","where":"library","drive":"Films","file":"/v/a.mp4","captured_at":"2026-03-02T10:00:00","duration":12.5,"camera":"Cam","thumbnail":null,"preview":"/p/a.mp4"}]}"#)
        f.answer("search") { words in words.contains("tomatoes") ? #"[{"id":"a","moments":[{"start":5,"text":"tomatoes first"}]}]"# : "[]" }
        let m = await room(f)
        XCTAssertTrue(m.isOld)
        XCTAssertNil(m.trouble)
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["a"])
        m.query = "tomatoes"
        await m.settle()
        XCTAssertEqual(m.hits.first?.moment?.start, 5, "It can still search what was said")
        XCTAssertEqual(f.calls("drives"), [], "Not asked for what it can't do")
        // Older still: no list at all.
        let older = FakeFootage()
        let n = await room(older, old: [FootageClip(id: "z", name: "z.mov", filmed: nil, imported: nil, length: 1, camera: "", file: nil, drive: nil, picture: nil)])
        XCTAssertTrue(n.isOld)
        XCTAssertEqual(n.rows(.all).map(\.clip.id), ["z"])
    }

    func testASlowOrFailingFootageNeverEmptiesTheRoom() async throws {
        let f = FakeFootage.made()
        let m = LibraryModel(find: { f }, old: { [] }, patience: 0.2)
        m.use([take("REC_1", "First")])
        f.wait = 60
        m.show(.all)
        XCTAssertEqual(m.state, .loading)
        await m.settle()
        XCTAssertTrue(try XCTUnwrap(m.trouble).contains("too long"))
        XCTAssertEqual(m.rows(.all).map(\.clip.label), ["First"], "Your own takes, when there is nothing else")
        f.wait = 0
        m.reload()
        await m.settle()
        XCTAssertNil(m.trouble)
        XCTAssertEqual(m.count(.all), 5)
        f.answer("clips") { _ in throw FootageTrouble.said("The library is locked.") }
        m.reload()
        await m.settle()
        XCTAssertTrue(try XCTUnwrap(m.trouble).contains("The library is locked."))
        XCTAssertEqual(m.count(.all), 5, "What was here stays")
        f.answer("clips", "Traceback")
        m.reload()
        await m.settle()
        XCTAssertNotNil(m.trouble)
        XCTAssertEqual(m.count(.all), 5)
    }

    /// The real runner, with little scripts in place of Footage.
    func testTheToolIsRunAndTimedOut() async throws {
        func tool(_ body: String) throws -> FootageTool {
            let url = dir.appendingPathComponent(UUID().uuidString)
            try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return try XCTUnwrap(FootageTool(url))
        }
        func trouble(_ t: FootageTool, limit: Double = 10) async -> FootageTrouble? {
            do { _ = try await t.ask(["clips"], limit: limit); return nil } catch { return error as? FootageTrouble }
        }
        let said = try await tool(#"echo "$1 $2""#).ask(["edit", "--title=- a b"], limit: 10)
        XCTAssertEqual(String(decoding: said, as: UTF8.self), "edit --title=- a b\n")
        let big = try await tool("yes 0123456789 | head -c 3000000").ask(["clips"], limit: 20)
        XCTAssertEqual(big.count, 3_000_000)
        let old = await trouble(try tool("exit 2")), no = await trouble(try tool(#"echo '{"error":"No such clip"}'; exit 1"#)), broke = await trouble(try tool("exit 1"))
        XCTAssertEqual(old, .old)
        XCTAssertEqual(no, .said("No such clip"))
        XCTAssertEqual(broke, .said("Footage stopped before it finished."))
        let from = Date(), slow = await trouble(try tool("exec sleep 30"), limit: 0.5)
        XCTAssertEqual(slow, .slow)
        XCTAssertLessThan(-from.timeIntervalSinceNow, 8)
        // Something it leaves running, like an import, does not hold it up.
        let left = await trouble(try tool("sleep 3 & exit 0"), limit: 2)
        XCTAssertNil(left)
        let gone = await trouble(try XCTUnwrap(FootageTool(dir.appendingPathComponent("nothing"))))
        XCTAssertEqual(gone, .absent)
    }

    // MARK: Changing

    func testEditing() async throws {
        let f = FakeFootage.made(), m = await room(f)
        var e = ClipEdit(title: "--odd title", status: "")
        e.addTags = ["x"]
        e.removeSections = ["Talking"]
        let ok = await m.edit(["a"], e)
        XCTAssertTrue(ok)
        XCTAssertEqual(f.calls("edit"), [["edit", "a", "--title=--odd title", "--status=", "--add-tag=x", "--remove-section=Talking", "--json"]])
        f.answer("edit") { _ in throw FootageTrouble.said("no clip a") }
        await m.settle()
        let bad = await m.edit(["a"], ClipEdit(title: "Lost"))
        XCTAssertFalse(bad)
        XCTAssertEqual(m.problem, "no clip a")
        XCTAssertEqual(m.clip("a")?.title, "Harvest plan", "Goes back to what it was")
        // One line of what was said.
        await m.settle()
        await m.correct("a", line: 1, to: "We plant those")
        XCTAssertEqual(f.calls("transcript").last, ["transcript", "a", "--line=1:We plant those", "--json"])
        for words in ["-ish", "at 10:30: we plant"] {
            let saved = await m.correct("a", line: 1, to: words)
            XCTAssertTrue(saved)
            XCTAssertEqual(f.calls("transcript").last { $0.count > 2 }, ["transcript", "a", "--line=1:\(words)", "--json"])
        }
    }

    func testNothingMovesOrGoesWithoutTheQuestion() async throws {
        let f = FakeFootage.made()
        f.answer("drives", FakeFootage.drives())
        let m = await room(f)
        func touched() -> [[String]] { f.calls.filter { $0.contains("--confirmed") || ["move", "delete"].contains($0[0]) } }
        // Its drive is out, it's a take, or it waits to be filed: not even asked.
        for id in ["a", "t", "c"] {
            m.askDelete([try XCTUnwrap(m.clip(id))])
            XCTAssertNil(m.question, id)
            XCTAssertNotNil(m.problem, id)
        }
        m.askMove([try XCTUnwrap(m.clip("k"))], to: "library")
        XCTAssertNil(m.question, "The drive it goes to is out")
        m.askMove([try XCTUnwrap(m.clip("t"))], to: "card:CARD01")
        XCTAssertNil(m.question, "A take is never put on a card")
        m.askDelete([try XCTUnwrap(m.clip("k"))])
        XCTAssertNotNil(m.question)
        XCTAssertNil(m.problem)
        XCTAssertEqual(m.question?.items, ["Kept on the card (00:05, 0 MB)"])
        XCTAssertEqual(touched(), [])
        XCTAssertTrue(m.back(), "Esc")
        XCTAssertNil(m.question)
        XCTAssertEqual(touched(), [])
        m.askDelete([try XCTUnwrap(m.clip("k"))])
        try await yes(m)
        XCTAssertEqual(touched(), [["delete", "k", "--confirmed", "--json"]])
        // Moving, with the drive in.
        f.answer("drives", FakeFootage.drives(library: true))
        m.reload()
        await m.settle()
        m.askMove([try XCTUnwrap(m.clip("k")), try XCTUnwrap(m.clip("t"))], to: "library")
        XCTAssertEqual(touched().count, 1)
        XCTAssertTrue(try XCTUnwrap(m.question).lines[0].contains("Takes stay where they are."))
        f.answer("move", #"{"done":[{"name":"k.MP4","ok":true},{"name":"REC_1.mov","ok":false,"error":"the copy did not match"}]}"#)
        try await yes(m)
        XCTAssertEqual(Set(touched().last ?? []), ["move", "k", "t", "--to=library", "--confirmed", "--json"])
        XCTAssertTrue(try XCTUnwrap(m.problem).contains("1 stayed where it was: REC_1.mov, the copy did not match"))
        // Photos.
        m.askDelete(photos: [m.photos[0]])
        XCTAssertEqual(touched().count, 2)
        try await yes(m)
        XCTAssertEqual(touched().last, ["photos", "--confirmed", "--json", "--delete", "p1"])
    }

    func testDeletingATakeAsksOpenCamRatherThanFootage() async throws {
        let f = FakeFootage.made(), m = await room(f)
        let local = take("REC_1", "Unnamed take", project: URL(fileURLWithPath: "/r"))
        var presented = local
        presented.title = "My take"
        m.use([local])
        var asked: [TakeItem]?
        m.askTrashTakes = { asked = $0 }
        let clip = try XCTUnwrap(m.clip("t")), other = try XCTUnwrap(m.clip("k"))

        m.askDelete([clip, other])
        XCTAssertNil(asked)
        XCTAssertNotNil(m.problem, "A mixed selection is never partially deleted")
        XCTAssertNil(m.question)

        m.use([take("REC_1", "An unrelated file in another project")])
        m.askDelete([clip])
        XCTAssertNil(asked)
        XCTAssertNotNil(m.problem, "An original take must match the file, not merely its name")

        m.use([local])
        m.askDelete([clip])
        XCTAssertEqual(asked, [presented], "The confirmation uses the name shown in All footage")
        XCTAssertNil(m.problem)
        XCTAssertNil(m.question, "OpenCam asks its own confirmation question")
        XCTAssertEqual(f.calls("delete"), [])
        asked = nil
        m.pick("t", range: false)
        XCTAssertTrue(m.key(51, ""))
        XCTAssertEqual(asked, [presented], "Delete on a selected take uses the same question")

        var filed = clip
        filed.place = "library"
        filed.file = URL(fileURLWithPath: "/library/REC_1.mov")
        asked = nil
        m.askDelete([filed])
        XCTAssertNil(asked, "A filed copy must be deleted from the original take")
        XCTAssertNotNil(m.problem)
        m.use([local, take("REC_1", "An unrelated file in another project")])
        m.askDelete([clip])
        XCTAssertEqual(asked, [presented], "Two takes with the same name are safe when the original path matches")
        XCTAssertNil(m.problem)
        XCTAssertEqual(f.calls("delete"), [])

        let alone = LibraryModel(find: { nil }, old: { [] })
        let second = take("REC_2", "Second")
        alone.use([local, second])
        alone.show(.all)
        await alone.settle()
        alone.askTrashTakes = { asked = $0 }
        alone.askDelete(alone.rows(.all).map(\.clip))
        XCTAssertEqual(Set(asked?.map(\.id) ?? []), Set([local.id, second.id]), "Takes can be selected and trashed without Footage")
        XCTAssertNil(alone.problem)
        XCTAssertNil(alone.question)
    }

    /// Only the dialog's own button can say yes. AI programs and the rest of the app have no way to.
    func testOnlyTheDialogSaysYes() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        var said: [String] = [], flags: [String] = []
        for case let url as URL in try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)) where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            said += Array(repeating: url.lastPathComponent, count: text.ranges(of: "PersonConfirmed(").count)
            if text.contains("\"--confirmed\"") { flags.append(url.lastPathComponent) }
        }
        XCTAssertEqual(said, ["Confirming.swift"])
        XCTAssertEqual(flags.sorted(), ["Everywhere.swift", "FootageRoom.swift"], "The first is Delete Everywhere on a take, which has its own question")
    }

    // MARK: A card

    func testChoosingTakesOnACard() async throws {
        let f = FakeFootage.made(), m = await room(f)
        let takes = m.choosable("CARD01")
        XCTAssertEqual(takes.map(\.key), ["k1", "k2", "k3"], "Not the one that is safe")
        XCTAssertEqual(takes[0].plays?.path, "/v/1.LRF")
        m.decide(takes, delete: ["k2", "k3"])
        XCTAssertEqual(f.calls("card"), [])
        XCTAssertTrue(try XCTUnwrap(m.question).lines.contains { $0.contains("One was never copied") })
        XCTAssertTrue(try XCTUnwrap(m.question).lines.contains { $0.contains("One is also on this Mac") })
        m.question = nil
        XCTAssertEqual(f.calls("card"), [], "Not now: nothing is imported either")
        m.decide(takes, delete: ["k2"])
        try await yes(m)
        XCTAssertEqual(f.calls("card"), [["card", "--keep=k1", "--keep=k3", "--delete=k2", "--confirmed", "--json"]])
        await m.keepTakes(["k1"])
        XCTAssertEqual(f.calls("card").last, ["card", "--keep=k1", "--json"])
    }

    func testPluggingInACard() async throws {
        XCTAssertEqual(LibraryModel.plugged(try XCTUnwrap(URL(string: "freethecam://library?plugged=CARD01&plugged=My+Card%26Co"))), ["CARD01", "My Card&Co"])
        XCTAssertEqual(LibraryModel.plugged(try XCTUnwrap(URL(string: "freethecam://library"))), [])
        XCTAssertNil(LibraryModel.plugged(try XCTUnwrap(URL(string: "freethecam://delete?ids=a"))))
        XCTAssertNil(LibraryModel.plugged(try XCTUnwrap(URL(string: "https://library"))))

        let f = FakeFootage.made()
        f.answer("drives", FakeFootage.drives(importing: true))
        let m = LibraryModel(find: { f }, old: { [] })
        // While recording: nothing at all, and it isn't lost.
        XCTAssertFalse(m.arrive(["CARD01"], recording: true))
        XCTAssertFalse(m.arrive(["CARD01"], recording: true))
        XCTAssertNil(m.arrivalLine)
        XCTAssertNil(m.shown)
        XCTAssertEqual(f.calls, [])
        XCTAssertEqual(m.waiting, ["CARD01"])
        XCTAssertTrue(m.arrive(m.waiting, recording: false))
        XCTAssertEqual(m.waiting, [])
        XCTAssertEqual(m.arrivalLine, "CARD01 is plugged in.")
        await m.settle()
        XCTAssertEqual(m.arrivalLine, "CARD01: 2 new clips. Copying 1 of 2")
        // It goes on, and the count stays what it was.
        f.answer("drives", FakeFootage.drives(importing: true, last: "Describing 2 of 2").replacingOccurrences(of: #""status":"new""#, with: #""status":"safe""#))
        await m.checkNow()
        XCTAssertEqual(m.arrivalLine, "CARD01: 2 new clips. Describing 2 of 2")
        let lists = f.calls("clips").count
        f.answer("drives", FakeFootage.drives(importing: false, last: "Filed 2 clips."))
        await m.checkNow()
        await m.settle()
        XCTAssertEqual(f.calls("clips").count, lists + 1, "The new clips show when it is done")
        XCTAssertEqual(m.arrivalLine, "CARD01: 2 new clips. Filed 2 clips.")
        m.forgetArrival()
        XCTAssertNil(m.arrivalLine)
    }

    func testFootageAsksWhatToKeep() async throws {
        let f = FakeFootage.made()
        f.answer("drives", FakeFootage.drives(ask: true))
        let m = await room(f)
        XCTAssertNil(m.card, "Only for a card that was just plugged in")
        _ = m.arrive(["CARD01"], recording: false)
        await m.settle()
        XCTAssertEqual(m.card, "CARD01")
        XCTAssertEqual(m.arrivalLine, "CARD01: 2 new clips. Choose what to keep.")
        m.putOffTakes()
        m.reload()
        await m.settle()
        XCTAssertNil(m.card, "Not now holds")
        XCTAssertEqual(f.calls("card"), [])
    }

    func testTheDriveLineIsOnlyTrueThings() async throws {
        let f = FakeFootage.made(), m = await room(f)
        XCTAssertEqual(m.driveLine, .init(name: "Films", text: "Plugged in.", isIn: true))
        f.answer("drives", FakeFootage.drives())
        await m.checkNow()
        await m.settle()
        XCTAssertEqual(m.driveLine, .init(name: "Films", text: "Not plugged in. Plug it in to see its clips.", isIn: false))
        f.answer("drives", FakeFootage.drives(library: true))
        await m.checkNow()
        XCTAssertEqual(m.driveLine, .init(name: "Films", text: "Plugged in.", isIn: true))
        f.answer("drives", FakeFootage.drives())
        f.answer("clips", #"{"schema":"footage.clips/1","sections":[],"clips":[{"id":"a","name":"a.MP4","drive":"Films"},{"id":"b","name":"b.MP4","preview":"/p"}]}"#)
        m.reload()
        await m.settle()
        XCTAssertEqual(m.driveLine?.text, "Not plugged in. Plug it in to see its clips.")
    }

    func testDisconnectedDriveClearsMissingSectionWithoutRestoringHiddenPicks() async {
        let f = FakeFootage.made(), m = await room(f)
        m.pick("c", range: false)
        m.filter.section = "Talking"
        XCTAssertTrue(m.picked.isEmpty, "The filter hid the local B-roll clip")
        m.pick("a", range: false)
        XCTAssertEqual(m.picked, ["a"])
        f.answer("drives", FakeFootage.drives(cards: []))
        await m.checkNow()
        await m.settle()
        XCTAssertNil(m.filter.section, "Nothing that is here has that section")
        XCTAssertTrue(m.rows(.all).contains { $0.clip.id == "c" })
        XCTAssertTrue(m.picked.isEmpty, "Removing a filter must not silently reselect clips")
        XCTAssertTrue(m.pickedClips.isEmpty)
    }

    /// A drive that isn't plugged in shows itself, and nothing that is on it.
    func testADriveThatIsOutShowsItselfAndNotItsClips() async throws {
        let f = FakeFootage.made(), m = await room(f)
        XCTAssertEqual(m.apart(.all), [])
        m.pick("a", range: false)
        m.pick("c", range: false)
        XCTAssertEqual(m.picked, ["a", "c"])
        // Pulled out. The clips go before the list is read again, also those with a small copy here.
        f.answer("drives", FakeFootage.drives(cards: []))
        f.wait = 0.2
        await m.checkNow()
        XCTAssertEqual(m.rows(.broll).map(\.clip.id), ["c"])
        await m.settle()
        f.wait = 0
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["t", "c"])
        XCTAssertEqual(m.sections(.all).map { "\($0.name) \($0.count)" }, ["B-roll 1"])
        XCTAssertEqual(m.apart(.all), [.init(name: "CARD01", kind: "Camera card", count: nil), .init(name: "Films", kind: "Library drive", count: nil)])
        XCTAssertEqual(m.apart(.photos), [.init(name: "Films", kind: "Library drive", count: nil)])
        XCTAssertEqual(m.photos.map(\.id), ["p2"], "The one still on this Mac")
        XCTAssertEqual(LibraryPlace.allCases.map(m.count), [2, 1, 0, 1])
        XCTAssertEqual(m.picked, ["c"], "Nothing that can't be seen stays selected")
        m.query = "tomatoes"
        await m.settle()
        XCTAssertEqual(m.hits, [])
        m.query = ""
        m.openClip("a")
        XCTAssertNil(m.open, "Not even its small copy")
        XCTAssertEqual(m.problem, "Films isn't connected. Plug it in to open Harvest plan.")
        XCTAssertTrue(m.isOut(try XCTUnwrap(m.clip("a"))), "A video that uses it can still say what is missing")
        // Plugged in again.
        f.answer("drives", FakeFootage.drives(library: true))
        await m.checkNow()
        await m.settle()
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["t", "b", "a", "c", "k"])
        XCTAssertEqual(m.apart(.all), [])
        XCTAssertEqual(m.photos.count, 2)
    }

    func testAnArchiveIsNeverMixedInAndOpensOnItsOwn() async throws {
        let f = FakeFootage.archived(archive: true), m = await room(f)
        let vault = LibraryModel.Apart(name: "Vault", kind: "Archive", count: 1)
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["t", "b", "a", "c", "k"])
        XCTAssertEqual(LibraryPlace.allCases.map(m.count), [5, 2, 0, 2], "It isn't in the counts")
        XCTAssertEqual(m.sections(.all).map(\.name), ["B-roll", "Talking"], "Nor are its sections")
        for place in [LibraryPlace.all, .broll, .photos] { XCTAssertEqual(m.apart(place), [vault]) }
        m.query = "old harvest"
        await m.settle()
        XCTAssertFalse(m.hits.contains { $0.clip.id == "z" }, "Search outside doesn't look in it")
        m.openArchive("Vault")
        XCTAssertEqual(m.query, "")
        XCTAssertEqual(m.rows(.all).map(\.clip.id), ["z"])
        XCTAssertEqual(m.total(.all), 1)
        XCTAssertEqual(m.photos.map(\.id), ["p3"])
        XCTAssertEqual(m.apart(.all), [])
        XCTAssertEqual(LibraryPlace.allCases.map(m.count), [5, 2, 0, 2], "The sidebar doesn't change")
        m.openClip("z")
        XCTAssertEqual(m.open, "z")
        XCTAssertTrue(m.back())
        XCTAssertTrue(m.back(), "Esc leaves the archive")
        XCTAssertNil(m.inside)
        XCTAssertEqual(m.rows(.all).count, 5)
        // Pulled out while it is open.
        m.openArchive("Vault")
        m.openClip("z")
        f.answer("drives", FakeFootage.drives(library: true).replacingOccurrences(of: #""archive":"Films""#, with: #""archive":"Vault""#))
        await m.checkNow()
        XCTAssertNil(m.inside)
        XCTAssertNil(m.open)
        XCTAssertEqual(m.rows(.all).count, 5)
        XCTAssertEqual(m.apart(.all), [.init(name: "Vault", kind: "Archive", count: nil)])
        m.openArchive("Vault")
        XCTAssertNil(m.inside, "It can't be opened")
        await m.settle()
        // Going to another room leaves it.
        let n = await room(.archived(archive: true))
        n.openArchive("Vault")
        n.show(.broll)
        XCTAssertNil(n.inside)
        XCTAssertEqual(n.rows(.broll).map(\.clip.id), ["b", "c"])
    }

    func testWordsBecomeLines() {
        func w(_ t: String, _ s: Double) -> Word { Word(text: t, start: s, end: s + 0.2) }
        let lines = LibraryModel.lines([w("So", 0), w("here", 0.3), w("we", 0.6), w("go.", 0.9), w("Next", 1.2), w("one", 4)])
        XCTAssertEqual(lines.map(\.text), ["So here we go.", "Next", "one"])
        XCTAssertEqual(lines[0].end, 1.1, accuracy: 0.001)
        XCTAssertEqual(LibraryModel.lines([]), [])
    }

    func testAClipWithNoTitle() {
        var c = LibraryClip(id: "x")
        (c.name, c.camera, c.filmed) = ("DJI_0042.MP4", "Cam", Date(timeIntervalSince1970: 1_770_000_000))
        XCTAssertTrue(c.label.hasPrefix("Cam clip, "), c.label)
        c.name = "sunset over town.mp4"
        XCTAssertEqual(c.label, "sunset over town")
        c.title = "Sunset"
        XCTAssertEqual(c.label, "Sunset")
    }

    // MARK: Going around

    func testKeysNeverDelete() async throws {
        let f = FakeFootage.made(), m = await room(f)
        m.openClip("k", at: 2)
        XCTAssertEqual(m.open, "k")
        XCTAssertTrue(m.player.player.isMuted)
        XCTAssertTrue(m.key(51, ""))
        XCTAssertNotNil(m.question, "It asks")
        for (code, letter) in [(36, "\r"), (49, " "), (51, ""), (76, "")] { XCTAssertFalse(m.key(UInt16(code), letter)) }
        XCTAssertNotNil(m.question)
        XCTAssertEqual(f.calls("delete"), [])
        XCTAssertTrue(m.key(53, ""))
        XCTAssertNil(m.question)
        XCTAssertEqual(m.open, "k")
        XCTAssertTrue(m.key(123, ""))
        XCTAssertEqual(m.open, "c", "The clip before it in the grid")
        XCTAssertTrue(m.key(53, ""))
        XCTAssertNil(m.open)
        XCTAssertNil(m.player.file)
        // On a card, K keeps, D marks for deleting, and each goes on to the next.
        m.openCard("CARD01")
        XCTAssertTrue(m.key(40, "k"))
        XCTAssertTrue(m.key(2, "d"))
        XCTAssertEqual(m.choices, ["k1": true, "k2": false])
        XCTAssertEqual(m.choosing, "k3")
        XCTAssertEqual(f.calls("card"), [])
    }

    /// A clip opens where the words were said, and plays its preview when its file is gone.
    func testPlaysFromTheMomentAndFromThePreview() async throws {
        let video = try await Self.movie(dir.appendingPathComponent("p.mov"), seconds: 4, shade: 120)
        let f = FakeFootage()
        f.answer("clips", """
            {"schema":"footage.clips/1","sections":[],"clips":[{"id":"a","name":"a.MP4","duration":4,"file":"/nothing/a.mp4","preview":"\(video.path)"},{"id":"b","name":"b.MP4","duration":4,"preview":"\(video.path)"},{"id":"c","name":"c.MP4","drive":"Films"}]}
            """)
        f.answer("transcript", #"{"transcripts":{"b":[{"start":0,"end":2,"text":"one"},{"start":2,"end":4,"text":"two"}]}}"#)
        let m = await room(f)
        m.query = "two"
        await m.settle()
        let hit = try XCTUnwrap(m.rows(.all).first)
        m.openClip(hit.clip.id, at: hit.moment?.start)
        for _ in 0..<100 where m.player.player.currentTime().seconds < 2.05 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertGreaterThan(m.player.player.currentTime().seconds, 1.9)
        XCTAssertTrue(m.player.playing)
        m.query = ""
        m.openClip("a")
        for _ in 0..<100 where m.player.file != video { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(m.player.file, video, "Its drive went away")
        m.openClip("c")
        XCTAssertNil(m.player.file)
        m.leave()
        XCTAssertNil(m.shown)
        XCTAssertFalse(m.player.playing)
    }

    func testContinuedTakeShowsAndPlaysItsWholeRecording() async throws {
        let movie = try await Self.movie(dir.appendingPathComponent("REC_1.mov"), seconds: 2, shade: 80)
        let part = try await Self.movie(dir.appendingPathComponent("REC_2.mov"), seconds: 3, shade: 160)
        let f = FakeFootage.made()
        f.answer("clips", """
            {"schema":"footage.clips/1","sections":[],"clips":[
            {"id":"t","name":"REC_1.mov","take":"REC_1","where":"recorder","file":"\(movie.path)","duration":2,"title":"My take"},
            {"id":"c","name":"c.MP4","duration":4,"file":"/c.mp4"}]}
            """)
        let m = await room(f)
        m.use([await TakeLibrary.item(movie)])
        XCTAssertEqual(m.rows(.all).first { $0.clip.id == "t" }?.clip.length ?? 0, 2, accuracy: 0.05)
        try Edit(more: [.init(file: part.lastPathComponent, length: 3)]).save(for: movie)
        let combined = await TakeLibrary.item(movie)
        m.use([combined])
        m.sort = .longest
        XCTAssertEqual(m.rows(.all).first?.clip.id, "t")
        XCTAssertEqual(m.rows(.all).first?.clip.length ?? 0, 5, accuracy: 0.05)
        XCTAssertEqual(m.rows(.all, asSources: true).first?.clip.id, "c")
        XCTAssertEqual(m.rows(.all, asSources: true).first { $0.clip.id == "t" }?.clip.length, 2)

        m.openClip("t", at: 4, play: false)
        for _ in 0..<100 where m.player.loading { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNil(m.player.problem)
        let item = try XCTUnwrap(m.player.player.currentItem)
        let duration = try await item.asset.load(.duration).seconds
        XCTAssertEqual(duration, 5, accuracy: 0.05)
        XCTAssertEqual(m.player.length, 5, accuracy: 0.05)
        XCTAssertEqual(m.player.time, 4, accuracy: 0.05)
        m.closeClip()

        let alone = await room(nil)
        alone.use([combined])
        XCTAssertEqual(alone.rows(.all).first?.clip.length ?? 0, 5, accuracy: 0.05)
        alone.openClip(combined.id, play: false)
        for _ in 0..<100 where alone.player.loading { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(alone.player.length, 5, accuracy: 0.05)
        alone.closeClip()

        m.openClip("t", play: false)
        m.closeClip()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(m.player.player.currentItem, "Opening a take can be cancelled")
        XCTAssertFalse(m.player.loading)
    }

    static func movie(_ url: URL, seconds: Int, shade: UInt8) async throws -> URL {
        let writer = try AVAssetWriter(url: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let to = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
        let b = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(b, [])
        memset(CVPixelBufferGetBaseAddress(b), Int32(shade), CVPixelBufferGetDataSize(b))
        CVPixelBufferUnlockBaseAddress(b, [])
        for i in 0..<seconds * 10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            to.append(b, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
        await writer.finishWriting()
        return url
    }

    func testTheAppAnswersToTheLink() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let plist = try XCTUnwrap(NSDictionary(contentsOf: root.appendingPathComponent("scripts/Info.plist")))
        let types = try XCTUnwrap(plist["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }, ["freethecam"])
    }

    func testEveryRoomHasItsHelp() {
        for p in LibraryPlace.allCases { XCTAssertNotNil(HelpCatalog.section(of: p.help), p.label) }
    }

    // MARK: The sidebar

    /// Every room of the Library has a row, and is left by whatever else is opened.
    func testTheSidebarsRooms() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, was = model.footageRoom, m = LibraryModel(find: { FakeFootage.made() }, old: { [] })
        model.footageRoom = m
        defer { model.closeEditor(); model.room = .record; model.footageRoom = was }
        XCTAssertEqual(AppRoom.allCases.compactMap(\.place), LibraryPlace.allCases)
        let entries = HelpCatalog.sections.flatMap(\.entries).map(\.name)
        XCTAssertTrue(AppRoom.allCases.allSatisfy { entries.contains($0.help.entry) })

        for room in AppRoom.allCases where room.place != nil {
            model.go(room)
            XCTAssertEqual(model.room, room)
            XCTAssertEqual(m.shown, room.place)
            XCTAssertFalse(model.recording, "The recorder is not on screen, so its keys do nothing")
            XCTAssertFalse(model.showTakes)
        }
        await m.settle()

        // The row of the room you are in goes back from a clip.
        model.go(.all)
        m.openClip("a", at: nil)
        model.go(.all)
        XCTAssertNil(m.open)

        model.go(.record)
        XCTAssertNil(m.shown)
        XCTAssertTrue(model.recording)
        model.go(.broll)
        model.go(.cutting)
        XCTAssertNil(m.shown)
        XCTAssertTrue(model.showTakes)

        // An import starts with this: what is copied in shows up in the Cutting room.
        model.go(.all)
        model.showTakes = true
        XCTAssertEqual(model.room, .cutting)
        XCTAssertNil(m.shown)
        model.go(.all)

        // A take opens in the editor.
        _ = try await DrawnTakes.make(dir, 1, title: "A take", wide: false, seconds: 1)
        model.library.use(dir)
        defer { UserDefaults.standard.removeObject(forKey: "recordingsFolder") }
        for _ in 0..<200 where model.library.shown.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        model.openEditor(try XCTUnwrap(model.library.shown.first))
        XCTAssertNil(m.shown)
        XCTAssertEqual(model.room, .cutting)
        model.go(.finished)
        XCTAssertNil(model.edit)
        XCTAssertEqual(m.shown, .finished)
    }

    func testTheCameraRestsInTheLibrary() {
        let model = AppModel.shared, was = model.footageRoom
        defer { model.room = .record; model.footageRoom = was }
        model.footageRoom = LibraryModel(find: { nil }, old: { [] })
        model.go(.record)
        XCTAssertFalse(model.cameraUnseen)
        model.room = .home
        XCTAssertFalse(model.cameraUnseen, "Home shows a live device check")
        model.engine(didUpdateAudioLevel: -12, rmsDB: -20)
        XCTAssertEqual(model.meter.peak, -12)
        model.meter.update(peak: -100, rms: -100)
        // Content rooms generally disappear when there is nothing in them.
        for room in AppRoom.allCases where !room.films && room != .home && room.content == nil {
            model.go(room)
            XCTAssertTrue(model.cameraUnseen)
        }
        XCTAssertTrue(AppModel.shouldRest(editing: true, hidden: false, following: false, idle: 0))
    }

    func testWithoutFootageTwoRooms() async {
        let m = LibraryModel(find: { nil }, old: { [] })
        m.show(.all)
        await m.settle()
        XCTAssertEqual(LibraryPlace.allCases.filter(m.has), [.all, .finished])
    }

    // MARK: The AI that describes footage (ARI-653)

    private static func ai(_ words: String = "Standard words", describe: Bool = true, model: String = "haiku") -> String {
        #"{"schema":"footage.ai/1","transcribe":true,"describe":\#(describe),"model":"\#(model)","instructions":"\#(words)","standard":"Standard words","always":"Reply with JSON","models":["haiku","opus"],"ready":{"transcribe":false,"describe":true}}"#
    }

    func testTheAISettingsAreReadAndSentToFootage() async {
        let f = FakeFootage()
        f.answer("ai") { a in
            Self.ai(a.first { $0.hasPrefix("--instructions=") }.map { String($0.dropFirst(15)) } ?? "Standard words", describe: !a.contains("--describe=off"))
        }
        let m = FootageAIModel(find: { f }, pause: .milliseconds(20))
        m.load()
        await m.settle()
        XCTAssertEqual(f.calls, [["ai", "--json"]])
        XCTAssertEqual(m.draft, "Standard words")
        XCTAssertFalse(m.isEdited)
        XCTAssertEqual(m.now?.canTranscribe, false)
        m.set(.init(describes: false))
        XCTAssertEqual(m.now?.describes, false, "Shown at once")
        await m.settle()
        XCTAssertEqual(f.calls.last, ["ai", "--describe=off", "--json"])
        // Only the last of what is typed is sent, and the space at the end stays in the box.
        m.type("-- In")
        m.type("-- In French ")
        try? await Task.sleep(for: .milliseconds(200))
        await m.settle()
        XCTAssertEqual(f.calls.filter { $0.contains { $0.hasPrefix("--instructions") } }, [["ai", "--instructions=-- In French", "--json"]])
        XCTAssertEqual(m.draft, "-- In French ")
        XCTAssertTrue(m.isEdited)
        m.reset()
        await m.settle()
        XCTAssertEqual(m.draft, "Standard words")
        XCTAssertFalse(m.isEdited)
    }

    func testAnEmptiedBoxStaysEmptyUntilThePageIsOpenedAgain() async {
        let f = FakeFootage()
        f.answer("ai", Self.ai())
        let m = FootageAIModel(find: { f })
        m.load()
        await m.settle()
        m.type(" ")
        m.save()
        await m.settle()
        XCTAssertEqual(f.calls.last, ["ai", "--instructions=", "--json"])
        XCTAssertEqual(m.draft, " ")
        m.load()
        await m.settle()
        XCTAssertEqual(m.draft, "Standard words")
    }

    func testARefusedAIChangeGoesBackAndKeepsWhatWasTyped() async {
        let f = FakeFootage()
        f.answer("ai") { a in
            if a.count > 2 { throw FootageTrouble.said("No room on the disk.") }
            return Self.ai()
        }
        let m = FootageAIModel(find: { f })
        m.load()
        await m.settle()
        m.set(.init(describes: false, model: "opus"))
        await m.settle()
        XCTAssertEqual(m.now?.describes, true)
        XCTAssertEqual(m.now?.model, "haiku")
        XCTAssertEqual(m.trouble, .said("No room on the disk."))
        m.type("Mine")
        m.save()
        await m.settle()
        XCTAssertEqual(m.draft, "Mine")
        f.answer("ai", Self.ai("Mine"))
        m.save()
        await m.settle()
        XCTAssertEqual(f.calls.last, ["ai", "--instructions=Mine", "--json"])
        XCTAssertNil(m.trouble)
    }

    func testNoFootageOrAnOlderOneSaysSo() async {
        let none = FootageAIModel(find: { nil })
        none.load()
        await none.settle()
        XCTAssertEqual(none.trouble, .absent)
        let old = FootageAIModel(find: { FakeFootage() })
        old.load()
        await old.settle()
        XCTAssertEqual(old.trouble, .old)
        XCTAssertNil(old.now)
    }

    func testClipsAreDescribedAgainOneAtATime() async {
        let f = FakeFootage.made(), m = await room(f)
        f.answer("describe", #"{"notes":{}}"#)
        await m.describe(["a", "b"])
        await m.settle()
        XCTAssertEqual(f.calls("describe"), [["describe", "a", "--json"], ["describe", "b", "--json"]])
        XCTAssertEqual(m.told, "2 clips described again")
        XCTAssertTrue(m.writing.isEmpty)
        f.answer("describe") { _ in throw FootageTrouble.said("Claude gave no answer, so nothing was changed.") }
        await m.describe(["a", "b"])
        XCTAssertEqual(f.calls("describe").count, 3, "It stops at the first that fails")
        XCTAssertEqual(m.problem, "Harvest plan wasn't described again. Claude gave no answer, so nothing was changed. 1 more was not tried.")
        XCTAssertTrue(m.writing.isEmpty)
    }

    func testEditFromTheMenuOpensTheClipWithTheCursorInItsTitle() async {
        let m = await room(FakeFootage.made())
        m.openToEdit("a")
        XCTAssertEqual(m.open, "a")
        XCTAssertTrue(m.wantsTitle)
    }

    // MARK: Pictures, when RECORDER_SHOTS names a folder

    func testLibraryShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("no RECORDER_SHOTS") }
        _ = NSApplication.shared
        Look.shared.pick(.dusk)
        var pictures: [String: String] = [:]
        for (i, id) in ["a", "b", "c", "k", "p"].enumerated() {
            let c = try XCTUnwrap(CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            let colors = [CGColor(srgbRed: 0.95, green: 0.8 - Double(i) * 0.15, blue: 0.3, alpha: 1), CGColor(srgbRed: 0.2, green: 0.3, blue: 0.3 + Double(i) * 0.12, alpha: 1)]
            c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: 640, y: 360), options: [])
            let url = dir.appendingPathComponent("\(id).png")
            try NSBitmapImageRep(cgImage: XCTUnwrap(c.makeImage())).representation(using: .png, properties: [:])?.write(to: url)
            pictures[id] = url.path
        }
        let media = dir.appendingPathComponent("P.ftc/media"), reel = dir.appendingPathComponent("P.ftc/exports/REC_1_reel_v1 - Short")
        for d in [media, reel] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        _ = try await Self.movie(reel.appendingPathComponent("short.mov"), seconds: 2, shade: 90)
        try Data("Hello".utf8).write(to: reel.appendingPathComponent("caption.md"))
        let film = try await Self.movie(dir.appendingPathComponent("film.mov"), seconds: 8, shade: 150).path
        let f = FakeFootage.made(pictures, film: film), model = AppModel.shared
        f.answer("photos", "{\"photos\":[" + (0..<9).map { "{\"id\":\"p\($0)\",\"name\":\"P\($0).JPG\",\"captured_at\":\"2026-03-0\(9 - $0 / 5)T09:00:00\",\"where\":\"\($0 == 0 ? "mac" : "library")\",\"thumbnail\":\"\(pictures["p"]!)\"}" }.joined(separator: ",") + "]}")
        func made(_ f: FakeFootage?) async -> LibraryModel {
            let m = LibraryModel(find: { f }, old: { [] })
            m.use([take("REC_1", "My take", project: media)])
            m.show(.all)
            await m.settle()
            return m
        }
        let was = model.footageRoom
        defer { model.room = .record; model.footageRoom = was }
        /// The whole window, in both sizes. It never goes on screen.
        func shot(_ name: String, _ m: LibraryModel, in room: AppRoom? = nil) async throws {
            model.footageRoom = m
            model.room = try XCTUnwrap(room ?? m.shown.flatMap { AppRoom(rawValue: $0.rawValue) })
            for size in [CGSize(width: 1440, height: 900), Fit.smallest] {
                let host = NSHostingView(rootView: MainView(model: model, prompter: model.prompter).environment(\.fit, Fit.of(size)).frame(width: size.width, height: size.height).ignoresSafeArea().preferredColorScheme(.dark))
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(1))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("library-\(name)-\(Int(size.width)).png"))
                XCTAssertFalse(window.isVisible)
                window.close()
            }
        }
        var m = await made(f)
        try await shot("all", m)
        m.query = "tomatoes"
        await m.settle()
        try await shot("search", m)
        m.query = ""
        m.openClip("a", at: 5)
        try await shot("clip", m)
        m.closeClip()
        m.pick("a", range: false)
        m.pick("b", range: false)
        try await shot("selected-for-export", m)
        m.askDelete([try XCTUnwrap(m.clip("k"))])
        try await shot("delete", m)
        m.question = nil
        m.showsDrives = true
        try await shot("drives", m)
        m.showsDrives = false
        for (name, archive) in [("archive", true), ("archive-out", false)] {
            let a = await made(.archived(pictures, library: archive, archive: archive, film: film))
            try await shot(name, a)
            a.openArchive("Vault")
            if archive { try await shot("archive-open", a) }
        }
        m.show(.broll)
        try await shot("broll", m)
        m.show(.finished)
        try await shot("finished", m)
        m.watch(m.finished.first)
        try await shot("watching", m)
        m.show(.photos)
        try await shot("photos", m)
        m.showPhoto("p3")
        try await shot("photo", m)
        f.answer("drives", FakeFootage.drives(ask: true))
        m = await made(f)
        _ = m.arrive(["CARD01"], recording: false)
        await m.settle()
        m.choices["k2"] = false
        try await shot("card", m)
        m.putOffTakes()
        try await shot("arrival", m)
        try await shot("arrival-record", m, in: .record)
        try await shot("arrival-cutting", m, in: .cutting)
        m = await made(nil)
        try await shot("no-footage", m)
        m.pick(try XCTUnwrap(m.rows(.all).first?.clip.id), range: false)
        try await shot("selected-take-no-footage", m)
        m.show(.photos)
        try await shot("no-footage-photos", m)
    }
}
