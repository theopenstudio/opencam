import Assist
import Document
import Editing
import Render
import SwiftUI
import Transcription

/// Which model Clean up asks. The engines themselves are in `AIRoute`.
typealias CleanUpWith = AIEngine

/// What the person reads about each AI.
extension AIEngine {
    /// Asked through the person's own AI gateway, not the program on this Mac.
    private var throughGateway: Bool { Gateway.isOn(.standard) && Gateway.carries(self) }

    var jobTool: String {
        if throughGateway { return "AI gateway" }
        switch self {
        case .plan: return "Claude Code"
        case .chatgpt: return "Codex"
        case .claude: return "Claude API"
        default: return name
        }
    }

    var location: String { sendsText ? (self == .chatgpt ? "Third party · OpenAI" : "Third party · Anthropic") : "On this Mac" }

    var label: String {
        switch self {
        case .plan: return "Claude, with your Claude plan"
        case .chatgpt: return "ChatGPT, with your ChatGPT plan"
        case .ollama: return "Ollama (free, on this Mac)"
        case .claude: return "Claude, with an API key"
        case .mac: return "Apple's AI (free, on this Mac)"
        }
    }

    var short: String {
        switch self {
        case .plan: return "your Claude plan"
        case .chatgpt: return "your ChatGPT plan"
        case .ollama: return "Ollama"
        case .mac: return "Apple's AI"
        case .claude: return "your Claude key"
        }
    }

    var name: String { self == .chatgpt ? "ChatGPT" : self == .ollama ? "Ollama" : self == .mac ? "Apple's AI" : "Claude" }

    /// For the log.
    var engine: String {
        switch self {
        case .plan: return "Claude plan"
        case .chatgpt: return "ChatGPT plan"
        case .ollama: return "Ollama"
        case .mac: return "Apple's AI"
        case .claude: return "Claude key"
        }
    }

    var fine: String {
        if throughGateway {
            return "Read by \(name), through your own AI gateway. The text of the transcript, and of your script if you had one, is sent to it and on to \(self == .chatgpt ? "OpenAI" : "Anthropic"), not your video or sound. The gateway may keep a log."
        }
        switch self {
        case .mac: return "Read by Apple's AI on this Mac. Nothing leaves it."
        case .ollama: return "Read by your own model in Ollama, on this Mac. Nothing leaves it."
        case .chatgpt: return "Read by ChatGPT, through Codex and your ChatGPT plan. The text of the transcript, and of your script if you had one, is sent to OpenAI, not your video or sound."
        case .plan: return "Read by Claude, through Claude Code and your Claude plan. The text of the transcript, and of your script if you had one, is sent to Anthropic, not your video or sound."
        case .claude: return "Read by Claude, with your API key. The text of the transcript, and of your script if you had one, is sent to Anthropic, not your video or sound."
        }
    }
}

/// Reads a take's transcript and cuts what it finds. How far it is changes often, so it's apart from the editor.
@MainActor
final class Cleaner: ObservableObject {
    /// From 0 to 1. nil: it isn't running.
    @Published var done: Double?
    @Published var note = ""
    var task: Task<Void, Never>?
    /// What a find by itself failed on, so it isn't tried again and again.
    var failed: String?

