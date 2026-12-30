import Agents
import AppKit
import Capture
import Document
import Render
import SwiftUI

/// What an AI program asks the app to do now: record, import, or attach a camera file.
extension AppModel {
    struct Asked: Equatable {
        let id = UUID()
        let by: String
        /// 3, 2, 1. nil until the window is seen.
        var count: Int?
    }

    nonisolated static var agentsMayRecord: Bool { UserDefaults.standard.bool(forKey: "agentsCanRecord") }
    nonisolated static var agentsMayCut: Bool { UserDefaults.standard.object(forKey: "agentsCanCut") as? Bool ?? true }

    func takeRequests() {
        let folder = AgentRequest.folder(in: AgentNote.folder)
        for request in AgentRequest.claim(in: folder) {
            Task { await answer(request).leave(for: request.id, in: folder) }
        }
    }

    func answer(_ r: AgentRequest, mayRecord: Bool = agentsMayRecord, mayCut: Bool = agentsMayCut) async -> AgentAnswer {
        switch r.what {
        case .status: return status(mayRecord)
        case .bring: return await bring(r)
        case .attach: return await attach(r, mayCut)
        case .saveVersion, .openVersion: return version(r, mayCut)
        case .placeCaptions: return await placeCaptions(r, mayCut)
        case .start, .pause, .resume, .stop:
            // Checked by the program that asks too. This is the one that counts.
            guard mayRecord else { return .no("Recording is off for agents. Only the person can turn on Let agents start recordings, in OpenCam's AI settings.") }
        }
        switch r.what {
        case .start: return await start(r)
        case .stop: return await end(String(r.from.prefix(40)))
        default:
            let pause = r.what == .pause
            guard isTaking else { return .no("Nothing is being recorded.") }
            guard state == (pause ? .recording : .paused) else { return .no(pause ? "It's paused already." : "It isn't paused.") }
            togglePause()
            for _ in 0..<20 where state == (pause ? .recording : .paused) { try? await Task.sleep(for: .milliseconds(100)) }
            return status(mayRecord, pause ? "Paused." : "Recording again.")
        }
    }

    // MARK: Recording

    private func status(_ mayRecord: Bool, _ message: String? = nil) -> AgentAnswer {
        let name = asked != nil ? "countdown" : warming ? "starting" : state == .recording ? "recording" : state == .paused ? "paused" : state == .finishing || placing || liveMovie != nil ? "saving" : "idle"
        var out = AgentAnswer(message ?? (name == "idle" ? "OpenCam is open. Nothing is being recorded." : "OpenCam is open."))
        out.state = name
        if isTaking { out.seconds = (engine.currentTime * 10).rounded() / 10 }
        if let movie = over?.take.movie ?? liveMovie { out.take = AgentLibrary.id(movie) }
        out.project = library.shownName
        out.camera = ownCard ? "own_card" : cameraName
        out.mayRecord = mayRecord
        return out
    }

