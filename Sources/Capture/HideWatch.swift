import CoreGraphics
import CoreMedia
import Darwin
import Document
import ScreenCaptureKit

/// What macOS has on screen, as far as hiding needs it.
struct HideContent {
    var apps: [HidePlan.App] = []
    var windows: [HidePlan.Window] = []
    /// Normal windows that are on screen.
    var normal: Set<CGWindowID> = []
    /// nil in a test.
    var real: SCShareableContent?
}

/// What hiding asks of macOS, so tests run without it. Everything but `onScreen` is for the main thread.
struct HideMac {
    var allowed: () -> Bool
    /// Answers on the main thread.
    var content: (@escaping (Result<HideContent, Error>) -> Void) -> Void
    /// Every running process of an app on the list, also one that macOS does not offer for a filter.
    var running: (HideList) -> Set<pid_t>
    var alive: (pid_t) -> Bool
    /// Also called where the pictures come.
    var onScreen: HideGate.Look
    var now: () -> CMTime
    var after: (Double, @escaping () -> Void) -> Void
    /// Says each process that starts, with its app's id, on a thread of its own, until what it returns is let go.
    var spot: (@escaping (pid_t, String?) -> Void) -> AnyObject? = { _ in nil }

    static let real = HideMac(
        allowed: { CGPreflightScreenCaptureAccess() },
        content: { done in
            Task { @MainActor in
                do {
                    let all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                    done(.success(HideContent(
                        apps: all.applications.map { .init(pid: $0.processID, id: $0.bundleIdentifier) },
                        windows: all.windows.compactMap { w in w.owningApplication.map { .init(id: w.windowID, pid: $0.processID) } },
                        normal: Set(all.windows.filter { $0.isOnScreen && $0.windowLayer == 0 }.map(\.windowID)),
                        real: all)))
                } catch { done(.failure(error)) }
            }
        },
        running: { list in
            guard !list.apps.isEmpty else { return [] }
            return processes().filter { list.hides(app: appID($0)) }
        },
        alive: { kill($0, 0) == 0 || errno == EPERM },
        onScreen: { pids, sorted in
            // When macOS does not say, hold.
            guard let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return true }
            return all.contains { w in
                guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid) || sorted[pid] != nil, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return false }
                guard !pids.contains(pid), let known = sorted[pid] else { return true }
                return (w[kCGWindowNumber as String] as? CGWindowID).map(known.contains) != true
            }
        },
        now: { CMClockGetTime(CMClockGetHostTimeClock()) },
        after: { delay, body in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: body) },
        spot: { Spotter($0) })

    static func processes() -> Set<pid_t> {
        var pids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Set(pids.prefix(Int(max(n, 0))))
    }

    /// Looks ten times a second, so that an app that opens is known also while the main thread is busy. A look takes a hundredth of a millisecond.
    private final class Spotter {
        private let timer: DispatchSourceTimer
        init(_ new: @escaping (pid_t, String?) -> Void) {
            timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "hide.spot", qos: .userInitiated))
            var known = processes()
            timer.schedule(deadline: .now() + 0.1, repeating: 0.1, leeway: .milliseconds(10))
            timer.setEventHandler {
                let now = processes()
                for pid in now.subtracting(known) { new(pid, appID(pid)) }
                known = now
            }
            timer.resume()
        }
        deinit { timer.cancel() }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var ids: [String: String] = [:]  // `lock`: by the Info.plist
    /// The bundle id of the app a process runs from. Safe from any thread.
    private static func appID(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        guard let info = infoFile(of: String(cString: buffer)) else { return nil }
        if let id = lock.withLock({ ids[info] }) { return id }
        let id = NSDictionary(contentsOfFile: info)?["CFBundleIdentifier"] as? String
        lock.withLock { ids[info] = id }
        return id
    }

    /// An iPhone or iPad app has it right beside what runs.
    static func infoFile(of path: String) -> String? {
        if let end = path.range(of: "/Contents/MacOS/", options: .backwards) { return path[..<end.lowerBound] + "/Contents/Info.plist" }
        let folder = (path as NSString).deletingLastPathComponent
        return folder.hasSuffix(".app") ? folder + "/Info.plist" : nil
    }
}

