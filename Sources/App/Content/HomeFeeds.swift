import Agents
import AVFoundation
import Combine
import Foundation
import Ideas
import Interop
import Jobs

// What Home, Ideas, Skills and Styles get from Jobs and the Library. No list of their own: they look in `JobCenter` and `LibraryModel`.
// `ContentModel` holds its feeds weakly, so the app's model keeps these.

/// The jobs, as Home shows them.
@MainActor final class HomeJobs: JobsFeed {
    private let jobs: JobCenter, show: (String) -> Void
    private let different = PassthroughSubject<Void, Never>()
    private var watching: [AnyCancellable] = [], looked: [String: Made] = [:]

    /// What a finished round has in its folder. Read once for each round.
    private struct Made: Equatable { var note: String?, video: URL?, seconds: Double? }

    /// `show` opens a job's page.
    init(_ jobs: JobCenter, show: @escaping (String) -> Void) {
        self.jobs = jobs
        self.show = show
        watching = [jobs.$all.sink { [weak self] all in
            self?.look(all)
            self?.different.send()
        },
        jobs.look.$laid.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.wantFrames()
            self?.different.send()
        },
        jobs.look.$pictures.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.different.send() },
        jobs.$isOn.dropFirst().sink { [weak self] _ in self?.different.send() },
        jobs.$isRead.dropFirst().sink { [weak self] _ in self?.different.send() }]
    }

    var changed: AnyPublisher<Void, Never> { different.eraseToAnyPublisher() }

    /// Without a recordings folder there is nothing to read.
    var isRead: Bool { jobs.isRead || jobs.engine == nil }

    /// What needs an answer comes first: Home has room for two.
    var working: [HomeJob] {
        let now = Date(), open = jobs.all.map(\.job).filter { !$0.state.isOver }.sorted { $0.created < $1.created }
        return (open.filter { $0.state == .needsYou } + open.filter { $0.state != .needsYou }).map { Self.home($0, now) }
    }

    private static func home(_ j: Job, _ now: Date) -> HomeJob {
        var out = HomeJob(id: j.id, title: JobRow.title(j), doing: j.doing, needsYou: j.state == .needsYou, canStop: j.canStop)
        switch j.state {
        case .needsYou: out.doing = j.question?.text
        case .waiting: out.doing = "In line: \(JobRow.title(j))"
        default: (out.progress, out.started) = (j.progress, now - j.seconds(now))
        }
        return out
    }

    var toReview: [HomeResult] {
        jobs.all.filter { $0.job.state == .toReview }.sorted { ($0.job.ended ?? $0.job.created) > ($1.job.ended ?? $1.job.created) }.map { f in
            let made = looked[Self.key(f)]
            return HomeResult(id: f.id, title: JobRow.title(f.job, jobs.look.laid[f.id]), note: jobs.look.laid[f.id].map { "\(JobRow.title(f.job, $0)): \($0.words)." } ?? made?.note, version: f.job.results.last?.version, seconds: made?.seconds, picture: made?.video, frame: jobs.look.pictures[f.id])
        }
    }

    /// Home has room for two.
    private func wantFrames() { for r in toReview.prefix(2) { jobs.look.want(r.id) } }

    func last(skill: String) -> [PastJob] {
        jobs.all.map(\.job).filter { $0.skillsUsed.contains { $0.lowercased() == skill.lowercased() } && $0.started != nil }
            .map { PastJob(id: $0.id, title: JobRow.title($0), date: $0.started ?? $0.created) }.sorted { $0.date > $1.date }
    }

    func stop(_ id: String) { jobs.stop(id) }
    func open(_ id: String) { show(id) }

    // MARK: What was made

    private static func key(_ f: JobStore.Found) -> String { "\(f.id) \(f.job.results.last?.version ?? 0)" }

    private func look(_ all: [JobStore.Found]) {
        let new = all.filter { $0.job.state == .toReview && looked[Self.key($0)] == nil }
        for f in new {
            looked[Self.key(f)] = Made()
            Task { [weak self] in
                let made = await Task.detached(priority: .utility) { await Self.made(f) }.value
                guard let self, looked[Self.key(f)] != made else { return }
                looked[Self.key(f)] = made
                different.send()
            }
        }
    }

    nonisolated private static func made(_ f: JobStore.Found) async -> Made {
        var out = Made(note: (try? String(contentsOf: f.summary, encoding: .utf8)).flatMap(sentence))
        guard let result = f.job.results.last else { return out }
        out.video = JobPage.video(in: JobStore(root: f.project.deletingLastPathComponent()).place(of: result, in: f))
        if let video = out.video { out.seconds = try? await AVURLAsset(url: video).load(.duration).seconds }
        return out
    }

    /// The first words of a summary that aren't a heading, without its Markdown.
    nonisolated static func sentence(_ summary: String) -> String? {
        let told = summary.components(separatedBy: "\n## Could not do\n")[0]
        guard let line = told.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty && !$0.hasPrefix("#") }) else { return nil }
        let plain = line.replacingOccurrences(of: #"^([-*+]|\d+\.)\s+"#, with: "", options: .regularExpression)
        return (try? AttributedString(markdown: plain)).map { String($0.characters) } ?? plain
    }
}

