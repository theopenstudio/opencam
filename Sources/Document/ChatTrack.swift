import Foundation

/// What was written in the call's chat while a take ran, beside the take as `<take>.chat.json`. See docs/FORMAT.md.
/// The room keeps its own copy of the whole chat. The words are other people's: they are kept, and never logged.
package struct ChatTrack: Codable, Equatable {
    package static let schemaName = "freethecam.chat/1"

    package struct Line: Codable, Equatable {
        /// Seconds in the take, with pauses left out.
        package var t: Double
        /// The clock time it was written.
        package var at: Date
        /// The guest who wrote it. nil: you.
        package var from: String?
        /// The one guest it was for. nil: everyone, or only you.
        package var to: String?
        package var name: String
        package var text: String
        package var only: Bool

        package init(t: Double, at: Date, from: String?, to: String?, name: String, text: String, only: Bool) {
            (self.t, self.at, self.from, self.to, self.name, self.text, self.only) = (t, at, from, to, name, text, only)
        }
    }

    package var schema = schemaName
    package var lines: [Line] = []
    package init() {}

    package static func url(for movie: URL) -> URL { movie.deletingPathExtension().appendingPathExtension("chat.json") }
    /// The one there is, for copying and counting.
    package static func files(for movie: URL) -> [URL] { [url(for: movie)].filter { FileManager.default.fileExists(atPath: $0.path) } }

    private static func read(_ data: Data) -> ChatTrack? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let track = try? decoder.decode(ChatTrack.self, from: data)
        return track?.schema == schemaName ? track : nil
    }

    /// nil: there is none, or it can't be read. A take never depends on it.
    package static func load(for movie: URL) -> ChatTrack? {
        (try? SafeFile.read(url(for: movie), works: { read($0) != nil })).flatMap { $0 }.flatMap(read)
    }

    /// Without what was only between two people. nil: nothing is left.
    package var open: ChatTrack? {
        var new = self
        new.lines.removeAll(where: \.only)
        return new.lines.isEmpty ? nil : new
    }

    /// Whole or not at all.
    package func save(for movie: URL) throws { try write(to: Self.url(for: movie)) }

    package func write(to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try SafeFile.write(encoder.encode(self), to: file)
    }

    /// Nothing is after the video's end. What somebody said is kept, at the end.
    package mutating func end(at end: Double) -> Bool {
        let late = lines.contains { $0.t > end }
        for i in lines.indices { lines[i].t = min(lines[i].t, end) }
        return late
    }

    /// For a take that was cut short.
    package static func mend(for movie: URL, end: Double) {
        guard var track = load(for: movie) else { return }
        // Also when a newer copy was still waiting beside it.
        if track.end(at: (end * 1000).rounded() / 1000) || FileManager.default.fileExists(atPath: SafeFile.journal(url(for: movie)).path) {
            try? track.save(for: movie)
        }
    }
}
