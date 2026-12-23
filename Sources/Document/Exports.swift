import Foundation

/// One thing in a take's exports: a video the app exported, a raw package, a folder for Claude, or a finished edit another program left there, like a reel Claude made.
package struct Export: Equatable {
    /// The folder or file.
    package let url: URL
    /// What follows the take's name: `edit`, `raw`, `for-claude`, `reel` or any other word.
    package let kind: String
    package let version: Int
    package let title: String?
    package let date: Date
    /// Videos and sound in it, by name. A file is its own.
    package let videos: [URL]
    /// A Markdown file whose name says caption, for posting.
    package let caption: URL?

    /// A playable video which is ready to share.
    package var isFinishedVideo: Bool {
        kind != "raw" && kind != "for-claude" && videos.contains { $0.pathExtension.lowercased() != "m4a" }
    }

    /// Like `Reel v1 - cyber baby`.
    package var label: String {
        let words: String
        switch kind {
        case "edit": words = videos.first?.pathExtension.lowercased() == "m4a" ? "Voice" : "Video"
        case "raw": words = "Raw package"
        case "for-claude": words = "For Claude"
        default:
            let plain = kind.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            words = plain.prefix(1).uppercased() + plain.dropFirst()
        }
        return "\(words) v\(version)" + (title.map { " - \($0)" } ?? "")
    }
}

package enum Exports {
    /// Files that play.
    package static let playable: Set<String> = ["mp4", "mov", "m4v", "m4a"]

    /// Where a take's exports go: its project's `exports`, or beside it.
    package static func folder(of movie: URL) -> URL {
        Package.of(movie)?.appendingPathComponent("exports", isDirectory: true) ?? movie.deletingLastPathComponent()
    }

    /// The kind, version and title in a name like `REC_1_reel_v2 - My Title` or `REC_1_edit_v3 - My Title.mp4`. nil: not an export of this take. `REC_1` never matches `REC_12`.
    package static func parse(_ name: String, take: String) -> (kind: String, version: Int, title: String?)? {
        guard name.hasPrefix(take + "_") else { return nil }
        var rest = Substring(name.dropFirst(take.count + 1))
        // The last `_v` followed by a number is the version: a kind may hold `_`.
        guard let mark = rest.ranges(of: "_v").last(where: { r in rest[r.upperBound...].first?.isASCII == true && rest[r.upperBound...].first?.isNumber == true }) else { return nil }
        let kind = String(rest[..<mark.lowerBound])
        guard !kind.isEmpty, kind.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        rest = rest[mark.upperBound...]
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        guard let version = Int(digits) else { return nil }
        rest = rest.dropFirst(digits.count)
        // What is left: nothing, ` - title`, and maybe a file's extension.
        var after = String(rest)
        if let dot = after.lastIndex(of: "."), case let ext = after[after.index(after: dot)...], (1...5).contains(ext.count), ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            after = String(after[..<dot])
        }
        if after.isEmpty { return (kind, version, nil) }
        guard after.hasPrefix(" - ") else { return nil }
        let title = after.dropFirst(3).trimmingCharacters(in: .whitespaces)
        return (kind, version, title.isEmpty ? nil : title)
    }

    /// Everything exported from a take, newest first.
    package static func of(_ movie: URL) -> [Export] {
        list(take: movie.deletingPathExtension().lastPathComponent, in: folder(of: movie))
    }

    /// The newest version of a finished video for each take that has one, by the take's name. Reads each folder once.
    package static func versions(of movies: [URL]) -> [String: Int] {
        var out: [String: Int] = [:]
        for (folder, movies) in Dictionary(grouping: movies, by: folder(of:)) {
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.contains("_v") }
            for take in movies.map({ $0.deletingPathExtension().lastPathComponent }) {
                for name in names {
                    guard let found = parse(name, take: take), found.kind != "raw", found.kind != "for-claude" else { continue }
                    out[take] = max(out[take] ?? 0, found.version)
                }
            }
        }
        return out
    }

    package static func list(take: String, in folder: URL) -> [Export] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return items.compactMap { url -> Export? in
            guard let found = parse(url.lastPathComponent, take: take) else { return nil }
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isFolder = values?.isDirectory == true
            let date = values?.contentModificationDate ?? .distantPast
            if !isFolder {
                // Beside the take, only what the app exports there. Its own take file isn't an export.
                guard playable.contains(url.pathExtension.lowercased()) else { return nil }
                return Export(url: url, kind: found.kind, version: found.version, title: found.title, date: date, videos: [url], caption: nil)
            }
            let inside = ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            let videos = inside.filter { playable.contains($0.pathExtension.lowercased()) }
            let caption = inside.first { $0.pathExtension.lowercased() == "md" && $0.lastPathComponent.lowercased().contains("caption") }
            return Export(url: url, kind: found.kind, version: found.version, title: found.title, date: date, videos: videos, caption: caption)
        }
        .sorted { $0.date != $1.date ? $0.date > $1.date : ($0.kind, $0.version) > ($1.kind, $1.version) }
    }

    /// A caption as it is pasted: without a `---` header block, trimmed.
    package static func captionText(_ url: URL) -> String? {
        guard var text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        if text.hasPrefix("---\n"), let end = text.range(of: "\n---\n", range: text.index(text.startIndex, offsetBy: 4)..<text.endIndex) {
            text = String(text[end.upperBound...])
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