    /// Whether the person can see the window. If they can't, nothing is recorded.
    private var isSeen: Bool {
        guard let window, window.isVisible, !window.isMiniaturized, !NSApp.isHidden, window.occlusionState.contains(.visible), window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        return (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool != true
    }

    /// The project an AI program named. nil inside is Unsorted.
    private func project(_ name: String?) throws -> String? {
        guard let name else { return library.current }
        if name == AgentLibrary.unsorted { return nil }
        guard library.projects.contains(name) else { throw TakeLibrary.Problem("There is no project \(name). Use list_projects, or ask the person to make it.") }
        return name
    }

    private func start(_ r: AgentRequest) async -> AgentAnswer {
        guard state == .idle, liveMovie == nil, asked == nil, over == nil, !warming, !placing, !SnippetModel.shared.isOn else { return .no("OpenCam is already recording, or still saving.") }
        guard prepared, cameraAllowed, micAllowed else { return .no("OpenCam isn't allowed to use the camera and the microphone yet. The person can allow it in System Settings.") }
        guard let window, window.attachedSheet == nil, NSApp.modalWindow == nil, lineUp == nil, prompter.draft == nil else { return .no("The person is in the middle of something in OpenCam. Nothing was recorded.") }
        guard !exporting, importing?.running != true else { return .no("OpenCam is exporting or importing. Try again when it's done.") }
        let wanted: String?
        do { wanted = try project(r.project) } catch { return .no(error.localizedDescription) }

        // Where the person can't miss it.
        let mine = Asked(by: String(r.from.prefix(40))), level = window.level
        asked = mine
        NSApp.unhide(nil)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        defer { window.level = level }
        let was = (project: library.current, card: ownCard)
        func undo(_ why: String) -> AgentAnswer {
            if asked?.id == mine.id { asked = nil }
            library.current = was.project
            if engine.ownCard != was.card { engine.setOwnCard(was.card, camera: nil) }
            restCamera()
            return .no(why)
        }
        let cancelled = "The person cancelled it. Nothing was recorded.", unseen = "OpenCam's window can't be seen, so nothing was recorded. Ask the person to open it."
        for _ in 0..<20 where !isSeen && asked?.id == mine.id { try? await Task.sleep(for: .milliseconds(100)) }
        guard isSeen else { return undo(unseen) }
        guard asked?.id == mine.id else { return undo(cancelled) }

        edit?.pause()
        library.current = wanted
        if let mode = r.camera, (mode == "own_card") != ownCard { engine.setOwnCard(mode == "own_card", camera: nil) }
        turnOn()
        for n in [3, 2, 1] {
            asked?.count = n
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(100))
                guard asked?.id == mine.id else { return undo(cancelled) }
                guard isSeen else { return undo(unseen) }
            }
        }
        // Turned off, or recording, meanwhile.
        guard Self.agentsMayRecord, state == .idle, liveMovie == nil, over == nil, !warming else { return undo("It couldn't start. Nothing was recorded.") }
        asked = nil
        askedTitle = r.title.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) }.flatMap { $0.isEmpty ? nil : $0 }
        recordNew()
        for _ in 0..<120 where warming { try? await Task.sleep(for: .milliseconds(100)) }
        guard liveMovie != nil else {
            askedTitle = nil
            return undo(problem ?? "It couldn't start. Nothing was recorded.")
        }
        say("\(mine.by) started recording")
        return status(true, ownCard ? "Recording. The camera records to its own card, so the person has to press record on it too." : "Recording.")
    }

    /// A program never ends a recording by itself: the person is asked, and it is told what they said.
    private func end(_ by: String) async -> AgentAnswer {
        if asked != nil {
            asked = nil
            return .init("Cancelled. Nothing was recorded.")
        }
        guard isTaking, let movie = over?.take.movie ?? liveMovie else { return .no("Nothing is being recorded.") }
        end(.agent, by: by)
        while ending?.why == .agent, isTaking { try? await Task.sleep(for: .milliseconds(100)) }
        guard !isTaking else { return .no("The person kept the recording going. Only they can end it, in OpenCam.") }
        let length = max(engine.currentTime, clock.time)
        for _ in 0..<300 where liveMovie != nil || placing || state != .idle { try? await Task.sleep(for: .milliseconds(100)) }
        guard liveMovie == nil else { return .no("It stopped, and is still being saved. Use list_takes in a moment.") }
        var out = AgentAnswer("Stopped and saved.")
        out.take = AgentLibrary.id(movie)
        out.seconds = (length * 10).rounded() / 10
        return out
    }

    func name(_ movie: URL, _ title: String) {
        do {
            var edit = try Edit.load(for: movie)
            edit.title = title
            try edit.save(for: movie)
        } catch { problem = "Could not name the take: \(error.localizedDescription)" }
    }

    // MARK: Files

    private func video(_ path: String?) throws -> URL {
        let url = URL(fileURLWithPath: path ?? "").resolvingSymlinksInPath()
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { throw TakeLibrary.Problem("There is no file at \(path ?? ""), or OpenCam may not open it.") }
        guard Importer.isVideo(url) else { throw TakeLibrary.Problem("OpenCam opens MOV, MP4 and M4V.") }
        return url
    }

    private func bring(_ r: AgentRequest) async -> AgentAnswer {
        guard state == .idle, liveMovie == nil, asked == nil, !warming else { return .no("OpenCam is recording. Import it when that's done.") }
        do {
            let url = try video(r.path), project = try project(r.project)
            showTakes = true
            let movie = try await importQuietly(url, into: project)
            var out = AgentAnswer("Copied. The original is where it was.")
            out.take = AgentLibrary.id(movie)
            out.project = project ?? AgentLibrary.unsorted
            return out
        } catch { return .no(error.localizedDescription) }
    }

    private func version(_ r: AgentRequest, _ mayCut: Bool) -> AgentAnswer {
        guard mayCut else { return .no("Editing without asking is off. The person can turn on Let agents edit directly in OpenCam's Settings.") }
        guard versionAsk == nil, lineUp == nil, window?.attachedSheet == nil, NSApp.modalWindow == nil else { return .no("The person is in the middle of something in OpenCam. Try again later.") }
        guard let take = library.takes.first(where: { AgentLibrary.id($0.movie) == r.take }) else { return .no("OpenCam hasn't listed that take yet. Try again in a moment.") }
        let by = String(r.from.prefix(40))
        do {
            var out: AgentAnswer
            if r.what == .saveVersion {
                let new = try saveVersion(take, name: r.title)
                say("\(by) saved \(new.name) of \(take.title)")
                out = AgentAnswer("Saved as \(new.name).")
                out.version = new.id.uuidString
            } else {
                guard let id = r.version, let name = try FilmVersions.load(for: take.movie).versions.first(where: { $0.id == id })?.name else { throw FilmVersions.Problem.gone }
                let kept = try openVersion(id, of: take)
                say("\(by) opened \(name) of \(take.title)")
                out = AgentAnswer("Opened \(name)." + (kept == nil ? "" : " What was there is saved as a version too."))
                out.version = id.uuidString
                out.savedFirst = kept?.id.uuidString
            }
            out.take = r.take
            return out
        } catch { return .no(error.localizedDescription) }
    }

    /// Works out where they go, then changes the take the same way as any other edit an agent asks for, as one undo.
    private func placeCaptions(_ r: AgentRequest, _ mayCut: Bool) async -> AgentAnswer {
        guard mayCut else { return .no("Editing without asking is off. The person can turn on Let agents edit directly in OpenCam's Settings.") }
        guard state == .idle, liveMovie == nil, !warming else { return .no("OpenCam is recording. Place them when that's done.") }
        guard let take = library.takes.first(where: { AgentLibrary.id($0.movie) == r.take }) else { return .no("OpenCam hasn't listed that take yet. Try again in a moment.") }
        return await Self.placeCaptions(r, on: take, open: { [weak self] in self?.edit })
    }

    static func placeCaptions(_ r: AgentRequest, on take: TakeItem, open: () -> EditorModel?, faces: FaceFinder? = nil) async -> AgentAnswer {
        do {
            let shown = open().flatMap { $0.take.movie == take.movie ? $0 : nil }
            let media: EditMedia, t: Timeline
            if let shown, let its = shown.media { (media, t) = (its, shown.timeline) } else { (media, t) = try await EditorModel.laidOut(take.movie) }
            let some = t.layers(.caption).filter { r.ids?.contains($0.id) ?? true }, frame = media.frameSize(t)
            guard !some.isEmpty else { return .no("None of those captions are on the take. Use get_layers to find their ids.") }
            var boxes: [String: Layer.Box] = [:], seen = true
            if let place = r.place.flatMap(CaptionPlace.init) {
                let scenes = place.needsFace ? try await (faces ?? shown?.laying.faces ?? FaceFinder()).scenes(for: some, in: t, media) : [:]
                seen = !place.needsFace || scenes.values.contains { $0.head != nil }
                boxes = Timeline.boxes(place, for: some, aspect: frame.width / max(frame.height, 1), scenes: scenes)
            } else if let x = r.x, let y = r.y, x.isFinite, y.isFinite {
                for l in some { boxes[l.id] = l.box.centered(x, y) }
            } else { return .no("Give place, or x and y.") }
            var note = AgentNote(take: AgentLibrary.id(take.movie), from: r.from, apply: true)
            note.places = boxes.mapValues(AgentNote.Place.init)
            let fm = FileManager.default, folder = fm.temporaryDirectory.appendingPathComponent("places-\(r.id.uuidString)")
            defer { try? fm.removeItem(at: folder) }
            let file = try note.leave(in: folder)
            // Not while something is dragged.
            for _ in 0..<100 {
                _ = takeNotes(in: folder, for: [take], open: open(), mayCut: true)
                if !fm.fileExists(atPath: file.path) { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard !fm.fileExists(atPath: file.path) else { return .no("The person is in the middle of something in OpenCam. Try again later.") }
            var out = AgentAnswer("Placed \(some.count) \(some.count == 1 ? "caption" : "captions"). The person can undo it in OpenCam." + (seen ? "" : " No face was found in the video where they show, so they are where they go without one."))
            out.take = r.take
            return out
        } catch { return .no(error.localizedDescription) }
    }

    private func attach(_ r: AgentRequest, _ mayCut: Bool) async -> AgentAnswer {
        guard state == .idle, liveMovie == nil, asked == nil, over == nil, !warming else { return .no("OpenCam is recording. Attach it when that's done.") }
        guard lineUp == nil, window?.attachedSheet == nil, NSApp.modalWindow == nil else { return .no("The person is in the middle of something in OpenCam. Try again later.") }
        do {
            let url = try video(r.path), root = library.root
            func find(_ all: [TakeItem]) -> TakeItem? { all.first { AgentLibrary.id($0.movie) == r.take } }
            var take = find(library.takes)
            if take == nil { take = find(await TakeLibrary.scan(root).0) }
            guard let take else { throw TakeLibrary.Problem("There is no take \(r.take ?? "").") }
            guard url != take.movie.resolvingSymlinksInPath() else { throw TakeLibrary.Problem("That is the take's own video.") }
            guard Package.of(take.movie) != nil else { throw TakeLibrary.Problem("This take isn't in a project yet. The person can move it to one.") }
            attach(url, to: take)
            guard let line = lineUp else { throw TakeLibrary.Problem("The take couldn't be opened.") }
            let closed = "The person closed it. Nothing was changed."
            while line.step == .listening, lineUp === line { try await Task.sleep(for: .milliseconds(100)) }
            guard lineUp === line else { return .no(closed) }
            if case let .failed(why) = line.step {
                lineUp = nil
                return .no(why)
            }
            var out = AgentAnswer("Lined up. The person has to check it in OpenCam and click Use This Picture. Nothing is changed yet.")
            out.take = r.take
            out.applied = false
            out.pieces = Self.pieces(line.parts)
            guard line.step == .found, mayCut, out.pieces?.allSatisfy({ $0.match == "sure" }) == true else { return out }
            var done = false
            use(line) { done = true }
            while line.step == .copying, !done, lineUp === line { try await Task.sleep(for: .milliseconds(100)) }
            if case let .failed(why) = line.step { return .no(why) }
            guard done else { return .no(closed) }
            out.message = "Lined up, and the picture is replaced. The person can undo it."
            out.applied = true
            return out
        } catch { return .no(error.localizedDescription) }
    }

    static func pieces(_ parts: [LineUpModel.Part]) -> [AgentAnswer.Piece] {
        func r(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        return parts.map { p in
            .init(recording: p.host.deletingPathExtension().lastPathComponent, start: r(p.offset == nil ? p.start ?? 0 : p.range.lowerBound), end: r(p.offset == nil ? p.end ?? p.range.upperBound : p.range.upperBound),
                  match: p.offset == nil ? "none" : p.sure ? "sure" : "check", cameraStart: p.offset.map { r(p.range.lowerBound + $0) })
        }
    }
}

/// Covers the window until the recording starts, so it can't be missed.
struct AskedOverlay: View {
    let asked: AppModel.Asked
    let cancel: () -> Void
    @Environment(\.fit) private var fit

    var body: some View {
        VStack(spacing: 18 * fit) {
            Text("\(asked.by) is starting a recording").font(.system(size: 28 * fit, weight: .light)).multilineTextAlignment(.center)
            Text(asked.count.map(String.init) ?? " ").font(.system(size: 160 * fit, weight: .light)).monospacedDigit()
            Button("Cancel (Esc)", action: cancel).buttonStyle(.pill).controlSize(.large).focusable(false).help(HelpCatalog.tip("Let agents start recordings"))
        }
        .foregroundStyle(.white).padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.red.opacity(0.55)).background(Color.black.opacity(0.6))
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }
}
