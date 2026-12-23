import AVFoundation
import Darwin
import Document

/// Saves the tracks of a take somewhere else, as they were recorded: every file is copied whole, and nothing is encoded again.
/// It only reads the take. What it writes gets a name nobody uses, and shows up only once it is whole.
package struct TrackSaver: Sendable {
    /// Starts every name, like `My talk - Camera.mov`.
    package var name: String
    /// On one disk a copy takes no space and no time until one of them changes.
    var clones = true
    /// For tests: called with how much of a file was written.
    var wrote: (@Sendable (URL, Int64) throws -> Void)?

    package init(name: String) { self.name = name }

    private struct Item {
        enum From { case copy(URL), sound(URL), text(String) }
        let to: String, from: From, bytes: Int64
    }

    /// What a track is saved as. More than one piece: numbered files in a folder, because joining them could need encoding.
    private func items(_ track: TakeTracks.Track, in folder: String? = nil) -> [Item] {
        let base = "\(name) - \(track.name)", place = folder.map { $0 + "/" } ?? ""
        if let text = track.text { return [Item(to: "\(place)\(base).txt", from: .text(text), bytes: Int64(text.utf8.count))] }
        return track.pieces.enumerated().filter { $0.element.state == .ready }.map { n, piece in
            let ext = piece.inside ? "m4a" : piece.url.pathExtension
            return Item(to: track.pieces.count == 1 ? "\(place)\(base).\(ext)" : "\(place)\(base)/Part \(n + 1).\(ext)", from: piece.inside ? .sound(piece.url) : .copy(piece.url), bytes: piece.bytes)
        }
    }

    /// Returns the file, or the folder if the track has more than one piece.
    package func save(_ track: TakeTracks.Track, in folder: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        try await write(items(track), in: folder, progress)
    }

    /// All of them, in one new folder.
    package func saveAll(_ tracks: [TakeTracks.Track], in folder: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        try await write(tracks.flatMap { items($0, in: "\(name) - Separate tracks") }, in: folder, progress)
    }

    private func write(_ items: [Item], in folder: URL, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let first = items.first else { throw RecorderError("There is nothing to save.") }
        let fm = FileManager.default, work = folder.appendingPathComponent(".saving-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: work) }
        let all = max(1, items.reduce(0) { $0 + $1.bytes })
        var done: Int64 = 0
        for item in items {
            try Task.checkCancellation()
            let to = work.appendingPathComponent(item.to), before = done
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch item.from {
            case let .copy(url): try copy(url, to: to, left: all - before) { progress(Double(before + $0) / Double(all)) }
            case let .sound(url): try await Self.takeOut(url, to: to)
            case let .text(text): try Data(text.utf8).write(to: to)
            }
            done += item.bytes
            progress(Double(done) / Double(all))
        }
        // One file or one folder is at the top.
        let top = String(first.to.prefix { $0 != "/" })
        return try Self.place(work.appendingPathComponent(top), in: folder, isFolder: first.to.contains("/"))
    }

    /// Under its own name, or that name with a number. A move refuses a name that is taken, so nothing is ever replaced.
    private static func place(_ made: URL, in folder: URL, isFolder: Bool) throws -> URL {
        let ext = isFolder ? "" : ".\(made.pathExtension)", base = isFolder ? made.lastPathComponent : made.deletingPathExtension().lastPathComponent
        var n = 1
        while true {
            let to = folder.appendingPathComponent(n == 1 ? base + ext : "\(base) \(n)\(ext)")
            do {
                try FileManager.default.moveItem(at: made, to: to)
                return to
            } catch let error as CocoaError where error.code == .fileWriteFileExists && n < 10_000 { n += 1 }
        }
    }

    private func copy(_ from: URL, to: URL, left: Int64, _ progress: (Int64) -> Void) throws {
        if clones, clonefile(from.path, to.path, 0) == 0 { return }
        let fm = FileManager.default
        let about = try? to.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey])
        if let free = about?.volumeAvailableCapacity, free > 0, Int64(free) < left { throw RecorderError("There isn't enough room on that disk. It needs \(ByteCountFormatter.string(fromByteCount: left, countStyle: .file)).") }
        guard fm.createFile(atPath: to.path, contents: nil) else { throw CocoaError(.fileWriteNoPermission) }
        let input = try FileHandle(forReadingFrom: from), output = try FileHandle(forWritingTo: to)
        defer { try? input.close(); try? output.close() }
        var written: Int64 = 0
        while true {
            try Task.checkCancellation()
            let more = try autoreleasepool { () -> Bool in
                guard let data = try input.read(upToCount: 4 << 20), !data.isEmpty else { return false }
                try output.write(contentsOf: data)
                written += Int64(data.count)
                return true
            }
            guard more else { break }
            try wrote?(from, written)
            progress(written)
        }
        try output.synchronize()
        let size = try fm.attributesOfItem(atPath: from.path)[.size] as? Int64
        guard size == written else { throw RecorderError("\(from.lastPathComponent) could not be copied whole.") }
        let dates = (try? fm.attributesOfItem(atPath: from.path)) ?? [:]
        try? fm.setAttributes(dates.filter { $0.key == .creationDate || $0.key == .modificationDate }, ofItemAtPath: to.path)
    }

    /// The sound inside a video, as it is in there.
    private static func takeOut(_ movie: URL, to: URL) async throws {
        let asset = AVURLAsset(url: movie), sound = AVMutableComposition()
        guard let track = try await asset.loadTracks(withMediaType: .audio).first,
              let out = sound.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw RecorderError("There is no sound in \(movie.lastPathComponent).") }
        let range = try await track.load(.timeRange)
        try out.insertTimeRange(range, of: track, at: range.start)
        guard let session = AVAssetExportSession(asset: sound, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileWriteUnknown) }
        (session.outputURL, session.outputFileType) = (to, .m4a)
        await withTaskCancellationHandler { await session.export() } onCancel: { session.cancelExport() }
        if session.status == .cancelled { throw CancellationError() }
        if session.status != .completed { throw session.error ?? CocoaError(.fileWriteUnknown) }
    }
}
