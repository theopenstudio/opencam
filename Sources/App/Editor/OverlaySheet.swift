import AppKit
import Assist
import Ideas
import Document
import SwiftUI

struct OverlaySheets: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.sheet(item: $model.overlayBrief) { brief in
            let edit = model.edit
            let version = edit?.versions.current
            let kept = edit.map { $0.timeline.kept(in: $0.length) } ?? []
            OverlaySheet(brief: brief, kit: model.edit?.kits.kit ?? .standard, turnsOn: !model.jobs.isOn, start: {}, close: { model.overlayBrief = nil },
                         skills: model.content.skills, submit: { model.startOverlays(brief, reviewed: $0, engine: $1, allowRetry: $2, skill: $3) },
                         t3Message: { skill in
                             guard let edit, model.edit === edit, !edit.closed, edit.notReady == nil,
                                   model.overlayBrief?.id == brief.id, edit.take.movie == brief.take,
                                   edit.versions.current == version, edit.timeline.kept(in: edit.length) == kept,
                                   brief.matches(edit), skill.map({ model.content.skills.contains($0) }) ?? true else { return nil }
                             return OverlayT3Handoff.message(brief, version: version, kept: kept, skill: skill)
                         }).kitSheet()
        }
    }
}

/// What Claude gets, before it starts.
struct OverlaySheet: View {
    let brief: OverlayBrief
    let kit: NoteKit
    /// Let Claude work in the background is off, and Start turns it on.
    let turnsOn: Bool
    let start: () -> Void, close: () -> Void
    var training: TrainingFolder = .standard
    var skills: [Skill] = []
    @State private var skill: Skill?
    var submit: ((OverlayRoute, AIEngine, Bool, Skill?) -> Void)?
    var t3Message: ((Skill?) -> String?)?
    @State private var clipboardStatus: String?
    @State private var showsAll = false
    @State private var planChoice: AIEngine?
    @State private var retry = false
    @State private var reviewed = OverlayRoute(.standard)
    @State private var checked: AIEngine?
    @State private var ready = false
    @State private var retryReady = false
    @State private var recheck = 0
    @AppStorage(AIRoute.defaultKey) private var selected = ""
    @AppStorage("claudeModel") private var claudeSelection = ""
    @AppStorage("codexModel") private var codexSelection = ""
    @Environment(\.openSettings) private var openSettings

