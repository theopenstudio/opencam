import SwiftUI

/// The projects as folders, across the top of the Cutting room: All Takes, Unsorted and each project, with how many takes are in it.
/// A click shows that folder. Dropping takes on a folder moves them there, all the selected ones if the dragged take is one of them.
struct ProjectFolders: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    let newProject: () -> Void
    let rename: (String) -> Void
    /// The folder to go to, after being asked about unused parts in this one.
    @State private var leaving: Destination?

    private struct Destination { let project: String?, unused: [TakeItem] }

    var body: some View {
        let counts = library.counts
        Flow(spacing: 6, line: 6) {
            Folder(model: model, name: TakeLibrary.allTakes, icon: "square.grid.2x2", count: counts.values.reduce(0, +), on: library.all, drop: nil) { show(all: true, nil) }
                .howTo("Projects", "Every take you recorded or imported, in every project.")
            Folder(model: model, name: TakeLibrary.unsorted, icon: "tray", count: counts[""] ?? 0, on: !library.all && library.current == nil, drop: { model.move($0, to: nil) }) { show(all: false, nil) }
                .howTo("Projects", "Takes that aren't in a project. Drag takes here to take them out of one.")
            ForEach(model.filingProjects, id: \.self) { name in
                Folder(model: model, name: name, icon: "folder", count: counts[name] ?? 0, on: !library.all && library.current == name, drop: { model.move($0, to: name) }) { show(all: false, name) }
                    .howTo("Projects", "Click to see its takes. Drag takes onto it to move them in. Right-click to rename or delete.")
                    .contextMenu {
                        Button("Rename Project...") { rename(name) }.disabled(!library.projects.contains(name))
                        Button("Reveal in Finder") { model.revealProject(name) }.disabled(!library.projects.contains(name))
                        Divider()
                        Button("Move Project to Trash...") { model.askTrash(project: name) }.disabled(!library.projects.contains(name))
                    }
            }
            Button { newProject() } label: { Label("New Project", systemImage: "plus") }
                .buttonStyle(.pill).controlSize(.small).focusable(false)
                .howTo("Projects", "Makes a folder for a series, a client or a theme. New takes are saved in the project you are in.")
        }
        .disabled(model.state != .idle)
        .confirmationDialog(
            "Clean up unused parts before you go?",
            isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), presenting: leaving
        ) { to in
            Button("Move to Trash", role: .destructive) { model.cleanUp(to.unused); open(to.project) }
            Button("Keep Them") { open(to.project) }
            Button("Cancel", role: .cancel) {}
        } message: { to in
            Text("\(to.unused.count) \(to.unused.count == 1 ? "part" : "parts") you deleted or undid, \(sizeText(to.unused.reduce(0) { $0 + $1.bytes })). Nothing uses them.")
        }
    }

    /// All Takes only changes what is listed. A project is also where new takes go, as in Record.
    private func show(all: Bool, _ project: String?) {
        if all {
            guard !library.all else { return }
            model.pickNone()
            library.all = true
            return
        }
        guard library.all || project != library.current else { return }
        model.pickNone()
        let unused = project == library.current ? [] : library.unusedInProject()
        if unused.isEmpty { open(project) } else { leaving = .init(project: project, unused: unused) }
    }

    private func open(_ project: String?) {
        library.all = false
        library.current = project
    }

    /// The takes a drop means: every selected take when the dragged one is selected, or just that one.
    static func dropped(_ path: String, model: AppModel) -> [TakeItem] {
        guard let take = model.library.takes.first(where: { $0.movie.path == path }) else { return [] }
        let picked = model.pickedTakes
        return picked.contains { $0.id == take.id } ? picked : [take]
    }

    private struct Folder: View {
        let model: AppModel
        let name: String, icon: String, count: Int, on: Bool
        let drop: (([TakeItem]) -> Void)?
        let open: () -> Void
        @State private var over = false

        var body: some View {
            Button(action: open) {
                HStack(spacing: 6) {
                    Image(systemName: over ? "folder.fill.badge.plus" : on && icon == "folder" ? "folder.fill" : icon)
                    Text(name.count > 28 ? name.prefix(27) + "\u{2026}" : name)
                    Text("\(count)").monospacedDigit().foregroundStyle(.quiet)
                }
            }
            .buttonStyle(.pill(on: on || over)).controlSize(.small).focusable(false)
            .help(name)
            .accessibilityLabel("\(name), \(count) \(count == 1 ? "take" : "takes")")
            .accessibilityAddTraits(on ? .isSelected : [])
            .modifier(Target(on: drop != nil, over: $over) { path in
                guard let drop else { return }
                let takes = ProjectFolders.dropped(path, model: model)
                if !takes.isEmpty { drop(takes) }
            })
        }
    }

    /// Takes dragged from the Cutting room.
    private struct Target: ViewModifier {
        let on: Bool
        @Binding var over: Bool
        let use: (String) -> Void

        func body(content: Content) -> some View {
            if on {
                content.onDrop(of: [TakesList.dragged], isTargeted: $over) { items in
                    guard let item = items.first(where: { $0.hasItemConformingToTypeIdentifier(TakesList.dragged) }) else { return false }
                    _ = item.loadDataRepresentation(forTypeIdentifier: TakesList.dragged) { data, _ in
                        if let path = data.map({ String(decoding: $0, as: UTF8.self) }) { Task { @MainActor in use(path) } }
                    }
                    return true
                }
            } else {
                content
            }
        }
    }
}
