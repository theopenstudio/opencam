import AppKit
@testable import Agents
@testable import Jobs
import Editing
@testable import Capture
import Interop
import Document
@testable import Recorder
import SwiftUI
import XCTest

/// Real editor and job tools, with synthetic tool calls and optional offscreen capture.
@MainActor
final class LiveOverlayTests: XCTestCase {
    private final class Sharp: NSWindow { override var backingScaleFactor: CGFloat { 2 } }

    func testAssetRevisionsKeepTheOldBytes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let assets = folder.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let file = assets.appendingPathComponent("logo.png")
        var logo = Layer(.picture, start: 0, end: 1)
        logo.asset = .init(job: folder.lastPathComponent, file: "logo.png")
        try Data("original".utf8).write(to: file)
        let original = try LiveAssets.snapshot([logo], in: folder)
        XCTAssertEqual(try LiveAssets.snapshot([logo], in: folder), original)
        try Data("replacement".utf8).write(to: file)
        let replacement = try LiveAssets.snapshot([logo], in: folder)
        XCTAssertNotEqual(original, replacement)
        XCTAssertEqual(try LiveAssets.snapshot(original, in: folder), original)
        let saved = try XCTUnwrap(original.first?.asset?.file)
        XCTAssertEqual(try Data(contentsOf: assets.appendingPathComponent(saved)), Data("original".utf8))
        XCTAssertTrue(JobStore.kept.contains("assets/live-revisions"))
        let linked = assets.appendingPathComponent("linked.png")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: file)
        logo.asset = .init(job: folder.lastPathComponent, file: "linked.png")
        XCTAssertThrowsError(try LiveAssets.snapshot([logo], in: folder))
    }

    func testProgressiveEdits() async throws {
        let output = ProcessInfo.processInfo.environment["LIVE_FRAMES"]
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: dir) }
        let movie = try await DrawnTakes.make(dir, 1, title: "Window light", wide: true, seconds: 24)
        try write(movie, seconds: 24, mic: "Test")
        let edit = EditorModel(await TakeLibrary.item(movie), kits: NoteKitStore(defaults: defaults))
        defer { edit.close() }
        XCTAssertTrue(edit.player.isMuted)
        for _ in 0..<300 where !edit.ready { try await Task.sleep(for: .milliseconds(50)) }
        _ = try XCTUnwrap(edit.media)
        await edit.loadWords()
        XCTAssertTrue(edit.ready)
        let take = AgentLibrary.id(movie), store = JobStore(root: dir)
        let instruction = "Add a title about window light and zoom in on the tip."
        var job = Job(sentence: Job.overlaysStart + " live. " + instruction, inputs: [.init(kind: .take, id: take, path: movie.path)])
        job.overlays = Job.Overlays()
        job.overlays?.liveRequest = instruction
        job.overlays?.liveVersion = edit.versions.current
        job.state = .working
        let found = try store.make(job, in: store.project(of: movie))
        let message = JobPrompt.text(job, folder: found.folder, lessons: [], ports: [])
        XCTAssertTrue(message.contains("Publish each ready moment"))
        XCTAssertFalse(message.contains("Put only what is finished in result/"))
        let result = found.folder.appendingPathComponent("result")
        try FileManager.default.createDirectory(at: result, withIntermediateDirectories: true)
        try Data("ignore".utf8).write(to: result.appendingPathComponent("unasked.mp4"))
        XCTAssertNil(try JobStore.publish(found, kind: "overlays", title: nil))
        var followUp = job
        followUp.session = "synthetic"
        followUp.next = .init(.change, "Shorten the title")
        let change = JobPrompt.text(followUp, folder: found.folder, lessons: [], ports: [])
        for phrase in ["Shorten the title", "get_layers", "stable unique IDs", "check_layers"] {
            XCTAssertTrue(change.contains(phrase), phrase)
        }
        let desk = JobDesk(store: store, mine: found.folder, isOn: { true })
        let server = AgentServer(library: { AgentLibrary(root: dir) }, folder: dir, mayCut: { true },
                                 desk: { desk }, onlyTakes: [take], liveEdit: { url, folder, layers in
            XCTAssertEqual(movie.resolvingSymlinksInPath(), url.resolvingSymlinksInPath())
            return try edit.applyLive(layers, folder: folder)
        })
        func send(_ layers: [Layer], denied: Bool = false, target: String? = nil) async throws {
            let json = String(decoding: try JSONEncoder().encode(layers), as: UTF8.self)
            let reply = await server.answer(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"set_layers","arguments":{"take":"\#(target ?? take)","layers":\#(json)}}}"#)
            let response = try XCTUnwrap(reply)
            XCTAssertEqual(response.contains("isError"), denied, response)
        }

        @MainActor func shot(_ index: Int, _ caption: String, _ status: JobStore.Found?, _ draft: String = "") async throws {
            guard let out = output else { return }
            let content = VStack(alignment: .leading, spacing: 22) {
                LiveOverlayCard(edit: edit, found: status, draft: .constant(draft), turnsOn: false, stop: {}, open: {}, submit: { _ in })
                LayerStrip(edit: edit)
            }.frame(width: 580)
            let size = CGSize(width: 960, height: 540)
            let view = VStack(spacing: 0) {
                content.padding(16).background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 18))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(caption).font(.system(size: 21, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 58).background(.black.opacity(0.5))
            }
            .frame(width: size.width, height: size.height)
            .background(LinearGradient(colors: [Color(hex: 0x1d3b53), Color(hex: 0x402a4f)], startPoint: .top, endPoint: .bottom))
            .environment(\.fit, Fit.of(size)).foregroundStyle(.white).buttonStyle(.pill)
            .defaultAppStorage(defaults).preferredColorScheme(.dark)
            let host = NSHostingView(rootView: view)
            let window = Sharp(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(450))
            XCTAssertFalse(window.isVisible)
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: out).appendingPathComponent("frame\(index).png"))
        }

        try await shot(0, "In Overlays, describe the edit and click Start live edit.", nil, instruction)
        var title = Layer(.caption, start: 1, end: 7, id: "light")
        title.words = "Window light"
        let zoom = Layer(.zoom, start: 11, end: 18, id: "tip")
        let tools = await server.answer(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)
        XCTAssertTrue(tools?.contains("set_layers") == true)
        XCTAssertFalse(tools?.contains("apply_cuts") == true)
        for name in ["list_projects", "list_takes", "get_idea", "get_notes", "list_versions", "get_color", "search_footage"] {
            XCTAssertFalse(server.tools(.standard).contains { $0["name"] as? String == name })
            XCTAssertThrowsError(try server.jobs(name, ["take": take]), name)
        }
        for name in ["get_layers", "get_transcript", "check_layers"] {
            XCTAssertThrowsError(try server.jobs(name, ["take": "Other/take"]), name)
            XCTAssertNoThrow(try server.jobs(name, ["take": take]), name)
        }
        var unnamed = title
        unnamed.id = ""
        try await send([unnamed], denied: true)
        try await send([title], denied: true, target: "Other/take")
        let sidecar = LayersFile.url(for: movie)
        let invalid = Data("unreadable".utf8)
        try invalid.write(to: sidecar)
        let history = edit.history
        try await send([title], denied: true)
        XCTAssertEqual(try Data(contentsOf: sidecar), invalid)
        XCTAssertEqual(edit.history, history)
        XCTAssertNil(edit.timeline.layer("light"))
        XCTAssertNil(JobStore.read(found.folder)?.job.overlays?.liveBaseline)
        try FileManager.default.removeItem(at: sidecar)
        try await send([title])
        XCTAssertEqual(edit.timeline.layers?.map(\.id), ["light"])
        _ = try desk.log(nil, .init(.note, "Added a short title to introduce the lighting tip."), tool: nil, progress: nil)
        try await shot(1, "Follow Claude’s updates as each layer arrives.", JobStore.read(found.folder))
        try await send([zoom])
        XCTAssertEqual(edit.timeline.layers?.map(\.id), ["light", "tip"])
        _ = try desk.log(nil, .init(.note, "Zoomed in to emphasize the tip."), tool: nil, progress: nil)
        try await shot(2, "Use Stop to halt the job. Undo reverses the latest edit.", JobStore.read(found.folder))
        let before = edit.timeline
        try await send([title, zoom])
        XCTAssertEqual(before, edit.timeline)
        edit.undo()
        XCTAssertEqual(edit.timeline.layers?.map(\.id), ["light"])
        edit.redo()
        edit.changeLayer("light") { $0.words = "My title" }
        try await send([title, zoom])
        XCTAssertEqual(edit.timeline.layer("light")?.words, "My title")
        edit.deleteLayer("light")
        try await send([title, zoom])
        XCTAssertEqual(edit.timeline.layers?.map(\.id), ["tip"])
        var revision = zoom
        revision.amount = 1.1
        try await send([revision])
        XCTAssertEqual(edit.timeline.layers?.count, 1)
        XCTAssertEqual(edit.timeline.layer("tip")?.amount, 1.1)
        let manual = Layer(.zoom, start: 3, end: 5, id: "mine")
        edit.change("Manual zoom") { $0.addLayers([manual]) }
        XCTAssertEqual(edit.undoName, "Manual zoom")
        try await send([manual], denied: true)
        XCTAssertEqual(edit.timeline.layer("mine")?.by, Layer.you)
        edit.undo()
        let stopped = try JobStore.change(found.folder) { $0.state = .stopped }
        try await send([title], denied: true)
        try await shot(3, "Send a change to the same job after Stop or completion.", stopped, "Make the zoom more subtle.")
        XCTAssertEqual(LiveOverlayCard.messages([.init(.said, "hidden"), .init(.command, "private"), .init(.note, "Update", asked: "private", source: .reported)]), ["Claude · Update"])
    }

    private func write(_ movie: URL, seconds: Double, mic: String) throws {
        let name = movie.deletingPathExtension().lastPathComponent
        let files = TakeFiles(movie: movie, wav: movie.deletingPathExtension().appendingPathExtension("WAV"), folder: movie.deletingLastPathComponent(), baseName: name)
        _ = try TakeFileWriter(files).save(Take(startedAt: Date(), duration: seconds, video: .init(file: movie.lastPathComponent, width: 1280, height: 720, fps: 30, codec: "hevc", droppedFrames: 0),
            audio: .init(file: mic.isEmpty ? "" : "\(name).WAV", device: mic, sampleRate: 48000), camera: "Desk camera",
            segments: [.init(start: 0, end: seconds, firstLine: nil, lastLine: nil)], mutes: [], marks: [], lineTimes: []))
    }

}
