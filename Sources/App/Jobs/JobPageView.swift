import AVFoundation
import Jobs
import SwiftUI

/// One job: what it made, every step, the files and the cost. Made from the mockup, see docs/features/jobs.md.
struct JobPageView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter
    @ObservedObject var library: TakeLibrary
    @ObservedObject var page: JobPage
    @Environment(\.fit) private var fit
    @State private var change = ""
    @State private var playing = false

    private var job: Job { page.job }
    private var title: String { JobRow.title(job, page.onTake) }
    /// What it made is on the take, and no file.
    private var onTake: Bool { job.results.isEmpty && (job.isOnTake || page.laid > 0) }

    var body: some View {
        VStack(spacing: Kit.gap) {
            bar
            GeometryReader { geo in
                let wide = geo.size.width > 900
                if job.activity != nil {
                    HStack(spacing: Kit.gap) {
                        log
                        side.frame(width: min(420, geo.size.width * 0.45))
                    }
                } else if wide {
                    HStack(spacing: Kit.gap) {
                        result(geo.size.height).frame(width: min(340, geo.size.width * 0.3))
                        log
                        side.frame(width: min(322, geo.size.width * 0.28))
                    }
                } else {
                    // Two columns: the video and the facts under each other.
                    HStack(spacing: Kit.gap) {
                        ScrollView { VStack(spacing: Kit.gap) { result(geo.size.height * 0.8, fills: false); side(scrolls: false) } }.frame(width: geo.size.width * 0.42)
                        log
                    }
                }
            }
        }
        .onReceive(page.player.publisher(for: \.timeControlStatus).receive(on: RunLoop.main)) { playing = $0 != .paused }
        .onDisappear { page.player.pause() }
    }

    // MARK: The bar

    private var bar: some View {
        HStack(spacing: 10) {
            Button { jobs.close() } label: { Image(systemName: "chevron.left") }.buttonStyle(.round).help("Back to all jobs, or Esc").accessibilityLabel("Back to all jobs")
            Text(title).font(.kit(.title)).lineLimit(1).help(job.sentence)
            if job.isFromOverlays || job.overlays?.codexModel != nil {
                Text(job.overlays?.codexModel == nil ? "Claude" : "ChatGPT").font(.caption)
            }
            AISettingsButton.gear(.connections)
            StatePill(state: job.state)
            Spacer(minLength: 8)
            TimelineView(.periodic(from: .now, by: job.state == .working ? 1 : 3600)) { t in
                Text(JobRow.time(job.seconds(t.date), exact: true) + (job.costKnown ? ", " + JobRow.money(job.money.total) : "")).font(.kit(.small)).monospacedDigit().foregroundStyle(.quiet).lineLimit(1).fixedSize()
            }
            if fit > 0.8 { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([page.found.folder]) }.buttonStyle(.pill) }
            if job.state == .toReview { Button("Looks good") { jobs.approve(job.id) }.buttonStyle(.pill).help(onTake ? "Keeps the overlays on your take, and moves this from To review to Done." : "Moves it from To review to Done.") }
            if job.canContinue { Button("Continue") { jobs.carryOn(job.id) }.buttonStyle(.mainPill).help("Goes on where it was.") }
            if job.hasTakesToRecord { Button("See takes to record") { model.openCards(job.id) }.buttonStyle(.mainPill).howTo("Takes to record", "Shows their cards, in Ideas.") }
            // When it laid things on the take, the button is beside the picture of it.
            if !(job.results.isEmpty && page.laid > 0), let take = model.take(of: job) {
                let open = Button(fit > 0.8 ? "Open in Cutting room" : "Open take") { model.openEditor(take) }
                // The takes to record are what it made.
                if job.hasTakesToRecord { open.buttonStyle(.pill) } else { open.buttonStyle(.mainPill) }
            }
            if job.canStop { StopButton(job: job) { jobs.stop(job.id) } }
            Menu { JobMenu(model: model, jobs: jobs, found: page.found) } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.round).menuIndicator(.hidden).fixedSize().accessibilityLabel("More for this job")
        }
        .focusable(false)
        .padding(.horizontal, 10).padding(.vertical, 10).glass()
    }

    // MARK: What it made

    private func result(_ height: Double, fills: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                if page.video != nil || page.playsTake { PlayerView(player: page.player) } else { still }
                if let s = page.length { CornerPill(clockText(s)).padding(8) }
            }
            .modifier(Screen(shape: page.playsTake ? page.shape : nil, height: max(160, min(560, height - 150))))
            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous))
            HStack(spacing: 7) {
                if page.video != nil || page.playsTake {
                    Button { play() } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 13)).foregroundStyle(Color(hex: 0x112233)).frame(width: 36, height: 36).background(.white.opacity(0.92), in: Circle())
                    }
                    .buttonStyle(.plain).focusable(false).accessibilityLabel(playing ? "Pause" : "Play")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(job.results.reversed(), id: \.version) { r in
                            Button("Version \(r.version)") { Task { await page.show(r.version) } }.buttonStyle(.pill(on: page.version == r.version))
                        }
                    }
                    .padding(1)
                }
            }
            if job.results.isEmpty, page.laid > 0 {
                Text(page.onTake.map { "\($0.words) on your take now" } ?? JobRow.laid(page.laid)).font(.kit(.title)).fixedSize(horizontal: false, vertical: true)
                Text(job.state.isOver ? "This is your take with them on it. Each one can be moved, changed or deleted in the Cutting room." : "Each one can be moved, changed or deleted in the Cutting room.").font(.system(size: 12.5)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                if let take = model.take(of: job) { Button("Open in Cutting room") { model.openEditor(take) }.buttonStyle(.mainPill) }
            }
            if let r = job.results.first(where: { $0.version == page.version }) {
                if let note = r.note { Text("Version \(r.version) came from your note: \u{201C}\(note)\u{201D}").font(.system(size: 12.5)).foregroundStyle(.quiet).lineLimit(5).textSelection(.enabled) }
                if let place = page.place { Button("Show this version in Finder") { NSWorkspace.shared.activateFileViewerSelecting([place]) }.buttonStyle(.pill).controlSize(.small) }
            }
            if fills { Spacer(minLength: 0) }
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .top).readingGlass()
    }

    /// A wide film as wide as there is room, without black above and below.
    private struct Screen: ViewModifier {
        let shape: Double?, height: Double
        func body(content: Content) -> some View {
            if let shape { content.aspectRatio(shape, contentMode: .fit).frame(maxWidth: height * shape).frame(maxWidth: .infinity) } else { content.frame(maxWidth: .infinity).frame(height: height) }
        }
    }

    /// Nothing to play yet: the take it works from.
    private var still: some View {
        ZStack {
            Color.black.opacity(0.35).overlay { if let take = model.take(of: job), let picture = library.pictures[take.id] { Image(nsImage: picture).resizable().scaledToFill().opacity(0.35) } }
            Text(page.cantShow ? "Your take can't be shown here. Open it in the Cutting room to see why." : JobRow.empty(job, laid: page.laid)).font(.kit(.body)).multilineTextAlignment(.center).padding(20)
        }
        .clipped()
    }

    private func play() { if playing { page.player.pause() } else { Task { await page.play() } } }

    // MARK: The log

    private var log: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Steps").font(.kit(.title)).accessibilityAddTraits(.isHeader)
                if !page.steps.isEmpty { Text(page.steps.count == 1 ? "1 step" : "\(page.steps.count) steps").font(.kit(.body)).foregroundStyle(.quiet) }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    RelatedLogs(jobs: jobs, selected: job)
                    ForEach(Array(page.steps.enumerated()), id: \.element.step) { n, step in
                        StepRow(step: step, folder: page.found.folder, live: step.open == true && job.state == .working, isLast: n == page.steps.count - 1, isOpen: page.opened.contains(step.step)) { page.opened.formSymmetricDifference([step.step]) }
                    }
                }
                .padding(.trailing, 6)
            }
            .defaultScrollAnchor(job.state == .working ? .bottom : .top)
            if let q = job.question, job.state == .needsYou {
                VStack(alignment: .leading, spacing: 9) {
                    Text(q.text).font(.system(size: 13.5, weight: .medium)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    AnswerButtons(jobs: jobs, id: job.id, question: q)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Kit.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Kit.amber.opacity(0.6)).allowsHitTesting(false))
            } else if job.activity != nil {
                Text(job.created.formatted(date: .abbreviated, time: .standard)).font(.kit(.small)).foregroundStyle(.quiet)
            } else if job.state.isOver { if job.outside { Text("This job ran in a session of your own. Ask for changes there.").font(.kit(.small)).foregroundStyle(.quiet) } else { say } } else {
                Text(JobRow.now(job)).font(.kit(.body)).foregroundStyle(.quiet).lineLimit(2)
            }
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).readingGlass()
    }

    private var say: some View {
        let next = (job.results.last?.version ?? 0) + 1, empty = change.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            if let why = job.doing, job.state == .failed || job.state == .stopped { Text(why).font(.kit(.body)).foregroundStyle(job.state == .failed ? Kit.amber : Kit.quiet).textSelection(.enabled) }
            HStack(spacing: 10) {
                TextField("", text: $change, prompt: Text(onTake ? "Say what to change. Claude changes it on your take." : "Say what to change. Claude makes version \(next).").foregroundStyle(Kit.quiet), axis: .vertical).textFieldStyle(.plain).font(.system(size: 13.5)).lineLimit(1...4).onSubmit(send).accessibilityLabel("Say what to change")
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0x1a5d86)).frame(width: 28, height: 28).background(.white.opacity(0.92), in: Circle()) }
                    .buttonStyle(.plain).disabled(empty).opacity(empty ? 0.6 : 1).accessibilityLabel(onTake ? "Change the overlays" : "Make a new version")
            }
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 11)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.3)).allowsHitTesting(false))
            .help(job.skill.map { "It's also kept as a lesson for \($0.name), so you don't have to say it again." } ?? "Claude goes on from what it made.")
            if let no = jobs.refused, no.id == job.id { Text("Claude didn't start. \(no.why)").font(.kit(.body)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
        }
    }

    private func send() {
        guard !change.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if jobs.change(job.id, change) { change = "" }
    }

    // MARK: The facts

    private var side: some View { side(scrolls: true) }

    @ViewBuilder private func side(scrolls: Bool) -> some View {
        if scrolls { ScrollView { facts.padding(16) }.frame(maxHeight: .infinity, alignment: .top).readingGlass() } else { facts.padding(16).readingGlass() }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 8) {
            JobRating(jobs: jobs, job: job, version: page.version)
            KitLine().padding(.vertical, 4)
            heading("Summary", job.process)
            if job.activity != nil { Text(page.summary).font(.kit(.body)).textSelection(.enabled) } else {
                if page.summary.isEmpty, page.couldNot.isEmpty { Text(job.state.isOver ? "Claude left no summary." : "Claude writes it at the end.").font(.system(size: 13.5)).foregroundStyle(.quiet) }
                if !page.summary.isEmpty { MarkedWords(page.summary) }
                if !page.couldNot.isEmpty { (Text("Could not do: ").foregroundStyle(Kit.amber) + Text(Self.marked(page.couldNot))).font(.system(size: 13.5)).lineSpacing(3).textSelection(.enabled) }
            }
            ForEach([JobUsage.Kind.tool, .skill], id: \.self) { kind in
                let uses = job.usage.filter { $0.kind == kind }
                heading(kind == .tool ? "Tools" : "Skills").padding(.top, 8)
                if uses.isEmpty { Text("None logged").font(.kit(.small)).foregroundStyle(.quiet) }
                ForEach(uses, id: \.self) { entry in
                    Text(entry.label).font(.kit(.body)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let shown = job.shown, !shown.isEmpty {
                heading("Clips it found", "\(shown.count)").padding(.top, 10)
                JobFound(model: model, shown: shown, footage: model.footageRoom)
            }
            if job.activity == nil {
                heading("Files", page.files.isEmpty ? nil : "\(page.files.count), \(JobRow.size(page.bytes))").padding(.top, 10).help("Everything in the job's folder. The size is the whole folder, with the log.")
                if page.files.isEmpty { Text(onTake ? "None. What it made is on your take." : "None yet. Finished videos go to the take's exports.").font(.kit(.small)).foregroundStyle(.quiet) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
                    ForEach(page.files) { file in
                        Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit).overlay { FilePicture(url: file.url) }
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Kit.line)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            // Claude or something it fetched made it, so a click only shows it. Opening it is a choice.
                            Button("Open") { NSWorkspace.shared.open(file.url) }.disabled(!Self.opens(file.url))
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                        }
                        .help("\(file.path)\n\(JobRow.size(file.bytes))" + (file.from.map { "\nFrom: \($0)" } ?? "")).accessibilityLabel(file.path)
                    }
                }
            }
            if !job.inputs.isEmpty {
                heading("Worked from").padding(.top, 10)
                ForEach(Array(job.inputs.enumerated()), id: \.offset) { _, i in
                    Button { NSWorkspace.shared.activateFileViewerSelecting([i.url]) } label: { Text(i.title ?? i.url.lastPathComponent).font(.kit(.small)).lineLimit(1).underline() }.buttonStyle(.plain).help(i.path)
                }
            }
            heading("Cost").padding(.top, 10)
            if !job.costKnown { Text("Cost not reported").font(.kit(.small)).foregroundStyle(.quiet) }
            else if job.activity != nil { line("Claude", "Plan equivalent", job.money.total) }
            else {
                ForEach(page.costs) { c in line(c.name, c.how, c.dollars) }
                line("Total", nil, job.money.total).fontWeight(.semibold)
                Text("Paid tools used \(JobDesk.money(job.money.paid)) of the \(JobDesk.money(job.money.limit)) this job may spend. Claude's part is what it would cost without a plan.").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Nothing that runs.
    static func opens(_ url: URL) -> Bool {
        ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "pdf", "txt", "md", "json", "jsonl", "csv", "srt", "vtt", "mp4", "mov", "m4v", "mp3", "wav", "m4a", "aac"].contains(url.pathExtension.lowercased())
    }

    private func heading(_ text: String, _ more: String? = nil) -> some View {
        HStack(spacing: 8) { Text(text).font(.kit(.title)).accessibilityAddTraits(.isHeader); if let more { Text(more).font(.kit(.body)).foregroundStyle(.quiet) } }
    }

    private func line(_ name: String, _ how: String?, _ dollars: Double) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(name).lineLimit(1)
                if let how { Text(how).font(.system(size: 11)).foregroundStyle(.quiet).lineLimit(1) }
                Spacer(minLength: 4)
                Text(JobRow.money(dollars)).monospacedDigit()
            }
            .font(.system(size: 12.5))
            KitLine()
        }
        .padding(.top, 3)
    }

    /// Only bold and the like. A link in it could lead anywhere, so it stays words.
    static func marked(_ text: String) -> AttributedString {
        var out = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        for run in out.runs where run.link != nil { out[run.range].link = nil }
        return out
    }
}

