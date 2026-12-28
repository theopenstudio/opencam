import AppKit
import Ideas
import SwiftUI
import UniformTypeIdentifiers

/// One take to record: its script, a scratch pad, and what to show on screen.
struct CardPage: View {
    @ObservedObject var content: ContentModel
    @ObservedObject var library: TakeLibrary
    @ObservedObject var draft: IdeaDraft
    let actions: ContentActions, now: Date
    let back: () -> Void
    @StateObject private var hear = HearOriginal()
    @State private var writing = false
    @FocusState private var inTitle: Bool
    @FocusState private var inScript: Bool
    @Environment(\.fit) private var fit

    private var idea: Idea { draft.idea }
    private var rough: TakeItem? { idea.plan.flatMap { p in library.takes.first { $0.name == p.rough } } }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 880
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        top
                        IdeaTrouble(content: content, draft: draft)
                        TextField("Title", text: $draft.title, axis: .vertical).textFieldStyle(.plain).font(.system(size: 34 * max(fit, 0.7), weight: .light)).tracking(-0.6).padding(.top, 14).focused($inTitle)
                        facts.padding(.top, 8)
                        if wide {
                            HStack(alignment: .top, spacing: 36) {
                                script.frame(maxWidth: 680, alignment: .leading)
                                side.frame(width: min(360, geo.size.width * 0.32), alignment: .leading)
                            }
                            .padding(.top, 22)
                        } else {
                            script.padding(.top, 22)
                            side.padding(.top, 24)
                        }
                    }
                    .padding(.horizontal, 28).padding(.top, 20).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                HStack(spacing: 8) {
                    Button("Record it") { save { actions.record($0) } }.buttonStyle(.mainPill).howTo("Record an idea")
                    if !idea.hasScript { Button("Write a script") { save { actions.write($0) } }.buttonStyle(.pill).howTo("Script from an idea") }
                }
                .padding(.horizontal, 28).padding(.vertical, 16)
            }
            .overlay(alignment: .bottomTrailing) { picture }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .readingGlass()
        .onAppear(perform: startEditing)
        .onChange(of: content.editing) { _, _ in startEditing() }
        .onDisappear { hear.stop(); hear.player.close() }
        .modifier(IdeaAutosave(draft: draft))
        .task(id: HearKey(take: rough?.id, script: idea.script)) { if let plan = idea.plan { await hear.use(rough, plan: plan, script: idea.script) } }
    }

    private struct HearKey: Equatable { let take: String?, script: String }

    private func startEditing() {
        guard content.editing, content.open == idea.id else { return }
        content.editing = false
        Task { inTitle = true }
    }

    private func save(_ then: @escaping (Idea) -> Void) { hear.stop(); Task { if await draft.save() { then(draft.idea) } } }

    private var top: some View {
        HStack(spacing: 8) {
            Button(action: back) { Label("To record", systemImage: "chevron.left") }.buttonStyle(.pill).help("Back to the cards.")
            Spacer(minLength: 8)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([idea.file]) }.buttonStyle(.pill)
            Button("Delete") { IdeaMenu.delete(idea, content, actions) }.buttonStyle(.pill).howTo("Edit or delete an idea", "Moves this card to the Trash. You can put it back.")
        }
    }

    private var facts: some View {
        Flow(spacing: 8, line: 6) {
            if let plan = idea.plan { Text([ToRecord.length(plan), plan.lens].compactMap { $0 }.joined(separator: " \u{00B7} ")).font(.kit(.body)).foregroundStyle(.quiet) }
            if let rough { Button("From \(rough.title)") { save { _ in actions.openTake(rough) } }.buttonStyle(.pill).help("Opens the rough take this was found in.") }
            ForEach(idea.linked[.takes] ?? [], id: \.self) { name in
                if let take = library.takes.first(where: { $0.name == name }) {
                    Button { save { _ in actions.openTake(take) } } label: { Label("Recorded: \(take.title)", systemImage: "checkmark.circle.fill") }.buttonStyle(.pill).help("Opens the take you recorded from this card.")
                }
            }
        }
    }

    // MARK: The script

    private var script: some View {
        VStack(alignment: .leading, spacing: 8) {
            Flow(spacing: 8, line: 6) {
                PartTitle(text: "Script")
                if !idea.script.isEmpty { Button(writing ? "Done" : "Edit") { writing ? finish() : write() }.buttonStyle(.pill).help(writing ? "Saves it. A click on a part plays the rough take again." : "Change the words. You can also double-click them.") }
                OlderScripts(draft: draft) { writing = false }
            }
            if writing || draft.script.isEmpty {
                Words(text: $draft.script, prompt: "None yet. Write it here.").focused($inScript)
            } else {
                HeardScript(script: draft.script, hear: hear)
                    // A double-click writes, as in the script panel. The first click of it may have started the sound.
                    .simultaneousGesture(TapGesture(count: 2).onEnded { write() })
                if hear.places.isEmpty { Text(rough == nil ? "The rough take isn't in your recordings now, so it can't be played here." : "").font(.kit(.small)).foregroundStyle(.quiet) }
            }
        }
    }

    private func write() {
        hear.stop()
        writing = true
        Task { inScript = true }
    }

    private func finish() {
        writing = false
        Task { await draft.save() }
    }

    /// The rough take's picture, while it plays.
    @ViewBuilder private var picture: some View {
        if hear.part != nil {
            let tall = (rough?.height ?? 0) > (rough?.width ?? 1)
            PlayerView(player: hear.player.player).frame(width: tall ? 124 : 240, height: tall ? 220 : 135)
                .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous)).overlay(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous).strokeBorder(Kit.line).allowsHitTesting(false))
                .padding(16).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    // MARK: Beside it

    private var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            PartTitle(text: "Scratch pad")
            Words(text: $draft.thought, prompt: "Anything to remember for this take.").padding(.top, 8)
            PartTitle(text: "Show on screen").padding(.top, 24)
            ShowOnScreen(content: content, idea: idea, library: content.library).padding(.top, 10)
        }
    }
}