    /// Where the answers come from. Tests answer themselves.
    struct Source {
        var ask = OnThisMac.ask
        var problem: () -> String? = { OnThisMac.problem }
        var send = Claude.send
        var key: () -> String? = { ClaudeKey.read() }
        /// Each takes the model the feature uses, or nil for the engine's own.
        var run: (String?) -> ClaudeCode.Run = { ClaudeCode.run(model: $0) }
        var chatgpt: (String?) -> ClaudeCode.Run = { Codex.run(model: $0) }
        var ollama: (String?) -> ClaudeCode.Run = { Ollama.run(model: $0 ?? "") }
        /// The person's own AI gateway, if it is on and carries this AI. The words say what it is for.
        var gateway: (AIEngine, String?, String) -> ClaudeCode.Run? = { Gateway.way($0, model: $1, label: $2, .standard) }
        /// What is connected now. nil: not checked yet. Tests say their own.
        var connected: @MainActor () -> Set<AIEngine>? = { AIConnections.shared.connected }
        /// Where the run log goes.
        var log = CleanUpLog.url
        /// The lines of the take's prompter script, if it had one.
        var script: (URL) -> [String]? = { Take.load(for: $0)?.script?.lines }
        /// Which model read, if it's known.
        /// The model and effort shown for an AI on a page.
        var info: (CleanUpWith, AIFeature) -> (model: String?, effort: String?) = { Source.known($0, $1, .standard) }
        /// Where the person's choices are kept.
        var defaults = UserDefaults.standard
        /// The person's own instructions, About you and earlier choices that go to the AI with the app's.
        var guide: AIGuide = Source.guided()
        /// Something to tell the person once, like a model that was swapped.
        var notice: () -> String? = { Codex.Memory.shared.notice() }

        var requestID: UUID?

        func activity(_ process: String, _ with: AIEngine, _ feature: AIFeature, _ movie: URL) -> AIActivity {
            AIActivity(process, take: movie, tool: with.jobTool, location: with.location, model: AIRoute.model(feature, with, defaults), requestID: requestID)
        }

        /// The one that was picked, with the model this feature uses. `deep` is for reading all of it for what was said twice.
        @MainActor func reader(_ with: CleanUpWith, _ f: AIFeature, deep: Bool = false) throws -> ClaudeCode.Run {
            let model = AIRoute.model(f, with, defaults)
            if with == .plan || with == .chatgpt {
                func plan(_ e: AIEngine) -> ClaudeCode.Run {
                    let choice = AIRoute.model(f, e, defaults)
                    return gateway(e, choice, f.title) ?? (e == .plan ? run(choice) : chatgpt(choice))
                }
                return AIRoute.withBackup(with, plan(with), defaults, connected: connected()) { plan($0) }
            }
            if with == .ollama { return ollama(model) }
            guard let key = key(), !key.isEmpty else { throw Trouble("Add your Anthropic API key in Settings, AI, Connections, or pick something else there.") }
            return Claude.run(key: key, send: send, effort: deep ? "high" : "medium", model: model)
        }

        /// Who does this feature now.
        @MainActor func route(_ f: AIFeature) -> AIRoute.Result { AIRoute.resolve(f, defaults, connected: connected()) }

        static func guided() -> AIGuide {
            var guide = AIGuide.live
            guide.spellings = { WordsToGetRight.hints() }
            return guide
        }

        static func known(_ with: CleanUpWith, _ f: AIFeature, _ d: UserDefaults) -> (model: String?, effort: String?) {
            switch with {
            case .chatgpt: return (Codex.Memory.shared.last?.model, Codex.Memory.shared.last?.effort)
            case .plan: return (ClaudeCode.last?.model, ClaudeCode.last?.effort)
            case .claude: return (Claude.last?.model, Claude.last?.effort)
            case .ollama: return (AIRoute.model(f, .ollama, d), nil)
            case .mac: return (nil, nil)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        done = nil
        note = ""
    }

    /// How far each of the readings that run together is.
    final class Slots: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double]
        init(_ count: Int) { values = Array(repeating: 0, count: count) }
        func set(_ i: Int, _ p: Double) -> Double { lock.withLock { values[i] = p; return values.reduce(0, +) / Double(values.count) } }
    }

    func progress(_ slots: Slots, _ i: Int) -> @Sendable (Double) async -> Void { { [weak self] p in await self?.reached(slots.set(i, p)) } }

