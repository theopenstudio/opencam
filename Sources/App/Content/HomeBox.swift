import AppKit
import Ideas
import Jobs
import SwiftUI

struct ContentSkillPicker: View {
    let skills: [Skill]
    @Binding var skill: Skill?
    var automatic = false

    var body: some View {
        PillMenu {
            if automatic {
                Button("Claude picks the skill") { skill = nil }
                Divider()
            }
            ForEach(skills, id: \.file) { s in Button(s.name) { skill = s } }
        } face: { Text(skill?.name ?? (automatic ? "Claude picks the skill" : "Choose a skill")).lineLimit(1) }
            .help("The skill to use for this job.")
    }
}

/// Where the person says what they want: the words, what Claude should work with, and the skill.
struct HomeBox: View {
    @ObservedObject var content: ContentModel
    @ObservedObject var library: TakeLibrary
    @Binding var ask: String
    let now: Date
    @Binding var attached: [Attachment]
    @State private var skill: Skill?
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("", text: $ask, prompt: Text("What should Claude make?").foregroundStyle(Kit.quiet), axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 18)).lineLimit(1...4).onSubmit(send).accessibilityLabel("What should Claude make?")
            if !attached.isEmpty {
                Flow(spacing: 6, line: 6) { ForEach(attached) { a in AttachedChip(attached: a) { attached.removeAll { $0.id == a.id } } } }
            }
            HStack(spacing: 8) {
                if !content.skills.isEmpty {
                    ContentSkillPicker(skills: content.skills, skill: $skill, automatic: true).fixedSize()
                }
                PillMenu { choices } face: { Image(systemName: "paperclip").font(.system(size: 11, weight: .semibold)); Text("Attach") }
                    .fixedSize().howTo("Attach a take, clip or file").accessibilityLabel("Attach")
                Spacer(minLength: 0)
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(hex: 0x1a5d86)).frame(width: 32, height: 32).background(.white.opacity(0.9), in: Circle())
                }
                .buttonStyle(.plain).disabled(words.isEmpty).opacity(words.isEmpty ? 0.5 : 1).help("Answers a question right here. Anything else starts a job.").accessibilityLabel("Start")
            }
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
        .frame(maxWidth: .infinity).glass()
        .overlay { if over { RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 2).allowsHitTesting(false) } }
        .onDrop(of: [HomeDrag.clip, TakesList.dragged, "public.file-url"], isTargeted: $over, perform: drop)
    }

    private var words: String { ask.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send() {
        guard !words.isEmpty, content.send(.init(sentence: words, skill: skill, attached: attached)) else { return }
        (ask, skill, attached) = ("", nil, [])
    }

    // MARK: What to attach

    @ViewBuilder private var choices: some View {
        let takes = library.recent(6), clips = content.library?.newest.prefix(5) ?? []
        if let last = takes.first { Button("Latest take: \(name(last))") { add(.init(last)) } }
        if takes.count > 1 { Section("Recent takes") { ForEach(takes.dropFirst()) { t in Button(name(t)) { add(.init(t)) } } } }
        if !clips.isEmpty { Section("New in the library") { ForEach(clips) { c in Button(c.title) { add(.init(c)) } } } }
        Divider()
        Button("Choose a File...", action: choose)
    }

    private func name(_ t: TakeItem) -> String { "\(t.title), \(Home.day(t.date, now: now))" }

    private func add(_ a: Attachment) { if !attached.contains(where: { $0.id == a.id }) { attached.append(a) } }

    private func choose() {
        let panel = NSOpenPanel()
        (panel.allowsMultipleSelection, panel.canChooseDirectories, panel.prompt) = (true, false, "Attach")
        panel.begin { if $0 == .OK { for url in panel.urls { add(file: url) } } }
    }

    private func add(file url: URL) {
        guard let a = Attachment(file: url, takes: library.takes) else { return content.problem = "Claude can work with files from here, not with a whole folder." }
        add(a)
    }

    private func drop(_ items: [NSItemProvider]) -> Bool {
        func text(_ item: NSItemProvider, _ type: String, _ use: @escaping @MainActor (String) -> Void) {
            _ = item.loadDataRepresentation(forTypeIdentifier: type) { data, _ in if let data { Task { @MainActor in use(String(decoding: data, as: UTF8.self)) } } }
        }
        for item in items {
            if item.hasItemConformingToTypeIdentifier(HomeDrag.clip) {
                text(item, HomeDrag.clip) { if let c = content.library?.clip($0) { add(.init(c)) } }
            } else if item.hasItemConformingToTypeIdentifier(TakesList.dragged) {
                text(item, TakesList.dragged) { add(file: URL(fileURLWithPath: $0)) }
            } else {
                _ = item.loadObject(ofClass: URL.self) { url, _ in if let url, url.isFileURL { Task { @MainActor in add(file: url) } } }
            }
        }
        return !items.isEmpty
    }
}

