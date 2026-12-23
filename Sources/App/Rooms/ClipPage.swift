import Interop
import SwiftUI

/// One clip: it plays, with everything known about it. Click a line of what was said to jump to it.
struct ClipPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryModel
    @ObservedObject var player: LibraryPlayer
    let clip: LibraryClip

    var body: some View {
        VStack(alignment: .leading, spacing: Kit.Space.m) {
            top
            LibraryNotes(library: library)
            HStack(alignment: .top, spacing: Kit.Space.l) {
                VStack(spacing: 10) {
                    picture
                    LibraryTransport(player: player)
                    SaidPanel(library: library, player: player, clip: clip).frame(maxWidth: .infinity, alignment: .leading).frame(height: 190).padding(.top, 6)
                }
                .frame(minWidth: 240)
                ScrollView { ClipDetails(library: library, clip: clip).id(clip.id) }
                    .scrollIndicators(.never).frame(minWidth: 200, maxWidth: 290)
            }
        }
    }

    private var top: some View {
        HStack(spacing: 8) {
            Button { library.closeClip() } label: { Image(systemName: "chevron.left") }.buttonStyle(.round).help("Back to your footage. Or press Esc.").accessibilityLabel("Back")
            Button { library.step(-1) } label: { Image(systemName: "arrow.left") }.buttonStyle(.round).help("The clip before. Or press the left arrow.").accessibilityLabel("Clip before")
            Button { library.step(1) } label: { Image(systemName: "arrow.right") }.buttonStyle(.round).help("The next clip. Or press the right arrow.").accessibilityLabel("Next clip")
            if library.busy != nil { ProgressView().controlSize(.small) }
            Spacer(minLength: 8)
            if let take = library.take(clip) { Button("Open in Cutting Room") { model.openEditor(take) }.buttonStyle(.pill(on: true)).howTo("Open a take") }
            if clip.isMade, let job = MadeClips.asset(clip.id)?.job { Button("Open Its Job") { model.openJob(job) }.buttonStyle(.pill) }
            PillMenu { ClipMenu(library: library, clips: [clip]) } face: { Text("Change") }.fixedSize().howTo("Edit a clip").disabled(library.busy != nil)
        }
    }

    private var picture: some View {
        ZStack {
            Color.black
            if player.loading {
                ProgressView().controlSize(.large)
            } else if player.file != nil {
                PlayerView(player: player.player)
            } else {
                Thumb(url: clip.picture, size: 1200, fill: false).opacity(0.5)
                Text(player.problem ?? clip.drive.map { "Plug in \($0) to play this clip. It has no preview on this Mac yet." } ?? "This clip can't be played.")
                    .font(.kit(.row)).multilineTextAlignment(.center).padding(14)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: Kit.Corner.tile)).padding(20)
            }
        }
        .overlay(alignment: .topLeading) { if player.file != nil, player.file == clip.preview, clip.file != clip.preview { CornerPill("Preview on this Mac").padding(10) } }
        .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous))
        .contentShape(Rectangle()).onTapGesture { player.toggle() }
        .accessibilityLabel("The clip's picture")
    }
}

/// Words about the clip. Changes are saved with Return, or when you click elsewhere.
private struct ClipDetails: View {
    @ObservedObject var library: LibraryModel
    let clip: LibraryClip
    @State private var title = ""
    @State private var summary = ""
    @State private var tag = ""
    @FocusState private var at: Field?
    private enum Field { case title, summary }

    private var canEdit: Bool { library.hasFootage && !library.isOld && library.trouble == nil && !clip.isMade }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if canEdit { editing } else { Text(clip.label).font(.system(size: 18, weight: .semibold)).textSelection(.enabled) }
            if !clip.topics.isEmpty { group("About") { Text(clip.topics.joined(separator: ", ")).font(.kit(.body)) } }
            if !clip.people.isEmpty || !clip.places.isEmpty { group("Who and where") { Text((clip.people + clip.places).joined(separator: ", ")).font(.kit(.body)) } }
            if clip.isMade, let asked = clip.summary { group("Made by AI from") { Text(asked).font(.kit(.body)).textSelection(.enabled) } }
            if library.hasFootage || clip.isMade { group("Used in") { Text(clip.usedIn.isEmpty ? "Not used yet" : clip.usedIn.joined(separator: ", ")).font(.kit(.body)) } }
            group("File") { Text(facts).font(.kit(.small)).foregroundStyle(.quiet).textSelection(.enabled) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { (title, summary) = (clip.title ?? "", clip.summary ?? "") }
        .onChange(of: library.wantsTitle, initial: true) { takeCursor() }
        .onChange(of: at) { was, _ in if was != nil { save() } }
        .onChange(of: clip) { old, new in
            // What you are typing is never replaced.
            if at != .title, old.title != new.title { title = new.title ?? "" }
            if at != .summary, old.summary != new.summary { summary = new.summary ?? "" }
        }
        .onDisappear { if at != nil { save() } }
    }

