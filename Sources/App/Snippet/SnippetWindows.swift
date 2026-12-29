import AppKit
import Document
import AVFoundation
import SwiftUI

/// A small window over everything, on every desktop, that never takes the app you are in away from you.
final class SnippetPanel: NSPanel {
    var takesKeys = false
    /// While it takes keys: true when it used one.
    var onKey: ((UInt16) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, takesKeys, onKey?(event.keyCode) == true { return }
        super.sendEvent(event)
    }
    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }

    init(_ content: NSView, level: NSWindow.Level, moves: Bool = false) {
        super.init(contentRect: CGRect(origin: .zero, size: content.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovableByWindowBackground = moves
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
        // The recorder leaves these windows out by itself. This is for a recording picked in macOS's own picker, which can't.
        sharingType = .none
        contentView = content
    }
}

/// Buttons in it work with the first click, though another app is in front. The rest of it can be dragged.
final class SnippetHost<Content: View>: NSHostingView<Content> {
    var drags = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { drags }
}

/// The windows of a quick recording: the picker, the pill, your face, the frame around an area, and the card after it. `sync` makes them what the model says.
@MainActor
final class SnippetWindows: NSObject, NSWindowDelegate {
    private unowned let model: SnippetModel
    let menu: SnippetMenu
    /// Tests: nothing is put on the screen.
    static var isOff = NSClassFromString("XCTestCase") != nil
    /// macOS's own picker is open instead of ours.
    var quiet = false

    private(set) var overlays: [SnippetOverlay] = []
    private var pill: SnippetPanel?, face: SnippetPanel?, outline: SnippetPanel?, card: SnippetPanel?
    private var placing = false
    private var hiding: Timer?

    init(_ model: SnippetModel) {
        self.model = model
        menu = SnippetMenu(model)
    }

    /// Ours that must not be in the picture.
    var hidden: [CGWindowID] { [pill, face, outline].compactMap { $0 }.filter(\.isVisible).map { CGWindowID($0.windowNumber) } }
    /// Your face on the screen.
    var circle: CGRect? { face.map(\.frame) }
    /// What is recorded, or would be.
    var recorded: CGRect? { (model.changing ? overlays.lazy.compactMap(\.view.area).first : nil) ?? model.pick?.rect ?? overlays.lazy.compactMap(\.view.area).first ?? screen.frame }
    /// The display the mouse is on.
    private var screen: NSScreen { NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0] }

    func sync() {
        menu.changed()
        guard !Self.isOff, !NSScreen.screens.isEmpty else { return }
        let phase = model.phase, live = (phase == .starting || model.isRecording) && !model.changing
        syncOverlays((phase == .picking || model.changing) && !quiet)
        syncOutline(live)
        syncFace(live || (phase == .picking || model.changing) && !quiet)
        syncPill(live || phase == .saving)
        syncCard()
    }

    // MARK: Picking

    private func syncOverlays(_ on: Bool) {
        guard on else {
            overlays.forEach { $0.orderOut(nil) }
            overlays = []
            return
        }
        if overlays.isEmpty {
            overlays = NSScreen.screens.map { SnippetOverlay($0, model, self) }
            overlays.forEach { $0.orderFrontRegardless() }
            overlays.first { $0.view.screen == screen }?.makeKeyAndOrderFront(nil)
            // Where it was the last time, ready to be used again.
            if model.mode == .area, let at = model.startArea { overlays.first { $0.view.screen.frame.contains(at) }?.view.begin(with: at) }
        }
        overlays.forEach { $0.view.modeChanged() }
    }

    /// Only one display has an area.
    func picked(on one: SnippetOverlayView) {
        for o in overlays where o.view !== one { o.view.clear() }
        syncFace(true)
    }

    // MARK: While it records

    private func syncPill(_ on: Bool) {
        guard on else { pill?.orderOut(nil); pill = nil; return }
        if let pill {
            answers(pill)
            return fit(pill)
        }
        let host = SnippetHost(rootView: SnippetPill(model: model))
        host.drags = true
        let new = SnippetPanel(host, level: .statusBar, moves: true), at = model.pick?.rect ?? screen.frame
        let on = NSScreen.screens.first { $0.frame.intersects(at) } ?? screen
        new.setFrame(SnippetPlaces.panel(host.fittingSize, near: at, in: on.visibleFrame), display: true)
        new.orderFrontRegardless()
        pill = new
    }

    /// While it asks, Return and Esc answer it. Before and after that the keys stay with the app you are in.
    private func answers(_ pill: SnippetPanel) {
        guard pill.takesKeys != model.asks else { return }
        pill.takesKeys = model.asks
        pill.onKey = { [weak model] key in
            switch key {
            case 53: model?.neverMind()
            case 36, 76: model?.stop()
            default: return false
            }
            return true
        }
        if model.asks { pill.makeKeyAndOrderFront(nil) } else {
            pill.orderOut(nil)
            pill.orderFrontRegardless()
        }
    }

    /// Its words changed. The middle stays where it is.
    private func fit(_ panel: SnippetPanel?) {
        DispatchQueue.main.async {
            guard let panel, let size = panel.contentView?.fittingSize, abs(size.width - panel.frame.width) > 1 || abs(size.height - panel.frame.height) > 1 else { return }
            panel.setFrame(CGRect(x: panel.frame.midX - size.width / 2, y: panel.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        }
    }

    private func syncFace(_ on: Bool) {
        guard on, model.camera.isRunning, let rect = recorded else { face?.orderOut(nil); face = nil; return }
        let new = face ?? {
            let p = SnippetPanel(SnippetFaceView(model.picture), level: .init(NSWindow.Level.screenSaver.rawValue + 1), moves: true)
            p.delegate = self
            face = p
            return p
        }()
        // While it records it stays where you put it.
        if !model.isRecording || model.changing {
            placing = true
            new.setFrame(model.faceSpot(on: rect), display: true)
            placing = false
        }
        new.orderFrontRegardless()
    }

    /// Onto what is recorded now.
    func moveFace() {
        guard let face, let rect = recorded else { return }
        placing = true
        face.setFrame(model.faceSpot(on: rect), display: true)
        placing = false
    }

    func windowDidMove(_ notification: Notification) {
        guard !placing, notification.object as? NSWindow === face else { return }
        model.placeFace()
    }

    private func syncOutline(_ on: Bool) {
        guard on, model.pick?.target.isArea == true, let rect = model.pick?.rect else { outline?.orderOut(nil); outline = nil; return }
        if let outline { return outline.setFrame(rect.insetBy(dx: -4, dy: -4), display: true) }
        let new = SnippetPanel(SnippetOutline(), level: .statusBar)
        new.ignoresMouseEvents = true
        new.setFrame(rect.insetBy(dx: -4, dy: -4), display: true)
        new.orderFrontRegardless()
        outline = new
    }

    // MARK: After it

    private func syncCard() {
        hiding?.invalidate()
        guard model.card != nil else { card?.orderOut(nil); card = nil; return }
        if card == nil {
            let new = SnippetPanel(SnippetHost(rootView: SnippetCard(model: model)), level: .statusBar)
            card = new
        }
        DispatchQueue.main.async { [self] in
            guard let card, let size = card.contentView?.fittingSize else { return }
            let room = (card.isVisible ? card.screen : nil)?.visibleFrame ?? screen.visibleFrame
            card.setFrame(CGRect(x: room.maxX - size.width - 16, y: room.minY + 16, width: size.width, height: size.height), display: true)
            card.orderFrontRegardless()
        }
        hideLater()
    }

    /// The card goes by itself once there is nothing more to wait for and the mouse isn't on it.
    private func hideLater() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, let card = self.card, let what = self.model.card else { return t.invalidate() }
                self.stays += 1
                if card.frame.contains(NSEvent.mouseLocation) { self.stays = 0 }
                switch what {
                case .permission: self.stays = 0
                // The way back is gone.
                case .cancelled: if self.model.thrown == nil { return self.model.show(nil) }
                case .saved(let s): if s.share == nil, s.problem == nil { self.stays = 0 }
                default: break
                }
                if self.stays >= 12 { self.model.show(nil) }
            }
        }
        stays = 0
        RunLoop.main.add(timer, forMode: .common)
        hiding = timer
    }
    private var stays = 0

    /// Brings the main window up, also when it was closed.
    func openMain() {
        guard !Self.isOff else { return }
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps: true)
        if let window = model.app.window, window.isVisible || window.isMiniaturized {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else if Bundle.main.bundleIdentifier != nil {
            // As if the Dock icon was clicked: macOS makes the window again.
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
        }
    }
}