/// What Claude wrote, with its headings, points and bold. Never a link.
struct MarkedWords: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.enumerated()), id: \.offset) { _, l in
                let isHeading = l.hasPrefix("#"), isPoint = l.hasPrefix("- ") || l.hasPrefix("* ")
                let plain = isHeading ? l.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) : isPoint ? "\u{2022} " + l.dropFirst(2) : l
                Text(JobPageView.marked(plain)).font(.system(size: 13.5, weight: isHeading ? .semibold : .regular)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .textSelection(.enabled)
    }
}

/// Clips a job found. They show up when the Library was read.
private struct JobFound: View {
    let model: AppModel, shown: [Job.Shown]
    @ObservedObject var footage: LibraryModel

    var body: some View {
        if footage.state == .ready || footage.state == .alone || !footage.clips.isEmpty, let feed = model.content.library { FoundClips(shown: shown, clip: feed.clip, open: feed.open(_:at:), width: 124) }
    }
}

/// A step as a plain sentence. A click opens what went in and what came out.
private struct StepRow: View {
    let step: JobStep, folder: URL
    let live: Bool, isLast: Bool, isOpen: Bool
    let toggle: () -> Void

    private var canOpen: Bool { step.asked?.isEmpty == false || step.got?.isEmpty == false || step.files?.isEmpty == false }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: Self.icon(step)).font(.system(size: 11, weight: .medium)).frame(width: 26, height: 26)
                .background(step.wrong == true ? Kit.amber.opacity(0.3) : .white.opacity(0.14), in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.26)))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(step.title).font(.system(size: 13.5, weight: .medium)).lineLimit(isOpen ? nil : 2)
                    if live { Circle().fill(Kit.green).frame(width: 6, height: 6).accessibilityLabel("Going on now") }
                }
                .padding(.top, 4)
                if let small { Text(small).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1) }
                if isOpen && canOpen { details }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                if let s = step.seconds { Text(s < 1 ? "0:00" : clockText(s)) }
                if let d = step.dollars, d > 0 { Text(JobRow.money(d)) }
            }
            .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(.quiet).padding(.top, 6)
        }
        .padding(.bottom, isLast ? 0 : 12)
        .background(alignment: .topLeading) { if !isLast { Rectangle().fill(.white.opacity(0.22)).frame(width: 1).padding(.top, 28).padding(.bottom, 2).padding(.leading, 12.5) } }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture { if canOpen { toggle() } }
        .help(canOpen && !isOpen ? "Click to see what went in and what came out." : "")
        .accessibilityElement(children: .combine).accessibilityAction { if canOpen { toggle() } }
    }

    /// What's worth knowing without opening it.
    private var small: String? {
        if step.wrong == true { return "Didn't work" + (step.got.map { ": " + Self.line($0) } ?? "") }
        if step.kind == .tool, step.source == .reported, step.dollars != nil { return (step.got.map { Self.line($0) + ". " } ?? "") + "Reported by the skill" }
        if step.source == .reported { return step.got.map(Self.line) }
        if let from = step.from { return "From \(from)" }
        if step.kind == .search, let got = step.got, !got.hasPrefix("{") { return Self.line(got) }
        return nil
    }

    private static func line(_ t: String) -> String { t.split(whereSeparator: \.isNewline).first.map { String($0.prefix(140)) } ?? "" }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let t = step.asked, !t.isEmpty { box("Asked", t) }
            if let t = step.got, !t.isEmpty { box("Got", t) }
            if let files = step.files?.filter({ !$0.contains("..") && !$0.hasPrefix("/") }).prefix(6), !files.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(files), id: \.self) { path in
                        FilePicture(url: folder.appendingPathComponent(path)).frame(width: 92, height: 52).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 13, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white.opacity(0.14)).allowsHitTesting(false))
        .padding(.top, 6)
    }

    private func box(_ name: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(name).foregroundStyle(.quiet).frame(width: 44, alignment: .leading)
            Text(text.count > 1500 ? text.prefix(1500) + "\u{2026}" : text).textSelection(.enabled).lineLimit(24)
        }
        .font(.system(size: 12))
    }

    static func icon(_ s: JobStep) -> String {
        if s.wrong == true { return "exclamationmark" }
        switch s.kind {
        case .skill: return "book"
        case .file: return "doc.text"
        case .search: return "magnifyingglass"
        case .command: return "terminal"
        case .tool: return "sparkle"
        case .render: return "play.rectangle"
        case .question: return "questionmark"
        case .answer, .note: return "text.bubble"
        case .said: return "text.alignleft"
        case .state: return "flag"
        }
    }
}

