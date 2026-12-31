import Document
import Interop
import SwiftUI

/// All footage, and B-roll: the same grid with only B-roll in it.
struct ClipsRoom: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryModel
    @StateObject var organizer = TakeOrganizer()
    let place: LibraryPlace

    var body: some View {
        // Once: both the count and the grid need it.
        let rows = library.rows(place)
        VStack(alignment: .leading, spacing: Kit.Space.m) {
            LibraryHeader(library: library, place: place, caption: caption(rows.count), onImport: { model.askImport() }, onExport: { library.askExport() }) {
                LibrarySearchField(library: library)
            }
            if place == .all {
                Flow {
                    WorkflowTabs(scope: $library.workflow).tourStop(.takes)
                    Button("New shoot") { model.newRecording() }.buttonStyle(.pill).howTo("Review takes, step by step")
                }
            }
            ClipFilters(library: library, place: place)
            ArchiveBar(library: library)
            LibraryNotes(library: library)
            if !library.picked.isEmpty { PickedBar(model: model, library: library) }
            TakeDropTray(organizer: organizer, model: model, library: model.library)
            if rows.isEmpty {
                ApartDrives(library: library, place: place)
                LibraryEmpty(library: library, place: place)
            } else { grid(rows) }
        }
        .modifier(OrganizeGrid(organizer: organizer, model: model))
        .onChange(of: rows.map(\.clip.id)) { organizer.cancel() }
    }

    private func caption(_ shown: Int) -> String {
        let all = library.listed.count { place != .broll || $0.sections.contains(LibraryModel.broll) }
        return shown == all ? "\(all) clip\(all == 1 ? "" : "s")" : "\(shown) of \(all) clips"
    }

    private func cards(_ rows: [LibrarySearch.Hit]) -> some View {
        ForEach(rows, id: \.clip.id) { hit in
            VStack(alignment: .leading, spacing: 4) {
                if place == .all, let take = library.originalTake(hit.clip) {
                    ClipCard(model: model, library: library, hit: hit)
                        .onDrag { organizer.begin(take, selection: library.pickedClips.compactMap(library.originalTake)) }
                        .modifier(TakeTarget(organizer: organizer) { organizer.pair(with: take) })
                } else { ClipCard(model: model, library: library, hit: hit) }
                if place == .all, let take = library.take(hit.clip) {
                    TakeReview(model: model, take: take, fallback: hit.clip.summary ?? library.said[hit.clip.id]?.first?.text)
                }
            }
        }
    }

    private func grid(_ rows: [LibrarySearch.Hit]) -> some View {
        ScrollView {
            ApartDrives(library: library, place: place).padding(.bottom, 8)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 320), spacing: Kit.gap, alignment: .top)], spacing: 16) {
                if place == .all && library.sort == .newest {
                    ForEach(library.groups(rows)) { group in
                        Section { cards(group.items) } header: { group.heading }
                    }
                } else { cards(rows) }
            }
            .padding(.bottom, 20)
        }
        .scrollIndicators(.never)
    }
}

/// A room's name, how much is in it, and its controls.
struct LibraryHeader<Controls: View>: View {
    @ObservedObject var library: LibraryModel
    let place: LibraryPlace, caption: String
    var onImport: (() -> Void)? = nil
    var onExport: (() -> Void)? = nil
    @ViewBuilder let controls: Controls

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 8) { words; Spacer(minLength: 12); controls }
            VStack(alignment: .leading, spacing: 10) { words; HStack(spacing: 8) { controls } }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                KitLabel(caption)
                if library.busy != nil || library.state == .loading { ProgressView().controlSize(.mini) }
            }
            HStack(spacing: 12) {
                RoomTitle(place.label).howTo(place.help)
                if let onImport {
                    HStack(spacing: 6) {
                        titleButton("Import", icon: "square.and.arrow.down", action: onImport)
                            .howTo("Import a video")
                        if let onExport {
                            titleButton("Export", icon: "square.and.arrow.up", action: onExport)
                                .disabled(library.pickedClips.isEmpty || library.busy != nil)
                                .howTo("Export selected footage")
                        }
                    }
                }
            }
        }
        .fixedSize()
    }

    private func titleButton(_ name: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(name, systemImage: icon)
                .font(.kit(.small)).fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Kit.quiet)
    }
}

