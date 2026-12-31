import Foundation
import Darwin

/// Directories stay pinned while walking both trees. No path below a selected
/// folder is opened through a link, even if it changes during the copy.
enum LibraryBackup {
    struct Problem: LocalizedError {
        let message: String
        init(_ text: String) { message = text }
        var errorDescription: String? { message }
    }

    struct Target: Codable, Equatable, Sendable {
        let folder: URL
        let volume: String?
        let inode: UInt64

        init(_ url: URL) throws {
            folder = url
            let directory = try Directory(url)
            volume = try url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            inode = try directory.info(".").st_ino
        }
    }

    struct Result: Sendable {
        let folder: URL
        let files: Int
        let bytes: Int64
    }

    private static func failure(_ name: String) -> Problem {
        Problem("\(name): \(String(cString: strerror(errno)))")
    }

    private final class Directory {
        let fd: Int32
        init(_ url: URL) throws {
            fd = Darwin.open(url.path, O_DIRECTORY | O_NOFOLLOW_ANY | O_RDONLY | O_CLOEXEC)
            guard fd >= 0 else { throw failure(url.path) }
        }

        init(_ parent: Directory, _ name: String, create: Bool = false) throws {
            if create, mkdirat(parent.fd, name, 0o700) != 0 { throw failure(name) }
            fd = openat(parent.fd, name, O_DIRECTORY | O_NOFOLLOW | O_RDONLY | O_CLOEXEC)
            guard fd >= 0 else { throw failure(name) }
        }

        deinit { close(fd) }

        func info(_ name: String) throws -> stat {
            var item = stat()
            guard fstatat(fd, name, &item, AT_SYMLINK_NOFOLLOW) == 0 else { throw failure(name) }
            return item
        }

        func names(cancellable: Bool = true) throws -> [String] {
            let copy = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard copy >= 0 else { throw failure("Open folder") }
            guard let dir = fdopendir(copy) else { close(copy); throw failure("Read folder") }
            defer { closedir(dir) }
            var names: [String] = []
            while true {
                if cancellable { try Task.checkCancellation() }
                errno = 0
                guard let entry = readdir(dir) else {
                    if errno != 0 { throw failure("Read folder") }
                    return names.sorted()
                }
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafePointer(to: &entry.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: length + 1) { String(validatingCString: $0) }
                }
                guard let name else { throw Problem("A file name could not be read.") }
                if name != "." && name != ".." { names.append(name) }
            }
        }

        func contains(_ other: Directory) throws -> Bool {
            let root = try info(".")
            var cursor = other
            while true {
                let here = try cursor.info(".")
                if here.st_dev == root.st_dev && here.st_ino == root.st_ino { return true }
                let parent = try cursor.info("..")
                if here.st_dev == parent.st_dev && here.st_ino == parent.st_ino { return false }
                cursor = try Directory(cursor, "..")
            }
        }

        func file(_ name: String, create: Bool) throws -> FileHandle {
            let flags = create ? O_WRONLY | O_CREAT | O_EXCL : O_RDONLY
            let f = openat(fd, name, flags | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
            guard f >= 0 else { throw failure(name) }
            var s = stat()
            guard fstat(f, &s) == 0, s.st_mode & S_IFMT == S_IFREG else {
                close(f)
                throw Problem("Not a regular file: \(name)")
            }
            return FileHandle(fileDescriptor: f, closeOnDealloc: true)
        }
    }

    private struct Stamp: Equatable {
        let device: Int32, inode: UInt64, size: Int64, seconds: Int, nanos: Int
        func matches(_ s: stat) -> Bool { device == s.st_dev && inode == s.st_ino }
        init(_ s: stat) {
            device = s.st_dev
            inode = s.st_ino
            size = s.st_size
            seconds = s.st_ctimespec.tv_sec
            nanos = s.st_ctimespec.tv_nsec
        }
    }

