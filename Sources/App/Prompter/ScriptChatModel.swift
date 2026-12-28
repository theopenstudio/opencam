import Assist
import Capture
import Combine
import Document
import Foundation

/// One script's chat, for as long as someone has it open. Record and the editor share it when both are about the same script, so neither writes over the other.
/// An answer belongs to it, not to the place that asked. So it never lands in another script's chat, and is there when you come back.
@MainActor
final class ScriptTalk: ObservableObject {
    fileprivate(set) var key: ScriptChatStore.Key
    fileprivate let store: ScriptChatStore
    @Published fileprivate(set) var chat = ScriptChat()
    @Published fileprivate(set) var working = false
    @Published fileprivate(set) var problem: String?
    @Published fileprivate(set) var why: [UUID: String] = [:]
    @Published fileprivate(set) var hasCleared = false
    @Published fileprivate(set) var hasVersions = false
    fileprivate var task: Task<Void, Never>?

    fileprivate init(_ key: ScriptChatStore.Key, _ store: ScriptChatStore) {
        self.key = key
        self.store = store
        load()
    }

    fileprivate func load() {
        why = [:]
        problem = nil
        chat = store.load(key)
        look()
    }

    fileprivate func look() {
        hasCleared = store.hasCleared(key)
        hasVersions = store.hasVersions(key)
    }

    fileprivate func save() {
        do { try store.save(chat, for: key) } catch { problem = "The chat could not be saved: \(error.localizedDescription)" }
    }

    fileprivate func stop(_ why: String?) {
        guard working else { return }
        task?.cancel()
        task = nil
        working = false
        problem = why
    }
}

/// The chats that are open now, one for each script.
@MainActor
final class ScriptTalks {
    private struct Held { weak var talk: ScriptTalk? }
    private var open: [String: Held] = [:]

    fileprivate func talk(_ key: ScriptChatStore.Key, _ store: ScriptChatStore) -> ScriptTalk {
        if let there = open[key.id]?.talk { return there }
        let new = ScriptTalk(key, store)
        open = open.filter { $0.value.talk != nil }
        open[key.id] = Held(talk: new)
        return new
    }

    fileprivate func rename(_ talk: ScriptTalk, _ key: ScriptChatStore.Key) {
        if open[talk.key.id]?.talk === talk { open[talk.key.id] = nil }
        talk.key = key
        open[key.id] = Held(talk: talk)
    }

    fileprivate func stopAll(_ why: String) { for one in open.values { one.talk?.stop(why) } }
}

/// The chat about a script, in one place of the app. It answers in words and suggests lines; only `use` changes the script, and only when the person clicks it.
/// Everything outside (the AI, the folders, the clock) is in `Source`, so tests pass their own.
@MainActor
final class ScriptChatModel: ObservableObject {
    static let openKey = "scriptChatOpen"
    /// What it is called in AI jobs.
    nonisolated static let job = "Script chat"

    /// Record's chat is about the script you read from. The editor's is about the open take's.
    enum Place { case record, editor }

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

    let place: Place
    var chat: ScriptChat { talk?.chat ?? ScriptChat() }
    /// The question being typed. Each script has its own, kept while the panel is closed or shows something else.
    @Published var message = ""
    private var typed: [String: String] = [:]
    /// An answer is on its way.
    var working: Bool { talk?.working ?? false }
    var problem: String? { talk?.problem }
    /// Why a suggestion couldn't be used or undone, by its id.
    var why: [UUID: String] { talk?.why ?? [:] }
    var hasCleared: Bool { talk?.hasCleared ?? false }
    var hasVersions: Bool { talk?.hasVersions ?? false }
    /// The folder the person picked can't be found, so it answers with the built-in instructions.
    @Published private(set) var libraryMissing = false
    @Published var isOpen: Bool { didSet { source.defaults.set(isOpen, forKey: Self.openKey) } }
    /// Set by the Chat button, so the cursor goes in the box then and not at launch.
    var wantsTyping = false

    /// Changes the open script the way a line edit does. The app sets it.
    var change: (_ make: (String) throws -> String) throws -> Void = { _ in throw Trouble("The script can't be changed here.") }
    /// Looks at the script again before it is sent. The app sets it where the script isn't the one in the prompter.
    var refresh: () -> Void = {}

    @Published private var state = EngineState.idle
    @Published private(set) var script: PrompterScript?
    /// What the words are. Only a script with a file, or the one in the prompter, can be changed.
    @Published private(set) var kind = ScriptPartner.Script.Kind.script
    @Published private var talk: ScriptTalk? { didSet { heard = talk?.objectWillChange.sink { [weak self] _ in MainActor.assumeIsolated { self?.objectWillChange.send() } } } }
    private var heard: AnyCancellable?
    private let source: Source, talks: ScriptTalks
    private var watching: AnyCancellable?