    /// "Read by ChatGPT (gpt-x, high)." Only the AIs that read, each with its page's model. None read: nothing is said.
    func readBy(general: CleanUpWith?, fillers: CleanUpWith?, _ source: Source) -> String {
        func one(_ with: CleanUpWith, _ f: AIFeature) -> String {
            let i = source.info(with, f), extra = [i.model, i.effort].compactMap { $0 }.joined(separator: ", ")
            return with.name + (with == .mac || extra.isEmpty ? "" : " (\(extra))")
        }
        var who = [general.map { one($0, .cleanUp) }, fillers.map { one($0, .fillers) }].compactMap { $0 }
        if who.count == 2, general == fillers { who.removeLast() }
        guard !who.isEmpty else { return "" }
        return " Read by \(who.joined(separator: " and "))." + (source.notice().map { " " + $0 } ?? "")
    }

    func readBy(_ with: CleanUpWith, _ source: Source) -> String { readBy(general: with, fillers: nil, source) }

    /// The line under Clean up: who a click would use, for each page. A pick that isn't open is named as such.
    static func usesLine(_ g: AIRoute.Result, _ f: AIRoute.Result) -> String {
        func label(_ r: AIRoute.Result) -> String {
            switch r {
            case let .use(e): return e.short
            case let .notOpen(e): return "\(e.short), which isn't open"
            case .needsConnection: return "no AI"
            }
        }
        if case .needsConnection = g, case .needsConnection = f { return "No AI connected" }
        return "Uses \(label(g))" + (label(f) == label(g) ? "" : ", fillers \(label(f))")
    }

    /// Which AI reads for each page: slips and the general read on Clean up's, fillers and what was said twice on Fillers and repeats'.
    struct Uses: Equatable {
        var general: CleanUpWith
        var fillers: CleanUpWith
        static func both(_ e: CleanUpWith) -> Uses { .init(general: e, fillers: e) }
    }

    /// Who reads for each page, or what to tell the person instead. Only the pages that are needed have to be ready.
    @MainActor static func uses(_ source: Source, general needGeneral: Bool, fillers needFillers: Bool) -> (Uses?, String?) {
        let g = source.route(.cleanUp), f = source.route(.fillers)
        for (needed, r) in [(needGeneral, g), (needFillers, f)] where needed {
            switch r {
            case let .notOpen(e): return (nil, "\(e.name) isn't open. Open it, or pick another AI in Settings, AI.")
            case .needsConnection: return (nil, "Connect an AI in Settings, AI, Connections.")
            case .use: continue
            }
        }
        return (Uses(general: g.engine ?? .mac, fillers: f.engine ?? .mac), nil)
    }

    func record(_ what: String, _ uses: Uses, _ edit: EditorModel, _ source: Source, words: [Word], began: Date, parts: [Timeline.Suggestion] = [], fillers: [Timeline.Suggestion] = [], error: String? = nil, notes: [String] = [], actions: [AIAction] = []) {
        let with = uses.general, i = source.info(with, .cleanUp), f = source.info(uses.fillers, .fillers)
        let other = uses.fillers == with ? [] : ["fillers and repeats: \(uses.fillers.engine)" + ([f.model, f.effort].compactMap { $0 }.isEmpty ? "" : " (" + [f.model, f.effort].compactMap { $0 }.joined(separator: ", ") + ")")]
        let notes = notes + other + (with == .mac && uses.fillers == .mac ? [] : [source.guide.logNote(actions)].compactMap { $0 })
        func cut(_ s: Timeline.Suggestion, _ kind: String) -> CleanUpLog.Cut {
            .init(start: s.range.start, end: s.range.end, kind: kind, reason: s.hint.reason, words: CleanUpLog.said(words, from: s.range.start, to: s.range.end))
        }
        let cuts = (parts.map { cut($0, EditorModel.isRepeat($0) ? "repeat" : "slip") } + fillers.map { cut($0, "filler") }).sorted { $0.start < $1.start }
        CleanUpLog.append(CleanUpLog.entry(take: edit.take.name, what: what, engine: with.engine, model: i.model, effort: i.effort, words: words.count,
                                           seconds: Date().timeIntervalSince(began), cuts: cuts, error: error, notes: notes), to: source.log)
    }

