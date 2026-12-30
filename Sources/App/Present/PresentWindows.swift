import AppKit
import AVFoundation
import Capture
import Document
import SwiftUI

/// Your face, your guest's, the pill by your face with what opens from it, and a rim on every monitor that is recorded. `sync` makes them what the model says. Neither is ever in the recording: all of OpenCam is left out of it.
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
    /// The pill by your face, and what opens from it.
    private(set) var pill: SnippetPanel?, drop: SnippetPanel?
    private(set) var dropView: DropContent?
    private var pillView: SnippetHost<PresentPill>?
    /// Looks for a click anywhere else, only while everything is open. Tests put their own here.
    var watchClicks: (@escaping @MainActor (NSWindow?) -> Void) -> [Any] = PresentWindows.clickMonitors
    var unwatchClicks: (Any) -> Void = { NSEvent.removeMonitor($0) }
    private var watchers: [Any] = []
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

    /// What there should be: a rim around each recorded monitor, one face, the guest's window while there is a call, the pill and what opens from it.
    var wanted: (rims: [CGDirectDisplayID: CGRect], face: CGRect?, guest: CGRect?, pill: CGRect?, drop: CGRect?, door: PresentModel.Door?) {
        guard model.isAway else { return ([:], nil, nil, nil, nil, nil) }
        let guest = model.hasGuest || model.pageView() != nil ? guestFrame : nil
        return (Dictionary(model.monitors.map { ($0.id, $0.frame) }) { a, _ in a }, model.showsFace ? model.circle : nil, guest, pillRect, dropped?.rect, model.door)
    }

    /// Where the pill is: where it was dragged to, else by your face, also while that is hidden.
    var pillRect: CGRect? {
        guard model.isAway, let monitor = model.monitor else { return nil }
        if let now = model.pillDrag { return now }
        let size = PillPlaces.size(chat: model.inStream(), ends: model.app.inRoom)
        if let place = model.pillPlace { return PillPlaces.placed(place, size, in: monitor.room) }
        return PillPlaces.pill(size, face: model.circle, guests: model.hasGuest ? model.row.circles : [], in: monitor.room)
    }

    /// Where what opens from the pill goes: away from your face. A pill of its own place opens toward the middle, and only itself is kept free.
    func side(of pill: CGRect, on monitor: Monitor) -> (above: Bool, face: CGRect) {
        guard model.pillPlace != nil || model.pillDrag != nil else { return (PillPlaces.above(pill, face: model.circle), model.circle) }
        return (pill.midY < monitor.room.midY, pill)
    }

    /// What is by the pill and where, without its shadow's room. nil: nothing.
    var dropped: (view: PresentDrop, rect: CGRect)? {
        // With the pen on, what opens goes past its strip.
        guard let only = pillRect, let monitor = model.monitor else { return nil }
        let pill = model.pen.stripRect?.union(only) ?? only, door = model.door, (above, face) = side(of: only, on: monitor)
        guard door != nil || model.pillOpen == .all || model.chatUp else { return nil }
        var view = PresentDrop(door: door, above: above, model: model, chat: model.app.call.chat)
        if case let .knock(one, _, _)? = door { view.face = model.app.rooms.faces[one.id] }
        if case let .message(from, _, _)? = door { view.tint = model.app.call.chat.tint(from) }
        let notice = door == nil ? 0 : Self.measure(view).height + PillPlaces.apart
        func most(_ width: Double, _ height: Double) -> Double {
            PillPlaces.most(CGSize(width: width, height: height + notice), pill: pill, above: above, face: face, in: monitor.room) - notice
        }
        if model.chatUp {
            let chat = PillPlaces.chat
            view.open = .chat(CGSize(width: chat.width, height: min(chat.height, max(160, most(chat.width, chat.height)))))
        } else if model.pillOpen == .all {
            let state = model.controlsState
            let whole = Self.measure(PresentControlsList(state: state, model: model)).height, shown = min(whole, max(120, most(PillPlaces.all, whole)))
            view.open = .all(state, height: shown, scrolls: shown < whole)
        }
        let size = door == nil && view.open == .none ? .zero : Self.measure(view)
        return (view, PillPlaces.drop(size, pill: pill, above: above, face: face, in: monitor.room))
    }

    /// Without the room for the shadow.
    private static func measure(_ view: PresentDrop) -> CGSize {
        let size = NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 4000, height: 20000))
        return CGSize(width: size.width - Icy.shadow * 2, height: size.height - Icy.shadow * 2)
    }

    private static func measure(_ view: PresentControlsList) -> CGSize {
        NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: PillPlaces.all, height: 20000))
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
        camera?.showsPill = model.isAway && !model.faceless
        // First, so the page is in its window before the big one hides, and out of it before the big one is back.
        hold()
        arrangeGuests()
        model.keepPictures()
        readChat()
        watchElsewhere()
        model.pen.sync()
        if model.pillOpen != .chat, !(model.pillOpen == .all && model.mailOpen), drop?.onKey == nil { releaseKeys() }
        guard !SnippetWindows.isOff else { return }
        guard model.isAway else { return close() }
        let wanted = wanted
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
        (face?.contentView as? SnippetFaceView).map { $0.shape = model.faceShape; $0.needsLayout = true }
        // Over the faces.
        placeControls()
    }

    // MARK: The pill and what opens from it

    /// Also while a face is dragged.
    func placeControls() {
        guard !SnippetWindows.isOff else { return }
        guard let at = pillRect else {
            pill?.orderOut(nil)
            drop?.orderOut(nil)
            return
        }
        let front = pill ?? makePill()
        pillView?.rootView = pillNow
        // Under the mouse it is where the mouse has it.
        if model.pillDrag == nil {
            placing = true
            front.setFrame(at.insetBy(dx: -Icy.shadow, dy: -Icy.shadow), display: true)
            placing = false
        }
        front.orderFrontRegardless()
        model.pen.placeStrip()
        guard let (view, rect) = dropped else {
            if let drop { answers(drop) }
            drop?.orderOut(nil)
            return
        }
        let panel = drop ?? makeDrop()
        dropView?.host.rootView = view
        panel.setFrame(rect.insetBy(dx: -Icy.shadow, dy: -Icy.shadow), display: true)
        panel.orderFrontRegardless()
        answers(panel)
        // Its strip stays over what opened.
        model.pen.strip?.orderFrontRegardless()
    }

    /// After a click on End or Cancel, Return and Esc keep the recording, and then the keys are the app's again. Asked by a key that
    /// may have been a slip, or by a program, it leaves them alone: what you type goes where it went.
    private func answers(_ panel: SnippetPanel) {
        let asks = model.app.ending.map { $0.again == nil && $0.why != .agent } ?? false
        guard asks != (panel.onKey != nil) else { return }
        panel.onKey = asks ? { [weak model] key in
            guard [53, 36, 76].contains(key) else { return false }
            model?.app.keepRecording()
            return true
        } : nil
        if asks {
            panel.takesKeys = true
            panel.makeKeyAndOrderFront(nil)
        } else { releaseKeys() }
    }

    var pillNow: PresentPill {
        PresentPill(picture: camera?.pillDisplay, noCamera: model.faceless, starting: model.phase == .starting, taking: model.app.isTaking, busy: model.busy, unrecorded: model.app.notRecording.isOn, paused: model.isPaused, room: model.app.inRoom, chat: model.inStream(), new: model.chatNew, open: model.pillOpen, pen: model.pen.isOn, model: model, clock: model.app.clock)
    }

    func makePill() -> SnippetPanel {
        let view = SnippetHost(rootView: pillNow)
        view.sizingOptions = []
        view.makeMenu = { [weak model] in
            let menu = NSMenu()
            if let model { model.fillPill(menu, with: model.menu) }
            return menu
        }
        // Over what opens from it, so Stop and Cancel are never covered.
        let new = SnippetPanel(view, level: NSWindow.Level(Self.faceLevel.rawValue + 1))
        new.delegate = self
        (pill, pillView) = (new, view)
        return new
    }

    func makeDrop() -> SnippetPanel {
        let view = DropContent(dropped?.view ?? PresentDrop(model: model, chat: model.app.call.chat))
        let new = SnippetPanel(view, level: Self.faceLevel)
        (drop, dropView) = (new, view)
        return new
    }

    func releaseKeys() { dropView?.release() }

    // MARK: A click elsewhere

    private func watchElsewhere() {
        guard model.isOn, model.pillOpen == .all else {
            watchers.forEach(unwatchClicks)
            watchers = []
            return
        }
        if watchers.isEmpty { watchers = watchClicks { [weak self] in self?.clicked(in: $0) } }
    }

    /// The window a click landed in. nil: in another app.
    func clicked(in window: NSWindow?) {
        if let window, window === pill || window === drop || window === model.pen.strip { return }
        model.clickedAway()
    }

    static func clickMonitors(_ act: @escaping @MainActor (NSWindow?) -> Void) -> [Any] {
        let down: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let here = NSEvent.addLocalMonitorForEvents(matching: down) { event in
            MainActor.assumeIsolated { act(event.window) }
            return event
        }
        let away = NSEvent.addGlobalMonitorForEvents(matching: down) { _ in MainActor.assumeIsolated { act(nil) } }
        return [here, away].compactMap { $0 }
    }

    /// What is on screen is read. The main window is hidden while presenting, so its chat reads nothing.
    private func readChat() {
        let chat = model.app.call.chat
        chat.studioCovered = model.isAway
        chat.shows(.present, model.chatUp)
    }

    /// The page goes into the guest's window while presenting, and back to the main window after.
    private func hold() {
        let page = model.isAway ? model.pageView() : nil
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
        placeControls()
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
            if let model { model.fillFace(menu, with: model.menu) }
            return menu
        }
        return SnippetPanel(guestView, level: Self.faceLevel, moves: true)
    }

    static let faceLevel = NSWindow.Level(NSWindow.Level.screenSaver.rawValue + 1)

    private func remove(_ rim: SnippetPanel) {
        (rim.contentView as? PresentRim)?.stop()
        rim.orderOut(nil)
    }

    /// The big window first, so there is always one.
    private func close() {
        settling?.invalidate()
        if isHidden || back != nil { showMain() }
        for edge in rims.values { remove(edge) }
        releaseKeys()
        for panel in [face, guest, pill, drop] { panel?.orderOut(nil) }
        (pill, pillView, drop, dropView) = (nil, nil, nil, nil)
        (rims, face, guest) = ([:], nil, nil)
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
            if let model { model.fillFace(menu, with: model.menu) }
            return menu
        }
        return SnippetPanel(view, level: Self.faceLevel, moves: true)
    }

    // MARK: Dragging

    func windowDidMove(_ notification: Notification) {
        guard !placing, let window = notification.object as? NSWindow else { return }
        if window === pill {
            // macOS moves windows too, when a monitor changes. Only the mouse gives it a place.
            guard model.pillDrag != nil || NSEvent.pressedMouseButtons & 1 != 0 else { return }
            model.pillMoved(to: window.frame.insetBy(dx: Icy.shadow, dy: Icy.shadow))
        } else if window === face { model.faceMoved(to: window.frame) } else if window === guest { model.guestMoved(to: window.frame) } else { return }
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
            guard model.isAway else { return }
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
