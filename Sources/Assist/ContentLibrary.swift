import Foundation

/// The person's content folder: their script types, styles and audiences, and the playbook and voice files the AI writes from.
package struct ContentLibrary: Sendable {
    /// Where the chosen folder's path is kept.
    package static let key = "contentLibraryFolder"
    /// Bytes. A bigger file is left out.
    package static let largest = 200_000

    /// Why this folder is the one that is read.
    package enum Origin: Sendable { case none, picked, studio }

    package let folder: URL?
    package let origin: Origin

    package init(folder: URL?, origin: Origin = .picked) {
        self.folder = folder
        self.origin = folder == nil ? .none : origin
    }

    /// Only the folder the person picked, if any. What reads the library asks `current`.
    package static func picked(_ defaults: UserDefaults = .standard) -> ContentLibrary {
        let path = defaults.string(forKey: key) ?? ""
        return ContentLibrary(folder: path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true))
    }

    /// The folder to read: the picked one, also when it is gone, else the studio folder if it has a `_Playbook` folder in it.
    package static func current(_ defaults: UserDefaults, studio: URL?) -> ContentLibrary {
        let own = picked(defaults)
        guard own.folder == nil, let studio, isFolder(studio.appendingPathComponent("_Playbook")) else { return own }
        return ContentLibrary(folder: studio, origin: .studio)
    }

    private static func isFolder(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// The folder is set and is not there.
    package var missing: Bool {
        guard let folder else { return false }
        return !Self.isFolder(folder)
    }

    /// One file the person can pick: its name without the extension, and what it says.
    package struct Choice: Equatable, Sendable, Identifiable {
        package let name: String
        package let text: String
        package var id: String { name }
    }

    package var stylesFolder: URL? { folder?.appendingPathComponent("_Playbook/script-styles") }
    private var audiencesFolder: URL? { folder?.appendingPathComponent("_Playbook/script-audiences") }
    private var typesFolder: URL? { folder?.appendingPathComponent("_Playbook/script-types") }

    /// Files in `_Playbook/script-types`, by name, or the built-in three.
    package func types() -> [Choice] {
        let found = typesFolder.map(Self.choices) ?? []
        return found.isEmpty ? Self.builtIn : found
    }

    /// Files in `_Playbook/script-styles`, by name. Empty with no folder.
    package func styles() -> [Choice] { stylesFolder.map(Self.choices) ?? [] }

    /// Files in `_Playbook/script-audiences`, by name. Empty with no folder or no files: there is no built-in audience.
    package func audiences() -> [Choice] { audiencesFolder.map(Self.choices) ?? [] }

    /// Playbook and voice files that exist, in a fixed order, as (name, text).
    package func doctrine(short: Bool) -> [(name: String, text: String)] {
        guard let folder else { return [] }
        let paths = ["_Playbook/scripts.md", "_Playbook/hooks.md", short ? "_Playbook/video.md" : "_Playbook/long-form.md", "voice/voice-fingerprint.md", "voice/anti-ai-detection.md"]
        return paths.compactMap { path in
            let file = folder.appendingPathComponent(path)
            return Self.read(file).map { (file.lastPathComponent, $0) }
        }
    }

    // MARK: Reading

    /// The `.md` and `.txt` files in a folder, by name without regard to case. Dot files are skipped.
    /// One choice per name: with `Rant.md` and `Rant.txt`, the first in that order wins.
    private static func choices(in folder: URL) -> [Choice] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var seen = Set<String>()
        return files
            .filter { ["md", "txt"].contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap { file in read(file).map { Choice(name: file.deletingPathExtension().lastPathComponent, text: $0) } }
            .filter { seen.insert($0.name.lowercased()).inserted }
    }

    /// UTF-8 text, not empty, not over `largest`, with any front matter taken off.
    private static func read(_ file: URL) -> String? {
        guard let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0, size <= largest,
              let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let clean = withoutFrontMatter(text).trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    /// A leading `---` block, up to the next `---` line, is not part of the words.
    private static func withoutFrontMatter(_ text: String) -> String { frontMatter(text).body }

    /// The leading `---` block with its closing line and line break, and the rest. `head` is "" when there is none.
    /// Any line ending counts, so a file saved with Windows line endings reads the same.
    package static func frontMatter(_ text: String) -> (head: String, body: String) {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        guard lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == "---" }) else { return ("", text) }
        return (lines[...end].joined(separator: "\n") + "\n", lines[(end + 1)...].joined(separator: "\n"))
    }

    // MARK: Built in

    package static let builtIn: [Choice] = [
        Choice(name: "Educational", text: """
        Teaches one thing the viewer can use today.
        Open with the result they will get, in one plain sentence.
        Name the problem it solves, the way they would say it.
        Give the steps in order, each one short and concrete, with one example.
        Point out the one mistake most people make.
        Close by saying what to try first, and stop.
        """),
        Choice(name: "Story", text: """
        Tells one thing that happened, so the viewer feels the point before it is said.
        Open in the middle of the moment, not with background.
        Say what was wanted and what stood in the way.
        Build in a few beats: the try, the setback, the turn.
        Keep the details that are specific and drop the rest.
        Close on what it showed, in a line, without a lecture.
        """),
        Choice(name: "News take", text: """
        Reacts to something that just happened, and says what it means.
        Open with the news in one sentence, then why it matters to the viewer.
        Give only the facts needed to follow it.
        Then the take: what most people are missing, and why.
        Say what to do about it, or what to watch for next.
        Close with the take again, shorter.
        """),
    ]
}
