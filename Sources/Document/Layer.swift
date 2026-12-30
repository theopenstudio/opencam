import Foundation

/// Any piece of JSON, kept as it was read. What a newer version wrote goes back into the file untouched.
package enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), big(Int64), string(String), array([JSONValue]), object([String: JSONValue])

    package init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int64.self), abs(v) > 1 << 53 { self = .big(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(v): try c.encode(v)
        case let .number(v): try c.encode(v)
        case let .big(v): try c.encode(v)
        case let .string(v): try c.encode(v)
        case let .array(v): try c.encode(v)
        case let .object(v): try c.encode(v)
        }
    }

    package var string: String? { if case let .string(v) = self { return v } else { return nil } }
    package var number: Double? { if case let .number(v) = self { return v } else { return nil } }
    package var object: [String: JSONValue]? { if case let .object(v) = self { return v } else { return nil } }
}

/// Something laid over a take: a transition, a zoom, a caption, B-roll, a picture, a graphic or a sound. It can be moved, trimmed and deleted on its own.
///
/// It is kept as the fields that were read, so a kind or a field only a newer version knows is still there after a save.
/// See "Layers" in docs/FORMAT.md.
package struct Layer: Codable, Equatable, Identifiable, Sendable {
    /// The rows on the timeline, in order.
    package enum Kind: String, CaseIterable, Sendable {
        case transition, zoom, caption, broll, picture, graphic, sound
        /// It has a place on the picture.
        package var isPlaced: Bool { [.caption, .broll, .picture, .graphic].contains(self) }
    }

    /// Where on the picture, as shares of it from the top left.
    package struct Box: Equatable, Sendable {
        package var x: Double, y: Double, width: Double, height: Double
        package init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
        package static let whole = Box(x: 0, y: 0, width: 1, height: 1)
    }

    /// A file a job made or fetched: `file` is inside that job's `assets` folder. Never a path. With `you` as the job, it is in the project's own `assets` folder: see `ProjectAssets`.
    package struct Asset: Equatable, Sendable {
        package var job: String, file: String
        package init(job: String, file: String) { self.job = job; self.file = file }
    }

    /// How it comes in.
    package enum Enter: String, CaseIterable, Sendable { case cut, fade, pop, slide }

    /// The person, in `by`. Anything else is the id of the job that added it.
    package static let you = "you"
    package static let shortest = 0.1

    private(set) var fields: [String: JSONValue]
    /// Not even an object. Kept, and never shown.
    private var odd: JSONValue?

    package init(_ kind: Kind, start: Double, end: Double, by: String = Layer.you, id: String = UUID().uuidString) {
        fields = ["kind": .string(kind.rawValue), "id": .string(id), "by": .string(by)]
        self.start = start
        self.end = end
    }

    package init(fields: [String: JSONValue]) {
        self.fields = fields
        if (fields["id"]?.string ?? "").isEmpty { self.fields["id"] = .string(UUID().uuidString) }
    }

    package init(from decoder: Decoder) throws {
        let value = try JSONValue(from: decoder)
        if let all = value.object { self.init(fields: all) } else {
            self.init(fields: [:])
            odd = value
        }
    }

    package func encode(to encoder: Encoder) throws { try (odd ?? .object(fields)).encode(to: encoder) }

    // MARK: Its fields

    private func text(_ key: String) -> String? { fields[key]?.string }
    private mutating func set(_ key: String, _ value: String?) { fields[key] = value.map(JSONValue.string) }
    private mutating func set(_ key: String, _ value: Double?) { if value?.isFinite != false { fields[key] = value.map(JSONValue.number) } }

    package var id: String { get { text("id") ?? "" } set { set("id", newValue) } }
    /// After a split, on the second half: the id of the half before it. While the two touch and look alike they play as one, see `joinedLayers`.
    package var goesOn: String? { get { text("goesOn") } set { set("goesOn", newValue) } }
    /// And the words a split caption had before it.
    package var whole: String? { get { text("whole") } set { set("whole", newValue) } }
    /// nil: a kind this version does not know.
    package var kind: Kind? { text("kind").flatMap(Kind.init) }
    package var by: String { get { text("by") ?? Self.you } set { set("by", newValue) } }
    /// Seconds in the recording.
    package var start: Double { get { fields["start"]?.number ?? 0 } set { set("start", newValue) } }
    package var end: Double { get { fields["end"]?.number ?? 0 } set { set("end", newValue) } }
    package var length: Double { end - start }
    /// Not in the picture, of the editor or the video. It stays on the timeline, to show again, and a sound it brings is left as its volume says.
    /// A sound has no picture, so it is never hidden. New in 1.142.
    package var isHidden: Bool {
        get { kind != .sound && fields["hidden"] == .bool(true) }
        set { fields["hidden"] = newValue ? .bool(true) : nil }
    }
    package var canHide: Bool { isUsable && kind != .sound }
    /// For one a job sends again: what was hidden stays hidden, unless it says.
    package mutating func keepHidden(_ was: Bool) { isHidden = fields["hidden"] == nil ? was && kind != .sound : isHidden }
    /// What it is called in the lists.
    package var name: String? { get { text("name") } set { set("name", newValue) } }
    /// The words of a caption.
    package var words: String? { get { text("text") } set { set("text", newValue) } }
    package var style: String? { get { text("style") } set { set("style", newValue) } }
    /// How a caption's words come. nil: it doesn't say.
    package var show: CaptionShow? { get { text("show").flatMap(CaptionShow.init) } set { set("show", newValue?.rawValue) } }
    /// Where it lies in the stack of placed layers (B-roll, pictures, graphics and captions): a higher number is drawn over a lower one. nil: where its kind goes by itself, see `depth`. New in 1.99.
    package var z: Double? { get { fields["z"]?.number } set { set("z", newValue) } }
    package var textSize: CaptionSize { get { text("size").flatMap(CaptionSize.init) ?? .medium } set { set("size", newValue.rawValue) } }
    /// The person's own colors for a caption, as `#RRGGBB`: most words, and the words that matter. nil, or anything else in the file: the style's. New in 1.98.
    package var textColor: String? { get { HexColor.read(text("textColor")).map(HexColor.write) } set { set("textColor", newValue) } }
    package var accentColor: String? { get { HexColor.read(text("accentColor")).map(HexColor.write) } set { set("accentColor", newValue) } }
    /// How the app writes it. A caption saved before 1.91, in an older style, says nothing about it and stays as it was: nil.
    package var showsWords: CaptionShow? { show ?? (["Editorial", "Magazine", "Soft pill", "Warm serif", "Fun"].contains(style) ? .word : nil) }
    /// Which transition it is. One a newer version made, which this one doesn't know, is a plain fade.
    package var transition: FilmTransition { get { style.map { FilmTransition(rawValue: $0) ?? .fade } ?? .barDoor } set { style = newValue.rawValue } }
    /// Where in its own clip it starts.
    package var from: Double { get { max(0, fields["from"]?.number ?? 0) } set { set("from", newValue) } }
    /// How far a zoom goes. 1 is none.
    package var amount: Double { get { min(max(fields["amount"]?.number ?? 1.2, 1), 4) } set { set("amount", newValue) } }
    /// The middle of a zoom, as shares of the picture from its top left.
    package var x: Double { get { fields["x"]?.number ?? 0.5 } set { set("x", newValue) } }
    package var y: Double { get { fields["y"]?.number ?? 0.5 } set { set("y", newValue) } }
    /// A sound is full volume unless it says otherwise. Anything else is silent.
    package var volume: Double { get { min(max(fields["volume"]?.number ?? (kind == .sound ? 1 : 0), 0), 1) } set { set("volume", newValue) } }
    package var enter: Enter { get { text("enter").flatMap(Enter.init) ?? .cut } set { set("enter", newValue.rawValue) } }
    /// The clip's id in the library.
    package var clip: String? { get { text("clip") } set { set("clip", newValue) } }
    /// The note it was made for, as its job says. New in 1.82.
    package var note: UUID? { get { text("note").flatMap(UUID.init) } set { set("note", newValue?.uuidString) } }
    /// That note as it was when this layer took its place, so it can come back.
    package var answered: Note? {
        get { fields["answered"].flatMap { try? JSONDecoder().decode(Note.self, from: JSONEncoder().encode($0)) } }
        set { fields["answered"] = newValue.flatMap { try? JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode($0)) } }
    }

    package var box: Box {
        get {
            guard let b = fields["box"]?.object, let x = b["x"]?.number, let y = b["y"]?.number, let w = b["width"]?.number, let h = b["height"]?.number, w > 0, h > 0 else { return .whole }
            return Box(x: x, y: y, width: w, height: h)
        }
        set {
            guard [newValue.x, newValue.y, newValue.width, newValue.height].allSatisfy(\.isFinite) else { return }
            var b = fields["box"]?.object ?? [:]
            (b["x"], b["y"], b["width"], b["height"]) = (.number(newValue.x), .number(newValue.y), .number(newValue.width), .number(newValue.height))
            fields["box"] = .object(b)
        }
    }

    package var asset: Asset? {
        get {
            guard let a = fields["asset"]?.object, let file = a["file"]?.string else { return nil }
            return Asset(job: a["job"]?.string ?? by, file: file)
        }
        set {
            guard let newValue else { return fields["asset"] = nil }
            var a = fields["asset"]?.object ?? [:]
            (a["job"], a["file"]) = (.string(newValue.job), .string(newValue.file))
            fields["asset"] = .object(a)
        }
    }

    /// The words and style its clip was made with. When the caption says something else now, the clip is out of date and the app writes the words itself.
    package var madeWith: (words: String?, style: String?) {
        get { let a = fields["asset"]?.object; return (a?["text"]?.string, a?["style"]?.string) }
        set {
            guard var a = fields["asset"]?.object else { return }
            (a["text"], a["style"]) = (newValue.words.map(JSONValue.string), newValue.style.map(JSONValue.string))
            fields["asset"] = .object(a)
        }
    }

    /// A caption whose clip still says what the caption says.
    package var clipIsCurrent: Bool {
        guard kind == .caption, asset != nil else { return asset != nil }
        // A clip is one whole phrase in its own colors, so picking how the words come, or a color, makes it out of date too.
        return madeWith.words == words && madeWith.style == style && show == nil && textColor == nil && accentColor == nil
    }

    /// This version can draw or play it.
    package var isUsable: Bool { odd == nil && kind != nil && fields["start"]?.number != nil && fields["end"]?.number != nil && end > start }

    /// For the lists: its name, its words, or its file.
    package var label: String {
        if let words, kind == .caption, !words.isEmpty { return words }
        if let name, !name.isEmpty { return name }
        if kind == .zoom { return String(format: "%.1fx", amount) }
        if kind == .transition { return transition.name }
        return asset.map { (($0.file as NSString).lastPathComponent as NSString).deletingPathExtension } ?? clip ?? "Layer"
    }
}

