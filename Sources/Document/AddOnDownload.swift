import Foundation

extension AddOns {
    /// Downloads each file from its own address, one after another.
    package static let download: Fetch = { addOn, folder, progress in
        let total = Double(max(1, addOn.bytes))
        var before: Int64 = 0
        for file in addOn.files {
            let to = folder.appendingPathComponent(file.path), start = before
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await Download(file, to: to) { progress(min(1, Double(start + $0) / total)) }.run()
            before += file.bytes
        }
    }

    /// One file, written as it comes in. Stops at once when its task is cancelled, or when more comes than there should be.
    private final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let file: AddOn.File, to: URL, progress: @Sendable (Int64) -> Void
        private let lock = NSLock()
        private var handle: FileHandle?, got: Int64 = 0, failure: Error?
        private var done: CheckedContinuation<Void, Error>?

        init(_ file: AddOn.File, to: URL, progress: @escaping @Sendable (Int64) -> Void) {
            (self.file, self.to, self.progress) = (file, to, progress)
        }

        func run() async throws {
            guard FileManager.default.createFile(atPath: to.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            handle = try FileHandle(forWritingTo: to)
            let setup = URLSessionConfiguration.ephemeral
            setup.urlCache = nil
            setup.timeoutIntervalForRequest = 30
            let session = URLSession(configuration: setup, delegate: self, delegateQueue: nil), task = session.dataTask(with: file.address)
            defer {
                session.invalidateAndCancel()
                try? handle?.close()
            }
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { c in
                    lock.withLock { done = c }
                    task.resume()
                }
            } onCancel: { task.cancel() }
            try Task.checkCancellation()
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
            guard let code = (response as? HTTPURLResponse)?.statusCode, code != 200 else { return .allow }
            failure = Trouble("The download isn't there right now (\(code)). Nothing was added. Try again later.")
            return .cancel
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard failure == nil else { return }
            do {
                got += Int64(data.count)
                guard got <= file.bytes else { return dataTask.cancel() }  // not what was asked for: the check says so
                try handle?.write(contentsOf: data)
                progress(got)
            } catch {
                failure = error
                dataTask.cancel()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in
                defer { done = nil }
                return done
            }
            if let failure { c?.resume(throwing: failure) }
            else if let error, got <= file.bytes { c?.resume(throwing: error) }
            else { c?.resume() }
        }
    }
}
