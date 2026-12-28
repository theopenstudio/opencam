import Ideas
import SwiftUI

/// The person's ideas, from their own files.
struct IdeasView: View {
    @ObservedObject var content: ContentModel
    @ObservedObject var library: TakeLibrary
    let actions: ContentActions
    var now: Date?
    @State private var search = ""
    @State private var stage = Idea.Stage.idea
    @State private var naming = false
    @State private var newTitle = ""
    @Environment(\.fit) private var fit

    static func found(_ all: [Idea], _ stage: Idea.Stage, _ search: String) -> [Idea] {
        let words = search.split(separator: " ")
        return all.filter { i in i.stage == stage && words.allSatisfy { w in [i.title, i.thought, i.script, i.source ?? ""].contains { $0.localizedCaseInsensitiveContains(w) } } }
    }

    private var draft: IdeaDraft? { content.draft }
    private var shown: [Idea] { Self.found(content.ideas, stage, search) }

    var body: some View {
        VStack(alignment: .leading, spacing: Kit.gap) {
            RoomHead(line: "In your idea folders, as plain files", title: "Ideas") {
                HStack(spacing: 10) {
                    SearchField(prompt: "Search your ideas", text: $search)
                    Button("New idea") { newTitle = ""; naming = true }.buttonStyle(.mainPill).howTo("Write down an idea")
                        .popover(isPresented: $naming, arrowEdge: .bottom) { newIdea }
                }
                .padding(.top, 12)
                HStack(spacing: 7) {
                    ForEach(content.stages(), id: \.self) { s in
                        let on = content.cards == nil && stage == s
                        Button { showStage(s) } label: { HStack(spacing: 7) { Text(s == .idea ? "Ideas" : s.name); CountPill(Self.found(content.ideas, s, search).count) } }
                            .buttonStyle(.pill(on: on)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                    let on = content.cards != nil
                    Button { showCards() } label: { HStack(spacing: 7) { Text("To record"); CountPill(ToRecord.batches(content.ideas, search: search).reduce(0) { $0 + $1.cards.count }) } }
                        .buttonStyle(.pill(on: on)).accessibilityAddTraits(on ? .isSelected : []).howTo("Takes to record")
                }
                .padding(.top, 12)
            }
            ContentProblem(content: content)
            if content.cards != nil {
                if let draft {
                    CardPage(content: content, library: library, draft: draft, actions: actions, now: now ?? Date()) { select(nil) }.id(ObjectIdentifier(draft))
                } else { ToRecordView(content: content, library: library, actions: actions, search: search, now: now ?? Date()) { select($0) } }
            } else { GeometryReader { geo in
                HStack(alignment: .top, spacing: Kit.gap) {
                    list.frame(width: min(430, geo.size.width * 0.38))
                    if let draft { IdeaPage(content: content, library: library, draft: draft, actions: actions, now: now ?? Date()).id(ObjectIdentifier(draft)) } else { Color.clear }
                }
            } }
        }
        .onAppear {
            content.follow()
            if draft?.change == nil { content.draft = nil }
            arrive()
        }
        .onDisappear { if let draft { Task { await draft.save() } } }
        .onChange(of: content.open) { _, _ in arrive() }
        .onChange(of: content.ideas) { _, _ in arrive() }
        .onChange(of: content.cards) { _, now in if now?.run != nil { search = "" } }
        // What is looked for is among the cards.
        .onChange(of: search) { _, _ in if content.cards != nil, draft != nil { select(nil) } }
        .onChange(of: stage) { _, _ in if content.cards == nil, draft?.idea.stage != stage { select(shown.first) } }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 7) {
                ForEach(shown) { idea in
                    let on = isOpen(idea), edit = { content.editing = true; content.open = idea.id }
                    Button { select(idea) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(idea.title).font(.system(size: 14.5, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                            Text(idea.about(now ?? Date())).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1)
                        }
                        .padding(.leading, 15).padding(.trailing, 40).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                        .readingGlass(16, on: on).contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    .overlay(alignment: .trailing) { IdeaDots(content: content, idea: idea, actions: actions, edit: edit).padding(.trailing, 8) }
                    .contextMenu { IdeaMenu(content: content, idea: idea, actions: actions, edit: edit) }
                }
                if shown.isEmpty, content.isRead, !content.gone.contains(stage) {
                    Text(search.isEmpty ? "Nothing here yet." : "No idea has those words.").font(.kit(.body)).padding(.horizontal, 15).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).readingGlass(16)
                }
            }
        }
        .scrollIndicators(.never)
    }