package extension Layer {
    /// The folder a job keeps its files in, for a take at `movie`: in its project, or beside a take in an ordinary folder.
    static func assets(job: String, near movie: URL) -> URL? {
        isPlain(job) ? home(of: movie).appendingPathComponent(inside(job)) : nil
    }

    static func home(of movie: URL) -> URL { Package.of(movie) ?? movie.deletingLastPathComponent() }
    private static func inside(_ job: String) -> String { job == you ? "assets" : "jobs/\(job)/assets" }

    private static func isPlain(_ name: String) -> Bool { !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0") && name != "~" }

    /// The file, only if it is a real file inside `folder`, with no link and no .. anywhere on the way. nil: not there, or not allowed.
    static func file(_ path: String, in folder: URL) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy(isPlain) else { return nil }
        var at = folder
        // The job's folder and its assets folder must be real too.
        for place in [folder.deletingLastPathComponent(), folder] where type(place) != .typeDirectory { return nil }
        for (i, part) in parts.enumerated() {
            at.appendPathComponent(part)
            guard type(at) == (i == parts.count - 1 ? .typeRegular : .typeDirectory) else { return nil }
        }
        return at
    }

    private static func type(_ url: URL) -> FileAttributeType? { try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType }

    /// The file, in the take's project, or in another one if the take was moved away from its job.
    static func find(_ asset: Asset, near movie: URL) -> URL? {
        guard let first = assets(job: asset.job, near: movie) else { return nil }
        if let here = file(asset.file, in: first) { return here }
        let home = home(of: movie), root = home.deletingLastPathComponent()
        let others = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return others.sorted { $0.path < $1.path }.lazy.compactMap { file(asset.file, in: $0.appendingPathComponent(inside(asset.job))) }.first
    }
}