struct LibrarySearchField: View {
    @ObservedObject var library: LibraryModel

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium))
            TextField("", text: $library.query, prompt: Text("Search titles, tags and what was said").foregroundColor(Kit.quiet))
                .textFieldStyle(.plain).font(.kit(.small))
                .onExitCommand { library.query = "" }
                .accessibilityLabel("Search titles, tags and what was said")
            if !library.query.isEmpty {
                Button { library.query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)) }.buttonStyle(.plain).accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 12).frame(minWidth: 170, idealWidth: 290, maxWidth: 290).frame(height: 28)
        .background(Kit.fill, in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
        .howTo("Search your footage")
    }
}

private struct SortMenu: View {
    @ObservedObject var library: LibraryModel

    var body: some View {
        PillMenu {
            Picker("Sort", selection: $library.sort) {
                ForEach(LibraryFilter.Sort.allCases, id: \.self) { Text($0.label) }
            }.pickerStyle(.inline).labelsHidden()
        } face: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
        .fixedSize()
        .accessibilityLabel("Sort")
        .accessibilityValue(library.sort.label)
        .help(library.sort.label)
    }
}

/// One row of independent filters for the library grid.
private struct ClipFilters: View {
    @ObservedObject var library: LibraryModel
    let place: LibraryPlace

    private static let locations = [("library", "Library drive"), ("archive", "Archive drive"), ("inbox", "On this Mac, waiting to be filed"), ("recorder", "Takes"), ("card", "On a card"), ("mac", "Left on this Mac"), (LibraryClip.made, "Made by AI")]

    var body: some View {
        let clips = place == .broll ? library.listed.filter { $0.sections.contains(LibraryModel.broll) } : library.listed
        let labels = choices(clips.flatMap(\.sections).filter { place != .broll || $0 != LibraryModel.broll })
        let count = library.hits.count { hit in
            place == .broll ? hit.clip.sections.contains(LibraryModel.broll) : library.matchesWorkflow(hit.clip)
        }
        let all = library.filter == LibraryFilter()
        Flow(spacing: 6, line: 6) {
            Button { library.filter = LibraryFilter() } label: {
                HStack(spacing: 6) { Text("All"); CountPill(count) }
            }
            .buttonStyle(.pill(on: all))
            .accessibilityAddTraits(all ? .isSelected : [])
            menu("Label", \.section, labels + (clips.contains { $0.sections.isEmpty } ? [("", "Unlabelled")] : []))
            menu("Location", \.place, Self.locations.filter { p in clips.contains { $0.place == p.0 } })
            menu("Camera", \.camera, choices(clips.map(\.camera)))
            menu("Status", \.status, LibraryModel.statuses + [(LibraryFilter.unsorted, "Not sorted")])
            if place == .broll {
                Button("Not used yet") { library.filter.unused.toggle() }
                    .buttonStyle(.pill(on: library.filter.unused)).howTo("Not used yet")
            }
            SortMenu(library: library)
        }
    }

    private func choices(_ all: [String]) -> [(String, String)] {
        Set(all.filter { !$0.isEmpty }).sorted().map { ($0, $0) }
    }

    private func menu(_ name: String, _ path: WritableKeyPath<LibraryFilter, String?>, _ values: [(String, String)]) -> some View {
        let value = library.filter[keyPath: path]
        let selection = Binding(get: { library.filter[keyPath: path] }, set: { library.filter[keyPath: path] = $0 })
        let selected = value.map { picked in values.first { $0.0 == picked }?.1 ?? picked }
        return PillMenu {
            Picker(name, selection: selection) {
                Text("All").tag(String?.none)
                ForEach(values, id: \.0) { Text($0.1).tag(String?.some($0.0)) }
            }.pickerStyle(.inline).labelsHidden()
        } face: {
            Text(selected.map { "\(name) · \($0)" } ?? name).frame(maxWidth: 180)
        }
        .fixedSize()
        .accessibilityLabel(name)
        .accessibilityValue(selected ?? "All")
        .howTo("Filter your footage")
    }
}

struct SectionPills: View {
    @ObservedObject var library: LibraryModel
    let place: LibraryPlace
    /// In the Cutting room's panel: one row that scrolls sideways, and Not used yet is always there.
    var small = false