/// Keeps what is on the hidden list out of one stream of a whole monitor. Call from the main thread.
/// Made before the stream, so that nothing that changes while it starts is missed.
final class HideWatch {
    /// The stream it looks after.
    struct Link {
        /// Another filter. Answers on the main thread.
        var update: (HideContent, HidePlan, @escaping (Error?) -> Void) -> Void
        /// For a new picture, though nothing moved.
        var ask: () -> Void
    }

    static let failed = "OpenCam could not hide an app from your screen, so the picture stands still. It is trying again."
    static let denied = "OpenCam can't hide apps until macOS allows it to record the screen, so the picture stands still."

    static let refused = "OpenCam can't hide apps until macOS allows it to record the screen, so it did not share it."

    let gate: HideGate
    /// The person said to share it as it is, hidden apps and all.
    var anyway = false
    /// Whether OpenCam's own windows stay out.
    private let own: () -> Bool
    /// Windows of ours that stay out, when the other normal ones show. nil: none of ours shows.
    private let hide: Set<CGWindowID>?
    private var kept: Set<CGWindowID>?
    private let mac: HideMac
    private let board: HideBoard
    private var token: HideBoard.Token?
    private var link: Link?

    var onProblem: ((String) -> Void)?
    /// What `onProblem` said is over.
    var onFine: ((String) -> Void)?
    /// `applies` may be another now.
    var onChange: (() -> Void)?
    /// As `ScreenCapture.onAsk`.
    var onAsk: (() -> ((@escaping (Bool) -> Void) -> Void)?)?

    /// Which change this is, and which one macOS has confirmed.
    private(set) var version = 0
    private var confirmed = 0
    private var plan = HidePlan(apps: [], exceptions: [])
    /// Until macOS knows it as an app, and then `running` has it. Not for longer than `patience`.
    private var opened: [pid_t: CMTime] = [:]
    private var busy = false, ended = false, failing = false, asking = false
    private var said: String?
    /// The change the person said no to. They are not asked twice.
    private var no: Int?
    private var ticket = 0, waits = 0, job = 0
    private var spotter: AnyObject?
    /// Every pen window there was, so a change of them alone is known.
    private var inked: Set<CGWindowID> = []
    /// Looks for a new pen window that macOS does not list yet.
    private var inkLooks = 0
    private static let patience = 10.0
    /// macOS answers in well under a tenth of a second.
    private static let longest = 5.0

    init(mac: HideMac, board: HideBoard, own: @escaping () -> Bool, hide: Set<CGWindowID>? = nil) {
        (self.mac, self.board, self.own, self.hide) = (mac, board, own, hide)
        gate = HideGate(onScreen: mac.onScreen)
        // `after` is safe to call where the pictures come.
        gate.onSeen = { [weak self] in mac.after(0) { self?.run() } }
        token = board.watch { [weak self] in self?.news($0) }
        spotter = mac.spot { [weak self, gate, board] pid, id in
            guard board.hides(app: id) else { return }
            gate.expect(pid)
            mac.after(0) { self?.news(.opened(pid)) }
        }
    }

    var now: CMTime { mac.now() }
    /// macOS has the newest list.
    var settled: Bool { version == confirmed }
    /// The list is applied to what this stream shows.
    var applies: Bool { !ended && !anyway && !failing && mac.allowed() }
    var excludesOpenCam: Bool { applies && settled && plan.exceptions.isEmpty && plan.apps.contains(ProcessInfo.processInfo.processIdentifier) }

    /// The one function that makes the filter for a whole monitor.
    static func filter(_ content: HideContent, _ plan: HidePlan, display: CGDirectDisplayID) throws -> SCContentFilter {
        guard let all = content.real, let one = all.displays.first(where: { $0.displayID == display }) else { throw RecorderError("That monitor is not connected any more.") }
        return SCContentFilter(display: one, excludingApplications: all.applications.filter { plan.apps.contains($0.processID) },
                               exceptingWindows: all.windows.filter { plan.exceptions.contains($0.windowID) })
    }

