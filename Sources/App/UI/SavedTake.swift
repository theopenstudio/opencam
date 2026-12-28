import SwiftUI

/// What is on screen once a new take is stopped. What is done with its files is `AfterTake`.
enum AfterStop: String, CaseIterable, Identifiable {
    case open, stay

    static let key = "afterStop"
    var id: String { rawValue }
    var label: String { self == .open ? "Open it in the editor" : "Stay in Record" }

    static func saved(_ defaults: UserDefaults = .standard) -> AfterStop { defaults.string(forKey: key).flatMap(AfterStop.init) ?? .open }
}

/// The new take that was just saved, until it's put away, edited, or something else is opened or recorded.
struct SavedTake: Equatable {
    let movie: URL, title: String, length: Double

    static func words(_ title: String, _ length: Double) -> String { "\(title) is saved. \(Home.time(length))" }

    /// For a narrow window, so a long name doesn't take a second line from the picture.
    static func short(_ title: String) -> String { title.count > 20 ? title.prefix(18).trimmingCharacters(in: .whitespaces) + "..." : title }
}

extension AppModel {
    /// After a new take is closed: opens it at `openAt`, or stays, and says that it's saved.
    /// Whatever was started or opened while the take was being read comes first.
    func saved(_ movie: URL, openAt: Double?, says: Bool = true) {
        Task {
            let item = await TakeLibrary.item(movie)
            guard state == .idle, !hasTake, !warming, !placing, asked == nil, over == nil, edit == nil, room == studio else { return }
            // A script that is being changed is saved first, as when you go to another room.
            if let openAt, endScriptEdit(keep: true) {
                openEditor(item)
                guard let edit else { return }
                edit.start(at: openAt)
            }
            if says { savedTake = SavedTake(movie: movie, title: item.title, length: item.length) }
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
        edit.pause()
        trash([edit.take])
    }
}

/// Says that the new take is saved: over the editor with what to do next, and in Record with a button to open it.
struct SavedTakeNotice: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let saved = model.savedTake, model.over == nil {
            if let edit = model.edit {
                if edit.take.movie == saved.movie { SavedTakeBar(model: model, edit: edit, saved: saved) }
            } else if model.recording, model.state == .idle {
                SavedTakeRow(model: model, title: saved.title, saved: saved) {
                    Button("Open it") { model.openSaved() }.focusable(false).howTo("After you stop", "Opens this take in the editor.")
                }
            }
        }
    }
}

private struct SavedTakeBar: View {
    @ObservedObject var model: AppModel
    /// It may be renamed, and can be continued once it has loaded.
    @ObservedObject var edit: EditorModel
    let saved: SavedTake

    var body: some View {
        SavedTakeRow(model: model, title: edit.take.title, saved: saved) {
            // What to do with a new take. Another button goes in this row.
            HStack(spacing: 8) {
                RoughButton(rough: model.rough, take: edit.take.name) { model.roughTake(edit.take) }
                Button("Continue recording") { model.recordMore() }.disabled(edit.media == nil)
                    .focusable(false).howTo("After you stop", "Records more at the end of this take. Or press E.")
                Button("New recording") { model.newRecording() }
                    .focusable(false).howTo("After you stop", "Goes back to Record for a new take. Or press R.")
                Button("Trash") { model.trashSaved() }
                    .focusable(false).howTo("After you stop", "Moves this take to the Mac's Trash. You can put it back.")
            }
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
