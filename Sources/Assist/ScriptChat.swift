import CryptoKit
import Document
import Foundation

/// The chat about one script.
package struct ScriptChat: Codable, Equatable, Sendable {
    package enum Who: String, Codable, Sendable { case person, ai }
    package enum State: String, Codable, Sendable { case open, used, left }

    /// What Use this did, so it can be undone.
    package struct Swap: Codable, Equatable, Sendable {
        /// What was in the script, and what is there now, exactly.
        package var found: String
        package var put: String
        /// The file with the whole script from before.
        package var version: String
        /// Tells whether the script is still as Use this left it.
        package var after: String

        package init(found: String, put: String, version: String, after: String) {
            self.found = found
            self.put = put
            self.version = version
            self.after = after
        }
    }

    package struct Suggestion: Codable, Equatable, Sendable, Identifiable {
        package var id = UUID()
        package var old: [String]
        package var new: [String]
        package var state = State.open
        package var swap: Swap?

        package init(old: [String], new: [String], state: State = .open) {
            self.old = old
            self.new = new
            self.state = state
        }
    }

    package struct Line: Codable, Equatable, Sendable, Identifiable {
        package var id = UUID()
        package var at: Date
        package var who: Who
        package var text: String
        package var suggestions: [Suggestion]
        /// Suggestions left out because their lines are not in the script.
        package var missed: Int

        package init(who: Who, text: String, suggestions: [Suggestion] = [], missed: Int = 0, at: Date = Date()) {
            self.who = who
            self.text = text
            self.suggestions = suggestions
            self.missed = missed
            self.at = at
        }
    }

    static let version = "opencam.scriptchat/1"
    package var schema = ScriptChat.version
    /// Which script it is about, for a person who looks at the file.
    package var script = ""
    package var lines: [Line] = []

    package init() {}
}

/// Where the chats are: a folder for each script in the app's own support folder, never in the content library.
/// Holds the chat, the one that was cleared, and the script as it was before each change made from the chat.
package struct ScriptChatStore: Sendable {
    package let root: URL

    package init(root: URL) { self.root = root }

    /// Tests get a temporary one.
    package static let standard = ScriptChatStore(root: TrainingFolder.standard.root.deletingLastPathComponent()
        .appendingPathComponent(NSClassFromString("XCTestCase") == nil ? "Script chats" : "ftc-test-script-chats", isDirectory: true))

    /// A script: its file, or its title while it has none. Or a take.
    package struct Key: Equatable, Sendable {
        package let id: String
        package let name: String

        package init(url: URL?, title: String) {
            name = url?.deletingPathExtension().lastPathComponent ?? title
            // The folder is followed through links. The file may be gone already, after a rename.
            id = url.map { $0.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent($0.lastPathComponent).path } ?? "title:" + title
        }

        /// A take that has no script to go by: its file name, which stays when the take gets a title or moves to another project.
        package init(take: String) {
            name = take
            id = "take:" + take
        }
    }

    package func folder(_ key: Key) -> URL {
        let safe = key.name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.reduce(into: "") { if $1 != "-" || $0.last != "-" { $0.append($1) } }
        let name = safe.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(40)
        let hash = SHA256.hash(data: Data(key.id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent((name.isEmpty ? "script" : name) + "-" + hash, isDirectory: true)
    }

    private func chat(_ key: Key) -> URL { folder(key).appendingPathComponent("chat.json") }
    private func cleared(_ key: Key) -> URL { folder(key).appendingPathComponent("cleared.json") }

    // MARK: The chat

    /// Empty when there is none, or when it can't be read. One that can't be read is kept: see `save`.
    package func load(_ key: Key) -> ScriptChat { (try? read(chat(key))) ?? ScriptChat() }

    /// nil: there is no file. Throws when there is one this version can't read.
    private func read(_ file: URL) throws -> ScriptChat? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try SafeFile.read(file, works: { (try? decoder.decode(ScriptChat.self, from: $0)) != nil }) else { return nil }
        let chat = try decoder.decode(ScriptChat.self, from: data)
        guard chat.schema == ScriptChat.version else { throw Trouble("This chat was made by a newer OpenCam.") }
        return chat
    }

    package func save(_ chat: ScriptChat, for key: Key) throws { try write(chat, for: key, to: self.chat(key)) }

    private func write(_ chat: ScriptChat, for key: Key, to file: URL) throws {
        let fm = FileManager.default, encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try fm.createDirectory(at: folder(key), withIntermediateDirectories: true)
        // Never over something that couldn't be read.
        do { _ = try read(file) } catch { try fm.moveItem(at: file, to: free("chat unreadable", "json", in: folder(key))) }
        var chat = chat
        chat.schema = ScriptChat.version
        chat.script = key.id
        try SafeFile.write(encoder.encode(chat), to: file)
    }

    /// The first name that isn't taken.
    private func free(_ name: String, _ ext: String, in folder: URL) -> URL {
        var number = 1
        while true {
            let url = folder.appendingPathComponent((number == 1 ? name : "\(name) \(number)") + (ext.isEmpty ? "" : "." + ext))
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            number += 1
        }
    }

    /// The script got another name, or its first file. What the new name had before is set aside.
    package func move(_ old: Key, to new: Key) throws {
        let fm = FileManager.default, from = folder(old), to = folder(new)
        guard from != to, fm.fileExists(atPath: from.path) else { return }
        if fm.fileExists(atPath: to.path) { try fm.moveItem(at: to, to: free(to.lastPathComponent + " before", "", in: root)) }
        try fm.moveItem(at: from, to: to)
    }

    // MARK: Clearing

    package func hasCleared(_ key: Key) -> Bool { FileManager.default.fileExists(atPath: cleared(key).path) }

    /// The chat is put aside, and the one cleared before it goes to the Trash.
    package func clear(_ key: Key, trash: (URL) throws -> Void) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: chat(key).path) else { return }
        if hasCleared(key) { try trash(cleared(key)) }
        try fm.moveItem(at: chat(key), to: cleared(key))
    }

    /// The cleared chat, with what was written since after it.
    package func bringBack(_ key: Key) throws {
        guard var chat = try read(cleared(key)) else { return }
        chat.lines += load(key).lines
        try save(chat, for: key)
        try FileManager.default.removeItem(at: cleared(key))
    }

    // MARK: The script before each change

    /// Keeps the whole script and gives the file's name. Never over another one.
    package func keep(_ script: String, for key: Key, at date: Date) throws -> String {
        try FileManager.default.createDirectory(at: folder(key), withIntermediateDirectories: true)
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let file = free("before \(day.string(from: date))", "md", in: folder(key))
        try Data(script.utf8).write(to: file, options: .withoutOverwriting)
        return file.lastPathComponent
    }

    package func version(_ name: String, of key: Key) -> String? {
        guard name == (name as NSString).lastPathComponent, name.hasPrefix("before ") else { return nil }
        return try? String(contentsOf: folder(key).appendingPathComponent(name), encoding: .utf8)
    }

    package func hasVersions(_ key: Key) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: folder(key).path))?.contains { $0.hasPrefix("before ") } ?? false
    }
}
