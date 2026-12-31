import Foundation

/// The versions of a film the person saved, in `<take>.versions/` beside the take's document (in an ordinary folder, beside the recording).
/// `versions.json` lists them, and each is a whole copy of the edit in a file of its own. Recordings are never copied: a version names the ones it needs.
package struct FilmVersions: Codable, Equatable {
    package static let schemaName = "freethecam.versions/1"
    package static let beforeSwitching = "Autosave before switching"

    package struct Version: Codable, Equatable, Identifiable {
        package var id = UUID()
        package var name: String
        package var createdAt = Date()
        /// Saved by the app, so nothing was lost when the person opened another one.
        package var auto: Bool?
        /// Every recording it needs, undo steps included, so nothing that cleans up has to open it.
        package var files: [String]
        enum CodingKeys: String, CodingKey { case id, name, createdAt = "created_at", auto, files }
    }

    package struct Problem: LocalizedError, Equatable {
        package let errorDescription: String?
        init(_ text: String) { errorDescription = text }
        package static let gone = Problem("That version isn't there any more.")
    }

    package var schema = schemaName
    /// The one that was saved or opened last.
    package var current: UUID?
    /// Oldest first.
    package var versions: [Version] = []

    package init() {}

    package var files: Set<String> { Set(versions.flatMap(\.files)) }

    /// What a new one is called if the person gives no name.
    package var nextName: String {
        let names = Set(versions.map(\.name))
        var n = versions.count { $0.auto != true } + 1
        while names.contains("Version \(n)") { n += 1 }
        return "Version \(n)"
    }

    package static func label(_ count: Int) -> String { count == 1 ? "1 version" : "\(count) versions" }

    // MARK: On disk

    private static let lock = NSRecursiveLock()

    package static func folder(for movie: URL) -> URL {
        let name = movie.deletingPathExtension().lastPathComponent + ".versions"
        return Package.of(movie)?.appendingPathComponent("takes/\(name)") ?? movie.deletingLastPathComponent().appendingPathComponent(name)
    }

    package static func list(for movie: URL) -> URL { folder(for: movie).appendingPathComponent("versions.json") }
    package static func url(of id: UUID, for movie: URL) -> URL { folder(for: movie).appendingPathComponent(id.uuidString + ".json") }

    /// Throws when the list is there but cannot be read, so it is never replaced by mistake.
    package static func load(for movie: URL) throws -> FilmVersions {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try SafeFile.read(list(for: movie), works: { (try? decoder.decode(FilmVersions.self, from: $0))?.schema == schemaName }) else { return FilmVersions() }
        struct Header: Decodable { let schema: String }
        guard try JSONDecoder().decode(Header.self, from: data).schema == schemaName else { throw NewerFile() }
        return try decoder.decode(FilmVersions.self, from: data)
    }

    private func write(for movie: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try SafeFile.write(encoder.encode(self), to: Self.list(for: movie))
    }

    /// The edit as it was saved.
    package static func edit(_ id: UUID, for movie: URL) throws -> Edit {
        guard let data = try SafeFile.read(url(of: id, for: movie), works: { (try? JSONDecoder().decode(Edit.self, from: $0)) != nil }) else { throw Problem.gone }
        let edit = try JSONDecoder().decode(Edit.self, from: data)
        guard edit.schema == Edit.schemaName else { throw NewerFile() }
        return edit
    }

    // MARK: What the person does

    /// Keeps the edit as it is now. It becomes the current one.
    @discardableResult
    package static func save(_ edit: Edit, name: String? = nil, auto: Bool = false, for movie: URL) throws -> Version {
        try lock.withLock {
            var all = try load(for: movie)
            let typed = clean(name)
            let new = Version(name: typed.isEmpty ? all.nextName : typed, auto: auto ? true : nil, files: edit.files.sorted())
            try FileManager.default.createDirectory(at: folder(for: movie), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            // First the version, then the list, so the list never names one that isn't there.
            try SafeFile.write(encoder.encode(edit), to: url(of: new.id, for: movie))
            all.versions.append(new)
            all.current = new.id
            try all.write(for: movie)
            return new
        }
    }

    /// Puts a version in place of the edit. What was changed and isn't in any version is saved as one first.
    /// `now`: the edit as it is now. The take's name, and what belongs to the recording itself, stay as they are.
    /// Returns the one that was saved first, if that was needed.
    @discardableResult
    package static func open(_ id: UUID, now: Edit, for movie: URL) throws -> Version? {
        try lock.withLock {
            guard let wanted = try load(for: movie).versions.first(where: { $0.id == id }) else { throw Problem.gone }
            var new = try edit(wanted.id, for: movie)
            let kept = try isKept(now, for: movie) ? nil : save(now, name: beforeSwitching, auto: true, for: movie)
            new.title = now.title
            new.partOf = now.partOf
            new.waiting = now.waiting
            // A key that is covered stays covered in every version.
            new.keys = now.keys
            // Said out loud: otherwise the layers file would bring back the ones of the version before.
            if LayersFile.exists(for: movie) {
                new = new.filling([])
                if new.timeline == nil { try LayersFile.write([], for: movie) }
            }
            try new.save(for: movie)
            var all = try load(for: movie)
            all.current = id
            try all.write(for: movie)
            return kept
        }
    }

    package static func rename(_ id: UUID, to name: String, for movie: URL) throws {
        try lock.withLock {
            var all = try load(for: movie)
            let name = clean(name)
            guard let i = all.versions.firstIndex(where: { $0.id == id }) else { throw Problem.gone }
            guard !name.isEmpty, name != all.versions[i].name else { return }
            all.versions[i].name = name
            all.versions[i].auto = nil  // the person's own now
            try all.write(for: movie)
        }
    }

    /// Its file goes to the Trash. The film stays as it is.
    package static func delete(_ id: UUID, for movie: URL, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        try lock.withLock {
            var all = try load(for: movie)
            guard all.versions.contains(where: { $0.id == id }) else { throw Problem.gone }
            let file = url(of: id, for: movie)
            if FileManager.default.fileExists(atPath: file.path) { try trash(file) }
            all.versions.removeAll { $0.id == id }
            if all.current == id { all.current = nil }
            try all.write(for: movie)
        }
    }

    /// Whether some version is the same as this: the same cuts, words, notes, layers, color, sound and parts. Undo steps don't count.
    package static func isKept(_ edit: Edit, for movie: URL) throws -> Bool {
        let all = try load(for: movie), mine = what(edit)
        let current = all.versions.filter { $0.id == all.current }
        return (current + all.versions.reversed().filter { $0.id != all.current }).contains { (try? what(Self.edit($0.id, for: movie))) == mine }
    }

    package static func sameEdit(_ a: Edit, _ b: Edit) -> Bool { what(a) == what(b) }

    private static func what(_ edit: Edit) -> History.State {
        // No layers and an empty list of them are the same.
        var s = edit.filling([]).state
        if s.more?.isEmpty == true { s.more = nil }
        return s
    }

    private static func clean(_ name: String?) -> String { String((name ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
}