/// Starts jobs with what the person picked in one of these rooms.
@MainActor final class HomeStarter: AskStarter {
    private let jobs: JobCenter, take: (String) -> URL?, clip: (String) -> LibraryClip?

    /// `take` finds one by its file's name, `clip` by its id in the Library.
    init(_ jobs: JobCenter, take: @escaping (String) -> URL?, clip: @escaping (String) -> LibraryClip?) {
        (self.jobs, self.take, self.clip) = (jobs, take, clip)
    }

    var block: JobEngine.Block? { jobs.block }

    func start(_ ask: JobAsk) throws {
        var more: [Job.Input] = [], takes = (ask.idea?.linked[.takes] ?? []).compactMap(take)
        for a in ask.attached {
            switch a.kind {
            case let .take(movie):
                guard FileManager.default.fileExists(atPath: movie.path) else { throw JobTrouble("\(a.title) isn't there any more. Take it off, or pick another.") }
                if !takes.contains(movie) { takes.append(movie) }
            case let .clip(id):
                guard let c = clip(id) else { throw JobTrouble("\(a.title) isn't in your Library any more. Take it off, or pick another.") }
                guard let file = c.plays else { throw JobTrouble("\(a.title) is on a drive that isn't plugged in\(c.drive.map { ": \($0)" } ?? "").") }
                more.append(.init(kind: .clip, id: c.id, path: file.path, title: c.label))
            case let .file(url):
                guard FileManager.default.fileExists(atPath: url.path) else { throw JobTrouble("\(a.title) isn't there any more. Take it off, or pick another.") }
                more.append(.init(kind: .file, path: url.path, title: a.title))
            }
        }
        let has = Set(more.compactMap(\.id))
        if let idea = ask.idea {
            more.append(.init(kind: .idea, id: idea.id, path: idea.file.path, title: idea.title))
            // A script can be in a file beside it.
            if let folder = idea.folder { more += idea.scriptFiles.map { .init(kind: .file, path: folder.appendingPathComponent($0).path, title: $0) } }
            more += (idea.linked[.clips] ?? []).filter { !has.contains($0) }.compactMap(clip).compactMap { c in c.plays.map { .init(kind: .clip, id: c.id, path: $0.path, title: c.label) } }
        }
        if let style = ask.style { more.append(.init(kind: .file, path: style.file.path, title: style.name)) }
        var overlays: Job.Overlays?
        if let model = ask.codexModel {
            guard ask.skill != nil, takes.count == 1, more.isEmpty else { throw JobTrouble("Choose one take and a skill for ChatGPT.") }
            var request = Job.Overlays()
            request.codexModel = model
            request.skillEdit = true
            overlays = request
        }
        try jobs.start(ask.sentence, takes: takes, more: more,
                       skill: ask.skill.map { .init(name: $0.id, folder: $0.file.deletingLastPathComponent().path) }, overlays: overlays)
    }
}

