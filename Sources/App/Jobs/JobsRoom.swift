import Jobs
import SwiftUI

/// AI feature runs and background work across projects. A click opens one.
struct JobsRoom: View {
    @ObservedObject var model: AppModel
    @ObservedObject var jobs: JobCenter
    @ObservedObject var library: TakeLibrary
    @ObservedObject var look: JobLook
    @State private var filter = JobRow.Filter()
    @State private var showingUsage = false
    @State private var open: Set<String> = []

    init(model: AppModel, expanded: Set<String> = []) {
        (self.model, jobs, library, look) = (model, model.jobs, model.library, model.jobs.look)
        _open = State(initialValue: expanded)
    }

    var body: some View {
        Group {
            if let page = jobs.page, !jobs.inspecting {
                JobPageView(model: model, jobs: jobs, library: library, page: page).id(page.id)
            } else {
                GeometryReader { geo in
                    HStack(spacing: Kit.gap) {
                        list.layoutPriority(1)
                        if let page = jobs.page {
                            JobInspector(jobs: jobs, page: page) { jobs.open(page.id) }
                                .id(page.id).frame(width: min(460, geo.size.width * 0.46))
                        }
                    }
                }
            }
        }
        .onAppear { if jobs.page == nil && model.room == .jobs { model.offerTour(.jobHistory) } }
        .alert("That didn't work", isPresented: Binding(get: { jobs.problem != nil }, set: { if !$0 { jobs.problem = nil } })) { Button("OK") {} } message: { Text(jobs.problem ?? "") }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Kit.gap) {
            if jobs.page == nil { head.tourStop(.jobList) }
            else {
                HStack {
                    RoomTitle("Jobs")
                    Spacer()
                    AISettingsButton.gear(.connections)
                    Button("All jobs") { jobs.close() }.buttonStyle(.pill)
                }
            }
            let sections = JobRow.sections(jobs.all, filter)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if sections.isEmpty { empty }
                    ForEach(sections) { s in
                        if let title = s.title { Text(title).font(.system(size: 12.5)).foregroundStyle(.quiet).padding(.leading, 4).padding(.top, 6).accessibilityAddTraits(.isHeader) }
                        ForEach(s.rows) { row in
                            line(row)
                            if row.video != nil, open.contains(row.id) {
                                ForEach(JobRow.requests(row.jobs)) { request in
                                    line(request).padding(.leading, 22)
                                    if request.isGroup, open.contains(request.id) { children(request, 44) }
                                }
                            } else if row.isGroup, open.contains(row.id) {
                                children(row, 22)
                            }
                        }
                    }
                }
                .padding(2).padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func line(_ row: JobRow) -> some View {
        JobRowView(model: model, jobs: jobs, library: library, look: look, row: row, isOpen: open.contains(row.id), compact: jobs.page != nil) {
            open.formSymmetricDifference([row.id])
        }
        .id(row.jobs.map { $0.id + $0.job.state.rawValue })
    }

