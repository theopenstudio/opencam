import AppKit
import Capture
import Combine
import CoreMedia
import Document

/// Writes down the pointer and the clicks while a take records and a monitor is in it. See `PointerTrack`.
/// Only mouse events are asked for, which needs no permission. Keys never are.
@MainActor
final class PointerRecorder {
    /// Where a recorded monitor is, in macOS's own places: counted from the bottom left of the first display.
    typealias Monitor = (number: Int, frame: CGRect)

    enum Input {
        case down(PointerTrack.Button, count: Int), up(PointerTrack.Button, count: Int)
        case scroll(dx: Double, dy: Double)
    }

    /// Scrolling with less than this between two steps is one burst.
    static let burst = 0.25

    // macOS, for tests to put their own in place of.
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }
    /// In place of the take's clock.
    var now: (() -> CMTime?)?
    /// False once the take is stopping: what goes away then is not something that happened in it.
    var taking: () -> Bool = { true }
    /// Starts hearing the mouse, and returns how to stop.
    var listen: (@escaping @MainActor (Input) -> Void) -> () -> Void = PointerRecorder.mouseEvents

    private var movie: URL?
    private var time: () -> CMTime? = { nil }
    private var screens: () -> [Monitor] = { [] }
    private var track = PointerTrack()
    /// The monitors that are in the take now, and their sizes.
    private var open: [Int: CGSize] = [:]
    /// The last place that was written, in points from the monitor's top left. nil: none, or it has left.
    private var last: (n: Int, at: CGPoint)?
    private var scroll: (event: PointerTrack.Event, until: Double)?
    private var timer: Timer?
    private var unlisten: (() -> Void)?
    private var watching: AnyCancellable?
    private var pending = ""
    private var written = ProcessInfo.processInfo.systemUptime
    private var log: PointerLog?

    var isSampling: Bool { timer != nil }

    /// `time` is where the take is, nil while paused. `screens` are the recorded monitors now.
    func begin(movie: URL, time: @escaping () -> CMTime?, screens: @escaping () -> [Monitor]) {
        if self.movie != nil { finish(at: .greatestFiniteMagnitude) }
        // What is there is another recording's.
        guard PointerTrack.files(for: movie).isEmpty else { return }
        (self.movie, self.time, self.screens) = (movie, time, screens)
        (track, open, last, scroll, pending, log) = (PointerTrack(), [:], nil, nil, "", nil)
        screensChanged()
    }

    /// Asks again when one of these says so: monitors come and go during a take. Said just before the change, so it is looked at after.
    func follow(_ changes: some Publisher<Void, Never>) {
        watching = changes.receive(on: DispatchQueue.main).sink { [weak self] in MainActor.assumeIsolated { self?.screensChanged() } }
    }

    func screensChanged() {
        guard movie != nil else { return }
        tick()
    }

    /// One look: which monitors there are, and where the pointer is.
    func tick() {
        guard movie != nil else { return }
        let there = screens()
        run(!there.isEmpty || !open.isEmpty)
        guard let t = seconds() else { return }
        for n in open.keys.sorted() where there.first(where: { $0.number == n })?.frame.size != open[n] {
            open[n] = nil
            add(.closed(n: n, at: t))
        }
        for one in there.sorted(by: { $0.number < $1.number }) where open[one.number] == nil {
            open[one.number] = one.frame.size
            add(.opened(.init(n: one.number, from: t, to: t, w: one.frame.width, h: one.frame.height)))
            last = nil
        }
        if let (n, at, x, y) = place(in: there) {
            if last?.n != n || hypot(at.x - last!.at.x, at.y - last!.at.y) > 0.5 {
                last = (n, at)
                add(.moved(t: t, n: n, x: x, y: y))
            }
        } else if last != nil {
            last = nil
            add(.moved(t: t, n: -1, x: 0, y: 0))
        }
        if let s = scroll, t - s.until >= Self.burst { endScroll() }
        if !pending.isEmpty, pending.utf8.count > 4000 || ProcessInfo.processInfo.systemUptime - written >= 1 { write() }
        if there.isEmpty, open.isEmpty {
            endScroll()
            write()
            run(false)
        }
    }

    /// The pointer over a recorded monitor, as fractions from its top left. nil: over none, and nothing about it is kept.
    private func place(in there: [Monitor]) -> (Int, CGPoint, Double, Double)? {
        let p = mouse()
        guard let one = there.first(where: { NSMouseInRect(p, $0.frame, false) }), one.frame.width > 0, one.frame.height > 0 else { return nil }
        let at = CGPoint(x: p.x - one.frame.minX, y: one.frame.maxY - p.y)
        return (one.number, at, PointerTrack.part(at.x / one.frame.width), PointerTrack.part(at.y / one.frame.height))
    }

    private func seconds() -> Double? {
        guard taking(), let t = (now ?? time)(), t.isNumeric else { return nil }
        return PointerTrack.ms(max(0, t.seconds))
    }

    private func take(_ input: Input) {
        // The monitor it is on may have only just come.
        tick()
        guard movie != nil, let t = seconds(), let (n, _, x, y) = place(in: screens()) else { return }
        var e: PointerTrack.Event
        switch input {
        case let .down(b, c): e = .init(t: t, k: .down, n: n, x: x, y: y, b: b, c: c)
        case let .up(b, c): e = .init(t: t, k: .up, n: n, x: x, y: y, b: b, c: c)
        case let .scroll(dx, dy):
            guard dx != 0 || dy != 0 else { return }
            if var s = scroll, s.event.n == n, t - s.until < Self.burst {
                s.event.dx = PointerTrack.part((s.event.dx ?? 0) + dx)
                s.event.dy = PointerTrack.part((s.event.dy ?? 0) + dy)
                scroll = (s.event, t)
            } else {
                endScroll()
                scroll = (.init(t: t, k: .scroll, n: n, x: x, y: y, dx: PointerTrack.part(dx), dy: PointerTrack.part(dy)), t)
            }
            return
        }
        add(.event(e))
    }

    private func endScroll() {
        if let s = scroll { add(.event(s.event)) }
        scroll = nil
    }

    private func add(_ entry: PointerTrack.Entry) {
        track.add(entry)
        pending += entry.line
    }

    /// Off the main thread, so a slow disk holds nothing up. No file until there is a monitor.
    private func write() {
        written = ProcessInfo.processInfo.systemUptime
        guard let movie, !pending.isEmpty, !track.screens.isEmpty else { return }
        if log == nil { log = PointerLog(PointerTrack.log(for: movie)) }
        log?.append(pending)
        pending = ""
    }

    /// The timer and the mouse events are there only while there is something to record.
    private func run(_ on: Bool) {
        guard on != (timer != nil) else { return }
        guard on else {
            timer?.invalidate()
            timer = nil
            unlisten?()
            unlisten = nil
            return
        }
        let new = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(new, forMode: .common)
        timer = new
        unlisten = listen { [weak self] in self?.take($0) }
    }

    /// The take ended at `end`. A take that never had a monitor gets no file.
    func finish(at end: Double) {
        guard let movie else { return }
        endScroll()
        write()
        run(false)
        watching = nil
        self.movie = nil
        log?.close()
        log = nil
        guard !track.screens.isEmpty else { return }
        // Those still there lasted to the end.
        for n in open.keys { track.add(.closed(n: n, at: .greatestFiniteMagnitude)) }
        var end = end
        if end == .greatestFiniteMagnitude { end = max(track.moves.t.last ?? 0, track.screens.map(\.from).max() ?? 0) }
        track.end(at: end)
        // If it can't be saved, the log stays and can still be read.
        if (try? track.save(for: movie)) != nil { try? FileManager.default.removeItem(at: PointerTrack.log(for: movie)) }
        (track, open) = (PointerTrack(), [:])
    }

    private static func mouseEvents(_ heard: @escaping @MainActor (Input) -> Void) -> () -> Void {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel]
        let got: (NSEvent) -> Void = { event in
            let input: Input? = switch event.type {
            case .leftMouseDown: .down(.left, count: event.clickCount)
            case .leftMouseUp: .up(.left, count: event.clickCount)
            case .rightMouseDown: .down(.right, count: event.clickCount)
            case .rightMouseUp: .up(.right, count: event.clickCount)
            case .otherMouseDown: .down(.other, count: event.clickCount)
            case .otherMouseUp: .up(.other, count: event.clickCount)
            case .scrollWheel: .scroll(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
            default: nil
            }
            if let input { MainActor.assumeIsolated { heard(input) } }
        }
        // One hears the other apps, one hears ours. The small windows over a monitor are never in the picture, so a click on them isn't either.
        let all = [NSEvent.addGlobalMonitorForEvents(matching: mask, handler: got),
                   NSEvent.addLocalMonitorForEvents(matching: mask) { if $0.window?.sharingType != NSWindow.SharingType.none { got($0) }; return $0 }]
        return { all.compactMap { $0 }.forEach(NSEvent.removeMonitor) }
    }
}

