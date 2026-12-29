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
    var app: (pid_t) -> String?
    var alive: (pid_t) -> Bool
    /// Also called where the pictures come.
    var onScreen: (Set<pid_t>) -> Bool
    var now: () -> CMTime
    var after: (Double, @escaping () -> Void) -> Void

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
            var pids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 64)
            let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
            return Set(pids.prefix(Int(max(n, 0))).filter { list.hides(app: appID($0)) })
        },
        app: { appID($0) },
        alive: { kill($0, 0) == 0 || errno == EPERM },
        onScreen: { pids in
            // When macOS does not say, hold.
            guard let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return true }
            return all.contains { ($0[kCGWindowOwnerPID as String] as? pid_t).map(pids.contains) == true && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0 }
        },
        now: { CMClockGetTime(CMClockGetHostTimeClock()) },
        after: { delay, body in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: body) })

    private static var ids: [String: String] = [:]  // main: by the app's path
    /// The bundle id of the app a process runs from.
    private static func appID(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        guard let end = path.range(of: "/Contents/MacOS/", options: .backwards) else { return nil }
        let app = String(path[..<end.lowerBound])
        if let id = ids[app] { return id }
        let id = NSDictionary(contentsOfFile: app + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String
        ids[app] = id
        return id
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
    /// `applies` may be another now.
    var onChange: (() -> Void)?
    /// As `ScreenCapture.onAsk`.
    var onAsk: (() -> ((@escaping (Bool) -> Void) -> Void)?)?

    /// Which change this is, and which one macOS has confirmed.
    private(set) var version = 0
    private var confirmed = 0
    private var plan = HidePlan(apps: [], exceptions: [])
    private var opened: Set<pid_t> = []
    private var busy = false, ended = false, failing = false, asking = false, said = false
    private var ticket = 0, waits = 0

    init(mac: HideMac, board: HideBoard, own: @escaping () -> Bool, hide: Set<CGWindowID>? = nil) {
        (self.mac, self.board, self.own, self.hide) = (mac, board, own, hide)
        gate = HideGate(onScreen: mac.onScreen)
        // `after` is safe to call where the pictures come.
        gate.onSeen = { [weak self] in mac.after(0) { self?.run() } }
        token = board.watch { [weak self] in self?.news($0) }
    }

    var now: CMTime { mac.now() }
    /// The list is applied to what this stream shows.
    var applies: Bool { !ended && !anyway && !failing && mac.allowed() }

    /// The one function that makes the filter for a whole monitor.
    static func filter(_ content: HideContent, _ plan: HidePlan, display: CGDirectDisplayID) throws -> SCContentFilter {
        guard let all = content.real, let one = all.displays.first(where: { $0.displayID == display }) else { throw RecorderError("That monitor is not connected any more.") }
        return SCContentFilter(display: one, excludingApplications: all.applications.filter { plan.apps.contains($0.processID) },
                               exceptingWindows: all.windows.filter { plan.exceptions.contains($0.windowID) })
    }

    /// What the stream has to start with.
    func prepare(_ done: @escaping (Result<(HideContent, HidePlan), Error>) -> Void) {
        let asked = version
        mac.content { [self] result in
            done(result.map { content in
                let new = make(content)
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
        (ended, token, link) = (true, nil, nil)
        gate.onSeen = nil
    }

    /// The list, or whether our own windows stay out.
    func changed() {
        version += 1
        // Without the switch, after "share anyway", nothing can be done and nothing is promised.
        guard !anyway else { return }
        gate.hold()
        run()
    }

    private func news(_ news: HideBoard.News) {
        guard !ended else { return }
        switch news {
        case .list:
            opened = opened.filter { pid in mac.app(pid).map { board.list.hides(app: $0) } ?? true }
            said = false
            changed()
        case .opened(let pid):
            guard !anyway, !(plan.apps.contains(pid) && version == confirmed) else { return }
            opened.insert(pid)
            gate.expect(pid)
            waits = 0
            run()
        }
    }

    private func make(_ content: HideContent) -> HidePlan {
        if kept == nil { kept = hide.map { content.normal.subtracting($0) } ?? [] }
        return board.list.plan(apps: content.apps, windows: content.windows, own: own() ? ProcessInfo.processInfo.processIdentifier : nil, kept: kept ?? [])
    }

    /// Running, on the list, and not left out by this plan.
    private func missing(_ plan: HidePlan) -> Set<pid_t> {
        opened = opened.filter(mac.alive)
        return mac.running(board.list).union(opened).subtracting(plan.apps).subtracting([ProcessInfo.processInfo.processIdentifier]).filter(mac.alive)
    }

    /// One change at a time, so that macOS ends with the newest.
    private func run() {
        guard !ended, !busy, !asking, let link else { return }
        ticket += 1
        guard mac.allowed() else { return without() }
        busy = true
        let asked = version
        mac.content { [weak self] result in
            guard let self, !self.ended else { return }
            guard asked == version else { busy = false; return run() }
            guard case .success(let content) = result else { busy = false; return fail() }
            let new = make(content), rest = missing(new)
            gate.expect(only: rest)
            if asked == confirmed, new == plan, !failing {
                busy = false
                // Gone again, so its window is in no picture from now on.
                if gate.isHeld, !mac.onScreen(rest) { release() } else { wait() }
                return
            }
            gate.hold()
            link.update(content, new) { [weak self] error in
                guard let self, !self.ended else { return }
                busy = false
                guard asked == version else { return run() }
                if error != nil { return fail() }
                (plan, confirmed) = (new, asked)
                release()
                if failing || said { (failing, said) = (false, false); onChange?() }
            }
        }
    }

    private func release() {
        let before = gate.passed
        gate.applied(leavingOut: plan.apps, at: mac.now())
        waits = 0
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

    /// An app that is waited for is not in macOS's list yet.
    private func wait() {
        guard !gate.waitsFor.isEmpty else { return }
        guard gate.isHeld else { return later(1) }
        waits += 1
        if waits == 20, !said { said = true; onProblem?(Self.failed) }
        later(waits < 30 ? 0.1 : 1)
    }

    private func fail() {
        gate.hold()
        failing = true
        if !said { said = true; onProblem?(Self.failed); onChange?() }
        later(1)
    }

    /// Without macOS's Screen Recording switch there is no other filter to be had.
    private func without() {
        let asked = version
        let open = { [self] in confirmed = version; failing = false; gate.expect(only: []); gate.applied(leavingOut: [], at: mac.now()); onChange?() }
        if anyway || board.list.isEmpty { return open() }
        gate.hold()
        let refuse = { [self] in
            failing = true
            if !said { said = true; onProblem?(Self.denied) }
            onChange?()
        }
        guard let ask = onAsk?() else { return refuse() }
        asking = true
        ask { [weak self] yes in
            guard let self, !ended else { return }
            asking = false
            if yes { anyway = true; open() } else if asked == version { refuse() } else { run() }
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