    private func children(_ row: JobRow, _ inset: CGFloat) -> some View {
        ForEach(row.jobs) { f in line(JobRow(jobs: [f])).padding(.leading, inset) }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(JobRow.counts(jobs.all)).font(.kit(.body)).foregroundStyle(.quiet)
                    RoomTitle("Jobs")
                }
                Spacer()
                AISettingsButton(page: .connections) { Label("AI settings", systemImage: "gearshape") }.buttonStyle(.pill)
                if jobs.bytes > 0 { Text("\(JobRow.size(jobs.bytes)) in all").font(.kit(.small)).foregroundStyle(.quiet).help("What the jobs' folders take on the disk. Move a job to the Trash to free its part.") }
            }
            HStack(spacing: 8) {
                TextField("Search jobs, tools and feedback", text: $filter.text).kitField("magnifyingglass").accessibilityLabel("Search jobs")
                PillMenu {
                    Button("Any process") { filter.process = nil }
                    ForEach(Set(jobs.all.map(\.job.process)).sorted(), id: \.self) { s in Button(s) { filter.process = s } }
                } face: { Text(filter.process ?? "Any process") }.fixedSize()
                PillMenu {
                    Button("Tools and skills summary") { showingUsage = true }
                    Divider()
                    options("Type", $filter.type, Set(jobs.all.map(\.job.type)).sorted())
                    options("Tool", $filter.tool, Set(jobs.all.flatMap(\.job.toolsUsed)).sorted())
                    options("Skill", $filter.skill, Set(jobs.all.flatMap(\.job.skillsUsed)).sorted())
                    Menu(filter.take == nil ? "Take" : "Take · " + (filter.take ?? "")) {
                        Button("Any take") { filter.take = nil }
                        ForEach(takes, id: \.file) { t in Button(t.title) { filter.take = t.file } }
                    }
                    options("Latest rating", $filter.rating, ["Good", "Bad", "Unrated"])
                    Menu(filter.stage?.label ?? "Training") {
                        Button("Any stage") { filter.stage = nil }
                        ForEach(JobFeedback.Stage.allCases, id: \.self) { s in Button(s.label) { filter.stage = s } }
                    }
                } face: { Label("Filters", systemImage: "line.3.horizontal.decrease") }.fixedSize()
                .popover(isPresented: $showingUsage) {
                    JobUsageSummary(jobs: jobs.all.map(\.job).filter { filter.fits($0) && filter.show.has($0.state) })
                }
                if filter != JobRow.Filter() {
                    Button { filter = JobRow.Filter() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.round).help("Clear all filters and search").accessibilityLabel("Clear all filters and search")
                }
            }
            let selected = filter.selections
            if !selected.isEmpty {
                Text(selected.joined(separator: " · ")).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(2)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    let some = jobs.all.filter { filter.fits($0.job) }
                    ForEach(JobRow.Show.allCases, id: \.self) { s in
                        Button { filter.show = s } label: {
                            HStack(spacing: 6) { Text(s.rawValue); Text("\(some.filter { s.has($0.job.state) }.count)").monospacedDigit().foregroundStyle(.quiet) }
                        }
                        .buttonStyle(.pill(on: filter.show == s)).accessibilityAddTraits(filter.show == s ? .isSelected : [])
                    }
                }
                .padding(1)
            }
            if let block = jobs.block, jobs.all.isEmpty { BlockNote(block: block) }
        }
        .focusable(false)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
        .howTo("Jobs", "All AI work, its steps, tools and feedback.")
    }

    private func options(_ title: String, _ value: Binding<String?>, _ choices: [String]) -> some View {
        Menu(title + (value.wrappedValue.map { " · " + $0 } ?? "")) {
            Button("Any") { value.wrappedValue = nil }
            ForEach(choices, id: \.self) { s in Button(s) { value.wrappedValue = s } }
        }
    }

    private var takes: [(file: String, title: String)] {
        var out: [(file: String, title: String)] = []
        for i in jobs.all.flatMap(\.job.inputs) where i.kind == .take && !out.contains(where: { $0.file == i.url.lastPathComponent }) {
            out.append((i.url.lastPathComponent, library.takes.first { $0.movie.lastPathComponent == i.url.lastPathComponent }?.title ?? i.title ?? i.url.deletingPathExtension().lastPathComponent))
        }
        return out
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: AppRoom.jobs.icon).font(.system(size: 32, weight: .light)).foregroundStyle(.quiet)
            Text(jobs.all.isEmpty ? "No jobs yet" : "No job fits").font(.system(size: 22, weight: .light))
            Text(jobs.all.isEmpty ? "AI work appears here as it runs." : "Try other words, or pick All.").font(.kit(.body)).foregroundStyle(.quiet)
        }
        .multilineTextAlignment(.center).padding(32).frame(maxWidth: .infinity).padding(.top, 50)
    }
}

/// Why no job can start, and the way to fix it.
struct BlockNote: View {
    let block: JobEngine.Block
    var onDismiss: () -> Void = {}

    var body: some View {
        NoticeRow(message: block.text, kind: .careful, compact: true, onDismiss: onDismiss,
                  extra: AISettingsButton(page: block == .off ? .overlays : .connections) { Text("Open Settings") }.controlSize(.small))
    }
}

private struct JobRowView: View {
    let model: AppModel
    @ObservedObject var jobs: JobCenter
    @ObservedObject var library: TakeLibrary
    @ObservedObject var look: JobLook
    let row: JobRow
    let isOpen: Bool
    /// Shows a group's jobs, or hides them.
    let compact: Bool
    let unfold: () -> Void
    @Environment(\.fit) private var fit
    @State private var over = false

