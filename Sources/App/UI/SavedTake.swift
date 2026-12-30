import SwiftUI

/// What is on screen once a new take is stopped. What is done with its files is `AfterTake`.
enum AfterStop: String, CaseIterable, Identifiable {
    case open, stay

    static let key = "afterStop"
    var id: String { rawValue }
    var label: String { self == .open ? "Open it in the editor" : "Stay in the Studio" }

    static func saved(_ defaults: UserDefaults = .standard) -> AfterStop { defaults.string(forKey: key).flatMap(AfterStop.init) ?? .open }
}

/// The new take that was just saved, until it's put away, edited, or something else is opened or recorded.
struct SavedTake: Equatable {
    let movie: URL, title: String, length: Double
    /// It ended while you looked at another page, so it is said there.
    var anywhere = false

    static func words(_ title: String, _ length: Double) -> String { "\(title) is saved. \(Home.time(length))" }

    /// For a narrow window, so a long name doesn't take a second line from the picture.
    static func short(_ title: String) -> String { title.count > 20 ? title.prefix(18).trimmingCharacters(in: .whitespaces) + "..." : title }
}

extension AppModel {
    /// After a new take is closed: opens it at `openAt`, or stays, and says that it's saved.
    /// Whatever was started or opened while the take was being read comes first.
    func saved(_ movie: URL, openAt: Double?, says: Bool = true) {
        let atHome = previewAtHome, away = looking != nil
        Task {
            // Opened or not, Home is done with a take it started.
            defer { if !hasTake, !warming { endHomeTake() } }
            let item = await TakeLibrary.item(movie)
            guard state == .idle, !hasTake, !warming, !placing, asked == nil, over == nil, edit == nil, away || room == studio || atHome && room == .home else { return }
            // A script that is being changed is saved first, as when you go to another room.
            if let openAt, endScriptEdit(keep: true) {
                openEditor(item)
                guard let edit else { return }
                edit.start(at: openAt)
            }
            if says { savedTake = SavedTake(movie: movie, title: item.title, length: item.length, anywhere: away) }
        }
    }

    /// From the line in Record.
    func openSaved() {
        guard let savedTake else { return }
        saved(savedTake.movie, openAt: 0)
    }

    /// Record, ready for a new take.
    func newRecording() { go(.record) }

    /// It was made a moment ago, and Put it back is right there, so nothing is asked.
    func trashSaved() {
        guard let edit, savedTake?.movie == edit.take.movie else { return }
        deleteNow(edit.take)
    }

    /// A take made a moment ago: to the Trash at once, as Put it back follows. Says why when it can't.
    func deleteNow(_ take: TakeItem) {
        if edit?.take.id == take.id { edit?.pause() }
        trash([take])
    }
}

/// Says that the new take is saved: over the editor with what to do next, and in Record with a button to open it.
struct SavedTakeNotice: View {
    @ObservedObject var model: AppModel
    /// The take a project is being named for.
    @State private var naming: URL?
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) { line }
            .alert("New project from this take", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                TextField("Name", text: $name)
                Button("Save") {
                    guard let movie = naming else { return }
                    let name = name
                    Task { await model.startProject(name, from: movie) }
                }
                Button("Cancel", role: .cancel) {}
            }
    }

    @ViewBuilder private var line: some View {
        if let saved = model.savedTake, model.over == nil {
            if let edit = model.edit {
                if edit.take.movie == saved.movie { SavedTakeBar(model: model, edit: edit, saved: saved) { ask(saved.movie, edit.take.title) } }
            } else if model.recording || model.previewAtHome || saved.anywhere, model.state == .idle {
                SavedTakeRow(model: model, title: saved.title, saved: saved) {
                    HStack(spacing: 8) {
                        Button("Open it") { model.openSaved() }.focusable(false).howTo("After you stop", "Opens this take in the editor.")
                        DeleteNowButton(model: model, library: model.library, movie: saved.movie)
                        TakeProjectMenu(model: model, library: model.library, movie: saved.movie) { ask(saved.movie, saved.title) }
                    }
                }
            }
        }
    }

    private func ask(_ movie: URL, _ title: String) { (naming, name) = (movie, title) }
}

/// Delete on a line that says a take is saved.
struct DeleteNowButton: View {
    let model: AppModel
    @ObservedObject var library: TakeLibrary
    let movie: URL

    var body: some View {
        if let take = library.takes.first(where: { $0.movie.standardizedFileURL == movie.standardizedFileURL }) {
            Button { model.deleteNow(take) } label: { Label("Delete", systemImage: "trash") }
                .focusable(false).howTo("Delete what you just recorded", "Moves this take to the Mac's Trash. You can put it back.")
        }
    }
}

/// Which project the new take is in, to put it in another or in one made for it.
private struct TakeProjectMenu: View {
    let model: AppModel
    @ObservedObject var library: TakeLibrary
    let movie: URL
    /// The longest project name on its face.
    var most = 18
    let new: () -> Void

    var body: some View {
        let project = TakeLibrary.project(of: movie)
        PillMenu {
            Picker("Project", selection: Binding(get: { project }, set: { to in Task { await model.fileTake(movie, in: to) } })) {
                Text(TakeLibrary.unsorted).tag(String?.none)
                ForEach(library.projects, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button("New project from this...", action: new)
        } face: {
            Image(systemName: "folder")
            let name = project ?? "Project"
            Text(name.count > most ? name.prefix(most - 1) + "\u{2026}" : name)
        }
        .fixedSize().focusable(false)
        .howTo("After you stop", "Puts this take in a project, or makes a new project that starts from it.")
        .accessibilityLabel(project.map { "Project: \($0)" } ?? "Project, none selected")
    }
}

private struct SavedTakeBar: View {
    @ObservedObject var model: AppModel
    /// It may be renamed, and can be continued once it has loaded.
    @ObservedObject var edit: EditorModel
    let saved: SavedTake
    let newProject: () -> Void

    var body: some View {
        SavedTakeRow(model: model, title: edit.take.title, saved: saved) {
            ViewThatFits(in: .horizontal) {
                buttons(short: false)
                buttons(short: true)
            }
        }
    }

    /// What to do with a new take. Another button goes in this row. Short words for the narrowest window.
    private func buttons(short: Bool) -> some View {
        HStack(spacing: 8) {
            RoughButton(rough: model.rough, take: edit.take.name) { model.roughTake(edit.take) }
            Button(short ? "Continue" : "Continue recording") { model.recordMore() }.disabled(edit.media == nil)
                .focusable(false).howTo("After you stop", "Records more at the end of this take. Or press E.")
            Button("New recording") { model.newRecording() }
                .focusable(false).howTo("After you stop", "Goes back to the Studio for a new take. Or press R.")
            TakeProjectMenu(model: model, library: model.library, movie: saved.movie, most: short ? 10 : 18, new: newProject)
            Button("Trash") { model.trashSaved() }
                .focusable(false).howTo("After you stop", "Moves this take to the Mac's Trash. You can put it back.")
        }
    }
}

private struct SavedTakeRow<Buttons: View>: View {
    let model: AppModel
    let title: String, saved: SavedTake
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(title)
            row(SavedTake.short(title))
        }
        .padding(.bottom, 8)
    }

    private func row(_ title: String) -> some View {
        NoticeRow(message: SavedTake.words(title, saved.length), kind: .success, identity: saved.movie, compact: true, onDismiss: { model.savedTake = nil }, extra: buttons)
    }
}
