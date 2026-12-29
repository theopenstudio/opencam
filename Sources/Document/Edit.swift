import Foundation

/// What the editor changed: in the take's document, or `<take>.edit.json` beside a recording in an ordinary folder. The recording and its take.json are never touched.
package struct Edit: Codable, Equatable {
    package static let schemaName = "recorder.edit/1"
    package var schema = schemaName
    package var title: String?
    /// nil until the take is first edited: the marks made while recording are used.
    package var timeline: Timeline?
    /// Recorded after it, and played as if it were one recording.
    package var more: [More]?
    package var history: History?
    /// The take this was recorded into, by name.
    package var partOf: String?
    /// Recordings whose real picture is on a camera's own card.
    package var waiting: [More]?
    /// What was looked for in the transcript already, so it is not asked twice. Not part of undo. New in 1.35.
    package var finds: Finds?
    /// Who talks when, for each recording's file, in its own time. Worked out again when a guest comes or goes. Not part of undo. New in 1.100.
    package var turns: [String: [Turn]]?
    /// Keys and passwords found in each screen file's picture, and what was chosen for each. Not part of undo, so undo never uncovers one. New in 1.130.
    package var keys: KeysFound?

    /// Which transcript each look was made on, as a fingerprint of its words. A look made on other words is out of date.
    package struct Finds: Codable, Equatable {
        /// Repeats, slips and fillers found on this Mac.
        package var local: String?
        /// Repeats and slips found by a model that reads. `by` is which one.
        package var ai: String?, by: String?
        /// Where parts that were added meet the recording, looked at for the words, parts and recordings as they were. New in 1.36.
        package var joins: String?
        /// What was found and is not cut yet, as cuts that are off. Kept apart from the timeline, so undo never takes a find away.
        package var cuts: [Timeline.Cut]?

        package init(local: String? = nil, ai: String? = nil, by: String? = nil, cuts: [Timeline.Cut]? = nil, joins: String? = nil) {
            self.joins = joins
            self.local = local
            self.ai = ai
            self.by = by
            self.cuts = cuts
        }

        /// The same words, whatever the times, give the same fingerprint.
        package static func fingerprint(_ words: [String]) -> String {
            var h: UInt64 = 0xcbf29ce484222325
            for byte in words.joined(separator: " ").utf8 { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
            return String(h, radix: 16)
        }
    }

    /// Those that still need it, for the take named `movie`.
    package func missing(_ movie: String) -> [More] {
        let used = Set([movie] + (more ?? []).map(\.file) + (timeline?.parts ?? []))
        return (waiting ?? []).filter { w in
            guard used.contains(w.file) else { return false }
            let pictures = timeline?.pictures?[w.file] ?? []
            if pictures.contains(where: { $0.length == nil }) { return false }
            var left = w.length, at = 0.0
            for (start, end) in pictures.map({ (max(-$0.offset, $0.start ?? 0), min(($0.length ?? 0) - $0.offset, $0.end ?? .infinity)) }).sorted(by: { $0.0 < $1.0 }) {
                let from = max(at, start), to = min(end, w.length)
                if to > from { left -= to - from; at = to }
            }
            return left > min(1.5, w.length / 2)
        }
    }

    package struct More: Codable, Equatable {
        /// The movie file name.
        package var file: String
        package var length: Double

        package init(file: String, length: Double) {
            self.file = file
            self.length = length
        }
    }

    package static func url(for movie: URL) -> URL { movie.deletingPathExtension().appendingPathExtension("edit.json") }

    /// Every recording it needs, now or after an undo.
    package var files: Set<String> {
        let steps = (history?.past ?? []) + (history?.future ?? [])
        return Set(([state] + steps.map(\.state)).flatMap(\.files))
    }

    // MARK: Undo

    package var state: History.State {
        get { .init(timeline: timeline, more: more) }
        set { timeline = newValue.timeline; more = newValue.more }
    }

    /// Call before each change. Saved with the edit, so it lasts until the next 10 changes, not until the app quits.
    package mutating func step(_ name: String) {
        var h = history ?? History()
        h.past = (h.past + [.init(name: name, state: state)]).suffix(History.depth)
        h.future = []
        history = h
    }

    /// What was undone.
    package mutating func undo() -> String? {
        guard var h = history, let last = h.past.popLast() else { return nil }
        h.future.append(.init(name: last.name, state: state))
        history = h
        state = last.state
        return last.name
    }

    package mutating func redo() -> String? {
        guard var h = history, let next = h.future.popLast() else { return nil }
        h.past.append(.init(name: next.name, state: state))
        history = h
        state = next.state
        return next.name
    }

    /// Throws when the file is there but cannot be read, so it is never replaced by mistake.
    package static func load(for movie: URL) throws -> Edit {
        if Package.of(movie) != nil { return (try TakeStore.read(movie).edit ?? Edit()).withLayers(for: movie) }
        let url = url(for: movie)
        guard let data = try SafeFile.read(url, works: { (try? JSONDecoder().decode(Edit.self, from: $0))?.schema == schemaName }) else { return Edit() }
        struct Header: Decodable { let schema: String }
        guard try JSONDecoder().decode(Header.self, from: data).schema == schemaName else { throw NewerFile() }
        return try JSONDecoder().decode(Edit.self, from: data).withLayers(for: movie)
    }

    package func save(for movie: URL) throws {
        let edit = try keepingLayers(for: movie)
        if Package.of(movie) != nil { return try TakeStore.update(movie) { $0.edit = edit } }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try SafeFile.write(encoder.encode(edit), to: Self.url(for: movie))
    }

    package init(schema: String = schemaName, title: String? = nil, timeline: Timeline? = nil, more: [More]? = nil, history: History? = nil, partOf: String? = nil) {
        self.schema = schema
        self.title = title
        self.timeline = timeline
        self.more = more
        self.history = history
        self.partOf = partOf
    }
}

/// The steps that can be undone and redone. A step keeps the edit as it was on the other side of it.
package struct History: Codable, Equatable {
    package struct State: Codable, Equatable {
        package var timeline: Timeline?
        var more: [Edit.More]?
        var files: [String] { (more ?? []).map(\.file) + (timeline?.files ?? []) + (timeline?.guestFiles ?? []) }

        package init(timeline: Timeline? = nil, more: [Edit.More]? = nil) {
            self.timeline = timeline
            self.more = more
        }
    }

    package struct Step: Codable, Equatable {
        package var name: String, state: State

        package init(name: String, state: State) {
            self.name = name
            self.state = state
        }
    }

    package var past: [Step] = []
    package var future: [Step] = []

    package static var depth: Int { max(1, UserDefaults.standard.object(forKey: "undoSteps") as? Int ?? 10) }

    package init(past: [Step] = [], future: [Step] = []) {
        self.past = past
        self.future = future
    }
}