/// A copy of a take's layers in a file of their own, `<take>.layers.json` beside its document.
/// Versions from before layers drop what they don't know when they save, so this is where the layers are found again.
package struct LayersFile: Codable, Equatable {
    package static let schemaName = "freethecam.layers/1"
    package var schema = schemaName
    package var layers: [Layer]

    package init(_ layers: [Layer]) { self.layers = layers }

    package static func url(for movie: URL) -> URL {
        let name = movie.deletingPathExtension().lastPathComponent + ".layers.json"
        return Package.of(movie)?.appendingPathComponent("takes/\(name)") ?? movie.deletingLastPathComponent().appendingPathComponent(name)
    }

    package static func read(for movie: URL) -> LayersFile? {
        guard let data = try? SafeFile.read(url(for: movie), works: { (try? JSONDecoder().decode(LayersFile.self, from: $0)) != nil }) else { return nil }
        let file = try? JSONDecoder().decode(LayersFile.self, from: data)
        return file?.schema == schemaName ? file : nil
    }

    static func exists(for movie: URL) -> Bool { FileManager.default.fileExists(atPath: url(for: movie).path) }

    /// One that can't be read, or is from a newer version, is left as it is.
    static func write(_ layers: [Layer], for movie: URL) throws {
        let now = read(for: movie)
        if now == nil, exists(for: movie) { return }
        guard now?.layers != layers else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try SafeFile.write(encoder.encode(LayersFile(layers)), to: url(for: movie))
    }
}

