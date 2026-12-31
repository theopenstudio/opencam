import Document
import Foundation
import SwiftUI

/// The take's activity across all versions. Each saved action gets its own entry.
struct EditHistory: Codable, Equatable {
    private static let schemaName = "opencam.edit-history/1"
    private static let lock = NSLock()
    private(set) var schema = schemaName
    private(set) var entries: [Entry] = []

    enum Kind: String, Codable {
        case edit, ai, undo, redo, version
    }

    struct Entry: Codable, Equatable, Identifiable {
        var id = UUID()
        var at = Date()
        let name: String
        let kind: Kind

        var label: String {
            switch kind {
            case .undo: return "Undo: \(name)"
            case .redo: return "Redo: \(name)"
            case .edit, .ai, .version: return name
            }
        }
    }

    struct Group: Identifiable {
        let latest: Entry
        var count = 1
        var id: UUID { latest.id }
    }

    /// Merge neighboring occurrences for display only. Full history keeps every event.
    func rows(compact: Bool) -> [Group] {
        var groups: [Group] = []
        for entry in entries.reversed() {
            if compact, let last = groups.last, last.latest.name == entry.name, last.latest.kind == entry.kind {
                groups[groups.count - 1].count += 1
            } else {
                groups.append(Group(latest: entry))
            }
        }
        return groups
    }

    static func url(for movie: URL) -> URL {
        FilmVersions.folder(for: movie).appendingPathComponent("edit-history.json")
    }

    static func load(for movie: URL) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try SafeFile.read(url(for: movie), works: {
            (try? decoder.decode(Self.self, from: $0))?.schema == schemaName
        }) else { return Self() }
        let history = try decoder.decode(Self.self, from: data)
        guard history.schema == schemaName else { throw NewerFile() }
        return history
    }

    @discardableResult
    static func append(_ entries: [Entry], for movie: URL) throws -> Self {
        try lock.withLock {
            var history = try load(for: movie)
            guard !entries.isEmpty else { return history }
            guard FileManager.default.fileExists(atPath: movie.path) else { throw CocoaError(.fileNoSuchFile) }
            let known = Set(history.entries.map(\.id))
            history.entries.append(contentsOf: entries.filter { !known.contains($0.id) })
            let file = url(for: movie)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            try SafeFile.write(encoder.encode(history), to: file)
            return history
        }
    }
}

struct EditHistoryView: View {
    @ObservedObject var edit: EditorModel
    @State private var compact = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                KitLabel("Edit history")
                Spacer(minLength: 4)
                Toggle("Group repeated edits", isOn: $compact)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .fixedSize()
            }
            if let problem = edit.editHistoryProblem {
                Text(problem).font(.caption).foregroundStyle(.secondary)
            }
            if edit.editHistory.entries.isEmpty {
                if edit.editHistoryProblem == nil {
                    Text("No edit history yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(edit.editHistory.rows(compact: compact)) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(row.latest.label).lineLimit(2)
                                    if row.latest.kind == .ai { Text("AI").foregroundStyle(.secondary) }
                                    if row.count > 1 { Text("×\(row.count)").foregroundStyle(.secondary).monospacedDigit() }
                                }
                                .font(.callout)
                                Text(row.latest.at.formatted(date: .abbreviated, time: .standard))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 5)
                            Divider()
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(8)
    }
}
