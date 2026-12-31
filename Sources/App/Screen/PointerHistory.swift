import AppKit
import Capture
import CoreMedia
import Document

/// Samples shared-source changes without retaining pointer positions or window information.
@MainActor
final class PointerHistory {
    struct Source {
        let screen: Int
        var display: CGDirectDisplayID?
        var windows: Set<CGWindowID> = []
        var processes: Set<pid_t> = []
    }

    private(set) var changes: [SceneFile.PointerChange] = []
    private var time: () -> CMTime? = { nil }
    private var sources: () -> [Source] = { [] }
    private var timer: Timer?

    func begin(time: @escaping () -> CMTime?, sources: @escaping () -> [Source]) {
        timer?.invalidate()
        (self.time, self.sources) = (time, sources)
        changes = []
        tick()
        let next = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.tick()
            }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    func finish(at duration: Double) {
        timer?.invalidate()
        timer = nil
        time = { nil }
        sources = { [] }
        changes.removeAll { $0.at >= duration }
    }

    private func tick() {
        guard let t = time(), t.isNumeric else { return }
        let choices = sources()
        guard !choices.isEmpty else { return note(nil, at: t.seconds) }
        let mouse = NSEvent.mouseLocation
        let scoped = choices.contains { !$0.windows.isEmpty || !$0.processes.isEmpty }
        let window = scoped ? PresentModel.window(at: mouse) : nil
        let display = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }?.displayID
        note(Self.screen(in: choices, display: display, window: window), at: t.seconds)
    }

    /// Prefer the precise source selected in the system picker, then the shared display.
    static func screen(in sources: [Source], display: CGDirectDisplayID?, window: (CGWindowID, pid_t)?) -> Int? {
        if let (id, pid) = window {
            if let window = sources.first(where: { $0.windows.contains(id) }) { return window.screen }
            if let app = sources.first(where: { $0.processes.contains(pid) }) { return app.screen }
        }
        guard let display else { return nil }
        return sources.first { $0.display == display }?.screen
    }

    func note(_ screen: Int?, at t: Double) {
        guard t.isFinite, t >= 0, changes.last?.screen != screen else { return }
        if let last = changes.last {
            guard t >= last.at else { return }
            if t == last.at {
                changes.removeLast()
                guard changes.last?.screen != screen else { return }
            }
        }
        changes.append(.init(at: t, screen: screen))
    }
}