/// Links, pictures and clips to have at hand for a take.
private struct ShowOnScreen: View {
    @ObservedObject var content: ContentModel
    let idea: Idea
    let library: LibraryFeed?
    @State private var linking = false
    @State private var address = ""

    static func isPicture(_ path: String) -> Bool { UTType(filenameExtension: (path as NSString).pathExtension)?.conforms(to: .image) ?? false }

    var body: some View {
        let own = idea.folder.map { f in idea.files.filter(Self.isPicture).map { f.appendingPathComponent($0) } } ?? []
        VStack(alignment: .leading, spacing: 10) {
            let pictures = idea.linked[.pictures] ?? [], clips = idea.linked[.clips] ?? [], links = idea.linked[.links] ?? []
            if !pictures.isEmpty || !clips.isEmpty || !own.isEmpty {
                Flow(spacing: 10, line: 10) {
                    ForEach(own, id: \.self) { url in picture(url) }
                    ForEach(pictures, id: \.self) { path in picture(URL(fileURLWithPath: path)).contextMenu { unlink(.pictures, path) } }
                    ForEach(clips, id: \.self) { id in
                        let clip = library?.clip(id)
                        Button { library?.open(id) } label: { Tile(file: clip?.picture, width: 104, height: 78, bottom: clip?.seconds.map(Home.time)) }
                            .buttonStyle(.plain).disabled(clip == nil).help(clip?.title ?? "This clip isn't in the library now, or its drive isn't connected.").contextMenu { unlink(.clips, id) }
                    }
                }
            }
            Flow(spacing: 8, line: 8) {
                ForEach(links, id: \.self) { link in
                    if let url = WebLink.url(link) { Button { NSWorkspace.shared.open(url) } label: { Label(WebLink.label(url), systemImage: "link") }.buttonStyle(.pill).help(link).contextMenu { unlink(.links, link) } }
                }
                Button { address = ""; linking = true } label: { Label("Add a link", systemImage: "plus") }.buttonStyle(.pill).howTo("Links and pictures for a take")
                    .popover(isPresented: $linking, arrowEdge: .bottom) { newLink }
                Button { choose() } label: { Label("Add a picture", systemImage: "plus") }.buttonStyle(.pill).howTo("Links and pictures for a take", "Pick pictures to show in this take. They stay where they are.")
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter { $0.isFileURL && Self.isPicture($0.path) }.map(\.path), web = urls.filter { WebLink.url($0.absoluteString) != nil }.map(\.absoluteString)
            guard !files.isEmpty || !web.isEmpty else { return false }
            add([.pictures: files, .links: web])
            return true
        }
    }

    private func picture(_ url: URL) -> some View {
        let there = FileManager.default.fileExists(atPath: url.path)
        return Button { NSWorkspace.shared.open(url) } label: { FilePicture(url: url).frame(width: 104, height: 78).clipShape(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous)) }
            .buttonStyle(.plain).disabled(!there).help(there ? url.lastPathComponent : "\(url.lastPathComponent) isn't where it was.").accessibilityLabel(url.lastPathComponent)
    }

    private var newLink: some View {
        let url = WebLink.url(Self.whole(address))
        return VStack(alignment: .leading, spacing: 10) {
            Text("Add a link").font(.headline)
            TextField("Web address", text: $address).frame(width: 280).onSubmit { if let url { put(url) } }
            HStack { Spacer(); Button("Cancel") { linking = false }; Button("Add") { if let url { put(url) } }.keyboardShortcut(.defaultAction).disabled(url == nil) }
        }
        .padding(16)
    }

    /// People leave out the https.
    static func whole(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.contains("://") || !t.contains(".") ? t : "https://" + t
    }

    private func put(_ url: URL) { linking = false; add([.links: [url.absoluteString]]) }
    private func add(_ new: [Idea.Link: [String]]) { let id = idea.id; Task { await content.change(id, .init(add: new)) } }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Pictures to show in this take. They stay where they are."
        if panel.runModal() == .OK { add([.pictures: panel.urls.map(\.path)]) }
    }

    private func unlink(_ kind: Idea.Link, _ id: String) -> some View {
        Button("Take It Off") { let i = idea.id; Task { await content.change(i, .init(remove: [kind: [id]])) } }
    }
}

/// The scripts it had before. Any of them can come back, and the one that is there is kept too.
struct OlderScripts: View {
    @ObservedObject var draft: IdeaDraft
    var brought: () -> Void = {}

    var body: some View {
        let old = draft.idea.olderScripts.filter { $0.text != draft.idea.script }
        if !old.isEmpty {
            PillMenu {
                Section("Bring one back. This one is kept too.") {
                    ForEach(Array(old.enumerated().reversed()), id: \.offset) { _, v in
                        Button("\(v.until.formatted(date: .abbreviated, time: .shortened)): \(JobRow.short(v.text, 44))") { Task { if await draft.bringBack(v) { brought() } } }
                    }
                }
            } face: { Text("Older versions") }
            .fixedSize().howTo("Older versions of a script")
        }
    }
}
