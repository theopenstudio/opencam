import Foundation

/// A step in a job's log, one line of `log.jsonl`. A step that takes a while has two lines with the same `step`: one when it starts, one when it's done.
/// So a job that's cut off still says what it was doing.
package struct JobStep: Codable, Equatable {
    package enum Kind: String, Codable {
        case skill, file, search, command, tool, render, question, answer, note, said, state
    }
    /// Measured: Claude Code or the app saw it. Reported: the skill says so.
    package enum Source: String, Codable { case measured, reported }

    package var step: String
    package var at = Date()
    package var kind: Kind
    package var title: String
    /// What went in, and what came out. Long ones are cut short here, and whole in `raw.jsonl`.
    package var asked: String?
    package var got: String?
    package var seconds: Double?
    package var dollars: Double?
    package var source: Source = .measured
    /// It didn't work.
    package var wrong: Bool?
    /// Still going.
    package var open: Bool?
    /// Files it made, in the job's folder, and where they came from.
    package var files: [String]?
    package var from: String?
    package var tool: String?
    package var location: String?
    package var skill: String?

    package enum CodingKeys: String, CodingKey { case step, at, kind, title, asked = "in", got = "out", seconds, dollars, source, wrong = "failed", open, files, from, tool, location, skill }

    package init(_ kind: Kind, _ title: String, step: String = UUID().uuidString, asked: String? = nil, got: String? = nil, seconds: Double? = nil, dollars: Double? = nil, source: Source = .measured, wrong: Bool? = nil, open: Bool? = nil, files: [String]? = nil, from: String? = nil, tool: String? = nil, location: String? = nil, skill: String? = nil, at: Date = Date()) {
        self.step = step
        self.at = at
        self.kind = kind
        self.title = title
        self.asked = asked
        self.got = got
        self.seconds = seconds
        self.dollars = dollars
        self.source = source
        self.wrong = wrong
        self.open = open
        self.files = files
        self.from = from
        self.tool = tool
        self.location = location
        self.skill = skill
    }

    static let longest = 4000

    /// Without passwords, and not endless.
    func clean() -> JobStep {
        func c(_ t: String?, _ most: Int = JobStep.longest) -> String? {
            t.map { t in
                let t = Secrets.strip(t)
                return t.count > most ? String(t.prefix(most)) + " [cut short]" : t
            }
        }
        var out = self
        out.title = c(title, 300) ?? ""
        out.asked = c(asked)
        out.got = c(got)
        out.from = c(from, 1000)
        out.tool = c(tool, 160)
        out.location = c(location, 1000)
        out.skill = c(skill, 160)
        out.files = files?.prefix(200).map { Secrets.strip($0) }
        return out
    }
}

/// Files that only grow, a line at a time. Each line is on the disk before the next thing happens.
package enum JobLines {
    /// Never through a link, so this can't be pointed at something else.
    package static func add(_ line: Data, to url: URL) throws {
        let file = open(url.path, O_RDWR | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard file >= 0 else { throw JobTrouble("The job's log can't be written: \(String(cString: strerror(errno))).") }
        defer { close(file) }
        flock(file, LOCK_EX)
        var out = Data(line.filter { $0 != 10 })
        // The last one was cut off halfway. It stays, and this one starts on its own line.
        let size = lseek(file, 0, SEEK_END)
        var last: UInt8 = 10
        if size > 0, pread(file, &last, 1, size - 1) == 1, last != 10 { out.insert(10, at: 0) }
        out.append(10)
        try out.withUnsafeBytes { bytes in
            var done = 0
            while done < bytes.count {
                let n = write(file, bytes.baseAddress! + done, bytes.count - done)
                if n < 0, errno == EINTR { continue }
                guard n > 0 else { throw JobTrouble("The job's log can't be written: \(String(cString: strerror(errno))).") }
                done += n
            }
        }
    }

    /// Whole lines from here on, and where to go on next time.
    package static func read(_ url: URL, from: UInt64 = 0) -> (lines: [Data], next: UInt64) {
        guard let file = try? FileHandle(forReadingFrom: url) else { return ([], from) }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        let start = size < from ? 0 : from  // another file is there now
        guard size > start, (try? file.seek(toOffset: start)) != nil, let data = try? file.readToEnd(), let end = data.lastIndex(of: 10) else { return ([], start) }
        return (data[...end].split(separator: 10).map { Data($0) }, start + UInt64(data.distance(from: data.startIndex, to: end)) + 1)
    }
}

package enum JobLog {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .custom { date, to in
            var c = to.singleValueContainer()
            try c.encode(format(date))
        }
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { from in
            let text = try from.singleValueContainer().decode(String.self)
            guard let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) else { throw DecodingError.dataCorrupted(.init(codingPath: from.codingPath, debugDescription: "Not a date")) }
            return date
        }
        return d
    }

    private static func format(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }

    package static func add(_ step: JobStep, to url: URL) throws { try JobLines.add(encoder().encode(step.clean()), to: url) }

    /// A line that can't be read is left out. It's still in the file.
    package static func read(_ url: URL, from: UInt64 = 0) -> (steps: [JobStep], next: UInt64) {
        let (lines, next) = JobLines.read(url, from: from), d = decoder()
        return (lines.compactMap { try? d.decode(JobStep.self, from: $0) }, next)
    }

    /// One for each step, in the order they started: the second line fills in what the first didn't know yet.
    package static func merged(_ lines: [JobStep], into old: [JobStep] = []) -> [JobStep] {
        var out = old, place = Dictionary(old.enumerated().map { ($1.step, $0) }, uniquingKeysWith: { $1 })
        for l in lines {
            guard let n = place[l.step] else {
                place[l.step] = out.count
                out.append(l)
                continue
            }
            var s = l
            s.at = out[n].at
            s.asked = l.asked ?? out[n].asked
            s.got = l.got ?? out[n].got
            s.files = l.files ?? out[n].files
            s.from = l.from ?? out[n].from
            s.tool = l.tool ?? out[n].tool
            s.location = l.location ?? out[n].location
            s.skill = l.skill ?? out[n].skill
            out[n] = s
        }
        return out
    }
}
