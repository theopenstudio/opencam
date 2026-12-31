import Agents
import Assist
import Combine
import Document
import Foundation
import Ideas
import Interop
import Jobs

/// How any screen starts a job, like the box on Home.
///
///     if let block = model.jobs.block { show(block.text) } else { try model.jobs.start("Cut this into a short", takes: [movie]) }
@MainActor
protocol JobStarter: AnyObject {
    /// Why nothing can start now: the switch is off, or Claude Code isn't there. `text` says what to do. nil: it can.
    var block: JobEngine.Block? { get }
    /// Starts one job, or waits for its turn. Returns its id. Throws `JobTrouble`, in words for the person.
    /// `project`: nil takes the first take's, or Unsorted. `group`: the same word for jobs that belong together. `overlays`: the notes it is sent, so it can't finish with one left open and nobody told.
    @discardableResult func start(_ sentence: String, takes: [URL], more: [Job.Input], skill: Job.Skill?, project: URL?, group: String?, limit: Double?, overlays: Job.Overlays?) throws -> String
}

extension JobStarter {
    @discardableResult func start(_ sentence: String, takes: [URL] = [], more: [Job.Input] = [], skill: Job.Skill? = nil, project: URL? = nil, group: String? = nil, overlays: Job.Overlays? = nil) throws -> String {
        try start(sentence, takes: takes, more: more, skill: skill, project: project, group: group, limit: nil, overlays: overlays)
    }
}

/// All jobs, for the window. What it knows is read from the folders, and the engine does the work.
@MainActor
final class JobCenter: ObservableObject, JobStarter {
    nonisolated static let isOnKey = "agentsCanWork", atOnceKey = "jobsAtOnce"

    /// Newest first.
    @Published private(set) var all: [JobStore.Found] = []
    /// The folders were read at least once.
    @Published private(set) var isRead = false
    /// The page that is open.
    @Published private(set) var page: JobPage?
    @Published var problem: String?
    /// Why what was asked under Say what to change couldn't start. It shows there, until the next try.
    @Published private(set) var refused: (id: String, why: String)?
    @Published private(set) var isOn: Bool
    /// Bytes on the disk, all of them together. Counted when the list is looked at.
    @Published private(set) var bytes: Int64 = 0

