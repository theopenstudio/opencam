import CoreGraphics
import CoreMedia
import Foundation

/// Lets no picture through while macOS may still be putting something in it that is on the hidden list. Safe from any thread.
final class HideGate: @unchecked Sendable {
    private let lock = NSLock()
    private let onScreen: (Set<pid_t>) -> Bool
    private var held = false
    private var from = CMTime.zero
    private var excluded: Set<pid_t> = [], expected: Set<pid_t> = []
    private var count = 0
    private var seen: (() -> Void)?

    init(onScreen: @escaping (Set<pid_t>) -> Bool) { self.onScreen = onScreen }

    /// An expected app has a window on screen, and the picture now stands still. Called where `lets` is.
    var onSeen: (() -> Void)? {
        get { lock.withLock { seen } }
        set { lock.withLock { seen = newValue } }
    }
    var isHeld: Bool { lock.withLock { held } }
    /// Pictures let through so far.
    var passed: Int { lock.withLock { count } }
    var waitsFor: Set<pid_t> { lock.withLock { expected } }

    /// No picture from now on.
    func hold() { lock.withLock { held = true } }

    /// macOS confirmed. A picture made before `at` is still from the old list.
    func applied(leavingOut apps: Set<pid_t>, at time: CMTime) {
        lock.withLock {
            (held, from, excluded) = (false, time, apps)
            expected.subtract(apps)
        }
    }

    /// Opened, and not left out yet.
    func expect(_ pid: pid_t) { lock.withLock { if !excluded.contains(pid) { _ = expected.insert(pid) } } }

    /// All of those that are waited for, in place of the ones before.
    func expect(only pids: Set<pid_t>) { lock.withLock { expected = pids.subtracting(excluded) } }

    /// Asked for every picture, and for its sound, which is not counted.
    func lets(_ time: CMTime, picture: Bool = true) -> Bool {
        let (shut, waited) = lock.withLock { (held || time < from, expected) }
        if shut { return false }
        // Only while something is waited for, as this asks macOS.
        let there = !waited.isEmpty && onScreen(waited)
        var tell: (() -> Void)?
        let open: Bool = lock.withLock {
            if there, !held, !expected.isDisjoint(with: waited) { (held, tell) = (true, seen) }
            guard !held, time >= from else { return false }
            if picture { count += 1 }
            return true
        }
        tell?()
        return open
    }
}