    static func run(source: URL, target: Target, progress: (String) -> Void = { _ in }) throws -> Result {
        try Task.checkCancellation()
        let root = try Directory(source), parent = try Directory(target.folder)
        guard try Target(target.folder) == target, try parent.info(".").st_ino == target.inode else {
            throw Problem("The destination changed. Choose the folder again.")
        }
        guard try !root.contains(parent) else { throw Problem("Choose a folder outside your recordings.") }
        let base = "OpenCam Backups"
        if mkdirat(parent.fd, base, 0o700) != 0 && errno != EEXIST { throw failure(base) }
        let backups = try Directory(parent, base)
        guard try !backups.contains(root), try !root.contains(backups) else {
            throw Problem("Keep recordings and backups in separate folders.")
        }
        let id = UUID().uuidString
        let stage = ".incomplete-\(id)"
        let snapshot = try Directory(backups, stage, create: true)
        // Remove only entries created by this run. An unplugged disk or an
        // unexpected replacement can leave a hidden, clearly incomplete folder.
        var created = [String: Stamp]()
        var published = false
        func discard(_ directory: Directory, _ path: String) {
            for item in (try? directory.names(cancellable: false)) ?? [] {
                let key = path + "/" + item
                guard let info = try? directory.info(item), created[key]?.matches(info) == true else { continue }
                if info.st_mode & S_IFMT == S_IFDIR {
                    if let child = try? Directory(directory, item) { discard(child, key) }
                    unlinkat(directory.fd, item, AT_REMOVEDIR)
                } else { unlinkat(directory.fd, item, 0) }
            }
        }
        let original = Stamp(try snapshot.info("."))
        defer {
            if !published, let info = try? backups.info(stage), original.matches(info) {
                discard(snapshot, "")
                unlinkat(backups.fd, stage, AT_REMOVEDIR)
            }
        }
        let name = "Library " + ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-") + " " + id
        var files = 0, bytes: Int64 = 0
        var stamps = [String: Stamp]()
        let changed = Problem("Files changed during backup. Try again when saving has finished.")
        let device = try root.info(".").st_dev

        func walk(_ from: Directory, _ to: Directory, _ path: String, verify: Bool) throws {
            let start = Stamp(try from.info("."))
            if verify && stamps[path] != start { throw changed }
            stamps[path] = start
            let names = try from.names()
            if verify, try to.names() != names { throw changed }
            for item in names {
                try Task.checkCancellation()
                let key = path + "/" + item
                let info = try from.info(item)
                guard info.st_dev == device else { throw Problem("Nested volume: \(key)") }
                switch info.st_mode & S_IFMT {
                case S_IFDIR:
                    let child = try Directory(to, item, create: !verify)
                    if !verify { created[key] = Stamp(try child.info(".")) }
                    try walk(Directory(from, item), child, key, verify: verify)
                case S_IFREG:
                    let stamp = Stamp(info)
                    if verify && stamps[key] != stamp { throw changed }
                    stamps[key] = stamp
                    let input = try from.file(item, create: false)
                    let output = try to.file(item, create: !verify)
                    if !verify {
                        var saved = stat()
                        guard fstat(output.fileDescriptor, &saved) == 0 else { throw failure(item) }
                        created[key] = Stamp(saved)
                    }
                    var count: Int64 = 0
                    while let data = try input.read(upToCount: 1024 * 1024), !data.isEmpty {
                        try Task.checkCancellation()
                        if verify {
                            guard try output.read(upToCount: data.count) == data else { throw Problem("Verification failed: \(key)") }
                        } else {
                            try output.write(contentsOf: data)
                        }
                        count += Int64(data.count)
                    }
                    guard count == stamp.size, try Stamp(from.info(item)) == stamp else { throw changed }
                    if verify {
                        guard try output.read(upToCount: 1)?.isEmpty != false else { throw changed }
                    } else {
                        try output.synchronize()
                        files += 1
                        bytes += count
                    }
                    try output.close()
                    try input.close()
                default: throw Problem("Link or unsupported file: \(key)")
                }
            }
            guard try Stamp(from.info(".")) == start else { throw changed }
        }

        progress("Copying")
        try walk(root, snapshot, "", verify: false)
        progress("Verifying \(files) files")
        try walk(root, snapshot, "", verify: true)
        // A large movie can take minutes to verify. Recheck files visited
        // earlier, including in-place writes which do not change parent dates.
        func recheck(_ folder: Directory, _ path: String) throws {
            guard try Stamp(folder.info(".")) == stamps[path] else { throw changed }
            for item in try folder.names() {
                let key = path + "/" + item, info = try folder.info(item)
                guard stamps[key] == Stamp(info) else { throw changed }
                if info.st_mode & S_IFMT == S_IFDIR { try recheck(Directory(folder, item), key) }
            }
        }
        try recheck(root, "")
        try Task.checkCancellation()
        guard try Stamp(Directory(source).info(".")) == stamps[""],
              try Target(target.folder) == target,
              try Stamp(backups.info(stage)) == Stamp(snapshot.info(".")) else { throw changed }
        try Task.checkCancellation()
        guard renameatx_np(backups.fd, stage, backups.fd, name, UInt32(RENAME_EXCL)) == 0 else { throw failure(name) }
        published = true
        return Result(folder: target.folder.appendingPathComponent(base).appendingPathComponent(name), files: files, bytes: bytes)
    }
}