    /// `talks`: the same one for every place in the app.
    init(source: Source, talks: ScriptTalks? = nil, place: Place = .record) {
        self.source = source
        self.talks = talks ?? ScriptTalks()
        self.place = place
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
    var canChange: Bool { kind == .script && (state == .idle || state == .paused) && !(script?.lines.isEmpty ?? true) }

    /// The camera's state. An answer on its way is stopped when a take starts or goes on.
    func engine(_ now: EngineState) {
        guard now != state else { return }
        state = now
        if now == .recording { talks.stopAll("Stopped, because the camera is rolling.") }
    }

    /// `key`: for words that are not a script, which have no file and no title of their own to go by.
    func open(_ now: PrompterScript?, as kind: ScriptPartner.Script.Kind = .script, key: ScriptChatStore.Key? = nil) {
        let new = now.map { key ?? ScriptChatStore.Key(url: $0.url, title: $0.title) }.map { talks.talk($0, source.store) }
        script = now
        if kind != self.kind { self.kind = kind }
        guard new !== talk else { return }
        if let talk { typed[talk.key.id] = message }
        message = new.flatMap { typed.removeValue(forKey: $0.key.id) } ?? ""
        talk = new
        libraryMissing = source.library().missing
    }

    /// The open script got another name, or its first file: the chat goes along.
    func follow(_ now: PrompterScript) {
        let new = ScriptChatStore.Key(url: now.url, title: now.title)
        guard let talk, new != talk.key else { return }
        do { try source.store.move(talk.key, to: new) } catch { talk.problem = "The chat could not be moved with the script: \(error.localizedDescription)" }
        talks.rename(talk, new)
    }

    // MARK: Asking

    /// The last question has no answer: it failed, was stopped, or the app was closed.
    var unanswered: Bool { !working && chat.lines.last?.who == .person }

    func send() {
        refresh()
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let talk, !text.isEmpty, block == nil, !working else { return }
        guard text.count <= ScriptPartner.largestMessage else {
            talk.problem = "That is too long to send. Keep it under \(ScriptPartner.largestMessage) characters."
            return
        }
        talk.chat.lines.append(.init(who: .person, text: text, at: source.today()))
        message = ""
        talk.problem = nil
        talk.save()
        ask()
    }

    func askAgain() {
        refresh()
        guard unanswered, block == nil else { return }
        talk?.problem = nil
        ask()
    }

    func stop() { talk?.stop("Stopped.") }

    private func ask() {
        guard let talk, let script, let question = talk.chat.lines.last else { return }
        let before = Array(talk.chat.lines.dropLast()), library = source.library()
        let now = ScriptPartner.Script(title: script.title, text: String(script.text.dropFirst(PrompterScript.start(of: script.text))), words: script.words, kind: kind)
        libraryMissing = library.missing
        talk.working = true
        talk.task = Task { [source] in
            do {
                await source.ready()
                try Task.checkCancellation()
                let run = try source.run(), engine = AIEngine(rawValue: source.reader()) ?? .claude
                let reads = await Task.detached { library.partner(short: ScriptPartner.isShort(words: now.words)) }.value
                try Task.checkCancellation()
                let answer = try await AIActivity(Self.job, tool: engine.jobTool, location: engine.location, model: AIRoute.model(.scripts, engine, source.defaults)).run {
                    try await ScriptPartner.ask(reads, now, chat: before, message: question.text, run: run)
                }
                // Stopped meanwhile.
                try Task.checkCancellation()
                talk.chat.lines.append(.init(who: .ai, text: answer.reply, suggestions: answer.suggestions, missed: answer.missed, at: source.today()))
                talk.save()
            } catch {
                guard !Task.isCancelled else { return }
                talk.problem = error.localizedDescription
            }
            talk.working = false
            talk.task = nil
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
        guard canChange, let s = suggestion(id), s.state != .used, let talk else { return }
        attempt(id) {
            var swap: ScriptChat.Swap?
            try change { now in
                let done = try ScriptChange.swap(s.old, for: s.new, in: now, from: PrompterScript.start(of: now))
                swap = .init(found: done.found, put: done.put, version: try source.store.keep(now, for: talk.key, at: source.today()), after: ScriptChange.mark(done.text))
                return done.text
            }
            set(id) { $0.state = .used; $0.swap = swap }
        }
    }

    func undo(_ id: UUID) {
        guard canChange, let swap = suggestion(id)?.swap, let talk else { return }
        attempt(id) {
            try change { now in
                let old = try ScriptChange.back(swap, in: now, before: source.store.version(swap.version, of: talk.key))
                _ = try source.store.keep(now, for: talk.key, at: source.today())
                return old
            }
            set(id) { $0.state = .open; $0.swap = nil }
        }
    }

    func leave(_ id: UUID) {
        talk?.why[id] = nil
        set(id) { if $0.state == .open { $0.state = .left } }
    }

    private func attempt(_ id: UUID, _ work: () throws -> Void) {
        talk?.why[id] = nil
        do { try work() } catch { talk?.why[id] = error.localizedDescription }
        talk?.look()
    }

    private func set(_ id: UUID, _ edit: (inout ScriptChat.Suggestion) -> Void) {
        guard let talk else { return }
        for i in talk.chat.lines.indices {
            guard let j = talk.chat.lines[i].suggestions.firstIndex(where: { $0.id == id }) else { continue }
            edit(&talk.chat.lines[i].suggestions[j])
            talk.save()
            return
        }
    }

    // MARK: Clearing

    func clear() {
        guard let talk else { return }
        talk.stop(nil)
        do {
            try source.store.clear(talk.key, trash: source.trash)
            talk.load()
        } catch { talk.problem = "The chat could not be cleared: \(error.localizedDescription)" }
    }

    func bringBack() {
        guard let talk, !working else { return }
        do {
            try source.store.bringBack(talk.key)
            talk.load()
        } catch { talk.problem = "The chat could not be brought back: \(error.localizedDescription)" }
    }

    /// Where the script's older versions are.
    var versions: URL? { hasVersions ? talk.map { source.store.folder($0.key) } : nil }
}
