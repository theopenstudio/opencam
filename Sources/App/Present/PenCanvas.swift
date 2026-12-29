import AppKit
import Document

/// The clear window over one recorded monitor that the pen draws in. It is the one window of OpenCam that is in the recording
/// and in what guests see. With the pen off every click goes through it. It never takes the keys or the front.
final class PenPanel: NSPanel {
    let canvas: PenCanvas
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Over other apps and under the menu bar, so the menu bar stays where it can be clicked, and under your face and the pill.
    static let level = NSWindow.Level(NSWindow.Level.mainMenu.rawValue - 1)

    @MainActor init(_ canvas: PenCanvas) {
        self.canvas = canvas
        super.init(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = Self.level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        // Hiding OpenCam, as presenting does, leaves it.
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = .readOnly
        // Said out loud both ways: left unsaid, clicks would go through wherever nothing is drawn.
        ignoresMouseEvents = true
        contentView = canvas
    }

    var takesMouse: Bool {
        get { !ignoresMouseEvents }
        set { ignoresMouseEvents = !newValue }
    }
}

/// Lines on layers, so nothing is drawn again while nothing happens.
final class PenCanvas: NSView {
    let monitor: CGDirectDisplayID
    private weak var model: PenModel?
    /// Each line's layers, by its number.
    private var drawn: [Int: (all: CALayer, edge: CAShapeLayer, ink: CAShapeLayer, points: Int)] = [:]
    private var tracking: NSTrackingArea?

    init(_ monitor: CGDirectDisplayID, _ model: PenModel) {
        (self.monitor, self.model) = (monitor, model)
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Drawing on the screen")
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// The lines there are, on this monitor.
    var lines: Int { drawn.count }

    /// Takes away the lines that are gone and draws the new ones. `strokes`: all of them, of every monitor.
    func show(_ strokes: [PenStroke]) {
        let mine = strokes.filter { $0.monitor == monitor }
        let there = Set(mine.map(\.id))
        for (id, one) in drawn where !there.contains(id) {
            one.all.removeFromSuperlayer()
            drawn[id] = nil
        }
        for one in mine { draw(one) }
    }

    func draw(_ stroke: PenStroke) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var one: (all: CALayer, edge: CAShapeLayer, ink: CAShapeLayer, points: Int)
        if let have = drawn[stroke.id] {
            one = have
        } else {
            let new = PenStroke.layers()
            one = (new.all, new.edge, new.ink, -1)
            one.edge.lineWidth = stroke.width.points + 2 * PenStroke.edge
            one.ink.lineWidth = stroke.width.points
            one.ink.strokeColor = stroke.color.cg
            for shape in [one.edge, one.ink] { shape.contentsScale = window?.backingScaleFactor ?? 2 }
            layer?.addSublayer(one.all)
        }
        // A straight line moves its end without a new point.
        if one.points != stroke.points.count || stroke.points.count == 2 {
            let path = PenStroke.path(stroke.points)
            one.edge.path = path
            one.ink.path = path
            one.points = stroke.points.count
        }
        drawn[stroke.id] = one
    }

    // MARK: The mouse

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    override func mouseDown(with event: NSEvent) {
        model?.point()
        model?.began(at: point(event), on: monitor)
    }
    override func mouseDragged(with event: NSEvent) {
        model?.point()
        model?.moved(to: point(event), straight: event.modifierFlags.contains(.shift))
    }
    override func mouseUp(with event: NSEvent) { model?.ended() }
    override func mouseMoved(with event: NSEvent) { model?.point() }
    override func mouseEntered(with event: NSEvent) { model?.point() }
    override func mouseExited(with event: NSEvent) { model?.unpoint() }
    // Nothing under it hears these while the pen is on.
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let new = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(new)
        tracking = new
    }
}
