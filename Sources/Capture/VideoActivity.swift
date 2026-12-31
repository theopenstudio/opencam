import Foundation

/// Only a successful encoder append counts. Static displays write a heartbeat every second.
final class VideoActivity {
    private let lock = NSLock()
    private var last: TimeInterval?
    func reset() { lock.withLock { last = nil } }
    func accept(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lock.withLock { last = now }
    }
    var recent: Bool { recent(at: ProcessInfo.processInfo.systemUptime) }
    func recent(at now: TimeInterval) -> Bool {
        lock.withLock { last.map { now >= $0 && now - $0 < 2.5 } ?? false }
    }
}
