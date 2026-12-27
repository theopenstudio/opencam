import AppKit
import SwiftUI

/// A window of any app, as macOS lists it. That needs no permission.
struct SnippetWindow: Equatable {
    let id: CGWindowID, app: String
    /// One of OpenCam's.
    var own = false
    /// In macOS's own places.
    let rect: CGRect

    /// Closed. One that is only hidden or minimized is still there.
    static func isGone(_ id: CGWindowID) -> Bool { (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [Any])?.isEmpty ?? false }

    /// Front to back. Only real windows: no menus, no Dock, none of our small ones.
    @MainActor static func all() -> [SnippetWindow] {
        guard let first = NSScreen.screens.first?.frame, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return [] }
        return list.compactMap { w in
            guard w[kCGWindowLayer] as? Int == 0, (w[kCGWindowAlpha] as? Double ?? 1) > 0.05, let id = w[kCGWindowNumber] as? CGWindowID, let app = w[kCGWindowOwnerName] as? String,
                  let at = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: at), r.width >= 80, r.height >= 60 else { return nil }
            return .init(id: id, app: app, own: w[kCGWindowOwnerPID] as? Int32 == getpid(), rect: SnippetPlaces.flipped(r, first: first))
        }
    }
}

/// Darkens one display while you pick what to record on it.
final class SnippetOverlay: NSPanel {
    let view: SnippetOverlayView
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    @MainActor init(_ screen: NSScreen, _ model: SnippetModel, _ windows: SnippetWindows) {
        view = SnippetOverlayView(screen, model, windows)
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
        contentView = view
        setFrame(screen.frame, display: false)
        makeFirstResponder(view)
    }
}

final class SnippetOverlayView: NSView {
    let screen: NSScreen
    private let model: SnippetModel
    private weak var windows: SnippetWindows?
    /// In macOS's own places.
    private(set) var area: CGRect?
    private(set) var target: SnippetWindow?
    private(set) var mouseHere = false
    private var there: [SnippetWindow] = [], looked = Date.distantPast
    private var drag: Drag?
    private var bar: NSView?, go: NSView?

    private enum Drag {
        case new(from: CGPoint)
        case move(CGRect, from: CGPoint)
        case pull(CGRect, SnippetPlaces.Handle)
    }

