import Foundation

/// Reads what Claude Code says while it works (`--output-format stream-json`), a line at a time, and makes steps of it that a person can read.
package struct ClaudeStream {
    package enum Event: Equatable {
        case session(String)
        case step(JobStep)
        /// An answer as it is being written, all of it so far. Only when Claude Code was asked for parts.
        case words(String)
        /// It's done. `wrong`: what went wrong, in its words.
        case end(text: String, wrong: String?, dollars: Double, seconds: Double)
    }

    private struct Open { var step: JobStep, since: Date }
    private var open: [String: Open] = [:]
    private var partial = ""
    /// To show paths from there.
    private let folders: [String]
    private let skill: Job.Skill?

    package init(folder: URL, skill: Job.Skill? = nil) {
        folders = [JobSandbox.real(folder) ?? folder.path, folder.path, folder.standardizedFileURL.path].map { $0 + "/" }
        self.skill = skill
    }

    /// Tools that write their own steps, with more to say.
    static let own: Set<String> = ["log_step", "may_spend", "ask_person", "finish_job"]
    package static let server = "mcp__opencam__"

    package mutating func read(_ line: Data, now: Date = Date()) -> [Event] {
        guard let all = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let type = all["type"] as? String else { return [] }
        switch type {
        case "system": return (all["subtype"] as? String == "init" ? all["session_id"] as? String : nil).map { [.session($0)] } ?? []
        case "assistant": return blocks(all).compactMap { said($0, now) }
        case "stream_event":
            let e = all["event"] as? [String: Any] ?? [:], delta = e["delta"] as? [String: Any]
            if e["type"] as? String == "message_start" { partial = "" }
            guard e["type"] as? String == "content_block_delta", delta?["type"] as? String == "text_delta", let more = delta?["text"] as? String, !more.isEmpty else { return [] }
            partial += more
            return [.words(partial)]
        case "user": return blocks(all).compactMap { answered($0, now) }
        case "result":
            let text = all["result"] as? String ?? "", bad = all["is_error"] as? Bool == true || (all["subtype"] as? String).map { $0 != "success" } ?? false
            let why = text.isEmpty ? (all["errors"] as? [String])?.first ?? (all["subtype"] as? String ?? "").replacingOccurrences(of: "_", with: " ") : text
            func number(_ key: String) -> Double { ((all[key] as? NSNumber)?.doubleValue).map { $0.isFinite && $0 > 0 ? $0 : 0 } ?? 0 }
            return [.end(text: text, wrong: bad ? why : nil, dollars: number("total_cost_usd"), seconds: number("duration_ms") / 1000)]
        default: return []
        }
    }

    /// What was still going when it ended.
    package mutating func rest(now: Date = Date()) -> [JobStep] {
        defer { open = [:] }
        return open.values.map { o in
            var s = o.step
            s.open = nil
            s.wrong = true
            s.got = "It was stopped before it was done."
            s.seconds = now.timeIntervalSince(o.since)
            return s
        }
    }

    private func blocks(_ all: [String: Any]) -> [[String: Any]] { (all["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] }

    private mutating func said(_ b: [String: Any], _ now: Date) -> Event? {
        switch b["type"] as? String {
        case "text":
            let text = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .step(.init(.said, Self.first(text), got: text.contains("\n") || text.count > 160 ? text : nil, at: now))
        case "tool_use", "server_tool_use":
            guard let id = b["id"] as? String, let tool = b["name"] as? String else { return nil }
            if tool.hasPrefix(Self.server), Self.own.contains(String(tool.dropFirst(Self.server.count))) { return nil }
            let step = describe(tool, b["input"] as? [String: Any] ?? [:], id, now)
            open[id] = .init(step: step, since: now)
            return .step(step)
        default: return nil
        }
    }

    private mutating func answered(_ b: [String: Any], _ now: Date) -> Event? {
        guard (b["type"] as? String)?.hasSuffix("tool_result") == true, let id = b["tool_use_id"] as? String, let o = open.removeValue(forKey: id) else { return nil }
        var s = o.step
        s.open = nil
        s.seconds = now.timeIntervalSince(o.since)
        s.got = Self.text(b["content"])
        if b["is_error"] as? Bool == true { s.wrong = true }
        return .step(s)
    }

    private static func text(_ any: Any?) -> String {
        if let t = any as? String { return t }
        return (any as? [[String: Any]] ?? []).map { $0["text"] as? String ?? "[\($0["type"] as? String ?? "something")]" }.joined(separator: "\n")
    }

    static func first(_ text: String, _ most: Int = 160) -> String {
        let line = text.split(separator: "\n").first.map(String.init) ?? text
        return line.count > most ? String(line.prefix(most - 3)) + "..." : line
    }

    /// In the job's folder. Claude says it either way.
    private func inside(_ path: String) -> String? {
        if !path.hasPrefix("/") { return path.isEmpty || path.hasPrefix("..") || path.hasPrefix("~") ? nil : path }
        return folders.first(where: path.hasPrefix).map { String(path.dropFirst($0.count)) }
    }

    private func short(_ path: String) -> String { inside(path) ?? (path as NSString).lastPathComponent }

    private func describe(_ tool: String, _ input: [String: Any], _ id: String, _ now: Date) -> JobStep {
        func s(_ key: String) -> String { input[key] as? String ?? "" }
        func n(_ key: String) -> Int { (input[key] as? [Any])?.count ?? 0 }
        func step(_ kind: JobStep.Kind, _ title: String, _ asked: String? = nil, files: [String]? = nil) -> JobStep { .init(kind, title, step: id, asked: asked, open: true, files: files, tool: tool, at: now) }
        func parts(_ k: Int) -> String { k == 1 ? "1 part" : "\(k) parts" }
        let path = s("file_path"), mine = inside(path).map { [$0] }
        switch tool {
        case "Skill":
            var use = step(.skill, "Used the skill " + s("skill"))
            use.skill = s("skill")
            return use
        case "Read":
            if path.hasSuffix("/SKILL.md") { return step(.skill, "Read the skill \(((path as NSString).deletingLastPathComponent as NSString).lastPathComponent)", path) }
            if let f = skill?.folder, path.hasPrefix(f + "/") { return step(.skill, "Read \(short(path)) of the skill", path) }
            return step(.file, "Read \(short(path))", path)
        case "Write": return step(.file, "Wrote \(short(path))", s("content"), files: mine)
        case "Edit", "MultiEdit", "NotebookEdit": return step(.file, "Changed \(short(path))", s("new_string"), files: mine)
        case "Glob", "Grep": return step(.search, "Looked for \u{201C}\(Self.first(s("pattern"), 80))\u{201D}", [s("pattern"), s("path")].filter { !$0.isEmpty }.joined(separator: "\nin "))
        case "WebSearch", "web_search": return step(.search, "Searched the web for \u{201C}\(Self.first(s("query"), 80))\u{201D}", s("query"))
        case "Bash":
            let command = s("command"), about = s("description")
            return step(Self.isRender(command) ? .render : .command, about.isEmpty ? "Ran \(Self.first(command, 100))" : Self.first(about), command)
        default:
            guard tool.hasPrefix(Self.server) else { return step(.tool, "Used \(tool)", Self.json(input)) }
            let name = String(tool.dropFirst(Self.server.count)), take = s("take").split(separator: "/").last.map(String.init) ?? "", of = take.isEmpty ? "" : " of \(take)"
            func clips(_ k: Int) -> String { k == 1 ? "1 clip" : "\(k) clips" }
            if name == "search_footage" {
                let words = Self.first(s("query"), 80), section = Self.first(s("section"), 40)
                return step(.search, words.isEmpty ? section.isEmpty ? "Looked through your footage" : "Looked through \(section) in your footage" : "Searched your footage for \u{201C}\(words)\u{201D}", Self.json(input))
            }
            let titles: [String: String] = [
                "list_projects": "Looked at your projects", "list_takes": "Looked at your takes", "get_transcript": "Read the transcript" + of, "suggest_cuts": "Suggested cutting \(parts(n("cuts")))",
                "apply_cuts": "Cut \(parts(n("cuts")))", "restore": "Put back \(parts(n("parts")))", "add_stars": "Marked good moments", "rename_take": "Renamed the take", "get_notes": "Read your notes", "add_note": "Wrote a note on the picture",
                "get_color": "Looked at the color", "set_color": "Changed the color", "get_job": "Looked at this job", "list_jobs": "Looked at your jobs",
                "get_layers": "Looked at what lies over the take", "set_layers": n("layers") == 0 ? "Took its layers off the take" : "Laid \(n("layers") == 1 ? "1 layer" : "\(n("layers")) layers") over the take",
                "list_versions": "Looked at the take's versions", "place_captions": "Placed the captions", "check_layers": "Looked at its overlays on your video", "capture_post": "Took a picture of a post or page", "get_gif": "Looked for a GIF", "find_sound": "Looked for a sound", "download": "Got something from the web",
                "make_clip": "Asked for a clip made with AI", "show_clips": "Showed you \(clips(n("clips")))", "list_ideas": "Looked at your ideas", "get_idea": "Read one of your ideas",
            ]
            return step(.command, titles[name] ?? "Used \(name.replacingOccurrences(of: "_", with: " "))", Self.json(input))
        }
    }

    private static func json(_ value: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func isRender(_ command: String) -> Bool {
        command.range(of: #"(^|[\s;&|(/])(ffmpeg|hyperframes\s+render|remotion\s+render|blender|melt|HandBrakeCLI)(\s|$)|\brender\b"#, options: .regularExpression) != nil
    }
}
