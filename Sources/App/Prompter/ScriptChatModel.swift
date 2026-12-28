import Assist
import Capture
import Combine
import Document
import Foundation

/// The chat about the open script. It answers in words and suggests lines; only `use` changes the script, and only when the person clicks it.
/// Everything outside (the AI, the folders, the clock) is in `Source`, so tests pass their own.
@MainActor
final class ScriptChatModel: ObservableObject {
    static let openKey = "scriptChatOpen"
    /// What it is called in AI jobs.
    nonisolated static let job = "Script chat"

    struct Source {
        /// The AI Settings picked for Scripts. No tools.
        var run: @MainActor () throws -> ClaudeCode.Run
        /// Waits for the first check of what is connected.
        var ready: @MainActor () async -> Void = {}
        /// The same choice `run` makes, for AI jobs.
        var reader: @MainActor () -> String
        var connected: @MainActor () -> Bool
        var library: () -> ContentLibrary
        var defaults: UserDefaults
        var store: ScriptChatStore
        var today: () -> Date
        var trash: (URL) throws -> Void

        @MainActor static func live() -> Source {
            @MainActor func routed() throws -> (engine: AIEngine, run: ClaudeCode.Run) {
                try ScriptMaker.Source.routed(.standard, connected: AIConnections.shared.connected, key: ClaudeKey.read, label: job)
            }
            return Source(
                run: { try routed().run },
                ready: { await AIConnections.shared.ready() },
                reader: { ScriptMaker.Source.name((try? routed().engine) ?? .plan) },
                connected: { canAsk(.standard, connected: AIConnections.shared.connected) },
                library: { .now() },
                defaults: .standard,
                store: .standard,
                today: Date.init,
                trash: TrainingFolder.toTrash)
        }

        /// Not checked yet counts as yes: asking waits for the check.
        static func canAsk(_ d: UserDefaults, connected: Set<AIEngine>?) -> Bool {
            connected == nil || AIRoute.resolve(.scripts, d, connected: connected).engine != nil
        }
    }

    /// Why nothing can be asked now.
    enum Block: Equatable { case rolling, saving, noScript, noAI }

    @Published private(set) var chat = ScriptChat()
    /// The question being typed. Kept while the panel is closed or shows something else.
    @Published var message = ""
    /// An answer is on its way.
    @Published private(set) var working = false
    @Published var problem: String?
    /// Why a suggestion couldn't be used or undone, by its id.
    @Published private(set) var why: [UUID: String] = [:]
    @Published private(set) var hasCleared = false
    @Published private(set) var hasVersions = false
    /// The folder the person picked can't be found, so it answers with the built-in instructions.
    @Published private(set) var libraryMissing = false
    @Published var isOpen: Bool { didSet { source.defaults.set(isOpen, forKey: Self.openKey) } }
    /// Set by the Chat button, so the cursor goes in the box then and not at launch.
    var wantsTyping = false

    /// Changes the open script the way a line edit does. The app sets it.
    var change: (_ make: (String) throws -> String) throws -> Void = { _ in throw Trouble("The script can't be changed here.") }

    @Published private var state = EngineState.idle
    @Published private var script: PrompterScript?
    private var key: ScriptChatStore.Key?
    private var task: Task<Void, Never>?
    private let source: Source
    private var watching: AnyCancellable?

    init(source: Source) {
        self.source = source
        isOpen = source.defaults.bool(forKey: Self.openKey)
    }

    /// Follows the script that is open.
    func watch(_ prompter: PrompterModel) {
        watching = prompter.$script.sink { [weak self] now in MainActor.assumeIsolated { self?.open(now) } }
    }

    // MARK: What is open

    var block: Block? {
        switch state {
        case .recording: return .rolling
        case .finishing: return .saving
        case .idle, .paused: break
        }
        if script?.lines.isEmpty ?? true { return .noScript }
        return source.connected() ? nil : .noAI
    }

    /// Only the camera stops a change: with no AI connected, a suggestion that is already here can still be used.
    var canChange: Bool { (state == .idle || state == .paused) && !(script?.lines.isEmpty ?? true) }

    /// The camera's state. An answer on its way is stopped when a take starts or goes on.
    func engine(_ now: EngineState) {
        guard now != state else { return }
        state = now
        if now == .recording, working { stop("Stopped, because the camera is rolling.") }
    }

    func open(_ now: PrompterScript?) {
        let new = now.map { ScriptChatStore.Key(url: $0.url, title: $0.title) }
        script = now
        guard new != key else { return }
        stop(nil)
        key = new
        load()
    }

    /// The open script got another name, or its first file: the chat goes along.
    func follow(_ now: PrompterScript) {
        let new = ScriptChatStore.Key(url: now.url, title: now.title)
        guard let old = key, new != old else { return }
        do { try source.store.move(old, to: new) } catch { problem = "The chat could not be moved with the script: \(error.localizedDescription)" }
        key = new
    }

    private func load() {
        why = [:]
        problem = nil
        chat = key.map(source.store.load) ?? ScriptChat()
        libraryMissing = source.library().missing
        look()
    }

