import CoreGraphics
import CoreMedia
import Foundation

/// Lets no picture through while macOS may still be putting something in it that is on the hidden list. Safe from any thread.
final class HideGate: @unchecked Sendable {
    /// Whether one of these apps has a window on screen, or one of those apps a window that is not among its own here.
    typealias Look = (Set<pid_t>, [pid_t: Set<CGWindowID>]) -> Bool

    private let lock = NSLock()
    private let onScreen: Look
    private var held = false, quiet = false
    private var from = CMTime.zero, soundFrom = CMTime.zero
    private var excluded: Set<pid_t> = [], expected: Set<pid_t> = []
    private var sorted: [pid_t: Set<CGWindowID>] = [:]
    private var count = 0
    private var seen: (() -> Void)?

    init(onScreen: @escaping Look) { self.onScreen = onScreen }

    /// Something that may have to be hidden is on screen, and the picture now stands still. Called where `lets` is.
    var onSeen: (() -> Void)? {
        get { lock.withLock { seen } }
        set { lock.withLock { seen = newValue } }
    }
    var isHeld: Bool { lock.withLock { held } }
    /// Pictures let through so far.
    var passed: Int { lock.withLock { count } }
    var waitsFor: Set<pid_t> { lock.withLock { expected } }

    /// No picture from now on, and no sound either when an app has to go from it.
    func hold(sound: Bool = false) { lock.withLock { held = true; quiet = quiet || sound } }

    /// macOS confirmed. A picture made before `at` is still from the old list. `sorted`: as in `HideList.beside`, with the ones left out.
    func applied(leavingOut apps: Set<pid_t>, sorted: [pid_t: Set<CGWindowID>] = [:], at time: CMTime) {
        lock.withLock {
            (held, from, excluded, self.sorted) = (false, time, apps, sorted)
            if quiet { (quiet, soundFrom) = (false, time) }
            expected.subtract(apps)
        }
    }

    /// Opened, and not left out yet.
    func expect(_ pid: pid_t) { lock.withLock { if !excluded.contains(pid) { _ = expected.insert(pid) } } }

    /// All of those that are waited for, in place of the ones before.
    func expect(only pids: Set<pid_t>) { lock.withLock { expected = pids.subtracting(excluded) } }

    /// Asked for every bit of sound. It goes on while only the picture is held.
    func hears(_ time: CMTime) -> Bool { lock.withLock { !quiet && time >= soundFrom } }

    /// Asked for every picture.
    func lets(_ time: CMTime) -> Bool {
        let (shut, waited, known) = lock.withLock { (held || time < from, expected, sorted) }
        if shut { return false }
        // Only while something is waited for or a window is hidden, as this asks macOS: about half a millisecond.
        let there = !(waited.isEmpty && known.isEmpty) && onScreen(waited, known)
        var tell: (() -> Void)?
        let open: Bool = lock.withLock {
            if there, !held, known == sorted, !known.isEmpty || !expected.isDisjoint(with: waited) { (held, tell) = (true, seen) }
            guard !held, time >= from else { return false }
            count += 1
            return true
        }
        tell?()
        return open
    }
}
