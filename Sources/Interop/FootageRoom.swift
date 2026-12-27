import Foundation

/// Runs Footage's command. A protocol, so a test can stand in for it.
package protocol FootageAsking: Sendable {
    /// `input` is what must not be among the arguments, which any program can see: a key.
    func ask(_ arguments: [String], input: Data?, limit: Double) async throws -> Data
}

extension FootageAsking {
    package func ask(_ arguments: [String], limit: Double) async throws -> Data { try await ask(arguments, input: nil, limit: limit) }
}

/// Why Footage did not answer.
package enum FootageTrouble: LocalizedError, Equatable {
    case absent
    /// This Footage is from before the command.
    case old
    case slow
    /// In Footage's own words.
    case said(String)
    case unreadable

    package var errorDescription: String? {
        switch self {
        case .absent: return "Footage isn't installed on this Mac."
        case .old: return "This needs a newer Footage."
        case .slow: return "Footage took too long to answer."
        case let .said(why): return why
        case .unreadable: return "Footage answered in a way this version can't read."
        }
    }
}

/// A person read the question and clicked its button. Nothing is moved or deleted without one, and only
/// the confirm dialog (`Confirming.swift`) makes it: a test looks for any other place.
package struct PersonConfirmed {
    package init(clickedIn dialog: String) {}
}

/// The `footage` command on this Mac.
package struct FootageTool: FootageAsking {
    let url: URL

    package init?(_ url: URL? = FootageHandoff.findTool()) {
        guard let url else { return nil }
        self.url = url
    }

    package func ask(_ arguments: [String], input: Data?, limit: Double) async throws -> Data {
        let url = url
        return try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try Self.run(url, arguments, input: input, limit: limit) }) }
        }
    }

    /// Waits, so never on the main thread.
    private static func run(_ tool: URL, _ arguments: [String], input: Data?, limit: Double) throws -> Data {
        // A file, not a pipe: an import that it starts goes on after it, and would hold a pipe open.
        let fm = FileManager.default, to = fm.temporaryDirectory.appendingPathComponent("ftc-footage-" + UUID().uuidString)
        guard fm.createFile(atPath: to.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw FootageTrouble.unreadable }
        defer { try? fm.removeItem(at: to) }
        let out = try FileHandle(forWritingTo: to)
        defer { try? out.close() }
        let process = Process(), ended = DispatchSemaphore(value: 0)
        process.executableURL = tool
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = FootageHandoff.searchPath.joined(separator: ":")
        process.environment = env
        let given = input.map { _ in Pipe() }
        process.standardInput = given ?? FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { throw FootageTrouble.absent }
        if let given, let input {
            // Small enough for the pipe, so this never waits. A Footage that ended already must not end the app.
            _ = fcntl(given.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? given.fileHandleForWriting.write(contentsOf: input)
            try? given.fileHandleForWriting.close()
        }
        if ended.wait(timeout: .now() + limit) == .timedOut {
            process.terminate()
            if ended.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            throw FootageTrouble.slow
        }
        return try answer((try? Data(contentsOf: to)) ?? Data(), status: process.terminationStatus)
    }

    /// What it printed, or why it did not do it. 2 is what it ends with when it doesn't know a command.
    static func answer(_ data: Data, status: Int32) throws -> Data {
        if status == 0 { return data }
        struct Said: Decodable { let error: String }
        if let said = try? JSONDecoder().decode(Said.self, from: data) { throw FootageTrouble.said(said.error) }
        throw status == 2 ? FootageTrouble.old : FootageTrouble.said("Footage stopped before it finished.")
    }
}

// MARK: What it has