    /// What was said twice, read by the model, and why it didn't work if it didn't. Never throws except when stopped.
    func retakes(_ words: [Word], with: CleanUpWith, for edit: EditorModel, _ source: Source, progress: @escaping @Sendable (Double) async -> Void) async throws -> (RetakeReader.Result?, String?) {
        guard with != .mac else { return (nil, nil) }
        do {
            let result = try await source.activity("Repeats", with, .fillers, edit.take.movie).run {
                try await RetakeReader.read(words, script: source.script(edit.take.movie), run: source.reader(with, .fillers, deep: true), size: with == .ollama ? Ollama.words : RetakeReader.words,
                                                      check: with != .ollama, guide: source.guide, progress: progress)
            } summary: { "\($0.found.count) repeats found" }
            return (result, nil)
        } catch is CancellationError { throw CancellationError() } catch {
            return (nil, (error as? Trouble)?.errorDescription ?? error.localizedDescription)
        }
    }

    func retakeNotes(_ r: RetakeReader.Result?, _ problem: String?) -> (aside: String, notes: [String]) {
        if let problem { return (" The pass for what was said twice didn't work: \(problem) Only the repeats found by the words were used.", ["said twice: error: \(problem)"]) }
        guard let r else { return ("", []) }
        return (r.checked ? "" : " The cuts weren't checked a second time.", ["said twice: \(r.found.count) found, " + (r.checked ? "checked" : "not checked")])
    }

