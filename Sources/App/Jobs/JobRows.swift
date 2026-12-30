import Foundation
import Jobs

/// One row in the list: a job, or several from one request.
struct JobRow: Identifiable, Equatable {
    /// In the order they were asked for.
    let jobs: [JobStore.Found]

    var video: URL?
    var id: String { if let video { return "video " + video.path }; return jobs[0].job.group.map { "group " + $0 } ?? jobs[0].id }
    var isGroup: Bool { video != nil || jobs.count > 1 }
    /// What the row speaks for: the one that needs the person, then the one that works.
    var face: JobStore.Found {
        if video != nil {
            return jobs.first { $0.job.state == .needsYou } ?? jobs.first { !$0.job.state.isOver } ?? jobs.first { $0.job.state == .toReview } ?? jobs[0]
        }
        for state in [Job.State.needsYou, .working, .waiting, .toReview, .failed, .stopped] { if let f = jobs.first(where: { $0.job.state == state }) { return f } }
        return jobs[0]
    }
    var created: Date { jobs.map(\.job.created).max() ?? .distantPast }
    var isActive: Bool { jobs.contains { !$0.job.state.isOver } }
    var dollars: Double { jobs.reduce(0) { $0 + $1.job.money.total } }
    func seconds(_ now: Date) -> Double { jobs.reduce(0) { $0 + $1.job.seconds(now) } }

    /// 0 to 1. nil: nobody says.
    var progress: Double? {
        guard video == nil, face.job.state == .working else { return nil }
        guard isGroup else { return face.job.progress }
        return jobs.reduce(0) { $0 + ($1.job.state.isOver ? 1 : $1.job.progress ?? 0) } / Double(jobs.count)
    }

    /// The smaller line: what is going on, in words.
    var now: String { now([:]) }
    /// `laid`: what each job has on its take now.
    func now(_ laid: [String: JobLaid]) -> String {
        let one = Self.now(face.job, laid[face.id])
        if video != nil {
            let states = Dictionary(grouping: jobs, by: { $0.job.state })
            return [Job.State.working, .waiting, .needsYou, .toReview, .done, .failed, .stopped].compactMap { state in
                states[state].map { "\($0.count) " + StatePill.name(state).lowercased() }
            }.joined(separator: " · ")
        }
        guard isGroup else { return one }
        let n = (jobs.firstIndex { $0.id == face.id } ?? 0) + 1, ready = jobs.filter { $0.job.state == .toReview && $0.id != face.id }.count
        return "\(n) of \(jobs.count): \(one)" + (ready == 0 ? "" : one.hasSuffix(".") || one.hasSuffix("?") ? " \(ready) ready to review" : ". \(ready) ready to review")
    }

