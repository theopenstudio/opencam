import Document
import Foundation

/// Reads and writes jobs. The folders are the truth: there is no list anywhere to lose, it's made by looking.
package struct JobStore {
    /// The recordings folder, with the projects in it.
    package let root: URL
    package init(root: URL) { self.root = root }

    package static let file = "job.json", log = "log.jsonl", raw = "raw.jsonl", summary = "summary.md"
    /// Only the app writes these. `results` has the rounds of a job without a take, `.app` what it starts Claude Code with.
    package static let kept = [file, file + ".journal", log, raw, summary, "results", ".app", "assets/live-revisions"]

    /// A job and where it is.
    package struct Found: Equatable, Identifiable {
        package var job: Job
        package let folder: URL
        package var id: String { job.id }
        package init(job: Job, folder: URL) {
            self.job = job
            self.folder = folder
        }
        package var project: URL { folder.deletingLastPathComponent().deletingLastPathComponent() }
        package var log: URL { folder.appendingPathComponent(job.activity == nil ? JobStore.log : "run.json") }
        package var raw: URL { folder.appendingPathComponent(JobStore.raw) }
        package var summary: URL { folder.appendingPathComponent(JobStore.summary) }
        package func place(of r: Job.Result) -> URL { r.path.hasPrefix("/") ? URL(fileURLWithPath: r.path) : project.appendingPathComponent(r.path) }
    }

    package static func folder(in project: URL) -> URL { project.appendingPathComponent("jobs", isDirectory: true) }

    /// Where a take's jobs go: its project, or Unsorted's for an older take in an ordinary folder.
    package func project(of movie: URL) -> URL { Package.of(movie) ?? Package.url("Inbox", in: root) }

    /// Newest first. Ones that can't be read are left alone, and left out.
    package func all() -> [Found] {
        let fm = FileManager.default
        func inside(_ url: URL) -> [URL] { (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? [] }
        return inside(root).filter { $0.pathExtension == Package.ext }.flatMap { inside(Self.folder(in: $0)) }
            .compactMap { Self.read($0) }.sorted { ($0.job.created, $0.id) > ($1.job.created, $1.id) }
    }

    /// nil: there is no such job.
    package func find(_ id: String) -> Found? {
        guard Job.isID(id) else { return nil }
        let fm = FileManager.default
        for project in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] where project.pathExtension == Package.ext {
            if let found = Self.read(Self.folder(in: project).appendingPathComponent(id)) { return found }
        }
        return nil
    }

    package static func read(_ folder: URL) -> Found? {
        let url = folder.appendingPathComponent(file), fm = FileManager.default
        // A link there isn't ours.
        for u in [folder, url] where (try? fm.attributesOfItem(atPath: u.path))?[.type] as? FileAttributeType == .typeSymbolicLink { return nil }
        guard let data = try? SafeFile.read(url, works: { (try? JobLog.decoder().decode(Job.self, from: $0)) != nil }),
              let job = try? JobLog.decoder().decode(Job.self, from: data), job.schema == Job.schemaName, job.id == folder.lastPathComponent, Job.isID(job.id) else { return nil }
        return .init(job: job, folder: folder)
    }

    private static func write(_ job: Job, in folder: URL) throws {
        let e = JobLog.encoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var job = job
        job.sentence = Secrets.strip(job.sentence)
        if let request = job.overlays?.liveRequest { job.overlays?.liveRequest = Secrets.strip(request) }
        job.doing = job.doing.map(Secrets.strip)
        if let q = job.question { job.question?.text = Secrets.strip(q.text) }
        job.changes = job.changes.map { var c = $0; c.text = Secrets.strip(c.text); return c }
        job.clips = job.clips?.map { var c = $0; c.prompt = Secrets.strip(c.prompt); return c }
        job.shown = job.shown?.map { var s = $0; s.note = s.note.map(Secrets.strip); return s }
        job.next = job.next.map { .init($0.kind, $0.text.map(Secrets.strip)) }
        try SafeFile.write(e.encode(job), to: folder.appendingPathComponent(file))
    }

    package func make(_ job: Job, in project: URL) throws -> Found {
        guard project.pathExtension == Package.ext, project.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path else { throw JobTrouble("Pick a project first.") }
        let fm = FileManager.default, folder = Self.folder(in: project).appendingPathComponent(job.id, isDirectory: true)
        if !fm.fileExists(atPath: project.path) { try Package.create(project) }
        try fm.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Not if there is one: every job has its own.
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        // They are there from the start, so nothing else can take their names.
        for name in [Self.log, Self.raw, Self.summary] { fm.createFile(atPath: folder.appendingPathComponent(name).path, contents: nil) }
        try fm.createDirectory(at: folder.appendingPathComponent("assets"), withIntermediateDirectories: true)
        try Self.write(job, in: folder)
        return .init(job: job, folder: folder)
    }

    /// The only way to change one: read, change, replace, with nobody else in between, also not another program.
    @discardableResult package static func change(_ folder: URL, _ body: (inout Job) throws -> Void) throws -> Found {
        let lock = open(folder.path, O_RDONLY | O_CLOEXEC)
        guard lock >= 0 else { throw JobTrouble("The job's folder isn't there.") }
        defer { close(lock) }
        flock(lock, LOCK_EX)
        guard var found = read(folder) else { throw JobTrouble("The job can't be read, so it wasn't changed.") }
        let was = found.job
        try body(&found.job)
        if found.job != was { try write(found.job, in: folder) }
        return found
    }

    /// To the Trash. Only when the person clicks, and never one that's working.
    @discardableResult package static func trash(_ found: Found) throws -> URL? {
        guard let now = read(found.folder), now.job.state != .working else { throw JobTrouble("Stop the job first.") }
        var to: NSURL?
        try FileManager.default.trashItem(at: found.folder, resultingItemURL: &to)
        return to as URL?
    }

    // MARK: When things were moved

    private func projects() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { $0.pathExtension == Package.ext }
    }

    /// Where a round is now. A take moves to another project with its exports, and a project can be renamed.
    package func place(of r: Job.Result, in found: Found) -> URL {
        let url = found.place(of: r), fm = FileManager.default
        guard !fm.fileExists(atPath: url.path), !r.path.hasPrefix("jobs/") else { return url }
        return projects().map { $0.appendingPathComponent("exports").appendingPathComponent(url.lastPathComponent) }.first { fm.fileExists(atPath: $0.path) } ?? url
    }

    /// The same take where it is now. Its file keeps its name.
    package func now(_ i: Job.Input) -> Job.Input {
        let fm = FileManager.default, name = i.url.lastPathComponent
        guard i.kind == .take, !fm.fileExists(atPath: i.path),
              let project = projects().first(where: { fm.fileExists(atPath: $0.appendingPathComponent("media/" + name).path) }) else { return i }
        var out = i, called = project.deletingPathExtension().lastPathComponent
        if called == "Inbox" { called = "Unsorted" }
        out.path = project.appendingPathComponent("media/" + name).path
        out.id = called + "/" + i.url.deletingPathExtension().lastPathComponent
        return out
    }

    // MARK: Files

    package struct File: Equatable, Identifiable {
        package let url: URL
        /// From the job's folder.
        package let path: String
        package let bytes: Int64
        package let made: Date
        /// Where it came from, if the log says.
        package var from: String?
        package var id: String { path }
    }

    /// Everything in the job's folder, without Claude Code's own. Links are left out: they could point anywhere.
    package static func files(_ folder: URL, steps: [JobStep] = []) -> [File] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) else { return [] }
        var from: [String: String] = [:]
        for s in steps { for f in s.files ?? [] { from[f] = s.from ?? s.title } }
        let start = folder.standardizedFileURL.path + "/"
        var out: [File] = []
        for case let url as URL in walk {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            let whole = url.standardizedFileURL.path
            guard whole.hasPrefix(start), case let path = String(whole.dropFirst(start.count)), !kept.contains(path) || (path != file && (v.fileSize ?? 0) > 0) else { continue }
            out.append(.init(url: url, path: path, bytes: Int64(v.fileSize ?? 0), made: v.contentModificationDate ?? .distantPast, from: from[path]))
        }
        return out.sorted { ($0.made, $0.path) < ($1.made, $1.path) }
    }

    /// Bytes on the disk, Claude Code's own files too.
    package static func size(_ folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var all: Int64 = 0
        for case let url as URL in walk { all += Int64((try? url.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0) }
        return all
    }

    // MARK: The result

    /// Moves what is in the job's `result` folder to the take's exports, as one new folder named like every other: `<take>_<kind>_vN`. Nothing there is replaced.
    /// Only after the job's processes are gone, so nothing can be swapped meanwhile. nil: there is nothing.
    package static func publish(_ found: Found, kind: String, title: String?) throws -> Job.Result? {
        guard found.job.overlays?.liveRequest == nil else { return nil }
        let fm = FileManager.default, from = found.folder.appendingPathComponent("result"), note = found.job.changes.last?.text
        func type(_ u: URL) -> FileAttributeType? { (try? fm.attributesOfItem(atPath: u.path))?[.type] as? FileAttributeType }
        guard let there = type(from) else { return nil }
        guard there == .typeDirectory, let walk = fm.enumerator(atPath: from.path) else { throw JobTrouble("The job's result isn't a folder, so it was left where it is.") }
        var any = false
        for case let path as String in walk {
            guard let t = type(from.appendingPathComponent(path)), t == .typeRegular || t == .typeDirectory else { throw JobTrouble("The job's result has a link in it, so it was left where it is.") }
            any = any || t == .typeRegular
        }
        guard any else { return nil }
        let version = (found.job.results.map(\.version).max() ?? 0) + 1
        guard let movie = found.job.inputs.first(where: { $0.kind == .take })?.url else {
            // Not made from a take, so it stays with the job.
            let to = found.folder.appendingPathComponent("results/v\(version)")
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: from, to: to)
            return .init(version: version, path: "jobs/\(found.id)/results/v\(version)", note: note)
        }
        let take = movie.deletingPathExtension().lastPathComponent, exports = Exports.folder(of: movie)
        var word = kind.lowercased().map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" }.reduce(into: "") { $0.append($1) }.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if word.isEmpty || ["edit", "raw", "for-claude"].contains(word) { word = "claude" }
        word = String(word.prefix(40))
        let name = (title ?? "").map { "/:\\\n\r\t".contains($0) ? " " : $0 }.reduce(into: "") { $0.append($1) }.trimmingCharacters(in: .whitespaces).prefix(80)
        try fm.createDirectory(at: exports, withIntermediateDirectories: true)
        var n = (Exports.list(take: take, in: exports).filter { $0.kind == word }.map(\.version).max() ?? 0) + 1
        while true {
            let to = exports.appendingPathComponent("\(take)_\(word)_v\(n)" + (name.isEmpty ? "" : " - \(name)"), isDirectory: true)
            // Fails if something is there, and then the next number is tried.
            if renamex_np(from.path, to.path, UInt32(RENAME_EXCL)) != 0 {
                if errno == EEXIST { n += 1; continue }
                guard !fm.fileExists(atPath: to.path) else { n += 1; continue }
                try fm.moveItem(at: from, to: to)
            }
            let home = found.project.standardizedFileURL.path + "/", whole = to.standardizedFileURL.path
            return .init(version: version, path: whole.hasPrefix(home) ? String(whole.dropFirst(home.count)) : whole, note: note)
        }
    }
}

extension JobStore {
    package static func exports(of movie: URL) -> URL { Exports.folder(of: movie) }
}