extension Attachment {
    init(_ t: TakeItem) { self.init(kind: .take(t.movie), title: t.title) }
    /// A take that Footage lists is still a take: a job may edit it.
    init(_ c: HomeClip) { self.init(kind: c.take.map(Kind.take) ?? .clip(c.id), title: c.title) }

    /// nil: a folder, or nothing there. A take's own recording is that take.
    init?(file url: URL, takes: [TakeItem]) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else { return nil }
        let real = url.resolvingSymlinksInPath().path
        if let take = takes.first(where: { $0.movie.resolvingSymlinksInPath().path == real }) { self.init(take) } else { self.init(kind: .file(url), title: url.lastPathComponent) }
    }
}

extension TakeLibrary {
    /// The newest takes of all projects. Parts of another take aren't takes of their own.
    func recent(_ most: Int) -> [TakeItem] { Array(Set(takes.map(\.project)).flatMap { shown(in: $0) }.sorted { ($0.date, $0.name) > ($1.date, $1.name) }.prefix(most)) }
}

private struct AttachedChip: View {
    let attached: Attachment, remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: attached.icon).font(.system(size: 10.5, weight: .medium)).accessibilityHidden(true)
            Text(attached.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220).fixedSize()
            Button(action: remove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18).contentShape(Circle()) }
                .buttonStyle(.plain).help("Takes it off. The file stays.").accessibilityLabel("Take off \(attached.title)")
        }
        .padding(.leading, 11).padding(.trailing, 5).frame(height: 26)
        .background(Kit.on, in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
    }
}

/// A clip that is dragged inside the app, by its id.
enum HomeDrag {
    static let clip = "local.recorder.clip"

    static func item(_ id: String) -> NSItemProvider {
        let item = NSItemProvider()
        item.registerDataRepresentation(forTypeIdentifier: clip, visibility: .ownProcess) { done in
            done(Data(id.utf8), nil)
            return nil
        }
        return item
    }
}

/// The last question, and its answer under the box.
struct AnswerCard: View {
    @ObservedObject var content: ContentModel
    let answer: QuickAnswer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(answer.question).font(.kit(.title)).lineLimit(2).help(answer.question)
                Spacer(minLength: 8)
                if content.starter != nil { Button("Make it a job") { content.makeAnswerAJob() }.buttonStyle(.pill).howTo("Ask a question on Home") }
                Button { content.closeAnswer() } label: { Image(systemName: "xmark") }.buttonStyle(.round).help(answer.isDone ? "Closes the answer." : "Stops looking.").accessibilityLabel("Close the answer")
            }
            if !answer.isDone {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking at your footage...").font(.kit(.body))
                }
            }
            if !answer.steps.isEmpty { Text(answer.steps.joined(separator: " \u{00B7} ")).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).truncationMode(.head).help(answer.steps.joined(separator: "\n")) }
            if !answer.words.isEmpty { MarkedWords(answer.words) }
            if let problem = answer.problem { Text(problem).font(.kit(.body)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            if !answer.shown.isEmpty, let feed = content.library { FoundClips(shown: answer.shown, clip: feed.clip, open: feed.open(_:at:)) }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: 720, alignment: .leading).readingGlass()
    }
}

/// Clips and takes that Claude found, as pictures. A click opens one at its moment.
struct FoundClips: View {
    let shown: [Job.Shown]
    let clip: (String) -> HomeClip?, open: (String, Double?) -> Void
    var width = 158.0
    @State private var all = false

    private struct Row: Identifiable {
        let id: Int, what: Job.Shown, clip: HomeClip
    }

    var body: some View {
        let rows = shown.enumerated().compactMap { n, s in clip(s.id).map { Row(id: n, what: s, clip: $0) } }, gone = shown.count - rows.count, most = 8
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 10, alignment: .topLeading)], alignment: .leading, spacing: 12) {
                ForEach(all ? rows : Array(rows.prefix(most))) { row in
                    let at = row.what.start.map { "at " + Home.time($0) }
                    Button { open(row.what.id, row.what.start) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Color.clear.aspectRatio(16 / 9, contentMode: .fit).overlay { GeometryReader { geo in Tile(file: row.clip.picture, width: geo.size.width, height: geo.size.height, top: at, bottom: row.clip.seconds.map(Home.time)) } }
                            Text(row.clip.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            if let note = row.what.note { Text(note).font(.system(size: 11.5)).foregroundStyle(.quiet).lineLimit(2).multilineTextAlignment(.leading) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).onDrag { HomeDrag.item(row.what.id) }
                    .help([row.clip.title, row.what.note].compactMap { $0 }.joined(separator: "\n")).accessibilityLabel([row.clip.title, at, row.what.note].compactMap { $0 }.joined(separator: ", "))
                }
            }
            if rows.count > most, !all { Button("Show all \(rows.count)") { all = true }.buttonStyle(.pill) }
            if gone > 0 { Text(gone == 1 ? "1 more couldn't be found." : "\(gone) more couldn't be found.").font(.kit(.small)).foregroundStyle(.quiet) }
        }
    }
}
