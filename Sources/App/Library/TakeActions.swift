import AppKit
import AVFoundation
import Document
import Editing
import Interop
import Render

/// What the right-click menus do, to one take, several, or a whole project.
extension AppModel {
    func inProject(_ project: String?) -> [TakeItem] { library.takes.filter { $0.project == project } }

    func revealProject(_ project: String?) {
        let found = library.folders(of: project)
        if found.isEmpty { say("Nothing is saved there yet") } else { NSWorkspace.shared.activateFileViewerSelecting(found) }
    }

    func reveal(_ takes: [TakeItem]) { NSWorkspace.shared.activateFileViewerSelecting(takes.map(\.movie)) }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func setPosted(_ posted: Bool, for takes: [TakeItem]) {
        attempt { try library.setPosted(posted, for: takes) }
        pickNone()
        footageRoom.pickNone()
        footageRoom.use(library.takes)
    }

    // MARK: Moving

    /// With the parts recorded into them.
    func move(_ takes: [TakeItem], to project: String?) {
        let takes = takes.filter { $0.project != project }
        guard !takes.isEmpty else { return }
        attempt {
            let moved = try shift(allOf(takes), to: project)
            let what = takes.count == 1 ? "\(takes[0].title) is" : "\(takes.count) takes are"
            offerBack(.init(message: "\(what) in \(project ?? TakeLibrary.unsorted) now.", moved: moved, elsewhere: true))
        }
    }

    /// Checks, then renames. `all`: the takes with their parts.
    private func shift(_ all: [TakeItem], to project: String?) throws -> [TakeLibrary.Moved] {
        if let why = busy(all) { throw TakeLibrary.Problem(why) }
        try release(all)
        let moved = try library.move(all, to: project)
        pickNone()
        return moved
    }

    /// Files of `moving` are about to move. When one is the open take: what was changed is saved first, the old editor writes nothing more,
    /// and it opens again where the take is then, at the same place, moved or not. The line over a new take stays.
    private func carrying<T>(_ moving: [URL], _ body: () throws -> T) throws -> T {
        func moves(_ movie: URL) -> Bool { moving.contains { TakeLibrary.same($0, movie) } }
        let line = savedTake.flatMap { moves($0.movie) ? $0 : nil }, open = edit.flatMap { moves($0.take.movie) ? $0 : nil }
        if let open, open.isReadable, open.settled() == nil { throw TakeLibrary.Problem(open.problem ?? "Could not save the edit, so the take stays where it is.") }
        let at = open?.head.time ?? 0
        var done = false
        defer {
            if let open {
                if done, edit === open { closeEditor() }
                if edit !== open { open.stopSaving() }
                if edit == nil {
                    openEditor(library.now(open.take))
                    edit?.start(at: at)
                }
            }
            if let line { savedTake = SavedTake(movie: library.now(line.movie), title: line.title, length: line.length) }
        }
        let out = try body()
        done = true
        return out
    }

    // MARK: A new take into a project

    /// What Move back also takes back, after a new take was put somewhere.
    struct Filed {
        /// The project new takes went to before, and after.
        let was: String?, now: String?
        /// The project made for it.
        var made: String?
        /// The take, marked as a rough draft by it.
        var marked: TakeItem?
    }

    /// From the line over a new take: into `project`, nil for Unsorted. New takes go there too.
    func fileTake(_ movie: URL, in project: String?) async {
        if TakeLibrary.project(of: library.now(movie)) == project { return library.current = project }
        await file(movie, in: project)
    }

    /// Into a project made for it, with the take as its rough draft. Nothing is sent anywhere.
    func startProject(_ name: String, from movie: URL) async { await file(movie, new: name, draft: true) }

    /// The take's title, with a number when a project has it.
    func freeProject(_ title: String) -> String {
        let base = String(title.prefix(75))
        return (1...99).lazy.compactMap { try? TakeLibrary.checkName($0 == 1 ? base : "\(base) \($0)", in: self.library.root) }.first ?? base
    }

