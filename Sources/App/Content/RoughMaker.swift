import Agents
import Assist
import Document
import Editing
import Foundation
import Ideas
import Render
import Transcription

/// Makes takes to record out of a rough one: listens, finds the story, writes the scripts, and saves them as ideas all at once.
/// Nothing is saved before the end, so a run that is stopped, fails or loses the app leaves nothing. The rough take is only read.
@MainActor final class RoughMaker: ObservableObject {
    /// Everything it uses that isn't its own. Tests bring their own.
    struct Source {
        /// Who writes scripts, with the same choice, playbook, voice and learning as Generate Script.
        var writer: ScriptMaker.Source
        /// What was said, without what the person cut. nil: nobody listened to all of it yet.
        var said: (TakeItem) async throws -> [Word]?
        var listen: (TakeItem) async throws -> Void
        var store: @MainActor () -> IdeaStore?
        /// Marks it as a rough take, or takes that away. True: it wasn't so before.
        var mark: @MainActor (TakeItem, Bool) -> Bool
    }

    enum Step: String {
        case listening = "Listening", finding = "Finding the story", writing = "Writing", waiting = "Waits until your take is over"
    }

    enum End: Equatable {
        case made(long: Bool, shorts: Int), nothing(String), failed(String), stopped
    }

    struct Run: Identifiable, Equatable {
        /// Its id in Jobs, and the set its cards are in.
        let id: String
        let take: TakeItem
        /// The lens the person picked. nil: it is guessed.
        let lens: String?
        fileprivate(set) var step = Step.listening
    }

    private final class Live {
        let activity: AIActivity
        var task: Task<Void, Never>?
        /// The AI that is asked now.
        var asking: Task<Void, Error>?
        /// A take started while it was asked.
        var held = false
        /// This run put the mark on the take.
        var marked = false
        init(_ activity: AIActivity) { self.activity = activity }
    }

    @Published private(set) var runs: [Run] = []
    /// How a run ended, for a word about it.
    var ended: (Run, End) -> Void = { _, _ in }
    private var live: [String: Live] = [:]
    private(set) var isTaking = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private let source: Source

    init(source: Source) { self.source = source }

    func run(on take: String) -> Run? { runs.first { $0.take.name == take } }

    var lenses: [String] { RoughLens.all(source.writer.library()).map(\.name) }

    /// Starts, and says which run it is. nil: one is on this take already.
    @discardableResult func start(_ take: TakeItem, lens: String? = nil) -> String? {
        guard run(on: take.name) == nil else { return nil }
        let engine = AIEngine(rawValue: source.writer.reader()) ?? .claude
        let activity = AIActivity("Rough take", title: "Rough take \u{00B7} " + take.title, take: take.movie, tool: engine.jobTool, location: engine.location,
                                  model: AIRoute.model(.scripts, engine, source.writer.defaults), stops: true)
        let run = Run(id: activity.id, take: take, lens: lens), mine = Live(activity)
        activity.step(run.step.rawValue)
        runs.append(run)
        live[run.id] = mine
        mine.marked = source.mark(take, true)
        mine.task = Task {
            let end: End
            do { end = try await make(run, mine) } catch {
                end = error is CancellationError || Task.isCancelled ? .stopped : .failed(error.localizedDescription)
            }
            finish(run, mine, end)
        }
        return run.id
    }

    private func finish(_ run: Run, _ mine: Live, _ end: End) {
        switch end {
        case let .made(long, shorts): mine.activity.finish(Self.words(long: long, shorts: shorts), toRecord: shorts + (long ? 1 : 0))
        case let .nothing(why): mine.activity.finish(why)
        case let .failed(why): mine.activity.finish(why, failed: true)
        case .stopped:
            mine.activity.finish("Stopped by you. Nothing was saved.", stopped: true)
            if mine.marked { _ = source.mark(run.take, false) }
        }
        runs.removeAll { $0.id == run.id }
        live[run.id] = nil
        ended(run, end)
    }

    /// How many there are, and when there is no long or no short one, that too.
    static func words(long: Bool, shorts: Int) -> String {
        let n = shorts + (long ? 1 : 0), many = n == 1 ? "1 take to record" : "\(n) takes to record"
        if shorts == 0 { return many + ": the whole story. Nothing short in it stands on its own." }
        return long ? many + "." : many + (n == 1 ? ", a short one." : ", all short.")
    }

    func stop(_ id: String) { live[id]?.task?.cancel(); wake() }

    /// The app closes: whoever is asked is told to stop.
    func quit() { for l in live.values { l.task?.cancel() } }

    /// Waits until the run is over. For tests.
    func done(_ id: String) async { await live[id]?.task?.value }

