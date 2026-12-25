import CryptoKit
import Foundation

/// The pictures and videos the person added to a project: `<Project>.ftc/assets/`, or `assets/` beside a take in an ordinary folder.
/// A file's name ends in a few letters made from what is in it. So the same file is never there twice, and a take that was moved to another project
/// never finds a different file with the same name.
package enum ProjectAssets {
    package enum Kind: Sendable { case picture, video }

    package struct Item: Equatable, Sendable {
        package let url: URL, kind: Kind
        package var file: String { url.lastPathComponent }
        /// Without the letters and the ending.
        package var name: String { ProjectAssets.name(file) }
        package var asset: Layer.Asset { .init(job: Layer.you, file: file) }
    }

    package static func kind(_ url: URL) -> Kind? {
        switch url.pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "heic", "gif": .picture
        case "mov", "mp4", "m4v": .video
        default: nil
        }
    }

    package static func folder(for movie: URL) -> URL { Layer.home(of: movie).appendingPathComponent("assets", isDirectory: true) }

    /// Newest first.
    package static func list(for movie: URL) -> [Item] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder(for: movie), includingPropertiesForKeys: [.addedToDirectoryDateKey], options: .skipsHiddenFiles)) ?? []
        func added(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate) ?? .distantPast }
        return all.compactMap { url in kind(url).map { (Item(url: url, kind: $0), added(url)) } }
            .sorted { ($0.1, $1.0.file) > ($1.1, $0.0.file) }.map(\.0)
    }

    /// Copies a file in. One that is there already is given back as it is. The original stays, and nothing is ever replaced.
    package static func add(_ source: URL, for movie: URL) throws -> Item {
        guard let kind = kind(source.resolvingSymlinksInPath()) else { throw CocoaError(.fileReadUnsupportedScheme) }
        return Item(url: try copy(source, for: movie), kind: kind)
    }

    package static func isSound(_ url: URL) -> Bool { ["mp3", "m4a", "wav", "aif", "aiff"].contains(url.pathExtension.lowercased()) }

    /// A sound isn't in `list`: it is only for its layer.
    package static func addSound(_ source: URL, for movie: URL) throws -> Layer.Asset {
        guard isSound(source.resolvingSymlinksInPath()) else { throw CocoaError(.fileReadUnsupportedScheme) }
        return .init(job: Layer.you, file: try copy(source, for: movie).lastPathComponent)
    }

    private static func copy(_ source: URL, for movie: URL) throws -> URL {
        let fm = FileManager.default, source = source.resolvingSymlinksInPath(), folder = folder(for: movie)
        let mark = "-\(try letters(source)).", there = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        if let same = there.first(where: { $0.contains(mark) && !$0.hasPrefix(".") }) { return folder.appendingPathComponent(same) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        // Copied under a hidden name first, so a copy that was cut off is never taken for the file.
        let half = folder.appendingPathComponent(".\(UUID().uuidString).part")
        defer { try? fm.removeItem(at: half) }
        try fm.copyItem(at: source, to: half)
        let stem = String(source.deletingPathExtension().lastPathComponent.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: ". ~"))
        let url = folder.appendingPathComponent((stem.isEmpty ? "File" : stem) + mark + source.pathExtension.lowercased())
        try fm.moveItem(at: half, to: url)
        return url
    }

    package static func name(_ file: String) -> String {
        let stem = (file as NSString).deletingPathExtension
        guard let cut = stem.range(of: "-[0-9a-f]{12}$", options: .regularExpression), cut.lowerBound > stem.startIndex else { return stem }
        return String(stem[..<cut.lowerBound])
    }

    /// Made from everything in the file, read a little at a time.
    private static func letters(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let part = try file.read(upToCount: 4 << 20), !part.isEmpty else { return false }
            hash.update(data: part)
            return true
        }) {}
        return hash.finalize().prefix(6).map { String(format: "%02x", $0) }.joined()
    }
}