    /// `new`: a project of this name is made for it. Returns the take where it is now. nil: it stayed, and `problem` says why.
    @discardableResult func file(_ movie: URL, in project: String? = nil, new: String? = nil, draft: Bool = false) async -> TakeItem? {
        let name = movie.deletingPathExtension().lastPathComponent
        guard filing.insert(name).inserted else { return nil }
        defer { filing.remove(name) }
        let root = library.root, at = library.now(movie)
        // As on disk now: right after Stop the list may not have it yet, or its second camera.
        let here = await Task.detached { await TakeLibrary.beside(at) }.value
        guard root == library.root else { return nil }
        guard let take = here.first(where: { $0.name == name }), TakeLibrary.same(library.now(movie), at) else {
            problem = "That take isn't where it was. Nothing was moved."
            return nil
        }
        let others = library.takes.filter { !TakeLibrary.same($0.movie.deletingLastPathComponent(), at.deletingLastPathComponent()) }
        let all = [take] + TakeLibrary.parts(of: take, in: here.filter { $0.name != name } + others)
        do {
            if let why = busy(all) { throw TakeLibrary.Problem(why) }
            let was = library.current
            let made = try new.map { try library.addProject($0, open: false) }
            let to = made ?? project
            let moved: [TakeLibrary.Moved]
            do { moved = try carrying(all.map(\.movie)) { try shift(all, to: to) } } catch {
                if let made { library.removeEmptyProject(made) }
                throw error
            }
            library.current = to
            let there = library.now(take)
            let marked = draft && library.setRough(true, for: there)
            offerBack(.init(message: "\(take.title) is in \(to ?? TakeLibrary.unsorted) now.", moved: moved, elsewhere: true,
                            filed: .init(was: was, now: to, made: made, marked: marked ? there : nil)))
            return library.now(take)
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    /// Move back. false: nothing moved.
    func moveBack(_ old: Trashed) -> Bool {
        let there = old.moved.map(\.to)
        func moves(_ movie: URL) -> Bool { there.contains { TakeLibrary.same($0, movie) } }
        // The open one too, when the list hasn't caught up with the move.
        var held = library.takes.filter { moves($0.movie) }
        if let open = edit?.take, moves(open.movie), !held.contains(where: { TakeLibrary.same($0.movie, open.movie) }) { held.append(open) }
        do {
            try carrying(there) {
                try release(held)
                try library.undo(old.moved)
            }
        } catch {
            problem = error.localizedDescription
            return false
        }
        guard let filed = old.filed else { return true }
        if let marked = filed.marked { _ = library.setRough(false, for: library.now(marked)) }
        if library.current == filed.now { library.current = filed.was }
        if let made = filed.made { library.removeEmptyProject(made) }
        return true
    }

    // MARK: A whole project to the Trash

    func askTrash(project: String) {
        let takes = inProject(project)
        if state != .idle { return say("Stop the take first") }
        rooms.reload()
        if rooms.active.contains(where: { $0.name == project }) { problem = "\(project) is an open room in the Studio. Close the room first."; return }
        if let why = SnippetModel.shared.holds(project: project) ?? busy(takes) ?? usedElsewhere(project) { problem = why; return }
        let size = sizeText(TakeLibrary.size(library.folders(of: project)))
        let count = library.shown(in: project).count
        trashing = .init(
            takes: takes, question: "Are you sure you want to delete the project \u{201C}\(project)\u{201D}?",
            details: "\(count == 0 ? "It has no takes." : "\(count) \(count == 1 ? "take goes" : "takes go") with it, and everything else in its folder.") It goes to the Trash, and you can put it back. Emptying the Trash frees \(size)." + footageNote(takes),
            project: project)
    }

    /// Takes can play parts from another project.
    private func usedElsewhere(_ project: String) -> String? {
        if let why = jobs.busy(project: Package.url(project, in: library.root)) { return why }
        let here = Set(inProject(project).map(\.movie.lastPathComponent))
        for take in library.takes where take.project != project {
            guard let needs = take.needs else { return "The edits of \(take.title) can't be read, so it isn't safe to delete a project now." }
            if !here.isDisjoint(with: needs) { return "\(take.title), in \(take.project ?? TakeLibrary.unsorted), plays a part that is in \(project). Move that take here first, or keep the project." }
        }
        return nil
    }

    func trash(project: String) {
        let takes = inProject(project)
        if let why = busy(takes) ?? usedElsewhere(project) { problem = why; return }
        for take in takes { stopSending(take.name) }
        if let edit, takes.contains(where: { $0.id == edit.take.id }) { closeEditor() }
        pickNone()
        attempt {
            let moved = try library.trashProject(project)
            offerBack(.init(message: "\(project) is in the Trash.", moved: moved, copies: takes.flatMap { FootageHandoff.copies(of: $0.name) }))
        }
    }

    // MARK: Footage

    static let footageID = ".footage"

    func isInFootage(_ name: String) -> Bool { sent.contains(name) || library.footage.contains(name) }

    func isBusy(_ name: String) -> Bool {
        [takeStatus[name], footageStatus[name]].contains { $0 == .waiting || $0 == .running }
    }

    /// Tells Footage what takes there are, when that has changed since it was last told. It lists them where they are and
    /// copies nothing. If it can't, its log says why: the takes themselves are fine, so nobody is bothered with it.
    func listTakes() {
        guard hasFootage, listInFootage, !listing, let tool = FootageHandoff.findTool() else { return }
        let now = Self.listKey(library.takes, root: library.root, live: library.live)
        guard now != listed, listed != nil || !library.takes.isEmpty else { return }
        listed = now
        listing = true
        lister.enqueue(.init(id: "footage-takes", movie: library.root, wav: nil, take: nil, words: [tool.path, "takes", library.root.path, "--only-list"]))
    }

    /// What Footage has to hear about: a take that is new, gone, moved or renamed. Not a cut.
    nonisolated static func listKey(_ takes: [TakeItem], root: URL, live: String?) -> [String] {
        [root.path] + takes.filter { $0.name != live }.map { $0.movie.path + "\n" + $0.title }.sorted()
    }

    func listingChanged(_ status: FootageHandoff.Status) {
        switch status {
        case .waiting, .running: return
        case .saved, .failed, .local:
            listing = false
            if status == .saved {
                if footageRoom.shown != nil { footageRoom.reload() }
                describeTakes()
            }
            listTakes()  // what changed meanwhile
        }
    }

    /// Previews, words and descriptions, for the takes that have none yet. It can take minutes.
    private func describeTakes() {
        guard listInFootage, let tool = FootageHandoff.findTool() else { return }
        guard !describing else { return describeAgain = true }
        describing = true
        describer.enqueue(.init(id: "footage-describe", movie: library.root, wav: nil, take: nil, words: [tool.path, "takes", library.root.path]))
    }

    func describingChanged(_ status: FootageHandoff.Status) {
        switch status {
        case .waiting, .running: return
        case .saved, .failed, .local:
            describing = false
            guard describeAgain else { return }
            describeAgain = false
            describeTakes()
        }
    }

    /// The switch went off: no more is sent to Claude, starting now. A stopped job says nothing back.
    func stopListing() {
        lister.cancel("footage-takes")
        describer.cancel("footage-describe")
        listing = false
        describing = false
        describeAgain = false
        listed = nil
    }

    func sendFiles(of movie: URL) {
        let name = movie.deletingPathExtension().lastPathComponent, fm = FileManager.default
        // What was noted while recording. In a project that is a copy, which can be made again.
        var notes: URL? = Package.of(movie)?.appendingPathComponent("cache/\(name).take.json") ?? movie.deletingPathExtension().appendingPathExtension("take.json")
        if let url = notes, !fm.fileExists(atPath: url.path) {
            notes = nil
            if Package.of(movie) != nil, let data = try? Take.load(for: movie)?.jsonData() {
                try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                if (try? data.write(to: url, options: .atomic)) != nil { notes = url }
            }
        }
        let wav = EditMedia.wav(of: movie)
        guard let words = AfterTake.footage.words(movie: movie, wav: wav, take: notes, project: nil, folder: nil, command: "", footage: FootageHandoff.findTool()) else { return }
        handoff.enqueue(.init(id: name + Self.footageID, movie: movie, wav: wav, take: notes, words: words))
    }

    func footageChanged(_ name: String, _ status: FootageHandoff.Status) {
        footageStatus[name] = status
        if status == .saved { sent.insert(name) }
        if case let .failed(why) = status {
            problem = "Could not send a take to Footage: \(why)"
        }
    }

    func stopSending(_ name: String) {
        handoff.cancel(name)
        handoff.cancel(name + Self.footageID)
        footageStatus[name] = nil
    }

    /// For the question before deleting.
    func footageNote(_ takes: [TakeItem]) -> String {
        let copies = takes.flatMap { FootageHandoff.copies(of: $0.name) }
        if !copies.isEmpty { return Self.footage(copies) }
        return takes.contains { isInFootage($0.name) } ? " Footage has its own copy, which stays." : ""
    }

    // MARK: Leaving a lot out

    struct LeavingOut {
        var title = "This leaves out most of what you recorded"
        let details: String
        var yes = "Export Anyway"
        /// Something else to do about it, first in the list.
        var more: (name: String, go: () -> Void)?
        let go: () -> Void
    }

    /// Before the first transcript: what it downloads, and how much.
    func askForTranscripts(_ go: @escaping () -> Void) {
        let size = AddOn.transcripts.size
        leavingOut = .init(title: "Add Transcripts?", details: "Transcripts are made on this Mac by Bark, a free English speech model that keeps your ums. It is an add-on, \(size) to download, once. You can remove it in Settings, Add-ons.\n\nTo use Apple's instead, pick it in Settings, AI, Transcripts.",
                           yes: "Download \(size)", go: go)
    }

    /// Asks before an export that would not have the Clear voice `titles` ask for.
    private func askClearVoice(_ titles: [String], _ go: @escaping () -> Void) {
        let addOn = AddOn.clearVoice, one = titles.count == 1
        leavingOut = .init(
            title: "Clear voice isn't added", details: "\(titles.joined(separator: ", ")) \(one ? "asks" : "ask") for Clear voice. Without it, the \(one ? "video has" : "videos have") plain Remove noise, and the noise under your words stays.",
            yes: "Export Without It",
            more: ("Add Clear Voice (\(addOn.size))", { [weak self] in self?.addClearVoice(then: go) }), go: { DispatchQueue.main.async(execute: go) })
    }

    /// Adds it, waits for the open take's voice, then goes on with the export. Not when the person went on to something else.
    private func addClearVoice(then go: @escaping () -> Void) {
        let edit = edit, asked = edit?.timeline.asksClear == true
        tell(.init(text: "Adding Clear voice. The export starts when it's done."), stays: true)
        let notice = overlayNotice?.id
        Task {
            let added = await AddOnStore.shared.add(.clearVoice).value
            while added, edit?.cleaning == true { try? await Task.sleep(for: .milliseconds(100)) }
            if overlayNotice?.id == notice { tell(nil) }
            guard added else {
                if let why = AddOnStore.shared.problems[.clearVoice] { problem = "Nothing was exported. \(why)" }
                return
            }
            // It could not be made: the take says so, and the person decides again.
            guard self.edit === edit, !asked || edit?.timeline.asksClear == true else { return }
            go()
        }
    }

    /// Asks first when most of the take would not be in the export.
    /// `clear`: first, when it asks for Clear voice and would not have it. `keys`: then, the look for keys in its screen.
    func checkLeftOut(clear: Bool = true, keys: Bool = true, _ go: @escaping () -> Void) {
        guard let edit, let media = edit.media else { return go() }
        if clear, edit.clearMissing {
            edit.pause()
            return askClearVoice([edit.take.title]) { [weak self] in self?.checkLeftOut(clear: false, keys: keys, go) }
        }
        if keys {
            return askKeys([(edit.take.movie, edit.take.title)]) { [weak self, weak edit] in
                guard let self, self.edit === edit else { return }
                self.checkLeftOut(clear: false, keys: false, go)
            }
        }
        let out = Self.leftOut(edit.timeline, media), waits = Self.isWaiting(edit.take)
        guard out != nil || waits else { return go() }
        edit.pause()
        leavingOut = waits ? .init(title: Self.notAttached, details: (["It will have the reference picture, not the one on your camera's card."] + [out].compactMap { $0 }).joined(separator: "\n\n"), go: go)
            : .init(details: out ?? "", go: go)
    }

    static let notAttached = "The camera file isn't attached yet"
    static func isWaiting(_ take: TakeItem) -> Bool { (try? Edit.load(for: take.movie))?.missing(take.movie.lastPathComponent).isEmpty == false }

    /// nil: half of it or more plays.
    static func leftOut(_ t: Timeline, _ media: EditMedia) -> String? {
        let out = t.leftOut(in: media.length, files: Set(media.fills.keys))
        guard out.share > 0.5 else { return nil }
        let lines = out.parts.prefix(5).map { "\(clockText($0.range.start)) to \(clockText($0.range.end))   \($0.why)" }
        let more = out.parts.count > 5 ? ["and \(out.parts.count - 5) more"] : []
        return "\(Int((out.share * 100).rounded()))% of what you recorded won't be in it:\n\n" + (lines + more).joined(separator: "\n")
    }

    // MARK: Save to Media

    /// Final videos, one after another, in one folder.
    struct Saving {
        let id = UUID()
        let folder: URL
        var left: [TakeItem]
        let count: Int
        var done: [URL] = []
        var problems: [String] = []
        var running: Bool { done.count + problems.count < count }
    }

    /// The go-to folders in Save To, last used first.
    static var saveLocations: [URL] { SaveLocations.load(.standard) }

    /// Saves the finished videos into `folder`, or into one the person picks, which then joins the go-to folders.
    /// `listed`: the folder joins them.
    func saveTo(_ takes: [TakeItem], folder given: URL? = nil, listed: Bool = true) {
        guard !takes.isEmpty else { return say("No takes to save") }
        guard state == .idle else { return say("Stop the take first") }
        guard !exporting, saving?.running != true else { return say("Wait for the export that's running") }
        guard let folder = given ?? pickFolder(Self.saveLocations.first, prompt: "Save Here") else { return }
        guard FileManager.default.fileExists(atPath: folder.path) else {
            SaveLocations.forget(folder, .standard)
            return say("That folder is gone")
        }
        if listed { SaveLocations.use(folder, .standard) }
        let unclear = takes.filter(EditorModel.isClearMissing)
        let go = { [weak self] () -> Void in self?.askKeys(takes.map { ($0.movie, $0.title) }) { self?.save(takes, to: folder) } }
        if unclear.isEmpty { go() } else { askClearVoice(unclear.map(\.title), go) }
    }

    private func save(_ takes: [TakeItem], to folder: URL) {
        Task {
            var most: [String] = []
            let waiting = takes.filter(Self.isWaiting)
            if !waiting.isEmpty { most.append("The camera file isn't attached yet: " + waiting.map(\.title).joined(separator: ", ") + ".") }
            for take in takes {
                // Only the timing counts here, so the room is not made ready.
                if let (media, t) = try? await EditorModel.opened(take, room: false), let out = Self.leftOut(t, media) { most.append("\(take.title): \(out)") }
            }
            let start = { [weak self] in
                guard let self, !self.exporting, self.saving?.running != true else { return }
                self.saving = .init(folder: folder, left: takes, count: takes.count)
                self.saveNext()
            }
            if most.isEmpty { start() } else { leavingOut = .init(title: waiting.isEmpty ? "This leaves out most of what you recorded" : Self.notAttached, details: most.joined(separator: "\n\n"), go: start) }
        }
    }

    private func saveNext() {
        guard var now = saving, !now.left.isEmpty else { return }
        let take = now.left.removeFirst()
        saving = now
        Task {
            do {
                let (media, t) = try await EditorModel.opened(take)
                guard saving != nil else { return }
                let session = try ExportKind.mp4.session(media, t, size: exportSize)
                session.outputURL = Self.free(ScriptFile.fileName(take.title), "mp4", in: now.folder)
                let job = ExportJob(session, name: take.name)
                job.hold(media.voiceFiles) { [weak self] in self?.edit?.pruneSounds() }
                let kit = NoteKitStore.shared.kit, general = kit.exportedGeneral(t)
                let notes = t.placedNotes(in: media.length, files: Set(media.fills.keys), minimum: kit.minimumNoteLength)
                job.onEnd = { [weak self, weak job] in
                    if let url = job?.done { self?.writeNotes(notes, take, besides: url, general: general, kit: kit) }
                    self?.saved(take, job?.done, job?.problem)
                }
                export = job
            } catch { saved(take, nil, error.localizedDescription) }
        }
    }

    private func saved(_ take: TakeItem, _ url: URL?, _ why: String?) {
        objectWillChange.send()
        guard saving != nil else { return }
        if let url { saving?.done.append(url) } else { saving?.problems.append("\(take.title): \(why ?? "It failed.")") }
        saveNext()
    }

    func cancelSaving() {
        guard saving?.running == true else { saving = nil; return }
        saving = nil
        export?.cancel()
    }

    /// A name nobody has used.
    nonisolated static func free(_ name: String, _ ext: String, in folder: URL) -> URL {
        var n = 1
        while true {
            let url = folder.appendingPathComponent(n == 1 ? "\(name).\(ext)" : "\(name) \(n).\(ext)")
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    func isExporting(_ take: TakeItem) -> Bool {
        (export?.running == true && export?.name == take.name) || saving?.left.contains { $0.id == take.id } == true
            || (trackSave?.running == true && trackSave?.take == take.name)
    }

    // MARK: For an agent

    /// The finished video, with its notes and words. Made first if need be, by the ordinary export.
    func copyFinishedHandoff() {
        guard let edit, edit.media != nil, !exporting else { return }
        // A video made before may show a key that is covered or asked about now: the look and the question come first.
        askKeys([(edit.take.movie, edit.take.title)]) { [weak self, weak edit] in
            guard let self, self.edit === edit else { return }
            self.copyFinished()
        }
    }

    private func copyFinished() {
        guard let edit, let package = finished(edit), !exporting else { return }
        let take = edit.take
        let place = Package.of(take.movie)?.appendingPathComponent("exports") ?? take.folder
        let document = TakeStore.url(for: take.movie) ?? Edit.url(for: take.movie)
        if let ready = Handoff.latestFinished(take.name, in: place, after: document, notes: package.notesFile, transcript: !package.spoken.isEmpty, said: FinishedPackage.readable(package.spoken)) {
            Self.copy(Handoff.finishedPrompt(title: take.title, folder: ready))
            return tell(.init(text: Self.pasteIt))
        }
        checkLeftOut(keys: false) { [weak self] in self?.makeFinished(in: place) }
    }

    private static let pasteIt = "A message for Claude is copied. Paste it into Claude. It won't be in Jobs."

    private func finished(_ edit: EditorModel) -> FinishedPackage? {
        guard edit.ready else { return nil }
        edit.endGeneral()
        return edit.media?.finished(edit.timeline, name: edit.take.name, title: edit.take.title, fileTitle: ExportName.title(of: edit.take.movie), words: edit.said.isEmpty ? nil : edit.said, kit: edit.kits.kit, host: Speaker.host())
    }

    private func makeFinished(in place: URL) {
        guard let edit, edit.media != nil, !exporting else { return }
        // A room still being made ready would be left out of the video: wait for it.
        if edit.roomTask != nil {
            Task { [weak self] in
                await edit.roomReady()
                self?.makeFinished(in: place)
            }
            return
        }
        guard edit.hasOriginals else { return edit.openOriginals { [weak self] in self?.makeFinished(in: place) } }
        guard let package = finished(edit), let media = edit.takeOriginals() else { return }
        let take = edit.take
        edit.pause()
        do {
            let work = try FinishedPackage.makeWork(in: place)
            let session: AVAssetExportSession
            do { session = try ExportKind.mp4.session(media, edit.timeline, size: exportSize) } catch { FinishedPackage.discard(work); throw error }
            session.outputURL = work.appendingPathComponent(ExportKind.mp4.target(for: media.movie).lastPathComponent)
            let job = ExportJob(session, name: take.name), started = Date()
            job.hold(media.voiceFiles) { [weak self] in self?.edit?.pruneSounds() }
            // Pictures of the finished video, made from the file itself once it is written, one at a time and off the main thread.
            job.afterwards = { video in _ = await package.makeStills(of: video, into: work.appendingPathComponent("stills", isDirectory: true)) }
            job.onEnd = { [weak self, weak job] in
                self?.objectWillChange.send()
                guard job?.done != nil else {
                    FinishedPackage.discard(work)
                    self?.tell(nil)
                    return
                }
                do {
                    // An edit made while it was exporting isn't in it, so it counts as older than that edit.
                    if let video = Handoff.video(in: work) { try? FileManager.default.setAttributes([.modificationDate: started], ofItemAtPath: video.path) }
                    let folder = try package.finish(work, in: place)
                    self?.library.reload()
                    Self.copy(Handoff.finishedPrompt(title: take.title, folder: folder))
                    self?.tell(.init(text: Self.pasteIt))
                } catch {
                    self?.tell(nil)
                    self?.problem = "Could not get the video ready for Claude: \(error.localizedDescription)"
                }
            }
            export = job
            tell(.init(text: "Getting the video ready for Claude."), stays: true)
        } catch { problem = error.localizedDescription }
    }

    /// With an up to date raw package, made first if need be.
    func copyRawHandoff() {
        guard let edit, let raw = edit.raw, !exporting else { return }
        let take = edit.take
        let place = Package.of(take.movie)?.appendingPathComponent("exports") ?? take.folder
        let document = TakeStore.url(for: take.movie) ?? Edit.url(for: take.movie)
        if let ready = Handoff.latest(take.name, in: place, after: document, transcript: raw.hasTranscript) { return copyRawHandoff(take, ready) }
        say("Getting the files ready")
        startRaw(elsewhere: false) { [weak self] in self?.copyRawHandoff(take, $0) }
    }

    private func copyRawHandoff(_ take: TakeItem, _ raw: URL) {
        Self.copy(Handoff.prompt(title: take.title, movie: take.movie, raw: raw))
        say("Copied")
    }
}

/// What to tell an agent that is going to edit a take.
enum Handoff {
    static let format = "https://github.com/theopenstudio/opencam/blob/main/docs/FORMAT.md"

    /// The newest raw package, if the take wasn't changed since.
    static func latest(_ name: String, in place: URL, after document: URL, transcript: Bool) -> URL? {
        let fm = FileManager.default
        func date(_ url: URL) -> Date? { try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date }
        let found = ((try? fm.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(name + "_raw_v") }
            .compactMap { url in date(url.appendingPathComponent("cuts.json")).map { (url, $0) } }
        guard let (url, made) = found.max(by: { $0.1 < $1.1 }) else { return nil }
        if let changed = date(document), changed > made { return nil }
        if transcript, !fm.fileExists(atPath: url.appendingPathComponent("transcript.txt").path) { return nil }
        return url
    }

    /// The newest folder with a finished video, if the take wasn't changed since, and it has what the take has now.
    static func latestFinished(_ name: String, in place: URL, after document: URL, notes: String?, transcript: Bool, said: String? = nil) -> URL? {
        let fm = FileManager.default
        func date(_ url: URL) -> Date? { try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date }
        let found = ((try? fm.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(name + "_for-claude_v") }
            .compactMap { url in video(in: url).flatMap { date($0) }.map { (url, $0) } }
        guard let (url, made) = found.max(by: { $0.1 < $1.1 }) else { return nil }
        if let changed = date(document), changed > made { return nil }
        // The tags and the template are in the app's settings, so the notes can change when the take doesn't.
        if !sameNotes(notes, try? String(contentsOf: url.appendingPathComponent("notes.md"), encoding: .utf8)) { return nil }
        if transcript, !fm.fileExists(atPath: url.appendingPathComponent("transcript.txt").path) { return nil }
        // The words to get right can change too.
        if transcript, let said, said != (try? String(contentsOf: url.appendingPathComponent("transcript.txt"), encoding: .utf8)) { return nil }
        return url
    }

    /// The same notes, whether or not the pictures of them could be made: where a still is named is left out of both.
    static func sameNotes(_ made: String?, _ saved: String?) -> Bool {
        func plain(_ s: String?) -> String? { s?.replacingOccurrences(of: #"stills/note-\d+\.png"#, with: "", options: .regularExpression) }
        return plain(made) == plain(saved)
    }

    /// The video in a finished package.
    static func video(in folder: URL) -> URL? {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["mp4", "mov"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }.first
    }

    /// For a finished video: no cut lists, and no raw files.
    static func finishedPrompt(title: String, folder: URL, training: TrainingFolder = .standard) -> String {
        let fm = FileManager.default
        func file(_ name: String) -> URL? { fm.fileExists(atPath: folder.appendingPathComponent(name).path) ? folder.appendingPathComponent(name) : nil }
        var lines = ["This is my finished video: \(title)", ""]
        if let video = video(in: folder) { lines.append("- The video: \(video.path)") }
        let notes = file("notes.md")
        if let notes { lines.append("- My notes for what to add, with times in this video: \(notes.path)" + (file("notes.json").map { " (same as data: \($0.path))" } ?? "")) }
        if let notes, let text = try? String(contentsOf: notes, encoding: .utf8), text.contains("\n## Notes for the whole video\n") { lines.append("  Read the notes for the whole video first.") }
        if notes != nil, fm.fileExists(atPath: folder.appendingPathComponent("stills", isDirectory: true).path) {
            lines.append("- A picture of this video at the start of each note, with the note's box outlined: \(folder.appendingPathComponent("stills").path)/ (note-01.png and so on, numbered as in the notes).")
        }
        if let notes, let text = try? String(contentsOf: notes, encoding: .utf8), text.contains("| http") { lines.append("  Where a note has a link, that is the article or photo to show.") }
        if let said = file("transcript.txt") { lines.append("- What's said, with times: \(said.path)" + (file("transcript.json").map { " (each word: \($0.path))" } ?? "")) }
        let add = notes == nil ? "Ask me what to add." : "Add what my notes ask for."
        lines += ["", "The cuts and color are done. Keep them as they are, and don't change the timing. \(add) Save your version as a new file, and don't change these."]
        return (lines + overlaysLines(folder: folder, training: training)).joined(separator: "\n")
    }

    /// Where the person's overlay instructions and lessons are, and where the result goes, so it shows under Exports.
    static func overlaysLines(folder: URL, training: TrainingFolder) -> [String] {
        let name = folder.lastPathComponent.components(separatedBy: "_for-claude_v").first ?? folder.lastPathComponent
        var lines = [""]
        if training.ensureOverlays() {
            lines.append("Before you start, read how I want overlays made: \(training.overlayInstructions.path)")
            lines.append("And the lessons from earlier rounds, which win over anything else: \(training.overlayLessons.path)")
        }
        let place = folder.deletingLastPathComponent().path
        lines.append("Save the result in a new folder in \(place) named \(name)_overlays_vN, the next number up, never replacing one: the finished video as an .mp4, and the caption for posting as caption.md. It then shows in the take's Exports in OpenCam.")
        lines.append("When I give you notes on it, add each one to the top of the lessons file as a dated line, so I never have to say it twice.")
        return lines
    }

    static func prompt(title: String, movie: URL, raw: URL) -> String {
        let fm = FileManager.default
        func file(_ name: String) -> URL { raw.appendingPathComponent(name, isDirectory: false) }
        let document = TakeStore.url(for: movie) ?? Edit.url(for: movie)
        let folders = ["Video", "Screen", "Audio"].filter { fm.fileExists(atPath: file($0).path) }
        var lines = ["I want to edit this video: \(title)", ""]
        if let package = Package.of(movie) { lines.append("- The project: \(package.path)") }
        if fm.fileExists(atPath: document.path) { lines.append("- The take: \(document.path)") }
        lines.append("- The original recording, which must not be changed: \(movie.path)")
        lines.append("- Raw files to work from: \(raw.path) (\(folders.joined(separator: ", ")))")
        if fm.fileExists(atPath: file("notes.json").path) { lines.append("- Notes I wrote on the picture, for you to act on, with times in the edited video: \(file("notes.json").path) and \(file("shot-list.md").path). They are not part of any export's picture.") }
        lines.append("- My cut list: \(file("edit.fcpxml").path), \(file("edit.edl").path), and \(file("cuts.json").path)")
        if fm.fileExists(atPath: file("transcript.txt").path) { lines.append("- The transcript, with cut words in brackets: \(file("transcript.txt").path)") }
        return (lines + ["", "Read this for the format: \(format)"]).joined(separator: "\n")
    }
}
