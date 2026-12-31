import Editing
import Foundation

/// Claude through Claude Code, the program, with the person's own Claude plan instead of a key. It gets text on its input, and may use no tools.
package enum ClaudeCode {
    /// Answers with JSON that fits the schema.
    package typealias Run = @Sendable (_ system: String, _ text: String, _ schema: String) async throws -> Data

    /// Where it's installed. Apps aren't told, so this looks in the usual places.
    package static var program: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    /// Which model Claude Code uses: "opus", "sonnet" or "haiku".
    package static let models = ["opus", "sonnet", "haiku"]
    package static var model: String {
        let picked = UserDefaults.standard.string(forKey: "claudeModel") ?? ""
        return models.contains(picked) ? picked : "opus"
    }

    package static func arguments(system: String, schema: String, model: String = "opus", effort: String? = nil) -> [String] {
        ["-p", "--safe-mode", "--tools", "", "--strict-mcp-config", "--no-session-persistence", "--model", model] + (effort.map { ["--effort", $0] } ?? [])
            + ["--output-format", "json", "--json-schema", schema, "--system-prompt", system]
    }

    /// "--effort" is only passed if this version of Claude Code has it.
    package static func hasEffort(_ help: String) -> Bool { help.contains("--effort") }

    private static let effortLock = NSLock()
    nonisolated(unsafe) private static var effortKnown: Bool?

    package static func effort(_ program: URL) async -> String? {
        let known = effortLock.withLock { effortKnown }
        if let known { return known ? "high" : nil }
        let help = (try? await output(of: program, ["--help"], limit: 20)).map { String(decoding: $0.data, as: UTF8.self) } ?? ""
        let has = hasEffort(help)
        if !help.isEmpty { effortLock.withLock { effortKnown = has } }
        return has ? "high" : nil
    }

    /// What ran last, for the log.
    package static var last: (model: String, effort: String?)? { get { effortLock.withLock { ran } } set { effortLock.withLock { ran = newValue } } }
    nonisolated(unsafe) private static var ran: (model: String, effort: String?)?

    package static func answer(_ data: Data) throws -> Data {
        guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Trouble("Claude Code gave no answer. Open it in Terminal to check that it works.") }
        if all["is_error"] as? Bool == true {
            let why = all["result"] as? String ?? ""
            if why.localizedCaseInsensitiveContains("login") || why.localizedCaseInsensitiveContains("authenticat") { throw Trouble("Claude Code isn't signed in. Open Terminal, type claude, and sign in.") }
            throw Trouble("Claude Code said: " + (why.isEmpty ? "that didn't work." : String(why.prefix(200))))
        }
        guard let good = all["structured_output"], JSONSerialization.isValidJSONObject(good), let out = try? JSONSerialization.data(withJSONObject: good) else { throw Trouble("Claude's answer couldn't be read. Try again.") }
        return out
    }

    /// A key in the environment would be charged instead of the plan.
    package static func environment(_ now: [String: String]) -> [String: String] {
        var out = now.filter { !$0.key.hasPrefix("ANTHROPIC_") && !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("OPENAI_") && $0.key != "CODEX_API_KEY" }
        out["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
        return out
    }

    private final class Started: @unchecked Sendable {
        let process = Process()
        private let lock = NSLock()
        private var stopped = false
        func start() throws {
            try lock.withLock {
                if stopped { throw CancellationError() }
                try process.run()
            }
        }
        func stop() {
            lock.withLock {
                stopped = true
                if process.isRunning { process.terminate() }
            }
        }
    }

    /// What a program prints, and how it ended. It's stopped when the task is, or after some minutes.
    package static func output(of program: URL, _ arguments: [String], input: Data = Data(), limit: Double = 600) async throws -> (data: Data, status: Int32, errors: Data) {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("ftc-" + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        // Files, because a full pipe would stop it.
        let from = dir.appendingPathComponent("in"), to = dir.appendingPathComponent("out"), problems = dir.appendingPathComponent("err")
        try input.write(to: from)
        try Data().write(to: to)
        try Data().write(to: problems)
        let started = Started(), p = started.process, work = dir.appendingPathComponent("empty")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        p.executableURL = program
        p.arguments = arguments
        p.currentDirectoryURL = work
        p.environment = environment(ProcessInfo.processInfo.environment)
        p.standardInput = try FileHandle(forReadingFrom: from)
        p.standardOutput = try FileHandle(forWritingTo: to)
        p.standardError = try FileHandle(forWritingTo: problems)
        let late = Task {
            try await Task.sleep(for: .seconds(limit))
            started.stop()
        }
        defer { late.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                p.terminationHandler = { _ in done.resume() }
                do { try started.start() } catch {
                    p.terminationHandler = nil
                    done.resume(throwing: error)
                }
            }
        } onCancel: { started.stop() }
        try Task.checkCancellation()
        return (try Data(contentsOf: to), p.terminationStatus, (try? FileHandle(forReadingFrom: problems).read(upToCount: 65_536)) ?? Data())
    }

    package static let run: Run = run(model: nil)

    /// With this model: "opus", "sonnet" or "haiku". nil or another name: the one picked before models were picked for each feature.
    package static func run(model picked: String?) -> Run {
        { system, text, schema in
        guard let program else { throw Trouble("Claude Code isn't on this Mac. Install it, or pick something else in the AI settings.") }
        let model = picked.flatMap { models.contains($0) ? $0 : nil } ?? model, effort = await effort(program)
        let out = try await output(of: program, arguments(system: system, schema: schema, model: model, effort: effort), input: Data(text.utf8), limit: 1200)
        effortLock.withLock { ran = (model, effort) }
        return try answer(out.data)
        }
    }

    /// Starts it once, with no tools and nothing to do, so that it renews its sign-in if that has run out. It waits, so never call it on the main thread. false: it isn't signed in.
    package static func renewed(_ program: URL?) -> Bool {
        guard let program else { return false }
        final class Box: @unchecked Sendable { var good = false }
        let box = Box(), done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            let schema = #"{"type":"object","properties":{"ok":{"type":"boolean"}},"required":["ok"]}"#
            guard let out = try? await output(of: program, arguments(system: "Answer ok: true.", schema: schema, model: "haiku"), input: Data("ok?".utf8), limit: 60), out.status == 0 else { return }
            box.good = (try? answer(out.data)) != nil
        }
        done.wait()
        return box.good
    }

    // MARK: What it's asked

    private struct Cuts: Decodable { let cuts: [Tidy.Pick] }

    package static func find(_ wish: String, in lines: [Tidy.Line], limit: Int = 200_000, run: Run, guide: AIGuide? = nil, progress: @Sendable (Double) async -> Void) async throws -> [Tidy.Pick] {
        var out: [Tidy.Pick] = []
        let chunks = Tidy.chunks(lines, limit: limit), schema = String(decoding: try JSONSerialization.data(withJSONObject: Claude.schema), as: UTF8.self)
        for (n, r) in chunks.enumerated() {
            let data = try await run(Claude.system(wish, guide: guide), Claude.text(lines, r, wish), schema)
            guard let all = try? JSONDecoder().decode(Cuts.self, from: data) else { throw Trouble("The answer couldn't be read. Try again.") }
            out += all.cuts.filter { r.contains($0.first) && r.contains($0.last) }
            await progress(Double(n + 1) / Double(chunks.count))
        }
        return out
    }
}
