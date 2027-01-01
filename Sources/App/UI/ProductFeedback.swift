import SwiftUI

struct ProductFeedback: Codable, Identifiable {
    let id, date, version, category, text: String
    static let folder = URL.applicationSupportDirectory.appending(path: "Free the Cam")
    static func read(_ folder: URL) throws -> [Self] {
        let url = folder.appending(path: "Feedback.json")
        do { return try JSONDecoder().decode([Self].self, from: Data(contentsOf: url)) }
        catch CocoaError.fileReadNoSuchFile { return [] }
    }

    @MainActor static func save(_ text: String, category: String, folder: URL) throws -> [Self] {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.unicodeScalars.count <= 4000 else { throw CocoaError(.fileWriteInvalidFileName) }
        var notes = try read(folder)
        let note = Self(id: UUID().uuidString, date: Date().ISO8601Format(), version: Sidebar.version, category: category, text: value)
        notes.insert(note, at: 0)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Feedback.json")
        let temp = folder.appending(path: note.id + ".tmp")
        defer { try? FileManager.default.removeItem(at: temp) }
        guard FileManager.default.createFile(atPath: temp.path, contents: try JSONEncoder().encode(notes), attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        guard rename(temp.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        return notes
    }

    struct Results: Decodable {
        struct Row: Decodable {
            let id, state: String
            let version: String?
            var label: String {
                switch state {
                case "done": return version.map { "Built in " + $0 } ?? "Built"
                case "dropped": return "Closed"
                default: return "In review"
                }
            }
        }
        let notes: [Row]
        static func load(_ folder: URL) -> [Row] {
            guard let data = try? Data(contentsOf: folder.appending(path: "feedback-results.json")),
                  let result = try? JSONDecoder().decode(Self.self, from: data) else { return [] }
            return result.notes
        }
    }
}

struct FeedbackHistory: View {
    let notes: [ProductFeedback]
    let results: [ProductFeedback.Results.Row]
    var body: some View {
        ForEach(notes) { note in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(note.category).bold()
                    Text(String(note.date.prefix(10))).foregroundStyle(.secondary)
                    Spacer()
                    Text(results.first { $0.id == note.id }?.label ?? "Queued on Mac").bold()
                }.font(.caption)
                Text(note.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 5)
            Divider()
        }
    }
}

struct FeedbackSheet: View {
    @Environment(\.dismiss) private var dismiss
    var folder = ProductFeedback.folder
    @State var draft = ""
    @State private var category = "Improvement"
    @State private var notes: [ProductFeedback] = []
    @State private var results: [ProductFeedback.Results.Row] = []
    @State private var message = ""
    @FocusState private var typing: Bool

    private func refresh() {
        do { notes = try ProductFeedback.read(folder); results = ProductFeedback.Results.load(folder) }
        catch { message = "Could not read feedback. Check the file before saving." }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("OpenCam feedback").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("Type", selection: $category) {
                ForEach(["Improvement", "Bug", "Idea"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented)
            Text("What happened, and what would you like instead?")
            TextEditor(text: $draft).focused($typing).frame(height: 88).accessibilityLabel("Feedback")
            Text("Queues your note, type, date, ID and app version on this Mac. When connected, the nightly service sends them to Linear for review and possible automatic fixes. Leave out private details. No recordings are attached.")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(message).font(.caption)
                Spacer()
                Text("\(draft.unicodeScalars.count)/4000").font(.caption)
                Button("Queue feedback") {
                    do {
                        notes = try ProductFeedback.save(draft, category: category, folder: folder)
                        draft = ""
                        message = "Queued on this Mac."
                    } catch { message = "Could not save. Your draft is still here." }
                }.keyboardShortcut(.return, modifiers: .command)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.unicodeScalars.count > 4000)
            }
            HStack {
                Text("Your feedback").bold()
                Spacer()
                Button("Refresh") { message = ""; refresh() }
            }
            ScrollView {
                if notes.isEmpty { Text("Your notes and their status will appear here.").foregroundStyle(.secondary) }
                LazyVStack(alignment: .leading) { FeedbackHistory(notes: notes, results: results) }
            }.frame(height: 128)
        }.padding(20).frame(width: 460).onAppear { refresh(); typing = true }
    }
}
