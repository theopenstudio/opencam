import Document
import Editing
import Foundation

/// Cuts another program wants made. It leaves this in a folder, and the app picks it up, so only the app ever changes a take.
package struct AgentNote: Codable, Equatable {
    package static let schemaName = "freethecam.agent/1"

    package struct Cut: Codable, Equatable {
        package var start: Double, end: Double
        package var reason: String

        package init(start: Double, end: Double, reason: String) {
            self.start = start
            self.end = end
            self.reason = reason
        }
    }

    package var schema = schemaName
    package var id = UUID()
    /// The take, as `AgentLibrary` names it.
    package var take: String
    package var from: String
    /// Cut them, if the person allows it. Otherwise they are suggestions.
    package var apply = false
    /// The same program's earlier suggestions go.
    package var replace = false
    package var cuts: [Cut]
    /// These need `apply` too. Stretches to play again, moments to star, and another name for the take.
    package var keep: [Cut]?
    package var stars: [Double]?
    package var title: String?
    /// The cuts are fillers.
    package var fillers: Bool?
    /// Written on the picture. Needs `apply` too, since a note has no suggested state.
    package var notes: [Note]?
    /// The camera's color. Needs `apply` too.
    package var color: ColorChange?
    /// A job's layers. Needs `apply` too.
    package var layers: LayerChange?

    /// Where captions that are there go, by their ids. Needs `apply` too.
    package var places: [String: Place]?

    package struct Place: Codable, Equatable {
        package var x: Double, y: Double, width: Double, height: Double
        package init(_ b: Layer.Box) { (x, y, width, height) = (b.x, b.y, b.width, b.height) }
        var box: Layer.Box? { [x, y, width, height].allSatisfy(\.isFinite) && width > 0 && height > 0 && x < 1 && y < 1 && x + width > 0 && y + height > 0 ? .init(x: x, y: y, width: width, height: height) : nil }
    }

    package struct ColorChange: Codable, Equatable {
        package var camera: Int
        /// nil: back to as recorded.
        package var grade: Grade?

        package init(camera: Int, grade: Grade?) {
            self.camera = camera
            self.grade = grade
        }
    }

    package init(take: String, from: String, apply: Bool = false, replace: Bool = false, cuts: [Cut] = [], keep: [Cut]? = nil, stars: [Double]? = nil, title: String? = nil, fillers: Bool? = nil, notes: [Note]? = nil, color: ColorChange? = nil) {
        self.color = color
        self.notes = notes
        self.keep = keep
        self.stars = stars
        self.title = title
        self.fillers = fillers
        self.take = take
        self.from = from
        self.apply = apply
        self.replace = replace
        self.cuts = cuts
    }

    package var suggestions: [Timeline.Suggestion] {
        cuts.filter { $0.start.isFinite && $0.end.isFinite && $0.end > $0.start }.prefix(1000).map {
            let why = $0.reason.trimmingCharacters(in: .whitespacesAndNewlines)
            return .init(range: .init(start: $0.start, end: $0.end), hint: .init(reason: why.isEmpty ? "Suggested" : String(why.prefix(160)), by: String(from.prefix(40))))
        }
    }

    /// What undoing it is called.
    package func step(cut: Bool) -> String {
        let n = suggestions.count, name = String(from.prefix(40)), what = fillers == true ? "Filler" : "Part"
        if !cut { return "\(name): Suggest \(n) \(n == 1 ? "Cut" : "Cuts")" }
        if n > 0 { return "\(name): Cut \(n) \(what)\(n == 1 ? "" : "s")" }
        if notes?.isEmpty == false { return "\(name): Add \(notes?.count == 1 ? "Note" : "Notes")" }
        if color != nil { return "\(name): Change Color" }
        if let layers { return layers.layers.isEmpty ? "\(name): Take Layers Away" : "\(name): Add \(layers.layers.count) \(layers.layers.count == 1 ? "Layer" : "Layers")" }
        if let places { return "\(name): Place \(places.count) \(places.count == 1 ? "Caption" : "Captions")" }
        return "\(name): " + (keep?.isEmpty == false ? "Put Back" : "Star")
    }

    /// The new name, if it's one.
    package var name: String? { title.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) }.flatMap { $0.isEmpty ? nil : $0 } }

    /// Returns how many there were.
    package func put(in t: inout Timeline, length: Double, cut: Bool) -> Int {
        let all = cut ? suggestions.map { s -> Timeline.Suggestion in
            var hint = s.hint
            hint.done = true
            return .init(range: s.range, hint: hint)
        } : suggestions
        var n = t.suggest(all, why: fillers == true ? "Filler" : "Suggested", in: length, by: String(from.prefix(40)), replace: replace, on: cut)
        guard cut else { return n }
        for k in keep ?? [] where k.start.isFinite && k.end.isFinite && k.end > k.start {
            let was = t
            t.keep(.init(start: k.start, end: k.end))
            if t != was { n += 1 }
        }
        for s in stars ?? [] where s.isFinite && s >= 0 && s <= length && !t.stars.contains(where: { abs($0 - s) < 0.3 }) {
            t.stars = (t.stars + [s]).sorted()
            n += 1
        }
        for var note in (notes ?? []).prefix(100) {
            note.text = String(note.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Timeline.longestNote))
            let values = [note.start, note.x, note.y, note.width, note.height] + (note.end.map { [$0] } ?? [])
            guard !note.text.isEmpty, values.allSatisfy(\.isFinite), note.start >= 0, note.start <= length, note.end.map({ $0 > note.start }) ?? true, (t.notes ?? []).count < 500 else { continue }
            // Only a web address is kept, as it will be shown.
            note.link = note.link.flatMap(Note.web)
            note.end = note.end.map { min($0, length) }
            note.width = min(max(note.width, 0.02), 1)
            note.height = min(max(note.height, 0.02), 1)
            note.x = min(max(note.x, 0), 1 - note.width)
            note.y = min(max(note.y, 0), 1 - note.height)
            guard !(t.notes ?? []).contains(where: { $0.text == note.text && $0.start == note.start }) else { continue }
            t.addNote(note)
            n += 1
        }
        if let c = color, c.camera == 1 || c.camera == 2 {
            let g = c.grade.flatMap { $0.isNone ? nil : $0 }
            if c.camera == 1 { t.grade = g } else { t.grade2 = g }
            n += 1
        }
        if let layers { n += layers.put(in: &t, length: length) }
        if let boxes = places?.compactMapValues(\.box) {
            n += (t.layers ?? []).filter { $0.kind == .caption && boxes[$0.id] != nil }.count
            t.place(boxes)
        }
        return n
    }

    // MARK: The folder

    package static var folder: URL { folder(for: Bundle.main.bundleIdentifier) }

    /// A test copy of the app has a folder of its own. Whoever reads a request first answers it, so with one folder it could answer for the real app.
    package static func folder(for id: String?) -> URL {
        let copy = id.flatMap { $0.hasPrefix("local.recorder.") ? String($0.dropFirst("local.recorder.".count)) : nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Free the Cam/Agents" + (copy.map { "-" + $0 } ?? ""))
    }

    /// Where it is, to see if it's been picked up.
    package func leave(in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))-\(id.uuidString).json")
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        return url
    }

    /// Oldest first. nil: it can't be read.
    package static func waiting(in folder: URL) -> [(url: URL, note: AgentNote?)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let note = size < 2_000_000 ? (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AgentNote.self, from: $0) } : nil
            return (url, note?.schema == schemaName ? note : nil)
        }
    }
}
