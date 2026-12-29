import AppKit
import AVFoundation
import Capture
import Document
import SwiftUI

/// Your face, your guest's, the card at the door, the panel, and a rim on every monitor that is recorded. `sync` makes them what the model says. Neither is ever in the recording: all of OpenCam is left out of it.
@MainActor
final class PresentWindows: NSObject, NSWindowDelegate {
    private unowned let model: PresentModel
    /// By the monitor each is on.
    private(set) var rims: [CGDirectDisplayID: SnippetPanel] = [:]
    private(set) var face: SnippetPanel?
    /// Holds the call's page while presenting: a page in a hidden window is slowed down and stops drawing.
    private(set) var guest: SnippetPanel?
    private(set) lazy var guestView = PresentGuestView()
    private var held: NSView?
    /// Where the page was last told to draw each guest.
    private var placed: [String: CGRect]?, placedRound = false
    /// The chat, while you present with a call.
    private(set) var chat: SnippetPanel?
    private(set) var chatView: PresentChatView?
    private var card: SnippetPanel?, cardView: SnippetHost<PresentDoor>?
    /// The panel: its glass, which clicks go through, the buttons over it, and the pill while it is hidden.
    private(set) var glass: SnippetPanel?, panel: SnippetPanel?, pill: SnippetPanel?
    private(set) var panelView: PanelContent?
    private var pillView: SnippetHost<PresentPill>?
    /// For tests, as nothing is hidden there.
    var willHide: (() -> Void)?
    private var placing = false, isHidden = false
    private var settling: Timer?
    private var back: NSObjectProtocol?
    /// Your camera, from the frames the take gets anyway.
    private lazy var picture: AVSampleBufferDisplayLayer = {
        let layer = camera?.faceDisplay ?? AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspectFill
        return layer
    }()
    private var camera: CaptureEngine? { model.app.engine as? CaptureEngine }

    init(_ model: PresentModel) { self.model = model }

    /// What there should be: a rim around each recorded monitor, one face, the guest's window while there is a call, the card at the door, and the panel or its pill.
    var wanted: (rims: [CGDirectDisplayID: CGRect], face: CGRect?, guest: CGRect?, chat: CGRect?, door: PresentModel.Door?, panel: CGRect?, pill: CGRect?) {
        guard model.isOn else { return ([:], nil, nil, nil, nil, nil, nil) }
        let guest = model.hasGuest || model.pageView() != nil ? guestFrame : nil
        return (Dictionary(model.monitors.map { ($0.id, $0.frame) }) { a, _ in a }, model.showsFace ? model.circle : nil, guest, model.chatUp ? model.chatRect : nil, model.door, model.panelRect, model.pillRect)
    }

    /// With nobody in yet the page still has a window, the size of a small picture, where nobody sees it.
    private var guestFrame: CGRect {
        let at = model.row.rect
        guard !model.hasGuest, let monitor = model.monitor else { return at }
        return SnippetPlaces.kept(CGRect(x: at.midX - 160, y: at.midY - 90, width: 320, height: 180), in: monitor.frame)
    }

    /// It is being dragged, or was a moment ago.
    var isDragging: Bool { settling?.isValid == true }

    func sync() {
        camera?.showsFace = model.showsFace
        // First, so the page is in its window before the big one hides, and out of it before the big one is back.
        hold()
        arrangeGuests()
        model.placePanel()
        readChat()
        if !model.panelUp || !model.mailOpen { releasePanel() }
        guard !SnippetWindows.isOff else { return }
        guard model.isOn else { return close() }
        let wanted = wanted
        // Before the lines, which lie over it, and before the faces, the chat and the card.
        showPanel(wanted.panel)
        showPill(wanted.pill)
        for (id, edge) in rims where wanted.rims[id] == nil {
            remove(edge)
            rims[id] = nil
        }
        for (id, frame) in wanted.rims {
            let old = rims[id], edge = old ?? Self.makeRim()
            if old == nil || edge.frame != frame { edge.setFrame(frame, display: true) }
            edge.orderFrontRegardless()
            rims[id] = edge
        }
        if let at = wanted.face {
            let circle = face ?? makeFace(picture)
            circle.delegate = self
            placing = true
            circle.setFrame(at, display: true)
            placing = false
            circle.orderFrontRegardless()
            face = circle
        } else {
            face?.orderOut(nil)
        }
        showGuests()
        showChat(wanted.chat)
        (face?.contentView as? SnippetFaceView).map { $0.shape = model.faceShape; $0.badge = model.chatNew; $0.needsLayout = true }
        syncCard(wanted.door)
    }

