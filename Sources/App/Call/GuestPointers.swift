import AppKit
import Capture

/// A separate, click-through mark per visitor. Like the pen, it is in the monitor capture.
@MainActor
final class GuestPointers {
    private var panel: NSPanel?
    private var labels: [String: NSTextField] = [:]
    private var marks: [String: NSView] = [:]
    private var timers: [String: Task<Void, Never>] = [:]
    private var rings: [String: Date] = [:]
    private let colors: [NSColor] = [.systemBlue, .systemPink, .systemPurple, .systemTeal, .systemOrange]

    static func location(_ x: Double, _ y: Double, in size: CGSize) -> CGPoint {
        CGPoint(x: x * size.width, y: (1 - y) * size.height)
    }

    func show(_ id: String, name: String, display: CGDirectDisplayID, x: Double, y: Double, click: Bool) {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == display }) else { return clear() }
        let window = panel ?? makePanel(screen.frame)
        let label = labels[id] ?? NSTextField(labelWithString: "")
        if labels[id] == nil {
            label.font = .boldSystemFont(ofSize: 14)
            label.textColor = .white
            label.drawsBackground = true
            label.backgroundColor = colors.first { color in !labels.values.contains { $0.backgroundColor == color } } ?? .systemBlue
            window.contentView?.addSubview(label)
            labels[id] = label
            let mark = NSView()
            mark.wantsLayer = true
            mark.layer?.borderWidth = 2
            mark.layer?.borderColor = NSColor.white.cgColor
            window.contentView?.addSubview(mark)
            marks[id] = mark
        }
        if click { rings[id] = Date().addingTimeInterval(0.4) }
        let ring = (rings[id] ?? .distantPast) > Date()
        let size = screen.frame.size, at = Self.location(x, y, in: size)
        let radius: CGFloat = ring ? 15 : 6
        let mark = marks[id]
        mark?.frame = CGRect(x: at.x - radius, y: at.y - radius, width: 2 * radius, height: 2 * radius)
        mark?.layer?.cornerRadius = radius
        mark?.layer?.backgroundColor = label.backgroundColor?.withAlphaComponent(ring ? 0.55 : 1).cgColor
        label.stringValue = String(name.prefix(20))
        label.sizeToFit()
        let left = at.x + 12 + label.frame.width <= size.width ? at.x + 12 : at.x - label.frame.width - 12
        let bottom = at.y > label.frame.height + 12 ? at.y - label.frame.height - 12 : at.y + 12
        label.setFrameOrigin(CGPoint(x: left, y: bottom))
        timers[id]?.cancel()
        timers[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { self?.hide(id) }
        }
    }

    func hide(_ id: String) {
        timers.removeValue(forKey: id)?.cancel()
        rings[id] = nil
        marks.removeValue(forKey: id)?.removeFromSuperview()
        labels.removeValue(forKey: id)?.removeFromSuperview()
    }

    func clear() {
        for id in Array(labels.keys) { hide(id) }
        HideBoard.shared.pointerWindows = []
        panel?.orderOut(nil)
        panel = nil
    }

    private func makePanel(_ frame: CGRect) -> NSPanel {
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = PenPanel.level
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.canHide = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.orderFrontRegardless()
        panel = window
        if window.windowNumber > 0 { HideBoard.shared.pointerWindows = [CGWindowID(window.windowNumber)] }
        return window
    }
}