    private(set) var engine: JobEngine?
    /// What is on the takes of the ones that make no video.
    let look = JobLook()
    /// Answers questions from Home.
    fileprivate var quick: QuickAsk?
    var liveEdit: AgentServer.LiveEdit?
    var canEditDirectly: Bool { defaults.object(forKey: "agentsCanCut") as? Bool ?? true }
    private let defaults: UserDefaults
    fileprivate let claude: @Sendable () -> URL?
    /// Makes a clip when nothing in the footage fits.
    let clips: ClipMaker
    private let footage: FootageSearching?
    private let history = JobHistory()
    private var training = TrainingFolder.standard
    private var watch: AnyCancellable?
    private var reading = false, readAgain = false
    private var wasRecording = false
    private var logged: (folder: URL?, jobs: [String: Job]) = (nil, [:])
    /// For tests: the logs being written.
    private(set) var logging: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, claude: @escaping @Sendable () -> URL? = { ClaudeCode.program }, clips: ClipMaker = .kie(), footage: FootageSearching? = JobCenter.library) {
        self.defaults = defaults
        self.clips = clips
        self.footage = footage
        self.claude = claude
        isOn = defaults.bool(forKey: Self.isOnKey)
        watch = NotificationCenter.default.publisher(for: AIActivity.changed).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    /// A test never asks the Footage on this Mac.
    nonisolated static var library: FootageSearching? { NSClassFromString("XCTestCase") == nil ? FootageRoom.searching : nil }

    /// Looks in this recordings folder from now on. What was working in the one before is stopped, and can be continued there.
    func use(_ root: URL, training: TrainingFolder = .standard, notes: URL = AgentNote.folder) {
        guard engine?.store.root != root else { return }
        let old = engine, defaults = Defaults(defaults), clips = clips, footage = footage, claude = claude
        close()
        all = []
        self.training = training
        let liveEdit = liveEdit
        var setup = JobEngine.Setup(isOn: { defaults.now.bool(forKey: Self.isOnKey) }, claude: claude, tools: { desk, takes in
            let server = AgentServer(library: { AgentLibrary(root: root) }, folder: notes, mayCut: { defaults.now.object(forKey: "agentsCanCut") as? Bool ?? true }, kit: { NoteKit.load(defaults.now) }, desk: { desk }, onlyTakes: takes, ideas: { ContentFolders.ideas(defaults.now) }, footage: footage, clips: clips, posts: .web(), gifs: .web(), sounds: .web(), web: .live(), opened: { try await EditorModel.laidOut($0) }, liveEdit: liveEdit, host: { Speaker.host(defaults.now) })
            return { await server.answer($0) }
        })
        setup.web = .live()
        setup.renew = { ClaudeCode.renewed(claude()) }
        setup.atOnce = { Self.atOnce(defaults.now) }
        setup.model = { AIRoute.planModel(.plan, defaults.now) ?? "opus" }
        setup.codex = CodexOverlays.ask
        setup.renderChat = { try await ChatGraphicRenderer.render($0, in: $1) }
        setup.resumeProblem = { OverlayRoute(defaults.now).retryProblem($0) }
        setup.skills = { ContentFolders.folder(ContentFolders.skills, defaults.now).map(KnowHow.skills)?.map { .init(name: $0.id, folder: $0.file.deletingLastPathComponent().path) } ?? [] }
        setup.config = {
            let url = Studio.folder(defaults.now)?.appendingPathComponent(Studio.config, isDirectory: true)
            return url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        }
        setup.lessons = { training.jobLessons($0) }
        setup.learn = { training.addJobLesson($1, skill: $0) }
        let engine = JobEngine(store: JobStore(root: root), setup: setup)
        quick?.stop()
        // Only to look: it can't cut, and its tools are a short list of their own.
        var asking = QuickAsk.Setup(claude: claude, tools: { show in
            let server = AgentServer(library: { AgentLibrary(root: root) }, folder: notes, mayCut: { false }, kit: { NoteKit.load(defaults.now) }, ideas: { ContentFolders.ideas(defaults.now) }, footage: footage, answering: show, host: { Speaker.host(defaults.now) })
            return { await server.answer($0) }
        })
        asking.selectedModel = { AIRoute.planModel(.plan, defaults.now) }
        asking.renew = { ClaudeCode.renewed(claude()) }
        quick = QuickAsk(asking)
        engine.changed = { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } } }
        engine.recording(wasRecording)
        self.engine = engine
        DispatchQueue.global(qos: .utility).async {
            old?.quit()
            engine.recover()
        }
        refresh()
    }

    private struct Defaults: @unchecked Sendable {
        let now: UserDefaults
        init(_ d: UserDefaults) { now = d }
    }

    nonisolated static func atOnce(_ defaults: UserDefaults) -> Int { min(max(defaults.object(forKey: atOnceKey) as? Int ?? 2, 1), 4) }

    // MARK: Reading

    func refresh() {
        guard let engine else { return }
        guard !reading else { readAgain = true; return }
        reading = true
        let store = engine.store, had = look.laid, history = history, training = training
        Task {
            let (found, laid) = await Task.detached(priority: .utility) { () -> ([JobStore.Found], [String: JobLaid]) in
                var all = history.read(store)
                let ratings = JobFeedback.read(training)
                for i in all.indices { all[i].job.feedback = ratings[all[i].id] ?? [] }
                return (all, Dictionary(uniqueKeysWithValues: all.filter { $0.job.activity == nil && $0.job.results.isEmpty }.compactMap { f in store.laid(f.job, had: had[f.id]).map { (f.id, $0) } }))
            }.value
            if self.engine === engine { look.take(laid) }
            if self.engine === engine, all != found { all = found }
            if !isRead { isRead = true }
            keepLogs(found)
            if let page, self.engine === engine {
                if let now = found.first(where: { $0.id == page.id }) { await page.read(now) } else { self.page = nil }
            }
            // Claude can say many things in a second.
            try? await Task.sleep(for: .milliseconds(120))
            reading = false
            if readAgain { readAgain = false; refresh() }
        }
    }

    /// Every job that ended has a page to read in the studio. Looked at again only when something about it changed.
    private func keepLogs(_ found: [JobStore.Found]) {
        guard let logs = Studio.folder(defaults)?.appendingPathComponent(Studio.logs, isDirectory: true) else { return }
        if logged.folder != logs { logged = (logs, [:]) }
        // Feedback belongs to Training only. Never keep it in the log cache or
        // regenerate a studio file just because a rating changed.
        let new = found.compactMap { found -> JobStore.Found? in
            guard found.job.state.isOver else { return nil }
            var copy = found
            copy.job.feedback = []
            return logged.jobs[copy.id] != copy.job ? copy : nil
        }
        guard !new.isEmpty else { return }
        for f in new { logged.jobs[f.id] = f.job }
        logging = Task.detached(priority: .utility) { [before = logging] in
            await before?.value
            // The folder may be on a disk that isn't there. The next time the app opens they are all looked at again.
            for f in new { _ = try? JobStory.write(f, in: logs) }
        }
    }

    /// Now and then, for what a session outside the app writes.
    func tick() {
        guard let engine else { return }
        refresh()
        engine.next()
    }

    func count() {
        let folders = all.map(\.folder)
        Task { bytes = await Task.detached(priority: .utility) { folders.reduce(0) { $0 + JobStore.size($1) } }.value }
    }

    func found(_ id: String) -> JobStore.Found? { all.first { $0.id == id } }

    /// The ones that work from this take, newest first. By its file's name, which stays the same wherever the take goes.
    func of(_ movie: URL) -> [JobStore.Found] { all.filter { $0.job.uses(movie) } }

    /// What the number in the sidebar says.
    var active: Int { all.filter { !$0.job.state.isOver }.count }

    /// Why this take must stay where it is for now.
    func busy(_ movie: URL) -> String? { all.contains { $0.job.state == .working && $0.job.activity == nil && !$0.job.outside && $0.job.uses(movie) } ? "A job is working on this take. Stop it first, in Jobs." : nil }
    func busy(project: URL) -> String? {
        all.contains { $0.job.state == .working && $0.job.activity == nil && !$0.job.outside && $0.project.standardizedFileURL.path == project.standardizedFileURL.path } ? "A job is working in this project. Stop it first, in Jobs." : nil
    }

    // MARK: The page

    /// Direct links need the full job with its review controls. The list previews logs.
    @Published private(set) var inspecting = false

    func open(_ id: String, inPanel: Bool = false) {
        inspecting = inPanel
        guard page?.id != id else { return }
        close()
        guard let found = found(id) ?? engine?.store.find(id) else { return }
        let new = JobPage(found)
        page = new
        Task { await new.read(found) }
    }

    func close() {
        page?.player.pause()
        page = nil
    }

    // MARK: What the person does

    var block: JobEngine.Block? { !isOn ? .off : claude() == nil ? .noClaude : nil }

    func turn(on: Bool) {
        defaults.set(on, forKey: Self.isOnKey)
        isOn = on
        guard let engine else { return }
        DispatchQueue.global(qos: .userInitiated).async { on ? engine.next() : engine.turnedOff() }
    }

    @discardableResult func start(_ sentence: String, takes: [URL], more: [Job.Input], skill: Job.Skill?, project: URL?, group: String?, limit: Double?, overlays: Job.Overlays?) throws -> String {
        guard let engine else { throw JobTrouble("Pick a recordings folder first.") }
        let inputs = takes.map { Job.Input(kind: .take, id: AgentLibrary.id($0), path: $0.path, title: (try? Edit.load(for: $0))?.title) } + more
        let place = project ?? takes.first.map { engine.store.project(of: $0) } ?? Package.url(TakeLibrary.inbox, in: engine.store.root)
        let found = try engine.start(.init(sentence: sentence, project: place, skill: skill, inputs: inputs, group: group, limit: limit, overlays: overlays))
        all.insert(found, at: 0)
        return found.id
    }

    private func attempt(_ body: (JobEngine) throws -> Void) {
        guard let engine else { return }
        do { try body(engine) } catch { problem = error.localizedDescription }
        refresh()
    }

    /// Stops what a feature runs. The app sets it.
    var stopRun: (String) -> Void = { _ in }
    func stop(_ id: String) { if found(id)?.job.activity != nil { stopRun(id) } else { attempt { $0.stop(id) } } }
    func answer(_ id: String, _ text: String) { attempt { try $0.answer(id, text) } }
    func answer(_ id: String, file: URL) { attempt { try $0.answer(id, file: file) } }
    func allow(_ id: String, _ yes: Bool) { attempt { try $0.allow(id, yes) } }
    func carryOn(_ id: String) { attempt { try $0.carryOn(id) } }
    /// true: Claude goes on with it.
    @discardableResult func change(_ id: String, _ text: String) -> Bool {
        refused = nil
        guard let engine else { refused = (id, "Pick a recordings folder first."); return false }
        do { try engine.change(id, text) } catch { refused = (id, error.localizedDescription) }
        refresh()
        return refused == nil
    }
    func approve(_ id: String) { attempt { try $0.approve(id) } }
    func rate(_ job: Job, version: Int?, good: Bool, note: String) throws {
        try JobFeedback(job, version: version, good: good, note: note).save(in: training)
        refresh()
    }

    func move(_ entry: JobFeedback, to stage: JobFeedback.Stage) {
        do { try entry.move(to: stage, in: training) } catch { problem = error.localizedDescription }
        refresh()
    }

    /// Only from a click that says so.
    func trash(_ id: String) {
        if let found = found(id), found.job.activity != nil {
            guard found.job.state.isOver else { return }
            do { try FileManager.default.trashItem(at: found.folder, resultingItemURL: nil) } catch { problem = error.localizedDescription }
            refresh()
        } else { attempt { _ = try $0.trash(id) } }
        if problem == nil, page?.id == id { close() }
    }

    // MARK: The app

    /// Renders wait while this is on.
    func recording(_ on: Bool) {
        guard on != wasRecording else { return }
        wasRecording = on
        look.isPaused = on
        engine?.recording(on)
    }

    /// Waits until every job's processes are gone.
    func quit() {
        quick?.quit()
        engine?.quit()
    }
}

extension JobCenter: QuickAnswerer {
    var answerBlock: JobEngine.Block? { claude() == nil ? .noClaude : nil }

    func ask(_ question: String, _ heard: @escaping @MainActor (QuickAsk.Event) -> Void) {
        guard let quick else { return heard(.end(wrong: "Pick a recordings folder first.")) }
        quick.start(question) { e in DispatchQueue.main.async { MainActor.assumeIsolated { heard(e) } } }
    }

    func stopAnswer() { quick?.stop() }
}

extension Job {
    func uses(_ movie: URL) -> Bool { inputs.contains { $0.kind == .take && $0.url.lastPathComponent == movie.lastPathComponent } }
}

extension AppModel {
    /// Often while it matters, seldom while nothing happens.
    func lookAtJobs() {
        jobTicks += 1
        if page == .jobs || jobs.active > 0 || jobTicks % 10 == 0 { jobs.tick() }
    }
}