    // MARK: The panel

    /// Under the faces, the chat and the card at the door.
    private static let panelLevel = NSWindow.Level.screenSaver

    private func showPanel(_ at: CGRect?) {
        guard let at, let monitor = model.monitor else {
            glass?.orderOut(nil)
            panel?.orderOut(nil)
            return
        }
        let back = glass ?? {
            let new = SnippetPanel(PanelGlass(), level: Self.panelLevel)
            new.ignoresMouseEvents = true
            return new
        }()
        glass = back
        (back.contentView as? PanelGlass)?.right = model.panelRight
        back.setFrame(at, display: true)
        back.orderFrontRegardless()
        let front = panel ?? makePanel()
        let state = model.panelState, height = PanelPlaces.height(state)
        let place = PanelPlaces.buttons(height, in: monitor.room, right: model.panelRight)
        panelView?.host.rootView = PresentPanel(state: state, model: model, clock: model.app.clock, scrolls: height > place.height)
        front.setFrame(place, display: true)
        front.orderFrontRegardless()
    }

    func makePanel() -> SnippetPanel {
        let view = PanelContent(PresentPanel(state: model.panelState, model: model, clock: model.app.clock))
        let new = SnippetPanel(view, level: Self.panelLevel)
        (panel, panelView) = (new, view)
        return new
    }

    private func showPill(_ at: CGRect?) {
        guard let at else { pill?.orderOut(nil); return }
        let view = PresentPill(waiting: model.knocks().count, paused: model.isPaused, right: model.panelRight, model: model, clock: model.app.clock)
        let host = pillView ?? SnippetHost(rootView: view)
        host.rootView = view
        pillView = host
        let new = pill ?? SnippetPanel(host, level: Self.panelLevel)
        pill = new
        new.setFrame(at, display: true)
        new.orderFrontRegardless()
    }

    func releasePanel() { panelView?.release() }

    /// What is on screen is read. The main window is hidden while presenting, so its chat reads nothing.
    private func readChat() {
        let chat = model.app.call.chat
        chat.studioCovered = model.isOn
        chat.shows(.present, model.chatUp)
        if !model.chatUp { chatView?.release() }
    }

    func syncChat() {
        readChat()
        guard !SnippetWindows.isOff else { return }
        showChat(wanted.chat)
    }

