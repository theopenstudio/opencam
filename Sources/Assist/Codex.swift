import Editing
import Foundation

/// ChatGPT through Codex, OpenAI's program, with the person's own ChatGPT plan instead of a key. It gets text on its input, and its tools are off.
package enum Codex {
    package static var program: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", "\(home)/.local/bin/codex", "\(home)/.npm-global/bin/codex"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    /// What the settings call letting Codex pick.
    package static let best = "Best available"
    static let effort = "high"

    package static func arguments(schema: URL, model: String? = nil) -> [String] {
        var out = ["exec", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check", "--sandbox", "read-only", "--color", "never"]
        if let model { out += ["-m", model] }
        out += ["-c", "model_reasoning_effort=\"\(effort)\""]
        let off = ["shell_tool", "unified_exec", "apps", "plugins", "hooks", "memories", "multi_agent", "image_generation", "view_image", "skill_search"]
        for feature in off { out += ["-c", "features.\(feature)=false"] }
        out += ["-c", "web_search=\"disabled\"", "--output-schema", schema.path, "-"]
        return out
    }

    package static func answer(_ data: Data, status: Int32) throws -> Data {
        guard status == 0 else { throw Trouble("ChatGPT didn't answer. Your plan's limit may be reached, or Codex isn't signed in. To sign in, open Terminal and type codex login.") }
        guard (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else { throw Trouble("ChatGPT's answer couldn't be read. Try again.") }
        return data
    }

    // MARK: Models

    package struct Model: Equatable, Sendable {
        package let slug: String
        package let efforts: [String]
    }

    private struct Listed: Decodable {
        struct One: Decodable { struct Level: Decodable { let effort: String }; let slug: String; let visibility: String?; let supported_reasoning_levels: [Level]? }
        let models: [One]
    }

    /// From `codex debug models`: the ones that are offered, best first.
    package static func models(_ data: Data) -> [Model] {
        ((try? JSONDecoder().decode(Listed.self, from: data))?.models ?? []).filter { $0.visibility == "list" }
            .map { Model(slug: $0.slug, efforts: ($0.supported_reasoning_levels ?? []).map(\.effort)) }
    }

    /// The model named at the top of the person's own Codex settings, which is the one they'd expect. Only that line is read.
    package static func configured(file: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/config.toml")) -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("[") { break }
            guard l.hasPrefix("model"), let eq = l.firstIndex(of: "=") else { continue }
            guard l[..<eq].trimmingCharacters(in: .whitespaces) == "model" else { continue }
            let value = l[l.index(after: eq)...].split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0].trimmingCharacters(in: .whitespaces)
            let name = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            return name.isEmpty ? nil : name
        }
        return nil
    }

    /// What Codex prints about itself before it answers. Nothing else of what it prints is kept.
    package static func header(_ errors: Data) -> (model: String?, effort: String?) {
        var model: String?, effort: String?
        for line in String(decoding: errors, as: UTF8.self).split(separator: "\n") {
            let l = line.trimmingCharacters(in: .whitespaces)
            if model == nil, l.lowercased().hasPrefix("model:") { model = clean(l.dropFirst(6)) }
            if effort == nil, l.lowercased().hasPrefix("reasoning effort:") { effort = clean(l.dropFirst(17)) }
        }
        return (model, effort)
    }

    private static func clean(_ text: Substring) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 60, t.allSatisfy({ $0.isLetter || $0.isNumber || "-._:/ ".contains($0) }) else { return nil }
        return t
    }

    /// Codex says the model can't be used.
    package static func refused(_ out: (data: Data, status: Int32, errors: Data)) -> Bool {
        guard out.status != 0 else { return false }
        let all = String(decoding: out.errors + out.data, as: UTF8.self)
        return all.contains("model_not_found") || all.contains("is not supported")
    }

    /// What it remembers while the app runs.
    package final class Memory: @unchecked Sendable {
        package static let shared = Memory()
        private let lock = NSLock()
        private var refused = Set<String>(), list: [Model]?, ran: (model: String?, effort: String?)?, said: String?
        package init() {}

        func isRefused(_ m: String) -> Bool { lock.withLock { refused.contains(m) } }
        func refuse(_ m: String) { lock.withLock { _ = refused.insert(m) } }
        var listed: [Model]? { get { lock.withLock { list } } set { lock.withLock { list = newValue } } }
        package var last: (model: String?, effort: String?)? { get { lock.withLock { ran } } set { lock.withLock { ran = newValue } } }
        func tell(_ text: String) { lock.withLock { if said == nil { said = text } } }
        /// Said once, to the person.
        package func notice() -> String? { lock.withLock { defer { said = nil }; return said } }
    }

    package struct Exec: Sendable {
        package var run: @Sendable (_ arguments: [String], _ input: Data) async throws -> (data: Data, status: Int32, errors: Data)
        package var list: @Sendable () async -> [Model]

        package init(run: @escaping @Sendable (_ arguments: [String], _ input: Data) async throws -> (data: Data, status: Int32, errors: Data), list: @escaping @Sendable () async -> [Model]) {
            self.run = run
            self.list = list
        }
    }

    /// The models Codex offers, asked once while the app runs. Empty if it can't be asked.
    package static func listed(_ memory: Memory = .shared) async -> [Model] {
        if let known = memory.listed { return known }
        guard let program, let out = try? await ClaudeCode.output(of: program, ["debug", "models"], limit: 30), out.status == 0 else { return [] }
        let all = models(out.data)
        if !all.isEmpty { memory.listed = all }
        return all
    }

    /// `choice` is a model's name, or `best`. `config` is the model in the person's own Codex settings.
    package static func make(exec: Exec, choice: @escaping @Sendable () -> String, config: @escaping @Sendable () -> String?, memory: Memory = .shared) -> ClaudeCode.Run {
        { system, text, schema in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("ftc-\(UUID().uuidString).json")
            try Data(schema.utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            let input = Data((system + "\n\n" + text).utf8)

            func attempt(_ model: String?) async throws -> (data: Data, status: Int32, errors: Data) {
                let out = try await exec.run(arguments(schema: file, model: model), input)
                if refused(out), let model { memory.refuse(model) }
                if out.status == 0 {
                    let h = header(out.errors)
                    memory.last = (h.model ?? model, h.effort ?? effort)
                }
                return out
            }

            let picked = choice()
            var out: (data: Data, status: Int32, errors: Data)
            if picked == best {
                let first = config().flatMap { memory.isRefused($0) ? nil : $0 }
                if let first {
                    out = try await attempt(first)
                    if refused(out) {
                        let other = await exec.list().first { $0.slug != first && !memory.isRefused($0.slug) }?.slug
                        if let other {
                            memory.tell("Codex wouldn't use \(first), so \(other) read it. Updating Codex may help.")
                            out = try await attempt(other)
                        }
                        if refused(out) { out = try await attempt(nil) }
                    }
                } else {
                    // Nothing in their settings, or it was refused before: the best one Codex offers.
                    let all = await exec.list().filter { !memory.isRefused($0.slug) }
                    out = try await attempt(all.first?.slug)
                    if refused(out) { out = try await attempt(nil) }
                }
            } else {
                out = try await attempt(memory.isRefused(picked) ? nil : picked)
                if refused(out) { out = try await attempt(nil) }
            }
            if out.status != 0, AIRoute.limited(String(decoding: out.errors, as: UTF8.self)) {
                throw Trouble("ChatGPT reached its usage limit.")
            }
            return try answer(out.data, status: out.status)
        }
    }

    static let real = Exec(
        run: { arguments, input in
            guard let program else { throw Trouble("Codex isn't on this Mac. Install it, or pick something else in the AI settings.") }
            return try await ClaudeCode.output(of: program, arguments, input: input, limit: 1200)
        },
        list: { await listed() })

    package static let run: ClaudeCode.Run = run(model: nil)

    /// With this model, or `best`. nil: the one picked before models were picked for each feature.
    package static func run(model: String?) -> ClaudeCode.Run {
        make(exec: real, choice: { model ?? UserDefaults.standard.string(forKey: "codexModel") ?? best }, config: { configured() })
    }
}
