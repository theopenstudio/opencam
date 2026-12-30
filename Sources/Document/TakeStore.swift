import CryptoKit
import Foundation

/// A project on disk: `<Name>.ftc`, a plain folder. See docs/FORMAT.md.
/// Takes recorded before projects had this shape sit in ordinary folders, and stay there.
package enum Package {
    package static let ext = "ftc"

    package struct Info: Codable, Equatable {
        static let schemaName = "freethecam.project/1"
        var schema = schemaName
        var id = UUID()
        var name: String
        var createdAt = Date()
        package enum CodingKeys: String, CodingKey { case schema, id, name, createdAt = "created_at" }

        package init(schema: String = schemaName, id: UUID = UUID(), name: String, createdAt: Date = Date()) {
            self.schema = schema
            self.id = id
            self.name = name
            self.createdAt = createdAt
        }
    }

    package static func url(_ name: String, in root: URL) -> URL { root.appendingPathComponent("\(name).\(ext)", isDirectory: true) }

    /// The project this movie is in. nil: an ordinary folder.
    package static func of(_ movie: URL) -> URL? {
        let media = movie.deletingLastPathComponent(), package = media.deletingLastPathComponent()
        return media.lastPathComponent == "media" && package.pathExtension == ext ? package : nil
    }

    package static func create(_ package: URL) throws {
        for name in ["media", "takes", "exports", "cache"] {
            try FileManager.default.createDirectory(at: package.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let file = package.appendingPathComponent("project.json")
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        try write(Info(name: package.deletingPathExtension().lastPathComponent), to: file)
    }

    package static func rename(_ package: URL, to name: String) throws {
        let file = package.appendingPathComponent("project.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var info = (try? decoder.decode(Info.self, from: Data(contentsOf: file))) ?? Info(name: name)
        info.name = name
        try write(info, to: file)
    }

    private static func write(_ info: Info, to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(info).write(to: file, options: .atomic)
    }
}

/// Everything known about a take in a project: `takes/<take>.json`. The only file that changes.
package struct TakeDocument: Codable, Equatable {
    package static let schemaName = "freethecam.take/1"

    package struct Media: Codable, Equatable {
        /// Every monitor is a `screen`, so older versions still open the file. Its name says which one it is.
        package enum Role: String, Codable, CaseIterable { case camera, mic, screen, guest }
        package var role: Role
        /// In the project's media folder.
        package var file: String
        package var bytes: Int64
        /// SHA-256 of the size, the first megabyte and the last.
        var fingerprint: String

        package init(role: Role, file: String, bytes: Int64, fingerprint: String) {
            self.role = role
            self.file = file
            self.bytes = bytes
            self.fingerprint = fingerprint
        }
    }

    package var schema = schemaName
    package var id: String
    package var media: [Media]?
    package var recording: Take?
    package var edit: Edit?
    package var scene: SceneFile?

    package init(schema: String = schemaName, id: String, media: [Media]? = nil, recording: Take? = nil, edit: Edit? = nil, scene: SceneFile? = nil) {
        self.schema = schema
        self.id = id
        self.media = media
        self.recording = recording
        self.edit = edit
        self.scene = scene
    }
}

package struct NewerFile: LocalizedError {
    package init() {}
    package var errorDescription: String? { "This was saved by a newer version of OpenCam." }
}

/// Reads and writes take documents. Any thread.
package enum TakeStore {
    private static let lock = NSLock()

    /// nil: the take is in an ordinary folder, with its files beside it.
    package static func url(for movie: URL) -> URL? {
        Package.of(movie)?.appendingPathComponent("takes/\(movie.deletingPathExtension().lastPathComponent).json")
    }

    /// Throws when the file is there but cannot be read, so it is never replaced by mistake.
    package static func read(_ movie: URL) throws -> TakeDocument {
        guard let url = url(for: movie), let data = try SafeFile.read(url, works: { (try? JSONDecoder().decode(TakeDocument.self, from: $0))?.schema == TakeDocument.schemaName }) else {
            return TakeDocument(id: movie.deletingPathExtension().lastPathComponent)
        }
        struct Header: Decodable { let schema: String }
        guard try JSONDecoder().decode(Header.self, from: data).schema == TakeDocument.schemaName else { throw NewerFile() }
        return try JSONDecoder().decode(TakeDocument.self, from: data)
    }

    /// `ifThere`: only while the video is still there, so a late write leaves nothing behind for a take that was thrown away.
    package static func update(_ movie: URL, ifThere: Bool = false, _ body: (inout TakeDocument) -> Void) throws {
        guard let url = url(for: movie) else { throw CocoaError(.fileNoSuchFile) }
        try lock.withLock {
            if ifThere, !FileManager.default.fileExists(atPath: movie.path) { return }
            let old = try read(movie)
            var new = old
            body(&new)
            guard new != old || !FileManager.default.fileExists(atPath: url.path) || FileManager.default.fileExists(atPath: SafeFile.journal(url).path) else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try SafeFile.write(encoder.encode(new), to: url)
        }
    }

    /// Notes what was recorded, so a file that was swapped or damaged can be found out.
    package static func register(_ movie: URL) throws {
        let name = movie.deletingPathExtension()
        let files: [(TakeDocument.Media.Role, URL)] = [(.camera, movie), (.mic, name.appendingPathExtension("WAV"))] + SceneFile.allScreenURLs(for: movie).map { (.screen, $0) } + Guest.voiceURLs(for: movie).map { (.guest, $0) }
        let media = try files.filter { FileManager.default.fileExists(atPath: $0.1.path) }.map { role, url -> TakeDocument.Media in
            let (bytes, print) = try fingerprint(url)
            return .init(role: role, file: url.lastPathComponent, bytes: bytes, fingerprint: print)
        }
        try update(movie, ifThere: true) { $0.media = media }
    }

    package static func fingerprint(_ url: URL) throws -> (Int64, String) {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd(), block: UInt64 = 1 << 20
        var hash = SHA256()
        hash.update(data: Data("\(size)".utf8))
        for start in [0, size > block ? size - block : 0] {
            try file.seek(toOffset: start)
            hash.update(data: try file.read(upToCount: Int(block)) ?? Data())
        }
        return (Int64(size), hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
}

extension Take {
    /// What was recorded, wherever it is kept.
    package static func load(for movie: URL) -> Take? {
        if Package.of(movie) != nil { return (try? TakeStore.read(movie))?.recording }
        return try? JSONDecoder().decode(Take.self, from: Data(contentsOf: movie.deletingPathExtension().appendingPathExtension("take.json")))
    }
}
