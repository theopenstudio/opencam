import Assist
import Document
import Foundation

/// Writes a script from what the person says it is about, and remembers what each one was made from.
/// Everything outside (the model, the network, yt-dlp, folders, the clock) is in `Source`, so tests pass their own.
@MainActor
final class ScriptMaker: ObservableObject {
    /// Learn from my scripts, in Settings, AI, Learning. On at first.
    static let learningKey = "scriptLearning"
    static func learns(_ d: UserDefaults) -> Bool { d.object(forKey: learningKey) as? Bool ?? true }

    struct Source {
        /// The AI Settings picked for Scripts: the Claude plan, ChatGPT or the Claude key. No tools.
        var run: @MainActor () throws -> ClaudeCode.Run
        /// Waits for the first check of what is connected, so the first script after launch isn't refused.
        var ready: @MainActor () async -> Void = {}
        /// A page's HTML.
        var fetch: (URL) async throws -> String
        var reelLink: (String) async throws -> String
        var reelVideo: (URL) async throws -> String
        var canPullLinks: () -> Bool
        var library: () -> ContentLibrary
        /// Where new scripts go.
        var folder: @MainActor () -> URL
        var defaults: UserDefaults
        var today: () -> Date
        /// Every script written is kept here, with what went in and how it was rated.
        var log: GenerationLog
        /// Good and Bad, in the Training folder.
        var ratings: ScriptFeedback
        /// "plan", "chatgpt" or "key": the same choice `run` makes.
        var reader: @MainActor () -> String
        /// Moves a file to the macOS Trash. The one thing the app removes from the library is a style it rewrites.
        var trash: (URL) throws -> Void

