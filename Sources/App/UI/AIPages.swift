import AppKit
import Assist
import SwiftUI
import Transcription

/// The pages of the AI tab, in the list on its left.
enum AIPage: String, CaseIterable, Identifiable {
    case connections, aboutYou, byItself, cleanUp, fillers, scripts, transcripts, footage, frame, overlays, learning

    static let key = "aiPage"
    var id: Self { self }

    var title: String {
        switch self {
        case .connections: return "Connections"
        case .aboutYou: return "About you"
        case .byItself: return "By itself"
        case .cleanUp: return AIFeature.cleanUp.title
        case .fillers: return AIFeature.fillers.title
        case .scripts: return AIFeature.scripts.title
        case .transcripts: return "Transcripts"
        case .footage: return "Footage"
        case .frame: return "Frame expansion"
        case .overlays: return "Overlays"
        case .learning: return "Learning"
        }
    }

    var symbol: String {
        switch self {
        case .connections: return "link"
        case .aboutYou: return "person.crop.circle"
        case .byItself: return "bolt"
        case .cleanUp: return "wand.and.stars"
        case .fillers: return "scissors"
        case .scripts: return "text.quote"
        case .transcripts: return "captions.bubble"
        case .footage: return "film.stack"
        case .frame: return "rectangle.expand.vertical"
        case .overlays: return "sparkles.rectangle.stack"
        case .learning: return "graduationcap"
        }
    }

    /// The heading above it in the list, if it starts a group.
    var group: String? { self == .cleanUp ? "Features" : self == .learning ? "Training" : nil }

    func pick() { UserDefaults.standard.set(rawValue, forKey: Self.key) }
}

extension AIConnections {
    /// Everything connected, for pictures of Settings.
    static let stub = AIConnections(stubbed: true)
}

/// Everything about AI: what is connected, and a page for each feature.
struct AISettings: View {
    @Environment(\.stubbed) private var stubbed
    @AppStorage(AIPage.key) private var page = AIPage.connections
    /// Taller only for a picture of the whole tab.
    var height = 560.0
    var width = 780.0

    var body: some View {
        let connections = stubbed != nil ? AIConnections.stub : .shared
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(AIPage.allCases) { p in
                    if let group = p.group {
                        Text(group).font(.system(size: 11, weight: .semibold)).foregroundStyle(.quiet).padding(.top, 12).padding(.leading, 8).padding(.bottom, 2)
                    }
                    Button { page = p } label: {
                        HStack(spacing: 7) {
                            Image(systemName: p.symbol).frame(width: 16)
                            Text(p.title)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 13))
                        .padding(.vertical, 4).padding(.horizontal, 8)
                        .contentShape(Rectangle())
                        .background(RoundedRectangle(cornerRadius: 6).fill(page == p ? Kit.on : .clear))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == p ? .isSelected : [])
                }
                Spacer()
            }
            .padding(10)
            .frame(width: 190)
            .background(Color.primary.opacity(0.04))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(page.title).font(.system(size: 22, weight: .light)).accessibilityAddTraits(.isHeader)
                    Form { AIPageView(page: page, connections: connections) }.frame(width: width - 191 - 64, alignment: .leading)
                }
                .padding(24)
                .frame(width: width - 191, alignment: .leading)
            }
            .id(page)
        }
        .frame(width: width, height: height)
    }
}

/// One page of the AI tab.
struct AIPageView: View {
    let page: AIPage
    @ObservedObject var connections: AIConnections
    @Environment(\.stubbed) private var stubbed