    @MainActor init(_ screen: NSScreen, _ model: SnippetModel, _ windows: SnippetWindows?) {
        self.screen = screen
        self.model = model
        self.windows = windows
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        autoresizingMask = [.width, .height]
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        let bar = SnippetHost(rootView: SnippetBar(model: model))
        addSubview(bar)
        self.bar = bar
        mouseHere = screen.frame.contains(NSEvent.mouseLocation)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Pick what to record")
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
    private func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - screen.frame.minX, y: p.y - screen.frame.minY) }

    // MARK: What it shows

    func modeChanged() {
        if model.mode != .area { area = nil }
        target = nil
        look(at: NSEvent.mouseLocation, fresh: true)
        place()
    }

    func clear() {
        guard area != nil || target != nil else { return }
        area = nil
        target = nil
        place()
    }

    /// An area that is there from the start. Return records it, or drag a new one.
    func begin(with r: CGRect) {
        area = r
        windows?.picked(on: self)
        place()
    }

    /// Only for tests and pictures of it.
    func show(area: CGRect?, window: SnippetWindow? = nil, mouse: Bool = true) {
        (self.area, target, mouseHere) = (area, window, mouse)
        place()
    }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        // The choices are on the display with the mouse, or the area.
        bar?.isHidden = !(mouseHere || area != nil) || drag != nil
        if let bar {
            let size = bar.fittingSize, y = max(screen.visibleFrame.minY - screen.frame.minY, 0) + 28
            var box = CGRect(x: (bounds.width - size.width) / 2, y: y, width: size.width, height: size.height)
            // Out of the way of an area that is there.
            if let area = area.map(local), area.intersects(box.insetBy(dx: -8, dy: -60)) {
                let top = bounds.height - (screen.frame.maxY - screen.visibleFrame.maxY) - size.height - 20
                if !area.intersects(CGRect(x: box.minX, y: top, width: box.width, height: box.height)) { box.origin.y = top }
            }
            bar.frame = box
        }
        if let area, drag == nil, !model.changing {
            let go = go ?? {
                let v = SnippetHost(rootView: SnippetGo { [weak self] in self?.record() })
                addSubview(v)
                self.go = v
                return v
            }()
            let size = go.fittingSize
            go.frame = local(SnippetPlaces.panel(size, near: area, in: screen.visibleFrame))
            // The choices never cover the button.
            if let bar, bar.frame.intersects(go.frame.insetBy(dx: -6, dy: -6)) {
                let up = go.frame.maxY + 12, down = go.frame.minY - 12 - bar.frame.height
                bar.frame.origin.y = down >= 8 ? down : up
            }
        } else {
            go?.removeFromSuperview()
            go = nil
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let mode = model.mode
        let hole: CGRect? = mode == .area ? area.map(local) : mode == .window ? target.map { local($0.rect).intersection(bounds) } : mouseHere ? bounds : nil
        // Darker before anything is picked would hide what you are looking for.
        NSColor.black.withAlphaComponent(hole == nil ? 0.32 : 0.5).setFill()
        let dark = NSBezierPath(rect: bounds)
        if let hole { dark.append(NSBezierPath(rect: hole)); dark.windingRule = .evenOdd }
        dark.fill()
        if let hole {
            // A window with nothing on it lets clicks through to the app under it.
            NSColor.white.withAlphaComponent(0.012).setFill()
            hole.fill()
            let edge = NSBezierPath(rect: mode == .screen ? hole.insetBy(dx: 3, dy: 3) : hole.insetBy(dx: -1, dy: -1))
            edge.lineWidth = mode == .area ? 2 : 6
            (mode == .area ? NSColor.white : NSColor(Kit.stop)).setStroke()
            edge.stroke()
        }
        if mode == .area, let area {
            if drag == nil {
                for h in SnippetPlaces.Handle.allCases {
                    let p = local(h.point(on: area)), dot = NSBezierPath(ovalIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
                    NSColor.white.setFill()
                    dot.fill()
                    NSColor.black.withAlphaComponent(0.4).setStroke()
                    dot.lineWidth = 1
                    dot.stroke()
                }
            }
            let r = local(area)
            say("\(Int(area.width)) x \(Int(area.height))", size: 12, at: CGPoint(x: r.midX, y: go.map { $0.frame.minY > r.midY } ?? false || r.maxY + 60 > bounds.height ? r.maxY - 26 : r.maxY + 20))
        } else if mouseHere {
            let middle = hole.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: bounds.midX, y: bounds.midY)
            switch mode {
            case .area: say(mode.hint, size: 20, at: middle, also: model.changing ? "Let go, and it goes on in the same video. Esc goes on with what you had." : "Or click a window to start with its size. Esc closes this.")
            case .window: target == nil ? say(mode.hint, size: 20, at: middle, also: model.changing ? "Esc goes on with what you had." : "Esc closes this.") : say("Click to record \(target!.app)", size: 17, at: middle)
            case .screen: say("Click to record this screen", size: 20, at: middle, also: screen.localizedName)
            }
        }
    }

    private func say(_ text: String, size: Double, at p: CGPoint, also more: String? = nil) {
        let all = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white])
        if let more { all.append(.init(string: "\n" + more, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white.withAlphaComponent(0.88)])) }
        let way = NSMutableParagraphStyle()
        way.alignment = .center
        way.lineSpacing = 4
        all.addAttribute(.paragraphStyle, value: way, range: NSRange(location: 0, length: all.length))
        let box = all.boundingRect(with: CGSize(width: 700, height: 200), options: .usesLineFragmentOrigin), r = CGRect(x: p.x - box.width / 2, y: p.y - box.height / 2, width: box.width, height: box.height)
        NSColor.black.withAlphaComponent(0.72).setFill()
        let back = r.insetBy(dx: -size * 0.9, dy: -size * 0.5)
        NSBezierPath(roundedRect: back, xRadius: min(16, back.height / 2), yRadius: min(16, back.height / 2)).fill()
        all.draw(with: r, options: .usesLineFragmentOrigin)
    }

    // MARK: The mouse

    private func look(at p: CGPoint, fresh: Bool = false) {
        guard model.mode != .screen else { return }
        // Windows open and move while you look for one.
        if fresh || Date().timeIntervalSince(looked) > 0.4 { (there, looked) = (SnippetWindow.all(), Date()) }
        guard model.mode == .window else { return }
        let now = screen.frame.contains(p) ? there.first { $0.rect.contains(p) } : nil
        if now != target { target = now; needsDisplay = true }
    }

    override func mouseEntered(with event: NSEvent) {
        mouseHere = true
        window?.makeKey()
        place()
    }

    override func mouseExited(with event: NSEvent) {
        mouseHere = false
        target = nil
        place()
    }

    override func mouseMoved(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        if !mouseHere { mouseHere = true; place() }
        look(at: p)
        cursor(at: p)
    }

    private func cursor(at p: CGPoint) {
        guard model.mode == .area else { return NSCursor.pointingHand.set() }
        let q = local(p)
        if [bar, go].contains(where: { $0.map { !$0.isHidden && $0.frame.contains(q) } ?? false }) { return NSCursor.arrow.set() }
        guard let area else { return NSCursor.crosshair.set() }
        if let h = SnippetPlaces.handle(at: p, on: area) { return (h.x == 0 ? NSCursor.resizeUpDown : h.y == 0 ? .resizeLeftRight : .crosshair).set() }
        (area.contains(p) ? NSCursor.openHand : .crosshair).set()
    }

    override func mouseDown(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        switch model.mode {
        case .window:
            look(at: p, fresh: true)
            if let target { model.record(window: target) }
        case .screen: model.record(screen: screen)
        case .area:
            if let area, let h = SnippetPlaces.handle(at: p, on: area) { drag = .pull(area, h) }
            else if let area, area.contains(p) { event.clickCount == 2 ? record() : (drag = .move(area, from: p)) }
            else { drag = .new(from: p); area = nil }
            place()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        switch drag {
        case .new(let from)?: area = SnippetPlaces.area(from: from, to: p, in: screen.frame)
        case .move(let r, let from)?: area = SnippetPlaces.moved(r, by: CGSize(width: p.x - from.x, height: p.y - from.y), in: screen.frame)
        case .pull(let r, let h)?: area = SnippetPlaces.resized(r, h, to: p, in: screen.frame)
        case nil: return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let was = drag else { return }
        drag = nil
        let p = NSEvent.mouseLocation
        if case .new = was, area.map(SnippetPlaces.isArea) != true {
            // A click, not a drag: the window under it is a good start.
            look(at: p, fresh: true)
            area = there.first { $0.rect.contains(p) }.map { $0.rect.intersection(screen.frame).integral }.flatMap { SnippetPlaces.isArea($0) ? $0 : nil }
        }
        if area != nil { windows?.picked(on: self) }
        place()
        // In the middle of a recording, letting go is enough.
        if model.changing, area != nil { record() }
    }

    private func record() {
        guard let area else { return }
        model.record(area: area, on: screen)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: area != nil && model.mode == .area && !model.changing ? clear() : model.cancelPicking()
        case 36, 76:
            switch model.mode {
            case .area: record()
            case .window: if let target { model.record(window: target) }
            case .screen: if mouseHere { model.record(screen: screen) }
            }
        case 123...126:
            guard let area else { return }
            let by = event.modifierFlags.contains(.shift) ? 10.0 : 1
            let d = event.keyCode == 123 ? CGSize(width: -by, height: 0) : event.keyCode == 124 ? CGSize(width: by, height: 0) : CGSize(width: 0, height: event.keyCode == 125 ? -by : by)
            self.area = SnippetPlaces.moved(area, by: d, in: screen.frame)
            place()
        default:
            switch event.charactersIgnoringModifiers {
            case "1": model.choose(.area)
            case "2": model.choose(.window)
            case "3": model.choose(.screen)
            default: break  // no beep
            }
        }
    }
}
