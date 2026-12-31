import Document
import Foundation

/// Runs the jobs: who is next, how many at once, who may render, and what happens when one is stopped, asks, or is done.
/// All it knows is in the folders, so a restart loses nothing.
package final class JobEngine: @unchecked Sendable {
    package struct Setup {
        /// The switch, off until the person turns it on.
        package var isOn: @Sendable () -> Bool
        /// Claude Code. nil: it isn't there.
        package var claude: @Sendable () -> URL?
        package var atOnce: @Sendable () -> Int = { 2 }
        package var model: @Sendable () -> String = { "opus" }
        /// Structured overlay planner, with no access to the job folder or shell.
        package var codex: OverlayPlanner.Ask?
        package var renderChat: (@Sendable (OverlayPlanner.Graphic, URL) async throws -> String)?
        package var resumeProblem: @Sendable (Job) -> String? = { _ in nil }
        /// More that a job may read, like the folder with the person's skills.
        package var readable: @Sendable () -> [URL] = { [] }
        /// The person's skills, for a job where Claude picks one.
        package var skills: @Sendable () -> [Job.Skill] = { [] }
        /// What the person said before about work with this skill.
        package var lessons: @Sendable (String) -> [String] = { _ in [] }
        /// The folder with how the person sounds and their rules, if they have one.
        package var config: @Sendable () -> URL? = { nil }
        package var learn: @Sendable (_ skill: String, _ text: String) -> Void = { _, _ in }
        /// Answers the job's tools. `takes`: the only ones it may change.
        package var tools: @Sendable (_ desk: JobDesk, _ takes: Set<String>) -> JobPhone.Answer
        package var home = FileManager.default.homeDirectoryForCurrentUser
        /// How long Claude gets to end its turn after it asked or finished.
        package var patience = 45.0
        /// Downloads from any place on the internet. nil: only the short list.
        package var web: JobWeb?
        /// Has Claude Code sign in anew with what it has. Waits for it. false: it couldn't, so the person has to.
        package var renew: @Sendable () -> Bool = { false }
        /// Only for tests: another place than Anthropic's.
        package var instead: (port: UInt16, environment: [String: String])?

        package init(isOn: @escaping @Sendable () -> Bool, claude: @escaping @Sendable () -> URL?, tools: @escaping @Sendable (JobDesk, Set<String>) -> JobPhone.Answer) {
            self.isOn = isOn
            self.claude = claude
            self.tools = tools
        }
    }

    /// Why nothing can start, in words for the person.
    package enum Block: Equatable {
        case off, noClaude
        package var text: String {
            switch self {
            case .off: "Turn on Let Claude work in the background to start jobs from here."
            case .noClaude: "This needs Claude Code on this Mac. Install it and sign in, then try again."
            }
        }
    }

    private final class Run: @unchecked Sendable {
        let folder: URL, id: String, since = Date()
        var process: JobProcess?
        var planner: Task<Void, Never>?
        /// Why it ends, if it isn't by itself. The first one counts.
        var why: Why?
        let done = DispatchGroup()
        init(_ found: JobStore.Found) {
            folder = found.folder
            id = found.id
            done.enter()
        }
        enum Why: Equatable { case stopped(String), signal(JobDesk.Signal) }
    }

    package let store: JobStore
    package let setup: Setup
    /// Something changed in this job's folder, or in all of them. From any thread.
    package var changed: @Sendable (String?) -> Void = { _ in }

    private let lock = NSRecursiveLock()
    private var runs: [String: Run] = [:]
    private var closing = false
    private var turn = RenderTurn()
    private let watch = RenderTurn.Watch()
    private var isRecording = false
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "jobs", qos: .utility)

    package init(store: JobStore, setup: Setup) {
        self.store = store
        self.setup = setup
    }

    package var block: Block? { !setup.isOn() ? .off : setup.claude() == nil ? .noClaude : nil }

    // MARK: What the person does

    @discardableResult package func start(_ r: JobRequest, by: String = "You") throws -> JobStore.Found {
        if let block, !(block == .noClaude && r.overlays?.codexModel != nil && setup.codex != nil) { throw JobTrouble(block.text) }
        let sentence = r.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { throw JobTrouble("Say what you want to make.") }
        var job = Job(sentence: sentence, skill: r.skill, inputs: r.inputs, group: r.group, by: by)
        if let limit = r.limit, limit.isFinite, limit >= 0 { job.money.limit = limit }
        job.overlays = r.overlays
        let found = try store.make(job, in: r.project)
        try? JobLog.add(.init(.note, sentence, at: job.created), to: found.log)
        changed(job.id)
        next()
        return found
    }

    /// Works whatever it's doing. What it made is kept, and only its own processes end.
    package func stop(_ id: String) { stop(id, "Stopped by you") }

    private func stop(_ id: String, _ why: String) {
        let run = lock.withLock { () -> Run? in
            guard let run = runs[id] else { return nil }
            if run.why == nil || run.why.map({ if case .signal(.ask) = $0 { true } else { false } }) == true { run.why = .stopped(why) }
            return run
        }
        if let run {
            lock.withLock { run.planner?.cancel() }
            queue.async { _ = JobProcess.end(run.id) }
            return
        }
        guard let found = store.find(id) else { return }
        var did = false
        _ = try? JobStore.change(found.folder) { job in
            guard !job.state.isOver else { return }
            job.over(.stopped, doing: Self.stopped(why, job, found.folder))
            if job.next == nil { job.next = .init(.carryOn) }
            did = true
        }
        if did { try? JobLog.add(.init(.state, why), to: found.log) }
        changed(id)
        next()
    }

    private static func stopped(_ why: String, _ job: Job, _ folder: URL) -> String {
        let files = JobStore.files(folder).filter { !JobStore.kept.contains($0.path) }.count, s = Int(job.seconds())
        return why + (s >= 60 ? " after \(s / 60) minute\(s < 120 ? "" : "s")" : s > 0 ? " after \(s) second\(s == 1 ? "" : "s")" : "") + ". " + (files == 0 ? "Nothing was made yet." : "\(files) file\(files == 1 ? "" : "s") kept.")
    }

    private func again(_ id: String, from: Set<Job.State>, _ body: (inout Job) -> Job.Next, log: JobStep) throws {
        if let block, !(block == .noClaude && store.find(id)?.job.overlays?.codexModel != nil && setup.codex != nil) { throw JobTrouble(block.text) }
        guard let found = store.find(id) else { throw JobTrouble("The job isn't there anymore.") }
        if let reason = setup.resumeProblem(found.job) { throw JobTrouble(reason) }
        guard !found.job.outside || found.job.state == .needsYou else { throw JobTrouble("This job runs in a session outside the app. Go on there.") }
        try JobStore.change(found.folder) { job in
            guard from.contains(job.state) else { throw JobTrouble("The job isn't waiting for that anymore.") }
            let next = body(&job)
            if job.outside {
                job.question = nil
                job.state = .working
                job.started = Date()
                job.next = next
            } else { job.again(next) }
        }
        try? JobLog.add(log, to: found.log)
        changed(id)
        next()
    }

    package func answer(_ id: String, _ text: String) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw JobTrouble("Type an answer.") }
        try again(id, from: [.needsYou], { job in
            // It may ask for something no note does.
            job.overlays?.whole = true
            return .init(.answer, text)
        }, log: .init(.answer, "You said: \(JobStep.clipped(text))", asked: text))
    }

    /// A file the person picked. The job may read it from then on.
    package func answer(_ id: String, file: URL) throws {
        try again(id, from: [.needsYou], { job in
            job.inputs.append(.init(kind: .file, path: file.path, title: file.lastPathComponent))
            return .init(.answer, "Here is a file: \(file.path)")
        }, log: .init(.answer, "You gave it \(file.lastPathComponent)", asked: file.path))
    }

    package func allow(_ id: String, _ yes: Bool) throws {
        var limit = 0.0
        try again(id, from: [.needsYou], { job in
            guard let asked = job.question?.limit, yes else { return .init(.answer, "No, don't spend more. Go on without it, and say in the summary what is missing.") }
            if job.question?.unpriced == true {
                job.money.unpriced = (job.money.unpriced ?? 0) + 1
                return .init(.answer, "Yes, you may make that one clip, also without knowing its price. Call make_clip again.")
            }
            limit = (asked * 100).rounded(.up) / 100
            job.money.limit = max(job.money.limit, limit)
            return .init(.answer, "Yes. This job may spend \(JobDesk.money(job.money.limit)) on paid tools in all. Ask with may_spend again before you use it, or call make_clip again if it was about that.")
        }, log: .init(.answer, yes ? "You allowed more for paid tools" : "You said no to more money"))
    }

    /// Goes on where it was.
    package func carryOn(_ id: String) throws {
        try again(id, from: [.stopped, .failed], { $0.next ?? .init(.carryOn) }, log: .init(.note, "Continue"))
    }

    /// Another version. What the person says is also kept for the next time this skill is used.
    package func change(_ id: String, _ text: String) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw JobTrouble("Say what to change.") }
        var skill: String?
        // A job from before the app kept count, or one that was asked for something else and laid things anyway.
        let laid = store.find(id).flatMap { $0.job.results.isEmpty ? store.laid($0.job) : nil }
        try again(id, from: [.toReview, .done, .stopped, .failed], { job in
            skill = job.skill?.name
            job.changes.append(.init(text))
            if job.results.isEmpty, job.overlays == nil, laid != nil || job.isFromOverlays { job.overlays = .init() }
            return .init(.change, text)
        }, log: .init(.note, "You said: \(JobStep.clipped(text))", asked: text))
        if let skill { setup.learn(skill, text) }
    }

    /// The person looked at it.
    package func approve(_ id: String) throws {
        guard let found = store.find(id) else { return }
        try JobStore.change(found.folder) { if $0.state == .toReview { $0.state = .done } }
        changed(id)
    }

    package func trash(_ id: String) throws -> URL? {
        guard let found = store.find(id) else { return nil }
        guard lock.withLock({ runs[id] == nil }) else { throw JobTrouble("Stop the job first.") }
        defer { changed(nil) }
        return try JobStore.trash(found)
    }

    // MARK: Who is next

    /// Starts what may start. The oldest first. One that waits for the person doesn't hold up the others.
    package func next() {
        lock.withLock {
            guard !closing, setup.isOn() else { return }
            let canClaude = setup.claude() != nil
            let most = max(1, setup.atOnce())
            guard runs.count < most else { return }
            let line = store.all().filter { (canClaude || ($0.job.overlays?.codexModel != nil && setup.codex != nil)) && $0.job.state == .waiting && !$0.job.outside && runs[$0.id] == nil }.sorted { ($0.job.queued, $0.id) < ($1.job.queued, $1.id) }
            for found in line.prefix(most - runs.count) {
                // Another copy of the app could be looking too: only one gets it.
                var mine = false
                guard let now = try? JobStore.change(found.folder, { job in
                    guard job.state == .waiting else { return }
                    mine = true
                    job.state = .working
                    job.owner = .me
                    job.started = Date()
                    job.ended = nil
                    job.doing = "Getting ready"
                }), mine else { continue }
                let run = Run(now)
                runs[now.id] = run
                beat()
                Thread.detachNewThread { [self] in work(now, run) }
                changed(now.id)
            }
        }
    }

    /// After a start: what was working when the app ended is stopped, and can be continued. What waited still does.
    package func recover() {
        for found in store.all() where [.working, .needsYou].contains(found.job.state) {
            if let owner = found.job.owner, owner != .me, owner.isThere { continue }
            if lock.withLock({ runs[found.id] != nil }) { continue }
            if found.job.outside {
                guard found.job.owner != nil else { continue }
            } else {
                guard found.job.state == .working else { continue }
                // Nothing of it goes on without the app looking.
                JobProcess.end(found.id)
            }
            let why = found.job.outside ? "The session it ran in was closed" : "OpenCam was closed"
            _ = try? JobStore.change(found.folder) { job in
                // The time since then isn't work.
                if job.state == .working { job.started = nil }
                job.over(.stopped, doing: Self.stopped(why, job, found.folder))
                if !job.outside { job.next = job.next ?? .init(.carryOn) }
            }
            try? JobLog.add(.init(.state, why), to: found.log)
        }
        changed(nil)
        next()
    }

    /// Ends all of them, and waits until they are. They can be continued.
    package func quit() { end("OpenCam was closed", forGood: true) }
    package func turnedOff() { end("Background work was turned off", forGood: false) }

    private func end(_ why: String, forGood: Bool) {
        let all = lock.withLock { () -> [Run] in
            closing = true
            for r in runs.values where r.why == nil { r.why = .stopped(why); r.planner?.cancel() }
            return Array(runs.values)
        }
        DispatchQueue.concurrentPerform(iterations: all.count) { JobProcess.end(all[$0].id, grace: 1) }
        for r in all { _ = r.done.wait(timeout: .now() + 5) }
        if !forGood { lock.withLock { closing = false } }
    }

    /// Stop closes the editor immediately, even while the Claude process is exiting.
    package func acceptsLiveEdit(_ folder: URL) -> Bool {
        lock.withLock {
            guard let run = runs[folder.lastPathComponent] else { return false }
            return run.folder == folder && run.why == nil && !closing
        }
    }

    package var working: [String] { lock.withLock { runs.values.sorted { $0.since < $1.since }.map(\.id) } }

    // MARK: Renders

    /// A recording is more important than any render.
    package func recording(_ on: Bool) {
        lock.withLock { isRecording = on }
        queue.async { self.look() }
    }

    private func beat() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.25, repeating: 0.25, leeway: .milliseconds(20))
        t.setEventHandler { [weak self] in self?.look() }
        t.resume()
        timer = t
    }

    private func look() {
        let (all, on) = lock.withLock { (runs.values.sorted { $0.since < $1.since }, isRecording) }
        if all.isEmpty {
            lock.withLock {
                guard runs.isEmpty else { return }
                timer?.cancel()
                timer = nil
                turn = RenderTurn()
            }
            return
        }
        // Claude itself only thinks.
        let own = Set(all.compactMap { $0.process?.pid })
        let pids = JobSandbox.processes(all.map(\.id)).mapValues { $0.filter { !own.contains($0) } }
        let moves = turn.look(watch.look(pids), order: all.map(\.id), recording: on)
        for p in moves.hold { kill(p, SIGSTOP) }
        for p in moves.go { kill(p, SIGCONT) }
        for r in all where moves.waiting.contains(r.id) || moves.going.contains(r.id) {
            let waits = moves.waiting.contains(r.id), text = waits ? (on ? "Its render waits until the recording is over" : "Its render waits for another job's") : "Rendering"
            _ = try? JobStore.change(r.folder) { if $0.state == .working { $0.doing = text } }
            try? JobLog.add(.init(.state, text), to: r.folder.appendingPathComponent(JobStore.log))
            changed(r.id)
        }
    }

    static func recipe(_ skill: Job.Skill, in registry: [Job.Skill]) throws -> String {
        let issue = JobTrouble("Choose an available skill with a readable SKILL.md up to 64 KB.")
        guard registry.contains(skill), let folder = skill.folder else { throw issue }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("SKILL.md")
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
              size > 0, size <= 65536 else { throw issue }
        let data = try Data(contentsOf: url)
        guard data.count <= 65536, let text = String(data: data, encoding: .utf8) else { throw issue }
        return text
    }

    // MARK: One round

    private func work(_ found: JobStore.Found, _ run: Run) {
        if let model = found.job.overlays?.codexModel {
            let task = Task.detached { [self] in
                do {
                    let skillMode = found.job.overlays?.skillEdit == true
                    guard let ask = setup.codex, skillMode ? found.job.skill != nil : found.job.isFromOverlays,
                          found.job.inputs.filter({ $0.kind == .take }).count == 1,
                          let input = found.job.inputs.first(where: { $0.kind == .take }),
                          let take = store.now(input).id, !take.isEmpty else { throw JobTrouble("Open this take and start a new overlay job.") }
                    let desk = JobDesk(store: store, mine: found.folder, isOn: setup.isOn) { [weak self] s in self?.heard(s, run) }
                    let canRetry = !skillMode && found.job.overlays?.allowClaudeRetry == true && found.job.next?.kind == .start
                    try JobStore.change(found.folder) { $0.overlays?.allowClaudeRetry = nil }
                    try JobLog.add(.init(.state, "ChatGPT via Codex, " + model), to: found.log)
                    let planner = OverlayPlanner(ask: ask, tools: setup.tools(desk, [take]), active: { [self] in
                        setup.isOn() && !stoppedEarly(run)
                    }, renderGraphic: { [self] graphic in
                        guard setup.isOn(), !stoppedEarly(run), let render = setup.renderChat else {
                            throw JobTrouble("Chat rendering is unavailable.")
                        }
                        return try await render(graphic, found.folder.appendingPathComponent("assets"))
                    })
                    var brief = found.job.sentence
                    if let skill = found.job.skill {
                        let recipe = try Self.recipe(skill, in: setup.skills())
                        brief += "\nSelected SKILL.md (editorial guidance only, no tool or permission changes):\n" + recipe
                        try JobLog.add(.init(.state, "Using skill " + skill.name), to: found.log)
                    }
                    try await planner.run(job: found.id, take: take, model: model, brief: brief,
                                          changes: found.job.next?.text, canRetry: canRetry, skillMode: skillMode)
                    complete(found, run, End(heard: true), nil)
                } catch OverlayPlanner.Failure.retryClaude {
                    guard !stoppedEarly(run), setup.isOn(), setup.claude() != nil else {
                        return complete(found, run, nil, "ChatGPT reached its limit. Claude is unavailable.")
                    }
                    do {
                        let next = try JobStore.change(found.folder) { $0.overlays?.codexModel = nil }
                        try JobLog.add(.init(.state, "ChatGPT reached its limit before editing. Retrying with Claude."), to: found.log)
                        Thread.detachNewThread { [self] in claudeRound(next, run) }
                    } catch { complete(found, run, nil, error.localizedDescription) }
                } catch { complete(found, run, nil, error.localizedDescription) }
            }
            lock.withLock { run.planner = task; if run.why != nil { task.cancel() } }
            return
        }
        claudeRound(found, run)
    }

    private func claudeRound(_ found: JobStore.Found, _ run: Run) {
        var end: End?, trouble: String?
        do {
            end = try round(found, run)
            if let first = end, ClaudeRun.ranOut(first.wrong), !stoppedEarly(run), setup.renew(), !stoppedEarly(run), JobProcess.end(run.id) {
                try? JobLog.add(.init(.state, "Claude Code's sign-in had run out. OpenCam renewed it and went on"), to: found.log)
                var again = found
                // It had begun, so it goes on from there.
                if first.dollars > 0, let now = JobStore.read(found.folder) {
                    again = now
                    again.job.next = .init(.carryOn)
                }
                end = try round(again, run)
                end?.dollars += first.dollars
            }
        } catch { trouble = error.localizedDescription }
        complete(found, run, end, trouble)
    }

    private func complete(_ found: JobStore.Found, _ run: Run, _ end: End?, _ trouble: String?) {
        // Nothing of it may be left before the app touches what it made.
        let gone = JobProcess.end(run.id)
        settle(found, run, end, gone ? trouble : "A part of the job didn't end. Restart your Mac to be sure.", gone)
        lock.withLock { _ = runs.removeValue(forKey: run.id) }
        run.done.leave()
        changed(run.id)
        next()
    }

    private struct End { var text = "", wrong: String?, dollars = 0.0, heard = false }

    private func settle(_ found: JobStore.Found, _ run: Run, _ end: End?, _ trouble: String?, _ gone: Bool) {
        let why = lock.withLock { run.why }
        var kind = found.job.skill?.name ?? "claude", title: String?, finished = false
        if case let .signal(.finish(k, t)) = why { (kind, title, finished) = (k.isEmpty ? kind : k, t, true) }
        var made: Job.Result?, problem = trouble
        let now = JobStore.read(found.folder) ?? found
        // It just stopped talking. What it laid was never looked at, or a note is still open and nobody was told.
        if !finished, why == nil, problem == nil, end?.wrong == nil, JobDesk.unfinished(now.job, said: false) != nil {
            problem = now.job.overlays?.unseen.isEmpty == false ? "It ended before it checked its overlays on your video. They are on the take. Click Continue to let it look and finish." : "It ended before it did all your notes. What it said is beside this. Click Continue to let it go on."
            // What it said last may be the reason.
            if let text = end?.text, !text.isEmpty { try? JobDesk.write(summary: text, couldNot: JobDesk.leftOver(now.job), to: now) }
        }
        if gone, finished || (why == nil && problem == nil && end?.wrong == nil) {
            do { made = try JobStore.publish(now, kind: kind, title: title) } catch { problem = error.localizedDescription }
            if !finished, let text = end?.text, !text.isEmpty { try? JobDesk.write(summary: text, couldNot: nil, to: now) }
        }
        var said = ""
        _ = try? JobStore.change(found.folder) { job in
            job.money.claude += end?.dollars ?? 0
            if let made { job.results.append(made) }
            // Started again after this, it says something else than the first time.
            let heard = job.session != nil
            switch why {
            case let .stopped(text)?:
                job.over(.stopped, doing: Self.stopped(text, job, found.folder))
                job.next = heard ? .init(.carryOn) : job.next
                said = text
            case let .signal(.ask(q))? where gone:
                job.needs(q)
                job.next = nil
                said = "Waiting for you"
            default:
                if let problem = problem ?? (finished ? nil : end?.wrong ?? (end?.heard == true ? nil : "Claude Code ended without an answer.")) {
                    job.over(.failed, doing: ClaudeRun.plain(problem))
                    job.next = heard ? .init(.carryOn) : job.next
                    said = ClaudeRun.plain(problem)
                } else {
                    job.over(.toReview, doing: nil)
                    job.next = nil
                    said = made.map { "Made version \($0.version)" } ?? "Finished"
                }
            }
        }
        try? JobLog.add(.init(.state, said), to: found.log)
    }

    /// What the job may read: its takes' media folder and exports in a project, its clips, the skill and the ones beside it. Without a skill, all of the person's.
    /// A take in an ordinary folder isn't here: only its own files are opened, see `JobSandbox.takes`.
    private func readable(_ job: Job) -> [URL] {
        var out = setup.readable() + [setup.config()].compactMap { $0 }
        for i in job.inputs {
            if i.kind == .take {
                if job.overlays?.liveRequest != nil { out.append(i.url); continue }
                guard Package.of(i.url) != nil else { continue }
                out.append(i.url.deletingLastPathComponent())
                out.append(JobStore.exports(of: i.url))
            } else { out.append(i.url) }
        }
        for skill in job.skill.map({ [$0] }) ?? setup.skills() {
            guard let folder = skill.folder, let real = JobSandbox.real(URL(fileURLWithPath: folder)) else { continue }
            let skill = URL(fileURLWithPath: real), above = skill.deletingLastPathComponent()
            // Skills use each other's scripts.
            let read = above.lastPathComponent == "skills" ? above : skill
            if !out.contains(read) { out.append(read) }
        }
        return out
    }

    private func round(_ found: JobStore.Found, _ run: Run) throws -> End {
        let fm = FileManager.default, folder = found.folder
        var job = found.job
        job.inputs = job.inputs.map(store.now)
        if job.inputs != found.job.inputs {
            let now = job.inputs, was = found.job.inputs
            try JobStore.change(folder) { j in
                j.inputs = now
                for (a, b) in zip(was, now) where a != b { if let id = b.id { j.overlays?.moved(b.url.deletingPathExtension().lastPathComponent, to: id) } }
            }
        }
        if let gone = job.inputs.first(where: { $0.kind == .take && !fm.fileExists(atPath: $0.path) }) { throw JobTrouble("The take \(gone.title ?? gone.url.deletingPathExtension().lastPathComponent) isn't there anymore.") }
        guard let program = setup.claude(), let claude = JobSandbox.real(program).map({ URL(fileURLWithPath: $0) }) else { throw JobTrouble(Block.noClaude.text) }
        let app = folder.appendingPathComponent(".app")
        for name in ["work", "assets", "result", ".app", ".session", ".home", ".tmp"] {
            let url = folder.appendingPathComponent(name)
            // Something else by that name was put there.
            if let type = (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType, type != .typeDirectory { throw JobTrouble("The job's folder isn't as it should be: \(name).") }
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }

        // A short path, because a socket's can't be long. Outside the job's folder, so a job can't put another in its place.
        let phones = URL(fileURLWithPath: "/private/tmp/ftc-\(UUID().uuidString.prefix(12).lowercased())")
        guard mkdir(phones.path, 0o700) == 0 else { throw JobTrouble("The job's tools couldn't be set up, so nothing was started.") }
        defer { try? fm.removeItem(at: phones) }
        let desk = JobDesk(store: store, mine: folder, isOn: setup.isOn) { [weak self] s in self?.heard(s, run) }
        let takes = Set(job.inputs.filter { $0.kind == .take }.compactMap(\.id)), tools = setup.tools
        let phone = try JobPhone(at: phones.appendingPathComponent("s")) { tools(desk, takes) }
        defer { phone.close() }

        let asked = Seen()
        let refused: @Sendable (String) -> Void = { [weak self] place in
            guard asked.isNew(place) else { return }
            try? JobLog.add(.init(.tool, "Tried to reach \(JobStep.clipped(place, 80)), which jobs can't", wrong: true), to: found.log)
            self?.changed(run.id)
        }
        let got = Seen(), more = setup.web
        let web: JobDoor.Web? = more.map { more in
            { [weak self] url in
                let began = Date(), file = try await more.get(url)
                // Every address is kept. In the steps one for each place is enough.
                try? JobLines.add(Data((url.absoluteString + "\n").utf8), to: app.appendingPathComponent("web.txt"))
                if got.isNew(url.host ?? "") {
                    try? JobLog.add(.init(.tool, "Downloaded from \(url.host ?? "the web")", asked: url.absoluteString, got: "\(file.type), \(file.size) bytes", seconds: Date().timeIntervalSince(began), from: url.absoluteString, tool: "download", location: "OpenCam"), to: found.log)
                    self?.changed(run.id)
                }
                return file
            }
        }
        let front = try JobDoor(JobDoor.claude, refused: { _ in }), back = try JobDoor(JobDoor.pictures, web: web, refused: refused)
        defer { front.close(); back.close() }
        let ports = JobDoor.free(4), port = setup.instead?.port ?? front.port

        let box = JobSandbox(folder: folder, kept: JobStore.kept, readable: readable(job), takes: job.inputs.filter { job.overlays?.liveRequest == nil && $0.kind == .take && Package.of($0.url) == nil }.map(\.url), claude: claude, socket: phone.socket, claudePort: port, toolPort: back.port, ownPorts: ports, browsers: JobSandbox.browsers(home: setup.home), home: setup.home, mark: job.id)
        // First they're tried, then they're trusted.
        try box.prove(beside: phones.deletingLastPathComponent())

        let proxy = "http://127.0.0.1:\(back.port)"
        let shell = """
        # Made by OpenCam for this job. What the job runs has a home of its own, and reaches the internet only through the app.
        export HOME='\(quoted(folder.path))/.home' TMPDIR='\(quoted(folder.path))/.tmp'
        export HTTPS_PROXY=\(proxy) https_proxy=\(proxy) HTTP_PROXY=\(proxy) http_proxy=\(proxy) ALL_PROXY=\(proxy) NODE_USE_ENV_PROXY=1 NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost
        unset ZDOTDIR

        """
        try Data(shell.utf8).write(to: app.appendingPathComponent(".zshenv"), options: .atomic)
        try ClaudeRun.config(phone.socket).write(to: app.appendingPathComponent("mcp.json"), options: .atomic)
        let prompt = JobPrompt.text(job, folder: folder, lessons: job.skill.map { setup.lessons($0.name) } ?? [], ports: ports, skills: job.skill == nil ? setup.skills() : [], config: setup.config())
        try Data(prompt.utf8).write(to: app.appendingPathComponent("prompt.txt"), options: .atomic)

        var environment = ClaudeRun.environment(folder, home: setup.home, port: port)
        environment["ZDOTDIR"] = app.path
        if let more = setup.instead?.environment { environment.merge(more) { $1 } }

        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else { throw JobTrouble("It couldn't be started.") }
        let input = open(app.appendingPathComponent("prompt.txt").path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        let errors = open(app.appendingPathComponent("errors.txt").path, O_RDWR | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o600)
        defer { close(ends[0]); close(input); close(errors) }
        for e in ends { _ = fcntl(e, F_SETFD, FD_CLOEXEC) }
        let command = try box.command([claude.path] + JobPrompt.arguments(config: app.appendingPathComponent("mcp.json"), model: setup.model(), session: job.session))
        let process: JobProcess
        do {
            process = try lock.withLock {
                // Stopped before it began.
                guard run.why == nil else { throw JobTrouble("Stopped.") }
                let p = try JobProcess.start(command, in: folder, environment: environment, input: input, output: ends[1], errors: errors)
                run.process = p
                return p
            }
        } catch {
            close(ends[1])
            throw error
        }
        close(ends[1])

        var stream = ClaudeStream(folder: folder, skill: job.skill), end = End()
        func line(_ l: Data) throws {
            guard !l.isEmpty else { return }
            try JobLines.add(Secrets.strip(line: l), to: found.raw)
            for event in stream.read(l) {
                switch event {
                case let .session(id): try JobStore.change(folder) { $0.session = id }
                case let .step(step):
                    try JobLog.add(step, to: found.log)
                    if step.open == true || step.kind == .said { try JobStore.change(folder) { if $0.state == .working { $0.doing = JobStep.clipped(step.title) } } }
                case .words: break
                case let .end(text, wrong, dollars, _): end = End(text: text, wrong: wrong, dollars: end.dollars + dollars, heard: true)
                }
            }
            changed(run.id)
        }
        try ClaudeRun.lines(ends[0], line)
        process.wait(10)
        for step in stream.rest() { try JobLog.add(step, to: found.log) }
        if !end.heard, let data = try? Data(contentsOf: app.appendingPathComponent("errors.txt")), !data.isEmpty { end.wrong = Secrets.strip(String(decoding: data.prefix(2000), as: UTF8.self)) }
        if !end.heard, stoppedEarly(run) { try? JobLog.add(.init(.state, "It ended before Claude Code said what this round cost"), to: found.log) }
        return end
    }

    private func stoppedEarly(_ run: Run) -> Bool { lock.withLock { run.why != nil } }

    private func quoted(_ path: String) -> String { path.replacingOccurrences(of: "'", with: "'\\''") }

    /// It asked or finished. It gets a moment to end by itself, so that it can go on from there later.
    private func heard(_ s: JobDesk.Signal, _ run: Run) {
        lock.withLock {
            if case .stopped = run.why { return }
            if case .signal(.ask) = run.why { return }
            run.why = .signal(s)
        }
        queue.asyncAfter(deadline: .now() + setup.patience) { [self] in
            guard lock.withLock({ runs[run.id] === run }) else { return }
            Thread.detachNewThread { _ = JobProcess.end(run.id) }
        }
    }

    /// Whether this is the first time, for places a job tries again and again.
    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var all: Set<String> = []
        func isNew(_ s: String) -> Bool { lock.withLock { all.count < 50 && all.insert(s).inserted } }
    }
}