    // MARK: During a take

    /// No script is written during a take, as with Generate Script. What was asked is asked again after it, and what was written stays.
    func taking(_ on: Bool) {
        guard on != isTaking else { return }
        isTaking = on
        guard on else { return wake() }
        for l in live.values where l.asking != nil {
            l.held = true
            l.asking?.cancel()
        }
    }

    private func wake() {
        let all = waiting
        waiting = []
        for w in all { w.resume() }
    }

    private func free(_ run: Run) async throws {
        while isTaking {
            try Task.checkCancellation()
            show(run, .waiting)
            await withCheckedContinuation { waiting.append($0) }
        }
        try Task.checkCancellation()
    }

    /// Asks an AI, between takes.
    private func ask(_ run: Run, _ mine: Live, _ step: Step, _ work: @escaping @MainActor () async throws -> Void) async throws {
        while true {
            try await free(run)
            show(run, step)
            mine.held = false
            let task = Task { @MainActor in try await work() }
            mine.asking = task
            defer { mine.asking = nil }
            do { return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() } } catch {
                guard mine.held, !Task.isCancelled else { throw error }
            }
        }
    }

    private func show(_ run: Run, _ step: Step) {
        guard let i = runs.firstIndex(where: { $0.id == run.id }), runs[i].step != step else { return }
        runs[i].step = step
        live[run.id]?.activity.step(step.rawValue)
    }

    // MARK: The work

    static let tooShort = "This take is too short to have an idea in it. Nothing was made."
    static let noIdea = "No idea in this take stands on its own yet. Nothing was made."

    private func make(_ run: Run, _ mine: Live) async throws -> End {
        let source = source, writer = source.writer
        // Before listening, which can take a while: is there somebody to ask?
        await writer.ready()
        _ = try writer.run()
        var words = try await source.said(run.take)
        if words == nil {
            // One that is listening goes on during a take, as in the editor. A new one waits.
            try await free(run)
            show(run, .listening)
            try await source.listen(run.take)
            try Task.checkCancellation()
            words = try await source.said(run.take)
        }
        guard let words else { throw Trouble("This take has no sound to listen to.") }
        guard words.count >= RoughFinder.fewest else { return .nothing(Self.tooShort) }

        let said = Tidy.lines(words), lines = said.map(\.text), library = writer.library(), lenses = RoughLens.all(library)
        let picked = run.lens.flatMap { RoughLens.named($0, in: lenses) }
        if let lens = run.lens, picked == nil { throw Trouble("\(lens) isn't in your content library any more. Pick another.") }
        var found: RoughFind?
        try await ask(run, mine, .finding) {
            let ai = try writer.run()
            found = try await RoughFinder.find(lines, lenses: lenses, picked: picked, run: ai)
        }
        guard let found, !found.takes.isEmpty else { return .nothing(Self.noIdea) }

        let lens = found.lens, learns = ScriptMaker.learns(writer.defaults), log = writer.log
        let type = lens.isAudience ? RoughLens.builtIn[2].name : lens.name, audience = lens.isAudience ? lens.name : "None"
        let examples = learns ? await Task.detached { log.examples(type: type, audience: audience) }.value : []
        let feedback = learns ? writer.ratings.toSend(type: type, style: "None", audience: audience) : []
        let asks = found.takes.map { t in
            RoughFinder.ask(t, lens: lens, lines: lines, doctrine: library.doctrine(short: ScriptLength(seconds: t.seconds).short), feedback: feedback, examples: examples)
        }
        // Three at a time. What is written stays, also when a take comes in between.
        var written: [Int: WrittenScript] = [:]
        try await ask(run, mine, .writing) {
            let ai = try writer.run()
            var left = asks.indices.filter { written[$0] == nil }[...]
            try await withThrowingTaskGroup(of: (Int, WrittenScript).self) { group in
                func next() {
                    guard let i = left.popFirst() else { return }
                    let ask = asks[i]
                    group.addTask { (i, try await ScriptWriter.write(ask, run: ai)) }
                }
                for _ in 0..<3 { next() }
                while let (i, script) = try await group.next() {
                    written[i] = script
                    next()
                }
            }
        }
        try Task.checkCancellation()
        guard let store = source.store() else { throw Trouble("There is no folder for your ideas. Pick one in Settings, Content.") }
        let new = found.takes.indices.map { i in
            let t = found.takes[i], script = written[i]!.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            return IdeaStore.New(title: t.title, script: script, by: "OpenCam",
                                 plan: .init(rough: run.take.name, set: run.id, isLong: t.isLong, seconds: Self.seconds(script), lens: lens.name, hook: t.hook.isEmpty ? nil : t.hook,
                                             moments: t.parts.map { .init(start: said[$0.lowerBound].start, end: said[$0.upperBound].end) }))
        }
        _ = try await Task.detached { try store.add(new) }.value
        return .made(long: found.takes[0].isLong, shorts: found.takes.filter { !$0.isLong }.count)
    }

    /// How long a script is when it's spoken, without headings and bracketed notes. To the nearest 5 seconds.
    static func seconds(_ script: String) -> Int {
        let spoken = script.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("#") }.joined(separator: " ").replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
        return max(5, Int((Double(spoken.split(whereSeparator: \.isWhitespace).count) * 60 / 150 / 5).rounded()) * 5)
    }
}