/// One clip, as the Library shows it.
package struct LibraryClip: Identifiable, Equatable, Sendable {
    /// Footage's one name for the file, everywhere. A take that Footage doesn't list has its path here.
    package var id: String
    package var name = ""
    /// OpenCam's name for it, when it is a take.
    package var take: String?
    /// "inbox", "library", "archive", "recorder", "card" or "mac".
    package var place = ""
    package var drive: String?
    /// nil: its drive isn't plugged in.
    package var file: URL?
    package var filmed: Date?
    package var length = 0.0
    package var size: Int64 = 0
    package var camera = ""
    package var picture: URL?
    /// A small copy on this Mac, which plays with every drive out.
    package var preview: URL?
    package var title: String?
    package var summary: String?
    /// "edit", "later" or "storage".
    package var status: String?
    package var idea: String?
    package var sections: [String] = []
    package var topics: [String] = []
    package var people: [String] = []
    package var places: [String] = []
    package var tags: [String] = []
    package var hasTranscript = false
    package var speech: Bool?
    /// The videos it is in. Footage keeps this list.
    package var usedIn: [String] = []
    /// The same videos by id, for the ones that have one. A take's id is its file's name.
    package var usedBy: Set<String> = []

    package init(id: String) { self.id = id }

    /// The whole file when its drive is here, else the small copy on this Mac.
    package var plays: URL? { file ?? preview }
    package var isTake: Bool { take != nil }
    /// Made by AI, for a job. It stays with the job, and Footage doesn't know it.
    package var isMade: Bool { place == Self.made }
    package static let made = "made"

    /// Its title. A camera's own file name says nothing, so a clip with no title says what filmed it and when.
    package var label: String {
        if let title, !title.isEmpty { return title }
        let stem = (name as NSString).deletingPathExtension
        let plain = ["DJI_", "IMG_", "MVI_", "DSC", "GX", "GH", "GOPR", "PXL_", "VID_", "REC_", "C0", "P10"].contains { stem.uppercased().hasPrefix($0) }
        guard plain, let filmed else { return stem.isEmpty ? "Clip" : stem }
        return (camera.isEmpty ? "Clip" : camera + " clip") + ", " + filmed.formatted(date: .omitted, time: .shortened)
    }
}