    @ViewBuilder private var editing: some View {
        VStack(alignment: .leading, spacing: 6) {
            KitLabel("Title")
            TextField("", text: $title, prompt: Text(clip.label).foregroundColor(Kit.quiet), axis: .vertical)
                .font(.system(size: 16, weight: .semibold)).lineLimit(1...4).typingBox(at == .title)
                .focused($at, equals: .title).onSubmit { at = nil }.accessibilityLabel("Title").howTo("Edit a clip")
        }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                KitLabel("Description")
                Spacer(minLength: 0)
                if library.writing.contains(clip.id) {
                    ProgressView().controlSize(.small).accessibilityLabel("Claude is describing this clip")
                } else {
                    Button { at = nil; Task { await library.describe([clip.id]) } } label: { Image(systemName: "arrow.clockwise") }
                        .howTo("Describe a clip again").accessibilityLabel("Describe again")
                }
                AISettingsButton.gear(.footage)
            }
            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.quiet)
            TextField("", text: $summary, prompt: Text("Add a description").foregroundColor(Kit.quiet), axis: .vertical)
                .font(.kit(.body)).lineLimit(3...14).typingBox(at == .summary)
                .focused($at, equals: .summary).onSubmit { at = nil }.accessibilityLabel("Description").howTo("Edit a clip")
        }
        Flow(spacing: 6, line: 6) {
            PillMenu {
                ForEach(LibraryModel.statuses, id: \.0) { s in Button(s.1) { edit(ClipEdit(status: s.0)) } }
                Button("Not Sorted") { edit(ClipEdit(status: "")) }
            } face: { Text(clip.status.map(LibraryModel.statusName) ?? "Not sorted") }
            if !library.ideas.isEmpty || clip.idea != nil {
                PillMenu {
                    ForEach(library.ideas) { i in Button(i.title) { edit(ClipEdit(idea: i.slug)) } }
                    Divider()
                    Button("No Idea") { edit(ClipEdit(idea: "")) }
                } face: { Text(clip.idea.map { id in library.ideas.first { $0.slug == id }?.title ?? id } ?? "No idea") }
            }
        }
        group("Sections") {
            ForEach(clip.sections, id: \.self) { s in
                chip(s) {
                    var e = ClipEdit()
                    e.removeSections = [s]
                    edit(e)
                }
            }
            PillMenu(arrow: false) {
                ForEach(library.list.sections.filter { !clip.sections.contains($0) }, id: \.self) { s in
                    Button(s) {
                        var e = ClipEdit()
                        e.addSections = [s]
                        edit(e)
                    }
                }
            } face: { Image(systemName: "plus") }
            .accessibilityLabel("Add a section")
        }
        group("Tags") {
            ForEach(clip.tags, id: \.self) { t in
                chip(t) {
                    var e = ClipEdit()
                    e.removeTags = [t]
                    edit(e)
                }
            }
            TextField("", text: $tag, prompt: Text("Add a tag").foregroundColor(Kit.quiet)).textFieldStyle(.plain).font(.kit(.small))
                .padding(.horizontal, 12).frame(width: 100, height: 28)
                .background(Kit.fill, in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
                .onSubmit {
                    var e = ClipEdit()
                    e.addTags = [tag.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }
                    tag = ""
                    edit(e)
                }
        }
    }

    private func takeCursor() {
        guard library.wantsTitle, canEdit else { return }
        library.wantsTitle = false
        Task { at = .title }
    }

    private func save() {
        var e = ClipEdit()
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines), s = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != clip.title ?? "" { e.title = t }
        if s != clip.summary ?? "" { e.summary = s }
        if canEdit, !e.isEmpty { edit(e) }
    }

    private func edit(_ e: ClipEdit) { Task { await library.edit([clip.id], e) } }

    private var facts: String {
        let place: String
        switch clip.place {
        case "inbox": place = "On this Mac, waiting to be filed"
        case "recorder": place = "A take, on this Mac"
        case "mac": place = "On this Mac"
        case LibraryClip.made: place = "In its job's folder, on this Mac"
        default: place = (clip.drive ?? "Its drive") + (clip.file == nil ? ", not plugged in" : "")
        }
        return [clip.name, clip.filmed.map { $0.formatted(date: .abbreviated, time: .shortened) }, clip.camera, clip.size > 0 ? sizeText(clip.size) : nil, place]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func group(_ name: String, @ViewBuilder _ inside: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            KitLabel(name)
            Flow(spacing: 6, line: 6) { inside() }
        }
    }

    private func chip(_ text: String, _ remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 5) { Text(text); Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
        }
        .buttonStyle(.pill).help("Click to take it off").accessibilityLabel("Take off \(text)")
    }
}

