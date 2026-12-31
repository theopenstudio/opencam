import Assist
import Foundation
import Jobs

/// A text and optional preview-frame request only. No tools, project rules or user configuration.
enum CodexOverlays {
    static let ask = client { Codex.program }

    static func client(_ executable: @escaping @Sendable () -> URL?) -> OverlayPlanner.Ask {
        { model, prompt, pictures in
            try await run(executable(), model, prompt, pictures)
        }
    }

    private static func run(_ executable: URL?, _ model: String, _ prompt: String, _ pictures: [Data]) async throws -> Data {
        guard let program = executable else { throw JobTrouble("Install Codex and sign in, or choose Claude for overlays.") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("opencam-overlay-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let schema = root.appendingPathComponent("step.json")
        try Data(OverlayPlanner.schema.utf8).write(to: schema)
        var args = Codex.arguments(schema: schema, model: model == Codex.best ? nil : model)
        for (index, picture) in pictures.enumerated() {
            let url = root.appendingPathComponent("preview-\(index).jpg")
            try picture.write(to: url)
            args.insert(contentsOf: ["--image", url.path], at: args.firstIndex(of: "--output-schema") ?? 1)
        }
        try Task.checkCancellation()
        let result = try await ClaudeCode.output(of: program, args, input: Data(prompt.utf8), limit: 600)
        if result.status != 0, AIRoute.limited(String(decoding: result.errors, as: UTF8.self)) {
            throw OverlayPlanner.Failure.limit
        }
        return try Codex.answer(result.data, status: result.status)
    }
}
