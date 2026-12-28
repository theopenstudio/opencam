import Darwin
import Foundation

/// The folders the person picked. Only the paths are kept, in the app's settings. There are no defaults: without folders there are no rooms.
package enum ContentFolders {
    package static let idea = "ideasFolder", inProgress = "ideasInProgressFolder", published = "ideasPublishedFolder", skills = "skillsFolder", styles = "stylesFolder"

    package static func key(_ stage: Idea.Stage) -> String {
        switch stage {
        case .idea: return idea
        case .inProgress: return inProgress
        case .published: return published
        }
    }

    package static func folder(_ key: String, _ defaults: UserDefaults) -> URL? {
        guard let path = defaults.string(forKey: key), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// nil: no folder for new ideas, so there is nowhere to keep one.
    package static func ideas(_ defaults: UserDefaults) -> IdeaStore? {
        let all = Idea.Stage.allCases.reduce(into: [:]) { $0[$1] = folder(key($1), defaults) }
        return all[.idea] == nil ? nil : IdeaStore(folders: all)
    }
}

/// The only code that reads and writes ideas. The app and the MCP program both use it.
///
/// Programs are kept apart with a lock on the folders themselves, so no file is left in them. A change is made on the file as it is at that moment,
/// and just before the new file takes its place the old one is compared once more, for editors that know nothing about the lock.
/// A link inside the folders is never followed: each folder is opened first, with links refused, and files are only named inside it.
package struct IdeaStore: Sendable {
    package let folders: [Idea.Stage: URL]
    /// Seconds to wait for another program.
    var patience = 10.0
    /// For tests: runs when a new file is ready, just before the last look at the old one.
    var beforeReplacing: (@Sendable () -> Void)?
    /// For tests: runs just before the new idea with this number gets its name.
    var beforePlacing: (@Sendable (Int) throws -> Void)?
    /// To the macOS Trash. Says where it is now. Tests put in a folder of their own.
    package nonisolated(unsafe) static var toTrash: (URL) throws -> URL? = {
        var to: NSURL?
        try FileManager.default.trashItem(at: $0, resultingItemURL: &to)
        return to as URL?
    }

    package init(folders: [Idea.Stage: URL]) { self.folders = folders }

    // MARK: Reading

    package struct Listing: Sendable {
        /// Newest first.
        package var ideas: [Idea] = []
        /// Folders that are set but can't be opened, such as on a disk that isn't plugged in.
        package var gone: [Idea.Stage] = []
        /// Files that look like ideas and can't be read.
        package var unreadable: [URL] = []
        package init() {}
    }

    package func list() throws -> Listing {
        do { return try locked(LOCK_SH) { scan() } } catch Idea.Trouble.noLocks { return scan() }
    }

    package func get(_ id: String) throws -> Idea {
        let all = try list()
        return try pick(id, in: all)
    }

    // MARK: Writing

    /// What a new idea starts with.
    package struct New: Sendable {
        package var title: String, thought: String, script: String, source: String?, by: String?, linked: [Idea.Link: [String]], plan: Idea.Plan?

        package init(title: String, thought: String = "", script: String = "", source: String? = nil, by: String? = nil, linked: [Idea.Link: [String]] = [:], plan: Idea.Plan? = nil) {
            self.title = title
            self.thought = thought
            self.script = script
            self.source = source
            self.by = by
            self.linked = linked
            self.plan = plan
        }
    }

    /// A new file among the new ideas. It never takes the place of one.
    package func add(title: String, thought: String = "", script: String = "", source: String? = nil, by: String? = nil, linked: [Idea.Link: [String]] = [:], now: Date = Date()) throws -> Idea {
        try add([New(title: title, thought: thought, script: script, source: source, by: by, linked: linked)], now: now)[0]
    }

    /// All of them, or none. Each is written whole under a hidden name first, so a program that is quit half way leaves nothing to see.
    package func add(_ new: [New], now: Date = Date()) throws -> [Idea] {
        guard folders[.idea] != nil else { throw Idea.Trouble.noFolder(.idea) }
        let all = try new.map { n in
            let data = try Idea.make(title: n.title, thought: n.thought, script: n.script, source: n.source, addedBy: n.by, linked: n.linked, plan: n.plan, now: now)
            guard data.count <= Idea.mostBytes else { throw Idea.Trouble.tooBig }
            return (title: n.title, data: data)
        }
        return try locked(LOCK_EX) {
            let there = scan(), root = try Folder(stage: .idea, in: self)
            // As the others are kept: each in a folder of its own, or as loose files.
            let inFolders = there.ideas.filter { $0.folder != nil }.count > there.ideas.filter { $0.folder == nil }.count
            var taken = Set(folders.keys.flatMap { stage -> [String] in (try? Folder(stage: stage, in: self).names()) ?? [] }.map { $0.lowercased() })
            // The names they have now. Only what was made here is ever taken away again.
            var made: [String] = []
            func drop(_ name: String) {
                guard inFolders else { _ = unlinkat(root.fd, name, 0); return }
                if let f = try? root.inside(name) { _ = unlinkat(f.fd, "index.md", 0) }
                _ = unlinkat(root.fd, name, AT_REMOVEDIR)
            }
            do {
                for one in all {
                    let hidden = ".new-\(UUID().uuidString)" + (inFolders ? "" : ".md")
                    if inFolders {
                        let folder = try root.makeFolder(hidden)
                        made.append(hidden)
                        try folder.create("index.md", one.data, like: nil)
                        folder.sync()
                    } else {
                        try root.create(hidden, one.data, like: nil)
                        made.append(hidden)
                    }
                }
                for (i, one) in all.enumerated() {
                    let base = Self.slug(one.title)
                    guard let name = try (1...10_000).lazy.map({ $0 == 1 ? base : "\(base)-\($0)" }).first(where: { name in
                        guard !taken.contains(name), !taken.contains(name + ".md") else { return false }
                        do { try beforePlacing?(i); try root.move(made[i], to: root, as: inFolders ? name : name + ".md"); return true } catch Idea.Trouble.taken { return false }
                    }) else { throw Idea.Trouble.taken }
                    made[i] = inFolders ? name : name + ".md"
                    taken.insert(made[i])
                }
                root.sync()
                return try made.map { name in
                    guard let idea = read(stage: .idea, root, name) else { throw Idea.Trouble.disk("it can't be read back.") }
                    return idea
                }
            } catch {
                made.forEach(drop)
                root.sync()
                throw error
            }
        }
    }

    /// Makes one change. Anything else that was saved meanwhile stays. With nothing to change, it still gets its permanent id, so a job or a take can point at it.
    @discardableResult
    package func update(_ id: String, _ change: Idea.Change) throws -> Idea {
        try locked(LOCK_EX) {
            let idea = try pick(id, in: scan())
            let root = try Folder(stage: idea.stage, in: self)
            let to = try change.stage.flatMap { $0 == idea.stage ? nil : try Folder(stage: $0, in: self) }
            let entry = (idea.folder ?? idea.file).lastPathComponent
            let home = idea.folder == nil ? root : try root.inside(entry)
            if let to {
                // Found out before anything is saved.
                guard to.device == root.device else { throw Idea.Trouble.otherDisk }
                guard !(try to.names()).contains(where: { $0.lowercased() == entry.lowercased() }) else { throw Idea.Trouble.taken }
            }
            try save(idea.file.lastPathComponent, in: home, change, named: (idea.folder ?? idea.file.deletingPathExtension()).lastPathComponent)
            if let to {
                try root.move(entry, to: to, as: entry)
                to.sync()
                root.sync()
            }
            guard let new = read(stage: to == nil ? idea.stage : change.stage!, to ?? root, entry) else { throw Idea.Trouble.disk("it can't be read back.") }
            return new
        }
    }

    /// Only for the person, never for a program. An idea goes whole: its file, or its folder with everything in it. `to` is nil if the Trash doesn't say where it put it.
    package func trash(_ id: String) throws -> (from: URL, to: URL?) {
        try locked(LOCK_EX) {
            let idea = try pick(id, in: scan()), root = try Folder(stage: idea.stage, in: self)
            let from = root.url.appendingPathComponent((idea.folder ?? idea.file).lastPathComponent, isDirectory: idea.folder != nil)
            let to: URL?
            do { to = try Self.toTrash(from) } catch { throw Idea.Trouble.notTrashed(error.localizedDescription) }
            root.sync()
            return (from, to)
        }
    }

    private func save(_ name: String, in folder: Folder, _ change: Idea.Change, named title: String) throws {
        for _ in 0..<20 {
            guard let (old, source) = try folder.open(name) else { throw Idea.Trouble.none(name) }
            defer { close(source) }
            var file = MarkdownFile(old)
            try Idea.apply(change, to: &file, named: title)
            let new = file.data
            if new == old { return }
            guard new.count <= Idea.mostBytes else { throw Idea.Trouble.tooBig }
            guard faccessat(folder.fd, name, W_OK, 0) == 0 else { throw Idea.Trouble.readOnly }
            let hidden = ".\(name).\(UUID().uuidString).new"
            do {
                try folder.create(hidden, new, like: source)
                beforeReplacing?()
                // Changed by something that doesn't take the lock: start again from what is there now.
                guard let (now, again) = try folder.open(name) else { throw Idea.Trouble.none(name) }
                close(again)
                if now != old { _ = unlinkat(folder.fd, hidden, 0); continue }
                guard renameat(folder.fd, hidden, folder.fd, name) == 0 else { throw Idea.Trouble.disk(String(cString: strerror(errno))) }
            } catch {
                _ = unlinkat(folder.fd, hidden, 0)
                throw error
            }
            folder.sync()
            return
        }
        throw Idea.Trouble.busy
    }

    // MARK: Finding

    private func pick(_ id: String, in all: Listing) throws -> Idea {
        let found = all.ideas.filter { $0.permanentID == id || $0.place == id }
        if found.count > 1 { throw Idea.Trouble.double(id) }
        if let one = found.first { return one }
        if let gone = all.gone.first { throw Idea.Trouble.folderGone(gone) }
        throw Idea.Trouble.none(id)
    }

    private static let notIdeas: Set<String> = ["readme.md", "index.md", "agents.md", "claude.md", "context.md"]

    private func scan() -> Listing {
        var out = Listing()
        for stage in Idea.Stage.allCases where folders[stage] != nil {
            guard let root = try? Folder(stage: stage, in: self), let names = try? root.names() else { out.gone.append(stage); continue }
            for name in names where !name.hasPrefix(".") {
                if let idea = read(stage: stage, root, name, failed: { out.unreadable.append($0) }) { out.ideas.append(idea) }
            }
        }
        let ids = Dictionary(grouping: out.ideas.compactMap(\.permanentID)) { $0 }
        for i in out.ideas.indices where (out.ideas[i].permanentID.flatMap { ids[$0]?.count } ?? 1) > 1 { out.ideas[i].isDouble = true }
        out.ideas.sort { $0.added != $1.added ? $0.added > $1.added : $0.title < $1.title }
        return out
    }

    /// nil: it isn't an idea.
    private func read(stage: Idea.Stage, _ root: Folder, _ entry: String, failed: ((URL) -> Void)? = nil) -> Idea? {
        let url = root.url.appendingPathComponent(entry)
        var isFolder = false, folder = root, name = entry, files: [String] = []
        switch root.kind(entry) {
        case S_IFDIR:
            guard let f = try? root.inside(entry), f.kind("index.md") == S_IFREG else { return nil }
            (isFolder, folder, name) = (true, f, "index.md")
            files = f.files()
        case S_IFREG:
            guard entry.lowercased().hasSuffix(".md"), !Self.notIdeas.contains(entry.lowercased()) else { return nil }
        default: return nil  // a link, or something stranger
        }
        let file = isFolder ? url.appendingPathComponent(name) : url
        guard let (data, fd) = (try? folder.open(name)) ?? nil else { failed?(file); return nil }
        defer { close(fd) }
        var s = stat()
        fstat(fd, &s)
        let f = MarkdownFile(data), type = f.string("type")?.lowercased()
        // A folder is an idea unless its file says it's a list of other things. A loose file that says what it is has to say idea.
        guard isFolder ? !["index", "reference"].contains(type) : type == nil || type == "idea" else { return nil }
        func date(_ t: timespec) -> Date { Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_nsec) / 1e9) }
        return Idea.read(f, stage: stage, file: file, folder: isFolder ? url : nil, born: date(s.st_birthtimespec), changed: date(s.st_mtimespec), files: files)
    }

    /// A file name from a title.
    static func slug(_ title: String) -> String {
        let plain = title.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
        var out = "", gap = false
        for c in plain {
            if c.isLetter || c.isNumber { if gap, !out.isEmpty { out += "-" }; out.append(c); gap = false } else { gap = true }
            if out.utf8.count >= 60 { break }
        }
        if out.isEmpty { return "idea" }
        return notIdeas.contains(out + ".md") ? out + "-idea" : out
    }

    // MARK: Keeping programs apart

    private func locked<T>(_ kind: Int32, _ body: () throws -> T) throws -> T {
        // Always in the same order, so two can never wait for each other.
        var held: [Folder] = []
        for stage in folders.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            if let f = try? Folder(stage: stage, in: self), !held.contains(where: { $0.device == f.device && $0.inode == f.inode }) { held.append(f) }
        }
        held.sort { ($0.device, $0.inode) < ($1.device, $1.inode) }
        let until = Date().addingTimeInterval(patience)
        for f in held {
            while flock(f.fd, kind | LOCK_NB) != 0 {
                guard errno == EWOULDBLOCK || errno == EINTR else { throw Idea.Trouble.noLocks }
                guard Date() < until else { throw Idea.Trouble.busy }
                usleep(10_000)
            }
        }
        defer { for f in held { flock(f.fd, LOCK_UN) } }
        return try body()
    }
}