/// The Library, as Home and Ideas show it.
@MainActor final class HomeLibrary: LibraryFeed {
    /// Filmed longer ago than this isn't new.
    static let days = 30.0

    private let library: LibraryModel, now: () -> Date, take: (String) -> TakeItem?, show: (String, Double?) -> Void
    private let different = PassthroughSubject<Void, Never>()
    private var watching: [AnyCancellable] = [], all: [HomeClip] = []
    private(set) var since: Date?

    /// `take` finds one by its id, `show` opens a clip or a take.
    init(_ library: LibraryModel, now: @escaping () -> Date = Date.init, take: @escaping (String) -> TakeItem? = { _ in nil }, show: @escaping (String, Double?) -> Void) {
        (self.library, self.now, self.take, self.show) = (library, now, take, show)
        watching = [library.$list.combineLatest(library.$now).sink { [weak self] list, now in
            self?.look(list, now)
            self?.different.send()
        }, library.$state.removeDuplicates().sink { [weak self] _ in self?.different.send() }]
    }

    var changed: AnyPublisher<Void, Never> { different.eraseToAnyPublisher() }
    var isRead: Bool { library.state == .ready || library.state == .alone }
    var newest: [HomeClip] { all }
    var total: Int? { isRead ? library.count(.all) : nil }
    /// How many of the new ones Home's side panel shows.
    static let shown = 3

    func clip(_ id: String) -> HomeClip? { library.clip(id).flatMap { library.isOut($0) ? nil : Self.home($0) } ?? take(id).map(HomeClip.init) }
    func open(_ id: String, at: Double?) { show(id, at) }

    /// Archives are left out, and what is on a drive that isn't plugged in. Takes too: they are in the Cutting room, and have their own line on Home.
    private func look(_ list: LibraryList, _ plugged: FootageNow) {
        let from = now() - Self.days * 86_400
        let new = (list.clips + list.elsewhere).filter { !$0.isTake && LibraryModel.archive($0) == nil && !LibraryModel.isOut($0, plugged) && $0.filmed.map { $0 > from } ?? false }.sorted { ($0.filmed ?? from, $1.id) > ($1.filmed ?? from, $0.id) }.prefix(6)
        all = new.map(Self.home)
        since = new.prefix(Self.shown).last?.filmed
    }

    private static func home(_ c: LibraryClip) -> HomeClip { .init(id: c.id, title: c.label, seconds: c.length > 0 ? c.length : nil, picture: c.picture ?? c.plays, take: c.isTake ? c.file : nil) }
}

extension HomeClip {
    init(_ t: TakeItem) { self.init(id: AgentLibrary.id(t.movie), title: t.title, seconds: t.length > 0 ? t.length : nil, picture: t.movie, take: t.movie) }
}

extension AppModel {
    /// Gives Home, Ideas, Skills and Styles the jobs and the Library.
    func joinContent() {
        let feed = HomeJobs(jobs) { [weak self] in self?.openJob($0) }
        let starter = HomeStarter(jobs, take: { [weak self] name in self?.library.takes.first { $0.name == name }?.movie }, clip: { [weak self] in self?.footageRoom.clip($0) })
        let clips = HomeLibrary(footageRoom, take: { [weak self] in self?.take(id: $0) }) { [weak self] in self?.openClip($0, at: $1) }
        contentFeeds = [feed, starter, clips]
        (content.jobs, content.starter, content.library, content.answerer) = (feed, starter, clips, jobs)
    }

    /// A take by the id AI programs know it by.
    func take(id: String) -> TakeItem? { library.takes.first { AgentLibrary.id($0.movie) == id } }

    /// A clip in the Library, or a take in the Cutting room.
    func openClip(_ id: String, at time: Double? = nil) {
        if footageRoom.clip(id) == nil, let take = take(id: id) {
            openEditor(take)
            if let time, let edit, edit.take.id == take.id { edit.seek(source: time) }
            return
        }
        go(.all)
        if page == .all, edit == nil || looking != nil { footageRoom.openClip(id, at: time) }
    }
}