    var body: some View {
        switch page {
        case .connections: AIConnectionsPage(connections: connections)
        case .aboutYou: AboutYouView()
        case .byItself: ByItselfPage(footage: stubbed != nil ? .stub : .shared)
        case .footage: FootageAIPage(footage: stubbed != nil ? .stub : .shared)
        case .cleanUp:
            AIUsesRow(feature: .cleanUp, connections: connections)
            section("Instructions")
            InstructionsView([.cleanUp, .cutAsked])
            section("By itself")
            AutoFindSettings()
            section("Meetings")
            Text("Meeting summaries use this AI. Online summaries need separate permission in Meetings.").font(.callout).foregroundStyle(.quiet)
            Button("Open Meetings") {
                AppModel.shared.go(.meetings)
                AppModel.shared.window?.makeKeyAndOrderFront(nil)
            }.howTo("Meetings, step by step")
            RunLogRow().padding(.top, 14)
        case .fillers:
            AIUsesRow(feature: .fillers, connections: connections)
            Text("Fillers, and what was said twice, are read by this AI. Slips and the rest of Clean up use the Clean up page's.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            section("Instructions")
            InstructionsView([.repeats, .fillers])
            Text("How close two tries must be, and how alike, is in the gear next to Clean up in the editor.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        case .scripts:
            AIUsesRow(feature: .scripts, connections: connections)
            Text("Generate Script, Rough take and the chat about your script ask this AI. For a rough take it gets the words you said, never the video, the sound or a file path.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            section("Library")
            ScriptSettings()
        case .transcripts:
            if stubbed != nil || Bark.works { TranscriptSettings() }
            section("Words to get right")
            WordsSettings(defaults: stubbed ?? WordsToGetRight.home)
        case .frame: FramePage(connections: connections)
        case .overlays:
            Text("Open AI Overlays in the editor to review suggestions or add notes manually. ChatGPT can add captions, zooms, GIFs and timed conversation graphics. Choose Claude for custom scripts and live edits.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            section("Claude")
            AgentSettings()
            section("How Claude makes them")
            OverlaySettings()
        case .learning: AILearningPage()
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.headline).padding(.top, 14).accessibilityAddTraits(.isHeader)
    }
}

/// Opens Connections. Every page that needs a connection has one.
struct ToConnections: View {
    var title = "Open Connections"
    @AppStorage(AIPage.key) private var page = AIPage.connections

    var body: some View {
        Button(title) { page = .connections }.help("Shows what is connected, and where to connect more.")
    }
}

// MARK: Connections

/// The only place to connect an AI. Each one says whether it is connected.
struct AIConnectionsPage: View {
    @ObservedObject var connections: AIConnections
    @AppStorage(AIRoute.defaultKey) private var defaultPick = ""
    @AppStorage(AIRoute.retryKey) private var retry = true
    @State private var codexModels: [String] = []
    @State private var revision = 0
    @AppStorage(Gateway.onKey) private var gateway = false
    @AppStorage(AIPage.key) private var page = AIPage.connections
    @Environment(\.stubbed) private var stubbed

    var body: some View {
        defaultPicker
        Toggle("Automatic plan fallback (recommended)", isOn: $retry)
        note("At a plan limit, Clean up, Fillers and repeats and Scripts can send the same words to your other connected plan (Claude or ChatGPT) once. This keeps your gateway setting and never uses an API key.")
        Divider().padding(.vertical, 6)
        Text("Connections").font(.headline)
            .howTo("Connect an AI")
        LabeledContent("Claude plan") { state(connections.plan, out: gateway ? "Not through your gateway" : "Not signed in. In Terminal, type claude", missing: "Needs Claude Code") }
        note(gateway ? "Asked through your AI gateway, below." : "Uses Claude Code, which is on this Mac, and the Claude plan it's signed in with. No key needed, and it counts toward your plan's limits. Get Claude Code at claude.com.")
        KeyRow(title: "Anthropic API key", tip: "Paste your key from the Claude Console here.", there: { ClaudeKey.there }, save: { ClaudeKey.save($0) }, connections: connections)
        note("Anthropic charges your key. Make one at platform.claude.com.")
        LabeledContent("ChatGPT plan") { state(connections.chatgpt, out: gateway ? "Not through your gateway" : "Not signed in. In Terminal, type codex login", missing: "Needs Codex") }
        note(gateway ? "Asked through your AI gateway, below. It picks the model." : "Uses Codex, OpenAI's program on this Mac, and the ChatGPT plan it's signed in with. No key needed, and it counts toward your plan's limits. To get it, in Terminal type brew install codex, then codex login.")
        LabeledContent("Ollama") { state(connections.ollama, out: "No models yet", missing: "Not on this Mac") }
        note("Free, and nothing leaves this Mac. Slower, and it misses more than Claude or ChatGPT.")
        KeyRow(title: "KIE key", tip: "Paste your key from kie.ai here.", there: { KIEKey.there }, save: { KIEKey.save($0) }, connections: connections)
        note("For frame expansion only. Make a key at kie.ai.")
        LabeledContent("Apple's AI") { Text(OnThisMac.problem == nil ? "On this Mac" : "Not on this Mac").foregroundStyle(.quiet) }
        note("Not a choice. It is used only when nothing else is connected, for what it can do. Nothing leaves this Mac.")
        Button("Check again") { connections.refresh() }.controlSize(.small).help("Asks each program again whether it is signed in.")
        Button("Claude app and Claude Code access") { page = .overlays }.help("Manage which Claude clients can access OpenCam.")
        Divider().padding(.vertical, 6)
        GatewaySettings(connections: connections)
    }

    @ViewBuilder private var defaultPicker: some View {
        let connected = AIEngine.order.filter { connections.connected?.contains($0) ?? false }
        let d = stubbed ?? .standard, current = AIRoute.pickedDefault(d)
        let _ = revision
        LabeledContent("Default AI") {
            AIChoice(title: "Default AI", choices: [("", "Automatic")] + AIChoice.providers(AIEngine.order, connected),
                     selected: current?.rawValue ?? "") { defaultPick = $0 }
        }
        .howTo("Connect an AI", "What every feature uses unless its own page picks another.")
        planMenu(.plan, d)
        planMenu(.chatgpt, d)
        if Gateway.isOn(d) {
            note("Your gateway picks its own ChatGPT model for text features. The ChatGPT model above applies to direct Codex jobs.")
        }
        if let current, connected.contains(current), current == .chatgpt || current == .plan {
            Button("Use this plan and model for all text features") {
                AIRoute.followPlan(current, d)
                revision += 1
            }.help("Reset the provider and this plan’s model overrides for Clean up, Fillers and Scripts.")
        }
        DisclosureGroup("Which model does each task use?") {
            ForEach(AIFeature.allCases, id: \.rawValue) { feature in
                LabeledContent(feature.title) { Text(route(feature, d)).foregroundStyle(.quiet) }
            }
            note("Meeting summaries follow Clean up with separate consent and no fallback. Suggest Notes and Rough take follow Scripts.")
            note("Home uses Claude. Editor skill jobs follow the selected plan. Make Overlays uses the default plan. ChatGPT can use overlay tools but cannot run shell commands to render assets.")
            note("Footage, Transcripts and Frame expansion have separate settings.")
        }
        note(current == nil ? "Automatic uses the first compatible connection. Pick a default to use one plan across features." : "Each feature follows these choices unless you set its own provider or model.")
    }

    private func route(_ feature: AIFeature, _ d: UserDefaults) -> String {
        switch AIRoute.resolve(feature, d, connected: connections.connected) {
        case .needsConnection: return "Connect an AI"
        case .notOpen(let engine): return engine.name + " is closed"
        case .use(let engine):
            let custom = AIRoute.pick(feature, d) != nil || d.string(forKey: AIRoute.modelKey(feature, engine)) != nil
            let model = AIChoice.modelName(engine, AIRoute.model(feature, engine, d), d)
            return engine.label + (model.isEmpty ? "" : " · " + model) + (custom ? " (override)" : "")
        }
    }

    private func planMenu(_ engine: AIEngine, _ d: UserDefaults) -> some View {
        let title = engine == .plan ? "Claude model" : "ChatGPT model"
        let chosen = AIRoute.planModel(engine, d) ?? (engine == .plan ? "opus" : Codex.best)
        let models = engine == .plan ? ClaudeCode.models : [Codex.best] + codexModels
        let options = models.contains(chosen) ? models : models + [chosen]
        return LabeledContent(title) {
            AIChoice(title: title, choices: options.map { ($0, engine == .plan ? $0.capitalized : $0) }, selected: chosen) {
                AIRoute.setPlanModel($0, engine, d)
                revision += 1
            }
        }
        .howTo("Pick the AI for a feature", "Applies to this plan when it is the first choice or the fallback. Your gateway chooses its own ChatGPT model.")
        .task {
            if engine == .chatgpt && stubbed == nil { codexModels = await Codex.listed().map(\.slug) }
        }
    }

    @ViewBuilder private func state(_ s: AIConnections.State, out: String, missing: String) -> some View {
        switch s {
        case .looking: ProgressView().controlSize(.small)
        case .ready: SwiftUI.Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Kit.green)
        case .out: Text(out).foregroundStyle(Kit.amber)
        case .closed: Text("Not open").foregroundStyle(.quiet)
        case .missing: Text(missing).foregroundStyle(.quiet)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

/// A key kept in the keychain: Save, or Remove when it is there.
struct KeyRow: View {
    let title: String
    let tip: String
    let there: () -> Bool
    let save: (String) -> Bool
    @ObservedObject var connections: AIConnections
    @Environment(\.stubbed) private var stubbed
    @State private var key = ""
    @State private var saved = false
    @State private var problem = ""

    var body: some View {
        LabeledContent(title) {
            HStack {
                if saved {
                    SwiftUI.Label("Saved in your keychain", systemImage: "checkmark.circle.fill").foregroundStyle(Kit.green)
                    Button("Remove") { _ = save(""); saved = false; connections.keysChanged() }.help("Takes the key out of your keychain.")
                } else {
                    SecureField("", text: $key).labelsHidden().frame(width: 200).onSubmit(store).help(tip).accessibilityLabel(title)
                    Button("Save", action: store).disabled(clean.isEmpty).help("Keeps the key in your keychain.")
                }
            }
        }
        .onAppear { saved = stubbed != nil || there() }
        if !problem.isEmpty { Text(problem).font(.callout).foregroundStyle(Kit.amber) }
    }

    /// The key as pasted, without spaces around it. Only spaces is no key.
    private var clean: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func store() {
        guard !clean.isEmpty else { return }
        saved = save(clean)
        problem = saved ? "" : "The key couldn't be saved in your keychain."
        if saved { key = "" }
        connections.keysChanged()
    }
}

// MARK: Each feature's AI

/// Keep stable IDs separate from titles, which change as connection checks finish.
private struct AIChoice: NSViewRepresentable {
    let title: String
    let choices: [(String, String)]
    let selected: String
    let select: (String) -> Void

    static func modelName(_ engine: AIEngine, _ value: String?, _ d: UserDefaults) -> String {
        switch engine {
        case .plan: return (value ?? "opus").capitalized
        case .chatgpt: return Gateway.isOn(d) ? "Gateway chooses" : value ?? Codex.best
        case .mac: return ""
        case .claude: return Claude.keyModels.first(where: { $0.id == value })?.name ?? "Opus"
        case .ollama: return value ?? "Automatic"
        }
    }

    static func providers(_ engines: [AIEngine], _ ready: [AIEngine]) -> [(String, String)] {
        engines.map { ($0.rawValue, $0.label + (ready.contains($0) ? "" : " (not connected)")) }
    }

    @MainActor final class Coordinator: NSObject {
        var select: ((String) -> Void)?
        @objc func change(_ sender: NSPopUpButton) {
            if let id = sender.selectedItem?.representedObject as? String { select?(id) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let menu = NSPopUpButton(frame: .zero, pullsDown: false)
        menu.target = context.coordinator
        menu.action = #selector(Coordinator.change(_:))
        menu.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return menu
    }

    func updateNSView(_ menu: NSPopUpButton, context: Context) {
        context.coordinator.select = select
        menu.setAccessibilityLabel(title)
        if menu.itemTitles != choices.map({ $0.1 }) || menu.itemArray.compactMap({ $0.representedObject as? String }) != choices.map({ $0.0 }) {
            menu.removeAllItems()
            for (id, name) in choices {
                let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                item.representedObject = id
                menu.menu?.addItem(item)
            }
        }
        menu.selectItem(at: choices.firstIndex { $0.0 == selected } ?? 0)
    }
}

/// Uses and Model, at the top of each feature's page.
struct AIUsesRow: View {
    let feature: AIFeature
    @ObservedObject var connections: AIConnections
    @AppStorage private var pick: String
    @AppStorage(AIRoute.defaultKey) private var defaultPick = ""
    @Environment(\.stubbed) private var stubbed
    @State private var codexModels: [String] = []
    /// Only so the picker redraws when a model is picked.
    @State private var modelRevision = 0

    init(feature: AIFeature, connections: AIConnections) {
        self.feature = feature
        self.connections = connections
        _pick = AppStorage(wrappedValue: "", AIRoute.engineKey(feature))
    }

    var body: some View {
        let d = stubbed ?? .standard, result = AIRoute.resolve(feature, d, connected: connections.connected)
        let usable = AIEngine.order.filter { feature.engines.contains($0) && (connections.connected?.contains($0) ?? false) }
        let own = AIRoute.pick(feature, d), fallback = AIRoute.pickedDefault(d) ?? result.engine
        let providers = AIEngine.order.filter { feature.engines.contains($0) }
        let label = "Default" + (fallback.map { " (\($0.label))" } ?? "")
        LabeledContent("Uses") {
            AIChoice(title: "Uses", choices: [("", label)] + AIChoice.providers(providers, usable),
                     selected: own?.rawValue ?? "") { pick = $0 }
        }
        .howTo("Pick the AI for a feature", "Which AI does this. Default follows Connections.")
        if let engine = result.engine, engine != .mac {
            modelPicker(engine, d).id(engine)
            if engine == .chatgpt && Gateway.isOn(d) { line("Your gateway chooses the ChatGPT model.") }
        }
        switch result {
        case let .use(e) where own != nil && own != e:
            line("\(own!.name) isn't connected, so this uses \(e.name).")
        case .use(.mac):
            line("Nothing else is connected, so this uses Apple's AI. Nothing leaves this Mac.")
        case let .use(e):
            line(e.fine)
        case let .notOpen(e):
            line("\(e.name) isn't open. Open it, or pick another AI here.")
        case .needsConnection:
            HStack {
                line("Scripts need Claude or ChatGPT.")
                ToConnections(title: "Connect one")
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }

    /// The models of the AI in use. Each feature keeps its own.
    @ViewBuilder private func modelPicker(_ engine: AIEngine, _ d: UserDefaults) -> some View {
        let names = models(engine, d)
        if !names.isEmpty {
            let key = AIRoute.modelKey(feature, engine)
            let _ = modelRevision
            let plan = engine == .plan || engine == .chatgpt
            let chosen = plan ? (d.string(forKey: key) ?? "") : (AIRoute.model(feature, engine, d) ?? names[0].id)
            let inherited = AIChoice.modelName(engine, AIRoute.planModel(engine, d), d)
            let defaults = plan ? [("", "Default (" + inherited + ")")] : []
            let extra = chosen.isEmpty || names.contains { $0.id == chosen } ? [] : [(chosen, chosen)]
            LabeledContent("Model") {
                AIChoice(title: "Model", choices: defaults + names.map { ($0.id, $0.name) } + extra, selected: chosen) {
                    if $0.isEmpty { d.removeObject(forKey: key) } else { d.set($0, forKey: key) }
                    modelRevision += 1
                }
            }
            .help("Pick a model for this feature, or choose Default to follow your plan.")
            .task(id: engine) { if engine == .chatgpt && stubbed == nil { codexModels = await Codex.listed().map(\.slug) } }
        }
    }

    private func models(_ engine: AIEngine, _ d: UserDefaults) -> [(name: String, id: String)] {
        switch engine {
        case .plan: return ClaudeCode.models.map { ($0.capitalized, $0) }
        case .claude: return Claude.keyModels
        case .chatgpt where Gateway.isOn(d): return []
        case .chatgpt: return [(Codex.best, Codex.best)] + codexModels.map { ($0, $0) }
        case .ollama: return connections.ollamaModels.map { ($0, $0) }
        case .mac: return []
        }
    }
}

/// Find repeats as soon as a take is ready.
struct AutoFindSettings: View {
    @AppStorage("findRepeatsAuto") private var auto = true

    var body: some View {
        Toggle("Find repeats as soon as a take is ready", isOn: $auto)
            .help("Lists repeats and slips by itself. It cuts nothing.")
        Text(auto ? "When a take has a transcript, repeats and slips are looked for by themselves and listed in Items. Nothing is cut. With Claude or ChatGPT, the text of the transcript, and of your script if you had one, is then sent by itself, never your video or sound, and it uses your plan or your key. That starts only after you pick that AI, as the default or on a page, or use Clean up with it once. Apple's AI and Ollama stay on this Mac."
             : "Off. With Claude or ChatGPT, nothing is sent by itself: repeats and slips are looked for when you click Clean up or Check again. Apple's AI and Ollama still look by themselves, because nothing leaves this Mac.")
            .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

struct RunLogRow: View {
    var body: some View {
        LabeledContent("Run log") { ShowLog() }
        Text("Every Clean Up, Cut Fillers and Cut Repeats adds what it found, which AI and model read it, and whether your own instructions were used. It stays on this Mac.")
            .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Frame expansion

struct FramePage: View {
    @ObservedObject var connections: AIConnections
    @AppStorage(RoomJob.promptKey) private var prompt = ""
    @AppStorage(KIE.ImageModel.key) private var model = KIE.ImageModel.gptImage26.rawValue
    @Environment(\.stubbed) private var stubbed

    /// Who makes the picture, and with which model. Only KIE for now: Higgsfield's API has no model that keeps the frame untouched.
    @ViewBuilder private var madeWith: some View {
        Picker("Uses", selection: .constant("KIE")) { Text("KIE").tag("KIE") }
            .howTo("Frame expansion", "Who makes the picture. KIE is the only one that can keep your frame untouched for now.")
        Picker("Model", selection: Binding(get: { KIE.ImageModel(rawValue: model) ?? .gptImage26 }, set: { model = $0.rawValue })) {
            ForEach(KIE.ImageModel.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        .howTo("Frame expansion", "The image model KIE uses. Both paint only around your frame, so your video lines up with the room.")
        Text((KIE.ImageModel(rawValue: model) ?? .gptImage26) == .gptImage26
             ? "GPT Image 2.6 is the default. About 25 cents an expansion, up to 50 if a picture has to be made again."
             : "Nano Banana 3 may add things at the edge of your frame. KIE charges your account for each expansion.")
            .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        Text("Higgsfield isn't offered yet: its models for apps redraw your frame.")
            .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        if !connections.kieKey && stubbed == nil {
            Text("Frame expansion needs a KIE key.").font(.callout).foregroundStyle(.quiet)
            ToConnections(title: "Add it in Connections")
        } else {
            Text("When you click Expand the Frame, or an expansion has to be made again for a take, one still frame of your camera, with your blurs on it, and the words for it go to KIE.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                .howTo("Frame expansion")
            madeWith
            Text("Prompt").font(.headline).padding(.top, 14).accessibilityAddTraits(.isHeader)
            TextEditor(text: Binding(get: { RoomJob.sent(words: "", prompt: prompt) },
                                     set: { prompt = $0.trimmingCharacters(in: .whitespacesAndNewlines) == KIE.words("") ? "" : $0 }))
                .font(.system(size: 11)).frame(height: 240).scrollContentBackground(.hidden).padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                .accessibilityLabel("What KIE is told")
                .howTo("Frame expansion", "Your camera sets the perspective and scale. KIE uses the room picture for style and the mic picture for detail.")
            HStack(alignment: .firstTextBaseline) {
                Text(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "Your frame sets the scale. The room picture guides the style. A description under Options replaces the room section. Edit this prompt to send your own instructions."
                     : "Your own words are sent, and a description typed under Options is not used.")
                    .foregroundStyle(prompt.isEmpty ? Kit.quiet : Kit.amber).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Reset to default") { prompt = "" }.controlSize(.small).howTo("Frame expansion", "Goes back to the words the app builds.")
                }
            }
            .font(.callout)
            DisclosureGroup("What KIE is told for a vertical take") {
                Text(RoomJob.sent(words: "", prompt: prompt, tall: true))
                    .font(.system(size: 11)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                Text(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "A vertical take fills the width, so KIE extends the picture above and below. Your own prompt applies to both shapes."
                     : "Your own words above are sent for a vertical take too, instead of this.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout).padding(.top, 4)
            .howTo("Frame expansion", "See the instructions for extending a vertical take above and below your frame.")
        }
    }
}

// MARK: Learning

/// Every feature that learns, each with its own switch, and the one folder all of it is kept in.
struct AILearningPage: View {
    @AppStorage(ScriptMaker.learningKey) private var scripts = true

    var body: some View {
        Text("Editing").font(.headline).accessibilityAddTraits(.isHeader)
        EditLearningView()
        Text("Scripts").font(.headline).padding(.top, 14).accessibilityAddTraits(.isHeader)
        Toggle("Learn from my scripts", isOn: $scripts).font(.system(size: 13, weight: .semibold)).howTo("Learn from my scripts")
        Text(scripts ? "Your Good and Bad ratings, with why, and the scripts you trained on go to the writer with each new script, so it writes more like the ones you liked."
             : "Off. Neither your ratings nor the scripts you trained on are sent. Every run is still kept in the Training folder on this Mac.")
            .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        Text("Training data").font(.headline).padding(.top, 14).accessibilityAddTraits(.isHeader)
        TrainingSettings()
    }
}