extension Edit {
    /// No `layers` at all, with a layers file there, means an older version saved last and dropped them. They come back, in the undo steps too.
    func withLayers(for movie: URL) -> Edit {
        guard timeline != nil, timeline?.layers == nil, let kept = LayersFile.read(for: movie)?.layers, !kept.isEmpty else { return self }
        return filling(kept)
    }

    /// Every state says what its layers are, so none at all can only mean an older version.
    func filling(_ layers: [Layer]) -> Edit {
        var new = self
        func fill(_ t: inout Timeline?) { if t != nil, t?.layers == nil { t?.layers = layers } }
        fill(&new.timeline)
        if var h = new.history {
            for i in h.past.indices { fill(&h.past[i].state.timeline) }
            for i in h.future.indices { fill(&h.future[i].state.timeline) }
            new.history = h
        }
        return new
    }

    /// Ready to save, with the layers file written first.
    func keepingLayers(for movie: URL) throws -> Edit {
        guard let t = timeline, t.layers?.isEmpty == false || LayersFile.exists(for: movie) else { return self }
        // One only a newer version can read: that version still has to be able to tell that this one knew nothing of it.
        if t.layers == nil, LayersFile.read(for: movie) == nil { return self }
        try LayersFile.write(t.layers ?? [], for: movie)
        return filling([])
    }
}

extension Layer {
    /// This and `next`, its second half, as the one they were. nil: they don't go on from each other any more, because one was moved, trimmed or changed.
    func joined(_ next: Layer) -> Layer? {
        guard isUsable, next.isUsable, kind != .transition, abs(end - next.start) < 0.0005, next.enter == .cut else { return nil }
        var a = fields, b = next.fields
        for key in ["id", "start", "end", "from", "enter", "answered", "note", "goesOn", "whole", "text"] { a[key] = nil; b[key] = nil }
        guard a == b else { return nil }
        var one = self
        one.end = next.end
        if kind == .caption {
            func plain(_ s: String) -> [String.SubSequence] { s.replacingOccurrences(of: "*", with: "").split(whereSeparator: \.isWhitespace) }
            // A word that was changed in one of them makes them two captions.
            guard let whole = next.whole, plain((words ?? "") + " " + (next.words ?? "")) == plain(whole) else { return nil }
            one.words = whole
        }
        return one
    }
}

package extension Timeline {
    /// The layers as they play: halves of a split that still touch are one again, so a split changes nothing in the video.
    var joinedLayers: [Layer] {
        var all = layers ?? []
        guard all.contains(where: { $0.goesOn != nil }) else { return all }
        var found = true
        while found {
            found = false
            for j in all.indices {
                guard let before = all[j].goesOn, let i = all.firstIndex(where: { $0.id == before }), i != j, let one = all[i].joined(all[j]) else { continue }
                let gone = all[j].id
                all[i] = one
                for k in all.indices where all[k].goesOn == gone { all[k].goesOn = one.id }
                all.remove(at: j)
                found = true
                break
            }
        }
        return all
    }
}