    private var newIdea: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New idea").font(.headline)
            TextField("What is it about?", text: $newTitle).frame(width: 280).onSubmit(add)
            HStack { Spacer(); Button("Cancel") { naming = false }; Button("Add", action: add).keyboardShortcut(.defaultAction).disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty) }
        }
        .padding(16)
    }

    private func add() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        naming = false
        search = ""
        Task { if let new = await content.add(title: title) { select(new) } }
    }

    // MARK: Ideas, or takes to record

    private func showStage(_ s: Idea.Stage) {
        guard content.cards != nil else { return stage = s }
        leave { content.cards = nil; stage = s; show(shown.first) }
    }

    private func showCards() { leave { content.cards = .init(); show(nil) } }

    /// Words that can't be saved keep their page.
    private func leave(_ then: @escaping () -> Void) {
        guard let draft, draft.change != nil else { return then() }
        Task { if await draft.save() { then() } }
    }

    // MARK: The one that is open

    /// By its file: an old idea gets its id with the first save.
    private func isOpen(_ idea: Idea) -> Bool { draft.map { $0.idea.file == idea.file } ?? false }

    /// Another idea opens once the words of this one are saved. If they can't be, this one stays, and says why.
    private func select(_ idea: Idea?) {
        if let idea, isOpen(idea) { return }
        guard let draft, draft.change != nil else { return show(idea) }
        Task {
            while draft.change != nil {
                guard await draft.save() else {
                    content.open = draft.idea.id
                    return stage = draft.idea.stage
                }
            }
            show(idea)
        }
    }

    private func show(_ idea: Idea?) {
        content.draft = idea.flatMap { i in content.store.map { IdeaDraft(i, store: $0) } }
        content.open = idea?.id
        if let idea { stage = idea.stage }
    }

    /// What was asked for from Home, or the first one. Words that aren't saved are never swapped for the file's.
    private func arrive() {
        if let open = content.open, let idea = content.ideas.first(where: { $0.id == open }), !isOpen(idea), draft?.idea.id != open {
            // An idea like any other isn't on the page of takes to record.
            if content.cards != nil, idea.plan == nil { content.cards = nil }
            return select(idea)
        }
        guard let draft else { return content.cards == nil ? select(shown.first) : () }
        if let now = content.ideas.first(where: { $0.id == draft.idea.id || $0.file == draft.idea.file }) {
            draft.follow(now)
            if now.stage != stage, content.open == now.id { stage = now.stage }
            // Its folder is back.
            if draft.problem != nil { Task { await draft.save() } }
        } else if content.isRead, draft.change == nil { select(content.cards == nil ? shown.first : nil) }
    }
}

/// One idea: its words, its stage, and what belongs to it.
private struct IdeaPage: View {
    @ObservedObject var content: ContentModel
    @ObservedObject var library: TakeLibrary
    @ObservedObject var draft: IdeaDraft
    let actions: ContentActions, now: Date
    @Environment(\.fit) private var fit
    @FocusState private var inTitle: Bool

