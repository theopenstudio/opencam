import Assist
import Document
import Foundation
import Jobs

extension AppModel {
    /// What a click on Make Overlays does.
    enum OverlayStep: Equatable {
        /// Not now, and why.
        case wait(String)
        /// Claude Code isn't there, and nothing starts.
        case noClaude
        /// The page with what Claude will get.
        case check
    }

    nonisolated static func overlayStep(wait: String?, noClaude: Bool, ownOnly: Bool = false) -> OverlayStep {
        if let wait { return .wait(wait) }
        return noClaude && !ownOnly ? .noClaude : .check
    }

    /// Stays at the top of the room long enough to read, with a way to what it's about.
    struct OverlayNotice: Equatable {
        let id = UUID()
        let text: String
        /// The job it opens.
        var job: String?
        /// The run whose takes to record it opens.
        var cards: String?
    }

    /// From the Overlays tab, the button over the picture and the Export menu. It shows what Claude will get, or says why not.
    func makeOverlays(approvedOnly: Bool = false) {
        guard let edit else { return }
        UserDefaults.standard.set("overlays", forKey: "editTab")
        let suggestions = edit.overlaySuggestions
        func current() -> OverlayBrief {
            OverlayBrief(edit.timeline, take: edit.take.movie, kit: edit.kits.kit, length: edit.length,
                         files: Set(edit.media?.fills.keys.map { $0 } ?? []),
                         suggestions: approvedOnly ? (suggestions.session, suggestions.approved) : nil)
        }
        let brief = current()
        if approvedOnly && (brief.isEmpty || brief.sent.count != brief.items.count) {
            return tell(.init(text: "Check your approved notes. A note is outside the kept video."))
        }
        switch Self.overlayStep(wait: edit.notReady, noClaude: false, ownOnly: brief.isOwnOnly) {
        case let .wait(why): tell(.init(text: why))
        case .noClaude: tell(.init(text: Self.noClaudeHere))
        case .check:
            edit.pause()
            edit.endGeneral()
            overlayBrief = current()
        }
    }

    static let noClaudeHere = "Install Claude Code or Codex and sign in to make overlays."

    /// `stays`: until the next one, or Dismiss.
    func tell(_ notice: OverlayNotice?, stays: Bool = false) {
        overlayNotice = notice
        guard let notice, !stays else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            MainActor.assumeIsolated { if self?.overlayNotice?.id == notice.id { self?.overlayNotice = nil } }
        }
    }

    /// The person saw `brief` and clicked Start. That is what is sent. Transitions aren't: the app puts those on the film itself.
    func startOverlays(_ brief: OverlayBrief, reviewed: OverlayRoute, engine: AIEngine, allowRetry: Bool) {
        guard overlayBrief?.id == brief.id else { return }
        overlayBrief = nil
        guard !brief.isEmpty, let edit, !edit.closed, !exporting, edit.notReady == nil,
              edit.take.movie == brief.take, brief.matches(edit) else {
            return tell(.init(text: "The edit changed. Review your notes again."))
        }
        let codexModel = engine == .chatgpt ? reviewed.chatgpt : nil
        if !brief.isOwnOnly {
            guard reviewed == OverlayRoute(.standard), engine == .plan || engine == .chatgpt else {
                return tell(.init(text: "Your AI settings changed. Review the selected plan again."))
            }
            guard engine == .chatgpt ? Codex.program != nil : jobs.answerBlock == nil else {
                return tell(.init(text: Self.noClaudeHere))
            }
            if engine == .chatgpt && OverlayRoute.unsupported(brief) {
                return tell(.init(text: "ChatGPT handles captions and zooms only. Review your notes before starting."))
            }
        }
        if brief.isOwnOnly {
            edit.useTransitions(brief.own.map(\.id))
            return tell(.init(text: brief.own.count == 1 ? "Your transition is on the film. Play it from the start of its note." : "Your transitions are on the film."))
        }
        var request = brief.overlays
        if let codexModel {
            request.codexModel = codexModel
            request.allowClaudeRetry = allowRetry && reviewed.fallback && jobs.answerBlock == nil
        }
        let wasOff = !jobs.isOn
        if wasOff { jobs.turn(on: true) }
        let training = TrainingFolder.standard
        let read = codexModel == nil && training.ensureOverlays() ? [training.overlayLessons, training.overlayInstructions].map { Job.Input(kind: .file, path: $0.path) } : []
        do {
            let id = try jobs.start(brief.sentence, takes: [brief.take], more: read, overlays: request)
            edit.useTransitions(brief.own.map(\.id))
            if brief.suggestionSession != nil { edit.overlaySuggestions.remove(Set(brief.sent.map(\.id))) }
            let provider = codexModel == nil ? "Claude" : "ChatGPT"
            tell(.init(text: "\(provider) started on your overlays. Follow it in Jobs.\(wasOff ? " Background jobs are now on." : "")", job: id))
        } catch {
            tell(nil)
            problem = "The overlays didn't start. \(error.localizedDescription)"
        }
    }
}

extension OverlayBrief {
    @MainActor func matches(_ edit: EditorModel) -> Bool {
        if let suggestionSession, suggestionSession != edit.overlaySuggestions.session { return false }
        let latest = OverlayBrief(edit.timeline, take: edit.take.movie, kit: edit.kits.kit, length: edit.length,
                                  files: Set(edit.media?.fills.keys.map { $0 } ?? []),
                                  suggestions: suggestionSession.map { ($0, edit.overlaySuggestions.approved) })
        return latest.items == items && latest.whole == whole
    }
}