/// Keep the list in place while comparing attempts. Only a request to open
/// the full page needs the result, feedback and editing controls.
struct JobInspector: View {
    @ObservedObject var jobs: JobCenter
    @ObservedObject var page: JobPage
    let expand: () -> Void
    @State private var folded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(page.job.process).font(.kit(.title))
                Spacer()
                Button("Full job", action: expand).buttonStyle(.pill)
                Button { jobs.close() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.round).accessibilityLabel("Close log")
            }
            Text(page.job.sentence).lineLimit(2).font(.kit(.body))
            HStack {
                StatePill(state: page.job.state)
                Text(page.job.created.formatted(date: .abbreviated, time: .standard)).font(.kit(.small))
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if page.steps.isEmpty { Text(JobRow.now(page.job)).textSelection(.enabled) }
                    ForEach(Array(page.steps.enumerated()), id: \.element.step) { n, step in
                        StepRow(step: step, folder: page.found.folder, live: step.open == true && page.job.state == .working, isLast: n == page.steps.count - 1, isOpen: !folded.contains(step.step)) {
                            folded.formSymmetricDifference([step.step])
                        }
                    }
                    RelatedLogs(jobs: jobs, selected: page.job)
                }
            }
        }.padding(16).frame(maxHeight: .infinity, alignment: .topLeading).readingGlass()
    }
}

