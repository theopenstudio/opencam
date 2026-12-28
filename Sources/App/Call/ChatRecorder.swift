import Call
import Document
import Foundation

/// Keeps the chat of one take in a file of its own. See `ChatTrack`.
/// The whole file, small as it is, is written again with each line, so a crash loses nothing that was said.
@MainActor
final class ChatRecorder {
    private var movie: URL?
    private var time: () -> Double? = { nil }
    private var track = ChatTrack()
    private var writer: ChatWriter?

    /// `time` is where the take is, also while it is paused. nil: no take is running.
    func begin(movie: URL, time: @escaping () -> Double?) {
        if self.movie != nil { finish(at: .greatestFiniteMagnitude) }
        // What is there is another recording's.
        let url = ChatTrack.url(for: movie)
        guard ![url, SafeFile.journal(url)].contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return }
        (self.movie, self.time, track) = (movie, time, ChatTrack())
    }

    func add(_ line: ChatLine) {
        guard let movie, let t = time() else { return }
        track.lines.append(.init(t: (max(0, t) * 1000).rounded() / 1000, at: line.at, from: line.from, to: line.to, name: line.name, text: line.text, only: line.only))
        if writer == nil { writer = ChatWriter(movie) }
        writer?.write(track)
    }

    /// The take ended at `end`. The file is on the disk when this returns, so it can go where the take goes.
    func finish(at end: Double) {
        guard movie != nil else { return }
        if track.end(at: (end * 1000).rounded() / 1000) { writer?.write(track) }
        writer?.wait()
        (movie, writer, track) = (nil, nil, ChatTrack())
    }
}

/// Writes in the background, in order. When lines come faster than the disk, only the newest is written.
private final class ChatWriter: @unchecked Sendable {
    private let movie: URL
    private let queue = DispatchQueue(label: "recorder.chat", qos: .utility)
    private let lock = NSLock()
    private var next: ChatTrack?  // lock

    init(_ movie: URL) { self.movie = movie }

    func write(_ track: ChatTrack) {
        lock.withLock { next = track }
        queue.async { [self] in
            guard let track = lock.withLock({ () -> ChatTrack? in defer { next = nil }; return next }) else { return }
            // A file that can't be written is only the chat: the take goes on, and the next line tries again.
            try? track.save(for: movie)
        }
    }

    func wait() { queue.sync {} }
}

extension AppModel {
    /// The take has begun. What is written in the chat from now on is its too, also when the stream starts later.
    func beginChat(_ movie: URL) {
        call.chat.onTakeLine = { [weak self] in self?.chatLog.add($0) }
        chatLog.begin(movie: movie) { [weak self] in self.flatMap { $0.isTaking ? $0.engine.currentTime : nil } }
    }
}
