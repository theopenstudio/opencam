import Document
import Foundation

/// One file per rating, so repeated reviews and concurrent saves never overwrite one another.
/// The folder is the training status. Moving a file doesn't rewrite its history.
package struct JobFeedback: Codable, Equatable, Identifiable {
    package enum Stage: String, CaseIterable {
        case pending, current, past
        package var label: String {
            switch self {
            case .pending: return "Needs training"
            case .current: return "Current"
            case .past: return "Past"
            }
        }
    }
    package let id: UUID
    package let at: Date
    package let job: String
    package let process: String
    package let title: String
    package let state: Job.State
    package let version: Int?
    package let model: String?
    package let result: String?
    package let skill: String?
    package let usage: [JobUsage]
    package let good: Bool
    package let note: String
    package var stage: Stage = .pending
    package var file: URL?
    private enum CodingKeys: String, CodingKey { case id, at, job, process, title, state, version, model, result, skill, usage, good, note }

    package init(_ job: Job, version: Int?, good: Bool, note: String) {
        id = UUID()
        at = Date()
        self.job = job.id
        process = job.process
        title = Secrets.strip(job.sentence)
        state = job.state
        self.version = version
        model = job.activity?.model.map(Secrets.strip)
        result = job.doing.map(Secrets.strip)
        skill = job.skill.map { Secrets.strip($0.name) }
        usage = job.usage
        self.good = good
        self.note = Secrets.strip(note.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var group: String {
        let primary = skill ?? usage.first { $0.kind == .skill }?.name
        let name = primary.map { process + "-" + $0 } ?? process
        return String(name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(60))
    }

    private func destination(_ stage: Stage, in training: TrainingFolder) throws -> URL {
        var dir = training.root
        let fm = FileManager.default
        for part in ["jobs", "feedback", stage.rawValue, group] {
            dir.appendPathComponent(part, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            guard try dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw JobTrouble("A training folder is a link.") }
        }
        return dir.appendingPathComponent(id.uuidString + ".json")
    }

    package func save(in training: TrainingFolder) throws {
        for stage in Stage.allCases where stage != .pending { _ = try destination(stage, in: training) }
        let to = try destination(.pending, in: training)
        let encoder = JobLog.encoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: to, options: .withoutOverwriting)
    }

    package func move(to stage: Stage, in training: TrainingFolder) throws {
        guard let file, stage != self.stage else { return }
        let source = try destination(self.stage, in: training)
        guard source.standardizedFileURL == file.standardizedFileURL else { throw JobTrouble("This rating has moved. Reopen the job.") }
        try FileManager.default.moveItem(at: source, to: destination(stage, in: training))
    }

    package static func read(_ training: TrainingFolder) -> [String: [Self]] {
        var all: [Self] = []
        let decoder = JobLog.decoder()
        for stage in Stage.allCases {
            let folder = training.jobFeedback.appendingPathComponent(stage.rawValue)
            guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey], options: .skipsHiddenFiles) else { continue }
            for case let url as URL in walk where url.pathExtension == "json" {
                guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                      let data = try? Data(contentsOf: url), var entry = try? decoder.decode(Self.self, from: data),
                      url.lastPathComponent == entry.id.uuidString + ".json" else { continue }
                entry.stage = stage
                entry.file = url
                all.append(entry)
            }
        }
        return Dictionary(grouping: all.sorted { $0.at > $1.at }, by: \.job)
    }
}
