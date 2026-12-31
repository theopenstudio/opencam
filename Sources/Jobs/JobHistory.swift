import Document
import Foundation

/// Read on the refresh worker. Completed feature records are immutable. Avoid
/// decoding every old run and every potentially large log on each poll.
package final class JobHistory {
    private var finished: [String: JobStore.Found] = [:]
    private var usage: [URL: (size: Int, changed: Date?, state: Job.State, uses: [JobUsage])] = [:]
    private let directory: URL?
    package init(directory: URL? = AIActivity.root) { self.directory = directory }

    package func read(_ store: JobStore) -> [JobStore.Found] {
        var jobs = store.all()
        for i in jobs.indices {
            let f = jobs[i]
            let v = try? f.log.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = v?.fileSize ?? 0
            if let cached = usage[f.log], cached.state == f.job.state, cached.size == size, cached.changed == v?.contentModificationDate {
                jobs[i].job.usage = cached.uses
            } else {
                let uses = JobUsage.summary(f.job, JobLog.merged(JobLog.read(f.log).steps), raw: f.raw)
                jobs[i].job.usage = uses
                usage[f.log] = (size, v?.contentModificationDate, f.job.state, uses)
            }
        }
        guard let directory, let folders = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return jobs }
        for folder in folders {
            let id = folder.lastPathComponent
            guard id.hasPrefix("AI_"), UUID(uuidString: String(id.dropFirst(3))) != nil,
                  (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { continue }
            if let cached = finished[id] { jobs.append(cached); continue }
            let file = folder.appendingPathComponent("run.json")
            guard (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let data = try? Data(contentsOf: file), let run = try? JSONDecoder().decode(AIActivity.Record.self, from: data),
                  let state = Job.State(rawValue: run.state), [.working, .done, .failed, .stopped].contains(state) else { continue }
            let inputs = run.take.map { [Job.Input(kind: .take, path: $0)] } ?? []
            var job = Job(sentence: run.title, inputs: inputs, by: "OpenCam", now: Date(timeIntervalSince1970: run.started))
            job.id = id
            job.activity = run
            job.group = run.requestID.map { "cleanup-" + $0.uuidString }
            job.next = nil
            job.state = state
            job.started = job.created
            job.ended = run.ended.map(Date.init(timeIntervalSince1970:))
            job.doing = run.result ?? run.steps?.last?.name ?? run.process
            job.money.claude = run.dollars ?? 0
            if let end = job.ended { job.worked = max(0, end.timeIntervalSince(job.created)) }
            if state == .working, (Job.Owner.start(of: run.pid) ?? .infinity) > run.started + 1 {
                job.state = .stopped
                job.doing = "The app closed before this finished."
            }
            job.usage = JobUsage.summary(job, job.activitySteps)
            let found = JobStore.Found(job: job, folder: folder)
            if state.isOver { finished[id] = found }
            jobs.append(found)
        }
        return jobs.sorted { ($0.job.created, $0.id) > ($1.job.created, $1.id) }
    }
}

package extension Job {
    var activityProvider: String? {
        guard let a = activity, a.tool == "AI gateway" else { return nil }
        switch a.location {
        case "Third party · OpenAI": return "ChatGPT"
        case "Third party · Anthropic": return "Claude"
        default: return nil
        }
    }

    var activitySteps: [JobStep] {
        guard let a = activity else { return [] }
        let label = [activityProvider, a.tool, a.model].compactMap { $0 }.joined(separator: " · ")
        var steps = [JobStep(.tool, label, step: "start", open: state == .working && a.steps == nil, at: created)]
        for (i, s) in (a.steps ?? []).enumerated() {
            let next = i + 1 < a.steps!.count ? a.steps![i + 1].at : a.ended
            steps.append(.init(.said, s.name, step: "step-\(i)", seconds: next.map { max(0, $0 - s.at) }, open: next == nil && state == .working, at: Date(timeIntervalSince1970: s.at)))
        }
        for (i, tool) in (a.tools ?? []).enumerated() {
            steps.append(.init(.command, tool.replacingOccurrences(of: ClaudeStream.server, with: ""), step: "call-\(i)", tool: tool, at: created))
        }
        if state.isOver { steps.append(.init(.state, doing ?? state.rawValue, step: "end", seconds: worked, wrong: state == .failed, at: ended ?? created)) }
        return steps
    }
}