    private func showChat(_ at: CGRect?) {
        guard let at else { chat?.orderOut(nil); return }
        let panel = chat ?? makeChat()
        // While it is dragged it is where the mouse has it.
        if chatView?.isHeld != true, panel.frame != at { panel.setFrame(at, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// The same level as your face, and every desktop.
    func makeChat() -> SnippetPanel {
        let view = PresentChatView(model)
        let panel = SnippetPanel(view, level: Self.faceLevel)
        panel.setFrame(model.chatRect, display: false)
        (chat, chatView) = (panel, view)
        return panel
    }

    /// The page goes into the guest's window while presenting, and back to the main window after.
    private func hold() {
        let page = model.isOn ? model.pageView() : nil
        if held !== page { letGo() }
        guard let page else { return }
        held = page
        if page.superview !== guestView { guestView.hold(page) }
    }

    private func letGo() {
        guard held != nil else { return }
        held = nil
        // The main window has its own places.
        if placed != nil { model.placePage(nil, false) }
        placed = nil
        guard guestView.letGo() else { return }
        model.app.preview.needsLayout = true
    }

    func syncGuest() {
        arrangeGuests()
        showGuests()
    }

    private func showGuests() {
        guard !SnippetWindows.isOff else { return }
        guard let at = wanted.guest else { guest?.orderOut(nil); return }
        let panel = guest ?? makeGuest()
        guest = panel
        panel.delegate = self
        let nobody = !model.hasGuest
        panel.ignoresMouseEvents = nobody
        panel.alphaValue = nobody ? 0 : 1
        placing = true
        panel.setFrame(at, display: true)
        placing = false
        panel.orderFrontRegardless()
    }

    /// The circles in the window, and where the page draws each guest.
    private func arrangeGuests() {
        let all = model.row.rect, there = model.hasGuest && all.width > 0 && all.height > 0
        let circles = there ? Array(zip(model.guestIDs, model.row.circles)) : []
        /// As fractions of the window from the top left.
        func part(_ c: CGRect) -> CGRect { CGRect(x: (c.minX - all.minX) / all.width, y: (all.maxY - c.maxY) / all.height, width: c.width / all.width, height: c.height / all.height) }
        guestView.grip.shape = model.faceShape
        guestView.show(circles.map { (name: model.guestName($0.0), part: part($0.1)) })
        let places = circles.isEmpty ? nil : Dictionary(circles.map { ($0.0, part($0.1)) }) { a, _ in a }
        // The page only knows circles. For the other shapes its tiles are square and the mask here cuts them.
        let round = places != nil && model.faceShape == .circle
        guard held != nil, places != placed || round != placedRound else { return }
        (placed, placedRound) = (places, round)
        model.placePage(places, round)
    }

    /// The same level as your face, and every desktop.
    func makeGuest() -> SnippetPanel {
        guestView.grip.makeMenu = { [weak model] in
            let menu = NSMenu()
            if let model { model.fill(menu, with: model.menu) }
            return menu
        }
        return SnippetPanel(guestView, level: Self.faceLevel, moves: true)
    }

    private static let faceLevel = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1)

    private func syncCard(_ says: PresentModel.Door?) {
        guard let says, let monitor = model.monitor else { card?.orderOut(nil); return }
        let view = doorView(says)
        let host = cardView ?? SnippetHost(rootView: view)
        host.rootView = view
        cardView = host
        let panel = card ?? SnippetPanel(host, level: Self.faceLevel)
        card = panel
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize, pad = PresentDoor.room
        // Nor over the chat.
        let faces = (model.showsFace ? [model.circle] : []) + (model.hasGuest ? model.row.circles : []) + (model.chatUp ? [model.chatRect] : []) + [model.pillRect].compactMap { $0 }
        let at = PresentPlaces.card(CGSize(width: size.width - pad * 2, height: size.height - pad * 2), near: model.circle, over: faces, in: model.besidePanel)
        panel.setFrame(at.insetBy(dx: -pad, dy: -pad), display: true)
        panel.orderFrontRegardless()
        // Its clear edge must not take the clicks meant for your face.
        if let face, face.isVisible { panel.order(.below, relativeTo: face.windowNumber) }
    }

    private func doorView(_ says: PresentModel.Door) -> PresentDoor {
        guard case let .knock(one, _, _) = says else { return PresentDoor(says: says) }
        return PresentDoor(says: says, face: model.app.rooms.faces[one.id],
                           letIn: { [weak model] in model?.app.rooms.letIn(one.id, visit: one.visit) },
                           deny: { [weak model] in model?.app.rooms.deny(one.id) })
    }

    private func remove(_ rim: SnippetPanel) {
        (rim.contentView as? PresentRim)?.stop()
        rim.orderOut(nil)
    }

    /// The big window first, so there is always one.
    private func close() {
        settling?.invalidate()
        if isHidden || back != nil { showMain() }
        for edge in rims.values { remove(edge) }
        chatView?.release()
        releasePanel()
        for panel in [face, guest, chat, card, glass, self.panel, pill] { panel?.orderOut(nil) }
        (glass, panel, panelView, pill, pillView) = (nil, nil, nil, nil, nil)
        (rims, face, guest, chat, chatView, card, cardView) = ([:], nil, nil, nil, nil, nil, nil)
    }

    /// Over everything on that monitor, and every click goes through it.
    static func makeRim() -> SnippetPanel {
        let new = SnippetPanel(PresentRim(still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion), level: .screenSaver)
        new.ignoresMouseEvents = true
        return new
    }

    func makeFace(_ picture: AVSampleBufferDisplayLayer) -> SnippetPanel {
        let view = SnippetFaceView(picture)
        view.shape = model.faceShape
        view.toolTip = "Drag your face to where you want it in the video. Right-click for more."
        view.makeMenu = { [weak model] in
            let menu = NSMenu()
            if let model { model.fill(menu, with: model.menu) }
            return menu
        }
        view.controls = SnippetHost(rootView: PresentControls(app: model.app))
        view.badge = model.chatNew
        return SnippetPanel(view, level: Self.faceLevel, moves: true)
    }

    // MARK: Dragging

    func windowDidMove(_ notification: Notification) {
        guard !placing, let window = notification.object as? NSWindow else { return }
        if window === face { model.faceMoved(to: window.frame) } else if window === guest { model.guestMoved(to: window.frame) } else { return }
        settle()
    }

    /// Dragged past the edge, it is at the edge in the video. Once the mouse is up it's there on the monitor too.
    private func settle() {
        settling?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
                t.invalidate()
                self?.model.dragEnded()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        settling = timer
    }

    // MARK: OpenCam's own window

    /// Hidden, never closed: closing it ends a take. A window that fills the display has to leave that first, or macOS doesn't hide it.
    func hideMain() {
        willHide?()
        guard !SnippetWindows.isOff else { return }
        back = NotificationCenter.default.addObserver(forName: NSApplication.didUnhideNotification, object: NSApp, queue: .main) { [weak self] _ in
            // By the Dock, or by switching to it: the person wants it back.
            MainActor.assumeIsolated { if self?.isHidden == true { self?.model.back() } }
        }
        Task {
            let full = model.app.full
            if full.on { full.leave() } else if full.isFull() { full.toggle() }
            for turn in 0..<2 where full.isFull() {
                for _ in 0..<50 where full.isFull() { try? await Task.sleep(for: .milliseconds(50)) }
                if turn == 0, full.isFull() { full.toggle() }
            }
            guard model.isOn else { return }
            isHidden = true
            NSApp.hide(nil)
        }
    }

    private func showMain() {
        if let back { NotificationCenter.default.removeObserver(back) }
        back = nil
        isHidden = false
        SnippetModel.shared.windows.openMain()
    }
}

/// The guests' window: the call's page, cut to the shape of a face for each of them. The page takes no clicks,
/// so a view over it takes the dragging and the right-click, and says who is who. Between the faces there is nothing.
final class PresentGuestView: NSView {
    let grip = PresentGrip()
    private weak var page: NSView?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        wantsLayer = true
        addSubview(grip)
    }

    required init?(coder: NSCoder) { nil }

    func hold(_ view: NSView) {
        addSubview(view, positioned: .below, relativeTo: grip)
        page = view
        view.layer?.cornerRadius = 0
        arrange()
    }

    /// The page goes back as it came. false: it isn't here any more.
    func letGo() -> Bool {
        guard let page, page.superview === self else { return false }
        page.removeFromSuperview()
        page.layer?.mask = nil
        self.page = nil
        return true
    }

    /// `part`: as fractions of this view from the top left.
    func show(_ guests: [(name: String, part: CGRect)]) {
        grip.guests = guests
        arrange()
    }

    override func layout() {
        super.layout()
        arrange()
    }

    private func arrange() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        grip.frame = bounds
        grip.draw()
        if let page, page.superview === self {
            page.frame = bounds
            if grip.guests.isEmpty { page.layer?.mask = nil } else {
                let mask = CAShapeLayer()
                mask.frame = bounds
                mask.path = grip.path(inset: 0)
                page.layer?.mask = mask
            }
        }
        CATransaction.commit()
    }
}

