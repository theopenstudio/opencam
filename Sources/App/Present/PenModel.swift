import AppKit
import Capture
import Carbon.HIToolbox
import Document

/// The pen: draw on the screen while you present. It has the lines, a clear window over each recorded monitor, the strip at the
/// pill and the keys. The lines are only in those windows, so they are in the screen's video and nothing new is saved.
@MainActor
final class PenModel {
    private unowned let present: PresentModel
    private(set) var isOn = false
    /// Every line there is, of every monitor, the newest last.
    private(set) var strokes: [PenStroke] = []
    /// By the monitor each is on.
    private(set) var panels: [CGDirectDisplayID: PenPanel] = [:]
    /// Colors, widths, undo and clear, at the pill while the pen is on.
    private(set) var strip: SnippetPanel?
    private var stripView: SnippetHost<PenStrip>?
    /// The line being drawn.
    private var live: Int?
    private var numbers = 0
    private var toggleKey: AnyObject?, offKey: AnyObject?, undoKey: AnyObject?
    private var pointer: NSCursor?
    private let store = UserDefaults.standard

    /// Where the pictures of a monitor hear which windows of ours are in them.
    var board = HideBoard.shared
    /// Takes a key from every app until what it returns is let go: the key, its modifiers, a number of its own, and what it does.
    /// Tests put their own, so a test run takes no key of this Mac.
    var hotKey: @MainActor (Int, Int, Int, @escaping @MainActor () -> Void) -> AnyObject? = { code, flags, number, act in
        // The keys are dropped from in here, so what they do waits until macOS is done with this one.
        SnippetWindows.isOff ? nil : GlobalKeys([code], first: number, with: flags) { _ in DispatchQueue.main.async { MainActor.assumeIsolated { act() } } }
    }

    init(_ present: PresentModel) { self.present = present }

    // MARK: What it draws with

    /// Both remembered.
    var color: PenColor {
        get { store.string(forKey: "penColor").flatMap(PenColor.init) ?? .red }
        set { store.set(newValue.rawValue, forKey: "penColor"); picked() }
    }
    var width: PenWidth {
        get { store.string(forKey: "penWidth").flatMap(PenWidth.init) ?? .thin }
        set { store.set(newValue.rawValue, forKey: "penWidth"); picked() }
    }

    private func picked() {
        pointer = nil
        placeStrip()
        point()
    }

    // MARK: On and off

    func toggle() { set(!isOn) }