    /// `uses` nil: each page's AI, as Settings says.
    func start(_ request: String, uses picked: Uses? = nil, for edit: EditorModel, _ source: Source = .init()) {
        guard done == nil else { return }
        var batch = source
        batch.requestID = UUID()
        let source = batch
        let request = request.trimmingCharacters(in: .whitespacesAndNewlines), wish = Tidy.Wish(request)
        let isCut = edit.timeline.wordCuts()
        let words = edit.said.filter { $0.cut == nil && !isCut($0) }, lines = Tidy.lines(words)
        // What it is asked to do is only the gear's switches when nothing is typed.
        let whole = request.isEmpty, kinds = whole ? CleanUpKinds.read(source.defaults) : CleanUpKinds()
        guard kinds.any else { return note = "Everything is off. Turn a kind on in the gear next to Clean up." }
        guard !lines.isEmpty else { return note = "There are no words left to read." }
        let found = picked.map { ($0, nil) } ?? Self.uses(source, general: !whole || kinds.repeats || kinds.slips, fillers: whole && (kinds.fillers || kinds.repeats))
        guard let uses = found.0 else { return note = found.1 ?? "" }
        note = ""
        done = 0
        edit.finder.stop()
        // Only an AI that is asked to read counts as used.
        if !whole || kinds.repeats || kinds.slips { Self.markUsed(uses.general, source) }
        if whole && (kinds.fillers || kinds.repeats) { Self.markUsed(uses.fillers, source) }
        let kept = whole ? edit.keptParts() : nil
        // Who actually reads: kept parts, or switches that are off, leave an AI out.
        let ranGeneral = kept == nil && (!whole || kinds.repeats || kinds.slips), ranFillers = whole && (kinds.fillers || (kinds.repeats && kept == nil))
        let read = Uses(general: ranGeneral || !ranFillers ? uses.general : uses.fillers, fillers: ranFillers || !ranGeneral ? uses.fillers : uses.general)
        let slots = Slots(whole ? 3 : 1), began = Date(), defaults = source.defaults
        let progress = progress(slots, 0), fillerProgress = self.progress(slots, 1), retakeProgress = self.progress(slots, 2)
        if whole {
            if !kinds.fillers { _ = slots.set(1, 1) }
            if !kinds.repeats || kept != nil { _ = slots.set(2, 1) }
        }
        let actions: [AIAction] = whole ? (kinds.repeats || kinds.slips ? [.cleanUp] : []) + (kinds.fillers ? [.fillers] : []) + (kinds.repeats ? [.repeats] : []) : [.cutAsked]
        task = Task { [weak self, weak edit] in
            do {
                guard let self, let edit else { return }
                async let also = whole && kinds.fillers ? self.read(words, with: uses.fillers, for: edit, source, progress: fillerProgress) : nil
                async let twiceRead = whole && kinds.repeats && kept == nil ? self.retakes(words, with: uses.fillers, for: edit, source, progress: retakeProgress) : (nil, nil)
                // Repeats and slips come from the same reading, and the ones that are off are left out of it.
                var (found, aside) = kept == nil && (kinds.repeats || kinds.slips) ? try await self.general(request, take: edit.take.movie, wish: wish, lines: lines, with: uses.general, source, progress: progress) : ([], "")
                var out = EditorModel.Found(parts: found, joins: false), notes: [String] = []
                if whole {
                    let rules = kinds.repeats ? edit.timeline.repeats(in: edit.said, Self.rule(defaults)) : []
                    let (twice, problem) = try await twiceRead
                    let extra = self.retakeNotes(twice, problem)
                    aside += kinds.repeats ? extra.aside : ""
                    notes += kinds.repeats ? extra.notes : []
                    let ai = twice.map { RetakeReader.suggestions($0.found, in: words, peaks: edit.peaks, rate: EditMedia.peakRate) } ?? []
                    out.parts = Tidy.join(kept ?? Tidy.join(Tidy.join(rules, ai), found), edit.joinParts()).filter { EditorModel.isRepeat($0) ? kinds.repeats : kinds.slips }
                    out.pause = kinds.pauses ? PauseRule(defaults) : nil
                    if !kinds.off.isEmpty { notes.append("left off: " + kinds.off) }
                    if let heard = try await also {
                        self.last = heard
                        aside += heard.aside
                        out.fillers = Fillers.suggestions(heard.found, sounds: heard.sounds, in: words, Self.strength(defaults), breaths: Self.breaths(defaults), peaks: edit.peaks, rate: EditMedia.peakRate)
                    }
                }
                try Task.checkCancellation()
                let n = edit.cut(out, "Clean Up")
                let said = [(ItemKind.repeats, "repeat", "repeats"), (.slips, "slip", "slips"), (.fillers, "filler", "fillers"), (.pauses, "pause", "pauses")].compactMap { kind, one, many in
                    (n[kind] ?? 0) == 0 ? nil : "\(n[kind] ?? 0) \(n[kind] == 1 ? one : many)"
                }
                if (n[edit.kind] ?? 0) == 0, let first = ItemKind.cutting.first(where: { (n[$0] ?? 0) > 0 }) { edit.show(first) }
                self.record("Clean Up", read, edit, source, words: words, began: began, parts: out.parts, fillers: out.fillers, notes: notes, actions: actions)
                self.finish((said.isEmpty ? "Nothing to cut was found." : "Cut \(said.formatted(.list(type: .and).locale(.init(identifier: "en_US")))). Cmd Z brings it all back.") + self.readBy(general: ranGeneral ? uses.general : nil, fillers: ranFillers ? uses.fillers : nil, source) + aside)
            } catch {
                if Task.isCancelled {
                    if let self, let edit {
                        self.record("Clean Up", read, edit, source, words: words, began: began, error: "Stopped before applying cuts.", actions: actions)
                    }
                    return
                }
                let why = (error as? Trouble)?.errorDescription ?? "That didn't work: \(error.localizedDescription)"
                if let self, let edit { self.record("Clean Up", read, edit, source, words: words, began: began, error: why, actions: actions) }
                self?.finish(why)
            }
        }
    }

    typealias Heard = (key: String, found: [Fillers.Found], sounds: [Timeline.Range], aside: String)
    /// What was found the last time, so another strength needs no reading.
    var last: Heard?

    func key(_ words: [Word], _ with: CleanUpWith, _ source: Source) -> String {
        with.rawValue + (AIRoute.model(.fillers, with, source.defaults) ?? "") + words.map { "\($0.start)\($0.text)" }.joined()
    }