    private func look() {
        hasCleared = key.map(source.store.hasCleared) ?? false
        hasVersions = key.map(source.store.hasVersions) ?? false
    }

    private func save() {
        guard let key else { return }
        do { try source.store.save(chat, for: key) } catch { problem = "The chat could not be saved: \(error.localizedDescription)" }
    }

    // MARK: Asking

    /// The last question has no answer: it failed, was stopped, or the app was closed.
    var unanswered: Bool { !working && chat.lines.last?.who == .person }

    func send() {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, block == nil, !working else { return }
        guard text.count <= ScriptPartner.largestMessage else {
            problem = "That is too long to send. Keep it under \(ScriptPartner.largestMessage) characters."
            return
        }
        chat.lines.append(.init(who: .person, text: text, at: source.today()))
        message = ""
        problem = nil
        save()
        ask()
    }

    func askAgain() {
        guard unanswered, block == nil else { return }
        problem = nil
        ask()
    }

    func stop() { stop("Stopped.") }

    private func stop(_ why: String?) {
        guard working else { return }
        task?.cancel()
        task = nil
        working = false
        problem = why
    }

    private func ask() {
        guard let script, let question = chat.lines.last else { return }
        let before = Array(chat.lines.dropLast()), library = source.library()
        let now = ScriptPartner.Script(title: script.title, text: String(script.text.dropFirst(PrompterScript.start(of: script.text))), words: script.words)
        libraryMissing = library.missing
        working = true
        task = Task { [source] in
            do {
                await source.ready()
                try Task.checkCancellation()
                let run = try source.run(), engine = AIEngine(rawValue: source.reader()) ?? .claude
                let reads = await Task.detached { library.partner(short: ScriptPartner.isShort(words: now.words)) }.value
                try Task.checkCancellation()
                let answer = try await AIActivity(Self.job, tool: engine.jobTool, location: engine.location, model: AIRoute.model(.scripts, engine, source.defaults)).run {
                    try await ScriptPartner.ask(reads, now, chat: before, message: question.text, run: run)
                }
                // Stopped meanwhile, or another script was opened: its answer goes nowhere.
                try Task.checkCancellation()
                chat.lines.append(.init(who: .ai, text: answer.reply, suggestions: answer.suggestions, missed: answer.missed, at: source.today()))
                save()
            } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
            }
            working = false
            task = nil
        }
    }

    // MARK: Suggestions

    func suggestion(_ id: UUID) -> ScriptChat.Suggestion? { chat.lines.lazy.flatMap(\.suggestions).first { $0.id == id } }

    /// How many times its old lines are in the script as it is now. 1: it can be used.
    func places(_ s: ScriptChat.Suggestion) -> Int {
        guard let text = script?.text else { return 0 }
        return ScriptChange.count(s.old, in: text, from: PrompterScript.start(of: text))
    }

    /// Puts the new lines in the script. The whole script from before is kept first; without that nothing changes.
    func use(_ id: UUID) {
        guard canChange, let s = suggestion(id), s.state != .used, let key else { return }
        attempt(id) {
            var swap: ScriptChat.Swap?
            try change { now in
                let done = try ScriptChange.swap(s.old, for: s.new, in: now, from: PrompterScript.start(of: now))
                swap = .init(found: done.found, put: done.put, version: try source.store.keep(now, for: key, at: source.today()), after: ScriptChange.mark(done.text))
                return done.text
            }
            set(id) { $0.state = .used; $0.swap = swap }
        }
    }

    func undo(_ id: UUID) {
        guard canChange, let swap = suggestion(id)?.swap, let key else { return }
        attempt(id) {
            try change { now in
                let old = try ScriptChange.back(swap, in: now, before: source.store.version(swap.version, of: key))
                _ = try source.store.keep(now, for: key, at: source.today())
                return old
            }
            set(id) { $0.state = .open; $0.swap = nil }
        }
    }

    func leave(_ id: UUID) {
        why[id] = nil
        set(id) { if $0.state == .open { $0.state = .left } }
    }

    private func attempt(_ id: UUID, _ work: () throws -> Void) {
        why[id] = nil
        do { try work() } catch { why[id] = error.localizedDescription }
        look()
    }

    private func set(_ id: UUID, _ edit: (inout ScriptChat.Suggestion) -> Void) {
        for i in chat.lines.indices {
            guard let j = chat.lines[i].suggestions.firstIndex(where: { $0.id == id }) else { continue }
            edit(&chat.lines[i].suggestions[j])
            save()
            return
        }
    }

    // MARK: Clearing

    func clear() {
        guard let key else { return }
        stop(nil)
        do {
            try source.store.clear(key, trash: source.trash)
            load()
        } catch { problem = "The chat could not be cleared: \(error.localizedDescription)" }
    }

    func bringBack() {
        guard let key, !working else { return }
        do {
            try source.store.bringBack(key)
            load()
        } catch { problem = "The chat could not be brought back: \(error.localizedDescription)" }
    }

    /// Where the script's older versions are.
    var versions: URL? { hasVersions ? key.map(source.store.folder) : nil }
}
