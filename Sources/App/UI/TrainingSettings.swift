import AppKit
import Assist
import Document
import SwiftUI

/// The Training folder at app start.
enum Training {
    /// Moves the places older versions wrote in, once. Cheap when there is nothing to move. Never stops the app: what can't be moved stays and is tried next time.
    static func migrate() {
        // Only a library the person picked ever got ratings, so nothing is moved out of a studio folder.
        let library = ContentLibrary.picked().folder
        // Off the main thread: the library may be on a slow or gone volume. Nothing records at launch, so nothing meets it half way.
        Task.detached(priority: .utility) {
            let failed = TrainingFolder.standard.migrate(from: .standard(library: library), mergeRatings: ScriptFeedback.merge)
            for line in failed { FileHandle.standardError.write(Data("Training data not moved: \(line)\n".utf8)) }
        }
    }
}

/// In the AI settings: the one folder of everything the AI features learn from the person. Show it, export a copy, or clear it.
struct TrainingSettings: View {
    let folder: TrainingFolder
    @State private var asking = false

    init(folder: TrainingFolder = .standard) { self.folder = folder }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Training folder") {
                HStack {
                    Button("Show in Finder") { show() }.howTo("Training data", "Opens the Training folder in Finder.")
                    Button("Export...") { export() }.howTo("Training data", "Copies the whole Training folder to a place you pick, with the script runs as one .jsonl file.")
                    Button("Clear...") { asking = true }.howTo("Training data", "Moves everything in the Training folder to the Trash. Your videos, cuts and saved scripts are not touched.")
                }
            }
            Text("Every script the app writes and how you rated it, what you decided about Clean up's finds, your room feedback and job ratings, grouped by feature on this Mac. In Jobs, use Leave feedback to file a rating for training. Script ratings and edit decisions can inform later prompts. Job ratings stay local.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            LabeledContent("How to") {
                Button("Training data") { AppModel.shared.openHowTo("Training data") }
                    .buttonStyle(.kitLink).help("Opens the How to card in the main window.")
            }
        }
        .confirmationDialog("Clear the training data?", isPresented: $asking) {
            Button("Clear", role: .destructive) { clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every script run, your Good and Bad ratings, what you decided about Clean up, room feedback and job ratings go to the Trash. The README stays. Your videos and cuts, and your saved scripts in the scripts folder, are not touched, and the app keeps working with none of it.")
        }
    }

    /// Makes the folder first if it isn't there, so Finder always has something to show.
    private func show() {
        folder.writeReadme()
        NSWorkspace.shared.open(folder.root)
    }

    /// The whole folder, copied into a place the person picks. Only reads it.
    private func export() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        panel.message = "Pick where to put the copy of the training folder."
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        // The runs are read off the main actor: there can be many large files.
        Task {
            do {
                let folder = folder
                let copy = try await Task.detached {
                    try folder.export(to: parent, runsLines: GenerationLog(folder: folder.runs).exportLines())
                }.value
                AppModel.shared.say("Training data saved as \(copy.lastPathComponent)")
            } catch {
                AppModel.shared.problem = error.localizedDescription
            }
        }
    }

    private func clear() {
        let left = folder.clear()
        if left.isEmpty { AppModel.shared.say("Training data cleared") }
        else { AppModel.shared.problem = "Some training data could not be moved to the Trash: \(left.map(\.lastPathComponent).joined(separator: ", "))." }
    }
}
