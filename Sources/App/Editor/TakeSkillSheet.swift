import Assist
import Ideas
import Jobs
import SwiftUI

/// Review freezes exactly the request that Start job will send.
@MainActor final class TakeSkillDraft: ObservableObject {
    @Published var skill: Skill?
    @Published var prompt = ""
    @Published private(set) var review: JobAsk?
    @Published private(set) var reviewedPlan: OverlayRoute?
    @Published private(set) var started = false
    @Published private(set) var errorText: String?

    var words: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }

    func check(_ take: TakeItem, route: OverlayRoute) {
        guard !started, let skill, !words.isEmpty, route.plan == .plan || route.plan == .chatgpt else { return }
        reviewedPlan = route
        review = JobAsk(sentence: words, skill: skill, attached: [Attachment(take)],
                        codexModel: route.plan == .chatgpt ? route.chatgpt : nil)
    }

    func back() { review = nil; reviewedPlan = nil; errorText = nil }

    func start(_ content: ContentModel, take: TakeItem) {
        guard !started, let review, let reviewedPlan, reviewedPlan.label == OverlayRoute(content.defaults).label,
              review.attached == [Attachment(take)],
              let selected = review.skill, content.skills.contains(selected),
              let starter = content.starter,
              starter.block == nil || (starter.block == .noClaude && review.codexModel != nil) else { return }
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
    var stage: EditStage = .all
    @State private var showAll = false
    let jobs: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @AppStorage(AIRoute.defaultKey) private var plan = ""
    @AppStorage("claudeModel") private var claude = ""
    @AppStorage("codexModel") private var chatgpt = ""
    @State private var checkedPlan: AIEngine?
    @State private var connected = false
    @State private var connectionCheck = 0

    private var route: OverlayRoute { OverlayRoute(content.defaults) }

    private var issue: (String, SettingsTab)? {
        if content.skills.isEmpty { return ("Choose a Skills folder containing a SKILL.md in each skill folder.", .content) }
        if let skill = draft.skill, !content.skills.contains(skill) { return ("This skill changed. Choose a skill again.", .content) }
        guard let starter = content.starter else { return ("Pick a recordings folder to start jobs.", .storage) }
        guard route.plan == .chatgpt || route.plan == .plan else { return ("Choose a Claude or ChatGPT plan in AI settings.", .ai) }
        if let reviewed = draft.reviewedPlan, reviewed.label != route.label { return ("The AI plan changed. Go back and review it again.", .ai) }
        if let block = starter.block, block != .noClaude || route.plan != .chatgpt { return (block.text, .ai) }
        if checkedPlan != route.plan { return ("Checking the AI connection…", .ai) }
        if !connected { return ("Sign in to \(route.plan == .chatgpt ? "Codex" : "Claude Code") in AI settings.", .ai) }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.started ? "Job started" : draft.review == nil ? (stage == .all ? "Edit with skill" : stage.rawValue) : "Review job").font(.kit(.title))
            Label(take.title, systemImage: "paperclip").lineLimit(1).truncationMode(.middle).help(take.movie.lastPathComponent)
            if let review = draft.review {
                Text(review.skill?.name ?? "").font(.headline)
                ScrollView { Text(review.sentence).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                    .frame(height: 90)
                if !draft.started, review.codexModel != nil {
                    Text("OpenAI receives the selected SKILL.md, your instructions, and material used from this take, including transcript and preview frames. ChatGPT can apply cut marks and add editable layers, including reaction GIFs and timed chat graphics. Skills that need external scripts or shell tools can only use the edit steps available here.")
                        .foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    if let skill = review.skill { SkillTextDisclosure(file: skill.file) }
                } else if !draft.started {
                    Text("Claude can edit this take in the background. The original recording stays intact.").foregroundStyle(.quiet)
                }
            } else {
                let matching = stage.matches(content.skills)
                HStack {
                    ContentSkillPicker(skills: showAll || matching.isEmpty ? content.skills : matching, skill: $draft.skill)
                        .disabled(content.skills.isEmpty)
                    if stage != .all && !matching.isEmpty {
                        Button(showAll ? "Recommended" : "All skills") {
                            showAll.toggle()
                            if !showAll, !matching.contains(where: { $0.file == draft.skill?.file }) { draft.skill = matching.first }
                        }.buttonStyle(.pill)
                    }
                }
                if let skill = draft.skill { Text(skill.about).font(.callout).foregroundStyle(.quiet).lineLimit(3) }
                TextField("What should change?", text: $draft.prompt, axis: .vertical).lineLimit(3...6)
            }
            Text((draft.reviewedPlan ?? route).label).font(.caption).foregroundStyle(.quiet)
            if !draft.started {
                if let (message, tab) = issue {
                    Text(message).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                    Button("Open Settings") {
                        tab.pick()
                        if tab == .ai { (content.starter?.block == .off ? AIPage.overlays : AIPage.connections).pick() }
                        openSettings()
                    }
                    if checkedPlan == route.plan, !connected, tab == .ai {
                        Button("Check connection again") { checkedPlan = nil; connectionCheck += 1 }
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
                    Button("Review") { draft.check(take, route: route) }.buttonStyle(.mainPill)
                        .disabled(issue != nil || draft.skill == nil || draft.words.isEmpty)
                }
            }
        }
        .padding(24).frame(width: 460)
        .onAppear {
            if stage != .all && draft.review == nil && draft.skill == nil {
                draft.skill = stage.matches(content.skills).first
                if draft.prompt.isEmpty { draft.prompt = stage.direction }
            }
        }
        .task(id: "\(route.plan?.rawValue ?? "")-\(connectionCheck)") {
            guard let plan = route.plan else { return }
            let ready = await OverlayRoute.signed(plan)
            guard !Task.isCancelled else { return }
            connected = ready
            checkedPlan = plan
        }
    }
}

private struct SkillTextDisclosure: View {
    let file: URL
    @State private var expanded = false
    @State private var words: String?

    var body: some View {
        DisclosureGroup("Skill instructions", isExpanded: $expanded) {
            ScrollView {
                Text(words ?? "Reading skill instructions…")
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }.frame(height: 140)
        }
        .task(id: expanded) {
            guard expanded else { return }
            words = (try? Self.read(file)) ?? "This skill file could not be read or exceeds 64 KiB."
        }
    }

    private static func read(_ file: URL) throws -> String? {
        let limit = 64 * 1024
        let source = try FileHandle(forReadingFrom: file)
        defer { try? source.close() }
        guard let data = try source.read(upToCount: limit + 1), data.count <= limit else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
