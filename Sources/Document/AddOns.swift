import CryptoKit
import Foundation

/// Adds, removes and finds add-ons on this Mac. What they are is in `AddOn`.
///
/// Everything goes into a folder of its own first, is checked there against the list, and is then moved into place in one step.
/// So an add-on is there whole or not at all, however adding it ends.
package enum AddOns {
    /// Why it was not added or removed, in words for the person.
    package struct Trouble: LocalizedError, Equatable {
        package let errorDescription: String?
        package init(_ text: String) { errorDescription = text }
    }

    /// OpenCam's own folder. In a test run, a temporary one of the run's own.
    package nonisolated(unsafe) static var root: URL = {
        guard NSClassFromString("XCTestCase") != nil else {
            return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Free the Cam")
        }
        atexit { try? FileManager.default.removeItem(at: AddOns.testRoot) }
        return testRoot
    }()
    private static let testRoot = FileManager.default.temporaryDirectory.appendingPathComponent("RecorderTests-AddOns-\(ProcessInfo.processInfo.processIdentifier)")

    package static func home(_ addOn: AddOn) -> URL { root.appendingPathComponent(addOn.folder) }

    /// All its files are there.
    package static func isHere(_ addOn: AddOn) -> Bool {
        !addOn.files.isEmpty && addOn.files.allSatisfy { f in
            let path = home(addOn).appendingPathComponent(f.path).path
            return f.runs == nil ? FileManager.default.fileExists(atPath: path) : FileManager.default.isExecutableFile(atPath: path)
        }
    }

    /// One of its programs, if the add-on is here.
    package static func program(_ path: String, of addOn: AddOn) -> URL? { isHere(addOn) ? home(addOn).appendingPathComponent(path) : nil }

    /// The space it takes on the disk.
    package static func space(_ addOn: AddOn) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]
        let all = FileManager.default.enumerator(at: home(addOn), includingPropertiesForKeys: Array(keys))
        return (all?.compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: keys).totalFileAllocatedSize } } ?? []).reduce(0) { $0 + Int64($1) }
    }

    // MARK: In use

    private static let lock = NSLock()
    private nonisolated(unsafe) static var users: [AddOn.ID: Int] = [:]

    /// Call before working with it, and what it returns when done. Until then it can't be removed.
    package static func use(_ id: AddOn.ID) -> () -> Void {
        lock.withLock { users[id, default: 0] += 1 }
        return { lock.withLock { users[id, default: 1] -= 1 } }
    }

    package static func inUse(_ id: AddOn.ID) -> Bool { lock.withLock { users[id, default: 0] > 0 } }

    // MARK: Adding

    /// Gets the files of an add-on into a folder. Tells how far it is, from 0 to 1.
    package typealias Fetch = @Sendable (AddOn, URL, @escaping @Sendable (Double) -> Void) async throws -> Void

    /// For tests: the space left on the disk.
    package nonisolated(unsafe) static var freeForTests: Int64?

    package static func add(_ addOn: AddOn, fetch: Fetch = download, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        if let why = addOn.cantWork { throw Trouble(why) }
        do {
            try await inWorkFolder { work in
                let free = try freeForTests ?? work.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? .max
                guard free > addOn.bytes else { throw POSIXError(.ENOSPC) }
                try await fetch(addOn, work, progress)
                try Task.checkCancellation()
                for file in addOn.files {
                    guard let sums = try? sums(of: work.appendingPathComponent(file.path)), sums.whole == file.sha256 else {
                        throw Trouble("What was downloaded is not the \(addOn.name) OpenCam expects, so it was thrown away. Nothing was added. Try again later.")
                    }
                }
                try finish(addOn, work)
            }
        } catch {
            throw plain(error, addOn)
        }
    }

    /// Marks its programs as programs, sees that they run, and moves it all into place.
    private static func finish(_ addOn: AddOn, _ work: URL) throws {
        for file in addOn.files {
            guard let ask = file.runs else { continue }
            let url = work.appendingPathComponent(file.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            guard runs(url, ask) else { throw Trouble("macOS didn't let \(addOn.name) run on this Mac, so it was not added.") }
        }
        try Task.checkCancellation()
        try place(work, at: home(addOn))
    }

    private static func place(_ new: URL, at home: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        // What an older download left half made there goes with the work folder.
        let old = new.deletingLastPathComponent().appendingPathComponent("before")
        let had = (try? fm.moveItem(at: home, to: old)) != nil
        do { try fm.moveItem(at: new, to: home) } catch {
            if had { try? fm.moveItem(at: old, to: home) }
            throw error
        }
    }

    /// macOS decides here whether a program may run. Nothing is done to change its mind.
    private static func runs(_ program: URL, _ ask: [String]) -> Bool {
        let process = Process(), done = DispatchSemaphore(value: 0)
        process.executableURL = program
        process.arguments = ask
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in done.signal() }
        guard (try? process.run()) != nil else { return false }
        // macOS looks a new program over the first time it runs.
        guard done.wait(timeout: .now() + 60) == .success else {
            kill(process.processIdentifier, SIGKILL)
            return false
        }
        return process.terminationReason == .exit && process.terminationStatus == 0
    }

    /// The checksum of a file, and of a program without its signature.
    package static func sums(of url: URL) throws -> (whole: String, code: String?) {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        return (hex(SHA256.hash(data: data)), code(data))
    }

    private static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    /// Signing a program again changes its signature, at the end, and the three numbers in its header that say how long that is.
    /// With those numbers as 0 and the signature left out, it is the same program or it is not. nil: not a signed program for one chip.
    private static func code(_ data: Data) -> String? {
        func number<T: FixedWidthInteger>(_ at: Int, _: T.Type) -> Int? {
            guard at >= 0, at + MemoryLayout<T>.size <= data.count else { return nil }
            return data.withUnsafeBytes { Int(truncatingIfNeeded: T(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: T.self))) }
        }
        guard number(0, UInt32.self) == 0xfeed_facf, let commands = number(16, UInt32.self), let length = number(20, UInt32.self), 32 + length <= data.count else { return nil }
        var head = Data(data.prefix(32 + length)), at = 32, end: Int?
        for _ in 0..<commands {
            guard let kind = number(at, UInt32.self), let size = number(at + 4, UInt32.self), size >= 8, at + size <= head.count else { return nil }
            if kind == 0x1d, size >= 16 {  // LC_CODE_SIGNATURE
                end = number(at + 8, UInt32.self)
                head.replaceSubrange(at + 12..<at + 16, with: Data(count: 4))
            } else if kind == 0x19, size >= 72, data[at + 8..<at + 18] == Data("__LINKEDIT".utf8) {
                head.replaceSubrange(at + 32..<at + 40, with: Data(count: 8))
                head.replaceSubrange(at + 48..<at + 56, with: Data(count: 8))
            }
            at += size
        }
        guard let end, end >= head.count, end <= data.count else { return nil }
        var hash = SHA256()
        hash.update(data: head)
        hash.update(data: data[head.count..<end])
        return hex(hash.finalize())
    }

    private static func plain(_ error: Error, _ addOn: AddOn) -> Error {
        if error is Trouble || error is CancellationError || (error as? URLError)?.code == .cancelled { return error }
        var all: [NSError] = [error as NSError]
        while let next = all.last?.userInfo[NSUnderlyingErrorKey] as? NSError, all.count < 9 { all.append(next) }
        func has(_ domain: String, _ codes: [Int]) -> Bool { all.contains { $0.domain == domain && codes.contains($0.code) } }
        if has(NSPOSIXErrorDomain, [Int(ENOSPC), Int(EDQUOT)]) || has(NSCocoaErrorDomain, [CocoaError.fileWriteOutOfSpace.rawValue]) {
            return Trouble("There isn't enough space on this Mac. \(addOn.name) needs \(addOn.size). Nothing was added.")
        }
        if has(NSURLErrorDomain, [NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut]) {
            return Trouble("OpenCam couldn't reach the internet, or lost it. Nothing was added. Try again when you're online.")
        }
        return Trouble("\(addOn.name) could not be added: \(error.localizedDescription)")
    }

    // MARK: Removing

    /// Only the add-on's own folder. It can be downloaded again, so it doesn't go to the Trash.
    package static func remove(_ addOn: AddOn) throws {
        let fm = FileManager.default, away = try workFolder().appendingPathComponent("removed")
        defer { try? fm.removeItem(at: away.deletingLastPathComponent()) }
        try lock.withLock {
            guard users[addOn.id, default: 0] == 0 else { throw Trouble("\(addOn.name) is in use right now. Remove it when that's done.") }
            guard fm.fileExists(atPath: home(addOn).path) else { return }
            try fm.moveItem(at: home(addOn), to: away)
        }
    }

    // MARK: Work folders

    private static let mark = ".working-"
    private static var workRoot: URL { root.appendingPathComponent("Add-ons") }

    /// Its name has this app's number, so another copy of OpenCam that opens leaves it alone.
    private static func workFolder() throws -> URL {
        let url = workRoot.appendingPathComponent("\(mark)\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func inWorkFolder(_ body: (URL) async throws -> Void) async throws {
        let work = try workFolder(), new = work.appendingPathComponent("new")
        defer { try? FileManager.default.removeItem(at: work) }
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try await body(new)
    }

    /// Removes what an add-on that was being added left. `mine`: this app's own, as it quits. Otherwise those of apps that are gone.
    package static func tidy(mine: Bool = false) {
        let fm = FileManager.default, me = ProcessInfo.processInfo.processIdentifier
        for name in (try? fm.contentsOfDirectory(atPath: workRoot.path)) ?? [] where name.hasPrefix(mark) {
            guard let pid = Int32(name.dropFirst(mark.count).prefix { $0 != "-" }), mine ? pid == me : pid != me && kill(pid, 0) != 0 else { continue }
            try? fm.removeItem(at: workRoot.appendingPathComponent(name))
        }
    }

    // MARK: From an app that had it inside

    /// Copies an add-on out of an older OpenCam that had it inside, so nobody has to download what they already have.
    /// Only what the list describes: anything else in there is left. True: it is here now.
    ///
    /// A copy that macOS marked as downloaded (quarantined) is left too: copying it out would either lose the mark or be stopped by it.
    @discardableResult package static func carryOver(from app: URL, _ list: [AddOn] = AddOn.all) -> Bool {
        let fm = FileManager.default
        var all = true
        for addOn in list where !isHere(addOn) && addOn.files.contains(where: { $0.inApp != nil }) {
            guard let work = try? workFolder() else { return false }
            defer { try? fm.removeItem(at: work) }
            do {
                let new = work.appendingPathComponent("new")
                try fm.createDirectory(at: new, withIntermediateDirectories: true)
                for file in addOn.files {
                    guard let inApp = file.inApp else { throw CocoaError(.fileNoSuchFile) }
                    let from = app.appendingPathComponent(inApp), to = new.appendingPathComponent(file.path)
                    guard getxattr(from.path, "com.apple.quarantine", nil, 0, 0, 0) < 0 else { throw CocoaError(.fileReadNoPermission) }
                    try fm.copyItem(at: from, to: to)
                    let sums = try sums(of: to)
                    guard sums.whole == file.sha256 || (file.code != nil && sums.code == file.code) else { throw CocoaError(.fileReadCorruptFile) }
                }
                try finish(addOn, new)
            } catch { all = false }
        }
        return all
    }

    /// As OpenCam opens: a version before 1.99.31 updated itself to this one, and put its old self in the update folder.
    package static func carryOverAfterUpdate() {
        let old = root.appendingPathComponent("Update/Old")
        for app in (try? FileManager.default.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)) ?? [] where app.pathExtension == "app" { carryOver(from: app) }
    }
}