/// One line of what was said.
package struct SaidLine: Equatable, Codable, Sendable {
    package let start: Double, end: Double, text: String

    package init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

package struct LibraryPhoto: Identifiable, Equatable, Sendable {
    package let id: String, name: String
    package let filmed: Date?
    package let camera: String
    package let drive: String?
    /// Still on this Mac, waiting for the library drive.
    package let waiting: Bool
    package let thumbnail: URL?, view: URL?, file: URL?
}

/// A drive or a camera card.
package struct LibraryDrive: Identifiable, Equatable, Sendable {
    package enum Role: String, Sendable { case library, archive, card, drive }
    /// A video on a card.
    package struct Take: Identifiable, Equatable, Sendable {
        package enum Status: String, Sendable { case new, queued, waiting, safe, kept, deleted }
        package var id: String { key }
        package let key: String, name: String
        package let size: Int64
        package let filmed: Date?
        package let status: Status
        package let length: Double
        package let title: String?
        package let file: URL?, plays: URL?, thumbnail: URL?
    }

    package var id: String { role.rawValue + name }
    package let role: Role
    package let name: String
    package let mounted: Bool
    package let clips: Int
    package let free: Int64?, total: Int64?
    package let takes: [Take]

    /// Takes nobody has chosen about, and that are nowhere but on the card.
    package var fresh: [Take] { takes.filter { $0.status == .new } }
}

/// What Footage is doing, and what is plugged in. Cheap to ask for.
package struct FootageNow: Equatable, Sendable {
    package var importing = false
    /// In Footage's own words, like "Copying 2 of 6".
    package var last: String?
    package var libraryName: String?, archiveName: String?
    package var libraryIn = false, archiveIn = false
    package var cards: [String] = []
    /// Footage waits for the person to choose what to keep from a card.
    package var asks = false

    package init() {}
}

package struct FootageIdea: Identifiable, Equatable, Decodable, Sendable {
    package var id: String { slug }
    package let slug: String, title: String
}

package struct LibraryList: Equatable, Sendable {
    /// Every clip in Footage's library, newest first.
    package var clips: [LibraryClip] = []
    /// Clips that stay on a card, or on this Mac where they were found.
    package var elsewhere: [LibraryClip] = []
    /// The sections there are, also those with nothing in them.
    package var sections: [String] = []
    /// Titles, sections and the rest came with it. An older Footage sends only names and dates.
    package var full = false

    package init() {}
}

// MARK: Changes

/// Words about a clip that can be changed. nil leaves one alone, and an empty string clears it.
package struct ClipEdit: Equatable, Sendable {
    package var title: String?, summary: String?, status: String?, idea: String?
    package var addTags: [String] = [], removeTags: [String] = []
    package var addSections: [String] = [], removeSections: [String] = []

    package init(title: String? = nil, summary: String? = nil, status: String? = nil, idea: String? = nil) {
        self.title = title
        self.summary = summary
        self.status = status
        self.idea = idea
    }

    package var isEmpty: Bool { self == ClipEdit() }

    var arguments: [String] {
        // With =, so words that start with a dash are never read as an option.
        [("title", title), ("summary", summary), ("status", status), ("idea", idea)].compactMap { name, value in value.map { "--\(name)=\($0)" } }
            + [("add-tag", addTags), ("remove-tag", removeTags), ("add-section", addSections), ("remove-section", removeSections)].flatMap { name, all in all.map { "--\(name)=\($0)" } }
    }
}

/// The AI steps Footage runs on every clip by itself, also with the app closed. It keeps them, the app sets them.
package struct FootageAI: Equatable, Sendable {
    /// Writes down what is said, on this Mac.
    package var transcribes = true
    /// Writes the title, the description and the sections, with Claude.
    package var describes = true
    package var model = "sonnet"
    package var models = ["haiku", "sonnet", "opus"]
    package var instructions = ""
    /// The instructions that came with Footage.
    package var standard = ""
    /// Sent after the instructions every time. It can't be changed.
    package var always = ""
    /// What each step needs is on this Mac.
    package var canTranscribe = true, canDescribe = true
    /// The AI gateway its descriptions go through. Empty: none. nil: this Footage doesn't know about gateways.
    package var gateway: String?

    package init() {}

    struct Answer: Decodable {
        struct Ready: Decodable { let transcribe: Bool?, describe: Bool? }
        let schema: String, instructions: String, standard: String, transcribe: Bool, describe: Bool, model: String
        let always: String?, models: [String]?, ready: Ready?, gateway: String?
    }

    init(_ a: Answer) {
        (transcribes, describes, model, instructions, standard) = (a.transcribe, a.describe, a.model, a.instructions, a.standard)
        models = a.models ?? [a.model]
        always = a.always ?? ""
        canTranscribe = a.ready?.transcribe ?? true
        canDescribe = a.ready?.describe ?? true
        gateway = a.gateway
    }

    /// Longer than this, Footage refuses them.
    package static let limit = 8000
}

/// nil leaves one alone. Empty instructions go back to the standard ones.
package struct FootageAIChange: Equatable, Sendable {
    package var transcribes: Bool?, describes: Bool?, model: String?, instructions: String?

    package init(transcribes: Bool? = nil, describes: Bool? = nil, model: String? = nil, instructions: String? = nil) {
        (self.transcribes, self.describes, self.model, self.instructions) = (transcribes, describes, model, instructions)
    }

    var arguments: [String] {
        [transcribes.map { "--transcribe=" + ($0 ? "on" : "off") }, describes.map { "--describe=" + ($0 ? "on" : "off") }, model.map { "--model=" + $0 }, instructions.map { "--instructions=" + $0 }].compactMap { $0 }
    }
}

/// How one clip came out of a move or a delete.
package struct ClipResult: Equatable, Decodable, Sendable {
    package let name: String
    package let ok: Bool
    package let error: String?

    private enum Key: String, CodingKey { case name, ok, error }

    package init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        name = (try? box.decode(String.self, forKey: .name)) ?? ""
        error = try? box.decode(String.self, forKey: .error)
        ok = (try? box.decode(Bool.self, forKey: .ok)) ?? (error == nil)
    }
}