/// Your camera in a circle, or in Present in the shape picked there, the way you see yourself in a mirror. The video has it the right way around.
final class SnippetFaceView: NSView {
    private let picture: AVSampleBufferDisplayLayer
    /// What a right-click opens.
    var makeMenu: (() -> NSMenu)?
    /// Quick screen recording keeps the circle.
    var shape = FaceShape.circle { didSet { if shape != oldValue { needsLayout = true } } }
    /// Comes up while the mouse is on it.
    var controls: NSView? { didSet { oldValue?.removeFromSuperview(); if let controls { controls.isHidden = true; addSubview(controls) } } }

    /// A small number high on the circle, seen without the mouse there. 0: none.
    var badge = 0 {
        didSet {
            guard badge != oldValue else { return }
            number.stringValue = badge > 99 ? "99+" : "\(badge)"
            plate.isHidden = badge == 0
            setAccessibilityValue(badge == 0 ? "" : badge == 1 ? "1 new message" : "\(badge) new messages")
            needsLayout = true
        }
    }
    private let number = NSTextField(labelWithString: ""), plate = NSView()
    var shownBadge: String? { plate.isHidden ? nil : number.stringValue }

    init(_ picture: AVSampleBufferDisplayLayer) {
        self.picture = picture
        super.init(frame: CGRect(x: 0, y: 0, width: 160, height: 160))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.borderColor = NSColor.white.withAlphaComponent(0.7).cgColor
        layer?.borderWidth = 2
        layer?.addSublayer(picture)
        toolTip = "Drag your face to where you want it in the video."
        number.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        number.textColor = .white
        number.alignment = .center
        plate.wantsLayer = true
        plate.layer?.backgroundColor = NSColor(srgbRed: 0.91, green: 0.27, blue: 0.36, alpha: 1).cgColor
        plate.layer?.cornerRadius = 11
        plate.layer?.borderColor = NSColor.white.withAlphaComponent(0.85).cgColor
        plate.layer?.borderWidth = 1.5
        plate.layer?.zPosition = 10
        plate.isHidden = true
        plate.addSubview(number)
        addSubview(plate)
        setAccessibilityElement(true)
        setAccessibilityLabel("Your camera. Drag it to where you want it in the video.")
    }

    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        if controls != nil { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
    }
    override func mouseEntered(with event: NSEvent) { controls?.isHidden = false }
    override func mouseExited(with event: NSEvent) { controls?.isHidden = true }