    /// What it's called. One from Make Overlays was asked in many lines that nobody wrote, so it's called after its take.
    static func title(_ job: Job, _ laid: JobLaid? = nil) -> String {
        guard job.isFromOverlays else { return job.sentence }
        let take = (laid?.title ?? job.inputs.first { $0.kind == .take }?.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
        return "Overlays on " + (take.isEmpty ? "your take" : short(take, 60))
    }

    static func now(_ job: Job, _ laid: JobLaid? = nil) -> String {
        if let activity = job.activity { return [job.activityProvider, activity.tool, activity.model, job.doing].compactMap { $0 }.joined(separator: " · ") }
        switch job.state {
        case .waiting: return "Waits for its turn"
        case .working: return job.doing ?? (job.outside ? "Works in a session of your own" : "Working")
        case .needsYou: return job.question?.text ?? "Needs an answer"
        case .stopped, .failed: return job.doing ?? (job.state == .failed ? "It didn't work" : "Stopped")
        case .toReview, .done:
            guard let v = job.results.last else {
                if let laid { return "\(laid.words) on your take" }
                return job.overlays.map { $0.count > 0 ? Self.laid($0.count) : "Nothing was laid on your take. Open it to see why" } ?? "Done. Open it to read what Claude says"
            }
            return "Version \(v.version)" + (v.note.map { ". You said: \u{201C}\($0)\u{201D}" } ?? "")
        }
    }

    static func laid(_ n: Int) -> String { "\(Job.Overlays.words(n)) laid on your take" }

    /// Where the video would be, when there is nothing to play.
    static func empty(_ job: Job, laid n: Int) -> String {
        if n > 0 { return job.state.isOver ? "Opening your take" : "\(laid(n)) so far" }
        if job.overlays == nil, job.isOnTake { return job.state.isOver ? "Its overlays aren't on the take any more" : "Your take shows here with the overlays on it" }
        if let o = job.overlays { return o.count > 0 ? "Its overlays aren't on the take any more" : job.state.isOver ? "Nothing was laid on your take" : "Your take shows here with the overlays on it" }
        return job.state.isOver ? "There is no video for this one. Claude's answer is beside it." : "The video shows here when it's ready"
    }

    // MARK: The list

    enum Show: String, CaseIterable {
        case all = "All", working = "Working", needsYou = "Needs you", toReview = "To review", done = "Done", stopped = "Stopped"

        func has(_ s: Job.State) -> Bool {
            switch self {
            case .all: return true
            case .working: return s == .working || s == .waiting
            case .needsYou: return s == .needsYou
            case .toReview: return s == .toReview
            case .done: return s == .done
            case .stopped: return s == .stopped || s == .failed
            }
        }
    }

    struct Filter: Equatable {
        var text = "", show = Show.all, skill: String?, take: String?

        var process: String?, tool: String?, rating: String?, stage: JobFeedback.Stage?
        var type: String?
        var selections: [String] { [type, tool, skill, take, rating, stage?.label].compactMap { $0 } }

        /// Everything but the state, for the numbers on the pills.
        func fits(_ job: Job) -> Bool {
            if let type, job.type != type { return false }
            if let process, job.process != process { return false }
            if let tool, !job.toolsUsed.contains(tool) { return false }
            if let skill, !job.skillsUsed.contains(skill) { return false }
            if let stage, !job.feedback.contains(where: { $0.stage == stage }) { return false }
            if let rating, rating != (job.feedback.first.map { $0.good ? "Good" : "Bad" } ?? "Unrated") { return false }
            if let take, !job.inputs.contains(where: { $0.kind == .take && $0.url.lastPathComponent == take }) { return false }
            let words = text.split(whereSeparator: \.isWhitespace)
            guard !words.isEmpty else { return true }
            var fields = [job.sentence, title(job), job.skill?.name ?? "", job.process, job.activity?.model ?? ""]
            fields += [job.activityProvider, job.activity?.location].compactMap { $0 }
            fields += job.changes.map(\.text) + job.inputs.compactMap(\.title)
            fields += job.usage.map(\.label) + job.feedback.map(\.note)
            let all = fields.joined(separator: "\n")
            return words.allSatisfy { all.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    struct Section: Identifiable, Equatable {
        /// nil: what goes on now.
        let title: String?
        var rows: [JobRow]
        var id: String { title ?? "now" }
    }

    /// One path per video. A request spanning several takes stays intact.
    static func take(_ job: Job) -> URL? {
        let paths = Set(job.inputs.filter { $0.kind == .take }.map { $0.url.standardizedFileURL })
        return paths.count == 1 ? paths.first : nil
    }

    static func rows(_ all: [JobStore.Found]) -> [JobRow] {
        var videos: [URL: [JobStore.Found]] = [:], others: [JobRow] = []
        for request in requests(all) {
            let paths = Set(request.jobs.map { take($0.job) })
            if paths.count == 1, let path = take(request.jobs[0].job) {
                videos[path, default: []] += request.jobs
            } else { others.append(request) }
        }
        for (path, children) in videos {
            let latest = children.sorted { ($0.job.created, $0.id) > ($1.job.created, $1.id) }
            others.append(JobRow(jobs: latest, video: path))
        }
        return others.sorted { ($0.created, $0.id) > ($1.created, $1.id) }
    }

    static func requests(_ all: [JobStore.Found]) -> [JobRow] {
        var groups: [String: [JobStore.Found]] = [:], order: [String] = []
        for f in all {
            let key = f.job.group.map { "g" + $0 } ?? f.id
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(f)
        }
        return order.map { JobRow(jobs: groups[$0]!.sorted { ($0.job.created, $0.id) < ($1.job.created, $1.id) }) }
    }

    /// What goes on first, what needs the person on top of that. Then the rest by day, newest first.
    static func sections(_ all: [JobStore.Found], _ filter: Filter, now: Date = Date(), calendar: Calendar = .current) -> [Section] {
        let fits = rows(all.filter { filter.fits($0.job) && filter.show.has($0.job.state) })
        func rank(_ r: JobRow) -> Int { [.needsYou: 0, .working: 1][r.face.job.state] ?? 2 }
        let active = fits.filter(\.isActive).sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.created > $1.created }
        var out = active.isEmpty ? [] : [Section(title: nil, rows: active)]
        for row in fits.filter({ !$0.isActive }).sorted(by: { $0.created > $1.created }) {
            let title = day(row.created, now, calendar)
            if let last = out.last, last.title == title { out[out.count - 1].rows.append(row) } else { out.append(.init(title: title, rows: [row])) }
        }
        return out
    }

    static func day(_ date: Date, _ now: Date, _ calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Earlier today" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return "Yesterday" }
        let f = DateFormatter()
        f.calendar = calendar
        f.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "EEEE d MMMM" : "d MMMM yyyy"
        return f.string(from: date)
    }

    static func counts(_ all: [JobStore.Found]) -> String {
        func n(_ s: Job.State...) -> Int { all.filter { s.contains($0.job.state) }.count }
        let parts = [(n(.working), "working"), (n(.waiting), "in line"), (n(.needsYou), "waiting for you")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return parts.isEmpty ? (all.isEmpty ? "Nothing yet" : "Nothing is running") : parts.joined(separator: ", ")
    }

    /// "40 s", "6 min", "1 h 5 min". With `exact`, "6 min 20 s".
    static func time(_ seconds: Double, exact: Bool = false) -> String {
        let s = Int(max(0, seconds))
        if s < 60 { return "\(s) s" }
        if s < 3600 { return "\(s / 60) min" + (exact && s % 60 > 0 ? " \(s % 60) s" : "") }
        return "\(s / 3600) h" + (s % 3600 / 60 > 0 ? " \(s % 3600 / 60) min" : "")
    }

    /// Jobs are often small, so this one knows KB.
    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    static func money(_ d: Double) -> String { d > 0 && d < 0.005 ? "under $0.01" : JobDesk.money(d) }
}