/// An open folder. Files are named inside it, so nothing outside can be reached, not even if someone swaps a folder for a link meanwhile.
final class Folder {
    let fd: Int32, url: URL, device: dev_t, inode: ino_t

    private init(fd: Int32, url: URL) {
        self.fd = fd
        self.url = url
        var s = stat()
        fstat(fd, &s)
        (device, inode) = (s.st_dev, s.st_ino)
    }

    deinit { close(fd) }

    convenience init(stage: Idea.Stage, in store: IdeaStore) throws {
        guard let url = store.folders[stage] else { throw Idea.Trouble.noFolder(stage) }
        do { try self.init(opening: url) } catch { throw Idea.Trouble.folderGone(stage) }
    }

    /// The folder the person picked may be a link itself. Nothing in it may.
    convenience init(opening url: URL) throws {
        guard let real = realpath(url.path, nil) else { throw Self.failure() }
        defer { free(real) }
        let fd = Darwin.open(real, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw Self.failure() }
        self.init(fd: fd, url: URL(fileURLWithPath: String(cString: real), isDirectory: true))
    }

    private static func failure() -> Idea.Trouble { .disk(String(cString: strerror(errno))) }

    func inside(_ name: String) throws -> Folder {
        let f = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard f >= 0 else { throw Self.failure() }
        return Folder(fd: f, url: url.appendingPathComponent(name, isDirectory: true))
    }

