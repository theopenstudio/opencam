import Document
import Foundation

/// The speech model listens to one file at a time for the whole app, and a file asked for twice is heard once.
/// The editor, Copy Transcript and the transcript made after a call all wait here.
package actor TranscriptQueue {
    package static let shared = TranscriptQueue()
    private var tail: Task<Void, Never>?

    /// What listens. Tests put their own here, so no model runs.
    package typealias Ear = @Sendable (URL, URL?, @escaping @Sendable (Bark.Step) -> Void) async throws -> [Word]

    /// Listens to `wav` and saves what it heard. `again`: also when something is saved already.
    /// Cancelling the caller stops its own turn and no one else's.
    package func hear(_ wav: URL, again: Bool = false, take: URL? = nil, step: @escaping @Sendable (Bark.Step) -> Void = { _ in },
                      with ear: @escaping Ear = { try await Transcriber.words(of: $0, take: $1, step: $2) }) async throws {
        let before = tail
        let mine = Task.detached(priority: .utility) {
            await before?.value
            try Task.checkCancellation()
            guard again || Transcript.saved(for: wav) == nil else { return }
            let found = try await ear(wav, take, step)
            Transcript.save(found, for: wav)
        }
        tail = Task { _ = await mine.result }
        try await withTaskCancellationHandler { try await mine.value } onCancel: { mine.cancel() }
    }
}