    /// What the stream has to start with.
    func prepare(_ done: @escaping (Result<(HideContent, HidePlan), Error>) -> Void) {
        board.lookAgain()
        let asked = version
        mac.content { [self] result in
            done(result.map { content in
                let new = make(content)
                gate.applied(leavingOut: new.apps, sorted: sorted(new), at: .zero)
                if version != asked { gate.hold(sound: true) }
                gate.expect(only: missing(new))
                (plan, confirmed) = (new, asked)
                return (content, new)
            })
        }
    }

    /// The stream runs, with what `prepare` said, or as it was picked.
    func started(_ link: Link) {
        guard !ended else { return }
        self.link = link
        // Changed while it started, or still waiting for an app.
        if version != confirmed { run() } else if !gate.waitsFor.isEmpty { later(gate.isHeld ? 0.1 : 1) }
    }

    func end() {
        (ended, token, link, spotter) = (true, nil, nil, nil)
        gate.onSeen = nil
    }

    /// The list, or whether our own windows stay out. Sound is only held for an app that has to go from it.
    func changed(sound: Bool = false) {
        version += 1
        // Without the switch, after "share anyway", nothing can be done and nothing is promised.
        guard !anyway else { return }
        gate.hold(sound: sound)
        run()
    }

    private func news(_ news: HideBoard.News) {
        guard !ended else { return }
        switch news {
        case .ink:
            // Something of ours comes into the picture, so the picture does not have to stand still for it.
            inkLooks = 0
            version += 1
            if !anyway { run() }
        case .list(let moreApps):
            // Whoever is still on it is found again by `running`.
            opened = [:]
            changed(sound: moreApps)
        case .opened(let pid):
            guard !anyway else { return gate.expect(only: []) }
            guard !(plan.apps.contains(pid) && version == confirmed) else { return }
            opened[pid] = mac.now()
            gate.expect(pid)
            waits = 0
            run()
        }
    }

    private func make(_ content: HideContent) -> HidePlan {
        if kept == nil { kept = hide.map { content.normal.subtracting($0) } ?? [] }
        inked.formUnion(board.ink)
        return board.list.plan(apps: content.apps, windows: content.windows, own: own() ? ProcessInfo.processInfo.processIdentifier : nil, kept: kept ?? [], ink: board.ink)
    }

    /// Running, on the list, and not left out by this plan.
    private func missing(_ plan: HidePlan) -> Set<pid_t> {
        let now = mac.now()
        opened = opened.filter { mac.alive($0.key) && (now - $0.value).seconds < Self.patience }
        // Most of an app's processes never have a window, and macOS doesn't know those as an app: 15 of 1Password's 18. Waiting for them never ends.
        let running = mac.running(board.list).subtracting(plan.apps).filter { board.isApp?($0) ?? true }
        return running.union(opened.keys).subtracting(plan.apps).subtracting([ProcessInfo.processInfo.processIdentifier]).filter(mac.alive)
    }

    /// The windows of an app with a hidden one that need no look: they may show, or this plan leaves them out.
    private func sorted(_ plan: HidePlan) -> [pid_t: Set<CGWindowID>] {
        board.list.beside.filter { !plan.apps.contains($0.key) }.mapValues { $0.union(plan.exceptions) }
    }

    /// One change at a time, so that macOS ends with the newest.
    private func run() {
        guard !ended, link != nil else { return }
        // What it finds is a change of the list, which comes back here by itself.
        if !busy, !asking { board.lookAgain() }
        guard !busy, !asking, let link else { return }
        ticket += 1
        guard mac.allowed() else { return without() }
        busy = true
        job += 1
        let asked = version, mine = job
        // No answer is a failure too. One that comes after all is not listened to.
        mac.after(Self.longest) { [weak self] in
            guard let self, !ended, busy, mine == job else { return }
            busy = false
            job += 1
            fail()
        }
        mac.content { [weak self] result in
            guard let self, !self.ended, mine == job else { return }
            guard asked == version else { busy = false; return run() }
            guard case .success(let content) = result else { busy = false; return fail() }
            let new = make(content), rest = missing(new)
            gate.expect(only: rest)
            lookAgainForInk(content)
            if new == plan, !failing {
                busy = false
                confirmed = asked
                // Nothing to change, or it is gone again, so it is in no picture from now on.
                if gate.isHeld, !mac.onScreen(rest, sorted(new)) { release() } else { wait() }
                return
            }
            // Only the pen's windows differ: there is nothing to keep from the picture.
            if new.apps != plan.apps || new.exceptions.subtracting(inked) != plan.exceptions.subtracting(inked) || failing { gate.hold() }
            link.update(content, new) { [weak self] error in
                guard let self, !self.ended, mine == job else { return }
                busy = false
                if error == nil { plan = new }
                guard asked == version else { return run() }
                if error != nil { return fail() }
                confirmed = asked
                release()
            }
        }
    }

