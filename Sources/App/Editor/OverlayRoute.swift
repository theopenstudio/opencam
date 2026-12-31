import Assist
import Document
import Foundation
import Jobs
import SwiftUI

/// The review and its Start button must agree even if Settings changes behind the sheet.
struct OverlayRoute: Equatable, Sendable {
    let plan: AIEngine?
    let claude: String
    let chatgpt: String
    let fallback: Bool

    init(_ d: UserDefaults) {
        plan = AIRoute.pickedDefault(d)
        claude = AIRoute.planModel(.plan, d) ?? "opus"
        chatgpt = AIRoute.planModel(.chatgpt, d) ?? Codex.best
        fallback = AIRoute.fallbackEnabled(d)
    }

    var label: String {
        switch plan {
        case .plan: return "Claude · " + claude.capitalized
        case .chatgpt: return "ChatGPT · " + chatgpt
        default: return "Choose a plan before starting"
        }
    }

    func request(_ brief: OverlayBrief, engine: AIEngine, allowRetry: Bool) -> Job.Overlays {
        var request = brief.overlays
        if engine == .chatgpt {
            request.codexModel = chatgpt
            request.allowClaudeRetry = allowRetry && fallback
        }
        return request
    }

    func retryProblem(_ job: Job) -> String? {
        guard job.isFromOverlays else { return nil }
        let previous: AIEngine = job.overlays?.codexModel == nil ? .plan : .chatgpt
        if plan == previous { return nil }
        return "This job uses \(previous == .plan ? "Claude" : "ChatGPT"). Open the take and start Make Overlays again with your current plan. To continue this job, choose its original plan in AI settings."
    }

    /// Overlay jobs use the local CLIs directly even when text features use a gateway.
    @MainActor static func signed(_ engine: AIEngine) async -> Bool {
        switch engine {
        case .chatgpt: return await AIConnections.signed(Codex.program, ["login", "status"]) == .ready
        case .plan: return await AIConnections.signed(ClaudeCode.program, ["auth", "status"]) == .ready
        default: return false
        }
    }

    static func unsupported(_ brief: OverlayBrief) -> Bool {
        func needsAssets(_ words: String) -> Bool {
            let terms = ["meme", "animat", "conversation", "chat bubble", "logo", "graphic", "b-roll", "broll", "sound effect", "screenshot", "photo", "picture", "video clip", "gif", "music"]
            return terms.contains { words.localizedCaseInsensitiveContains($0) }
        }
        if needsAssets(brief.whole) { return true }
        return brief.sent.contains { item in
            if item.link != nil || needsAssets(item.text) { return true }
            guard let tag = item.tag else {
                return !["caption", "zoom", "text", "headline", "title"].contains { item.text.localizedCaseInsensitiveContains($0) }
            }
            return ![Note.Tag.headline, .text, .zoom].contains(tag)
        }
    }
}

struct OverlayPlanLabel: View {
    @AppStorage(AIRoute.defaultKey) private var selected = ""
    @AppStorage("claudeModel") private var claude = ""
    @AppStorage("codexModel") private var codex = ""
    @Environment(\.stubbed) private var stubbed
    var body: some View {
        HStack {
            Text("Make Overlays · " + OverlayRoute(stubbed ?? .standard).label)
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            AISettingsButton(page: .connections) { Label("AI settings", systemImage: "gearshape") }
                .buttonStyle(.pill).fixedSize()
        }
    }
}
