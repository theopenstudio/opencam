import Foundation

/// What Claude can tell the app about a job, and ask it. The same for a job the app runs and for one in a session of the person's own.
package struct JobDesk {
    package enum Signal: Equatable {
        case ask(Job.Question)
        case finish(kind: String, title: String?)
    }

    package let store: JobStore
    /// The only job this one may speak about. nil: a session outside the app, that says which.
    package let mine: URL?
    package let isOn: () -> Bool
    /// Ends the round of a job the app runs.
    package let signal: (Signal) -> Void

    package init(store: JobStore, mine: URL? = nil, isOn: @escaping () -> Bool, signal: @escaping (Signal) -> Void = { _ in }) {
        self.store = store
        self.mine = mine
        self.isOn = isOn
        self.signal = signal
    }

    package static let off = "Background jobs are off. Only the person can turn on Let Claude work in the background, in OpenCam's AI settings."

    package func find(_ id: String?) throws -> JobStore.Found {
        if let mine {
            guard let found = JobStore.read(mine), id == nil || id == found.id else { throw JobTrouble("You can only work on your own job.") }
            return found
        }
        guard let found = store.find(id ?? "") else { throw JobTrouble("There is no job \(id ?? ""). Use list_jobs.") }
        return found
    }

    /// One it may write to. A session outside may not touch the app's own jobs.
    func open(_ id: String?) throws -> JobStore.Found {
        let found = try find(id)
        if mine == nil {
            guard isOn() else { throw JobTrouble(Self.off) }
            guard found.job.outside else { throw JobTrouble("OpenCam runs this job itself.") }
        }
        switch found.job.state {
        case .working: return found
        case .needsYou: throw JobTrouble("The job waits for the person's answer. Don't go on without it. get_job says when there is one.")
        case .stopped: throw JobTrouble("The person stopped this job. Stop working on it now.")
        default: throw JobTrouble("This job is over.")
        }
    }

    /// Starts a job that another session does. The app shows it, and runs nothing.
    package func start(_ request: JobRequest, by: String, owner: Job.Owner) throws -> JobStore.Found {
        guard mine == nil else { throw JobTrouble("A job can't start another one.") }
        guard isOn() else { throw JobTrouble(Self.off) }
        var job = Job(sentence: request.sentence, skill: request.skill, inputs: request.inputs, group: request.group, by: by, outside: true)
        job.state = .working
        job.started = job.created
        job.next = nil
        job.owner = owner
        let found = try store.make(job, in: request.project)
        try JobLog.add(.init(.state, "\(by) started this in a session outside the app"), to: found.log)
        return found
    }

    package func log(_ id: String?, _ step: JobStep, tool: String?, progress: Double?) throws -> String {
        let found = try open(id)
        if let d = step.dollars, !(d.isFinite && d >= 0 && d < 100_000) { throw JobTrouble("dollars is what it cost, 0 or more.") }
        var step = step
        step.source = .reported
        step.tool = tool
        try JobLog.add(step, to: found.log)
        var over: Double?
        try JobStore.change(found.folder) { job in
            job.doing = JobStep.clipped(step.title)
            if let progress, progress.isFinite { job.progress = min(1, max(0, progress)) }
            if let d = step.dollars, d > 0 { over = job.spent(d, on: tool ?? "") }
        }
        guard let over else { return "Written down." }
        try ask(found, .init(text: "This job used \(Self.money(over)) for paid tools, and may use \(Self.money(found.job.money.limit)). May it go on?", options: ["Allow", "Don't"], limit: over))
        return "That is more than this job may spend, so the person is asked. End your turn now. Their answer comes as your next message."
    }

    /// Puts what it found on the job's page. Only for a job the app runs.
    package func show(_ clips: [Job.Shown]) throws {
        let found = try open(nil)
        try JobStore.change(found.folder) { $0.shown = Job.Shown.joined($0.shown ?? [], clips) }
    }

    package func maySpend(_ id: String?, _ dollars: Double, on tool: String, why: String?) throws -> String {
        let found = try open(id)
        guard dollars.isFinite, dollars >= 0, dollars < 100_000 else { throw JobTrouble("Say how many dollars it will cost at most.") }
        var said = Job.Spending.yes
        let now = try JobStore.change(found.folder) { said = $0.maySpend(dollars, on: tool) }
        switch said {
        case .yes:
            try JobLog.add(.init(.tool, "May use up to \(Self.money(dollars)) for \(tool)", asked: why, source: .reported), to: found.log)
            return "Yes. When it's done, say what it did cost with log_step, with tool: \(tool)."
        case let .ask(limit):
            try ask(now, .init(text: "It would like to use \(tool) for \(Self.money(dollars)). Together that is \(Self.money(limit)), and this job may spend \(Self.money(now.job.money.limit))." + (why.map { " " + $0 } ?? ""), options: ["Allow", "Don't"], limit: limit))
            return "Not without asking, and the person is asked now. Don't use it yet. End your turn. Their answer comes as your next message."
        }
    }

    package func ask(_ id: String?, _ text: String, options: [String], file: Bool) throws -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw JobTrouble("Say what you want to ask.") }
        try ask(open(id), .init(text: String(text.prefix(1000)), options: options.prefix(4).map { String($0.prefix(60)) }, file: file))
        return mine == nil ? "The person is asked in OpenCam. get_job says when there is an answer." : "The person is asked. End your turn now. Their answer comes as your next message."
    }

    func ask(_ found: JobStore.Found, _ q: Job.Question) throws {
        try JobLog.add(.init(.question, q.text, asked: q.options.isEmpty ? nil : q.options.joined(separator: "\n")), to: found.log)
        if mine != nil { return signal(.ask(q)) }
        try JobStore.change(found.folder) {
            $0.needs(q)
        }
    }

    /// `folder`: where a session outside put what it made.
    package func finish(_ id: String?, summary: String, couldNot: String?, kind: String, title: String?, folder: String?) throws -> String {
        let found = try open(id)
        guard !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw JobTrouble("Give a summary: what was cut and why, what was added where, and which skills and lessons were followed.") }
        let said = couldNot?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if mine != nil, let why = Self.unfinished(found.job, said: !said.isEmpty) { throw JobTrouble(why) }
        let all = [said, mine == nil ? "" : Self.leftOver(found.job) ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
        try Self.write(summary: summary, couldNot: all.isEmpty ? nil : all, to: found)
        if mine != nil {
            signal(.finish(kind: kind, title: title))
            return "Finished. End your turn now, with one short sentence."
        }
        var made = try JobStore.publish(found, kind: kind, title: title)
        if made == nil, let folder {
            let url = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath), root = JobSandbox.real(store.root) ?? store.root.path
            guard let real = JobSandbox.real(url), real.hasPrefix(root + "/"), real.contains("/exports/") else { throw JobTrouble("folder is the new folder in the take's exports that you made.") }
            let home = (JobSandbox.real(found.project) ?? found.project.path) + "/"
            made = .init(version: (found.job.results.map(\.version).max() ?? 0) + 1, path: real.hasPrefix(home) ? String(real.dropFirst(home.count)) : real, note: found.job.changes.last?.text)
        }
        try JobStore.change(found.folder) { job in
            if let made { job.results.append(made) }
            job.over(.toReview, doing: nil)
        }
        try JobLog.add(.init(.state, "Finished"), to: found.log)
        return "Finished. The person sees it in OpenCam under Jobs."
    }

    static func write(summary: String, couldNot: String?, to found: JobStore.Found) throws {
        var text = Secrets.strip(String(summary.prefix(50_000))).trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        if let c = couldNot?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty { text += "\n## Could not do\n\n" + Secrets.strip(String(c.prefix(10_000))) + "\n" }
        try Data(text.utf8).write(to: found.summary, options: .atomic)
    }

    package static func money(_ d: Double) -> String { "$" + String(format: "%.2f", d) }
}

extension JobStep {
    /// In a row, or under a title.
    static func clipped(_ text: String, _ most: Int = 160) -> String { ClaudeStream.first(Secrets.strip(text), most) }
}

extension Job {
    /// Stops the clock.
    private mutating func rest(_ now: Date) {
        if state == .working { worked += max(0, now.timeIntervalSince(started ?? now)) }
        owner = nil
        progress = nil
    }

    package mutating func needs(_ q: Question, now: Date = Date()) {
        let was = owner
        rest(now)
        if outside { owner = was }
        state = .needsYou
        question = q
        doing = nil
    }

    package mutating func over(_ to: State, doing: String?, now: Date = Date()) {
        rest(now)
        state = to
        question = nil
        ended = now
        self.doing = doing
    }

    /// In line again, with something new to say.
    package mutating func again(_ next: Next, now: Date = Date()) {
        state = .waiting
        question = nil
        ended = nil
        doing = nil
        queued = now
        self.next = next
    }
}
