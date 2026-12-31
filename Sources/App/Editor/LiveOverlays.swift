import Agents
import Assist
import Document
import Editing
import Jobs
import SwiftUI

extension EditorModel {
    /// Called on the main actor by this job's set_layers tool. No queued file can land after Stop.
    func applyLive(_ incoming: [Layer], folder: URL) throws -> Int {
        guard !closed, isSettled, !original, notReady == nil else { throw JobTrouble("The editor is busy. Try again when ready.") }
        var merged = timeline.layers ?? []
        let takeID = AgentLibrary.id(take.movie)
        var finish: ((Bool) throws -> Void)?
        let found: JobStore.Found
        do {
            found = try JobStore.change(folder) { job in
                guard job.state == .working, job.inputs.contains(where: { $0.kind == .take && $0.url == take.movie }),
                      var plan = job.overlays, plan.liveRequest != nil, plan.liveVersion == versions.current else {
                    throw JobTrouble("Live editing stopped or the take version changed.")
                }
                var baseline = plan.liveBaseline ?? [:]
                for layer in incoming {
                    guard layer.by == job.id, !layer.id.isEmpty, layer.note == nil, layer.answered == nil else {
                        throw JobTrouble("Use stable layer IDs without note references.")
                    }
                    if let index = merged.firstIndex(where: { $0.id == layer.id }) {
                        guard merged[index].by == job.id else { throw JobTrouble("That ID belongs to another layer. Choose a unique ID.") }
                        // Any difference since our last write belongs to the editor.
                        guard merged[index] == baseline[layer.id] else { continue }
                        merged[index] = layer
                    } else {
                        guard baseline[layer.id] == nil else { continue }
                        merged.append(layer)
                    }
                    baseline[layer.id] = layer
                }
                guard baseline.count <= AgentNote.LayerChange.most else { throw JobTrouble("Too many live layers.") }
                let ids = merged.filter { $0.by == job.id }.map(\.id)
                plan.liveBaseline = baseline
                plan.laid[takeID] = ids.isEmpty ? nil : ids
                plan.unseen[takeID] = plan.laid[takeID]
                plan.problems[takeID] = nil
                if merged != (timeline.layers ?? []) { finish = try stageLiveLayers(merged) }
                job.overlays = plan
            }
        } catch {
            do { try finish?(false) } catch {
                problem = "Could not restore the previous edit: \(error.localizedDescription)"
                throw error
            }
            throw error
        }
        try finish?(true)
        return found.job.overlays?.count ?? 0
    }
}

struct LiveOverlays: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel
    @ObservedObject var jobs: JobCenter
    @State private var draft = ""
    @AppStorage(AIRoute.defaultKey) private var selected = ""
    @State private var signed: Bool?
    @Environment(\.stubbed) private var stubbed

    private var liveProblem: String? {
        if OverlayRoute(stubbed ?? .standard).plan != .plan {
            return "Live editing requires Claude. Choose the Claude plan in AI settings or use Make Overlays for ChatGPT."
        }
        guard let signed else { return "Checking Claude sign-in…" }
        return signed ? nil : "Sign in to Claude Code to edit live."
    }

    private var current: JobStore.Found? {
        for item in jobs.all {
            guard let plan = item.job.overlays, plan.liveRequest != nil, plan.liveVersion == edit.versions.current else { continue }
            if item.job.inputs.contains(where: { $0.kind == .take && $0.url == edit.take.movie }) { return item }
        }
        return nil
    }

    var body: some View {
        let found = current
        LiveOverlayCard(edit: edit, found: found, draft: $draft, turnsOn: !jobs.isOn,
                        blocked: liveProblem ?? (!jobs.canEditDirectly ? "Enable Let agents edit directly in AI settings." :
                            jobs.answerBlock?.text ?? (found == nil ? nil : jobs.block?.text)),
                        stop: { if let found { jobs.stop(found.id) } },
                        open: { if let found { model.openJob(found.id) } },
                        submit: { send($0, to: found) })
            .task(id: selected) {
                signed = nil
                guard OverlayRoute(stubbed ?? .standard).plan == .plan, stubbed == nil, NSClassFromString("XCTestCase") == nil else { return }
                let available = await OverlayRoute.signed(.plan)
                if !Task.isCancelled { signed = available }
            }
            .tourStop(.liveOverlays)
            .howTo("Live overlays, step by step")
    }

    private func send(_ text: String, to found: JobStore.Found?) {
        guard liveProblem == nil, model.edit === edit, !edit.closed, edit.isSettled, !model.exporting, !edit.original,
              edit.notReady == nil, jobs.canEditDirectly, jobs.answerBlock == nil else {
            return model.tell(.init(text: "Check the open take and AI settings before editing."))
        }
        if let found {
            if found.job.state == .needsYou { jobs.answer(found.id, text) }
            else if !jobs.change(found.id, text) { return model.tell(.init(text: jobs.refused?.why ?? "Couldn't send that change.")) }
        } else {
            edit.pause()
            edit.endGeneral()
            var plan = Job.Overlays()
            plan.liveRequest = text
            plan.liveVersion = edit.versions.current
            let training = TrainingFolder.standard
            let read = training.ensureOverlays() ? [training.overlayLessons, training.overlayInstructions].map { Job.Input(kind: .file, path: $0.path) } : []
            if !jobs.isOn { jobs.turn(on: true) }
            do {
                try jobs.start("\(Job.overlaysStart) live. Read my overlay instructions and lessons for style.\n\n\(text)",
                               takes: [edit.take.movie], more: read, overlays: plan)
            } catch { return model.tell(.init(text: error.localizedDescription)) }
        }
        draft = ""
    }
}

