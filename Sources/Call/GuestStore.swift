import Document
import Foundation

/// A guest's recording while it comes in, piece by piece, during a call and after. In the project:
///
///     guests/<take>/<guest>/full/<part>/<segment>/<seq>.part     a piece, written once and never again
///     guests/<take>/<guest>/full/<part>/<segment>/<seq>.end      the last piece came: the segment is whole up to here
///     guests/<take>/<guest>/backup/…                             the call quality copy, the same way
///     guests/<take>/<guest>/full-p<part>-s<segment>.mp4          a whole segment, its pieces joined in order
///     guests/<take>/<guest>/guest.json                           who, when each segment started, what became of it
///
/// Nothing here is ever overwritten. A piece is written under another name and then renamed, so a crash leaves it whole or not there.
package actor GuestStore {
    package let root: URL

    /// How much of the disk guests may use. Your own recording comes first.
    package struct Limits: Sendable {
        /// What one guest may put in one take, both copies together, in bytes. Only the size counts, never how many pieces there are:
        /// a phone starts a new one after every lock or turn.
        package var most: Int
        /// Nothing more is saved with less than this free.
        package var free: Int64
        /// How much is free on the disk of a folder. nil: it can't be measured, and then it isn't a reason to stop.
        package var measure: @Sendable (URL) -> Int64?

        package init(most: Int, free: Int64, measure: @escaping @Sendable (URL) -> Int64?) { (self.most, self.free, self.measure) = (most, free, measure) }
    }

    /// Why a piece wasn't saved. The guest isn't told that it was, so their page keeps it.
    package enum Full: Error, Equatable { case guest, disk }

    private let limits: Limits?
    /// What each guest has on this disk of each take.
    private var used: [URL: Int] = [:]
    private var measured: (at: Double, free: Int64)?

    package init(root: URL, limits: Limits? = nil) { (self.root, self.limits) = (root, limits) }

    /// `<project>.ftc/guests`, or `guests` beside the take in an ordinary folder.
    package static func root(for movie: URL) -> URL {
        (Package.of(movie) ?? movie.deletingLastPathComponent()).appendingPathComponent("guests", isDirectory: true)
    }

    package struct SegmentID: Hashable, Codable {
        package var kind: Piece.Kind
        package var take: String, guest: String
        package var part: Int, segment: Int

        package init(kind: Piece.Kind, take: String, guest: String, part: Int, segment: Int) {
            self.kind = kind
            self.take = take
            self.guest = guest
            self.part = part
            self.segment = segment
        }
    }

    package func folder(take: String, guest: String) -> URL {
        root.appendingPathComponent(take, isDirectory: true).appendingPathComponent(guest, isDirectory: true)
    }

    func folder(_ id: SegmentID) -> URL {
        folder(take: id.take, guest: id.guest).appendingPathComponent(id.kind.rawValue, isDirectory: true)
            .appendingPathComponent(String(id.part), isDirectory: true).appendingPathComponent(String(id.segment), isDirectory: true)
    }

    /// Where a segment goes once it's whole.
    package func joined(_ id: SegmentID) -> URL {
        folder(take: id.take, guest: id.guest).appendingPathComponent("\(id.kind.rawValue)-p\(id.part)-s\(id.segment).mp4")
    }

    package enum Saved: Equatable {
        /// Written now.
        case new
        /// It was already there, from before a reconnect, so it wasn't written again.
        case again
    }

    /// Keeps a piece. Once this returns, it is safe to tell the guest to let it go. Names are checked again: they become paths.
    @discardableResult package func save(_ p: Piece) throws -> Saved {
        guard CallNames.isGuest(p.guest), CallNames.isTake(p.take), p.part >= 0, p.segment >= 0, p.seq >= 0, p.data.count <= Piece.most else {
            throw RecorderError("A piece of a guest's recording had a name that can't be a file")
        }
        let id = SegmentID(kind: p.kind, take: p.take, guest: p.guest, part: p.part, segment: p.segment), dir = folder(id), fm = FileManager.default
        let part = !p.data.isEmpty && !fm.fileExists(atPath: dir.appendingPathComponent("\(p.seq).part").path)
        let end = p.final && !fm.fileExists(atPath: dir.appendingPathComponent("\(p.seq).end").path)
        // It is here already, so the guest can let it go, however full the disk is.
        guard part || end else { return .again }
        // The least a file takes on the disk.
        let size = max(p.data.count, 4096), whose = folder(take: p.take, guest: p.guest)
        try fits(size, whose)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var saved = Saved.again
        if !p.data.isEmpty, try place(p.data, at: dir.appendingPathComponent("\(p.seq).part")) { saved = .new }
        if p.final, try place(Data(), at: dir.appendingPathComponent("\(p.seq).end")) { saved = .new }
        if saved == .new {
            used[whose, default: 0] += size
            measured?.free -= Int64(size)
        }
        return saved
    }

    private func fits(_ size: Int, _ whose: URL) throws {
        guard let limits else { return }
        let have = used[whose] ?? onDisk(whose)
        used[whose] = have
        guard have + size <= limits.most else { throw Full.guest }
        let now = ProcessInfo.processInfo.systemUptime
        if measured == nil || now - measured!.at >= 1 { measured = limits.measure(root).map { (now, $0) } }
        if let free = measured?.free, free - Int64(size) < limits.free { throw Full.disk }
    }

    /// From before OpenCam was opened: the pieces of both copies.
    private func onDisk(_ whose: URL) -> Int {
        var total = 0
        for kind in [Piece.Kind.full, .backup] {
            let all = FileManager.default.enumerator(at: whose.appendingPathComponent(kind.rawValue), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
            for case let url as URL in all ?? .init() {
                if let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true { total += max(v.fileSize ?? 0, 4096) }
            }
        }
        return total
    }

    /// Writes beside it and renames, which never replaces a file that is there. false: it was there.
    private func place(_ data: Data, at url: URL) throws -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: url.path) else { return false }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        try data.write(to: temp)
        do {
            try fm.moveItem(at: temp, to: url)
        } catch {
            try? fm.removeItem(at: temp)
            if fm.fileExists(atPath: url.path) { return false }
            throw error
        }
        return true
    }

    package struct Pieces: Equatable {
        /// In order, with their sizes.
        package var seqs: [Int]
        package var bytes: Int
        /// The last piece came. Its number, which has no piece of its own unless it carried some of the recording.
        package var end: Int?
        /// Every piece up to the last one is here.
        package var whole: Bool
        /// The first one missing, if any.
        package var gap: Int?
    }

    /// What there is of a segment. nil: nothing yet.
    package func pieces(_ id: SegmentID) -> Pieces? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder(id).path)) ?? []
        guard !names.isEmpty else { return nil }
        var seqs: [Int] = [], end: Int?, bytes = 0
        for name in names where !name.hasPrefix(".") {
            if name.hasSuffix(".part"), let n = Int(name.dropLast(5)) {
                seqs.append(n)
                bytes += size(folder(id).appendingPathComponent(name))
            } else if name.hasSuffix(".end"), let n = Int(name.dropLast(4)) {
                end = min(end ?? n, n)
            }
        }
        seqs.sort()
        let have = Set(seqs), limit = end ?? ((seqs.last ?? -1) + 1)
        let gap = (0..<max(0, limit)).first { !have.contains($0) }
        return Pieces(seqs: seqs, bytes: bytes, end: end, whole: end != nil && gap == nil, gap: gap)
    }

    /// Joins a segment's pieces, in order, into one file beside them. Once: a segment already joined gives its file.
    /// nil while it isn't whole. `anyway` joins what there is up to the first gap, for a guest who never came back.
    package func join(_ id: SegmentID, anyway: Bool = false) throws -> URL? {
        let fm = FileManager.default, out = joined(id)
        if fm.fileExists(atPath: out.path) { return out }
        guard let have = pieces(id), have.whole || anyway else { return nil }
        let take = have.seqs.filter { s in (have.gap.map { s < $0 } ?? true) && (have.end.map { s <= $0 } ?? true) }
        guard !take.isEmpty else { return nil }
        let temp = out.deletingLastPathComponent().appendingPathComponent(".\(out.lastPathComponent).\(UUID().uuidString)")
        guard fm.createFile(atPath: temp.path, contents: nil) else { throw RecorderError("Could not start joining a guest's recording") }
        var total = 0
        do {
            let file = try FileHandle(forWritingTo: temp)
            defer { try? file.close() }
            for s in take {
                let data = try Data(contentsOf: folder(id).appendingPathComponent("\(s).part"))
                try file.write(contentsOf: data)
                total += data.count
            }
            try file.synchronize()
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
        let expected = take.reduce(0) { $0 + size(folder(id).appendingPathComponent("\($1).part")) }
        guard size(temp) == total, total == expected else {
            try? fm.removeItem(at: temp)
            throw RecorderError("A guest's recording didn't join up: its size is off")
        }
        do { try fm.moveItem(at: temp, to: out) } catch {
            try? fm.removeItem(at: temp)
            if fm.fileExists(atPath: out.path) { return out }
            throw error
        }
        return out
    }

    /// Every segment of a guest in a take that has pieces, joined or not.
    package func segments(take: String, guest: String, kind: Piece.Kind) -> [SegmentID] {
        let base = folder(take: take, guest: guest).appendingPathComponent(kind.rawValue)
        var out: [SegmentID] = []
        for part in numbers(in: base) {
            for segment in numbers(in: base.appendingPathComponent(String(part))) {
                out.append(.init(kind: kind, take: take, guest: guest, part: part, segment: segment))
            }
        }
        return out.sorted { ($0.part, $0.segment) < ($1.part, $1.segment) }
    }

    private func numbers(in dir: URL) -> [Int] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).compactMap { Int($0) }.sorted()
    }

    private func size(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    // MARK: guest.json

    package func record(take: String, guest: String) -> GuestRecord? {
        let url = folder(take: take, guest: guest).appendingPathComponent("guest.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(GuestRecord.self, from: $0) }
    }

    package func keep(_ r: GuestRecord) throws {
        let dir = folder(take: r.take, guest: r.guest)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(r).write(to: dir.appendingPathComponent("guest.json"), options: .atomic)
    }

    /// Changes a guest's record, making it first if there is none.
    @discardableResult package func change(take: String, guest: String, name: String = "", room: String = "", _ body: (inout GuestRecord) -> Void) throws -> GuestRecord {
        var r = record(take: take, guest: guest) ?? GuestRecord(guest: guest, name: name, room: room, take: take)
        body(&r)
        try keep(r)
        return r
    }
}
