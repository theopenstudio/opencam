import AppKit
import Combine
import CoreServices
import Ideas
import Jobs
import SwiftUI

/// The rooms that come from the person's own folders, and Home.
enum ContentRoom: String, CaseIterable, Identifiable {
    case home, ideas, skills, styles
    var id: String { rawValue }

    var label: String {
        switch self {
        case .home: return "Home"
        case .ideas: return "Ideas"
        case .skills: return "Skills"
        case .styles: return "Styles"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .ideas: return "lightbulb"
        case .skills: return "star"
        case .styles: return "paintpalette"
        }
    }
}

/// What Home, Ideas, Skills and Styles show. It reads the folders again when something in them changes, so what Claude adds is there at once.
@MainActor final class ContentModel: ObservableObject {
    @Published private(set) var ideas: [Idea] = []
    /// Stages whose folder is set and can't be opened.
    @Published private(set) var gone: [Idea.Stage] = []
    @Published private(set) var unreadable: [URL] = []
    @Published private(set) var skills: [Skill] = []
    @Published private(set) var styles: [Style] = []
    /// Why the last thing could not be done.
    @Published var problem: String?
    /// The idea that is open in Ideas.
    @Published var open: String?
    /// The takes to record are shown, instead of a stage.
    @Published var cards: CardsPage?
    /// Edit was chosen for the idea that opens: its page starts with the cursor in the title.
    @Published var editing = false
    /// The words of the open idea. They are kept here, so they outlive the room when they can't be saved.
    @Published var draft: IdeaDraft? { didSet { saved = draft?.$idea.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() } } }
    /// The folders were read at least once.
    @Published private(set) var isRead = false

    weak var jobs: JobsFeed? { didSet { listen() } }
    weak var starter: AskStarter? { didSet { objectWillChange.send() } }
    weak var answerer: QuickAnswerer? { didSet { objectWillChange.send() } }
    weak var library: LibraryFeed? { didSet { listen() } }

    /// The last question and its answer. It stays until it's closed, or something else is asked.
    @Published private(set) var answer: QuickAnswer?
    /// Something was to start, or a question to be answered, and couldn't.
    @Published private var wanted = false
    @Published private var asking = false
    private var asked: (ask: JobAsk, at: Date)?
    let defaults: UserDefaults
    private var feeds: Set<AnyCancellable> = [], settings: AnyCancellable?, saved: AnyCancellable?, quits: AnyCancellable?
    private var watch: FolderWatch?, watched: [URL] = [], reading = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.follow() } }
        // The app quits, whatever room it is in.
        quits = NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification).sink { [weak self] _ in MainActor.assumeIsolated { self?.draft?.saveNow() } }
    }

    var store: IdeaStore? { ContentFolders.ideas(defaults) }

    /// A room with nothing behind it isn't there. Home needs something of its own to show: a takes list alone is the Cutting room's.
    func shows(_ room: ContentRoom) -> Bool {
        switch room {
        case .home: return !waiting.isEmpty || jobs.map { !$0.working.isEmpty || !$0.toReview.isEmpty } ?? false || !(library?.newest.isEmpty ?? true)
        // Words that aren't saved keep the room, also when its folder isn't picked any more.
        case .ideas: return store != nil || draft?.change != nil
        case .skills: return !skills.isEmpty
        case .styles: return !styles.isEmpty
        }
    }

    /// Whether what Home has is known. Jobs and the Library take a moment after the app opens.
    var knowsHome: Bool { isRead && (jobs?.isRead ?? true) && (library?.isRead ?? true) }

    private static let homeKey = "homeWasThere"
    /// Whether Home had something the last time the folders were read. Known before they are read again.
    var homeWasThere: Bool { defaults.bool(forKey: Self.homeKey) }
    func keepHome() {
        let now = shows(.home)
        if now != homeWasThere { defaults.set(now, forKey: Self.homeKey) }
    }

    func count(_ room: ContentRoom) -> Int? {
        switch room {
        case .home, .styles: return nil
        case .ideas: return waiting.count
        case .skills: return skills.count
        }
    }

    /// Ideas nothing has been started from.
    var waiting: [Idea] { ideas.filter { $0.stage == .idea } }

    func stages() -> [Idea.Stage] { Idea.Stage.allCases.filter { store?.folders[$0] != nil } }

    // MARK: Reading

    private var folders: [URL] { (Idea.Stage.allCases.map(ContentFolders.key) + [ContentFolders.skills, ContentFolders.styles]).compactMap { ContentFolders.folder($0, defaults) } }

    /// Starts reading, and goes on when the folders or what is in them changes.
    func follow() {
        let now = folders
        guard now != watched || !isRead else { return }
        watched = now
        watch = now.isEmpty ? nil : FolderWatch(now) { [weak self] in Task { @MainActor in await self?.read() } }
        Task { await read() }
    }

    /// The page of cards one run made. Words of an open idea are saved first, and if they can't be, its page stays open.
    func showCards(of run: String) async {
        if let draft, draft.change != nil { _ = await draft.save() }
        if draft?.change == nil { (draft, open) = (nil, nil) }
        cards = .init(run: run)
        await read()
    }

    func read() async {
        reading += 1
        let mine = reading, store = store, s = ContentFolders.folder(ContentFolders.skills, defaults), t = ContentFolders.folder(ContentFolders.styles, defaults)
        let found = await Task.detached(priority: .userInitiated) {
            (Result { try store?.list() ?? .init() }, s.map(KnowHow.skills) ?? [], t.map(KnowHow.styles) ?? [])
        }.value
        guard mine == reading else { return }
        if case .success(let all) = found.0 {
            if ideas != all.ideas { ideas = all.ideas }
            if gone != all.gone { gone = all.gone }
            if unreadable != all.unreadable { unreadable = all.unreadable }
        }
        if skills != found.1 { skills = found.1 }
        if styles != found.2 { styles = found.2 }
        if !isRead { isRead = true }
    }

    private func listen() {
        feeds = []
        for feed in [jobs?.changed, library?.changed].compactMap({ $0 }) { feed.sink { [weak self] in self?.objectWillChange.send() }.store(in: &feeds) }
        objectWillChange.send()
    }

    // MARK: Jobs

    /// Why the last job didn't start, as long as that is still so.
    var blocked: JobEngine.Block? { asking ? answerer?.answerBlock : wanted ? starter?.block : nil }
    func dropBlocked() { (wanted, asking) = (false, false) }

    /// What was typed in Home's box: a question is answered, anything else is a job. false: the room says why not, and the words stay.
    func send(_ ask: JobAsk) -> Bool {
        guard ask.isQuick, answerer != nil else {
            guard start(ask) else { return false }
            closeAnswer()
            return true
        }
        return self.ask(ask.sentence)
    }

    func ask(_ question: String) -> Bool {
        guard let answerer else { return false }
        (wanted, asking) = (false, answerer.answerBlock != nil)
        guard !asking else { return false }
        problem = nil
        let new = QuickAnswer(question: question)
        answer = new
        answerer.ask(question) { [weak self] event in
            // Something else was asked since.
            guard self?.answer?.id == new.id else { return }
            self?.answer?.hear(event)
        }
        return true
    }

    func closeAnswer() {
        guard let was = answer else { return }
        answer = nil
        if !was.isDone { answerer?.stopAnswer() }
    }

    /// The same question, with the time a job has.
    func makeAnswerAJob() {
        guard let answer, start(.init(sentence: answer.question)) else { return }
        closeAnswer()
    }

    /// false: it didn't start, and the room says why.
    @discardableResult func start(_ ask: JobAsk, now: Date = Date()) -> Bool {
        guard let starter else { return false }
        (wanted, asking) = (starter.block != nil, false)
        guard !wanted else { return false }
        // The second half of a double click.
        if let asked, asked.ask == ask, now.timeIntervalSince(asked.at) < 2 { return false }
        do {
            try starter.start(ask)
            asked = (ask, now)
            problem = nil
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    // MARK: Changing ideas

    func add(title: String, thought: String = "") async -> Idea? {
        guard let store else { return nil }
        return await run { try store.add(title: title, thought: thought) }
    }

    /// nil: it wasn't saved, and `problem` says why.
    @discardableResult func change(_ id: String, _ change: Idea.Change) async -> Idea? {
        guard let store else { return nil }
        return await run { try store.update(id, change) }
    }

    /// To the Trash, whole. Words of it that are being written are saved first, so they are in the Trash with it. nil: it is still there, and the room says why.
    func trash(_ idea: Idea) async -> TakeLibrary.Moved? {
        guard let store else { return nil }
        var id = idea.id
        if let draft, draft.idea.file == idea.file {
            guard await draft.save() else {
                problem = "\u{201C}\(idea.title)\u{201D} has words that aren't saved yet, so it wasn't deleted. Open it and pick what to keep first."
                return nil
            }
            // The first save gives an older idea its permanent id.
            id = draft.idea.id
        }
        let asked = id
        switch await Task.detached(priority: .userInitiated, operation: { Result { try store.trash(asked) } }).value {
        case .success(let went):
            if recording?.id == asked { recording = nil }
            if writing?.id == asked { writing = nil }
            problem = nil
            await read()
            if let draft, draft.idea.id == asked { self.draft = nil }
            if open == idea.id || open == asked { open = nil }
            return .init(from: went.from, to: went.to ?? went.from)
        case .failure(let error):
            problem = error.localizedDescription
            return nil
        }
    }

    private func run(_ body: @escaping @Sendable () throws -> Idea) async -> Idea? {
        let result = await Task.detached(priority: .userInitiated) { Result { try body() } }.value
        switch result {
        case .success(let idea):
            await read()
            return idea
        case .failure(let error):
            problem = error.localizedDescription
            return nil
        }
    }

    // MARK: Recording and writing from an idea

    private var recording: (id: String, name: String)?
    private var writing: (id: String, title: String)?

    /// An idea's script, to be read in Record. Without one, the thought, or only the title. The next take is linked to the idea.
    func script(for idea: Idea) -> PrompterScript {
        let text = [idea.script, idea.thought, idea.title].first { !PrompterScript(text: $0, title: "", url: nil).lines.isEmpty } ?? idea.title
        recording = (idea.id, ScriptFile.fileName(idea.title))
        return PrompterScript(text: text, title: idea.title, url: nil)
    }

    /// A new take was saved. It belongs to the idea only if the idea's script was still the one to read. Says which rough take the idea came from, if it did.
    @discardableResult func recorded(_ take: String, reading script: PrompterScript?) -> String? {
        guard let (id, name) = recording else { return nil }
        guard let script, Self.isSame(script.title, name) else { recording = nil; return nil }
        let rough = ideas.first { $0.id == id }?.plan?.rough
        Task {
            // The first save gives an older idea its permanent id.
            if let idea = await change(id, .init(add: [.takes: [take]])), recording?.id == id { recording = (idea.id, name) }
        }
        return rough
    }

    /// A script that was edited while it was read is saved as a file with the idea's title, and a number if there was one.
    nonisolated static func isSame(_ title: String, _ name: String) -> Bool {
        let title = ScriptFile.fileName(title)
        guard title.hasPrefix(name) else { return false }
        let rest = title.dropFirst(name.count)
        return rest.isEmpty || rest.first == " " && rest.count > 1 && rest.dropFirst().allSatisfy(\.isNumber)
    }

    /// What Generate Script starts with.
    func about(_ idea: Idea) -> String {
        writing = (idea.id, idea.title)
        return [idea.title, idea.thought, idea.source ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Generate Script wrote one. It goes into the idea if it was made from it and the idea has none. The script's own file stays.
    func wrote(_ script: URL, about: String) {
        guard let (id, title) = writing, about.contains(title), let store, let text = try? ScriptFile(script).text else { return }
        writing = nil
        recording = (id, ScriptFile.fileName(script.deletingPathExtension().lastPathComponent))
        let name = recording!.name
        Task {
            let new = await run {
                let idea = try store.get(id)
                return idea.hasScript ? idea : try store.update(id, .init(script: text, seen: idea.version))
            }
            if let new, recording?.id == id { recording = (new.id, name) }
        }
    }
}

/// A question on Home, and what Claude says to it.
struct QuickAnswer: Identifiable, Equatable {
    let id = UUID()
    let question: String
    var words = ""
    /// What it looked at, in order, each once.
    var steps: [String] = []
    var shown: [Job.Shown] = []
    var isDone = false
    var problem: String?

    mutating func hear(_ event: QuickAsk.Event) {
        switch event {
        case let .step(s): if !steps.contains(s) { steps.append(s) }
        case let .words(w): words = w
        case let .shown(s): shown = Job.Shown.joined(shown, s, most: 30)
        case let .end(wrong): (isDone, problem) = (true, wrong)
        }
    }
}

/// Says when anything in some folders changes. Only looks.
final class FolderWatch {
    private var stream: FSEventStreamRef?
    private let changed: () -> Void

    init(_ folders: [URL], _ changed: @escaping () -> Void) {
        self.changed = changed
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in Unmanaged<FolderWatch>.fromOpaque(info!).takeUnretainedValue().changed() }, &context,
                                     folders.map(\.path) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
