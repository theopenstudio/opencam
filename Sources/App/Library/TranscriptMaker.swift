import Agents
import Document
import Foundation
import Transcription

/// Writes down what was said in a take, in the background, for Copy Transcript and after a call.
/// It never listens while a take is recorded: it stops for one and goes on after it.
@MainActor
final class TranscriptMaker {
    /// Is there a speech model on this Mac?
    var ready: () async -> Transcriber.Ready = { await Transcriber.ready() }
    /// A take is being recorded, counted down to, or put together.
    var busy: () -> Bool = { false }
    /// A guest's recording of this take is still on its way.
    var coming: (String) -> Bool = { _ in false }
    /// Where the take is now, after a move.
    var now: (URL) -> URL = { $0 }
    /// What listens. nil: the speech model. Tests put their own here.
    var ear: TranscriptQueue.Ear?
    var queue = TranscriptQueue.shared
    var wait = Duration.seconds(1)
    /// Your name, written before what you said.
    var host: () -> String = { Speaker.you }

    /// The voice file being listened to, by take.
    private var listening: [UUID: Task<Void, Error>] = [:]
    /// Takes with people, waiting for their transcript.
    private(set) var waiting: [URL] = []
    private(set) var working: Task<Void, Never>?

    /// A recording is starting.
    func stop() { listening.values.forEach { $0.cancel() } }

    /// Listens to every voice file of the take that hasn't been heard, each person's by itself.
    func make(_ movie: URL) async throws -> TakeTranscript {
        var movie = movie, tried: Set<URL> = []
        while true {
            while busy() { try await Task.sleep(for: wait) }
            movie = now(movie)
            let read = try await TakeTranscript.read(movie, host: host())
            guard let wav = read.unheard.first else { return read }
            guard !tried.contains(wav) else { throw RecorderError("The words heard couldn't be saved.") }
            // It may have started while the take was read.
            if busy() { continue }
            let id = UUID(), queue = queue, ear = ear, take = movie
            let job = Task {
                if let ear { try await queue.hear(wav, take: take, with: ear) } else { try await queue.hear(wav, take: take) }
            }
            listening[id] = job
            defer { listening[id] = nil }
            do {
                try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                tried.insert(wav)
            } catch {
                // Stopped for a recording: the same file again, after it.
                guard job.isCancelled, !Task.isCancelled else { throw error }
            }
        }
    }

    /// After a take with people, or when a guest's own recording lands in one. Only with a speech model already here:
    /// nothing is ever downloaded from here.
    func later(_ movie: URL) {
        let movie = now(movie)
        if !waiting.contains(movie) { waiting.append(movie) }
        guard working == nil else { return }
        working = Task { [weak self] in
            while let self, !self.waiting.isEmpty {
                let next = self.waiting.removeFirst()
                await self.afterwards(next)
            }
            self?.working = nil
        }
    }

    private func afterwards(_ movie: URL) async {
        var at = now(movie)
        while busy() || coming(at.deletingPathExtension().lastPathComponent) {
            do { try await Task.sleep(for: wait) } catch { return }
            at = now(at)
        }
        guard Self.withPeople(at), await ready() == .yes else { return }
        // A failure is in Jobs, and Copy Transcript tries again.
        _ = try? await make(at)
    }

    /// Recorded in a room, with somebody else in it.
    static func withPeople(_ movie: URL) -> Bool {
        Take.load(for: movie)?.podcast == true && (try? Edit.load(for: movie))?.timeline?.guests?.isEmpty == false
    }
}
