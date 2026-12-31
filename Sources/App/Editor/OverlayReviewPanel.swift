import Assist
import Document
import SwiftUI

enum OverlayReviewTiming: String, CaseIterable, Identifiable {
    case whole = "Whole video"
    case playhead = "Near playhead"

    var id: Self { self }

    /// The playhead and transcript are both on the source clock. Stay in the
    /// current kept stretch so a cut or inserted recording cannot move the target.
    func pass(_ words: [Word], timeline: Timeline, length: Double,
              recorded: Double, inOtherPart: Bool) -> OverlayPass {
        if self == .whole { return OverlayPass(words, in: timeline, length: length) }
        guard !inOtherPart, let range = timeline.kept(in: length).first(where: { $0.contains(recorded) }) else {
            return OverlayPass([], in: timeline, length: length)
        }
        let start = max(recorded - 5, range.start)
        let end = min(recorded + 5, range.end)
        return OverlayPass(words.filter { $0.middle >= start && $0.middle < end }, in: timeline, length: length)
    }
}

struct SuggestionReview: View {
    @ObservedObject var model: AppModel
    @ObservedObject var edit: EditorModel
    @ObservedObject var review: OverlaySuggestions
    @State private var pendingPass: OverlayPass?
    @State private var replacing = false
    @State private var timing = OverlayReviewTiming.whole
    @State private var timingProblem = ""
    @FocusState private var typing: Bool

    private var revising: Bool { review.showChat && (!review.drafts.isEmpty || !review.turns.isEmpty) }
    private var busy: Bool { review.running || review.chatting }

    var body: some View {
        GeometryReader { space in
            ScrollViewReader { scroll in
                Group {
                    if space.size.height < (review.drafts.isEmpty ? 265 : 360) {
                        // In a short tile, keep every control reachable in one scroll.
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                OverlayReviewProvider()
                                if review.drafts.isEmpty && review.turns.isEmpty {
                                    composer
                                    reviewContent
                                } else {
                                    reviewContent
                                    footer
                                }
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            OverlayReviewProvider()
                            ScrollView { reviewContent }.frame(maxHeight: .infinity)
                            footer
                        }
                    }
                }
                .onChange(of: review.turns.count) {
                    if let last = review.turns.last { scroll.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private var reviewContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            DisclosureGroup("My overlay style", isExpanded: $review.showStyle) {
                OverlayStyleFields(review: review)
            }.font(.callout)
            if revising && !review.drafts.isEmpty {
                Text("Select notes to revise, or leave them unchecked to revise all valid notes.")
                    .font(.caption).foregroundStyle(.quiet)
            }
            ForEach(review.drafts) { draft in
                KitLine()
                OverlayDraftRow(edit: edit, review: review, draft: draft, revising: revising)
            }
            ForEach(review.turns) { turn in
                chatMessage("You", turn.request, fromUser: true)
                chatMessage("AI Review", turn.answer, fromUser: false)
                    .id(turn.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var footer: some View {
        if !review.drafts.isEmpty { approvedBar }
        KitLine()
        composer
    }

    private var approvedBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                approvedCount
                approveAll
                Spacer(minLength: 0)
                makeApproved
            }
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        approvedCount
                        approveAll
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        approvedCount
                        approveAll
                    }
                }
                makeApproved
            }
        }
    }

    private var approvedCount: some View {
        Text("\(review.approved.count) of \(review.drafts.count) approved")
            .font(.caption).foregroundStyle(.quiet).fixedSize()
    }

    private var approveAll: some View {
        Button("Approve All") { review.approveAll() }
            .buttonStyle(.pill).controlSize(.small)
            .disabled(!review.canApproveAll || review.chatting)
            .help("Approve every note that has an instruction and fits the kept video.")
            .fixedSize()
    }