/// Everything the Library asks of Footage, all through its command. OpenCam never opens Footage's own files.
package struct FootageRoom: Sendable {
    private let tool: FootageAsking
    /// How long to wait. A move of big clips takes as long as it takes.
    private let patience: Double

    package init(_ tool: FootageAsking, patience: Double = 30) {
        self.tool = tool
        self.patience = patience
    }

    // Reading

    package func list() async throws -> LibraryList { try Self.list(await tool.ask(["clips", "--json"], limit: patience)) }

    /// What was said in every clip, by clip.
    package func transcripts(_ ids: [String] = []) async throws -> [String: [SaidLine]] {
        struct Answer: Decodable { let transcripts: [String: [Loose<SaidLine>]] }
        return try read(Answer.self, await tool.ask(["transcript"] + ids + ["--json"], limit: patience)).transcripts.mapValues { $0.compactMap(\.value) }
    }

    /// The first moment that matches in each clip, for a Footage that can't hand over its transcripts.
    package func moments(_ words: String) async throws -> [String: SaidLine] {
        struct Moment: Decodable { let start: Double, text: String }
        struct Hit: Decodable { let id: String; let moments: [Loose<Moment>]? }
        let data = try await tool.ask(["search", "--json", "--limit=500"] + words.split(separator: " ").map(String.init).filter { !$0.hasPrefix("-") }, limit: patience)
        var out: [String: SaidLine] = [:]
        for hit in try read([Loose<Hit>].self, data).compactMap(\.value) {
            if let first = hit.moments?.compactMap(\.value).first { out[hit.id] = SaidLine(start: first.start, end: first.start, text: first.text) }
        }
        return out
    }

    package func photos() async throws -> [LibraryPhoto] {
        struct Row: Decodable { let id: String, name: String; let captured_at: String?, camera: String?, drive: String?, `where`: String?, thumbnail: String?, view: String?, file: String? }
        struct Answer: Decodable { let photos: [Loose<Row>] }
        return try read(Answer.self, await tool.ask(["photos", "--json"], limit: patience)).photos.compactMap(\.value).map {
            LibraryPhoto(id: $0.id, name: $0.name, filmed: Self.date($0.captured_at), camera: $0.camera ?? "", drive: $0.drive, waiting: $0.where == "mac",
                         thumbnail: Self.url($0.thumbnail), view: Self.url($0.view), file: Self.url($0.file))
        }
    }

    /// Every drive and card with its takes. It reads the card, so it can take a while.
    package func drives(pictures: Bool = false) async throws -> ([LibraryDrive], FootageNow) {
        let data = try await tool.ask(["drives"] + (pictures ? ["--thumbs"] : []) + ["--json"], limit: pictures ? patience * 4 : patience)
        struct File: Decodable { let key: String, name: String; let size: Double?, captured_at: String?, status: String?, duration: Double?, title: String?, file: String?, play: String?, thumbnail: String? }
        struct Row: Decodable { let role: String, name: String; let mounted: Bool?, clips: Double?, free: Double?, total: Double?, files: [Loose<File>]? }
        struct Answer: Decodable { let drives: [Loose<Row>] }
        let drives = try read(Answer.self, data).drives.compactMap(\.value).compactMap { row -> LibraryDrive? in
            guard let role = LibraryDrive.Role(rawValue: row.role) else { return nil }
            let takes = (row.files ?? []).compactMap(\.value).map {
                LibraryDrive.Take(key: $0.key, name: $0.name, size: Int64($0.size ?? 0), filmed: Self.date($0.captured_at), status: .init(rawValue: $0.status ?? "") ?? .kept,
                                  length: $0.duration ?? 0, title: $0.title, file: Self.url($0.file), plays: Self.url($0.play ?? $0.file), thumbnail: Self.url($0.thumbnail))
            }
            return LibraryDrive(role: role, name: row.name, mounted: row.mounted ?? false, clips: Int(row.clips ?? 0), free: row.free.map { Int64($0) }, total: row.total.map { Int64($0) }, takes: takes)
        }
        return (drives, try Self.now(data))
    }

    package func now() async throws -> FootageNow { try Self.now(await tool.ask(["drives", "--quick", "--json"], limit: patience)) }

    package func ideas() async throws -> [FootageIdea] {
        struct Answer: Decodable { let ideas: [Loose<FootageIdea>] }
        return try read(Answer.self, await tool.ask(["ideas", "--json"], limit: patience)).ideas.compactMap(\.value)
    }

    // Changing words. No file is moved by these.

    package func edit(_ ids: [String], _ change: ClipEdit) async throws {
        guard !ids.isEmpty, !change.isEmpty else { return }
        _ = try await tool.ask(["edit"] + ids + change.arguments + ["--json"], limit: patience * 2)
    }

    /// Says that a video uses these clips, or no longer does. It only adds to or takes from the list in each clip's own notes.
    package func used(_ ids: [String], in video: String, title: String, _ on: Bool) async throws {
        guard !ids.isEmpty else { return }
        _ = try await tool.ask(["used"] + ids + ["--video=\(video)", "--title=\(title)", on ? "--on" : "--off", "--json"], limit: patience)
    }

    /// Asks Claude for a clip's title, description and sections again. What was typed by hand stays.
    package func describe(_ id: String) async throws {
        _ = try await tool.ask(["describe", id, "--json"], limit: 420)
    }

    /// What the AI does by itself with your footage and what it is told, after a change if there is one.
    package func ai(_ change: FootageAIChange = .init()) async throws -> FootageAI {
        let a = try read(FootageAI.Answer.self, await tool.ask(["ai"] + change.arguments + ["--json"], limit: patience))
        guard a.schema.hasPrefix("footage.ai/1") else { throw FootageTrouble.unreadable }
        return FootageAI(a)
    }

    /// Sends its descriptions through the person's own AI gateway, or with nil no longer. The key goes in on the input, and Footage keeps it in the keychain.
    package func gateway(_ to: (address: String, key: String)?) async throws {
        _ = try await tool.ask(["ai", "--gateway=" + (to?.address ?? "off"), "--json"], input: to.map { Data($0.key.utf8) }, limit: patience)
    }

    /// Corrects one line. The words as they were heard are kept by Footage. One argument, so words that start
    /// with a dash are not read as an option. Footage splits it at the first colon.
    package func correct(_ id: String, line: Int, to text: String) async throws {
        _ = try await tool.ask(["transcript", id, "--line=\(line):\(text)", "--json"], limit: patience)
    }

    /// Copies originals into a new folder in Downloads.
    package func save(photos ids: [String], folder: String) async throws -> URL? {
        struct Answer: Decodable { let folder: String? }
        return Self.url(try read(Answer.self, await tool.ask(["photos", "--folder=\(folder)", "--json", "--save"] + ids, limit: 3600)).folder)
    }

    /// Starts importing takes that were kept on a card.
    package func keep(takes keys: [String]) async throws {
        _ = try await tool.ask(["card"] + keys.map { "--keep=\($0)" } + ["--json"], limit: patience)
    }

    // Moving and deleting. Each needs the person's click, and Footage checks every copy itself.

    private struct Done: Decodable { let done: [Loose<ClipResult>] }

    /// `to`: "library", "archive" or "card:" and its name.
    package func move(_ ids: [String], to: String, _ yes: PersonConfirmed) async throws -> [ClipResult] {
        try read(Done.self, await tool.ask(["move"] + ids + ["--to=\(to)", "--confirmed", "--json"], limit: 6 * 3600)).done.compactMap(\.value)
    }

    package func delete(_ ids: [String], _ yes: PersonConfirmed) async throws -> [ClipResult] {
        try read(Done.self, await tool.ask(["delete"] + ids + ["--confirmed", "--json"], limit: 3600)).done.compactMap(\.value)
    }

    package func delete(photos ids: [String], _ yes: PersonConfirmed) async throws -> [ClipResult] {
        try read(Done.self, await tool.ask(["photos", "--confirmed", "--json", "--delete"] + ids, limit: 3600)).done.compactMap(\.value)
    }

    /// Deletes takes from a card, and imports the ones that are kept. Returns what could not be deleted.
    package func decide(keep: [String], delete: [String], _ yes: PersonConfirmed) async throws -> [ClipResult] {
        struct Answer: Decodable { let failed: [Loose<ClipResult>]? }
        let keys = keep.map { "--keep=\($0)" } + delete.map { "--delete=\($0)" }
        return try read(Answer.self, await tool.ask(["card"] + keys + ["--confirmed", "--json"], limit: 3600)).failed?.compactMap(\.value) ?? []
    }

    // MARK: Reading what it printed

    private func read<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        guard let out = try? JSONDecoder().decode(type, from: data) else { throw FootageTrouble.unreadable }
        return out
    }

    private static func url(_ path: String?) -> URL? { path.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } }

    static func date(_ s: String?) -> Date? {
        guard let s, s.count >= 19 else { return nil }
        let n = s.prefix(19).split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard n.count == 6 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4], second: n[5]))
    }

    private static func now(_ data: Data) throws -> FootageNow {
        struct Import: Decodable { let running: Bool?, last: String? }
        struct Mounted: Decodable { let library: Bool?, archive: Bool?, cards: [String]? }
        struct Answer: Decodable { let `import`: Import?; let ask: Bool?; let mounted: Mounted?; let library: String?, archive: String? }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data) else { throw FootageTrouble.unreadable }
        var out = FootageNow()
        out.importing = a.import?.running ?? false
        out.last = a.import?.last
        out.libraryName = a.library
        out.archiveName = a.archive
        out.libraryIn = a.mounted?.library ?? false
        out.archiveIn = a.mounted?.archive ?? false
        out.cards = a.mounted?.cards ?? []
        out.asks = a.ask ?? false
        return out
    }

    private static let videos: Set<String> = ["mov", "mp4", "m4v", "lrf", "insv"]

    /// What `footage clips --json` printed. One odd clip never empties the list.
    static func list(_ data: Data) throws -> LibraryList {
        struct Row: Decodable {
            let id: String, name: String
            let take: String?, `where`: String?, drive: String?, file: String?, captured_at: String?, duration: Double?, size: Double?, camera: String?
            let thumbnail: String?, preview: String?, title: String?, summary: String?, status: String?, idea: String?
            let sections: [String]?, topics: [String]?, people: [String]?, places: [String]?, tags: [String]?
            let has_transcript: Bool?, speech: Bool?, used_in: [Loose<Used>]?
        }
        struct Answer: Decodable { let schema: String; let clips: [Loose<Row>]; let elsewhere: [Loose<Row>]?; let sections: [String]? }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), a.schema.hasPrefix("footage.clips/1") else { throw FootageTrouble.unreadable }
        func clips(_ rows: [Loose<Row>]) -> [LibraryClip] {
            rows.compactMap(\.value).filter { videos.contains(($0.name as NSString).pathExtension.lowercased()) }.map { r in
                var c = LibraryClip(id: r.id)
                c.name = r.name
                c.take = r.take
                c.place = r.where ?? ""
                c.drive = r.drive
                c.file = url(r.file)
                c.filmed = date(r.captured_at)
                c.length = r.duration ?? 0
                c.size = Int64(r.size ?? 0)
                c.camera = r.camera ?? ""
                c.picture = url(r.thumbnail)
                c.preview = url(r.preview)
                c.title = r.title
                c.summary = r.summary
                c.status = r.status
                c.idea = r.idea
                c.sections = r.sections ?? []
                c.topics = r.topics ?? []
                c.people = r.people ?? []
                c.places = r.places ?? []
                c.tags = r.tags ?? []
                c.hasTranscript = r.has_transcript ?? false
                c.speech = r.speech
                let used = r.used_in?.compactMap(\.value) ?? []
                c.usedIn = used.map(\.name)
                c.usedBy = Set(used.compactMap(\.id))
                return c
            }
        }
        var out = LibraryList()
        out.clips = clips(a.clips)
        out.elsewhere = clips(a.elsewhere ?? [])
        out.sections = a.sections ?? []
        out.full = a.sections != nil
        return out
    }
}

/// A video a clip is in: its name, or an object that has one.
private struct Used: Decodable {
    let name: String, id: String?

    init(from decoder: Decoder) throws {
        if let plain = try? decoder.singleValueContainer().decode(String.self) { (name, id) = (plain, nil); return }
        let all = try decoder.singleValueContainer().decode([String: Loose<String>].self)
        guard let found = ["title", "name", "take", "id"].lazy.compactMap({ all[$0]?.value }).first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no name"))
        }
        (name, id) = (found, all["id"]?.value)
    }
}

/// Reads as nil, where a list or an object would fail as a whole.
private struct Loose<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