    func read(_ words: [Word], with: CleanUpWith, for edit: EditorModel, _ source: Source, progress: (@Sendable (Double) async -> Void)?) async throws -> Heard? {
        let progress = progress ?? { _ in }
        let sounds = await edit.hums()
        var found: [Fillers.Found], aside = ""
        if with == .mac {
            if let problem = source.problem() {
                found = Fillers.maybe(words).map { .init(first: $0.lowerBound, last: $0.upperBound - 1, reason: "May mean something, so listen first", level: 3) }
                aside = " Only a list of words was used. " + problem
            } else {
                found = try await source.activity("Fillers", with, .fillers, edit.take.movie).run {
                    try await FillerReader.mac(words, ask: source.ask, progress: progress)
                } summary: { "\($0.count) fillers found" }
            }
        } else {
            found = try await source.activity("Fillers", with, .fillers, edit.take.movie).run {
                try await FillerReader.read(words, run: source.reader(with, .fillers), size: with == .ollama ? Ollama.words : 1500, guide: source.guide, progress: progress)
            } summary: { "\($0.count) fillers found" }
        }
        return (key(words, with, source), Fillers.join(found, Fillers.sure(words), in: words.count), sounds, aside)
    }

    func reached(_ p: Double) { if done != nil { done = p } }

    func finish(_ text: String) {
        done = nil
        task = nil
        note = text
    }
}

extension PauseRule {
    /// What was picked under Pauses.
    init(_ defaults: UserDefaults) {
        self.init(atLeast: defaults.object(forKey: "pauseLength") as? Double ?? 0.7,
                  leave: defaults.bool(forKey: "pauseRemove") ? Self.remove : defaults.object(forKey: "pauseLeave") as? Double ?? 0.2)
    }
}

/// Under Pauses.
struct PauseTools: View {
    /// The line about Check again belongs to the gear under Pauses.
    var note = true
    @AppStorage("pauseLength") private var length = 0.7
    @AppStorage("pauseLeave") private var leave = 0.2
    @AppStorage("pauseRemove") private var remove = false
    /// While the slider moves.
    @State private var sliding: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pauses this long or longer").font(.system(size: 12))
            HStack(spacing: 8) {
                // The low end is where it matters.
                Slider(value: Binding(get: { log(sliding ?? length) }, set: { sliding = (exp($0) * 20).rounded() / 20 }), in: log(0.2)...log(5)) { if !$0, let new = sliding { length = new; sliding = nil } }
                    .controlSize(.small).howTo("Cut long pauses", "How long a silence has to be.").accessibilityLabel("How long a pause has to be")
                seconds(Binding(get: { sliding ?? length }, set: { length = min(max($0, PauseRule.shortest), 60) }), "How long a pause has to be, in seconds")
            }
            HStack(spacing: 8) {
                Picker("", selection: $remove) {
                    Text("Shorten to").tag(false)
                    Text("Remove").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize(horizontal: note, vertical: false).accessibilityLabel("What happens to a pause")
                .howTo("Shorten or remove")
                if !remove { seconds(Binding(get: { leave }, set: { leave = min(max($0, PauseRule.remove), 5) }), "How much of a pause stays, in seconds") }
            }
            if note { Text("Click Check again to count them again.").font(.system(size: 11)).foregroundStyle(.quiet) }
        }
        .focusable(false)
    }

    private func seconds(_ value: Binding<Double>, _ name: String) -> some View {
        HStack(spacing: 4) {
            TextField("", value: value, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.kitBox).frame(width: 48).multilineTextAlignment(.trailing).monospacedDigit()
                .help(name + ".").accessibilityLabel(name)
            Text("s").foregroundStyle(.quiet)
        }
        .font(.system(size: 12))
    }
}