/// Over the page: drag it, right-click it, and a name comes up under the mouse.
final class PresentGrip: NSView {
    var makeMenu: (() -> NSMenu)?
    var shape = FaceShape.circle
    var guests: [(name: String, part: CGRect)] = [] {
        didSet {
            setAccessibilityLabel(guests.isEmpty ? "Your guest" : "\(guests.map(\.name).formatted(.list(type: .and))). Drag them to where you want them in the video.")
            if let over, over >= guests.count { reveal(nil) }
        }
    }
    private let rings = CAShapeLayer()
    private let label = NSTextField(labelWithString: "")
    private let plate = NSView()
    private var over: Int?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        rings.fillColor = nil
        rings.strokeColor = NSColor.white.withAlphaComponent(0.7).cgColor
        rings.lineWidth = 2
        layer?.addSublayer(rings)
        plate.wantsLayer = true
        plate.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor
        plate.layer?.cornerRadius = 10
        label.font = .systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        plate.addSubview(label)
        plate.isHidden = true
        addSubview(plate)
        setAccessibilityElement(true)
    }

    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }

    /// A guest's place, counted from the bottom left as views are.
    func circle(_ i: Int) -> CGRect {
        let p = guests[i].part
        return CGRect(x: p.minX * bounds.width, y: (1 - p.maxY) * bounds.height, width: p.width * bounds.width, height: p.height * bounds.height)
    }
    func guest(at p: CGPoint) -> Int? {
        guests.indices.first { outline($0, inset: 0).contains(p) }
    }
    func path(inset: Double) -> CGPath {
        let path = CGMutablePath()
        for i in guests.indices { path.addPath(outline(i, inset: inset)) }
        return path
    }
    private func outline(_ i: Int, inset: Double) -> CGPath {
        let whole = circle(i), r = whole.insetBy(dx: inset, dy: inset)
        guard shape != .circle, r.width > 0, r.height > 0 else { return CGPath(ellipseIn: r, transform: nil) }
        let corner = max(0, min(shape.radius(whole.height) - inset, r.width / 2, r.height / 2))
        return CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }
    func draw() {
        rings.frame = bounds
        rings.path = path(inset: 1)
    }

    // Only the faces catch a click. The name never catches one of its own.
    override func hitTest(_ point: NSPoint) -> NSView? { guest(at: convert(point, from: superview)) == nil ? nil : self }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { reveal(guest(at: convert(event.locationInWindow, from: nil))) }
    override func mouseExited(with event: NSEvent) { reveal(nil) }

    /// The name of one of them, low in its circle.
    func reveal(_ i: Int?) {
        over = i
        plate.isHidden = i == nil
        guard let i, guests.indices.contains(i) else { return }
        label.stringValue = guests[i].name
        let c = circle(i), text = label.intrinsicContentSize, width = min(text.width + 18, c.width * 0.8)
        plate.frame = CGRect(x: c.midX - width / 2, y: c.minY + c.height * 0.1, width: width, height: 20)
        label.frame = CGRect(x: 6, y: (20 - text.height) / 2, width: width - 12, height: text.height)
    }
    /// What is shown, for tests.
    var shownName: String? { plate.isHidden ? nil : label.stringValue }
}

