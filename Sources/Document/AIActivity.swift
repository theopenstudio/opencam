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
        /// What it does now and did before, for a run that has parts.
        package var steps: [Step]?
        /// It can be stopped from Jobs, while the app that runs it is open.
        package var stops: Bool?
        /// How many takes to record it made. They have this run's id as their set.
        package var toRecord: Int?
        package var requestID: UUID?
    }

    package struct Step: Codable, Equatable, Sendable {
        package let name: String
        package let at: Double
    }

    /// Footage also writes this format, even while the window is closed.
    @TaskLocal package static var root: URL? = NSClassFromString("XCTestCase") == nil
        ? TrainingFolder.standard.root.deletingLastPathComponent().appendingPathComponent("AI Jobs", isDirectory: true) : nil

    /// Its folder's name, and its id in Jobs.
    package let id = "AI_" + UUID().uuidString.lowercased()
    private let file: URL?
    private let lock = NSLock()
    private var record: Record

    package init(_ process: String, title: String? = nil, take: URL? = nil, tool: String, location: String = "On this Mac", model: String? = nil, stops: Bool = false, requestID: UUID? = nil) {
        file = Self.root?.appendingPathComponent(id).appendingPathComponent("run.json")
        let label = title ?? take.map { process + " · " + $0.deletingPathExtension().lastPathComponent } ?? process
        record = Record(process: process, title: LogRedaction.strip(String(label.prefix(240))), take: take?.path,
                        tool: tool, location: location, model: model.map(LogRedaction.strip), pid: getpid(), started: Date().timeIntervalSince1970)
        record.requestID = requestID
        if stops { record.stops = true }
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

    /// What it does from now on, in words for the person. Never what was said in a take.
    package func step(_ name: String) {
        lock.withLock {
            guard record.ended == nil, record.steps?.last?.name != name else { return }
            record.steps = (record.steps ?? []) + [.init(name: LogRedaction.strip(name), at: Date().timeIntervalSince1970)]
            write()
        }
    }

    package func finish(_ result: String = "Completed", failed: Bool = false, stopped: Bool = false, dollars: Double? = nil, toRecord: Int? = nil) {
        lock.withLock {
            guard record.ended == nil else { return }
            record.ended = Date().timeIntervalSince1970
            record.state = stopped ? "stopped" : failed ? "failed" : "done"
            record.result = LogRedaction.strip(String(result.prefix(500)))
            record.dollars = dollars
            record.toRecord = toRecord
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
