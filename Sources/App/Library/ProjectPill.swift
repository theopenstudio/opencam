import SwiftUI

/// The project takes go in. The same one in Record and the Cutting room, so it is never a question where a take went.
struct ProjectPill: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    /// Off where there is no room for them.
    var words = true
    @State private var asking: Ask?
    @State private var text = ""
    /// The project to go to, after being asked about unused parts in this one.
    @State private var leaving: Destination?

    private struct Destination { let project: String?, unused: [TakeItem] }
    private enum Ask: Equatable { case new, rename(String) }

    var body: some View {
        PillMenu {
            Picker("Project", selection: Binding(get: { library.current }, set: { go($0) })) {
                Text(TakeLibrary.unsorted).tag(String?.none)
                ForEach(model.filingProjects, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button("New Project...") { text = ""; asking = .new }
            if let name = library.current, library.projects.contains(name) { Button("Rename Project...") { text = name; asking = .rename(name) } }
        } face: {
            Image(systemName: "folder")
            let name = library.current ?? "Project"
            if words { Text(name.count > 24 ? name.prefix(23) + "\u{2026}" : name) }
        }
        .fixedSize().focusable(false)
        .disabled(model.state != .idle)
        .howTo("Projects", library.current == nil ? "Pick a project. With none selected, new takes go to Unsorted (Inbox.ftc)." : "Pick a project. New takes are saved in it.")
        .accessibilityLabel(library.current.map { "Project: \($0)" } ?? "Project, none selected")
        .alert(asking == .new ? "New project" : "Rename project", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            TextField("Name", text: $text)
            Button("Save") {
                guard let asking else { return }
                model.attempt {
                    switch asking {
                    case .new: try library.addProject(text)
                    case let .rename(name): try model.renameProject(name, to: text)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Clean up unused parts before you go?",
            isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), presenting: leaving
        ) { to in
            Button("Move to Trash", role: .destructive) { model.cleanUp(to.unused); library.current = to.project }
            Button("Keep Them") { library.current = to.project }
            Button("Cancel", role: .cancel) {}
        } message: { to in
            Text("\(to.unused.count) \(to.unused.count == 1 ? "part" : "parts") you deleted or undid, \(sizeText(to.unused.reduce(0) { $0 + $1.bytes })). Nothing uses them.")
        }
    }

    private func go(_ project: String?) {
        guard project != library.current else { return }
        model.pickNone()
        let unused = library.unusedInProject()
        if unused.isEmpty { library.current = project } else { leaving = .init(project: project, unused: unused) }
    }
}