    /// Off, what was drawn stays. It only goes with Clear, and when presenting ends.
    func set(_ on: Bool) {
        guard on != isOn, !on || present.isOn else { return }
        ended()
        isOn = on
        for panel in panels.values { panel.takesMouse = on }
        registerKeys()
        present.windows.sync()
        guard !SnippetWindows.isOff else { return }
        if on {
            PenPointer.allow(true)
            point()
        } else {
            NSCursor.arrow.set()
            PenPointer.allow(false)
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: on ? "Pen on. Drag to draw. Escape turns it off." : "Pen off.", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Presenting started.
    func start() { registerKeys() }

    /// Presenting is over, and the lines go with it.
    func end() {
        set(false)
        strokes = []
        dropKeys()
        sync()
    }

    // MARK: Keys

    /// Control Option D while you present, and Esc and Command Z while the pen is on. Off, every app has them again.
    func registerKeys() {
        dropKeys()
        guard present.isOn else { return }
        if SnippetMenu.hasKey {
            let key = SnippetKey.pen
            toggleKey = hotKey(key.code, key.modifiers, 130) { [weak self] in self?.toggle() }
        }
        guard isOn else { return }
        offKey = hotKey(kVK_Escape, 0, 131) { [weak self] in self?.set(false) }
        undoKey = hotKey(kVK_ANSI_Z, cmdKey, 132) { [weak self] in self?.undo() }
    }

    /// Also while other keys are typed in Settings.
    func dropKeys() { (toggleKey, offKey, undoKey) = (nil, nil, nil) }

    // MARK: Drawing

    func began(at point: CGPoint, on monitor: CGDirectDisplayID) {
        guard isOn else { return }
        numbers += 1
        live = numbers
        strokes.append(.init(id: numbers, monitor: monitor, color: color, width: width, points: [point]))
        draw(strokes[strokes.count - 1])
    }

    /// `straight`: with Shift held, one line from where it started.
    func moved(to point: CGPoint, straight: Bool) {
        guard let live, let i = strokes.lastIndex(where: { $0.id == live }), let first = strokes[i].points.first, let last = strokes[i].points.last else { return }
        if straight {
            strokes[i].points = [first, point]
        } else {
            guard hypot(point.x - last.x, point.y - last.y) >= 1 else { return }
            strokes[i].points.append(point)
        }
        draw(strokes[i])
    }

    func ended() {
        guard live != nil else { return }
        live = nil
        // Undo and Clear are there now.
        placeStrip()
    }

    private func draw(_ stroke: PenStroke) { panels[stroke.monitor]?.canvas.draw(stroke) }

    private func isShown(_ stroke: PenStroke) -> Bool { present.monitors.contains { $0.id == stroke.monitor } }
    /// A line of a monitor that is not in the take now is left for when it is.
    var canUndo: Bool { strokes.contains(where: isShown) }

    func undo() {
        live = nil
        guard let i = strokes.lastIndex(where: isShown) else { return }
        strokes.remove(at: i)
        redraw()
    }

    func clear() {
        live = nil
        strokes = []
        redraw()
    }

    private func redraw() {
        for panel in panels.values { panel.canvas.show(strokes) }
        placeStrip()
    }

    // MARK: The windows

    /// One over each recorded monitor, there as long as you present, also with the pen off: that is where the lines are.
    func sync() {
        let monitors = present.isOn ? present.monitors : []
        for (id, panel) in panels where !monitors.contains(where: { $0.id == id }) {
            panel.orderOut(nil)
            panels[id] = nil
        }
        for monitor in monitors {
            let panel = panels[monitor.id] ?? make(monitor.id)
            if panel.frame != monitor.frame { panel.setFrame(monitor.frame, display: true) }
            if !SnippetWindows.isOff, !panel.isVisible { panel.orderFrontRegardless() }
        }
        board.ink = Set(panels.values.compactMap { $0.windowNumber > 0 ? CGWindowID($0.windowNumber) : nil })
        placeStrip()
    }

    private func make(_ monitor: CGDirectDisplayID) -> PenPanel {
        let panel = PenPanel(PenCanvas(monitor, self))
        panel.takesMouse = isOn
        panels[monitor] = panel
        // A monitor that was in the take before has its lines again.
        panel.canvas.show(strokes)
        return panel
    }

    // MARK: The strip

    /// Where the strip is. nil: the pen is off.
    var stripRect: CGRect? {
        guard isOn, let pill = present.windows.pillRect, let monitor = present.monitor else { return nil }
        let side = present.windows.side(of: pill, on: monitor)
        return PillPlaces.strip(pill: pill, above: side.above, face: side.face, in: monitor.room)
    }

    var stripNow: PenStrip {
        PenStrip(color: color, width: width, undo: canUndo, clear: !strokes.isEmpty, key: SnippetMenu.hasKey ? .pen : nil, model: self)
    }

    /// Also while your face is dragged, as the pill goes along.
    func placeStrip() {
        guard let at = stripRect else { strip?.orderOut(nil); return }
        let panel = strip ?? makeStrip()
        stripView?.rootView = stripNow
        panel.setFrame(at.insetBy(dx: -Icy.shadow, dy: -Icy.shadow), display: true)
        if !SnippetWindows.isOff { panel.orderFrontRegardless() }
    }

    private func makeStrip() -> SnippetPanel {
        let view = SnippetHost(rootView: stripNow)
        view.sizingOptions = []
        // Level with what opens from the pill, and under the pill, so it can never be over Stop.
        let new = SnippetPanel(view, level: PresentWindows.dropLevel)
        (strip, stripView) = (new, view)
        return new
    }

    // MARK: The pointer

    /// The dot, while the mouse is where the pen draws.
    func point() {
        guard isOn, !SnippetWindows.isOff else { return }
        let under = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard panels.values.contains(where: { $0.windowNumber == under }) else { return }
        let cursor = pointer ?? PenPointer.cursor(color, width)
        pointer = cursor
        cursor.set()
    }

    func unpoint() {
        guard !SnippetWindows.isOff else { return }
        NSCursor.arrow.set()
    }
}
