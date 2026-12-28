import Foundation

/// One entry per distinct tool or skill and location. A reported use is kept apart
/// from an observed call, even when their names match.
package struct JobUsage: Codable, Equatable, Hashable {
    package enum Kind: String, Codable { case tool, skill }
    package let kind: Kind
    package let name: String
    package let location: String
    package let reported: Bool

    package var label: String { name + " · " + location + (reported ? " (reported)" : "") }

    /// Count jobs, even when one job called the same tool several times.
    package static func counts(_ jobs: [Job]) -> [(entry: Self, count: Int)] {
        var counts: [Self: Int] = [:]
        for job in jobs {
            for entry in Set(job.usage) { counts[entry, default: 0] += 1 }
        }
        return counts.map { (entry: $0.key, count: $0.value) }.sorted {
            $0.count == $1.count ? $0.entry.label < $1.entry.label : $0.count > $1.count
        }
    }

    package static func summary(_ job: Job, _ steps: [JobStep], raw: URL? = nil) -> [Self] {
        var out: [Self] = []
        func add(_ kind: Kind, _ name: String, _ whereUsed: String, reported: Bool = false) {
            let clean = Secrets.strip(name).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            let item = Self(kind: kind, name: clean, location: Secrets.strip(whereUsed), reported: reported)
            if !out.contains(item) { out.append(item) }
        }
        // Older steps lack the name that was passed to log_step. Only recover
        // names from calls, never from the list of tools available at startup.
        var steps = steps
        if let raw, !job.outside, job.activity == nil, job.state.isOver {
            steps += recordedCalls(raw)
        }
        if let a = job.activity { add(.tool, a.tool, a.location) }
        else if job.outside { add(.tool, job.by, "Outside session", reported: true) }
        else if job.session != nil || job.money.claude > 0 || steps.contains(where: { $0.tool != nil && $0.source == .measured }) {
            add(.tool, "Claude Code", "Third party · Anthropic")
        }
        for s in steps {
            let reported = s.source == .reported
            if let source = s.from, let host = URLComponents(string: source)?.host, !host.isEmpty, s.kind == .tool {
                add(.tool, host, "Third party · web", reported: reported)
            }
            if let tool = s.tool {
                if tool.hasPrefix(ClaudeStream.server) {
                    add(.tool, String(tool.dropFirst(ClaudeStream.server.count)), "OpenCam", reported: reported)
                } else {
                    let whereUsed = reported ? "Third party" : location(tool)
                    add(.tool, tool, s.location ?? whereUsed, reported: reported)
                }
            }
            if s.tool == "Bash", let first = s.asked?.split(whereSeparator: \.isWhitespace).first,
               first.range(of: #"^[a-zA-Z0-9._/+~-]+$"#, options: .regularExpression) != nil {
                let path = String(first), name = (path as NSString).lastPathComponent
                add(.tool, name, path.contains("/") ? path : "On this Mac · shell command")
            }
            if let skill = s.skill {
                add(.skill, skill, s.location ?? s.from ?? "Location unknown", reported: reported)
            } else if s.kind == .skill, let path = s.asked, path.hasSuffix("/SKILL.md") {
                let folder = (path as NSString).deletingLastPathComponent
                add(.skill, (folder as NSString).lastPathComponent, folder, reported: reported)
            } else if s.kind == .skill, reported {
                add(.skill, s.title, s.location ?? s.from ?? "Location unknown", reported: true)
            }
        }
        if let skill = job.skill, !out.contains(where: { $0.kind == .skill && $0.name == skill.name && (skill.folder == nil || $0.location == skill.folder) }) {
            add(.skill, skill.name, skill.folder ?? "Location unknown", reported: job.outside)
        }
        for c in job.clips ?? [] { add(.tool, c.tool, c.tool.contains("KIE") ? "Third party · kie.ai" : "Third party") }
        return out
    }

    private static func location(_ tool: String) -> String {
        if ["WebSearch", "web_search", "WebFetch"].contains(tool) { return "Third party · Anthropic" }
        return tool.hasPrefix("mcp__") ? "Third party" : "Claude Code · Mac"
    }

    /// Stream the raw file one line at a time. Only names and locations survive.
    private static func recordedCalls(_ raw: URL) -> [JobStep] {
        let fd = open(raw.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return [] }
        guard let file = fdopen(fd, "r") else { close(fd); return [] }
        defer { fclose(file) }
        var line: UnsafeMutablePointer<CChar>?, size = 0, calls: [JobStep] = [], seen = Set<String>()
        defer { free(line) }
        while true {
            let n = getline(&line, &size, file)
            guard n > 0, let line else { break }
            guard n < 4_000_000, strstr(line, "tool_use") != nil,
                  let message = (try? JSONSerialization.jsonObject(with: Data(bytes: line, count: n))) as? [String: Any],
                  message["type"] as? String == "assistant", let body = message["message"] as? [String: Any],
                  let blocks = body["content"] as? [[String: Any]] else { continue }
            for block in blocks where ["tool_use", "server_tool_use"].contains(block["type"] as? String ?? "") {
                guard let name = block["name"] as? String else { continue }
                if seen.insert(name).inserted { calls.append(.init(.tool, "", tool: name)) }
                if name == ClaudeStream.server + "log_step", let input = block["input"] as? [String: Any] {
                    let tool = input["tool"] as? String, skill = input["skill"] as? String
                    guard tool != nil || skill != nil else { continue }
                    calls.append(.init(.tool, "", source: .reported, tool: tool, location: input["location"] as? String, skill: skill).clean())
                }
            }
        }
        return calls
    }
}

package extension Job {
    var process: String {
        if let activity { return activity.process }
        if isFromOverlays || overlays != nil { return "Overlays" }
        if sentence.hasPrefix("Make one B-roll clip with AI:") || sentence.hasPrefix("Make another B-roll clip with AI:") || clips?.isEmpty == false { return "AI clip" }
        if outside { return "Outside session" }
        return skill == nil ? "Background job" : "Skill"
    }

    var type: String {
        if let a = activity { return a.location == "On this Mac" ? "On this Mac" : "Third-party AI" }
        return outside ? "Outside session" : "Background"
    }

    var skillsUsed: Set<String> { Set(usage.filter { $0.kind == .skill }.map(\.name) + [skill?.name].compactMap { $0 }) }
    var toolsUsed: Set<String> { Set(usage.filter { $0.kind == .tool }.map(\.name)) }
    var canContinue: Bool { activity == nil && !outside && (state == .stopped || state == .failed) }
    /// A feature's run stops only in the app that runs it.
    var canStop: Bool { activity.map { $0.stops == true && $0.pid == getpid() && state == .working } ?? !state.isOver }
    /// It made takes to record, and they can be shown.
    var hasTakesToRecord: Bool { (activity?.toRecord ?? 0) > 0 }
    var costKnown: Bool { activity == nil || activity?.dollars != nil }
}