/// The log of one take, added to in the background.
private final class PointerLog: @unchecked Sendable {
    private let queue = DispatchQueue(label: "recorder.pointer", qos: .utility)
    private var file: FileHandle?  // queue
    private var synced = Date()  // queue

    init(_ url: URL) {
        queue.async { [self] in
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else { return }
            file = try? FileHandle(forWritingTo: url)
        }
    }

    func append(_ text: String) {
        queue.async { [self] in
            try? file?.write(contentsOf: Data(text.utf8))
            // Onto the disk now and then, in case the power goes.
            guard Date().timeIntervalSince(synced) >= 5 else { return }
            synced = Date()
            try? file?.synchronize()
        }
    }

    func close() {
        queue.sync {
            try? file?.close()
            file = nil
        }
    }
}

extension AppModel {
    /// The take has begun. The pointer is written down whenever a whole monitor is in it, not a window or an app.
    func beginPointer(_ movie: URL) {
        pointer.taking = { [weak self] in self?.isTaking == true }
        pointer.begin(movie: movie, time: { [engine] in engine.fileTime }, screens: { [weak self] in self?.pointerScreens ?? [] })
        pointer.follow(Publishers.Merge3(scene.$screenSize.map { _ in }, scene.$monitorSizes.map { _ in }, present.$monitors.map { _ in }))
    }

    private var pointerScreens: [PointerRecorder.Monitor] {
        let presented = present.recorded
        if !presented.isEmpty { return presented }
        // A monitor that was added with Add screen, not Present.
        guard scene.screenSize != nil, let id = scene.screen.monitorID, let on = NSScreen.screens.first(where: { $0.displayID == id }) else { return [] }
        return [(0, on.frame)]
    }
}