    func makeFolder(_ name: String) throws -> Folder {
        guard mkdirat(fd, name, 0o755) == 0 else { throw Self.failure() }
        return try inside(name)
    }

    /// S_IFREG, S_IFDIR, S_IFLNK. 0: nothing there.
    func kind(_ name: String) -> mode_t {
        var s = stat()
        return fstatat(fd, name, &s, AT_SYMLINK_NOFOLLOW) == 0 ? s.st_mode & S_IFMT : 0
    }

    func names() throws -> [String] {
        // A descriptor of its own: reading a folder moves its place.
        let copy = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard copy >= 0, let dir = fdopendir(copy) else { throw Self.failure() }
        defer { closedir(dir) }
        var out: [String] = []
        while let e = readdir(dir) {
            let name = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) } }
            if name != ".", name != ".." { out.append(name) }
        }
        return out.sorted()
    }

    /// What else is in an idea's folder, up to two folders down.
    func files(_ depth: Int = 2) -> [String] {
        var out: [String] = []
        for name in (try? names()) ?? [] where !name.hasPrefix(".") && name != "index.md" && out.count < 200 {
            switch kind(name) {
            case S_IFREG: out.append(name)
            case S_IFDIR where depth > 0: out += ((try? inside(name).files(depth - 1)) ?? []).map { "\(name)/\($0)" }
            default: break
            }
        }
        return Array(out.prefix(200))
    }

    /// nil: nothing there. The caller closes it.
    func open(_ name: String) throws -> (Data, Int32)? {
        let f = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if f < 0 { if errno == ENOENT { return nil }; throw Self.failure() }
        var s = stat()
        guard fstat(f, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { close(f); throw Idea.Trouble.readOnly }
        guard s.st_size <= Idea.mostBytes else { close(f); throw Idea.Trouble.tooBig }
        do { return (try FileHandle(fileDescriptor: f, closeOnDealloc: false).readToEnd() ?? Data(), f) } catch { close(f); throw error }
    }

    /// A new file, forced onto the disk. `like`: it gets that one's rights, tags and date made.
    func create(_ name: String, _ data: Data, like: Int32?) throws {
        let f = openat(fd, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard f >= 0 else { throw Self.failure() }
        do {
            let file = FileHandle(fileDescriptor: f, closeOnDealloc: false)
            try file.write(contentsOf: data)
            if let like {
                guard fcopyfile(like, f, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR)) == 0 else { throw Self.failure() }
                var s = stat()
                fstat(like, &s)
                guard fchmod(f, s.st_mode & 0o7777) == 0 else { throw Self.failure() }
                var list = attrlist(bitmapcount: UInt16(ATTR_BIT_MAP_COUNT), reserved: 0, commonattr: attrgroup_t(ATTR_CMN_CRTIME), volattr: 0, dirattr: 0, fileattr: 0, forkattr: 0)
                _ = fsetattrlist(f, &list, &s.st_birthtimespec, MemoryLayout<timespec>.size, 0)
            }
            if fcntl(f, F_FULLFSYNC) != 0, fsync(f) != 0 { throw Self.failure() }
        } catch {
            close(f)
            _ = unlinkat(fd, name, 0)
            throw error
        }
        close(f)
    }

    /// In one step, and never onto something.
    func move(_ name: String, to: Folder, as new: String) throws {
        guard renameatx_np(fd, name, to.fd, new, UInt32(RENAME_EXCL)) == 0 else {
            switch errno {
            case EEXIST, ENOTEMPTY: throw Idea.Trouble.taken
            case EXDEV: throw Idea.Trouble.otherDisk
            default: throw Self.failure()
            }
        }
    }

    func sync() { _ = fsync(fd) }
}
