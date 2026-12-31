import Document
import SwiftUI

/// What the person decided about the whole take, separate from editing and exporting it.
struct TakeProgress: Codable, Equatable {
    enum Plan: String, Codable { case editing, noEdit }
    enum Rating: String, Codable { case pick, pass }
    var plan: Plan?
    var rating: Rating?
    var tags: [String]?
    struct Stack: Codable, Equatable {
        let id: UUID
        let title: String
    }
    var stack: Stack?
    var pinned: Bool?

    mutating func toggleTag(_ tag: String, add: Bool) {
        var values = tags ?? []
        values.removeAll { $0.localizedCaseInsensitiveCompare(tag) == .orderedSame }
        if add { values.append(tag) }
        tags = values.isEmpty ? nil : values
    }

    var postedAt: Date?
    /// The person said that this is a rough take: an idea talked through, to find takes in.
    var roughAt: Date?
    /// The rough take this one was planned from, by its name.
    var roughTake: String?

    static func url(for movie: URL) -> URL {
        let folder = Package.of(movie)?.appendingPathComponent("takes") ?? movie.deletingLastPathComponent()
        return folder.appendingPathComponent(movie.deletingPathExtension().lastPathComponent + ".progress.json")
    }

    static func load(for movie: URL) throws -> TakeProgress {
        guard let data = try SafeFile.read(url(for: movie), works: { (try? JSONDecoder().decode(Self.self, from: $0)) != nil }) else { return .init() }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    static func change(for movie: URL, _ body: (inout TakeProgress) -> Void) throws {
        var now = try load(for: movie)
        let was = now
        body(&now)
        if now != was { try now.save(for: movie) }
    }

    func save(for movie: URL) throws {
        let url = Self.url(for: movie)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SafeFile.write(JSONEncoder().encode(self), to: url)
    }
}

enum TakeStage: String {
    case recorded = "Recorded", noEdit = "No edit planned"
    case editing = "Editing", edited = "Edited", done = "Done"
}

enum WorkflowScope: String, CaseIterable {
    case current = "Current", recorded = "Recorded", noEdit = "No edit planned"
    case picks = "Picks", passes = "Pass"
    case editing = "Editing", edited = "Edited", done = "Done", all = "All stages"

    var icon: String {
        switch self {
        case .recorded: "record.circle"
        case .noEdit: "archivebox"
        case .picks: "hand.thumbsup"
        case .passes: "hand.thumbsdown"
        case .current: "tray"
        case .editing: "scissors"
        case .edited: "film"
        case .done: "checkmark.circle"
        case .all: "square.stack"
        }
    }

    /// Unassociated camera footage remains available in Current and All.
    func keeps(_ stage: TakeStage?, rating: TakeProgress.Rating? = nil) -> Bool {
        switch self {
        case .recorded: return stage == .recorded
        case .noEdit: return stage == .noEdit
        case .picks: return rating == .pick
        case .passes: return rating == .pass
        case .current: return stage != .done
        case .editing: return stage == .editing
        case .edited: return stage == .edited
        case .done: return stage == .done
        case .all: return true
        }
    }
}

struct WorkflowTabs: View {
    @Binding var scope: WorkflowScope
    var finishedOnly = false

    var body: some View {
        let scopes: [WorkflowScope] = finishedOnly ? [.current, .done, .all] : [.current, .recorded, .editing, .noEdit, .edited, .done, .picks, .passes, .all]
        KitTabs(tabs: scopes.map { ($0, $0.rawValue, $0.icon) }, picked: $scope)
            .fixedSize(horizontal: false, vertical: true)
            .howTo("Track posted videos")
    }
}

/// Shared menu so marking a take in either room has the same meaning.
struct TakeProgressMenu: View {
    let takes: [TakeItem]
    let set: (Bool) -> Void

    var body: some View {
        if takes.contains(where: { $0.stage != .done }) {
            Button("Mark as Posted (Done)") { set(true) }
        }
        if takes.contains(where: { $0.stage == .done }) {
            Button("Move Back to Current") { set(false) }
        }
    }
}