struct LiveOverlayCard: View {
    @ObservedObject var edit: EditorModel
    let found: JobStore.Found?
    @Binding var draft: String
    let turnsOn: Bool
    var blocked: String?
    let stop: () -> Void, open: () -> Void, submit: (String) -> Void
    @State private var reports: [String] = []

    nonisolated static func messages(_ steps: [JobStep]) -> [String] {
        steps.compactMap { step in
            if step.source == .reported && step.kind == .note { return "Claude · " + String(step.title.prefix(180)) }
            if step.source == .measured && [.answer, .note].contains(step.kind), step.title.hasPrefix("You said: ") {
                return "You · " + String(step.title.dropFirst(10).prefix(180))
            }
            return nil
        }
    }

    var body: some View {
        let job = found?.job
        let working = job?.state == .working || job?.state == .waiting
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 8) {
            Text("Live edit with Claude").font(.headline)
            Text(edit.take.title).font(.caption).foregroundStyle(.quiet).lineLimit(1)
            if let job {
                Text("You · " + (job.overlays?.liveRequest ?? "")).lineLimit(3)
                ForEach(Array(reports.suffix(4).enumerated()), id: \.offset) { _, line in Text(verbatim: line).lineLimit(3) }
                let count = (edit.timeline.layers ?? []).filter { $0.by == job.id }.count
                Button("\(job.state.rawValue.capitalized) · \(Job.Overlays.words(count)) on timeline", action: open)
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                if let question = job.question { Text(verbatim: question.text) }
                HStack {
                    if !job.state.isOver { Button("Stop", action: stop) }
                    Button(edit.undoName.map { "Undo " + $0 } ?? "Undo") { edit.undo() }.disabled(!edit.canUndo || !edit.isSettled)
                        .help("Undo the last editor action: " + (edit.undoName ?? "None"))
                    Button("Jobs", action: open)
                }.controlSize(.small)
            }
            if let question = job?.question, question.limit != nil || question.unpriced == true || question.file {
                Button("Review in Jobs", action: open)
            } else {
                TextField(job == nil ? "Describe what to add and when" : "What should Claude change?", text: $draft, axis: .vertical)
                    .lineLimit(2...5).kitField()
                if job == nil {
                    Text("Anthropic receives your instructions and material Claude reads. Keep this take open. For library B-roll, use Make Overlays with Claude.")
                    if turnsOn { Text("Start enables background Claude jobs for all takes.") }
                }
                if let blocked { Text(blocked).foregroundStyle(.quiet) }
                Button(job == nil ? "Start live edit" : job?.state == .needsYou ? "Send answer" : "Send change") { submit(text) }
                    .buttonStyle(.pillMain).disabled(working || text.isEmpty || blocked != nil)
                if working { Text("Send a change when Claude finishes or after Stop.").foregroundStyle(.quiet) }
            }
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
        .task(id: found.map { $0.folder.path + $0.job.state.rawValue }) {
            reports = []
            guard let url = found?.log else { return }
            var offset: UInt64 = 0
            while !Task.isCancelled {
                let from = offset
                let result = await Task.detached(priority: .utility) {
                    let read = JobLog.read(url, from: from)
                    return (Self.messages(read.steps), read.next)
                }.value
                guard !Task.isCancelled else { break }
                offset = result.1
                if !result.0.isEmpty { reports = Array((reports + result.0).suffix(4)) }
                if found?.job.state.isOver == true { break }
                try? await Task.sleep(for: .milliseconds(650))
            }
        }
    }
}