    private var makeApproved: some View {
        Button("Make Approved Overlays") { model.makeOverlays(approvedOnly: true) }
            .buttonStyle(.pillMain).disabled(review.approved.isEmpty || model.exporting || review.chatting)
            .howTo("Suggest Notes, step by step")
            .fixedSize()
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                if !review.drafts.isEmpty || !review.turns.isEmpty {
                    Menu(revising ? "Revise notes" : "New suggestions") {
                        Button("New suggestions") { review.showChat = false; timingProblem = "" }
                        Button("Revise notes") { review.showChat = true; timingProblem = "" }
                        if !review.turns.isEmpty { Button("Clear Chat") { review.clearChat() } }
                    }
                    .disabled(busy)
                    .accessibilityLabel("Review mode")
                }
                if review.drafts.isEmpty && review.turns.isEmpty { prompts }
                Spacer(minLength: 0)
                if revising {
                    Text(review.selection.isEmpty ? "Keep note timing" : "\(review.selection.count) selected")
                        .font(.caption).foregroundStyle(.quiet)
                        .help("Revisions keep the note timing. Select note numbers to limit changes.")
                } else {
                    Menu {
                        ForEach(OverlayReviewTiming.allCases) { choice in
                            Button {
                                timing = choice
                                timingProblem = ""
                            } label: {
                                if timing == choice { Label(choice.rawValue, systemImage: "checkmark") }
                                else { Text(choice.rawValue) }
                            }
                        }
                    } label: { Label(timing.rawValue, systemImage: "clock") }
                    .disabled(busy)
                    .accessibilityLabel("Timing: \(timing.rawValue)")
                    .help("Near playhead uses speech within five seconds on either side, in the current kept section.")
                }
            }.controlSize(.small)
            if !review.drafts.isEmpty || !review.turns.isEmpty { prompts }
            TextField(revising ? "Ask for a change…" : "Describe what to look for…", text: revising ? $review.request : $review.direction, axis: .vertical)
                .lineLimit(2...4).textFieldStyle(.kitBox).focused($typing).disabled(busy)
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { review.cancel() }
                } else if revising {
                    Button("Send") { review.send() }
                        .buttonStyle(.pillMain)
                        .disabled(review.drafts.isEmpty || review.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    Button("Suggest Notes", action: prepare)
                        .buttonStyle(.pillMain)
                        .disabled(edit.said.isEmpty || edit.notReady != nil)
                        .howTo("Suggest Notes, step by step")
                }
                if review.retry && !busy {
                    Button("Retry") { timingProblem = ""; review.start() }
                        .help("Continue from the first unfinished section.")
                }
                Spacer(minLength: 0)
            }.controlSize(.small)
            if let message = status {
                Text(message)
                    .font(.caption).foregroundStyle(review.saveProblem.isEmpty ? Kit.quiet : Kit.warn)
                    .lineLimit(2).help(message)
            }
        }
        .confirmationDialog("Replace suggestions and clear this chat, including edits and approvals?", isPresented: $replacing) {
            Button("Replace Suggestions", role: .destructive) { if let pendingPass { begin(pendingPass) } }
            Button("Cancel", role: .cancel) { pendingPass = nil }
        }
    }

    private var status: String? {
        if !review.saveProblem.isEmpty { return review.saveProblem }
        if !timingProblem.isEmpty { return timingProblem }
        if !review.status.isEmpty { return review.status }
        if let reason = edit.notReady { return reason }
        if edit.said.isEmpty { return "Open the words to make a transcript first." }
        return nil
    }

    private var prompts: some View {
        let choices = revising
            ? [("Shorter", "Shorten the selected overlay instructions."), ("Simpler", "Simplify the overlays and leave more breathing room.")]
            : [("Logos", "Suggest official logos at named brand mentions."), ("Headlines", "Suggest short headlines for the main points."),
               ("B-roll", "Suggest specific B-roll that illustrates what I am saying."),
               ("Captions", "Use concise captions on the most important spoken phrases. Keep the exact wording."),
               ("Speech rhythm", "Use the speaker’s pauses, repeated phrases and shifts of emphasis to time graphics and highlights."),
               ("Minimal", "Suggest sparse, understated text only at major turning points.")]
        return PillMenu {
            ForEach(choices, id: \.0) { title, prompt in
                Button(title) {
                    if revising { review.request = prompt } else { review.direction = prompt }
                    typing = true
                }.help(prompt)
            }
        } face: { Text(revising ? "Refine" : "Edit style").lineLimit(1) }
        .disabled(busy)
    }

    private func prepare() {
        let pass = timing.pass(edit.said, timeline: edit.timeline, length: edit.length,
                               recorded: edit.head.recorded, inOtherPart: edit.inOtherPart)
        guard !pass.batches.isEmpty else {
            timingProblem = timing == .playhead ? "Move the playhead to kept speech or choose Whole video." : "No kept speech in the main recording."
            return
        }
        timingProblem = ""
        if review.drafts.isEmpty && review.turns.isEmpty {
            begin(pass)
        } else {
            pendingPass = pass
            replacing = true
        }
    }

    private func begin(_ pass: OverlayPass) {
        pendingPass = nil
        review.remove(Set(review.drafts.map(\.id)))
        review.start(pass)
    }

    private func chatMessage(_ speaker: String, _ message: String, fromUser: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(speaker).font(.caption.weight(.semibold)).foregroundStyle(.quiet)
            Text(verbatim: message).font(.callout).textSelection(.enabled)
        }
        .padding(8)
        .background(.white.opacity(fromUser ? 0.12 : 0.06), in: RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: .infinity, alignment: fromUser ? .trailing : .leading)
    }
}

private struct OverlayReviewProvider: View {
    @ObservedObject private var connections = AIConnections.shared
    @AppStorage(AIRoute.defaultKey) private var defaultAI = ""
    @AppStorage(AIRoute.engineKey(.scripts)) private var scriptsAI = ""
    @AppStorage(AIRoute.modelKey(.scripts, .plan)) private var scriptsClaude = ""
    @AppStorage(AIRoute.modelKey(.scripts, .chatgpt)) private var scriptsChatGPT = ""
    @AppStorage(AIRoute.modelKey(.scripts, .claude)) private var scriptsKey = ""
    @AppStorage("claudeModel") private var claude = ""
    @AppStorage("codexModel") private var chatgpt = ""
    @AppStorage("claudeKeyModel") private var claudeKey = ""
    @Environment(\.stubbed) private var stubbed

    var body: some View {
        let _ = (defaultAI, scriptsAI, scriptsClaude, scriptsChatGPT, scriptsKey, claude, chatgpt, claudeKey)
        let defaults = stubbed ?? .standard
        let connected: Set<AIEngine>? = stubbed == nil ? connections.connected : [.plan, .chatgpt, .claude]
        HStack(spacing: 6) {
            Text(Self.label(defaults, connected: connected))
                .font(.caption).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            AISettingsButton.gear(.scripts)
        }
    }

    private static func label(_ defaults: UserDefaults, connected: Set<AIEngine>?) -> String {
        guard let engine = AIRoute.resolve(.scripts, defaults, connected: connected).engine else {
            return connected == nil ? "Scripts AI · Checking connection…" : "Scripts AI · Connect in settings"
        }
        let model = AIRoute.model(.scripts, engine, defaults)
        switch engine {
        case .plan: return "Scripts AI · Claude · " + (model ?? "Opus")
        case .chatgpt: return "Scripts AI · ChatGPT · " + (model ?? Codex.best)
        case .claude: return "Scripts AI · Claude API · " + (model ?? Claude.keyModels.first?.name ?? "Default model")
        default: return "Scripts AI"
        }
    }
}
