import Foundation

/// Runs a read that stops its thread until the data is there, such as `AVAssetReaderOutput.copyNextSampleBuffer`, on a thread of its own.
///
/// Never call one of those straight from a Swift task. Tasks share a few threads, one for each core, and the reader needs one of them
/// to make the data: with every one waiting inside a read, none of the reads ever ends. On a Mac with 3 cores, 3 reads at once were enough (ARI-1277).
package enum BlockingRead {
    /// How many run at once. The rest wait their turn.
    package static let most = 4

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "opencam.blocking-read"
        queue.maxConcurrentOperationCount = most
        return queue
    }()

    /// What `work` returns or throws. It can't see the task it came from: it calls `check`, which throws once that task is cancelled,
    /// wherever it should stop. Work that never calls it runs to the end. `work` can't wait for another of these, since it isn't async.
    package static func run<T>(_ work: @escaping (_ check: () throws -> Void) throws -> T) async throws -> T {
        let cancelled = Flag(), priority = Task.currentPriority
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<T, Error>) in
                let operation = BlockOperation {
                    done.resume(with: Result { try work { if cancelled.isSet { throw CancellationError() } } })
                }
                operation.qualityOfService = priority >= .high ? .userInitiated : priority >= .medium ? .default : .utility
                operation.queuePriority = priority >= .high ? .high : priority >= .medium ? .normal : .low
                queue.addOperation(operation)
            }
        } onCancel: {
            cancelled.set()
        }
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }
}
