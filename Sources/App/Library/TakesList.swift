import Document
import Editing
import SwiftUI

/// The Cutting room: everything you recorded in this project, as cards. A click opens one.
struct TakesList: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    @Environment(\.fit) private var fit
    @Environment(\.windowSize) private var window
    @StateObject var organizer = TakeOrganizer()
    @State private var asking: Ask?
    @State private var text = ""
    /// The newest finished video of each take, by its name.
    @State private var versions: [String: Int] = [:]

    private enum Ask: Equatable { case newProject, projectFor([TakeItem]), renameProject(String), rename(TakeItem) }

    var body: some View {
        VStack(alignment: .leading, spacing: Kit.gap) {
            head
            TakeDropTray(organizer: organizer, model: model, library: library)
            ScrollViewReader { scroll in
                ScrollView {
                    if library.shown.isEmpty { empty } else { grid }
                }
                .scrollIndicators(.automatic)
                .onChange(of: model.lastPicked) { _, id in if let id { scroll.scrollTo(id) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(OrganizeGrid(organizer: organizer, model: model))
        .task(id: library.shown.map(\.id)) {
            let takes = library.shown.map { ($0.name, $0.movie) }
            let found = await Task.detached(priority: .utility) { Exports.versions(of: takes.map(\.1)) }.value
            if !Task.isCancelled { versions = found }
        }
        .alert(question, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            TextField("Name", text: $text)
            Button("Save") { answer() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Facts(clock: model.clock, takes: library.shown.count, used: sizeText(library.bytes))
                    RoomTitle("Cutting room")
                }
                Spacer(minLength: 8)
                Button("New shoot") { model.newRecording() }.buttonStyle(.pill).howTo("Review takes, step by step")
                PillMenu { ImportMenu(model: model) } face: { Text("Import") }.fixedSize().focusable(false).howTo("Import a video")
                Menu { projectMenu } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.round).menuIndicator(.hidden).fixedSize().focusable(false)
                    .howTo("Project menu").accessibilityLabel("More for this project")
            }
            ProjectFolders(model: model, library: library, newProject: { ask(.newProject, "") }, rename: { ask(.renameProject($0), $0) })
            WorkflowTabs(scope: Binding(get: { library.workflow }, set: { model.pickNone(); library.workflow = $0 }))
                .tourStop(.takes)
            if !model.pickedTakes.isEmpty { pickedBar }
        }
        .disabled(model.state != .idle)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
        .contextMenu { projectMenu }
    }

    private static let space = 12.0
    private var least: Double { window.width > 1900 ? 240 : max(185, 212 * fit) }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: least, maximum: 320), spacing: Self.space, alignment: .top)], alignment: .leading, spacing: Self.space) {
            ForEach(library.groups) { group in
                Section { ForEach(group.items) { take in card(take).id(take.id) } } header: { group.heading }
            }
        }
        .padding(2).padding(.bottom, 12)
        // The arrow keys go up and down by a row.
        .onGeometryChange(for: Int.self) { [least] in max(1, Int(($0.size.width - 4 + Self.space) / (least + Self.space))) } action: { model.gridColumns = $0 }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack").font(.system(size: 34, weight: .light)).foregroundStyle(.quiet)
            Text(library.projectTakes.isEmpty ? (library.all ? "No takes yet" : "No takes in \(library.shownName) yet") : "No \(library.workflow.rawValue.lowercased()) takes").font(.system(size: 22, weight: .light))
            if !library.projectTakes.isEmpty {
                Button("Show all stages") { model.pickNone(); library.workflow = .all }.buttonStyle(.pill)
            } else {
                Text(library.workflow == .done ? "Mark a take as posted to see it here." : "Record one and it shows up here, ready to cut. Or drag a video in.").font(.kit(.body)).foregroundStyle(.quiet)
            }
            HStack(spacing: 8) {
                Button { model.go(.record) } label: { Label("Go to Studio", systemImage: "record.circle") }.buttonStyle(.pill(on: true))
                PillMenu { ImportMenu(model: model) } face: { Text("Import a video") }.fixedSize()
            }
            .focusable(false).padding(.top, 6)
        }
        .multilineTextAlignment(.center).padding(32)
        .frame(maxWidth: .infinity).padding(.top, 60 * fit)
    }

    private var pickedBar: some View {
        Flow {
            Text("\(model.pickedTakes.count) selected").font(.kit(.row)).fixedSize()
            Button("Select all") { model.pickAll() }.howTo("Select several takes", "Selects every take listed here.")
            ReviewSelection(model: model, takes: model.pickedTakes)
            Button { model.askTrash(model.pickedTakes) } label: { Label("Trash", systemImage: "trash") }.howTo("Trash a take", "Moves the selected takes to the Trash. Asks first.")
            PillMenu { takeMenu(model.pickedTakes) } face: { Text("More") }.fixedSize().howTo("Take menu").accessibilityLabel("More for the selected takes")
            Button { model.pickNone() } label: { HStack(spacing: 6) { Text("Select none"); KeyCap("Esc") } }.howTo("Select several takes", "Selects none.")
        }
        .buttonStyle(.pill).focusable(false)
    }

    /// Like in Finder: Cmd adds one, Shift adds everything up to it.
    private func click(_ take: TakeItem) {
        let keys = NSEvent.modifierFlags
        if !model.pickedTakes.isEmpty || keys.contains(.shift) || keys.contains(.command) { return model.pick(take, range: keys.contains(.shift)) }
        model.pickNone()
        model.openEditor(take)
    }

    /// How many, and how much room they take.
    private struct Facts: View {
        @ObservedObject var clock: ClockModel
        let takes: Int, used: String

        var body: some View { KitLabel(["\(takes) \(takes == 1 ? "take" : "takes")", "\(used) here", clock.freeSpace.map { "\(sizeText($0)) free" }].compactMap { $0 }.joined(separator: " \u{00B7} ")) }
    }

    private var question: String {
        switch asking {
        case .newProject, .projectFor, nil: return "New project"
        case .renameProject: return "Rename project"
        case .rename: return "Rename take"
        }
    }

    private func ask(_ what: Ask, _ start: String) {
        text = start
        asking = what
    }

    private func answer() {
        guard let asking else { return }
        model.attempt {
            switch asking {
            case .newProject: try library.addProject(text)
            case let .projectFor(takes): model.move(takes, to: try library.addProject(text, open: false))
            case let .renameProject(name): try model.renameProject(name, to: text)
            case let .rename(take): try model.rename(take, to: text)
            }
        }
    }

    private func card(_ take: TakeItem) -> some View {
        let picked = model.picked.contains(take.id)
        return Card(model: model, take: take, picture: library.pictures[take.id], version: versions[take.name], picked: picked, select: { model.pick(take) }, open: { click(take) }) {
            Menu { takeMenu(model.withPicked(take)) } label: { Image(systemName: "ellipsis").foregroundStyle(.white) }
                .menuStyle(.button).buttonStyle(DarkRound()).menuIndicator(.hidden).fixedSize().focusable(false)
                .howTo("Take menu").accessibilityLabel("More for \(take.title)")
        } words: {
            Text(take.title).font(.system(size: 12.5, weight: .medium)).lineLimit(2).help(take.title)
                .onTapGesture(count: 2) { ask(.rename(take), take.title) }
                .onTapGesture { click(take) }
            Text(facts(take)).font(.system(size: 11)).foregroundStyle(.quiet).lineLimit(1).help(take.movie.path)
            TakeReview(model: model, take: take)
            if take.progress.roughAt != nil {
                RoughMark(rough: model.rough, take: take.name)
            }
            if let rough = take.progress.roughTake {
                Text("From a rough take").font(.system(size: 11)).foregroundStyle(.quiet)
                    .howTo("Takes to record", "Planned from \u{201C}\(library.takes.first { $0.name == rough }?.title ?? rough)\u{201D}.")
            }
            if let problem = model.takeProblems[take.name] {
                Text(problem).font(.system(size: 11)).foregroundStyle(Kit.amber)
            }
            status(take)
            if take.misfit == nil, !take.waiting.isEmpty {
                Button { model.startLineUp(take) } label: { Label("Waiting for camera file", systemImage: "sdcard") }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Kit.amber).focusable(false)
                    .howTo("Attach the camera file", "Its real picture is on your camera's card. Click to pick the file.")
            }
            if let host = model.waiting(for: take) {
                Button { model.attach(take.movie, to: host) } label: { Label("Attach to \(host.title)", systemImage: "paperclip") }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Kit.amber).focusable(false).lineLimit(2)
                    .howTo("Attach the camera file", "Makes this the picture of the take you filmed it with. It isn't copied again.")
            }
            footage(take)
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(picked ? .isSelected : [])
        .howTo("Open a take", "Click to play and edit. Cmd-click to select several. Right-click for more.")
        .contextMenu { takeMenu(model.withPicked(take)) }
        .onDrag { organizer.begin(take, selection: model.pickedTakes) }
        .modifier(TakeTarget(organizer: organizer) { organizer.pair(with: take) })
        .modifier(CameraDrop(on: !take.waiting.isEmpty) { model.attach($0, to: take) })
    }

    /// On a picture, so it is dark and not glass.
    private struct DarkRound: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 12, weight: .bold)).frame(width: 26, height: 26)
                .background(.black.opacity(configuration.isPressed ? 0.75 : 0.58), in: Circle()).overlay(Circle().strokeBorder(Kit.line)).contentShape(Circle())
        }
    }

    /// A tall picture with its words under it.
    private struct Card<Corner: View, Words: View>: View {
        let model: AppModel
        let take: TakeItem, picture: NSImage?, version: Int?, picked: Bool
        let select: () -> Void, open: () -> Void
        @ViewBuilder let corner: Corner
        @ViewBuilder let words: Words
        @State private var over = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous)
            VStack(alignment: .leading, spacing: 0) {
                Color.black.opacity(0.35)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .overlay {
                        if take.hasCoveredPicture { Image(systemName: "eye.slash").help("Open the take to see its protected picture.") }
                        else if let picture { Image(nsImage: picture).resizable().scaledToFill() }
                    }
                    .clipped()
                    .overlay { if !take.hasCoveredPicture { HoverPreview(url: take.movie) } }
                    .onTapGesture(perform: open)
                    .accessibilityAction(.default, open)
                    .overlay(alignment: .topLeading) {
                        HStack {
                            PickMark(on: picked, go: select)
                            if let version { CornerPill("v\(version)").help("The newest video you exported.") }
                        }.padding(6)
                    }
                    .overlay(alignment: .bottomLeading) { if take.versions > 0 { CornerPill(FilmVersions.label(take.versions)).help("Versions you saved. Open the take to go from one to another.").padding(6) } }
                    .overlay(alignment: .bottomTrailing) { CornerPill(clockText(take.length)).padding(6) }
                    // Always there for VoiceOver and for a click, seen when the mouse is on the card.
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 4) {
                            TakeCorners(model: model, take: take, hover: over)
                            corner.opacity(over || picked ? 1 : 0)
                        }.padding(6)
                    }
                VStack(alignment: .leading, spacing: 3) { words }
                    .padding(.horizontal, 10).padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
            }
            .background(.white.opacity(picked ? 0.28 : over ? 0.2 : 0.12), in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(picked ? 0.95 : over ? 0.45 : 0.2), lineWidth: picked ? 2 : 1).allowsHitTesting(false) }
            .contentShape(shape)
            .onHover { over = $0 }
        }
    }

    static let dragged = "local.recorder.take"

    /// A video, or an imported take, dropped on a take that's waiting for one.
    private struct CameraDrop: ViewModifier {
        let on: Bool
        let use: (URL) -> Void
        @State private var over = false

        func body(content: Content) -> some View {
            if on {
                content
                    .overlay { if over { RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous).stroke(Kit.amber, lineWidth: 3).allowsHitTesting(false) } }
                    .onDrop(of: [TakesList.dragged, "public.file-url"], isTargeted: $over) { items in
                        guard let item = items.first else { return false }
                        if item.hasItemConformingToTypeIdentifier(TakesList.dragged) {
                            _ = item.loadDataRepresentation(forTypeIdentifier: TakesList.dragged) { data, _ in
                                if let path = data.map({ String(decoding: $0, as: UTF8.self) }) { Task { @MainActor in use(URL(fileURLWithPath: path)) } }
                            }
                        } else {
                            _ = item.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in use(url) } } }
                        }
                        return true
                    }
            } else {
                content
            }
        }
    }

    /// For one take, or for all that are selected.
    @ViewBuilder private func takeMenu(_ takes: [TakeItem]) -> some View {
        let many = takes.count > 1
        Button(many ? "Make Meetings" : "Make Meeting") {
            for take in takes { model.meetings.start(take.movie) }
            model.go(.meetings)
        }.help(HelpCatalog.tip("Meetings, step by step"))
        if let take = takes.first, !many {
            Button("Edit") { model.openEditor(take) }
            Button("Rename...") { ask(.rename(take), take.title) }
            if let edit = model.edit, edit.take.id == take.id { PictureMenu(model: model, edit: edit, shape: false) } else {
                Button("Flip Picture") { model.flip(take) }.help(HelpCatalog.tip("Flip the picture"))
                Button("Replace Picture with Camera File...") { model.startLineUp(take) }.help(HelpCatalog.tip("Replace the picture"))
                Button("Add Second Camera...") { model.startLineUp(take, second: true) }.help(HelpCatalog.tip("Second camera"))
                if take.podcast { Button("Add Guest...") { model.startLineUp(take, guest: true) }.help(HelpCatalog.tip("Add a guest")) }
            }
            if !take.waiting.isEmpty { Button("Stop Waiting for a Camera File") { model.stopWaiting(take) }.help("Keeps the picture it has.") }
            Divider()
        }
        if let take = takes.first, !many { Button("Rough Take") { model.roughTake(take) }.disabled(model.rough.run(on: take.name) != nil).help(HelpCatalog.tip("Rough take")) }
        ReviewMenu(model: model, takes: takes)
        TakeProgressMenu(takes: takes) { model.setPosted($0, for: takes) }
        Divider()
        Button("Reveal in Finder") { model.reveal(takes) }
        Button(many ? "Copy Paths" : "Copy Path") { AppModel.copy(takes.map(\.movie.path).joined(separator: "\n")) }
        if let take = takes.first, !many { ExportsMenu(model: model, take: take); TakeJobsMenu(model: model, jobs: model.jobs, take: take) }
        Divider()
        SaveToMenu(model: model, takes: takes, title: many ? "Save \(takes.count) Videos To" : "Save To")
        if let take = takes.first, !many { Button("Separate Tracks...") { model.showTracks(take) }.help(HelpCatalog.tip("Separate tracks")) }
        if let take = takes.first, !many { TranscriptMenuItems(model: model, take: take) }
        Menu("Move to Project") {
            Button(TakeLibrary.unsorted) { model.move(takes, to: nil) }.disabled(takes.allSatisfy { $0.project == nil })
            ForEach(model.filingProjects, id: \.self) { name in
                Button(name) { model.move(takes, to: name) }.disabled(takes.allSatisfy { $0.project == name })
            }
            Divider()
            Button("New Project...") { ask(.projectFor(takes), "") }
        }
        .disabled(model.state != .idle)
        Divider()
        if let take = takes.first, !many { Button(model.picked.contains(take.id) ? "Unselect" : "Select") { model.pick(take) } }
        Button("Select All") { model.pickAll() }
        Divider()
        Button(many ? "Move \(takes.count) Takes to Trash..." : "Move to Trash...") { model.askTrash(takes) }
            .help("With their edits. You can get them back from the Trash.")
    }

    @ViewBuilder private var projectMenu: some View {
        let name = library.all ? nil : library.current
        ImportMenu(model: model)
        Divider()
        if library.all { Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([library.root]) } } else { Button("Reveal in Finder") { model.revealProject(name) } }
        SaveToMenu(model: model, takes: library.projectTakes, title: "Save All Videos To").disabled(library.projectTakes.isEmpty)
        Menu("Move All Takes to") {
            Button(TakeLibrary.unsorted) { model.move(library.projectTakes, to: nil) }.disabled(!library.all && name == nil)
            ForEach(model.filingProjects, id: \.self) { other in Button(other) { model.move(library.projectTakes, to: other) }.disabled(!library.all && other == name) }
            Divider()
            Button("New Project...") { ask(.projectFor(library.projectTakes), "") }
        }
        .disabled(library.projectTakes.isEmpty || library.all)
        Divider()
        Button("New Project...") { ask(.newProject, "") }
        if !library.all, let name {
            Button("Rename Project...") { ask(.renameProject(name), name) }
            Divider()
            Button("Move Project to Trash...") { model.askTrash(project: name) }
        }
    }

    @ViewBuilder private func footage(_ take: TakeItem) -> some View {
        switch model.footageStatus[take.name] {
        case .waiting?, .running?:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Sending to Footage") }.font(.system(size: 11)).foregroundStyle(.quiet)
        case let .failed(why)?:
            Text("Not sent to Footage: \(why)").font(.system(size: 11)).foregroundStyle(Color(hex: 0xff9aa3)).lineLimit(6).help(why)
        default:
            if model.isInFootage(take.name) {
                Label("In Footage", systemImage: "film.stack").font(.system(size: 11)).foregroundStyle(.quiet).howTo("Takes in Footage", "Footage has a copy of this take.")
            }
        }
    }

    private func facts(_ take: TakeItem) -> String {
        var out = library.all ? [take.project ?? TakeLibrary.unsorted] : []
        out.append(sizeText(take.bytes))
        if take.width > 0 { out.append("\(take.width)x\(take.height)") }
        if take.stars > 0 { out.append("\(take.stars) \(take.stars == 1 ? "star" : "stars")") }
        return out.joined(separator: "   ")
    }

    @ViewBuilder private func status(_ take: TakeItem) -> some View {
        switch model.takeStatus[take.name] {
        case nil: EmptyView()
        case .waiting, .running:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text((model.takeAfter[take.name] ?? .nothing).busy)
            }
            .font(.system(size: 11)).foregroundStyle(.quiet)
        case .saved:
            Label((model.takeAfter[take.name] ?? .nothing).done, systemImage: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Kit.green)
        case .local:
            Label("Saved on this Mac", systemImage: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Kit.green)
        case let .failed(why):
            Text(why).font(.system(size: 11)).foregroundStyle(Color(hex: 0xff9aa3)).lineLimit(8).help(why)
        }
    }
}

/// Says the open take is being sent to Footage, or is there.
struct FootageButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    let take: TakeItem

    var body: some View {
        let status = model.footageStatus[take.name]
        if model.hasFootage {
            if status == .waiting || status == .running {
                HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Sending").fixedSize() }.foregroundStyle(.quiet)
            } else if model.isInFootage(take.name) {
                Label("In Footage", systemImage: "film.stack").fixedSize().foregroundStyle(.quiet).howTo("Takes in Footage", "Footage has a copy of this take.")
            }
            // Sending by hand is gone: Settings sends every take by itself, for whoever has Footage.
        }
    }
}
