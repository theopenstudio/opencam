import Document
import Foundation

/// One thing the person asked for, and what came of it. A folder in its project: `<Project>.ftc/jobs/<id>/`. See docs/FORMAT.md.
package struct Job: Codable, Equatable, Identifiable {
    package static let schemaName = "freethecam.job/1"

    package enum State: String, Codable, CaseIterable {
        case waiting, working, needsYou = "needs you", toReview = "to review", done, stopped, failed
        /// Nothing more happens by itself.
        package var isOver: Bool { [.toReview, .done, .stopped, .failed].contains(self) }
    }

    package struct Skill: Codable, Equatable {
        package var name: String
        /// Where it is. nil: only its name is known.
        package var folder: String?
        package init(name: String, folder: String? = nil) {
            self.name = name
            self.folder = folder
        }
    }

    /// What it works from. Pointed to, never copied.
    package struct Input: Codable, Equatable {
        package enum Kind: String, Codable { case take, clip, idea, file }
        package var kind: Kind
        /// A take's id, as the other programs know it.
        package var id: String?
        package var path: String
        package var title: String?
        package init(kind: Kind, id: String? = nil, path: String, title: String? = nil) {
            self.kind = kind
            self.id = id
            self.path = path
            self.title = title
        }
        package var url: URL { URL(fileURLWithPath: path) }
    }

    /// What it waits for the person to say.
    package struct Question: Codable, Equatable {
        package var text: String
        package var options: [String] = []
        /// It would like a file.
        package var file = false
        /// It's about money: what the limit would have to be.
        package var limit: Double?
        /// It's about one clip whose price isn't known.
        package var unpriced: Bool?
        package var asked = Date()
        package init(text: String, options: [String] = [], file: Bool = false, limit: Double? = nil, unpriced: Bool? = nil) {
            self.text = text
            self.options = options
            self.file = file
            self.limit = limit
            self.unpriced = unpriced
        }
    }

    /// A finished round.
    package struct Result: Codable, Equatable {
        package var version: Int
        /// In the project's folder, or beside an older take: then it's a whole path.
        package var path: String
        package var made = Date()
        /// What the person said to get this one.
        package var note: String?
        package init(version: Int, path: String, note: String? = nil) {
            self.version = version
            self.path = path
            self.note = note
        }
    }

    /// A video clip the app had made by AI for this job. `file` is in the job's `assets` folder.
    package struct Clip: Codable, Equatable, Sendable {
        package var file: String
        package var prompt: String
        package var seconds: Int
        package var shape: String
        /// What made it, like Kling 3.0 from KIE.
        package var tool: String
        /// What it did cost, or the known price if that wasn't said. nil: neither is known.
        package var dollars: Double?
        package var made = Date()
        package init(file: String, prompt: String, seconds: Int, shape: String, tool: String, dollars: Double?) {
            self.file = file
            self.prompt = prompt
            self.seconds = seconds
            self.shape = shape
            self.tool = tool
            self.dollars = dollars
        }
    }

    /// A clip or a take of the person's own that Claude found for them. Pointed to, never copied.
    package struct Shown: Codable, Equatable, Sendable {
        /// The Library's id for a clip, or a take's id.
        package var id: String
        /// Where it matters, in seconds from its own start.
        package var start: Double?
        package var note: String?
        package init(id: String, start: Double? = nil, note: String? = nil) {
            self.id = id
            self.start = start
            self.note = note
        }

        /// The new ones after the old, each moment once. The last word about one counts.
        package static func joined(_ old: [Shown], _ new: [Shown], most: Int = 60) -> [Shown] {
            var out = old
            for s in new { if let i = out.firstIndex(where: { $0.id == s.id && $0.start == s.start }) { out[i] = s } else if out.count < most { out.append(s) } }
            return out
        }
    }

    /// What the person wants changed, in their words.
    package struct Change: Codable, Equatable {
        package var text: String
        package var at = Date()
        package init(_ text: String) { self.text = text }
    }

    /// In dollars.
    package struct Money: Codable, Equatable {
        /// What Claude Code says it used. With a plan it isn't paid.
        package var claude = 0.0
        /// What the skills say other paid tools cost.
        package var paid = 0.0
        /// Said yes to, and not reported yet.
        package var promised: [String: Double] = [:]
        /// The most that paid tools may cost without asking.
        package var limit = 5.0
        /// Clips the person said yes to without a price, and that aren't made yet.
        package var unpriced: Int?
        package init() {}
        package var total: Double { claude + paid }
    }

    /// What to say to Claude the next time it's started.
    package struct Next: Codable, Equatable {
        package enum Kind: String, Codable { case start, carryOn = "continue", answer, change }
        package var kind: Kind
        package var text: String?
        package init(_ kind: Kind, _ text: String? = nil) {
            self.kind = kind
            self.text = text
        }
    }

    /// The program that works on it, so another can tell whether it's still there.
    package struct Owner: Codable, Equatable {
        package var pid: Int32
        package var since: Double
        package init(pid: Int32, since: Double) {
            self.pid = pid
            self.since = since
        }
        package static let me = Owner(pid: getpid(), since: start(of: getpid()) ?? 0)
        package var isThere: Bool { Self.start(of: pid).map { abs($0 - since) < 1 } ?? false }

        static func start(of pid: pid_t) -> Double? {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6
        }
    }

    // Derived for display only. A feature run can never be queued by JobEngine.
    package var activity: AIActivity.Record?
    package var usage: [JobUsage] = []
    package var feedback: [JobFeedback] = []
    package var schema = schemaName
    package var id: String
    package var sentence: String
    package var skill: Skill?
    package var inputs: [Input]
    /// Jobs from one request, like five shorts from one take, have the same.
    package var group: String?
    package var state = State.waiting
    /// "You", or the program that asked.
    package var by: String
    /// Claude runs somewhere else, in a session of the person's own. The app only shows it.
    package var outside = false
    package var created = Date()
    /// Its place in line. Later again after an answer or a change.
    package var queued = Date()
    package var started: Date?
    package var ended: Date?
    /// Seconds it has worked, all rounds together, without this one.
    package var worked = 0.0
    package var money = Money()
    package var question: Question?
    /// What it's doing this minute, or why it stopped.
    package var doing: String?
    /// 0 to 1, if it says.
    package var progress: Double?
    package var results: [Result] = []
    package var changes: [Change] = []
    /// Only the app writes these, so a clip made by AI is never mistaken for footage.
    package var clips: [Clip]?
    /// What it found in the person's footage, to look at on its page.
    package var shown: [Shown]?
    /// What it lays over takes. nil: nothing was laid, and no notes were sent.
    package var overlays: Overlays?
    package var next: Next? = .init(.start)
    /// Claude Code's own name for the conversation, to go on with it.
    package var session: String?
    package var owner: Owner?

    package enum CodingKeys: String, CodingKey {
        case schema, id, sentence, skill, inputs, group, state, by, outside, created = "created_at", queued = "queued_at", started = "started_at", ended = "ended_at", worked, money, question, doing, progress, results, changes, clips, shown, overlays, next, session, owner
    }

    package init(sentence: String, skill: Skill? = nil, inputs: [Input] = [], group: String? = nil, by: String = "You", outside: Bool = false, now: Date = Date()) {
        id = Self.newID(now)
        self.sentence = sentence
        self.skill = skill
        self.inputs = inputs
        self.group = group
        self.by = by
        self.outside = outside
        created = now
        queued = now
    }

    package static func newID(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd_HHmmss"
        return "JOB_\(f.string(from: now))_" + UUID().uuidString.prefix(4).lowercased()
    }

    package static func isID(_ text: String) -> Bool { text.range(of: #"^JOB_\d{8}_\d{6}_[0-9a-f]{4}$"#, options: .regularExpression) != nil }

    /// Seconds it has worked so far.
    package func seconds(_ now: Date = Date()) -> Double { worked + (state == .working ? max(0, now.timeIntervalSince(started ?? now)) : 0) }

    // MARK: Money

    package enum Spending: Equatable { case yes, ask(Double) }

    /// Whether a paid tool may be used. A yes is remembered, so two can't each have the last dollar.
    package mutating func maySpend(_ dollars: Double, on tool: String) -> Spending {
        let after = money.paid + money.promised.values.reduce(0, +) + dollars
        guard after <= money.limit + 0.000_001 else { return .ask(after) }
        money.promised[tool, default: 0] += dollars
        return .yes
    }

    /// What it did cost. Returns what the limit would have to be, if it's over.
    package mutating func spent(_ dollars: Double, on tool: String) -> Double? {
        money.paid += dollars
        if let promised = money.promised[tool] { money.promised[tool] = promised - dollars > 0.000_001 ? promised - dollars : nil }
        return money.paid > money.limit + 0.000_001 ? money.paid : nil
    }
}

/// What the person asks for.
package struct JobRequest: Equatable {
    package var sentence: String
    /// The project's folder, `<Name>.ftc`.
    package var project: URL
    package var skill: Job.Skill?
    package var inputs: [Job.Input]
    package var group: String?
    package var limit: Double?
    package var overlays: Job.Overlays?
    package init(sentence: String, project: URL, skill: Job.Skill? = nil, inputs: [Job.Input] = [], group: String? = nil, limit: Double? = nil, overlays: Job.Overlays? = nil) {
        self.overlays = overlays
        self.sentence = sentence
        self.project = project
        self.skill = skill
        self.inputs = inputs
        self.group = group
        self.limit = limit
    }
}