private extension View {
    /// A box that looks like one to type in, brighter while you do.
    func typingBox(_ on: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return textFieldStyle(.plain).padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.2), in: shape).overlay(shape.strokeBorder(on ? Color.white.opacity(0.6) : Kit.line).allowsHitTesting(false))
    }
}

/// What was said. The line that is playing is marked, and a click on one jumps there.
private struct SaidPanel: View {
    @ObservedObject var library: LibraryModel
    @ObservedObject var player: LibraryPlayer
    let clip: LibraryClip
    @State private var fixing: Int?
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        let lines = library.said[clip.id] ?? []
        VStack(alignment: .leading, spacing: 8) {
            KitLabel("What was said")
            if lines.isEmpty {
                Text(nothing).font(.kit(.body)).foregroundStyle(.quiet)
                Spacer(minLength: 0)
            } else {
                let now = lines.lastIndex { $0.start <= player.time + 0.05 }
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in row(i, line, on: i == now).id(i) }
                        }
                        .padding(.bottom, 20)
                    }
                    .scrollIndicators(.never)
                    .onChange(of: now) { _, i in if let i, fixing == nil { withAnimation(Kit.move) { scroll.scrollTo(i, anchor: .center) } } }
                    .onAppear { if let t = library.start, let i = lines.lastIndex(where: { $0.start <= t + 0.05 }) { scroll.scrollTo(i, anchor: .center) } }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: clip.id) { fixing = nil }
    }

    private var nothing: String {
        if clip.speech == false { return "Nobody talks in this clip." }
        if library.state == .alone { return "Open the take to make its transcript." }
        return "No transcript yet. Footage makes one by itself, unless that is off in Settings, AI, Footage."
    }

    private func row(_ i: Int, _ line: SaidLine, on: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(clockText(line.start)).font(.system(size: 11)).monospacedDigit().foregroundStyle(.quiet)
            if fixing == i {
                TextField("", text: $words, axis: .vertical).textFieldStyle(.plain).font(.kit(.body)).focused($typing)
                    .onSubmit { done(i) }.onExitCommand { fixing = nil }.onChange(of: typing) { _, now in if !now { done(i) } }
            } else {
                Text(line.text.trimmingCharacters(in: .whitespaces)).font(.kit(.body)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(on ? Kit.on : .clear, in: RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { if fixing != i { player.seek(line.start) } }
        .contextMenu { if library.hasFootage, !library.isOld { Button("Correct This Line") { fix(i, line) } } }
        .howTo("Play a clip", "Click to jump there. Right-click to correct it.")
        .accessibilityAddTraits(.isButton)
    }

    private func fix(_ i: Int, _ line: SaidLine) {
        player.pause()
        words = line.text.trimmingCharacters(in: .whitespaces)
        fixing = i
        typing = true
    }

    private func done(_ i: Int) {
        guard fixing == i else { return }
        fixing = nil
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lines = library.said[clip.id], lines.indices.contains(i), text != lines[i].text.trimmingCharacters(in: .whitespaces) else { return }
        Task { await library.correct(clip.id, line: i, to: text) }
    }
}
