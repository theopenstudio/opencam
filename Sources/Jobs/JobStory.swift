import Foundation

/// A job's log as one page to read, for the `logs` folder of the person's studio. The job's own files stay the truth: this is made from them.
package enum JobStory {
    static let mark = "made_by: OpenCam"

    package static func text(_ f: JobStore.Found) -> String {
        let job = f.job, steps = job.activity == nil ? JobLog.merged(JobLog.read(f.log).steps) : job.activitySteps
        let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        func line(_ t: String) -> String { t.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        func short(_ t: String) -> String { let t = line(t); return t.count > 400 ? t.prefix(400) + "..." : t }
        func money(_ d: Double) -> String { String(format: "$%.2f", d) }
        var out = ["---", mark, "job: \(job.id)", "state: \(job.state.rawValue)", "date: \(job.created.formatted(day))", "---", "", "# \(line(job.sentence))", ""]
        out.append("- Type: \(job.type)")
        out.append("- Process: \(line(job.process))")
        out.append("- Asked by: \(line(job.by))")
        if let skill = job.skill { out.append("- Skill: \(line(skill.name))") }
        for i in job.inputs { out.append("- Worked from: \(i.kind.rawValue) \(line(i.title ?? i.id ?? i.url.lastPathComponent))") }
        out.append("- Worked for: \(Duration.seconds(job.seconds().rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))")
        if job.costKnown { out.append("- Claude used: \(money(job.money.claude)). Other paid tools: \(money(job.money.paid))") }
        else { out.append("- Cost not reported") }
        let usage = job.usage.isEmpty ? JobUsage.summary(job, steps, raw: f.raw) : job.usage
        for kind in [JobUsage.Kind.tool, .skill] {
            let entries = usage.filter { $0.kind == kind }.map { line($0.label) }
            out.append("- \(kind == .tool ? "Tools" : "Skills"): " + (entries.isEmpty ? "None logged" : entries.joined(separator: ", ")))
        }
        out.append("- Full log: \(f.log.path)")
        if let summary = (job.activity?.result ?? (try? String(contentsOf: f.summary, encoding: .utf8)))?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty { out += ["", "## What came of it", "", summary] }
        if !job.results.isEmpty { out += ["", "## Made", ""] + job.results.map { "- Version \($0.version): \(f.place(of: $0).path)" + ($0.note.map { ". Asked for: \(short($0))" } ?? "") } }
        if let shown = job.shown, !shown.isEmpty { out += ["", "## Found", ""] + shown.map { "- \(line($0.id))" + ($0.start.map { " at \(Int($0)) s" } ?? "") + ($0.note.map { ": \(short($0))" } ?? "") } }
        if !steps.isEmpty { out += ["", "## Steps", ""] }
        for (n, s) in steps.enumerated() {
            var about = [s.at.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(Locale(identifier: "en_GB")))]
            if let t = s.seconds, t >= 1 { about.append("\(Int(t.rounded())) s") }
            if let d = s.dollars { about.append(money(d)) }
            if s.source == .reported { about.append("as Claude says") }
            if s.wrong == true { about.append("didn't work") }
            out.append("\(n + 1). \(short(s.title)) (\(about.joined(separator: ", ")))")
            if [.question, .answer, .note, .said].contains(s.kind), let got = s.got ?? s.asked, !got.isEmpty { out.append("   \(short(got))") }
            if let files = s.files, !files.isEmpty { out.append("   Files: \(files.prefix(20).map(line).joined(separator: ", "))\(files.count > 20 ? " and \(files.count - 20) more" : "")") }
            if let from = s.from, !from.isEmpty { out.append("   From: \(short(from))") }
        }
        return Secrets.strip(out.joined(separator: "\n") + "\n")
    }

    /// Writes it, if the studio is there and what it says is new. A file of that name that isn't the app's stays as it is.
    @discardableResult package static func write(_ f: JobStore.Found, in logs: URL) throws -> Bool {
        let fm = FileManager.default, url = logs.appendingPathComponent(f.id + ".md")
        var isFolder: ObjCBool = false
        // Never made here: a disk that isn't plugged in must not get a folder in its place.
        guard f.job.state.isOver, fm.fileExists(atPath: logs.path, isDirectory: &isFolder), isFolder.boolValue else { return false }
        if let type = (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType {
            guard type == .typeRegular, let old = try? String(contentsOf: url, encoding: .utf8), old.hasPrefix("---\n\(mark)\njob: \(f.id)\n") else { return false }
            let new = text(f)
            guard new != old else { return false }
            try Data(new.utf8).write(to: url, options: .atomic)
            return true
        }
        try Data(text(f).utf8).write(to: url, options: .withoutOverwriting)
        return true
    }
}
