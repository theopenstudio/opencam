@testable import Agents
@testable import Document
@testable import Interop
@testable import Recorder
import SwiftUI
import XCTest

/// Saving a version of a film, going from one to another, and never losing anything on the way.
final class FilmVersionTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("versions-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? fm.removeItem(at: root) }

    /// A take in a project, or in an ordinary folder from before projects. The movie is never opened.
    private func movie(_ name: String = "REC_1", in project: String? = "Trip") throws -> URL {
        let folder = project.map { Package.url($0, in: root) }
        if let folder { try Package.create(folder) }
        let media = folder?.appendingPathComponent("media") ?? root.appendingPathComponent("2026-12-06")
        try fm.createDirectory(at: media, withIntermediateDirectories: true)
        let url = media.appendingPathComponent(name + ".mov")
        try Data("video".utf8).write(to: url)
        return url
    }

    private func caption(_ words: String) -> Layer {
        var l = Layer(.caption, start: 1, end: 2, by: "me", id: words)
        l.words = words
        return l
    }

    /// With something of every kind in it.
    private func full() -> Edit {
        var t = Timeline()
        t.cuts = [.init(start: 1, end: 2, why: "Cut")]
        t.splits = [3]
        t.stars = [5]
        t.volume = 0.8
        t.notes = [Note("Show the map", start: 1, end: 2, x: 0.1, y: 0.1, width: 0.3, height: 0.1)]
        t.generalNotes = "Fast."
        t.layers = [caption("one")]
        t.grade = Grade()
        t.grade?.exposure = 0.3
        t.flipped = true
        return Edit(title: "First name", timeline: t, more: [.init(file: "REC_2.mov", length: 4)])
    }

    private func back(_ movie: URL) throws -> Edit { try Edit.load(for: movie) }

    func testRoundTrip() throws {
        for movie in [try movie(), try movie(in: nil)] {
            XCTAssertEqual(try FilmVersions.load(for: movie), FilmVersions(), "None yet, and looking makes no file")
            XCTAssertFalse(fm.fileExists(atPath: FilmVersions.folder(for: movie).path))
            try full().save(for: movie)
            let one = try back(movie)
            let first = try FilmVersions.save(one, for: movie)
            XCTAssertEqual(first.name, "Version 1")
            XCTAssertEqual(first.files, ["REC_2.mov"])

            // Everything is changed, and the layers are gone.
            var two = one
            two.step("Big change")
            two.title = "Second name"
            two.timeline?.cuts = []
            two.timeline?.notes = nil
            two.timeline?.generalNotes = "Slow."
            two.timeline?.layers = []
            two.timeline?.grade = nil
            two.more = nil
            try two.save(for: movie)
            let second = try FilmVersions.save(try back(movie), name: "  Short\none ", for: movie)
            XCTAssertEqual(second.name, "Short one")
            XCTAssertEqual(try FilmVersions.load(for: movie).current, second.id)
            XCTAssertEqual(try FilmVersions.load(for: movie).nextName, "Version 3")

            // Back to the first: all of it, but the take keeps the name it has now.
            XCTAssertNil(try FilmVersions.open(first.id, now: back(movie), for: movie), "It was saved already")
            var now = try back(movie)
            XCTAssertEqual(now.title, "Second name")
            XCTAssertEqual(now.timeline, one.timeline)
            XCTAssertEqual(now.more, one.more)
            XCTAssertEqual(LayersFile.read(for: movie)?.layers.map(\.words), ["one"])
            XCTAssertEqual(try FilmVersions.load(for: movie).current, first.id)

            // Changed and not saved: kept by itself before the other one opens.
            now.step("Star")
            now.timeline?.stars = [5, 6]
            try now.save(for: movie)
            let kept = try XCTUnwrap(FilmVersions.open(second.id, now: back(movie), for: movie))
            XCTAssertEqual(kept.name, "Autosave before switching")
            XCTAssertEqual(try back(movie).timeline?.layers, [], "The first one's layers don't come back")
            XCTAssertEqual(try back(movie).timeline?.generalNotes, "Slow.")
            XCTAssertEqual(try back(movie).history?.past.map(\.name), ["Big change"], "Its own undo steps")
            try FilmVersions.open(kept.id, now: back(movie), for: movie)
            XCTAssertEqual(try back(movie).timeline?.stars, [5, 6])
            XCTAssertEqual(try FilmVersions.load(for: movie).versions.map(\.name), ["Version 1", "Short one", "Autosave before switching"])
            XCTAssertEqual(try FilmVersions.load(for: movie).nextName, "Version 3", "One the app saved doesn't count")

            try FilmVersions.rename(first.id, to: "Long one", for: movie)
            try FilmVersions.rename(first.id, to: "  ", for: movie)
            XCTAssertEqual(try FilmVersions.load(for: movie).versions.map(\.name), ["Long one", "Short one", "Autosave before switching"])

            // Deleting one leaves the film and the others, and its file is thrown away, not erased.
            let film = try back(movie)
            var trashed: [URL] = []
            try FilmVersions.delete(kept.id, for: movie) { trashed.append($0) }
            XCTAssertEqual(trashed, [FilmVersions.url(of: kept.id, for: movie)])
            XCTAssertEqual(try FilmVersions.load(for: movie).versions.map(\.id), [first.id, second.id])
            XCTAssertNil(try FilmVersions.load(for: movie).current)
            XCTAssertEqual(try back(movie), film)
            XCTAssertThrowsError(try FilmVersions.open(kept.id, now: film, for: movie))
            XCTAssertNotNil(try FilmVersions.open(first.id, now: film, for: movie), "What is open is in no version any more, so it's kept")
            XCTAssertEqual(try String(contentsOf: movie, encoding: .utf8), "video")
        }
    }

    /// Nothing is put in place of what can't be read.
    func testDamage() throws {
        let movie = try movie()
        try full().save(for: movie)
        let film = try back(movie), one = try FilmVersions.save(film, for: movie)
        var other = film
        other.timeline?.stars = [9]
        try other.save(for: movie)
        try Data("{".utf8).write(to: FilmVersions.url(of: one.id, for: movie))
        XCTAssertThrowsError(try FilmVersions.open(one.id, now: other, for: movie))
        XCTAssertEqual(try back(movie).timeline?.stars, [9])
        XCTAssertEqual(try FilmVersions.load(for: movie).versions.count, 1)

        for text in ["{", #"{"schema":"freethecam.versions/2","versions":[]}"#] {
            try Data(text.utf8).write(to: FilmVersions.list(for: movie))
            XCTAssertThrowsError(try FilmVersions.load(for: movie))
            XCTAssertThrowsError(try FilmVersions.save(film, for: movie))
            XCTAssertEqual(try String(contentsOf: FilmVersions.list(for: movie), encoding: .utf8), text)
        }
        XCTAssertFalse(fm.fileExists(atPath: FilmVersions.url(of: UUID(), for: movie).path))
    }

    /// A part only a version plays stays when unused parts are cleaned up, and versions go where the take goes.
    func testWithTheTake() async throws {
        let host = try movie(), part = try movie("REC_2")
        try Edit(partOf: "REC_1").save(for: part)
        try full().save(for: host)
        try FilmVersions.save(back(host), for: host)
        var now = try back(host)
        now.more = nil
        now.timeline = Timeline()
        try now.save(for: host)
        func scan() async -> [TakeItem] { await TakeLibrary.scan(root).0 }
        var all = await scan()
        XCTAssertEqual(all.first { $0.name == "REC_1" }?.versions, 1)
        XCTAssertEqual(all.first { $0.name == "REC_1" }?.needs, ["REC_2.mov"])
        XCTAssertEqual(TakeLibrary.unused(in: ["REC_1"], of: all), [])

        let folder = FilmVersions.folder(for: host)
        XCTAssertTrue(try TakeLibrary.files(of: host).map(\.lastPathComponent).contains("REC_1.versions"), "So it moves and goes to the Trash with the take")
        XCTAssertFalse(try TakeLibrary.files(of: part).map(\.lastPathComponent).contains("REC_1.versions"))

        // Versions that can't be read: nothing may be thrown away.
        let list = try Data(contentsOf: FilmVersions.list(for: host))
        try Data("{".utf8).write(to: FilmVersions.list(for: host))
        all = await scan()
        XCTAssertNil(all.first { $0.name == "REC_1" }?.needs)
        XCTAssertEqual(TakeLibrary.unused(in: ["REC_1"], of: all), [])
        try list.write(to: FilmVersions.list(for: host))
        try fm.removeItem(at: folder)
        all = await scan()
        XCTAssertEqual(TakeLibrary.unused(in: ["REC_1"], of: all).map(\.name), ["REC_2"], "With no version, nothing needs it")
        XCTAssertEqual([0, 1, 3].map(FilmVersions.label), ["0 versions", "1 version", "3 versions"])
    }

    @MainActor
    private func ready(_ e: EditorModel?) async throws -> EditorModel {
        let e = try XCTUnwrap(e)
        for _ in 0..<200 where !e.ready { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(e.ready)
        return e
    }

    /// The same in the editor: save, change, go back, and what Claude's tools do.
    @MainActor
    func testInTheEditor() async throws {
        _ = NSApplication.shared
        let model = AppModel.shared, url = try await DrawnTakes.make(root, 1, title: "The film", wide: true), item = await TakeLibrary.item(url)
        defer { model.closeEditor() }
        model.use(EditorModel(item))
        var e = try await ready(model.edit)
        e.change("Star") { $0.stars = [1] }
        e.typeGeneral("Typed just now")
        let first = try model.saveVersion(item)
        XCTAssertFalse(e.versionChanged)
        XCTAssertEqual(e.versions.versions.map(\.name), ["Version 1"])
        XCTAssertEqual(try FilmVersions.edit(first.id, for: url).timeline?.generalNotes, "Typed just now", "Also what was still being typed")

        e.change("Cut") { $0.cuts = [.init(start: 2, end: 3, why: "Cut")] }
        e.change("Stars") { $0.stars = [1, 4] }
        XCTAssertTrue(e.versionChanged)
        let original = try Data(contentsOf: url)
        let working = try model.versionSnapshot(item)
        let saved = try FilmVersions.edit(first.id, for: url)
        let left = try await VersionFrame.read(url, working, at: 1)
        let right = try await VersionFrame.read(url, saved, at: 1)
        XCTAssertEqual(right.length - left.length, 1, accuracy: 0.1)
        XCTAssertEqual(try Data(contentsOf: url), original)
        // The editor can finish indexing joins while the two frames render.
        var afterPreview = try back(url)
        afterPreview.finds = working.finds
        XCTAssertEqual(afterPreview, working)
        e.seek(1.5)
        let kept = try model.openVersion(first.id, of: item)
        XCTAssertEqual(kept?.name, FilmVersions.beforeSwitching)
        XCTAssertFalse(model.edit === e, "Opened again")
        XCTAssertTrue(e.closed)
        e.change("Late") { $0.stars = [7] }
        XCTAssertEqual(try back(url).timeline?.stars, [1], "What ends late in the old one can't save over the new one")
        e = try await ready(model.edit)
        XCTAssertEqual(e.timeline.stars, [1])
        XCTAssertEqual(e.timeline.cuts, [])
        XCTAssertEqual(e.head.time, 1.5, accuracy: 0.2)
        XCTAssertEqual(e.versions.versions.count, 2)
        XCTAssertEqual(e.versions.current, first.id)
        XCTAssertFalse(e.versionChanged)
        XCTAssertEqual(e.undoName, "General Notes", "Its own undo steps")

        _ = try model.openVersion(XCTUnwrap(kept).id, of: item)
        e = try await ready(model.edit)
        XCTAssertEqual(e.timeline.stars, [1, 4])
        XCTAssertEqual(e.timeline.cuts.count, 1)
        XCTAssertEqual(e.versions.versions.count, 2, "Nothing had changed, so nothing more was saved")

        // While a note is typed, its words are in no version yet.
        e.change("Note") { $0.notes = [Note("Map", start: 1, end: 2, x: 0.1, y: 0.1, width: 0.3, height: 0.1)] }
        e.editNote(try XCTUnwrap(e.timeline.notes?.first?.id))
        model.askToSaveVersion()
        XCTAssertNil(model.versionAsk)
        XCTAssertThrowsError(try model.openVersion(first.id, of: item))
        e.cancelNote()
        model.askToSaveVersion()
        XCTAssertEqual(model.versionAsk, .save)
        model.versionAsk = nil
        try model.renameVersion(first.id, of: item, to: "Short")
        XCTAssertEqual(e.versions.versions.first?.name, "Short")

        // Closed: the same, straight from the file.
        model.closeEditor()
        XCTAssertNotNil(try model.openVersion(first.id, of: item), "The note is kept")
        XCTAssertNil(try model.openVersion(first.id, of: item))
        XCTAssertEqual(try back(url).timeline?.stars, [1])
        let off = await model.answer(.init(from: "Claude", what: .saveVersion, until: Date(), take: "x"), mayRecord: false, mayCut: false)
        XCTAssertFalse(off.ok)
        XCTAssertTrue(off.message.contains("Let agents edit directly"))
    }

    /// What an AI program sees. Only the app changes a take.
    func testTools() async throws {
        let movie = try movie(), takes = root!, notes = root.appendingPathComponent("Notes.d/in"), id = AgentLibrary.id(movie)
        try full().save(for: movie)
        let one = try FilmVersions.save(back(movie), name: "Reel", for: movie)
        func call(_ tool: String, _ given: [String: Any], mayCut: Bool = true) async throws -> (text: String, wrong: Bool) {
            let s = AgentServer(library: { AgentLibrary(root: takes) }, folder: notes, mayCut: { mayCut }, patience: 0)
            let line = String(decoding: try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": given]]), as: UTF8.self)
            let answer = await s.answer(line)
            let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(answer).utf8)) as? [String: Any]), result = try XCTUnwrap(all["result"] as? [String: Any])
            return (try XCTUnwrap((result["content"] as? [[String: Any]])?.first?["text"] as? String), result["isError"] as? Bool ?? false)
        }
        let list = try await call("list_versions", ["take": id])
        XCTAssertTrue(!list.wrong && list.text.contains(one.id.uuidString) && list.text.contains("Reel") && list.text.contains(#""current" : true"#), list.text)
        for (tool, given) in [("save_version", ["take": id]), ("switch_version", ["take": id, "version": one.id.uuidString])] {
            let off = try await call(tool, given, mayCut: false), closed = try await call(tool, given)
            XCTAssertTrue(off.wrong && off.text.contains("Let agents edit directly"), off.text)
            XCTAssertTrue(closed.wrong && closed.text.contains("isn't open"), closed.text)
        }
        let none = try await call("switch_version", ["take": id, "version": UUID().uuidString])
        XCTAssertTrue(none.wrong && none.text.contains("list_versions"), none.text)
    }

    /// Pictures of what changed, when asked for.
    @MainActor
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["RECORDER_SHOTS"] else { throw XCTSkip("Only when pictures are asked for") }
        _ = NSApplication.shared
        let model = AppModel.shared, url = try await DrawnTakes.make(root, 1, title: "The wrong first camera", wide: true), item = await TakeLibrary.item(url)
        defer { model.closeEditor() }
        for name in [nil, "Short for LinkedIn", nil] as [String?] { try FilmVersions.save(back(url), name: name, for: url) }
        model.use(EditorModel(item))
        let e = try await ready(model.edit)
        func shot(_ view: some View, _ size: CGSize, _ name: String) async throws {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Color(white: 0.25)).preferredColorScheme(.dark).environment(\.fit, Fit.of(size)))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            try await Task.sleep(for: .seconds(1))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("versions-\(name).png"))
        }
        for width in [1200.0, 900, 640, 520] { try await shot(EditorHeader(model: model, edit: e).padding(8), CGSize(width: width, height: 70), "header-\(Int(width))") }
        let library = LibraryModel(find: { nil }, old: { [] }), project = root.lastPathComponent
        XCTAssertFalse(project.isEmpty)
        library.reload()
        let saved = await TakeLibrary.item(url)
        for _ in 0..<40 where library.state != .alone { try await Task.sleep(for: .milliseconds(50)) }
        library.use([saved])
        XCTAssertEqual(library.rows(.all).compactMap { library.take($0.clip)?.versions }, [3])
        try await shot(ClipsRoom(model: model, library: library, place: .all).padding(16), CGSize(width: 900, height: 420), "all-footage")
    }
}