        /// `folder` is the app's script folder, from `ScriptLibrary`.
        static func live(folder: @escaping @MainActor () -> URL, defaults: UserDefaults = .standard) -> Source {
            Source(
                run: { try routed(defaults, connected: AIConnections.shared.connected, key: ClaudeKey.read).run },
                ready: { await AIConnections.shared.ready() },
                fetch: Self.page,
                reelLink: ReelWords.words(ofLink:),
                reelVideo: ReelWords.words(ofVideo:),
                canPullLinks: { ReelWords.program != nil },
                library: { .now(defaults) },
                folder: folder,
                defaults: defaults,
                today: Date.init,
                log: .standard,
                ratings: .standard,
                reader: { (try? routed(defaults, connected: AIConnections.shared.connected, key: ClaudeKey.read)).map { name($0.engine) } ?? "plan" },
                trash: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) })
        }

        @MainActor func activity(_ process: String, _ title: String) -> AIActivity {
            let engine = AIEngine(rawValue: reader()) ?? .claude
            return AIActivity(process, title: title, tool: engine.jobTool, location: engine.location, model: AIRoute.model(.scripts, engine, defaults))
        }

        /// Who writes scripts now, with the model picked for them, and how to ask it. The chat about a script asks the same one.
        @MainActor static func routed(_ d: UserDefaults, connected: Set<AIEngine>?, key: () -> String?, label: String = AIFeature.scripts.title) throws -> (engine: AIEngine, run: ClaudeCode.Run) {
            let result = AIRoute.resolve(.scripts, d, connected: connected)
            if connected == nil, result == .needsConnection {
                throw Trouble("Still checking what is connected. Try again in a moment.")
            }
            guard let e = result.engine else {
                throw Trouble("Scripts need Claude or ChatGPT. Connect one in Settings, AI, Connections.")
            }
            let model = AIRoute.model(.scripts, e, d)
            if e == .plan || e == .chatgpt {
                func plan(_ engine: AIEngine) -> ClaudeCode.Run {
                    let choice = AIRoute.model(.scripts, engine, d)
                    return Gateway.way(engine, model: choice, label: label, d) ??
                        (engine == .plan ? ClaudeCode.run(model: choice) : Codex.run(model: choice))
                }
                return (e, AIRoute.withBackup(e, plan(e), d, connected: connected) { plan($0) })
            }
            switch e {
            case .claude:
                guard let key = key(), !key.isEmpty else { throw Trouble("Add your Anthropic API key in Settings, AI, Connections.") }
                return (e, Claude.run(key: key, send: Claude.send, model: model))
            default: return (e, ClaudeCode.run(model: model))
            }
        }

        /// What the log calls each one. The Claude key stays "key", as before there was a choice.
        static func name(_ e: AIEngine) -> String { e == .claude ? "key" : e.rawValue }

        /// Plain, with a time limit and a size limit. Only text: a PDF or an image would reach Claude as junk.
        private static func page(_ url: URL) async throws -> String {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count <= 5_000_000 else { throw Trouble("That link couldn't be read.") }
            let kind = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            guard kind.hasPrefix("text/") || kind.hasPrefix("application/xhtml") else {
                throw Trouble("That link isn't a web page the app can read. Paste the text in instead.")
            }
            return String(decoding: data, as: UTF8.self)
        }
    }

    enum StylePick: Hashable { case none, saved(String), copy }

    @Published var about = ""
    /// A type's name.
    @Published var type = ""
    @Published var style = StylePick.none
    /// An audience's name. "" is None.
    @Published var audience = ""
    @Published var copyLink = ""
    @Published var copyVideo: URL?
    /// A reel's words, pasted. Used before the link and the video.
    @Published var copyWords = ""
    @Published var length = ScriptLength.standard
    /// "Reading the link...", "Getting the reel...", "Writing...", "Reading the style...". nil: idle.
    @Published private(set) var working: String?
    /// True while a script is being written, Generate Again included. A style being read is not a script: `working` is set and this is not.
    @Published private(set) var writingScript = false
    @Published var problem: String?
    /// Three versions waiting for a pick. Kept here, so they are still there after a take, and until one is used or they are discarded.
    @Published private(set) var choices: Choices?
    @Published private(set) var types: [ContentLibrary.Choice] = []
    @Published private(set) var styles: [ContentLibrary.Choice] = []
    @Published private(set) var audiences: [ContentLibrary.Choice] = []
    @Published private(set) var libraryMissing = false

    /// One of the three versions.
    struct Choice: Identifiable, Equatable {
        var angle: ScriptAngle
        var title: String
        /// What is shown: the script, or for a long one only its opening, with the heading.
        var text: String
        var parts: [WrittenScript.Part]
        var id: String { angle.id }
    }

    /// What Pick one shows.
    struct Choices: Equatable {
        var items: [Choice]
        /// How many of the three could not be written.
        var missed: Int
        /// Long scripts: these are openings, and Use This writes the rest.
        var long: Bool
    }

    /// What Use This needs, which Pick one does not show.
    private struct Pending {
        var ask: ScriptAsk
        var made: Made
        /// The log record, nil when it couldn't be written.
        var logID: String?
        /// How long each call took.
        var seconds: [ScriptAngle: Double]
    }

    private var pending: Pending?
    private let source: Source
    /// Stops the one piece of work running: a script, or a style.
    private var stop: (() -> Void)?

    init(source: Source) {
        self.source = source
        refresh()
    }

    /// Rereads types and styles. A pick that is gone falls back: a type to the first one, a saved style to none.
    func refresh() {
        let library = source.library()
        libraryMissing = library.missing
        types = library.types()
        styles = library.styles()
        audiences = library.audiences()
        if !audiences.contains(where: { $0.name == audience }) { audience = "" }
        if !types.contains(where: { $0.name == type }) { type = types.first?.name ?? "" }
        if case let .saved(name) = style, !styles.contains(where: { $0.name == name }) { style = .none }
    }

    func cancel() { stop?() }

    /// Set when Generate closes the sheet to start a write, so closing it then keeps what the write says.
    private var started = false

    func startedFromSheet() { started = true }

    /// The sheet went away. A message it showed with nothing started is cleared, so it is not left on the panel.
    /// A write that is running, or that failed after the sheet closed, keeps its own.
    func sheetClosed() {
        defer { started = false }
        if !started, !writingScript { problem = nil }
    }

    // MARK: Writing

    /// What one script is made from.
    private struct Request {
        var about: String
        var type: String
        var style: StylePick
        /// "" is None.
        var audience = ""
        var copyLink = ""
        var copyVideo: URL?
        /// A reel's words that are already known.
        var copyWords: String?
        /// Links to remember as the style's sources, besides the ones in `about`.
        var sources: [String] = []
        var seconds: Int
        /// The log record this one started from, for Generate Again.
        var again: String?
        /// How the style to copy was given, when it is known better than the request says: Generate Again passes the reel's words.
        var styleSource: String?
    }

    /// What the sheet holds now.
    private func current() -> Request {
        let pasted = copyWords.trimmingCharacters(in: .whitespacesAndNewlines)
        return Request(about: about, type: type, style: style, audience: audience, copyLink: copyLink, copyVideo: copyVideo,
                       copyWords: style == .copy && !pasted.isEmpty ? pasted : nil, seconds: length.seconds)
    }

    /// Why a script can't be started now, from what needs no waiting. nil: it can. The sheet asks before it closes.
    func cantStart() -> String? { cantStart(current()) }

    private func cantStart(_ request: Request) -> String? {
        let about = request.about.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = request.copyLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let copying = request.style == .copy
        let hasSource = request.copyWords != nil || !link.isEmpty || request.copyVideo != nil
        if about.isEmpty, !(copying && hasSource) { return "Say what the script is about." }
        if copying, !hasSource { return "Add a link to a reel, drop its video in, or paste its words." }
        if copying, request.copyWords == nil, !link.isEmpty, !source.canPullLinks() {
            return "Getting a reel from a link needs yt-dlp. Drop the video in instead, or install it with: brew install yt-dlp"
        }
        return nil
    }

    /// Writes three versions at the same time. They wait in `choices` for a pick; nothing is written to the scripts folder.
    /// `problem` says why when none came back.
    func generate() async { await perform(current()) }

    /// The same choices, three new versions.
    func again(_ script: URL) async {
        guard let made = made(script) else {
            problem = "This script wasn't written here."
            return
        }
        let pick: StylePick = made.copy != nil ? .copy : made.style == Self.noStyle ? .none : .saved(made.style)
        let inAbout = Set(PageText.links(in: made.about))
        let first = made.log.flatMap { source.log.record($0) }
        await perform(Request(about: made.about, type: made.type, style: pick, audience: made.audience ?? "", copyWords: made.copy,
                                     sources: made.links.filter { !inAbout.contains($0) }, seconds: made.seconds,
                                     again: first?.id, styleSource: first?.input["styleSource"]))
    }

    private func perform(_ request: Request) async {
        guard stop == nil else { return }
        problem = nil
        writingScript = true
        defer { writingScript = false }
        do {
            _ = try await exclusive(nil) { try await self.make(request) }
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Drops the three versions. They stay in the generation log.
    func discard() {
        guard stop == nil else { return }
        choices = nil
        pending = nil
    }

    /// One piece of work at a time, a script or a style, and `cancel()` stops it.
    /// nil when another is running or this one was cancelled; a cancelled one has written nothing.
    private func exclusive<T: Sendable>(_ first: String?, _ work: @escaping @MainActor () async throws -> T) async throws -> T? {
        guard stop == nil else { return nil }
        if let first { working = first }
        let task = Task { @MainActor in try await work() }
        stop = { task.cancel() }
        defer {
            stop = nil
            working = nil
        }
        do {
            return try await task.value
        } catch {
            if task.isCancelled || error is CancellationError { return nil }
            throw error
        }
    }

    private static let noStyle = "None", copied = "Copied"

    /// Characters of a reel's words that are sent and kept, and of what was typed that is kept (it is sent whole).
    static let longestKept = 20_000
    private static func kept(_ text: String) -> String { String(text.prefix(longestKept)) }

    private func make(_ request: Request) async throws {
        if let why = cantStart(request) { throw Trouble(why) }
        let about = request.about.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = request.copyLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let copying = request.style == .copy

        let library = source.library()
        let type = library.types().first { $0.name == request.type } ?? library.types()[0]
        var style: ContentLibrary.Choice?
        if case let .saved(name) = request.style { style = library.styles().first { $0.name == name } }

        let audience = request.audience.isEmpty ? nil : library.audiences().first { $0.name == request.audience }

        var pages: [(link: String, text: String)] = []
        var links = PageText.links(in: about)
        for found in links {
            working = "Reading the link..."
            guard let url = URL(string: found) else { throw Trouble("That link couldn't be read.") }
            let html: String
            do {
                html = try await source.fetch(url)
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                throw error as? Trouble ?? Trouble("That link couldn't be read.")
            }
            // A page built by JavaScript has no text until a browser runs it.
            let text = PageText.plain(html: html)
            guard !text.isEmpty else { throw Trouble("That link has no text the app can read. Paste the text in instead.") }
            pages.append((found, text))
        }

        var words = request.copyWords.map(Self.kept)
        if copying, words == nil {
            working = "Getting the reel..."
            do {
                if !link.isEmpty {
                    words = Self.kept(try await source.reelLink(link))
                    links.append(link)
                } else if let video = request.copyVideo {
                    words = Self.kept(try await source.reelVideo(video))
                }
            } catch {
                if error is CancellationError || Task.isCancelled { throw CancellationError() }
                throw link.isEmpty ? error : Trouble("That reel couldn't be fetched. Save the video and drop it in instead.")
            }
        }
        links += request.sources

        let styleName = style?.name ?? (copying ? Self.copied : Self.noStyle)
        let length = ScriptLength(seconds: request.seconds)
        // Reading the log is not done on the main actor: it can hold many large files.
        let log = source.log, ratings = source.ratings, typeName = type.name, audienceName = audience?.name ?? Self.noStyle
        // Learn from my scripts off: neither the ratings nor the scripts trained on go.
        let learns = Self.learns(source.defaults)
        let examples = learns ? await Task.detached { log.examples(type: typeName, audience: audienceName) }.value : []
        try Task.checkCancellation()
        let ask = ScriptAsk(about: about, pages: pages, type: type, style: style, audience: audience, copy: words, length: length,
                            doctrine: library.doctrine(short: length.short),
                            feedback: learns ? ratings.toSend(type: type.name, style: styleName, audience: audience?.name ?? Self.noStyle) : [],
                            examples: examples)
        let long = !length.short
        working = long ? "Writing three openings..." : "Writing three versions..."
        let reader = source.reader()
        let began = source.today()
        await source.ready()
        let run = try source.run()
        let stage: ScriptWriter.Stage = long ? .opening : .whole
        // The same ask three times, each with its own angle, at the same time.
        var came: [ScriptAngle: (WrittenScript, Double)] = [:]
        var missed: [(ScriptAngle, String, Double)] = []
        await withTaskGroup(of: (ScriptAngle, Result<WrittenScript, Error>).self) { group in
            for angle in ScriptAngle.allCases {
                let job = source.activity("Generate script", "\(long ? "Opening" : "Script") · \(angle.label) · \(about)")
                group.addTask {
                    do { return (angle, .success(try await job.run {
                        try await ScriptWriter.write(ask, angle: angle, stage: stage, run: run)
                    } summary: { $0.title })) } catch { return (angle, .failure(error)) }
                }
            }
            for await (angle, result) in group {
                let took = source.today().timeIntervalSince(began)
                switch result {
                case let .success(written): came[angle] = (written, took)
                case let .failure(error): missed.append((angle, error.localizedDescription, took))
                }
            }
        }
        try Task.checkCancellation()
        let items = ScriptAngle.allCases.compactMap { angle -> Choice? in
            guard let (written, _) = came[angle] else { return nil }
            return Choice(angle: angle, title: written.title, text: written.markdown, parts: written.parts)
        }
        guard let written = items.first.flatMap({ came[$0.angle]?.0 }) else {
            let why = missed.sorted { $0.0.rawValue < $1.0.rawValue }.first?.1
            throw Trouble(why ?? "The script came back empty. Try again.")
        }
        // A log that can't be written never fails or undoes a script.
        let id = UUID().uuidString
        let styleSource = copying ? request.styleSource ?? (request.copyWords != nil ? "pasted" : link.isEmpty ? "video" : "link") : style == nil ? "none" : "saved"
        let record = GenerationLog.Record(
            id: id, kind: "script", at: source.today(), again: request.again,
            input: ["about": about, "type": type.name, "style": styleName, "audience": audience?.name ?? Self.noStyle, "length": length.label, "seconds": String(length.seconds),
                    "styleSource": styleSource, "links": links.joined(separator: "\n")],
            pulled: ScriptWriter.pulled(ask),
            sent: .init(system: written.system, text: ScriptWriter.text(ask), reader: reader),
            output: .init(title: "", file: "", text: "", seconds: 0),
            app: GenerationLog.appVersion,
            drafts: items.compactMap { item in
                came[item.angle].map { .init(angle: item.angle.label, title: item.title, text: item.text, user: $0.0.text, seconds: $0.1) }
            },
            failed: missed.isEmpty ? nil : ScriptAngle.allCases.compactMap { angle in
                missed.first { $0.0 == angle }.map { .init(angle: angle.label, message: $0.1, seconds: $0.2, text: ScriptWriter.text(ask, angle: angle, stage: stage)) }
            })
        let logged = (try? source.log.add(record)) != nil
        pending = Pending(ask: ask, made: Made(type: type.name, style: styleName, length: length.label, seconds: length.seconds, about: Self.kept(about), copy: words, links: links,
                                               log: logged ? id : nil, audience: audience?.name),
                          logID: logged ? id : nil, seconds: Dictionary(uniqueKeysWithValues: came.map { ($0.key, $0.value.1) }))
        choices = Choices(items: items, missed: missed.count, long: long)
    }

    // MARK: Using one of the three

    /// Makes the script from one of the three. Short: one new file, now. Long: the rest is written first ("Writing the rest..."),
    /// and the file is made only when that finishes; if it fails, `problem` says so and the three openings stay.
    /// Nil when nothing was made.
    func use(_ angle: ScriptAngle) async -> URL? {
        guard stop == nil, let choices, let pending, let choice = choices.items.first(where: { $0.angle == angle }) else { return nil }
        problem = nil
        if !choices.long {
            do { return try finish(choice, parts: choice.parts, rest: nil) } catch {
                problem = error.localizedDescription
                return nil
            }
        }
        writingScript = true
        defer { writingScript = false }
        do {
            await source.ready()
            let run = try source.run()
            return try await exclusive("Writing the rest...") {
                let began = self.source.today()
                let stage = ScriptWriter.Stage.rest(opening: choice.text)
                let written: WrittenScript
                let after: [WrittenScript.Part]
                do {
                    written = try await self.source.activity("Continue script", "Continue script · " + choice.title).run {
                        try await ScriptWriter.write(pending.ask, stage: stage, run: run)
                    } summary: { $0.title }
                    after = try Self.afterOpening(written.parts, opening: choice.parts[0])
                } catch {
                    if error is CancellationError || Task.isCancelled { throw error }
                    if let id = pending.logID {
                        try? self.source.log.fail(id, .init(angle: "Rest", message: error.localizedDescription, seconds: self.source.today().timeIntervalSince(began),
                                                            text: ScriptWriter.text(pending.ask, stage: stage)))
                    }
                    throw error
                }
                try Task.checkCancellation()
                let took = self.source.today().timeIntervalSince(began)
                // The chosen opening is kept as written; only what comes after it is new.
                return try self.finish(choice, parts: choice.parts + after, rest: .init(text: written.text, seconds: took))
            }
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    /// The parts written after the opening. If the model gave the opening again as its first part (the same lines, or the same heading),
    /// that part is dropped, so part 1 is never in the file twice. Parts that were numbered automatically are numbered again from 2.
    private static func afterOpening(_ parts: [WrittenScript.Part], opening: WrittenScript.Part) throws -> [WrittenScript.Part] {
        func plain(_ lines: [String]) -> [String] { lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        var rest = parts
        if let first = rest.first {
            let sameLines = plain(first.lines) == plain(opening.lines)
            let sameHeading = first.heading.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(opening.heading.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
            if sameLines || sameHeading { rest.removeFirst() }
        }
        guard !rest.isEmpty else { throw Trouble("The rest came back empty. Try again.") }
        return rest.enumerated().map { i, part in
            part.heading.range(of: #"^Part \d+$"#, options: .regularExpression) != nil ? WrittenScript.Part(heading: "Part \(i + 2)", lines: part.lines) : part
        }
    }

    /// Creates the file, sets the record's output and what was picked, remembers how it was made, and clears Pick one.
    private func finish(_ choice: Choice, parts: [WrittenScript.Part], rest: GenerationLog.Rest?) throws -> URL {
        guard let pending else { throw Trouble("These versions are gone. Generate again.") }
        let markdown = ScriptWriter.markdown(parts)
        let file = try ScriptFile.create(title: choice.title, text: markdown, in: source.folder())
        if let id = pending.logID {
            let took = (pending.seconds[choice.angle] ?? 0) + (rest?.seconds ?? 0)
            try? source.log.pick(id, angle: choice.angle.label, output: .init(title: choice.title, file: file.lastPathComponent, text: markdown, seconds: took), rest: rest)
        }
        remember(pending.made, for: file)
        choices = nil
        self.pending = nil
        return file
    }

    // MARK: What was made

    struct Made: Codable, Equatable {
        var type, style, length: String
        var seconds: Int
        var about: String
        /// The reel's words, so Save This Style and Generate Again work later.
        var copy: String?
        var links: [String]
        /// The generation log's record for this script, nil when it couldn't be written.
        var log: String?
        /// nil: none. Scripts saved before audiences have no key and read as none.
        var audience: String?
    }

    private struct Kept: Codable {
        var made: Made
        /// Counts up, so the newest is the biggest.
        var order: Int
    }

    private static let key = "generatedScripts"
    private static let most = 100

    private func kept() -> [String: Data] { source.defaults.dictionary(forKey: Self.key) as? [String: Data] ?? [:] }

    /// nil: not generated here.
    func made(_ script: URL) -> Made? {
        kept()[script.path].flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }?.made
    }

    private func remember(_ made: Made, for script: URL) {
        var all = kept()
        let next = all.values.compactMap { try? JSONDecoder().decode(Kept.self, from: $0).order }.max().map { $0 + 1 } ?? 0
        guard let data = try? JSONEncoder().encode(Kept(made: made, order: next)) else { return }
        all[script.path] = data
        if all.count > Self.most {
            var order: [(path: String, at: Int)] = []
            for (path, stored) in all {
                if let found = try? JSONDecoder().decode(Kept.self, from: stored) { order.append((path, found.order)) }
            }
            order.sort { $0.at > $1.at }
            let keep = Set(order.prefix(Self.most).map(\.path))
            all = all.filter { keep.contains($0.key) }
            all[script.path] = data
        }
        source.defaults.set(all, forKey: Self.key)
    }

    // MARK: Rating

    func rate(_ script: URL, good: Bool, why: String) throws {
        guard let made = made(script) else { throw Trouble("This script wasn't written here.") }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let rating = ScriptRating(date: day.string(from: source.today()), good: good, type: made.type, style: made.style, audience: made.audience ?? Self.noStyle, length: made.length,
                                  script: script.lastPathComponent, why: why)
        try source.ratings.save(rating)
        // The rating is saved; the log is a record of it, and a failure here is ignored.
        guard let id = made.log else { return }
        let current = try? String(contentsOf: script, encoding: .utf8)
        let original = source.log.record(id)?.output.text
        let edited = current != nil && current != original ? current : nil
        try? source.log.rate(id, GenerationLog.Feedback(at: source.today(), good: good, why: why, edited: edited))
    }

    /// Train on this: keeps the script as it is now, with what changed from the picked version and why, in the log. Each call adds one.
    func train(_ script: URL, why: String) throws {
        guard let id = made(script)?.log else { throw Trouble("This script wasn't written here.") }
        guard let record = source.log.record(id) else { throw Trouble("This script's run record can't be found.") }
        guard let final = try? String(contentsOf: script, encoding: .utf8) else { throw Trouble("The script can't be read.") }
        let diff = GenerationLog.Trained.diff(from: record.output.text, to: final)
        try source.log.train(id, .init(at: source.today(), final: final, changed: final != record.output.text, removed: diff.removed, added: diff.added,
                                       why: why.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    /// The library to write in. A folder that is set and gone is never made again: that would hide that it moved.
    /// Only `_Playbook/script-styles` is ever created, under a folder that is there. Ratings are not written here: they are in the Training folder.
    private func writableLibrary() throws -> ContentLibrary {
        let library = source.library()
        if library.missing { throw Trouble("Your content library folder can't be found. Pick it again in Settings.") }
        return library
    }

    func rating(_ script: URL) -> ScriptRating? {
        source.ratings.rating(forScript: script.lastPathComponent)
    }

    // MARK: Styles

    private func styleFolder() throws -> URL {
        guard let folder = try writableLibrary().stylesFolder else { throw Trouble("Pick a content library folder in Settings first.") }
        return folder
    }

    private func reel(of script: URL) throws -> Made {
        guard let made = made(script), made.copy != nil else { throw Trouble("This script wasn't made from a reel.") }
        return made
    }

    /// Writes a new style from the reel this script copied. False: another piece of work is running, or this one was cancelled.
    @discardableResult
    func saveStyle(from script: URL, name: String) async throws -> Bool {
        guard stop == nil else { return false }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Trouble("Give the style a name.") }
        let folder = try styleFolder()
        let stem = ScriptFile.fileName(name)
        let file = folder.appendingPathComponent(stem + ".md")
        let taken = source.library().styles().contains { $0.name.caseInsensitiveCompare(stem) == .orderedSame }
            || ["md", "txt"].contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(stem).\($0)").path) }
        guard !taken else { throw Trouble("There is already a style with that name.") }
        let made = try reel(of: script)
        await source.ready()
        let run = try source.run()
        let done = try await exclusive("Reading the style...") {
            let manifest = try await self.source.activity("Script style", "Save style · " + name).run {
                try await ScriptWriter.manifest(name: name, links: made.links, words: [made.copy ?? ""], run: run)
            }
            // Cancelled while Claude wrote: nothing is written. From here to the end there is no wait.
            try Task.checkCancellation()
            _ = try self.styleFolder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do {
                try Data(manifest.utf8).write(to: file, options: .withoutOverwriting)
            } catch CocoaError.fileWriteFileExists {
                throw Trouble("There is already a style with that name.")
            }
        } != nil
        if done { refresh() }
        return done
    }

    /// Rewrites a saved style so it covers this reel too. The old file goes to the Trash first, so there is a way back,
    /// and its front matter is kept on top of the new text. False: another piece of work is running, or this one was cancelled.
    @discardableResult
    func addToStyle(_ name: String, from script: URL) async throws -> Bool {
        guard stop == nil else { return false }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = try styleFolder()
        let stem = ScriptFile.fileName(name)
        guard let file = ["md", "txt"].map({ folder.appendingPathComponent("\(stem).\($0)") }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw Trouble("That style isn't there any more.")
        }
        guard let old = try? String(contentsOf: file, encoding: .utf8) else { throw Trouble("That style can't be read.") }
        let made = try reel(of: script)
        var links: [String] = []
        for link in PageText.links(in: old) + made.links where !links.contains(link) { links.append(link) }
        let split = ContentLibrary.frontMatter(old)
        let current = split.body.trimmingCharacters(in: .whitespacesAndNewlines)
        await source.ready()
        let run = try source.run()
        let done = try await exclusive("Reading the style...") {
            let manifest = try await self.source.activity("Script style", "Update style · " + name).run {
                try await ScriptWriter.manifest(name: name, links: links, words: [made.copy ?? ""], current: current, run: run)
            }
            // Cancelled while Claude wrote: nothing is trashed or written. From here to the end there is no wait.
            try Task.checkCancellation()
            _ = try self.styleFolder()
            try self.source.trash(file)
            try Data((split.head + manifest).utf8).write(to: file, options: .withoutOverwriting)
        } != nil
        if done { refresh() }
        return done
    }
}
