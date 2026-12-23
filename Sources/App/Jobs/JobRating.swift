import Jobs
import SwiftUI

/// A rating never schedules work or changes approval. Each note keeps the
/// version that was on screen when the person began writing it.
struct JobRating: View {
    @ObservedObject var jobs: JobCenter
    let job: Job
    let version: Int?
    @State private var good: Bool?
    @State private var note = ""
    @State private var ratingVersion: Int?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Leave feedback").font(.kit(.title))
                Spacer()
                AISettingsButton(page: .learning) { Image(systemName: "gearshape") }
                    .buttonStyle(.round).accessibilityLabel("Training settings")
            }
            HStack(spacing: 8) {
                ForEach([true, false], id: \.self) { choice in
                    Button {
                        if good == nil { ratingVersion = version }
                        good = choice
                    } label: { Label(choice ? "Good" : "Bad", systemImage: choice ? "hand.thumbsup" : "hand.thumbsdown") }
                        .buttonStyle(.pill(on: good == choice))
                }
            }
            if let good {
                TextField(good ? "What worked? (optional)" : "What went wrong? (optional)", text: $note, axis: .vertical)
                    .lineLimit(2...6).kitField("pencil")
                Text("Saved on this Mac for training. No new work starts.").font(.kit(.small)).foregroundStyle(.quiet)
                HStack {
                    Button("Cancel") { reset() }.buttonStyle(.pill)
                    Button("Save") {
                        do {
                            try jobs.rate(job, version: ratingVersion, good: good, note: note)
                            reset()
                        } catch { problem = error.localizedDescription }
                    }.buttonStyle(.mainPill)
                }
                if let problem { Text(problem).font(.kit(.small)).foregroundStyle(Kit.amber) }
            }
            ForEach(job.feedback) { entry in
                KitLine()
                HStack {
                    Text((entry.good ? "Good" : "Bad") + (entry.version.map { " · v\($0)" } ?? "")).font(.kit(.body))
                    Spacer()
                    PillMenu {
                        ForEach(JobFeedback.Stage.allCases, id: \.self) { stage in
                            Button(stage.label) { jobs.move(entry, to: stage) }.disabled(stage == entry.stage)
                        }
                        if let file = entry.file {
                            Divider()
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        }
                    } face: { Text(entry.stage.label) }.controlSize(.small)
                }
                Text(entry.at.formatted(date: .abbreviated, time: .shortened)).font(.kit(.small)).foregroundStyle(.quiet)
                if !entry.note.isEmpty { Text(entry.note).font(.kit(.body)).textSelection(.enabled) }
            }
        }.howTo("Leave feedback", "Rate this job and keep a note for training.")
    }

    private func reset() { good = nil; note = ""; problem = nil; ratingVersion = nil }
}
