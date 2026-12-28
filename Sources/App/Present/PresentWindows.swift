import AppKit
import AVFoundation
import Capture
import SwiftUI

/// Your face, your guest's, the card at the door, and a rim on every monitor that is recorded. `sync` makes them what the model says. Neither is ever in the recording: all of OpenCam is left out of it.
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
    private var card: SnippetPanel?, cardView: SnippetHost<PresentDoor>?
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

    /// What there should be: a rim around each recorded monitor, one face, the guest's window while there is a call, and the card at the door.
    var wanted: (rims: [CGDirectDisplayID: CGRect], face: CGRect?, guest: CGRect?, door: PresentModel.Door?) {
        guard model.isOn else { return ([:], nil, nil, nil) }
        let guest = model.hasGuest || model.pageView() != nil ? guestFrame : nil
        return (Dictionary(model.monitors.map { ($0.id, $0.frame) }) { a, _ in a }, model.showsFace ? model.circle : nil, guest, model.door)
    }

    /// With nobody in yet the page still has a window, the size of a small picture, where nobody sees it.
    private var guestFrame: CGRect {
        let at = model.guestCircle
        guard !model.hasGuest, let monitor = model.monitor else { return at }
        return SnippetPlaces.kept(CGRect(x: at.midX - 160, y: at.midY - 90, width: 320, height: 180), in: monitor.frame)
    }

    /// It is being dragged, or was a moment ago.
    var isDragging: Bool { settling?.isValid == true }

    func sync() {
        camera?.showsFace = model.showsFace
        // First, so the page is in its window before the big one hides, and out of it before the big one is back.
        hold()
        guard !SnippetWindows.isOff else { return }
        guard model.isOn else { return close() }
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
        syncGuest()
        syncCard(wanted.door)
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
        guard guestView.letGo() else { return }
        model.app.preview.needsLayout = true
    }

    func syncGuest() {
        let nobody = !model.hasGuest
        guestView.show(round: model.guestIDs.count == 1, name: nobody ? "" : model.guestNames)
        guard !SnippetWindows.isOff else { return }
        guard let at = wanted.guest else { guest?.orderOut(nil); return }
        let panel = guest ?? makeGuest()
        guest = panel
        panel.delegate = self
        panel.ignoresMouseEvents = nobody
        panel.alphaValue = nobody ? 0 : 1
        placing = true
        panel.setFrame(at, display: true)
        placing = false
        panel.orderFrontRegardless()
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
        let faces = [model.showsFace ? model.circle : nil, model.hasGuest ? model.guestCircle : nil].compactMap { $0 }
        let at = PresentPlaces.card(CGSize(width: size.width - pad * 2, height: size.height - pad * 2), near: model.circle, over: faces, in: monitor.room)
        panel.setFrame(at.insetBy(dx: -pad, dy: -pad), display: true)
        panel.orderFrontRegardless()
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
        for panel in [face, guest, card] { panel?.orderOut(nil) }
        (rims, face, guest, card, cardView) = ([:], nil, nil, nil, nil)
    }

    /// Over everything on that monitor, and every click goes through it.
    static func makeRim() -> SnippetPanel {
        let new = SnippetPanel(PresentRim(still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion), level: .screenSaver)
        new.ignoresMouseEvents = true
        return new
    }

    func makeFace(_ picture: AVSampleBufferDisplayLayer) -> SnippetPanel {
        let view = SnippetFaceView(picture)
        view.toolTip = "Drag your face to where you want it in the video. Right-click for more."
        view.makeMenu = { [weak model] in
            let menu = NSMenu()
            if let model { model.fill(menu, with: model.menu) }
            return menu
        }
        view.controls = SnippetHost(rootView: PresentControls(app: model.app))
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
                self?.model.guestDropped()
                self?.sync()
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

/// The guest's window: the call's page, round like your face, or wide with more than one of them. The page takes no clicks,
/// so a view over it takes the dragging and the right-click, and says who it is.
final class PresentGuestView: NSView {
    let grip = PresentGrip()
    private weak var page: NSView?
    private var isRound = true

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.borderColor = NSColor.white.withAlphaComponent(0.7).cgColor
        layer?.borderWidth = 2
        addSubview(grip)
    }

    required init?(coder: NSCoder) { nil }

    func hold(_ view: NSView) {
        addSubview(view, positioned: .below, relativeTo: grip)
        page = view
        view.layer?.mask = nil
        arrange()
    }

    /// The page goes back as it came. false: it isn't here any more.
    func letGo() -> Bool {
        guard let page, page.superview === self else { return false }
        page.removeFromSuperview()
        page.layer?.cornerRadius = 0
        self.page = nil
        return true
    }

    func show(round: Bool, name: String) {
        isRound = round
        grip.name = name
        arrange()
    }

    override func layout() {
        super.layout()
        arrange()
    }

    private func arrange() {
        let radius = isRound ? bounds.height / 2 : Kit.Corner.card
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        grip.frame = bounds
        layer?.cornerRadius = radius
        if let page, page.superview === self {
            page.frame = bounds
            page.layer?.cornerRadius = radius
        }
        CATransaction.commit()
    }
}

/// Over the page: drag it, right-click it, and the name comes up under the mouse.
final class PresentGrip: NSView {
    var makeMenu: (() -> NSMenu)?
    private let label = NSTextField(labelWithString: "")
    private let plate = NSView()
    var name = "" {
        didSet {
            label.stringValue = name
            setAccessibilityLabel(name.isEmpty ? "Your guest" : "\(name). Drag them to where you want them in the video.")
            needsLayout = true
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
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
    // The name never catches a click of its own.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { reveal(true) }
    override func mouseExited(with event: NSEvent) { reveal(false) }
    func reveal(_ on: Bool) { plate.isHidden = !on || name.isEmpty }

    override func layout() {
        super.layout()
        let text = label.intrinsicContentSize, width = min(text.width + 18, bounds.width * 0.72)
        plate.frame = CGRect(x: (bounds.width - width) / 2, y: bounds.height * 0.1, width: width, height: 20)
        label.frame = CGRect(x: 6, y: (20 - text.height) / 2, width: width - 12, height: text.height)
    }
}

/// On the face while the mouse is there: somebody to join, stop and pause.
struct PresentControls: View {
    @ObservedObject var app: AppModel

    var body: some View {
        let paused = app.state == .paused
        HStack(spacing: 6) {
            Button { app.present.invite() } label: {
                Image(systemName: "person.badge.plus").font(.system(size: 12.5, weight: .bold)).frame(width: 30, height: 30)
                    .background(.black.opacity(0.62), in: Circle()).overlay(Circle().strokeBorder(Kit.line)).contentShape(Circle())
            }
            .buttonStyle(.plain).focusable(false).help("Let someone join. Copies the link.").accessibilityLabel("Let someone join")
            RecordStop(tip: "Stop and save. Or press \(SnippetKey.record.shown).") { app.stop() }
            RecordPause(paused: paused, back: .black.opacity(0.62)) { app.togglePause() }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}