    var body: some View {
        let sections = library.sections(place, most: small ? 40 : 7)
        if library.hasFootage, !library.isOld, !library.listed.isEmpty {
            if small { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { pills(sections) } } } else { Flow(spacing: 6, line: 6) { pills(sections) } }
        }
    }

    @ViewBuilder private func pills(_ sections: [(name: String, count: Int)]) -> some View {
        pill("All", library.total(place), on: library.filter.section == nil) { library.filter.section = nil }
        if place == .broll || small { Button("Not used yet") { library.filter.unused.toggle() }.buttonStyle(.pill(on: library.filter.unused)).howTo("Not used yet") }
        ForEach(sections, id: \.name) { s in
            pill(s.name, s.count, on: library.filter.section == s.name) { library.filter.section = library.filter.section == s.name ? nil : s.name }
        }
    }

    private func pill(_ name: String, _ count: Int, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { HStack(spacing: 6) { Text(name); CountPill(count) } }.buttonStyle(.pill(on: on)).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What went wrong, and how the last change went.
struct LibraryNotes: View {
    @ObservedObject var library: LibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem = library.problem {
                NoticeRow(message: problem, kind: .careful, compact: true, onDismiss: { library.problem = nil }, extra: EmptyView())
            }
            if let trouble = library.trouble {
                NoticeRow(message: trouble, kind: .careful, compact: true,
                          extra: Button("Try Again") { library.reload() })
            }
            if library.isOld {
                NoticeRow(message: "Update Footage to see titles and sections here, and to edit and move clips.", kind: .plain, compact: true, extra: EmptyView())
            }
            if !library.writing.isEmpty {
                NoticeRow(message: "Claude is describing \(library.writing.count == 1 ? "1 clip" : "\(library.writing.count) clips") again. You can go on.",
                          kind: .activity, identity: "describing", compact: true, extra: ProgressView().controlSize(.small))
            }
            if let told = library.told {
                NoticeRow(message: told, kind: .success, compact: true, extra: EmptyView())
            }
        }
    }
}

struct LibraryEmpty: View {
    @ObservedObject var library: LibraryModel
    let place: LibraryPlace

    var body: some View {
        VStack(spacing: 10) {
            if library.state == .loading || library.state == .empty {
                ProgressView()
                Text("Reading your footage")
            } else {
                Text(text).multilineTextAlignment(.center)
            }
            if place == .all && (library.workflow != .all || !library.query.isEmpty || library.filter != LibraryFilter()) {
                Button("Show all footage") { library.filter = LibraryFilter(); library.workflow = .all; library.query = "" }.buttonStyle(.pill)
            } else if library.filter != LibraryFilter(), library.query.isEmpty { Button("Show Everything") { library.filter = LibraryFilter() }.buttonStyle(.pill) }
        }
        .font(.kit(.body)).frame(maxWidth: 440).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var text: String {
        if !library.query.isEmpty, place == .all || place == .broll { return "Nothing matches \u{201C}\(library.query)\u{201D}. Try a word you said in the clip." }
        if library.filter != LibraryFilter() { return "No clips like that." }
        if place == .all, library.workflow == .done { return "Mark a take as posted to see it here." }
        if place == .all, library.workflow != .all, !library.listed.isEmpty { return "No clips in \(library.workflow.rawValue)." }
        if place == .finished, library.finishedWorkflow == .done { return "Mark a take as posted to see its videos here." }
        if place == .finished, !library.finished.isEmpty { return "No current videos." }
        let apart = library.apart(place)
        if !apart.isEmpty { return apart.contains { $0.count != nil } ? "Nothing here outside the archive." : "Nothing here now. Plug in a drive to see what is on it." }
        switch place {
        case .all: return library.hasFootage ? "No clips yet. Plug in a camera's card, or record a take." : "Your takes show here. Record one, or import a video."
        case .broll: return library.hasFootage ? "No B-roll yet. Open a clip and give it the section B-roll." : "B-roll comes from Footage, which sorts what your cameras film. It isn't on this Mac."
        case .finished: return "Videos you export from a take show here."
        case .photos: return library.hasFootage ? "No photos yet. Plug in the camera's card and they show here." : "Photos come from Footage, which copies them from your camera's card. It isn't on this Mac."
        }
    }
}

// MARK: A clip in the grid

struct ClipCard: View {
    let model: AppModel
    @ObservedObject var library: LibraryModel
    let hit: LibrarySearch.Hit
    @State private var over = false

    private var clip: LibraryClip { hit.clip }

