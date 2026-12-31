import Ideas
import Jobs
import SwiftUI

/// Review freezes exactly the request that Start job will send.
@MainActor final class TakeSkillDraft: ObservableObject {
    @Published var skill: Skill?
    @Published var prompt = ""
    @Published private(set) var review: JobAsk?
    @Published private(set) var started = false
    @Published private(set) var errorText: String?

    var words: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }

    func check(_ take: TakeItem) {
        guard !started, let skill, !words.isEmpty else { return }
        review = JobAsk(sentence: words, skill: skill, attached: [Attachment(take)])
    }

    func back() { review = nil; errorText = nil }

    func start(_ content: ContentModel, take: TakeItem) {
        guard !started, let review, review.attached == [Attachment(take)],
              let selected = review.skill, content.skills.contains(selected),
              let starter = content.starter, starter.block == nil else { return }
        do {
            try starter.start(review)
            started = true
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct TakeSkillSheet: View {
    @ObservedObject var content: ContentModel
    let take: TakeItem
    @StateObject var draft = TakeSkillDraft()
    let jobs: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings

    private var issue: (String, SettingsTab)? {
        if content.skills.isEmpty { return ("Choose a Skills folder containing a SKILL.md in each skill folder.", .content) }
        if let skill = draft.skill, !content.skills.contains(skill) { return ("This skill changed. Choose a skill again.", .content) }
        guard let starter = content.starter else { return ("Pick a recordings folder to start jobs.", .storage) }
        if let block = starter.block { return (block.text, .ai) }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.started ? "Job started" : draft.review == nil ? "Edit with skill" : "Review job").font(.kit(.title))
            Label(take.title, systemImage: "paperclip").lineLimit(1).truncationMode(.middle).help(take.movie.lastPathComponent)
            if let review = draft.review {
                Text(review.skill?.name ?? "").font(.headline)
                ScrollView { Text(review.sentence).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                    .frame(height: 90)
                if !draft.started { Text("Claude can edit this take in the background. The original recording stays intact.").foregroundStyle(.quiet) }
            } else {
                ContentSkillPicker(skills: content.skills, skill: $draft.skill).disabled(content.skills.isEmpty)
                TextField("What should Claude change?", text: $draft.prompt, axis: .vertical).lineLimit(3...6)
            }
            if !draft.started {
                if let (message, tab) = issue {
                    Text(message).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                    Button("Open Settings") {
                        tab.pick()
                        if tab == .ai { AIPage.overlays.pick() }
                        openSettings()
                    }
                } else if let error = draft.errorText {
                    Text(error).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button(draft.started ? "Done" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if draft.started {
                    Button("Open Jobs", action: jobs).buttonStyle(.mainPill)
                } else if draft.review != nil {
                    Button("Back") { draft.back() }
                    Button("Start job") { draft.start(content, take: take) }.buttonStyle(.mainPill).disabled(issue != nil)
                } else {
                    Button("Review") { draft.check(take) }.buttonStyle(.mainPill)
                        .disabled(issue != nil || draft.skill == nil || draft.words.isEmpty)
                }
            }
        }
        .padding(24).frame(width: 460)
    }
}