    private var remote: Bool { !brief.isOwnOnly && !brief.isEmpty }
    private var choice: AIEngine? {
        if let planChoice { return planChoice }
        if submit == nil { return .plan }
        return reviewed.plan == .chatgpt || reviewed.plan == .plan ? reviewed.plan : nil
    }
    private var codex: Bool { choice == .chatgpt }
    private var model: String { codex ? reviewed.chatgpt : reviewed.claude.capitalized }
    private var provider: String { codex ? "ChatGPT" : "Claude" }
    private var canRetry: Bool { codex && reviewed.fallback }
    private var stale: Bool { submit != nil && reviewed != OverlayRoute(.standard) }
    private var unavailable: Bool {
        remote && submit != nil && (choice == nil || checked != choice || !ready || stale || (retry && !retryReady))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(!remote || choice == nil ? "Review overlays" : "What \(provider) will get").font(.system(size: 17, weight: .bold))
                    Spacer()
                    Button("AI settings") {
                        close()
                        SettingsTab.ai.pick()
                        AIPage.connections.pick()
                        openSettings()
                    }.buttonStyle(.pill)
                }
                if remote {
                    HStack {
                        Picker("Make with", selection: Binding(get: { choice }, set: { guard choice != $0 else { return }; planChoice = $0; retry = false; checked = nil })) {
                            if choice == nil { Text("Choose").tag(nil as AIEngine?) }
                            Text("Claude").tag(Optional(AIEngine.plan))
                            Text("ChatGPT").tag(Optional(AIEngine.chatgpt))
                        }.pickerStyle(.segmented).fixedSize()
                        if choice != nil { Text(model).font(.callout).lineLimit(1) }
                    }
                    if stale {
                        Text("Your AI settings changed. Close and reopen this review.").foregroundStyle(Kit.warn)
                    } else if choice == nil {
                        Text("Choose Claude or ChatGPT for this job.").foregroundStyle(Kit.warn)
                    } else if submit != nil && checked != choice {
                        Text("Checking \(provider) sign-in…")
                    } else if submit != nil && !ready {
                        HStack {
                            Text("Connect \(codex ? "Codex with codex login" : "Claude Code with claude") on this Mac.").foregroundStyle(Kit.warn)
                            Button("Check again") { recheck += 1 }
                        }
                    }
                    if retry && ready && checked == choice && !retryReady {
                        Text("Connect Claude or turn off the retry to continue.").foregroundStyle(Kit.warn)
                    }
                    if !skills.isEmpty {
                        Picker("Skill", selection: Binding(get: { skill?.file }, set: { file in
                            skill = skills.first { $0.file == file }
                            clipboardStatus = nil
                        })) {
                            Text("No skill").tag(Optional<URL>.none)
                            let recommended = EditStage.overlays.matches(skills)
                            if !recommended.isEmpty {
                                Section("Overlay skills") {
                                    ForEach(recommended, id: \.file) { item in Text(item.name).tag(Optional(item.file)) }
                                }
                            }
                            Section("Other skills") {
                                ForEach(skills.filter { !recommended.contains($0) }, id: \.file) { item in Text(item.name).tag(Optional(item.file)) }
                            }
                        }
                        if skill != nil {
                            Text("The selected provider receives the skill instructions. Use Edit with skill for cuts.")
                                .font(.caption).foregroundStyle(.quiet)
                        }
                    }
                    if choice != nil {
                        Text(codex ? "OpenAI can read this brief, transcript, layers and previews. ChatGPT can create chat graphics, captions and zooms, and search online for GIFs. It cannot run scripts." : "Anthropic receives the brief and any material Claude reads. Each overlay lands on your take as an editable layer.")
                            .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
            .frame(maxHeight: 380)
            KitLine()
            HStack(spacing: 8) {
                if remote && choice == .plan {
                    Text("It also reads").font(.callout).foregroundStyle(.quiet)
                    Button("Your Instructions") { open(training.overlayInstructions) }.help(HelpCatalog.tip("Overlay instructions"))
                    Button("Lessons") { open(training.overlayLessons) }.help(HelpCatalog.tip("Overlay lessons"))
                } else if canRetry {
                    Toggle("Allow Claude to retry a plan limit before editing", isOn: $retry).font(.callout)
                        .help("Sends the brief to Anthropic for a full Claude job only if the first Codex request hits a limit.")
                }
                Spacer()
                if !brief.isEmpty { Button(showsAll ? "Show My Notes" : "Exact Message") { showsAll.toggle() }.help("The words that are sent, as they are.") }
            }
            if turnsOn && remote {
                Text("Start enables background jobs. Turn it off in Settings, AI, Overlays.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    clipboardAction
                    Spacer()
                    startActions
                }
                VStack(alignment: .leading, spacing: 8) {
                    clipboardAction
                    HStack {
                        Spacer()
                        startActions
                    }
                }
            }
            if let clipboardStatus {
                Text(clipboardStatus).font(.callout).foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20).frame(width: 560)
        .task(id: (choice?.rawValue ?? "") + String(recheck) + String(retry)) {
            guard submit != nil, remote, let choice else { return }
            checked = nil
            retryReady = false
            let connected = await OverlayRoute.signed(choice)
            guard !Task.isCancelled else { return }
            ready = connected
            if retry && choice == .chatgpt && reviewed.fallback && connected {
                let other = await OverlayRoute.signed(.plan)
                guard !Task.isCancelled else { return }
                retryReady = other
            }
            checked = choice
        }
    }

    @ViewBuilder private var clipboardAction: some View {
        if remote, let t3Message {
            Button("Copy for T3") {
                guard let message = t3Message(skill) else {
                    clipboardStatus = "The edit or skill changed. Reopen the overlay review."
                    return
                }
                NSPasteboard.general.clearContents()
                clipboardStatus = NSPasteboard.general.setString(message, forType: .string)
                    ? "Copied to clipboard. Paste into your T3 chat." : "Couldn’t copy the overlay brief."
            }.buttonStyle(.pill)
                .help("Copies the reviewed overlay brief to the clipboard for you to paste into T3.")
        }
    }

    private var startActions: some View {
        HStack {
            Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            Button("Start") {
                guard !unavailable else { return }
                if let submit { submit(reviewed, choice ?? .mac, canRetry && retry, skill) } else { start() }
            }.buttonStyle(.pillMain).keyboardShortcut(.defaultAction).disabled(brief.isEmpty || unavailable)
        }
    }

    @ViewBuilder private var content: some View {
        if showsAll {
            Text(brief.sentence).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if brief.isEmpty {
                    Text("Nothing to make yet. Press W on the picture where something should go, and say what: a logo, a photo, a headline.")
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    let all = brief.items.count, n = brief.sent.count + brief.own.count
                    if all > 0 { KitLabel(n < all ? "\(n) of \(all) notes" : n == 1 ? "1 note" : "\(n) notes") }
                }
                ForEach(brief.items) { row($0) }
                if !brief.whole.isEmpty {
                    KitLabel("For the whole video").padding(.top, 6)
                    Text(brief.whole).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(10).plate()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ item: OverlayBrief.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(clockText(item.start)) to \(clockText(item.end))").font(.system(size: 12).monospacedDigit()).foregroundStyle(.quiet).frame(width: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                if let name = item.tagName {
                    Text(name).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(kit.color(item.tag), in: Capsule())
                }
                Text(item.text.isEmpty ? item.look?.name ?? "No words" : item.text).font(.system(size: 13)).foregroundStyle(item.text.isEmpty && item.look == nil ? Kit.quiet : .white)
                    .fixedSize(horizontal: false, vertical: true)
                if let link = item.link { Label(link, systemImage: "link").font(.system(size: 11)).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle).help(link) }
                if item.look == nil { Text([item.placement?.name, "Note at \(item.shortPlace)"].compactMap { $0 }.joined(separator: ". ")).font(.system(size: 11)).foregroundStyle(.quiet) }
                if let skip = item.skip {
                    Label("\(skip.rawValue), so \(provider) doesn't get it.", systemImage: "exclamationmark.triangle").font(.system(size: 11, weight: .medium)).foregroundStyle(Kit.warn)
                } else if let look = item.look {
                    Label("\(look.name), over the whole film. OpenCam does this itself, right away.", systemImage: "rectangle.split.1x2").font(.system(size: 11, weight: .medium)).foregroundStyle(.quiet)
                } else if item.text.isEmpty {
                    Label("No words. \(provider) goes by the \(item.tagName == nil ? "link" : "tag") alone.", systemImage: "exclamationmark.triangle").font(.system(size: 11, weight: .medium)).foregroundStyle(Kit.warn)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10).plate().accessibilityElement(children: .combine)
    }

    private func open(_ file: URL) {
        training.ensureOverlays()
        NSWorkspace.shared.open(file)
    }
}
