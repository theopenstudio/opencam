import Assist
import Combine
import Document
import Foundation

/// The script chat of the take that is open. It is the same chat as Record's, about another script: this one follows the take, that one the prompter.
@MainActor
final class EditorChat {
    let model: ScriptChatModel
    static let help = "Chat about a take's script"
    /// Changes a script's file. The app sets it.
    var change: (_ file: URL, _ make: (String) throws -> String) throws -> Void = { _, _ in throw Trouble("The script can't be changed here.") }

    private weak var edit: EditorModel?
    /// The take's script, read once. nil inside: it has none.
    private var kept: Take.Script??
    private var watching: Set<AnyCancellable> = []

    init(source: ScriptChatModel.Source, talks: ScriptTalks) {
        model = ScriptChatModel(source: source, talks: talks, place: .editor)
        model.refresh = { [weak self] in self?.read() }
        model.change = { [weak self] make in
            guard let self, self.model.kind == .script, let file = self.model.script?.url else { throw Trouble("The script can't be changed here.") }
            defer { self.read() }
            try self.change(file, make)
        }
    }

    /// Another take is open, or none. With none the chat stays as it is, so an answer on its way still comes.
    func follow(_ new: EditorModel?) {
        guard new !== edit else { return }
        watching = []
        edit = new
        kept = nil
        guard let new else { return }
        new.$inspector.removeDuplicates().sink { [weak self] now in MainActor.assumeIsolated { if now == .chat { self?.read() } } }.store(in: &watching)
        // Its transcript is ready, or changed. Only a take with no script goes by it.
        new.$words.dropFirst().debounce(for: .milliseconds(300), scheduler: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.model.script == nil || self.model.kind == .said { self.readIfShown() } }
        }.store(in: &watching)
    }

    /// The script's file may have changed.
    func readIfShown() { if edit?.inspector == .chat { read() } }

    /// Looks again at what the take has.
    func read() {
        guard let edit else { return }
        if kept == nil { kept = .some(Take.load(for: edit.take.movie)?.script) }
        let about = Self.about(edit.take, script: kept ?? nil) { edit.saidInVideo }
        model.open(about?.script, as: about?.kind ?? .script, key: about?.key)
    }

    struct About {
        var script: PrompterScript
        var kind: ScriptPartner.Script.Kind
        var key: ScriptChatStore.Key
    }

    /// Its script's file while that is there. Then the lines it was recorded with. With no script, what was said. nil: there is nothing to talk about.
    static func about(_ take: TakeItem, script: Take.Script?, said: () -> String) -> About? {
        if let script {
            let file = script.path.map { URL(fileURLWithPath: $0) }
            if let file, let there = try? PrompterScript.load(file), !there.lines.isEmpty { return About(script: there, kind: .script, key: .init(url: file, title: there.title)) }
            let title = script.title.trimmingCharacters(in: .whitespacesAndNewlines), lines = PrompterScript(text: script.lines.joined(separator: "\n"), title: title, url: nil)
            // Scripts without a file and a title are not all the same one.
            if !lines.lines.isEmpty { return About(script: lines, kind: .recorded, key: file == nil && title.isEmpty ? .init(take: take.name) : .init(url: file, title: script.title)) }
        }
        let words = PrompterScript(text: said(), title: take.title, url: nil)
        return words.lines.isEmpty ? nil : About(script: words, kind: .said, key: .init(take: take.name))
    }
}

extension EditorModel {
    /// What is said in the video as it is cut now, a sentence on each line. With guests, who says it.
    var saidInVideo: String {
        guard case let .ready(words) = words else { return "" }
        let isCut = timeline.wordCuts(), names = Dictionary(guests.map { ($0.id, $0.name) }) { a, _ in a }
        var lines: [String] = [], line: [String] = [], who: String?
        func end() {
            if !line.isEmpty { lines.append((names.isEmpty ? "" : (who.flatMap { names[$0] } ?? "Me") + ": ") + line.joined(separator: " ")) }
            line = []
        }
        for word in words where !isCut(word) {
            if word.who != who { end(); who = word.who }
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            line.append(text)
            if let last = text.last, ".?!".contains(last) { end() }
        }
        end()
        return lines.joined(separator: "\n")
    }

    /// The chat about the take's script, beside the words. Click again to close it.
    func toggleChat() {
        Self.chatStays = showOverlays || inspector != .chat
        if Self.chatStays { Self.footageStays = false }
        showOverlays = false
        inspector = Self.chatStays ? .chat : .layers
    }

    /// The person left it open, as `footageStays`. Only one of the two is.
    static var chatStays: Bool {
        get { UserDefaults.standard.bool(forKey: "editorChatOpen") }
        set { UserDefaults.standard.set(newValue, forKey: "editorChatOpen") }
    }

    /// What the side panel goes back to after a layer's settings, and has in the next take.
    static var stays: Inspector? { footageStays ? .footage : chatStays ? .chat : nil }
}