/// The Clean up button, and what to tell it.
struct CleanUpTools: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var cleaner: Cleaner
    @ObservedObject private var connections = AIConnections.shared
    // Read so the line below follows a change in Settings.
    @AppStorage(AIRoute.defaultKey) private var defaultPick = ""
    @AppStorage(AIRoute.engineKey(.cleanUp)) private var cleanUpPick = ""
    @AppStorage(AIRoute.engineKey(.fillers)) private var fillersPick = ""
    @AppStorage(CleanUpKinds.repeatsKey) private var repeats = true
    @AppStorage(CleanUpKinds.slipsKey) private var slips = true
    @AppStorage(CleanUpKinds.fillersKey) private var fillers = true
    @AppStorage(CleanUpKinds.pausesKey) private var pauses = true
    @State private var request = ""
    @State private var saying = false

    var body: some View {
        let kinds = CleanUpKinds(repeats: repeats, slips: slips, fillers: fillers, pauses: pauses)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if cleaner.done != nil {
                    Button(action: { cleaner.stop() }) { Text("Stop").frame(maxWidth: .infinity) }.controlSize(.large).howTo("Clean up", "Stops reading. Nothing is cut.")
                } else {
                    Button(action: go) { Text("Clean up").font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity) }
                        .buttonStyle(.pillMain).controlSize(.large).howTo("Clean up")
                        .disabled(request.isEmpty && !kinds.any)
                }
                Button { saying = true } label: { Image(systemName: request.isEmpty && kinds.off.isEmpty ? "gearshape" : "gearshape.fill") }
                    .buttonStyle(.borderless).focusable(false).howTo("Tell it what to cut").accessibilityLabel("What Clean up does")
                    .popover(isPresented: $saying, arrowEdge: .leading) {
                        CleanUpGear(request: $request, busy: cleaner.done != nil) { saying = false; go() }.kitSheet()
                    }
            }
            HStack(spacing: 4) {
                Text(usesLine).font(.system(size: 11)).foregroundStyle(.quiet)
                AISettingsButton(page: .cleanUp) { Image(systemName: "questionmark.circle").font(.system(size: 11)) }
                    .buttonStyle(.borderless).focusable(false).foregroundStyle(.quiet)
                    .help(uses.general.fine).accessibilityLabel("What \(uses.general.name) is sent. Opens the AI settings.")
            }
            if !kinds.line.isEmpty, request.isEmpty { Text(kinds.line).font(.system(size: 11)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
            ReaderState(cleaner: cleaner, with: uses.general)
        }
    }

    /// Who reads now, for each page.
    private var routes: (AIRoute.Result, AIRoute.Result) {
        let d = UserDefaults.standard, c = connections.connected
        return (AIRoute.resolve(.cleanUp, d, connected: c), AIRoute.resolve(.fillers, d, connected: c))
    }

    /// Who reads now, for each page.
    private var uses: Cleaner.Uses {
        let (g, f) = routes
        return .init(general: g.engine ?? .mac, fillers: f.engine ?? .mac)
    }

    private var usesLine: String { Cleaner.usesLine(routes.0, routes.1) }

    private func go() { cleaner.start(request, for: edit) }
}

/// How far it is, and what came of it.
struct ReaderState: View {
    @ObservedObject var cleaner: Cleaner
    let with: CleanUpWith

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let done = cleaner.done {
                // The others take one long think.
                if with == .mac || with == .ollama { ProgressView(value: done) { Text("Reading what you said...").font(.system(size: 12)) } } else {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("\(with.name) is reading...").font(.system(size: 12)) }
                }
            }
            if !cleaner.note.isEmpty {
                Text(cleaner.note).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                if with != .mac { ShowLog().controlSize(.small) }
            }
        }
    }
}

/// Shows the run log in Finder.
struct ShowLog: View {
    var body: some View {
        Button("Show log") {
            if FileManager.default.fileExists(atPath: CleanUpLog.url.path) { NSWorkspace.shared.activateFileViewerSelecting([CleanUpLog.url]) } else {
                try? FileManager.default.createDirectory(at: CleanUpLog.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                NSWorkspace.shared.open(CleanUpLog.url.deletingLastPathComponent())
            }
        }
        .howTo("Show the run log")
    }
}