    private var idea: Idea { draft.idea }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text("Added \(idea.addedBy.map { "by \($0), " } ?? "")\(Home.day(idea.added, now: now))").font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([idea.file]) }.buttonStyle(.pill)
                        Button("Delete") { IdeaMenu.delete(idea, content, actions) }.buttonStyle(.pill).howTo("Edit or delete an idea", "Moves this idea to the Trash, with everything in its folder. You can put it back.")
                    }
                    IdeaTrouble(content: content, draft: draft)
                    TextField("Title", text: $draft.title, axis: .vertical).textFieldStyle(.plain).font(.system(size: 36 * max(fit, 0.7), weight: .light)).tracking(-0.7).padding(.top, 12).focused($inTitle)
                    stages.padding(.top, 12)
                    Words(text: $draft.thought, prompt: "Write down the thought.").padding(.top, 14)
                    if let source = idea.source { from(source).padding(.top, 12) }
                    script.padding(.top, 22)
                    linked
                }
                .padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            HStack(spacing: 8) {
                if !idea.hasScript { Button("Write a script") { go(actions.write) }.buttonStyle(.mainPill).howTo("Script from an idea") }
                if idea.hasScript { Button("Record it") { go(actions.record) }.buttonStyle(.mainPill).howTo("Record an idea") } else { Button("Record it") { go(actions.record) }.buttonStyle(.pill).howTo("Record an idea") }
                if content.starter != nil { Button("Start an edit") { go { if content.start(.init(sentence: "Make a video from my idea: \($0.title)", idea: $0)) { actions.say(Home.started) } } }.buttonStyle(.pill).howTo("Start a job from Home") }
            }
            .padding(.horizontal, 28).padding(.vertical, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .readingGlass()
        .onAppear(perform: startEditing)
        .onChange(of: content.editing) { _, _ in startEditing() }
        .modifier(IdeaAutosave(draft: draft))
    }

    /// Edit was chosen for this one. Another idea can still be open for a moment.
    private func startEditing() {
        guard content.editing, content.open == idea.id else { return }
        content.editing = false
        // The field has to be in the window first.
        Task { inTitle = true }
    }

    /// Nothing starts from words that aren't saved.
    private func go(_ body: @escaping (Idea) -> Void) { Task { if await draft.save() { body(draft.idea) } } }

    private var stages: some View {
        HStack(spacing: 6) {
            ForEach(content.stages(), id: \.self) { s in
                Button(s.name) { move(to: s) }.buttonStyle(.pill(on: idea.stage == s)).accessibilityAddTraits(idea.stage == s ? .isSelected : [])
                    .help(idea.stage == s ? "It's in this stage." : "Moves its file to the folder for \(s.name).")
            }
        }
    }

    private func move(to stage: Idea.Stage) {
        guard stage != idea.stage else { return }
        go { idea in Task { if let new = await content.change(idea.id, .init(stage: stage)) { draft.follow(new); content.open = new.id } } }
    }

    @ViewBuilder private func from(_ source: String) -> some View {
        if let url = WebLink.url(source) { Button("From \(WebLink.label(url))") { NSWorkspace.shared.open(url) }.buttonStyle(.pill).help(source) } else {
            Text("From: \(source)").font(.kit(.small)).foregroundStyle(.quiet).textSelection(.enabled)
        }
    }

    private var script: some View {
        VStack(alignment: .leading, spacing: 6) {
            Flow(spacing: 8, line: 6) { PartTitle(text: "Script"); OlderScripts(draft: draft) }
            if idea.scriptFiles.isEmpty || !idea.script.isEmpty { Words(text: $draft.script, prompt: "None yet. Write it here, or have three versions written from this idea.") }
            if !idea.scriptFiles.isEmpty, let folder = idea.folder {
                Flow(spacing: 8, line: 8) {
                    ForEach(idea.scriptFiles, id: \.self) { f in Button((f as NSString).lastPathComponent) { NSWorkspace.shared.open(folder.appendingPathComponent(f)) }.buttonStyle(.pill).help("Opens this script's file.") }
                }
            }
        }
    }

    @ViewBuilder private var linked: some View {
        let clips = (idea.linked[.clips] ?? []).map { ($0, content.library?.clip($0)) }, takes = (idea.linked[.takes] ?? []).map { name in (name, library.takes.first { $0.name == name }) }, links = (idea.linked[.links] ?? []).compactMap(WebLink.url)
        let counts = [(clips.count, "clip"), (takes.count, "take"), (links.count, "link")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        if !counts.isEmpty {
            PartTitle(text: "Linked", count: counts.joined(separator: ", ")).padding(.top, 18).padding(.bottom, 8)
            Flow(spacing: 10, line: 10) {
                ForEach(clips, id: \.0) { id, clip in
                    Button { content.library?.open(id) } label: { Tile(file: clip?.picture, width: 150, height: 84, bottom: clip?.seconds.map(Home.time)) }
                        .buttonStyle(.plain).disabled(clip == nil).help(clip?.title ?? "This clip isn't in the library now, or its drive isn't connected.").contextMenu { unlink(.clips, id) }
                }
                ForEach(takes, id: \.0) { name, take in
                    let tall = (take?.height ?? 0) > (take?.width ?? 1)
                    Button { take.map(actions.openTake) } label: { Tile(picture: take.flatMap { library.pictures[$0.id] }, width: tall ? 60 : 150, height: 84, bottom: tall ? nil : take.map { Home.time($0.length) }) }
                        .buttonStyle(.plain).disabled(take == nil).help(take?.title ?? "This take isn't in your recordings now.").contextMenu { unlink(.takes, name) }
                }
                ForEach(links, id: \.self) { url in Button(WebLink.label(url)) { NSWorkspace.shared.open(url) }.buttonStyle(.pill).help(url.absoluteString).contextMenu { unlink(.links, url.absoluteString) } }
            }
        }
    }

    private func unlink(_ kind: Idea.Link, _ id: String) -> some View {
        Button("Unlink") { let i = idea.id; Task { await content.change(i, .init(remove: [kind: [id]])) } }
    }
}

