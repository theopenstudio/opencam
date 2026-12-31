import AppKit
import Assist
import Document
import SwiftUI

struct OverlaySheets: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.sheet(item: $model.overlayBrief) { brief in
            OverlaySheet(brief: brief, kit: model.edit?.kits.kit ?? .standard, turnsOn: !model.jobs.isOn, start: { model.startOverlays(brief) }, close: { model.overlayBrief = nil },
                         submit: { model.startOverlays(brief, codexModel: $0, allowRetry: $1) }).kitSheet()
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
    var submit: ((String?, Bool) -> Void)?
    @State private var showsAll = false
    @State private var planChoice: Bool?
    @State private var retry = false

    private var codex: Bool {
        !brief.isOwnOnly && !brief.isEmpty && (planChoice ?? (AIRoute.pickedDefault(.standard) == .chatgpt || ClaudeCode.program == nil))
    }
    private var model: String { AIRoute.planModel(codex ? .chatgpt : .plan, .standard) ?? (codex ? Codex.best : "opus") }
    private var provider: String { codex ? "ChatGPT" : "Claude" }
    private var canRetry: Bool { codex && ClaudeCode.program != nil && AIRoute.fallbackEnabled(.standard) }
    private var unavailable: Bool { codex ? Codex.program == nil : ClaudeCode.program == nil && !brief.isOwnOnly }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What \(provider) will get").font(.system(size: 17, weight: .bold))
                if !brief.isOwnOnly && !brief.isEmpty {
                    HStack {
                        Picker("Make with", selection: Binding(get: { codex }, set: { planChoice = $0; retry = false })) {
                            Text("Claude").tag(false)
                            Text("ChatGPT").tag(true)
                        }.pickerStyle(.segmented).fixedSize()
                        Text(model).font(.callout).lineLimit(1)
                    }
                    if unavailable { Text("Install \(codex ? "Codex" : "Claude Code") or switch plans above.").foregroundStyle(Kit.warn) }
                }
                Text(codex ? "Captions and zooms only. OpenAI receives this brief and preview frames through Codex directly. Choose Claude for logos, graphics, B-roll, sound or custom skills." : "Anthropic receives the brief and any material Claude reads. Each overlay lands on your take as an editable layer.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
            .frame(maxHeight: 380)
            KitLine()
            HStack(spacing: 8) {
                if !codex {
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
            if turnsOn {
                Text("Start turns on Let Claude work in the background for all jobs. Turn it off in Settings, AI, Overlays.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Start") {
                    if let submit { submit(codex ? model : nil, canRetry && retry) } else { start() }
                }.buttonStyle(.pillMain).keyboardShortcut(.defaultAction).disabled(brief.isEmpty || unavailable)
            }
        }
        .padding(20).frame(width: 560)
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
