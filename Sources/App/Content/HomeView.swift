import Ideas
import SwiftUI

/// The first thing to see: what needs you, what is being worked on, and what came in. A strip with nothing in it isn't there.
struct HomeView: View {
    @ObservedObject var content: ContentModel
    @ObservedObject var library: TakeLibrary
    let actions: ContentActions
    @ObservedObject var model: AppModel
    @ObservedObject private var scene: SceneModel
    var name: String
    /// For pictures of the screen.
    var now: Date?
    @State private var ask = ""
    @State var attached: [Attachment] = []
    @Environment(\.fit) private var fit
    @Environment(\.accessibilityReduceMotion) private var still

    init(content: ContentModel, library: TakeLibrary, actions: ContentActions, model: AppModel, name: String = Home.firstName(), now: Date? = nil, attached: [Attachment] = []) {
        (self.content, self.library, self.actions, self.model, self.name, self.now) = (content, library, actions, model, name, now)
        scene = model.scene
        _attached = State(initialValue: attached)
    }

    var body: some View {
        GeometryReader { geo in
            let height = max(0, geo.size.height - 16)
            if geo.size.width < 740 {
                ScrollView {
                    VStack(alignment: .leading, spacing: Kit.gap) {
                        mainColumn(height, narrow: true)
                        if showsActivity { sidePanel.readingGlass() }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                .scrollIndicators(.never)
            } else {
                HStack(alignment: .top, spacing: Kit.gap) {
                    ScrollView { mainColumn(height, narrow: false) }
                        .scrollIndicators(.never)
                        .frame(maxWidth: .infinity)
                    if showsActivity {
                        ScrollView { sidePanel }
                            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
                            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous))
                            .frame(width: min(340, max(230, geo.size.width * 0.30)))
                            .frame(maxHeight: .infinity, alignment: .top)
                            .readingGlass()
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .animation(still ? nil : Kit.move, value: model.filmsAtHome)
        .background(HomeWindow(model: model))
        .onAppear { content.follow() }
    }

    /// While a take runs here, only the picture and Record's buttons are left.
    private var showsActivity: Bool { !model.filmsAtHome && hasActivity }

    private var hasActivity: Bool {
        !(content.library?.newest.isEmpty ?? true) || !(content.jobs?.toReview.isEmpty ?? true)
            || !content.waiting.isEmpty || !(content.jobs?.working.isEmpty ?? true)
    }

    private func mainColumn(_ height: Double, narrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: Kit.gap) {
            let films = model.filmsAtHome
            if !films { TimelineView(.everyMinute) { hero(now ?? $0.date) } }
            ContentProblem(content: content)
            if !films { HomeStart(model: model) }
            HomeStage(model: model, scene: scene, library: library, now: now ?? Date(), narrow: narrow)
            if films {
                // Record's own buttons.
                ControlBar(model: model, prompter: model.prompter)
            } else if content.starter != nil {
                HomeBox(content: content, library: library, ask: $ask, now: now ?? Date(), attached: $attached)
                if let answer = content.answer { AnswerCard(content: content, answer: answer) } else if !model.cameraOn, height >= 640 { tries }
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
    }

    private func hero(_ now: Date) -> some View {
        let size = 48 * max(fit, 0.62)
        let takes = library.everyTake
        let needsYou = content.jobs?.working.filter(\.needsYou).count ?? 0, toReview = content.jobs?.toReview.count ?? 0
        let uncut = Home.uncutToday(takes, now: now)
        let hidden = HomeTakes.hidesLine(picture: HomeStage.showsPicture(model, takes: !takes.isEmpty), edited: !HomeTakes.edited(takes).isEmpty, needsYou: needsYou, toReview: toReview, uncutToday: uncut)
        let line = hidden ? nil : Home.line(needsYou: needsYou, toReview: toReview, uncutToday: uncut, ideas: content.waiting.count)
        return VStack(alignment: .leading, spacing: 0) {
            Text(Home.greeting(now, name: name)).font(.system(size: size, weight: .light)).tracking(-0.025 * size).lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            if let line { Text(line).font(.system(size: 15.5, weight: .medium)).padding(.top, 6) }
        }
    }

    // MARK: Asking

    private var tries: some View {
        Flow(spacing: 8, line: 8) {
            if content.library != nil {
                Button("Find every clip where I talk about...") { ask = "Find every clip where I talk about " }.background(shade, in: Capsule())
                Button("What have I not used yet?") { ask = "What have I not used yet?" }.background(shade, in: Capsule())
            }
            if !content.waiting.isEmpty { Button("Start a script from an idea") { actions.go(.ideas) }.background(shade, in: Capsule()) }
        }
        .buttonStyle(.pill)
    }

    /// These lie on the wallpaper itself, which can be bright.
    private var shade: Color { Color(hex: 0x0c2238, opacity: 0.34) }

    // MARK: Activity panel

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let jobs = content.jobs, !jobs.working.isEmpty { WorkingNow(jobs: jobs) }
            if let jobs = content.jobs, !jobs.toReview.isEmpty {
                ReviewStrip(jobs: jobs)
            }
            if let feed = content.library, !feed.newest.isEmpty {
                NewStrip(feed: feed, now: now ?? Date()) { model.go(.all) }
            }
            if !content.waiting.isEmpty {
                IdeasStrip(content: content, actions: actions, ideas: content.waiting) { content.open = $0.id; actions.go(.ideas) } all: { actions.go(.ideas) }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A heading in the side panel, with the way to the whole list at its right.
private struct AllTitle: View {
    let text: String, count: Int?, tip: String
    let all: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            PartTitle(text: text)
            Spacer(minLength: 0)
            Button(count.map { "All \($0)" } ?? "All", action: all).buttonStyle(.pill).controlSize(.small).fixedSize()
                .help(tip).accessibilityLabel("All, \(text)")
        }
    }
}

private struct WorkingNow: View {
    let jobs: JobsFeed

    var body: some View {
        let all = jobs.working
        VStack(alignment: .leading, spacing: 10) {
            PartTitle(text: "Working now", count: "\(all.count)")
            ForEach(all.prefix(2)) { job in
                HStack(spacing: 8) {
                    Button { jobs.open(job.id) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(job.doing ?? job.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                            if let done = job.progress {
                                Capsule().fill(.white.opacity(0.2)).frame(height: 3).overlay(alignment: .leading) { GeometryReader { Capsule().fill(.white).frame(width: $0.size.width * min(1, max(0, done))) } }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(job.title)
                    if job.needsYou { CornerPill("Needs you") } else if let started = job.started {
                        TimelineView(.periodic(from: started, by: 1)) { Text(Home.time(max(0, $0.date.timeIntervalSince(started)))).font(.kit(.label)).monospacedDigit().foregroundStyle(.quiet) }
                    }
                    if job.canStop { Button { jobs.stop(job.id) } label: { RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 9, height: 9).frame(width: 26, height: 26).background(Kit.stop, in: Circle()) }
                        .buttonStyle(.plain).help("Stops this job. What it made so far is kept.").accessibilityLabel("Stop \(job.title)") }
                }
            }
            if all.count > 2 { Text("and \(all.count - 2) more").font(.kit(.small)).foregroundStyle(.quiet) }
        }
    }
}

private struct ReviewStrip: View {
    let jobs: JobsFeed

    var body: some View {
        let all = jobs.toReview
        VStack(alignment: .leading, spacing: 12) {
            PartTitle(text: "To review", count: "\(all.count)")
            ForEach(all.prefix(2)) { r in
                Button { jobs.open(r.id) } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Tile(picture: r.frame, file: r.picture, width: r.isWide ? 100 : 56, height: r.isWide ? 56 : 100, top: r.version.map { "V\($0)" }, bottom: r.seconds.map(Home.time))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.note ?? r.title).font(.kit(.row)).lineLimit(3)
                            Text("Review").font(.kit(.small)).foregroundStyle(.quiet)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain).help(r.title).accessibilityLabel("Review \(r.title)")
            }
        }
    }

}

private struct NewStrip: View {
    let feed: LibraryFeed, now: Date
    let all: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                AllTitle(text: "New in the library", count: feed.total, tip: "Opens all your footage.", all: all)
                if let since = feed.since { Text(Home.since(since, now: now)).font(.kit(.small)).foregroundStyle(.quiet) }
            }
            ForEach(feed.newest.prefix(HomeLibrary.shown)) { clip in
                Button { feed.open(clip.id) } label: {
                    HStack(spacing: 10) {
                        Tile(file: clip.picture, width: 100, height: 56, bottom: clip.seconds.map(Home.time))
                        Text(clip.title).font(.kit(.row)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(clip.title).onDrag { HomeDrag.item(clip.id) }
            }

        }
    }
}

private struct IdeasStrip: View {
    let content: ContentModel, actions: ContentActions
    let ideas: [Idea]
    let open: (Idea) -> Void, all: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            AllTitle(text: "Ideas waiting", count: ideas.count, tip: "Opens Ideas.", all: all).padding(.bottom, 5)
            ForEach(ideas.prefix(3)) { idea in
                let edit = { content.editing = true; open(idea) }
                HStack(spacing: 2) {
                    Button { open(idea) } label: {
                        HStack(spacing: 10) {
                            Text(idea.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(idea.tag).font(.system(size: 11)).foregroundStyle(.quiet).fixedSize()
                        }
                        .frame(maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(idea.title)
                    IdeaDots(content: content, idea: idea, actions: actions, edit: edit)
                }
                .padding(.leading, 10).padding(.trailing, 4).frame(height: 35)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white.opacity(0.14)).allowsHitTesting(false))
                .contentShape(Rectangle())
                .contextMenu { IdeaMenu(content: content, idea: idea, actions: actions, edit: edit) }
            }
        }
    }
}

extension Idea {
    /// What there is to it, in two words.
    var tag: String {
        if hasScript { return "Script ready" }
        if let n = linked[.clips]?.count { return n == 1 ? "1 clip linked" : "\(n) clips linked" }
        if let n = linked[.takes]?.count { return n == 1 ? "1 take linked" : "\(n) takes linked" }
        return addedBy.map { "From \($0)" } ?? "Idea"
    }

    /// The line under its title.
    func about(_ now: Date = Date()) -> String {
        if hasScript { return "Script ready" }
        func n(_ kind: Link, _ one: String) -> String? { linked[kind].map { "\($0.count) \(one)\($0.count == 1 ? "" : "s")" } }
        let has = [n(.clips, "clip"), n(.takes, "take")].compactMap { $0 }
        if !has.isEmpty { return has.joined(separator: " and ") + " linked" }
        if let addedBy { return "Added by \(addedBy), \(Home.day(added, now: now))" }
        return thought.isEmpty ? "Only a title" : "Only the thought"
    }
}