    var body: some View {
        let f = row.face, job = f.job
        HStack(alignment: .center, spacing: 18 * max(fit, 0.6)) {
            if row.isGroup {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").frame(width: 18, height: 30)
            }
            if !compact { pictures }
            VStack(alignment: .leading, spacing: 5) {
                Text(row.video?.lastPathComponent ?? (row.isGroup && job.activity?.requestID != nil ? "Clean up · " + row.created.formatted(date: .abbreviated, time: .standard) : JobRow.short(JobRow.title(row.jobs[0].job, look.laid[row.jobs[0].id]), 200))).font(.system(size: 15.5, weight: .medium)).lineLimit(2)
                if !row.isGroup {
                    Text(job.created.formatted(date: .abbreviated, time: .standard)).font(.kit(.small)).foregroundStyle(.quiet)
                }
                if !row.isGroup && (job.isFromOverlays || job.overlays?.codexModel != nil) {
                    Text(job.overlays?.codexModel.map { "ChatGPT · " + $0 } ?? "Claude").font(.caption)
                }
                if !row.isGroup, let rating = job.feedback.first {
                    Text((rating.good ? "Good" : "Bad") + " · " + rating.stage.label).font(.kit(.small)).foregroundStyle(.quiet)
                }
                Text(row.now(look.laid)).font(.system(size: 12.5)).foregroundStyle(.quiet).lineLimit(job.state == .needsYou ? 4 : 2)
                if !row.isGroup, !compact, let q = job.question, job.state == .needsYou { AnswerButtons(jobs: jobs, id: job.id, question: q).padding(.top, 3) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                if !compact, let part = row.progress, fit > 0.8 { ProgressLine(part: part) } else { StatePill(state: job.state) }
                if !row.isGroup && !compact && job.canContinue { Button("Continue") { jobs.carryOn(job.id) }.buttonStyle(.pill) }
                if !row.isGroup && !compact && job.hasTakesToRecord { Button("See them") { model.openCards(job.id) }.buttonStyle(.pill).howTo("Takes to record", "Shows their cards, in Ideas.") }
            }
            .frame(width: !compact && fit > 0.8 ? 210 : nil, alignment: .leading)
            if !compact {
            TimelineView(.periodic(from: .now, by: job.state == .working ? 1 : 3600)) { t in
                VStack(alignment: .trailing, spacing: 1) {
                    Text(job.costKnown ? JobRow.money(row.dollars) : "N/A").font(.system(size: 15, weight: .medium))
                    Text(JobRow.time(row.seconds(t.date))).font(.system(size: 12.5)).foregroundStyle(.quiet)
                }
                .monospacedDigit().lineLimit(1)
            }
            .frame(width: 84, alignment: .trailing)
            .help("Reported cost and elapsed time. N/A means no cost was reported.")
            }
            if row.video == nil && job.canStop {
                StopButton(job: job, many: row.isGroup) { for f in row.jobs where !f.job.state.isOver { jobs.stop(f.id) } }
            }
            if row.isGroup {
                Button { jobs.open(job.id, inPanel: true) } label: { Image(systemName: "sidebar.right") }
                    .buttonStyle(.plain).help("Show the log and related jobs").accessibilityLabel("Show related jobs")
            }
        }
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 12)
        .background(.white.opacity(!row.isGroup && jobs.page?.id == job.id ? 0.18 : over ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .readingGlass(20)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture { if row.isGroup { unfold() } else { jobs.open(job.id, inPanel: true) } }
        .onHover { over = $0 }
        .contextMenu { if !row.isGroup { JobMenu(model: model, jobs: jobs, found: f) } }
        .accessibilityElement(children: .contain).accessibilityAction(named: row.isGroup ? "Show its jobs" : "Open") { if row.isGroup { unfold() } else { jobs.open(job.id, inPanel: true) } }
    }

    @ViewBuilder private var pictures: some View {
        if row.isGroup && row.video == nil {
            ZStack(alignment: .topLeading) {
                ForEach(Array(row.jobs.prefix(3).enumerated()), id: \.offset) { n, f in
                    picture(f.job, 50, 78).offset(x: Double(n) * 7, y: Double(2 - n) * 3).shadow(color: .black.opacity(0.3), radius: 4, x: -2, y: 2)
                }
            }
            .frame(width: 64, height: 84, alignment: .topLeading)
        } else { picture(row.face.job, 64, isWide ? 40 : 84) }
    }

    private var isWide: Bool { model.take(of: row.face.job).map { $0.width > $0.height } ?? true }

    private func picture(_ job: Job, _ w: Double, _ h: Double) -> some View {
        ZStack {
            Color(hex: 0x223040)
            if let picture = look.pictures[job.id] { Image(nsImage: picture).resizable().scaledToFill() } else if let take = model.take(of: job), let picture = library.pictures[take.id] { Image(nsImage: picture).resizable().scaledToFill() } else {
                Image(systemName: job.inputs.first?.kind == .idea ? "lightbulb" : "sparkles").font(.system(size: 15)).foregroundStyle(.quiet)
            }
        }
        .task(id: look.laid[job.id]?.saved) { look.want(job.id) }
        .frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Kit.line))
        .accessibilityHidden(true)
    }
}

/// How often a tool or skill appeared in the filtered history.
struct JobUsageSummary: View {
    let jobs: [Job]

    var body: some View {
        let counts = JobUsage.counts(jobs)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Tools and skills").font(.kit(.title))
                Spacer()
                Text(jobs.count == 1 ? "1 job" : "\(jobs.count) jobs").font(.kit(.body)).foregroundStyle(.secondary)
            }
            if counts.isEmpty { Text("No tools or skills logged for these jobs.") }
            else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach([JobUsage.Kind.tool, .skill], id: \.self) { kind in
                            let items = counts.filter { $0.entry.kind == kind }
                            if !items.isEmpty { Text(kind == .tool ? "Tools" : "Skills").font(.kit(.label)).foregroundStyle(.secondary) }
                            ForEach(items, id: \.entry) { row in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(row.entry.label).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Text("\(row.count)").monospacedDigit()
                                }
                            }
                        }
                    }
                }.frame(height: min(320, 60 + CGFloat(counts.count) * 42))
            }
            Text("Each job counts once per entry. Reported entries come from the agent.")
                .font(.kit(.small)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18).frame(width: 390)
    }
}