    var body: some View {
        let on = library.picked.contains(clip.id)
        let protected = clip.isTake && library.take(clip)?.hasCoveredPicture != false
        Button(action: press) {
            VStack(alignment: .leading, spacing: 2) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if protected { Image(systemName: "eye.slash").help("Open the take to see its protected picture.") }
                        else { Thumb(url: clip.picture ?? clip.plays) }
                    }
                    .overlay { if !protected && library.shown == .all { HoverPreview(url: clip.preview ?? clip.plays) } }
                    .overlay(alignment: .topLeading) { if clip.isMade { CornerPill("Made by AI").padding(7) } else if library.hasFootage { CornerPill(clip.sections.first ?? (clip.isTake ? "Take" : "Unsorted")).padding(7) } }
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 5) {
                            if let n = library.take(clip)?.versions, n > 0 { CornerPill(FilmVersions.label(n)) }
                            if !clip.usedIn.isEmpty { CornerPill("Used in \(clip.usedIn.count)") }
                        }
                        .padding(7)
                    }
                    .overlay(alignment: .bottomTrailing) { if clip.length > 0 { CornerPill(clockText(clip.length)).padding(7) } }
                    .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous).strokeBorder(.white.opacity(on ? 1 : over ? 0.55 : 0.2), lineWidth: on ? 2 : 1) }
                Text(clip.label).font(.system(size: 12.5, weight: .medium)).lineLimit(1).padding(.top, 5)
                if library.shown != .all || library.take(clip) == nil || hit.moment != nil { Text(under).font(.system(size: 11.5)).foregroundStyle(.quiet).lineLimit(hit.moment == nil ? 1 : 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 4) {
                if library.shown == .all, let take = library.originalTake(clip) {
                    TakeCorners(model: model, take: take, hover: over)
                }
                if library.shown == .all || over || !library.picked.isEmpty {
                    PickMark(on: on) { library.pick(clip.id, range: false) }
                }
            }.padding(6)
        }
        .onHover { over = $0 }
        .contextMenu { ClipMenu(library: library, clips: on ? library.pickedClips : [clip]) }
        .accessibilityLabel("\(clip.label), \(clockText(clip.length))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The words that matched, with when they were said, or what the clip is about.
    private var under: String {
        if let m = hit.moment { return "\(clockText(m.start))  \u{201C}\(m.text.trimmingCharacters(in: .whitespaces))\u{201D}" }
        let details = !clip.topics.isEmpty ? clip.topics.prefix(4).joined(separator: ", ") : clip.filmed.map { $0.formatted(date: .abbreviated, time: .standard) } ?? clip.camera
        if library.shown == .all, let stage = library.take(clip)?.stage { return "\(stage.rawValue) · \(details)" }
        return details
    }

    private func press() {
        let keys = NSEvent.modifierFlags
        if keys.contains(.shift) || keys.contains(.command) || !library.picked.isEmpty { return library.pick(clip.id, range: keys.contains(.shift)) }
        library.openClip(clip.id, at: hit.moment?.start)
    }
}

/// Click to select, without a key.
struct PickMark: View {
    let on: Bool, go: () -> Void

    var body: some View {
        Button(action: go) {
            Image(systemName: on ? "checkmark" : "circle").font(.system(size: 11, weight: .bold)).foregroundStyle(on ? .black : .white)
                .frame(width: 22, height: 22).background(on ? .white : .black.opacity(0.58), in: Circle()).overlay(Circle().strokeBorder(Kit.line))
        }
        .buttonStyle(.plain).focusable(false).accessibilityLabel(on ? "Selected" : "Select")
    }
}

/// What can be done with one clip or several: in its right-click menu, and on its page.
struct ClipMenu: View {
    @ObservedObject var library: LibraryModel
    let clips: [LibraryClip]