extension RoughMaker.Source {
    @MainActor static func live(folder: @escaping @MainActor () -> URL, library: TakeLibrary, store: @escaping @MainActor () -> IdeaStore?) -> Self {
        // A take can move while a run is on it, so each step asks where it is.
        .init(writer: .live(folder: folder), said: { try await said($0, now: library.now) }, listen: { try await listen($0, now: library.now) }, store: store,
              mark: { library.setRough($1, for: library.now($0)) })
    }

    /// The same, asked again when the take moved meanwhile. `from`: what reads it, which tests change.
    static func said(_ take: TakeItem, now: @MainActor (TakeItem) -> TakeItem, from read: (TakeItem) async throws -> [Word]? = { try await said($0) }) async throws -> [Word]? {
        while true {
            let at = await now(take)
            do {
                let words = try await read(at)
                if await now(take).movie == at.movie { return words }
            } catch {
                if await now(take).movie == at.movie { throw error }
            }
        }
    }

    /// The recordings of a take with sound: the first, and what continues it.
    static func sounds(_ take: TakeItem) -> [URL] { sounds(take, more(take)) }

    /// As it is on disk now: an open take may have been continued a moment ago.
    private static func more(_ take: TakeItem) -> [Edit.More] { (try? Edit.load(for: take.movie)).map { $0.more ?? [] } ?? take.more }

    private static func sounds(_ take: TakeItem, _ more: [Edit.More]) -> [URL] {
        let folder = take.movie.deletingLastPathComponent()
        return ([take.movie] + more.map { EditMedia.find($0.file, near: take.movie) ?? folder.appendingPathComponent($0.file) }).compactMap(EditMedia.wav)
    }

    static func said(_ take: TakeItem) async throws -> [Word]? {
        let all = sounds(take)
        guard !all.isEmpty, all.allSatisfy({ Transcript.saved(for: $0) != nil }) else { return nil }
        let words = try await AgentLibrary.words(of: take.movie, more: more(take), script: Take.load(for: take.movie)?.script?.lines)
        let cuts = try Edit.load(for: take.movie).timeline?.cuts ?? []
        return words.map { without(cuts, $0) }
    }

    /// Words the person cut say nothing any more. What was said again over them stays: the new words are in a recording of their own.
    static func without(_ cuts: [Timeline.Cut], _ words: [Word]) -> [Word] {
        let out = cuts.filter { $0.on && $0.fill == nil && !$0.isPause }
        return words.filter { w in !out.contains { $0.start <= (w.start + w.end) / 2 && (w.start + w.end) / 2 < $0.end } }
    }

    static func listen(_ take: TakeItem, now: @escaping @MainActor (TakeItem) -> TakeItem = { $0 },
                       hear: @escaping @Sendable (URL, URL) async throws -> [Word] = { try await Transcriber.words(of: $0, take: $1) }) async throws {
        if needsAddOn {
            let store = await AddOnStore.shared
            guard await store.add(.transcripts).value else { throw Trouble(await store.problems[.transcripts] ?? "Transcripts weren't added.") }
        }
        var heard: Set<String> = []
        while true {
            let at = await now(take)
            guard let wav = sounds(at).first(where: { !heard.contains($0.lastPathComponent) && Transcript.saved(for: $0) == nil }) else { return }
            try Task.checkCancellation()
            do {
                let words = try await Task.detached(priority: .utility) { try await hear(wav, at.movie) }.value
                // Words are kept by the file's size, so they are saved where the file is now. Moves happen on the main thread too.
                await MainActor.run {
                    if let file = sounds(now(take)).first(where: { $0.lastPathComponent == wav.lastPathComponent }) { Transcript.save(words, for: file) }
                }
                heard.insert(wav.lastPathComponent)
            } catch {
                guard await now(take).movie != at.movie else { throw error }
            }
        }
    }

    static var needsAddOn: Bool { Transcriber.Ear.picked == .bark && !Bark.isHere }
}