private struct RelatedLogs: View {
    @ObservedObject var jobs: JobCenter
    let selected: Job
    @State private var showing = true
    @State private var opened: Set<String> = []

    var body: some View {
        let video = JobRow.take(selected)
        let related = jobs.all.filter { f in
            f.id != selected.id && ((video != nil && JobRow.take(f.job) == video) ||
                (selected.group != nil && f.job.group == selected.group))
        }
        if !related.isEmpty {
            DisclosureGroup("Related jobs (\(related.count))", isExpanded: $showing) {
                ForEach(related) { f in
                    DisclosureGroup(isExpanded: Binding(get: { opened.contains(f.id) }, set: { show in
                        if show { opened.insert(f.id) } else { opened.remove(f.id) }
                    })) {
                        if opened.contains(f.id) { RelatedSteps(found: f) }
                    } label: {
                        Text(f.job.process + " · " + f.job.created.formatted(date: .abbreviated, time: .standard) + " · " + StatePill.name(f.job.state))
                            .font(.kit(.small)).fixedSize(horizontal: false, vertical: true)
                    }.padding(.vertical, 5)
                }
            }.padding(.vertical, 10)
        }
    }
}

private struct RelatedSteps: View {
    let found: JobStore.Found
    @State private var steps: [JobStep] = []
    @State private var folded: Set<String> = []
    var body: some View {
        VStack(alignment: .leading) {
            Text(found.job.sentence).font(.kit(.small)).textSelection(.enabled)
            ForEach(Array(steps.enumerated()), id: \.element.step) { n, step in
                StepRow(step: step, folder: found.folder, live: step.open == true && found.job.state == .working, isLast: n == steps.count - 1, isOpen: !folded.contains(step.step)) {
                    folded.formSymmetricDifference([step.step])
                }
            }
        }.task(id: found) {
            if found.job.activity != nil { steps = found.job.activitySteps; return }
            let url = found.log
            repeat {
                let snapshot = await Task.detached(priority: .utility) { JobLog.merged(JobLog.read(url).steps) }.value
                guard !Task.isCancelled else { return }
                steps = snapshot
                if found.job.state.isOver { return }
                try? await Task.sleep(for: .seconds(2))
            } while !Task.isCancelled
        }
    }
}
