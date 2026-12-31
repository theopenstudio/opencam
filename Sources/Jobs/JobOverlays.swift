import Foundation
import Document

extension Job {
    /// What a job lays over takes, and what the app knows about it by itself. The app keeps it, so a job can't just say it is done. New in 1.85.
    package struct Overlays: Codable, Equatable, Sendable {
        /// A note the person wrote, that this job was sent.
        package struct Ask: Codable, Equatable, Sendable {
            package var id: String
            /// Its words, or its tag if it has none.
            package var text: String
            package init(id: String, text: String) {
                self.id = id
                self.text = text
            }
        }

        /// nil on older jobs and Claude jobs. A provider is pinned on Start, including across relaunch.
        package var codexModel: String?
        /// Explicit Edit with skill only. Overlay briefs cannot authorize cuts.
        package var skillEdit: Bool?
        /// Consent only for the first request, consumed before any tools can run.
        package var allowClaudeRetry: Bool?
        /// Only an explicit Start live edit creates this. Keep deleted IDs to prevent replay.
        package var liveRequest: String?
        package var liveVersion: UUID?
        package var liveBaseline: [String: Layer]?
        package var notes: [Ask] = []
        /// They also asked for something for the whole video, so a layer may be there without a note.
        package var whole = true
        /// Its layers that are on each take now.
        package var laid: [String: [String]] = [:]
        /// The ones Claude didn't look at since they were last laid.
        package var unseen: [String: [String]] = [:]
        /// The notes its layers say they are for.
        package var answered: [String: [String]] = [:]
        /// What the app itself found wrong the last time it looked.
        package var problems: [String: [String]] = [:]

        package init(notes: [Ask] = [], whole: Bool = true) {
            self.notes = notes
            self.whole = whole
        }

        package var count: Int { laid.values.reduce(0) { $0 + $1.count } }
        package var open: [Ask] {
            let done = Set(answered.values.joined())
            return notes.filter { !done.contains($0.id) }
        }
        package var found: [String] { problems.sorted { $0.key < $1.key }.flatMap(\.value) }

        /// The take was moved or its project renamed, so it has another id.
        package mutating func moved(_ name: String, to id: String) {
            func move(_ d: inout [String: [String]]) {
                for old in d.keys where old != id && old.split(separator: "/").last.map(String.init) == name { d[id] = (d[id] ?? []) + (d.removeValue(forKey: old) ?? []) }
            }
            move(&laid)
            move(&unseen)
            move(&answered)
            move(&problems)
        }

        /// "1 overlay", "4 overlays".
        package static func words(_ n: Int) -> String { n == 1 ? "1 overlay" : "\(n) overlays" }
    }
}

package extension JobDesk {
    /// Before layers are laid: whether each one answers something the person asked. Nothing unasked goes on their video.
    func mayLay(_ layers: [(id: String, note: String?)]) throws {
        guard mine != nil else { return }
        let job = try open(nil).job
        guard let o = job.overlays, !o.notes.isEmpty else { return }
        let ids = Set(o.notes.map(\.id))
        for (n, l) in layers.enumerated() {
            if let note = l.note {
                guard ids.contains(note) || !job.changes.isEmpty else { throw JobTrouble("Layer \(n + 1): \(note) isn't one of the notes you were given. Nothing was changed.") }
            } else if !o.whole, job.changes.isEmpty {
                throw JobTrouble("Layer \(n + 1) is for no note. They asked only for what is in their notes, so don't add anything else. Put the id of the note it is for as note. If it's for a note you could only do in part, leave it out, and say so under could_not at the end. Nothing was changed.")
            }
        }
    }

    /// After layers were laid on one take. They replace the ones this job had there.
    func laid(_ layers: [(id: String, note: String?)], on take: String) throws {
        guard mine != nil else { return }
        try JobStore.change(open(nil).folder) { job in
            var o = job.overlays ?? .init()
            o.laid[take] = layers.isEmpty ? nil : layers.map(\.id)
            // All of them: one can cover another that didn't change.
            o.unseen[take] = layers.isEmpty ? nil : layers.map(\.id)
            o.answered[take] = layers.compactMap(\.note)
            o.problems[take] = nil
            job.overlays = o
        }
    }

    /// Captions on this take were moved, so what the job laid there has to be looked at again.
    func moved(on take: String) throws {
        guard mine != nil else { return }
        try JobStore.change(open(nil).folder) { job in
            guard var o = job.overlays, let laid = o.laid[take] else { return }
            (o.unseen[take], o.problems[take]) = (laid, nil)
            job.overlays = o
        }
    }

    /// Claude was given the pictures of these layers. Returns how many it still has to look at.
    func looked(at ids: [String], on take: String, problems: [String]) throws -> Int {
        guard mine != nil else { return 0 }
        var left = 0
        try JobStore.change(open(nil).folder) { job in
            guard var o = job.overlays else { return }
            let rest = (o.unseen[take] ?? []).filter { !ids.contains($0) }
            o.unseen[take] = rest.isEmpty ? nil : rest
            o.problems[take] = problems.isEmpty ? nil : problems
            left = rest.count
            job.overlays = o
        }
        return left
    }

    /// Why a job can't be finished yet. nil: it can. `said`: it told the person what it couldn't do.
    static func unfinished(_ job: Job, said: Bool) -> String? {
        guard let o = job.overlays else { return nil }
        if let take = o.unseen.keys.sorted().first {
            return "Not yet. You laid \(Job.Overlays.words(o.count)), and didn't look at them on the video since. Call check_layers with take \(take), look at every picture, and fix what isn't what the person asked. Then finish."
        }
        guard !said else { return nil }
        if !o.found.isEmpty { return "Not yet. OpenCam found this wrong with your layers:\n" + o.found.map { "- " + $0 }.joined(separator: "\n") + "\nFix it and call check_layers again. If you really can't, say so under could_not." }
        if !o.open.isEmpty { return "Not yet. No layer of yours is for these notes:\n" + o.open.map { "- \($0.text) (\($0.id))" }.joined(separator: "\n") + "\nMake them, or say plainly under could_not which you couldn't do and why. Don't put something else in their place." }
        return nil
    }

    /// What the person must hear, whatever Claude said: the notes that are still open, and what is still wrong.
    static func leftOver(_ job: Job) -> String? {
        guard let o = job.overlays else { return nil }
        var out: [String] = []
        if !o.open.isEmpty { out.append("Still on your take, not done:\n" + o.open.map { "- \u{201C}\(JobStep.clipped($0.text, 200))\u{201D}" }.joined(separator: "\n")) }
        if !o.found.isEmpty { out.append("OpenCam saw this when it checked:\n" + o.found.map { "- " + $0 }.joined(separator: "\n")) }
        return out.isEmpty ? nil : out.joined(separator: "\n\n")
    }
}
