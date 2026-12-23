import Assist
import Foundation

/// A program that can be let in. Connecting adds one entry to its settings, and only when the person clicks.
enum AgentClient: String, CaseIterable {
    case code, app

    static let entry = "opencam"
    /// Its name until 1.71.
    static let oldEntry = "free-the-cam"

    var label: String { self == .code ? "Claude Code" : "Claude app" }

    /// Where it keeps its settings.
    var file: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return self == .code ? home.appendingPathComponent(".claude.json") : home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }

    var isInstalled: Bool { self == .code ? ClaudeCode.program != nil : FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) }

    /// The program it starts now. nil: it isn't connected.
    static func connected(_ data: Data, as entry: String = entry) -> String? {
        let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return ((all?["mcpServers"] as? [String: Any])?[entry] as? [String: Any])?["command"] as? String
    }

    var connected: String? { (try? Data(contentsOf: file)).flatMap { Self.connected($0) } }
    private var connectedBefore: String? { (try? Data(contentsOf: file)).flatMap { Self.connected($0, as: Self.oldEntry) } }

    /// A program connected under the old name starts this app's again, under the new one. One the person never connected is left alone.
    static func moveOver(to program: String) async {
        guard FileManager.default.isExecutableFile(atPath: program) else { return }
        for client in allCases where client.connectedBefore != nil { try? await client.set(program) }
    }

    /// The settings with our entry, or without it. Everything else stays.
    static func changed(_ data: Data?, program: String?) throws -> Data {
        var all: [String: Any] = [:]
        if let data, !data.allSatisfy({ $0 == 10 || $0 == 13 || $0 == 32 }) {
            guard let there = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Trouble("Claude's settings file can't be read, so nothing was changed.") }
            all = there
        }
        if let old = all["mcpServers"], !(old is [String: Any]) { throw Trouble("Claude's settings file isn't what was expected, so nothing was changed.") }
        var servers = all["mcpServers"] as? [String: Any] ?? [:]
        servers[oldEntry] = nil
        servers[entry] = program.map { ["command": $0, "args": [String]()] as [String: Any] }
        all["mcpServers"] = servers
        return try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Keeps a copy of the file as it was, beside it.
    static func rewrite(_ file: URL, program: String?, now: Date = Date()) throws {
        let fm = FileManager.default, old = fm.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        let new = try changed(old, program: program)
        let rights = (try? fm.attributesOfItem(atPath: file.path)[.posixPermissions]) ?? 0o600
        if old != nil {
            let backup = file.deletingPathExtension().lastPathComponent + ".before-opencam-\(Int(now.timeIntervalSince1970 * 1000))-\(UUID().uuidString).json"
            try fm.copyItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(backup))
        }
        try new.write(to: file, options: .atomic)
        try fm.setAttributes([.posixPermissions: rights], ofItemAtPath: file.path)
    }

    func set(_ program: String?) async throws {
        switch self {
        case .app: try Self.rewrite(file, program: program)
        case .code:
            // It changes its own file, which it may be using right now.
            guard let claude = ClaudeCode.program else { throw Trouble("Claude Code isn't on this Mac.") }
            for (name, there) in [(Self.entry, connected), (Self.oldEntry, connectedBefore)] where there != nil {
                _ = try await ClaudeCode.output(of: claude, ["mcp", "remove", "--scope", "user", name], limit: 30)
            }
            if let program { _ = try await ClaudeCode.output(of: claude, ["mcp", "add", "--scope", "user", Self.entry, "--", program], limit: 30) }
        }
        guard connected == program else { throw Trouble("\(label) didn't take the change. Try again.") }
    }
}