    override func layout() {
        super.layout()
        if let controls {
            let size = controls.fittingSize
            // High enough that the round ends stay inside the circle, also with four on a small face.
            let r = bounds.width / 2, out = max(0, (size.width - size.height) / 2), room = max(0, r - size.height / 2 - 3)
            let fits = r - (max(0, room * room - out * out)).squareRoot() - size.height / 2
            // A square or a wide face has room low down.
            let y = shape == .circle ? max(bounds.height * 0.1, min(fits, r - size.height / 2)) : max(6, bounds.height * 0.08)
            controls.frame = CGRect(x: (bounds.width - size.width) / 2, y: y, width: size.width, height: size.height)
        }
        // On the circle's edge at the top right, just inside it. In the other shapes, in that corner.
        let width = max(22, number.intrinsicContentSize.width + 12), out = (bounds.width / 2 - 17) * 0.707, corner = max(6, shape.radius(bounds.height) * 0.3)
        plate.frame = shape == .circle ? CGRect(x: bounds.midX + out - width / 2, y: bounds.midY + out - 11, width: width, height: 22)
            : CGRect(x: bounds.maxX - corner - width, y: bounds.maxY - corner - 22, width: width, height: 22)
        let text = number.intrinsicContentSize.height
        number.frame = CGRect(x: 0, y: (22 - text) / 2, width: width, height: text)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = shape.radius(bounds.height)
        picture.setAffineTransform(.identity)
        picture.frame = bounds
        picture.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
        CATransaction.commit()
    }
}

/// Around the area while it is recorded. Not in the video.
final class SnippetOutline: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 2, dy: 2), path = NSBezierPath(rect: r)
        path.lineWidth = 2
        NSColor.black.withAlphaComponent(0.45).setStroke()
        path.stroke()
        path.setLineDash([7, 5], count: 2, phase: 0)
        NSColor.white.withAlphaComponent(0.95).setStroke()
        path.stroke()
    }
}