/// On the face while the mouse is there: somebody to join, the chat, stop and pause.
struct PresentControls: View {
    @ObservedObject var app: AppModel
    @ObservedObject var present: PresentModel

    init(app: AppModel) { (self.app, self.present) = (app, app.present) }

    var body: some View {
        let paused = app.state == .paused
        HStack(spacing: 6) {
            Button { app.present.invite() } label: {
                Image(systemName: "person.badge.plus").font(.system(size: 12.5, weight: .bold)).frame(width: 30, height: 30)
                    .background(.black.opacity(0.62), in: Circle()).overlay(Circle().strokeBorder(Kit.line)).contentShape(Circle())
            }
            .buttonStyle(.plain).focusable(false).help("Let someone join. Copies the link.").accessibilityLabel("Let someone join")
            if present.inStream() {
                let up = present.chatUp
                Button { present.showChat(!up) } label: {
                    Image(systemName: up ? "bubble.left.fill" : "bubble.left").font(.system(size: 12.5, weight: .bold)).frame(width: 30, height: 30)
                        .background(.black.opacity(0.62), in: Circle()).overlay(Circle().strokeBorder(up ? .white.opacity(0.55) : Kit.line)).contentShape(Circle())
                }
                .buttonStyle(.plain).focusable(false).help(up ? "Hide the chat" : "Show the chat").accessibilityLabel(up ? "Hide Chat" : "Show Chat")
            }
            RecordStop(tip: "Stop and save. Or press \(SnippetKey.record.shown).") { app.stop() }
            RecordPause(paused: paused, back: .black.opacity(0.62)) { app.togglePause() }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}