/// Saves a moment after the last letter.
struct IdeaAutosave: ViewModifier {
    @ObservedObject var draft: IdeaDraft

    func body(content: Content) -> some View {
        content.task(id: [draft.title, draft.thought, draft.script]) {
            guard draft.change != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await draft.save() }
        }
    }
}

/// Why the words of an idea aren't saved, and what to do about it.
struct IdeaTrouble: View {
    let content: ContentModel
    @ObservedObject var draft: IdeaDraft

    @ViewBuilder var body: some View {
        if draft.isConflict {
            VStack(alignment: .leading, spacing: 8) {
                Text("This idea's file was changed by something else while you were writing.").font(.kit(.body))
                HStack(spacing: 8) {
                    Button("Keep mine") { Task { await draft.settle(keepMine: true) } }.help("Saves your words over the ones in the file.")
                    Button("Use the file's") { Task { await draft.settle(keepMine: false) } }.help("Takes the words in the file. Yours are gone.")
                }
                .buttonStyle(.pill)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).plate().padding(.top, 12)
        } else if let problem = draft.problem {
            VStack(alignment: .leading, spacing: 8) {
                Label(problem, systemImage: "exclamationmark.circle.fill").font(.kit(.body))
                if draft.change != nil {
                    Text("What you wrote here isn't saved yet. It stays here until it is.").font(.kit(.small)).foregroundStyle(.quiet)
                    HStack(spacing: 8) {
                        Button("Try again") { Task { await draft.save(); await content.read() } }.help("Saves your words now.")
                        Button("Drop my changes") { draft.drop() }.help("Goes back to what was last saved. What you wrote since is gone.")
                    }
                    .buttonStyle(.pill)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).plate().padding(.top, 12)
        }
    }
}

/// Text to write in, as tall as what is in it.
struct Words: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Kit.quiet), axis: .vertical).textFieldStyle(.plain).font(.system(size: 15.5)).lineSpacing(5).frame(maxWidth: 620, alignment: .leading)
            .accessibilityLabel(prompt)
    }
}
