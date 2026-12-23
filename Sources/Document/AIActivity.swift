import Foundation

/// A run owned by a feature. Only metadata crosses into Jobs. Never save speech, frames,
/// the text of Home conversations or the arguments of tools here.
package final class AIActivity: @unchecked Sendable {
    package struct Record: Codable, Equatable, Sendable {
        package let process: String
        package let title: String
        package let take: String?
        package let tool: String
        package let location: String
        package let model: String?
        package let pid: Int32
        package let started: Double
        package var ended: Double?
        package var state = "working"
        package var result: String?
        package var tools: [String]?
        package var dollars: Double?
    }

    /// Footage also writes this format, even while the window is closed.
    @TaskLocal package static var root: URL? = NSClassFromString("XCTestCase") == nil
        ? TrainingFolder.standard.root.deletingLastPathComponent().appendingPathComponent("AI Jobs", isDirectory: true) : nil

    private let file: URL?
    private let lock = NSLock()
    private var record: Record

    package init(_ process: String, title: String? = nil, take: URL? = nil, tool: String, location: String = "On this Mac", model: String? = nil) {
        file = Self.root?.appendingPathComponent("AI_" + UUID().uuidString.lowercased()).appendingPathComponent("run.json")
        let label = title ?? take.map { process + " · " + $0.deletingPathExtension().lastPathComponent } ?? process
        record = Record(process: process, title: LogRedaction.strip(String(label.prefix(240))), take: take?.path,
                        tool: tool, location: location, model: model.map(LogRedaction.strip), pid: getpid(), started: Date().timeIntervalSince1970)
        write()
    }

    private func write() {
        guard let file else { return }
        do {
            if record.ended == nil {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
            try JSONEncoder().encode(record).write(to: file, options: .atomic)
            NotificationCenter.default.post(name: Self.changed, object: nil)
        } catch { NSLog("Could not save AI job: %@", error.localizedDescription) }
    }

    package static let changed = Notification.Name("OpenCamAIJobChanged")

    package func used(_ name: String) {
        lock.withLock {
            guard record.ended == nil else { return }
            if record.tools == nil { record.tools = [] }
            record.tools?.append(LogRedaction.strip(name))
            write()
        }
    }

    package func finish(_ result: String = "Completed", failed: Bool = false, stopped: Bool = false, dollars: Double? = nil) {
        lock.withLock {
            guard record.ended == nil else { return }
            record.ended = Date().timeIntervalSince1970
            record.state = stopped ? "stopped" : failed ? "failed" : "done"
            record.result = LogRedaction.strip(String(result.prefix(500)))
            record.dollars = dollars
            write()
        }
    }

    package func run<T>(_ work: () async throws -> T, summary: (T) -> String = { _ in "Completed" }) async rethrows -> T {
        do {
            let value = try await work()
            finish(summary(value), stopped: Task.isCancelled)
            return value
        } catch {
            let stopped = error is CancellationError || Task.isCancelled
            finish(stopped ? "Stopped" : error.localizedDescription, failed: true, stopped: stopped)
            throw error
        }
    }

    deinit { finish("Stopped", stopped: true) }
}
