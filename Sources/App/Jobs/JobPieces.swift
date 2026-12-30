import AppKit
import Jobs
import QuickLookThumbnailing
import SwiftUI

struct StopButton: View {
    let job: Job
    var many = false
    let stop: () -> Void

    var body: some View {
        Button(action: stop) {
            Image(systemName: "stop.fill").font(.system(size: 10)).frame(width: 28, height: 28).background(Kit.stop, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).focusable(false)
        .help(job.activity != nil ? "Stops this. Nothing is saved from it." : many ? "Stops the jobs of this request that aren't done. What was made is kept." : job.outside ? "Tells the session that does this job to stop. What was made is kept." : "Stops only this job. What was made is kept.").accessibilityLabel(many ? "Stop these jobs" : "Stop the job")
    }
}

/// Says the state. Not to press.
struct StatePill: View {
    let state: Job.State

    static func name(_ s: Job.State) -> String {
        switch s {
        case .waiting: return "In line"
        case .working: return "Working"
        case .needsYou: return "Needs you"
        case .toReview: return "To review"
        case .done: return "Done"
        case .stopped: return "Stopped"
        case .failed: return "Didn't work"
        }
    }

    var body: some View {
        let tint: Color? = [.needsYou: Kit.amber, .toReview: Kit.amber, .done: Kit.green, .failed: Kit.red][state]
        Text(Self.name(state)).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: 28)
            .background((tint ?? .white).opacity(tint == nil ? 0.12 : 0.24), in: Capsule())
            .overlay(Capsule().strokeBorder((tint ?? .white).opacity(tint == nil ? 0.22 : 0.75)))
    }
}

struct ProgressLine: View {
    let part: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: geo.size.width * min(max(part, 0), 1))
            }
        }
        .frame(height: 3)
        .accessibilityElement().accessibilityLabel("Progress").accessibilityValue("\(Int(part * 100)) percent")
    }
}

/// A small picture of any file, made by macOS. Its name when there is none.
struct FilePicture: View {
    let url: URL
    var name: String?
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.white.opacity(0.14)
            if let image { Image(nsImage: image).resizable().scaledToFill() } else {
                Text(name ?? url.deletingPathExtension().lastPathComponent).font(.system(size: 10.5, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center).padding(4)
            }
        }
        .task(id: url) {
            let ask = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 160, height: 160), scale: 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: ask).nsImage
        }
    }
}

/// The question, with the ways to answer it. The same in a row and on the page.
struct AnswerButtons: View {
    let jobs: JobCenter
    let id: String
    let question: Job.Question
    @State private var typing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 7, line: 7) {
                if let limit = question.limit {
                    Button(question.unpriced == true ? "Allow this one" : "Allow \(JobDesk.money((limit * 100).rounded(.up) / 100)) in all") { jobs.allow(id, true) }.buttonStyle(.mainPill)
                    Button("No, go on without it") { jobs.allow(id, false) }.buttonStyle(.pill)
                } else {
                    if question.file { Button("Choose a file") { choose() }.buttonStyle(.mainPill) }
                    ForEach(Array(question.options.enumerated()), id: \.offset) { _, o in Button(o) { jobs.answer(id, o) }.buttonStyle(.pill) }
                    Button("Type an answer") { typing.toggle(); focused = typing }.buttonStyle(.pill(on: typing))
                }
            }
            if typing {
                TextField("Your answer", text: $text).kitField().focused($focused).frame(maxWidth: 460)
                    .onSubmit { if !text.trimmingCharacters(in: .whitespaces).isEmpty { jobs.answer(id, text); typing = false } }
            }
        }
        .focusable(false)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "Claude can read this file from then on, in this job."
        panel.prompt = "Use This File"
        if panel.runModal() == .OK, let url = panel.url { jobs.answer(id, file: url) }
    }
}

/// What can be done with a job, for its row, its page and a right-click.
struct JobMenu: View {
    let model: AppModel
    let jobs: JobCenter
    let found: JobStore.Found

    var body: some View {
        let job = found.job
        if job.hasTakesToRecord { Button("See Takes to Record") { model.openCards(job.id) } }
        if job.state == .toReview { Button("Looks Good") { jobs.approve(job.id) } }
        if job.canStop { Button("Stop") { jobs.stop(job.id) } }
        if job.canContinue { Button("Continue") { jobs.carryOn(job.id) } }
        if let take = model.take(of: job) { Button("Open in Cutting Room") { model.openEditor(take) } }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([found.folder]) }
        Divider()
        Button("Move to Trash") { jobs.trash(job.id) }.disabled(job.state == .working)
            .help("The job's folder, with its log and files. Finished videos in the take's exports stay. You can get it back from the Trash.")
    }
}

/// A take's jobs, in its menu. Shown only when there are some.
struct TakeJobsMenu: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter
    let take: TakeItem

    var body: some View {
        let all = jobs.of(take.movie)
        if !all.isEmpty {
            Menu("Jobs") {
                ForEach(all) { f in
                    Button("\(JobRow.short(JobRow.title(f.job, jobs.look.laid[f.id]))), \(StatePill.name(f.job.state).lowercased())") { model.openJob(f.id) }
                }
            }
            .help(HelpCatalog.tip("Jobs"))
        }
    }
}

extension JobRow {
    /// Its first line, or the start of it.
    static func short(_ text: String, _ most: Int = 48) -> String {
        let line = text.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? text
        return line.count > most ? line.prefix(most - 1) + "\u{2026}" : line
    }
}

extension AppModel {
    func openJob(_ id: String) {
        go(.jobs)
        if page == .jobs { jobs.open(id) }
    }

    /// The first take it works from, if it's still here.
    func take(of job: Job) -> TakeItem? {
        job.inputs.lazy.filter { $0.kind == .take }.compactMap { i in self.library.takes.first { $0.movie.lastPathComponent == i.url.lastPathComponent } }.first
    }
}