    var body: some View {
        let takes = library.workflowTakes(clips)
        if !takes.isEmpty, let set = library.setPosted {
            TakeProgressMenu(takes: takes) { set($0, takes) }
            Divider()
        }
        let ids = clips.map(\.id), can = library.hasFootage && !library.isOld && library.trouble == nil && !clips.contains(where: \.isMade)
        if can {
            if clips.count == 1 { Button("Edit Title and Description") { library.openToEdit(clips[0].id) } }
            Button("Describe Again with Claude") { Task { await library.describe(ids) } }.disabled(ids.allSatisfy(library.writing.contains))
            Divider()
            Menu("Status") {
                ForEach(LibraryModel.statuses, id: \.0) { s in Button(s.1) { edit(ids, ClipEdit(status: s.0)) } }
                Button("Not Sorted") { edit(ids, ClipEdit(status: "")) }
            }
            if !library.ideas.isEmpty {
                Menu("Idea") {
                    ForEach(library.ideas) { i in Button(i.title) { edit(ids, ClipEdit(idea: i.slug)) } }
                    Divider()
                    Button("No Idea") { edit(ids, ClipEdit(idea: "")) }
                }
            }
            Menu("Sections") {
                ForEach(library.list.sections, id: \.self) { s in
                    let all = clips.allSatisfy { $0.sections.contains(s) }
                    Toggle(s, isOn: Binding(get: { all }, set: { _ in
                        var e = ClipEdit()
                        if all { e.removeSections = [s] } else { e.addSections = [s] }
                        edit(ids, e)
                    }))
                }
            }
            let tags = Set(library.clips.flatMap(\.tags)).sorted()
            if !tags.isEmpty {
                Menu("Tags") {
                    ForEach(tags, id: \.self) { t in
                        let all = clips.allSatisfy { $0.tags.contains(t) }
                        Toggle(t, isOn: Binding(get: { all }, set: { _ in
                            var e = ClipEdit()
                            if all { e.removeTags = [t] } else { e.addTags = [t] }
                            edit(ids, e)
                        }))
                    }
                }
            }
            Divider()
            MoveMenu(library: library, clips: clips)
        }
        if clips.count == 1, takes.count == 1 { TranscriptMenuItems(take: takes[0]) }
        if clips.count == 1, let file = clips[0].plays { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
        if can || clips.allSatisfy(\.isTake) {
            Divider()
            Button("Delete...", role: .destructive) { library.askDelete(clips) }
        }
    }

    private func edit(_ ids: [String], _ e: ClipEdit) { Task { await library.edit(ids, e) } }
}

struct MoveMenu: View {
    @ObservedObject var library: LibraryModel
    let clips: [LibraryClip]

    var body: some View {
        Menu("Move to") {
            ForEach(library.spots.filter { spot in clips.contains { LibraryModel.spot($0) != spot.to } }) { spot in
                Button(spot.mounted ? spot.name + "..." : "\(spot.name) (not plugged in)") { library.askMove(clips, to: spot.to) }.disabled(!spot.mounted)
            }
        }
    }
}

/// What to do with the clips that are selected.
private struct PickedBar: View {
    let model: AppModel
    @ObservedObject var library: LibraryModel
    @State private var tag = ""

    var body: some View {
        let clips = library.pickedClips, ids = clips.map(\.id)
        let takes = library.workflowTakes(clips)
        Flow {
            Text("\(clips.count) selected").font(.kit(.row))
            Button("Select all") { library.pickAll(library.rows(library.shown ?? .all).map(\.clip.id)) }.buttonStyle(.pill)
            if !takes.isEmpty && clips.allSatisfy({ library.originalTake($0) != nil }) {
                ReviewSelection(model: model, takes: takes)
            }
            if library.hasFootage, !library.isOld, !clips.allSatisfy({ library.originalTake($0) != nil }) {
                TextField("", text: $tag, prompt: Text("Add a tag").foregroundColor(Kit.quiet)).textFieldStyle(.plain).font(.kit(.small))
                    .padding(.horizontal, 12).frame(width: 110, height: 28)
                    .background(Kit.fill, in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
                    .onSubmit {
                        var e = ClipEdit()
                        e.addTags = [tag.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }
                        tag = ""
                        Task { await library.edit(ids, e) }
                    }
            }
            if library.hasFootage && !library.isOld || !library.workflowTakes(clips).isEmpty {
                PillMenu { ClipMenu(library: library, clips: clips) } face: { Text("Change") }.fixedSize()
            }
            if library.hasFootage && !library.isOld || clips.allSatisfy(\.isTake) {
                Button(clips.allSatisfy({ library.originalTake($0) != nil }) ? "Trash…" : "Delete...") { library.askDelete(clips) }.buttonStyle(.pill(tint: Kit.stop))
            }
            Button("Select none") { library.pickNone() }.buttonStyle(.pill)
        }
        .padding(.horizontal, 12).padding(.vertical, 7).plate()
        .disabled(library.busy != nil)
    }
}
