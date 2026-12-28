import AppKit
import Assist
import Ideas
import SwiftUI

extension ContentLibrary {
    /// The folder scripts are written from now: the picked one, else the studio folder if it has a playbook.
    static func now(_ defaults: UserDefaults = .standard) -> ContentLibrary { current(defaults, studio: Studio.folder(defaults)) }
}

/// Where Generate Script reads the person's playbook, types, styles and audiences. Only the path is kept.
struct ScriptSettings: View {
    @AppStorage(ContentLibrary.key) private var folder = ""
    @AppStorage(Studio.key) private var studio = ""
    @Environment(\.stubbed) private var stubbed

    /// Which folder is used, and why.
    static func why(_ library: ContentLibrary) -> String {
        switch library.origin {
        case .picked: library.missing ? "This is the folder you picked, and it can't be found. Pick it again." : "This is the folder you picked."
        case .studio: "This is your studio folder. It is used because you picked no other, and it has a _Playbook folder in it."
        case .none: "No folder is used, so the built-in types are. Pick one, or put a _Playbook folder in your studio folder."
        }
    }

    var body: some View {
        // `folder` and `studio` are read here so that a change to either draws this again.
        let _ = (folder, studio), library = ContentLibrary.now(stubbed ?? .standard), path = library.folder?.path ?? ""
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Content library folder") {
                HStack {
                    Text(path.isEmpty ? "None" : path).lineLimit(1).truncationMode(.middle).help(path)
                    Button("Choose...") { choose() }.howTo("Content library folder")
                    Button("Clear") { folder = "" }.disabled(folder.isEmpty).help("Forgets the folder you picked. Your studio folder is used if it has a playbook.")
                }
            }
            Text(Self.why(library))
                .font(.callout).foregroundStyle(library.missing ? Kit.amber : .quiet).fixedSize(horizontal: false, vertical: true)
            Text("Generate Script and Rough take read your playbook, types, styles and audiences from here each time. Nothing is copied.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            LabeledContent("How to") {
                HStack {
                    Button("Rough take") { AppModel.shared.openHowTo("Rough take") }
                        .buttonStyle(.kitLink).help("Opens the How to card in the main window.")
                    Button("Generate Script") { AppModel.shared.openHowTo("Generate Script") }
                        .buttonStyle(.kitLink).help("Opens the How to card in the main window.")
                }
            }
            KitLine().padding(.vertical, 8)
            ScriptChatReads(library: library).id(path)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if !folder.isEmpty { panel.directoryURL = URL(fileURLWithPath: folder, isDirectory: true) }
        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
    }
}

/// What the chat about a script reads, and what it was told to read and didn't.
private struct ScriptChatReads: View {
    let library: ContentLibrary
    /// nil: still looking.
    @State private var reads: PartnerReads?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Script chat instructions") {
                Text(reads == nil ? "" : reads?.instructions == nil ? "Built in" : PartnerReads.instructionsPath).lineLimit(1).truncationMode(.middle)
            }
            if let reads {
                if reads.files.isEmpty, reads.left.isEmpty {
                    Text(reads.instructions == nil ? "To tell the chat about your script how to behave, and what else to read, add the folder \(PartnerReads.folder) to your content library."
                         : "It reads nothing else. To have it read more, list the files in \(PartnerReads.listPath).")
                        .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
                group("Read for every script", reads.files.filter { $0.when == .always }.map(\.path))
                group("Read for scripts of 90 seconds or less", reads.files.filter { $0.when == .short }.map(\.path))
                group("Read for longer scripts", reads.files.filter { $0.when == .long }.map(\.path))
                group("Not read", reads.left.map { "\($0.path): \($0.why.label)" }, color: Kit.amber)
            }
            LabeledContent("How to") {
                Button("What the script chat reads") { AppModel.shared.openHowTo("What the script chat reads") }
                    .buttonStyle(.kitLink).help("Opens the How to card in the main window.")
            }
        }
        // Read again each time the page opens, as the chat reads them each time.
        .task { [library] in reads = await Task.detached { library.partnerOverview() }.value }
    }

    @ViewBuilder private func group(_ title: String, _ lines: [String], color: Color = Kit.quiet) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                ForEach(lines, id: \.self) { Text(verbatim: $0).font(.callout).foregroundStyle(color).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
            }
            .padding(.top, 2)
        }
    }
}