    /// A window that was just made may not be in what macOS lists yet. Asked a few times more, or it would stay out for good.
    private func lookAgainForInk(_ content: HideContent) {
        guard inkLooks < 20, !board.ink.isSubset(of: content.windows.map(\.id)) else { return }
        inkLooks += 1
        mac.after(0.25) { [weak self] in self?.run() }
    }

    private func release() {
        let before = gate.passed
        gate.applied(leavingOut: plan.apps, sorted: sorted(plan), at: mac.now())
        waits = 0
        fine()
        again(before)
        if !gate.waitsFor.isEmpty { later(1) }
    }

    /// A still screen sends nothing, so what was just hidden would stay in the held picture. Asked until one comes.
    private func again(_ before: Int, _ tries: Int = 0) {
        let asked = version
        mac.after(tries < 3 ? 0.5 : 2) { [weak self] in
            guard let self, !ended, asked == version, asked == confirmed, !gate.isHeld, gate.passed == before else { return }
            link?.ask()
            again(before, tries + 1)
        }
    }

    private static var odd = false  // main
    /// macOS sends a new picture of a still screen only when the setup is another one, measured on macOS 27.2. A hair more pictures a second is enough.
    static func nudged(_ setup: SCStreamConfiguration) -> SCStreamConfiguration {
        odd.toggle()
        setup.minimumFrameInterval = CMTime(value: 1, timescale: odd ? 31 : 30)
        return setup
    }

    /// An app or window that is waited for is not in macOS's list yet.
    private func wait() {
        guard gate.isHeld else { return gate.waitsFor.isEmpty ? () : later(1) }
        waits += 1
        if waits == 20 { say(Self.failed) }
        later(waits < 30 ? 0.1 : 1)
    }

    private func fail() {
        gate.hold()
        let first = !failing
        failing = true
        say(Self.failed)
        if first { onChange?() }
        later(1)
    }

    /// Once, until it is fine again.
    private func say(_ why: String) {
        guard said != why else { return }
        said = why
        onProblem?(why)
    }

    private func fine() {
        let was = said, other = failing || said != nil
        (said, failing) = (nil, false)
        if let was { onFine?(was) }
        if other { onChange?() }
    }

    /// Without macOS's Screen Recording switch there is no other filter to be had.
    private func without() {
        let asked = version
        let open = { [self] in confirmed = version; gate.expect(only: []); gate.applied(leavingOut: [], at: mac.now()); fine(); onChange?() }
        if anyway || board.list.isEmpty { return open() }
        gate.hold()
        let refuse = { [self] in
            (failing, no) = (true, asked)
            say(Self.denied)
            onChange?()
            // The switch may be turned on after all.
            later(1)
        }
        guard no != asked, let ask = onAsk?() else { return refuse() }
        asking = true
        // The question stops everything, so every monitor is held first.
        mac.after(0) { [weak self] in
            guard let self, !ended else { return }
            ask { [weak self] yes in
                guard let self, !ended else { return }
                asking = false
                if yes { anyway = true; open() } else if asked == version { refuse() } else { run() }
            }
        }
    }

    private func later(_ delay: Double) {
        ticket += 1
        let mine = ticket
        mac.after(delay) { [weak self] in
            guard let self, mine == ticket else { return }
            run()
        }
    }
}
