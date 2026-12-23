import CryptoKit
import Foundation

/// Something to make a video about. One Markdown file. See `freethecam.idea/1` in docs/FORMAT.md.
package struct Idea: Identifiable, Equatable, Sendable {
    package static let schemaName = "freethecam.idea/1"

    /// Which folder it is in. Nothing in the file says it.
    package enum Stage: String, CaseIterable, Codable, Sendable {
        case idea, inProgress = "in_progress", published

        package var name: String {
            switch self {
            case .idea: return "Idea"
            case .inProgress: return "In progress"
            case .published: return "Published"
            }
        }
    }

    /// What an idea can point at. Each is a list in the file.
    package enum Link: String, CaseIterable, Codable, Sendable {
        case links, clips, takes, jobs, videos
        var key: String { "ftc_" + rawValue }
    }

    /// Never changes, whatever the file is called and wherever it goes. nil: nothing was ever saved to it here.
    package var permanentID: String?
    package var stage: Stage
    package var file: URL
    /// The idea's own folder, when its file is an `index.md` in one.
    package var folder: URL?
    package var title: String
    /// The text above the script, without the heading that is the title.
    package var thought: String
    package var script: String
    /// What comes after the script in the file.
    package var rest: String
    /// Where it came from, in words or a web address.
    package var source: String?
    /// The program that added it. nil: the person, or the file was there before.
    package var addedBy: String?
    package var added: Date
    package var changed: Date
    package var linked: [Link: [String]]
    /// Other files in its folder, as paths in it.
    package var files: [String]
    /// Another file has the same id, so the id says neither.
    package var isDouble = false

    /// What to ask for it by. The permanent id, or where it is until it has one.
    package var id: String { permanentID.flatMap { isDouble ? nil : $0 } ?? place }
    var place: String { "file:\(stage.rawValue)/\((folder ?? file).lastPathComponent)" }

    /// Changes when the title, the thought, the script or the source does. Linking something doesn't change it.
    package var version: String {
        let text = [title, thought, script, source ?? ""].map { "\($0.utf8.count):\($0)" }.joined()
        return SHA256.hash(data: Data(text.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// The files beside it that are scripts by their name.
    package var scriptFiles: [String] { files.filter { $0.hasSuffix(".md") && ($0 as NSString).lastPathComponent.lowercased().contains("script") } }
    package var hasScript: Bool { !script.isEmpty || !scriptFiles.isEmpty }

    /// What is different. Links are added and taken away one by one, so two who link at once both get theirs.
    package struct Change: Equatable, Sendable {
        package var title: String?, thought: String?, script: String?, source: String?
        package var stage: Stage?
        package var add: [Link: [String]], remove: [Link: [String]]
        /// The `version` that was read before. Needed to put other words in place of words.
        package var seen: String?

        package init(title: String? = nil, thought: String? = nil, script: String? = nil, source: String? = nil, stage: Stage? = nil,
                     add: [Link: [String]] = [:], remove: [Link: [String]] = [:], seen: String? = nil) {
            self.title = title
            self.thought = thought
            self.script = script
            self.source = source
            self.stage = stage
            self.add = add
            self.remove = remove
            self.seen = seen
        }
    }

    package enum Trouble: LocalizedError, Equatable {
        case noFolder(Stage), folderGone(Stage), none(String), double(String), changed, needsVersion, odd(String), newer, foreign, readOnly, busy, noLocks, tooBig, words(String), taken, otherDisk, notTrashed(String), disk(String)

        package var errorDescription: String? {
            switch self {
            case .noFolder(let s): return "No folder is set for \(s.name). Pick one in OpenCam's Settings, under Content."
            case .folderGone(let s): return "The folder for \(s.name) can't be opened. Is its disk plugged in?"
            case .none(let id): return "There is no idea \(id)."
            case .double(let id): return "Two files have the id \(id), so it isn't clear which one is meant. One is a copy: take its ftc_id line out."
            case .changed: return "The idea's words changed since you read them. Read it again, then make your change to what is there now. Nothing was saved."
            case .needsVersion: return "Words are there already. Read the idea first, and give the version it had. Nothing was saved."
            case .odd(let field): return "The \(field) in this file is written as a list or as fields of its own, so OpenCam can't change it without losing some of it. Nothing was saved."
            case .newer: return "This idea was saved by a newer version of OpenCam."
            case .foreign: return "The fields at the top of this file are written in a way OpenCam can't add to. Nothing was saved."
            case .readOnly: return "This file is locked, so it can't be changed."
            case .busy: return "Something else is saving ideas. Try again."
            case .noLocks: return "The disk the ideas are on can't keep two programs apart, so nothing was saved. Use a folder on this Mac."
            case .tooBig: return "That is too long for an idea."
            case .words(let why): return why
            case .taken: return "Files with that name are there already. Nothing was moved."
            case .otherDisk: return "The folders for the stages are on different disks. Put them on the same one to move ideas."
            case .notTrashed(let why): return "Could not move the idea to the Trash: \(why)"
            case .disk(let why): return "Could not save the idea: \(why)"
            }
        }
    }
}

// MARK: The file

extension Idea {
    static let endOfScript = "<!-- end of script -->"
    static let mostBytes = 8 << 20

    struct Parts {
        var thought: Range<Int>, script: Range<Int>?, rest: Range<Int>, level = 2
    }

    static func parts(_ f: MarkdownFile) -> Parts {
        let all = f.body..<max(f.body, f.lines.count)
        guard let (at, level) = all.lazy.compactMap({ i -> (Int, Int)? in
            guard let h = MarkdownFile.heading(MarkdownFile.text(f.lines[i])), h.level <= 3, h.text.lowercased() == "script" else { return nil }
            return (i, h.level)
        }).first else { return Parts(thought: all, script: nil, rest: all.upperBound..<all.upperBound) }
        let after = (at + 1)..<all.upperBound
        if let mark = after.first(where: { MarkdownFile.text(f.lines[$0]).trimmed == endOfScript }) { return Parts(thought: all.lowerBound..<at, script: (at + 1)..<mark, rest: (mark + 1)..<all.upperBound, level: level) }
        let end = after.first { ends(MarkdownFile.text(f.lines[$0]), level) } ?? all.upperBound
        return Parts(thought: all.lowerBound..<at, script: (at + 1)..<end, rest: end..<all.upperBound, level: level)
    }

    /// Whether a line would end a script that has no end mark.
    private static func ends(_ line: String, _ level: Int) -> Bool { (MarkdownFile.heading(line)?.level).map { $0 <= level } ?? false }

    /// The heading that is the title: the first big one above the script, if no field says the title or it says the same.
    private static func titleHeading(_ f: MarkdownFile) -> Int? {
        let range = parts(f).thought
        guard let h = MarkdownFile.bigHeading(range.map { MarkdownFile.text(f.lines[$0]) }), titleField(f).map({ same($0.text, h.text) }) ?? true else { return nil }
        return range.lowerBound + h.at
    }

    private static func titleField(_ f: MarkdownFile) -> (key: String, text: String)? { ["title", "name"].lazy.compactMap { k in f.string(k).map { (k, $0) } }.first }
    private static func same(_ a: String, _ b: String) -> Bool { a.trimmed.compare(b.trimmed, options: .caseInsensitive) == .orderedSame }
    private static func join(_ above: String, _ below: String) -> String { [above, below].filter { !$0.isEmpty }.joined(separator: "\n\n") }

    /// A thought that starts over with the title as its heading says it twice. The title is kept on its own.
    private static func untitled(_ thought: String, _ title: String) -> String {
        let lines = thought.components(separatedBy: "\n")
        guard let h = MarkdownFile.bigHeading(lines), same(h.text, title) else { return thought }
        return join(clean(lines[..<h.at].joined(separator: "\n")), clean(lines[(h.at + 1)...].joined(separator: "\n")))
    }

    /// Puts a thought around the heading that is the title, which stays where it is. What didn't change above or below it stays too.
    private static func put(_ new: String, in f: inout MarkdownFile) {
        let all = parts(f).thought
        guard let h = titleHeading(f) else { return f.replace(all, with: new) }
        let above = all.lowerBound..<h, below = (h + 1)..<all.upperBound
        let a = f.filled(above).map(f.text) ?? "", b = f.filled(below).map(f.text) ?? ""
        if a.isEmpty { return f.replace(below, with: new) }
        if new == a { return f.replace(below, with: "") }
        if new.hasPrefix(a + "\n\n") {
            let rest = String(new.dropFirst(a.count + 2))
            if clean(rest) == rest { return f.replace(below, with: rest) }
        }
        if !b.isEmpty, new.hasSuffix("\n\n" + b) {
            let start = String(new.dropLast(b.count + 2))
            if clean(start) == start, MarkdownFile.bigHeading(start.components(separatedBy: "\n")) == nil { return f.replace(above, with: start) }
        }
        f.replace(below, with: new)
        f.replace(above, with: "")
    }

    /// The file as an idea. The dates are the file's own, for when it says nothing.
    static func read(_ f: MarkdownFile, stage: Stage, file: URL, folder: URL?, born: Date, changed: Date, files: [String] = []) -> Idea {
        let p = parts(f)
        func words(_ r: Range<Int>) -> String { f.filled(r).map(f.text) ?? "" }
        let name = (folder ?? file.deletingPathExtension()).lastPathComponent
        let at = titleHeading(f), heading = at.flatMap { MarkdownFile.heading(MarkdownFile.text(f.lines[$0]))?.text }
        let thought = at.map { join(words(p.thought.lowerBound..<$0), words(($0 + 1)..<p.thought.upperBound)) } ?? words(p.thought)
        return Idea(permanentID: f.string("ftc_id"), stage: stage, file: file, folder: folder,
                    title: titleField(f)?.text ?? heading ?? name,
                    thought: thought, script: p.script.map(words) ?? "", rest: words(p.rest),
                    source: f.string("source"), addedBy: f.string("ftc_added_by"),
                    added: (f.string("ftc_added") ?? f.string("created") ?? f.string("date")).flatMap(date) ?? born, changed: changed,
                    linked: Link.allCases.reduce(into: [:]) { let l = f.list($1.key); if !l.isEmpty { $0[$1] = l } }, files: files)
    }

    static func date(_ s: String) -> Date? {
        if let d = try? Date(s, strategy: .iso8601) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10)))
    }

    /// Makes the change in the file's bytes, and gives it an id if it has none. `name`: its title when the file says none.
    static func apply(_ c: Change, to f: inout MarkdownFile, named name: String, newID: () -> String = Idea.newID) throws {
        if let schema = f.string("ftc_schema"), schema != schemaName { throw Trouble.newer }
        if f.hasForeignFields { throw Trouble.foreign }
        func now(_ f: MarkdownFile) -> Idea { read(f, stage: .idea, file: URL(fileURLWithPath: "/").appendingPathComponent(name + ".md"), folder: nil, born: .distantPast, changed: .distantPast) }
        let was = now(f)
        let title = c.title.map(oneLine), script = c.script.map(clean), source = c.source.map(oneLine).flatMap { $0.isEmpty && was.source == nil && !f.isOdd("source") ? nil : $0 }
        let thought = c.thought.map(clean).map { $0 == was.thought ? $0 : untitled($0, title ?? was.title) }
        if title == "" { throw Trouble.words("An idea needs a title.") }
        // What can't be read can't be put back either.
        if let title, title != was.title, f.isOdd("title") { throw Trouble.odd("title") }
        if source != nil, f.isOdd("source") { throw Trouble.odd("source") }

        // Words take the place of words only for someone who has read them.
        let replaces = [(title, was.title), (thought, was.thought), (script, was.script), (source, was.source ?? "")].contains { new, old in new != nil && new != old && !old.isEmpty }
        if let seen = c.seen { if replaces || (script ?? was.script) != was.script || (thought ?? was.thought) != was.thought || (source ?? was.source) != was.source, seen != was.version { throw Trouble.changed } }
        else if replaces { throw Trouble.needsVersion }

        if let title, title != was.title {
            // Every place that says the title says the new one.
            let heading = titleHeading(f), field = titleField(f)?.key
            if let heading { f.setHeading(heading, title) }
            if field != nil || heading == nil { f.set(field ?? "title", .text(title)) }
        }
        if let source, source != was.source { f.set("source", .text(source)) }
        for kind in Link.allCases {
            let gone = Set((c.remove[kind] ?? []).map(oneLine)), old = was.linked[kind] ?? []
            var new = old.filter { !gone.contains($0) }
            for x in (c.add[kind] ?? []).map(oneLine) where !x.isEmpty && !new.contains(x) { new.append(x) }
            guard new.count <= 500 else { throw Trouble.tooBig }
            if new != old, case nil = f.value(kind.key), f.has(kind.key) { throw Trouble.odd(kind.key) }
            if new != old { f.set(kind.key, new.isEmpty ? nil : .list(new)) }
        }
        if !f.has("ftc_schema") { f.set("ftc_schema", .text(schemaName)) }
        if was.permanentID == nil { f.set("ftc_id", .text(newID())) }

        if let thought, thought != was.thought {
            put(thought, in: &f)
            // A heading in a thought must not become the title of a file that has none.
            let wanted = title ?? was.title
            if now(f).title != wanted, titleField(f) == nil, !f.isOdd("title") { f.set("title", .text(wanted)) }
        }
        if let script, script != was.script {
            guard !script.split(separator: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces) == endOfScript }) else { throw Trouble.words("A script can't have the line \(endOfScript) in it.") }
            if parts(f).script == nil { f.append(["## Script", ""]) }
            f.replace(parts(f).script!, with: script)
            mark(&f, script)
        }

        // What is saved reads back as what was asked for, and the rest as it was. If not, nothing is saved.
        let new = now(f)
        guard new.title == title ?? was.title, new.thought == thought ?? was.thought, new.script == script ?? was.script, new.rest == was.rest, new.source == (source.map { $0.isEmpty ? nil : $0 } ?? was.source), new.permanentID != nil else {
            throw Trouble.words(thought != nil && parts(f).script?.lowerBound != nil && new.thought != thought ? "The thought can't have a heading that only says Script. Give the script by itself." : "That can't be kept in this file without changing something else in it. Nothing was saved.")
        }
    }

    /// A script with headings of its own needs a line that says where it ends.
    private static func mark(_ f: inout MarkdownFile, _ script: String) {
        let p = parts(f), heading = p.script!.lowerBound
        guard script.split(separator: "\n").contains(where: { ends(String($0), p.level) }) else { return }
        let marked = (heading..<f.lines.count).contains { MarkdownFile.text(f.lines[$0]).trimmed == endOfScript }
        guard !marked else { return }
        // Where the lines just written end.
        let count = script.split(separator: "\n", omittingEmptySubsequences: false).count
        let start = (heading..<f.lines.count).first { !MarkdownFile.text(f.lines[$0]).allSatisfy(\.isWhitespace) } ?? heading
        f.insert(endOfScript, at: min(f.lines.count, start + count))
    }

    static func make(title: String, thought: String, script: String, source: String?, addedBy: String?, linked: [Link: [String]], now: Date) throws -> Data {
        var f = MarkdownFile(Data())
        f.set("type", .text("idea"))
        f.set("title", .text(oneLine(title)))
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        f.set("created", .text(day.string(from: now)))
        f.set("ftc_added", .text(now.formatted(.iso8601)))
        if let by = addedBy.map(oneLine), !by.isEmpty { f.set("ftc_added_by", .text(by)) }
        try apply(.init(title: title, thought: thought, script: script, source: source.flatMap { oneLine($0).isEmpty ? nil : $0 }, add: linked), to: &f, named: "")
        return f.data
    }

    package static func newID() -> String { "idea_" + UUID().uuidString.lowercased() }

    private static func oneLine(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { $0.value < 32 || $0.value == 127 || $0.value == 0x2028 || $0.value == 0x2029 ? " " : $0 })).trimmingCharacters(in: .whitespaces)
    }

    /// Text as it reads back: plain line endings, nothing unseen, no empty lines around it.
    package static func clean(_ s: String) -> String {
        let even = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines = String(String.UnicodeScalarView(even.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || $0.value >= 32 && $0.value != 127 })).components(separatedBy: "\n")
        while let l = lines.first, l.allSatisfy(\.isWhitespace) { lines.removeFirst() }
        while let l = lines.last, l.allSatisfy(\.isWhitespace) { lines.removeLast() }
        return lines.joined(separator: "\n")
    }
}
