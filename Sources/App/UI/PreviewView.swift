import AVFoundation
import Capture
import Combine
import Document
import Editing
import Render
import SwiftUI

/// The camera picture. One view for the life of the window: rebuilding it would disturb the session.
/// Home and the recorder each have a host for it. It is in the host whose screen is showing, never in the other.
struct PreviewView: NSViewRepresentable {
    let model: AppModel
    var home = false

    func makeNSView(context: Context) -> PreviewHost { PreviewHost(model: model, home: home) }

    func updateNSView(_ view: PreviewHost, context: Context) { view.claim() }

    static func dismantleNSView(_ view: PreviewHost, coordinator: ()) { view.retire() }
}

/// SwiftUI updates the screen being left once more before it goes, and doesn't update the other one again.
/// So a host takes the picture only when its screen should have it, and looks again whenever that can have changed.
final class PreviewHost: NSView {
    let home: Bool
    private let model: AppModel
    private var changes: AnyCancellable?

    init(model: AppModel, home: Bool) {
        self.model = model
        self.home = home
        super.init(frame: .zero)
        // Published values are sent just before they change, so look once they have.
        changes = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.claim() }
        claim()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func claim() {
        guard changes != nil, home == model.previewAtHome else { return }
        let preview = model.preview
        guard preview.superview !== self else { return }
        preview.frame = bounds
        preview.autoresizingMask = [.width, .height]
        addSubview(preview)
    }

    /// Its screen is gone. It never takes the picture again.
    func retire() { changes = nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { claim() }
    }
}

final class PreviewNSView: NSView {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        let back = CALayer()
        back.backgroundColor = NSColor.black.cgColor
        layer = back
        wantsLayer = true
        frameLayer.masksToBounds = true
        back.addSublayer(frameLayer)
        preview.videoGravity = .resizeAspectFill
        preview.session = model.engine.session
        preview.masksToBounds = true
        played.masksToBounds = true
        cameraClip.addSublayer(preview)
        cameraClip.addSublayer(played)
        screen.videoGravity = .resize
        clip.addSublayer(screen)
        second.videoGravity = .resize
        secondBox.addSublayer(second)
        played.player = model.playback.player
        played.isHidden = true
        for layer in [cameraClip, clip, secondBox] {
            layer.masksToBounds = true
            frameLayer.addSublayer(layer)
        }
        reframeBorder.borderColor = NSColor.controlAccentColor.cgColor
        reframeBorder.borderWidth = 2
        reframeBorder.isHidden = true
        reframeBorder.zPosition = 3
        frameLayer.addSublayer(reframeBorder)
        monitorHandle.backgroundColor = NSColor.white.withAlphaComponent(0.9).cgColor
        monitorHandle.borderColor = NSColor.black.withAlphaComponent(0.7).cgColor
        monitorHandle.borderWidth = 1
        monitorHandle.cornerRadius = 3
        monitorHandle.zPosition = 10
        monitorHandle.isHidden = true
        frameLayer.addSublayer(monitorHandle)
        model.scene.onLayout = { [weak self] in self?.needsLayout = true }
        model.scene.pictureSize = { [weak self] in self?.size(of: $0) }
        // The camera's size can change at any time, and a paused take's playback comes and goes.
        sizes = model.objectWillChange
            .merge(with: model.clock.$width.removeDuplicates().map { _ in },
                   model.clock.$bar.map { $0.playhead != nil }.removeDuplicates().map { _ in })
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.needsLayout = true }
    }

    /// The paused take's picture shows in place of the camera once a place is picked on the bar.
    nonisolated static func showsPlayback(paused: Bool, loaded: Bool, playhead: Bool) -> Bool { paused && loaded && playhead }

    private let frameLayer = CALayer()
    private let cameraClip = CALayer()
    private let reframeBorder = CALayer()
    private let monitorHandle = CALayer()
    private var monitorDivider: (hit: CGRect, tall: Bool)?
    private var monitorGrab: (start: CGFloat, fraction: Double, tall: Bool)?
    private let preview = AVCaptureVideoPreviewLayer()
    /// A paused take playing back, placed, mirrored and zoomed exactly as the camera is, so nothing jumps.
    private let played = AVPlayerLayer()
    private var screen: AVSampleBufferDisplayLayer { model.scene.screen.display }
    /// Shows only the part of the screen with something in it.
    private let clip = CALayer()
    /// One for each monitor recorded beside `screen`.
    private var more: [Int: (box: CALayer, capture: ScreenCapture)] = [:]
    /// Camera 2, the part of it that is in its place.
    private let secondBox = CALayer()
    private lazy var second: AVSampleBufferDisplayLayer = (model.engine as? CaptureEngine)?.secondDisplay ?? AVSampleBufferDisplayLayer()
    private var sizes: AnyCancellable?
    /// The floating one, from the top left of the view.
    private var front: CGRect?
    private var shown = CGRect.zero
    private var screenArea: CGRect?
    /// Where each card is, back to front, from the top left of the view.
    private var cards: [(source: CardSource, box: CGRect)] = []
    private var grab: (start: CGPoint, box: SceneLayout.Box, resize: Bool)?
    private var stackedPlace: SceneLayout.Placement?
    /// True for the screen, false for the camera. A click outside ends reframing.
    private var reframing: Bool?
    private enum StackGrab {
        case resize(start: CGFloat, height: Double, screenTop: Bool)
        case swap(start: CGPoint, other: CGRect, original: SceneLayout.Mode)
        case pan(screen: Bool, start: CGPoint, initial: CGPoint, overflow: CGSize)
    }
    private var stackGrab: StackGrab?

    private var cameraSize: CGSize {
        let now = CGSize(width: model.clock.width, height: model.clock.height)
        return now.width >= 1 ? now : model.format.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 16, height: 9)
    }

    /// How big the picture of each one is. nil: it has none now.
    private func size(of source: CardSource) -> CGSize? {
        switch source {
        case .me: cameraSize
        case .camera2: model.scene.secondSize
        case .screen: model.scene.size(of: source)
        case let .guest(id): model.call.size(of: id)
        }
    }

    override func layout() {
        super.layout()
        let clock = model.clock, scene = model.scene.scene, camera = cameraSize
        let shape = model.scene.frame.size(camera: camera)
        let k = min(bounds.width / shape.width, bounds.height / shape.height)
        let size = CGSize(width: shape.width * k, height: shape.height * k)
        shown = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        let screenSize = model.scene.screenSize, mirrored = model.isMirrored(model.cameraID)
        let place = scene.place(in: size, camera: camera, screen: screenSize), arranged = scene.arrangement != nil
        // Back to front, from the same sums as the finished video's.
        var places: [SceneLayout.Place] = []
        if arranged {
            places = scene.places(in: size, mirrored: mirrored ? [.me, .camera2] : []) { self.size(of: $0) }
        } else {
            places = [.init(source: .me, box: place.cameraClip ?? place.camera, picture: place.camera, radius: scene.mode == .background ? place.radius : 0)]
            if let r = place.screen { places.insert(.init(source: .screen(0), box: place.screenClip ?? r, picture: r, radius: scene.mode == .overlay ? place.radius : 0), at: scene.mode == .overlay ? 1 : 0) }
        }
        // Layers count from the bottom left.
        func flipped(_ r: CGRect, in h: CGFloat) -> CGRect { CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameLayer.frame = shown
        let b = SceneLayout.backdrop
        frameLayer.backgroundColor = arranged ? CGColor(srgbRed: b.0, green: b.1, blue: b.2, alpha: 1) : nil
        frameLayer.contents = arranged || scene.mode == .background ? picture(behind: model.scene.liveGround, shape: shape) : nil
        let playing = Self.showsPlayback(paused: model.pausedHere, loaded: model.playbackLoaded, playhead: clock.bar.playhead != nil)
        preview.isHidden = playing
        played.isHidden = !playing
        // All of the camera, even if its size is not known yet.
        preview.videoGravity = model.scene.frame == .native && scene.isJustMe ? .resizeAspect : .resizeAspectFill
        played.videoGravity = preview.videoGravity
        let monitors = model.scene.monitors
        for (n, old) in more where monitors[n] !== old.capture {
            old.box.removeFromSuperlayer()
            more[n] = nil
        }
        for (n, capture) in monitors where more[n] == nil {
            let box = CALayer()
            box.masksToBounds = true
            capture.display.videoGravity = .resize
            box.addSublayer(capture.display)
            frameLayer.addSublayer(box)
            more[n] = (box, capture)
        }
        let others = more.map { (CardSource.screen($0.key), $0.value.box, Optional($0.value.capture.display)) }
        let all: [(CardSource, CALayer, AVSampleBufferDisplayLayer?)] = [(.me, cameraClip, nil), (.camera2, secondBox, nil), (.screen(0), clip, screen)] + others
        for (source, box, display) in all {
            guard let i = places.firstIndex(where: { $0.source == source }) else { box.isHidden = true; continue }
            let p = places[i]
            box.isHidden = false
            box.frame = flipped(p.box, in: size.height)
            box.cornerRadius = p.radius
            box.zPosition = CGFloat(i)
            // Where the whole picture is, in the box.
            let inside = p.picture.offsetBy(dx: -p.box.minX, dy: -p.box.minY)
            if let display, let whole = model.scene.size(of: source) {
                let part = scene.visible(whole, of: source), k = p.picture.width / part.width
                display.frame = flipped(CGRect(x: inside.minX - part.minX * k, y: inside.minY - part.minY * k, width: whole.width * k, height: whole.height * k), in: p.box.height)
            } else {
                for layer in source == .me ? [preview, played] as [CALayer] : source == .camera2 ? [second] : [] {
                    layer.transform = CATransform3DIdentity
                    layer.frame = flipped(inside, in: p.box.height)
                    if mirrored { layer.transform = CATransform3DMakeScale(-1, 1, 1) }
                }
            }
        }
        stackedPlace = arranged || place.screenClip == nil ? nil : place
        if stackedPlace == nil { reframing = nil; stackGrab = nil }
        let selected = reframing.flatMap { $0 ? place.screenClip : place.cameraClip }
        reframeBorder.isHidden = selected == nil
        if let selected { reframeBorder.frame = flipped(selected, in: size.height).insetBy(dx: 1, dy: 1) }
        let screens = places.filter { $0.source.isScreen }
        if scene.arrangement == .monitors, screens.count == 2 {
            let tall = size.height > size.width
            let a = screens[0].box, b = screens[1].box
            let center = CGPoint(x: tall ? size.width / 2 : (min(a.maxX, b.maxX) + max(a.minX, b.minX)) / 2,
                                 y: tall ? (min(a.maxY, b.maxY) + max(a.minY, b.minY)) / 2 : size.height / 2)
            let width: CGFloat = tall ? 32 : 6, height: CGFloat = tall ? 6 : 32
            let handle = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
            monitorHandle.frame = flipped(handle, in: size.height)
            monitorHandle.isHidden = false
            monitorDivider = (handle.insetBy(dx: -8, dy: -8).offsetBy(dx: shown.minX, dy: shown.minY), tall)
        } else {
            monitorHandle.isHidden = true
            monitorDivider = nil
            monitorGrab = nil
        }
        CATransaction.commit()
        (model.engine as? CaptureEngine)?.showsSecond = model.scene.showsSecond
        front = arranged ? nil : place.front(scene.mode)?.offsetBy(dx: shown.minX, dy: shown.minY)
        cards = places.map { ($0.source, $0.box.offsetBy(dx: shown.minX, dy: shown.minY).intersection(shown)) }
        let sourceTiles = cards.map { LiveSourceTile(source: $0.source, box: $0.box) }
        if sourceTiles != model.scene.previewSourceTiles {
            DispatchQueue.main.async { [model] in
                if model.scene.previewSourceTiles != sourceTiles { model.scene.previewSourceTiles = sourceTiles }
            }
        }
        placeCall(places)
        screenArea = cards.last { $0.source.isScreen }?.box
        let corners = Self.corners(cards)
        let picture = shown
        if picture != model.scene.picture { DispatchQueue.main.async { [model] in if model.scene.picture != picture { model.scene.picture = picture } } }
        if corners != model.scene.corners { DispatchQueue.main.async { [model] in if model.scene.corners != corners { model.scene.corners = corners } } }
        spots = places.filter { !$0.source.isScreen }.map { p in
            .init(source: p.source, box: p.box.offsetBy(dx: shown.minX, dy: shown.minY), radius: p.radius, ball: scene.isBall(p.source),
                  moves: arranged && !p.box.insetBy(dx: -1, dy: -1).contains(CGRect(origin: .zero, size: size)))
        }
        let seen = spots.map { s in var s = s; s.box = s.box.intersection(shown); return s }.filter { !$0.box.isNull && $0.source != .camera2 }
        if seen != model.scene.spots { DispatchQueue.main.async { [model] in if model.scene.spots != seen { model.scene.spots = seen } } }
        window?.invalidateCursorRects(for: self)
    }

    /// Everybody who shows, back to front, from the top left of the view.
    private var spots: [PeopleSpots.Spot] = []

    /// Where each screen's X goes: its top right, or its top left where something in front covers that. `cards`: back to front.
    static func corners(_ cards: [(source: CardSource, box: CGRect)]) -> [CardSource: CGPoint] {
        var out: [CardSource: CGPoint] = [:]
        for (i, card) in cards.enumerated() where card.source.isScreen && !card.box.isNull {
            let right = CGPoint(x: card.box.maxX - 18, y: card.box.minY + 18), left = CGPoint(x: card.box.minX + 18, y: right.y)
            let covered = cards.dropFirst(i + 1).contains { $0.box.contains(right) }
            out[card.source] = covered ? left : right
        }
        return out
    }

    /// What is behind the tiles, from the same code as in the finished video. Read beside the main thread, once, and then scaled with the window.
    private var behind: (url: URL, size: CGSize, image: CGImage?)?, reading: (url: URL, size: CGSize)?
    private func picture(behind url: URL?, shape: CGSize) -> CGImage? {
        guard let url else { behind = nil; return nil }
        let k = min(1, 1920 / max(shape.width, shape.height)), size = CGSize(width: (shape.width * k).rounded(), height: (shape.height * k).rounded())
        if let behind, behind.url == url, behind.size == size { return behind.image }
        if reading?.url != url || reading?.size != size {
            reading = (url, size)
            Task { [weak self] in
                let image = await Task.detached(priority: .userInitiated) { Ground.image(url, size: size) }.value
                guard let self, reading?.url == url, reading?.size == size else { return }
                (reading, behind) = (nil, (url, size, image))
                needsLayout = true
            }
        }
        // The one before, until it's there.
        return behind?.image
    }

    /// The call's page, in its guests' cards: a view of its own over the picture, with the cards in front of it cut out of it, so
    /// they show. It goes beside this view, not in it: this one holds its own layers, which can't hold views. With no card it
    /// waits under the picture, where it can't be seen and the call isn't slowed down.
    private func placeCall(_ places: [SceneLayout.Place]) {
        // While presenting it is in a small window of Present's. The first layout after that takes it back.
        guard !model.present.holdsCall, let view = model.call.page?.view, let holder = superview else { return }
        let call = model.call
        let guests = places.indices.filter { if case let .guest(id) = places[$0].source { call.cards.contains(id) } else { false } }
        let over = (holder.subviews.firstIndex(of: view) ?? -1) > (holder.subviews.firstIndex(of: self) ?? -1)
        if view.superview !== holder || over == guests.isEmpty { holder.addSubview(view, positioned: guests.isEmpty ? .below : .above, relativeTo: self) }
        // Views count from the bottom left, the cards from the top left.
        func inHolder(_ r: CGRect) -> CGRect { holder.convert(CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height), from: self) }
        guard let first = guests.first else {
            call.place(nil)
            view.frame = inHolder(shown.width >= 2 && shown.height >= 2 ? shown : CGRect(x: 0, y: 0, width: 320, height: 180))
            view.layer?.cornerRadius = 0
            view.layer?.mask = nil
            return
        }
        func tileOf(_ i: Int) -> CGRect { places[i].box.offsetBy(dx: shown.minX, dy: shown.minY).intersection(shown) }
        // The page covers the box around all of them, and draws each in its own place in it. One alone in the call is all of it.
        let box = guests.map(tileOf).reduce(tileOf(first)) { $0.union($1) }
        let own = guests.count > 1 || call.guests.count > 1
        view.frame = inHolder(box)
        let parts: [(id: String, part: CGRect, radius: Double)] = !own || box.isEmpty ? [] : guests.compactMap { i in
            guard case let .guest(id) = places[i].source else { return nil }
            let r = tileOf(i)
            return (id, CGRect(x: (r.minX - box.minX) / box.width, y: (r.minY - box.minY) / box.height, width: r.width / box.width, height: r.height / box.height), min(places[i].radius, r.width / 2, r.height / 2))
        }
        // Only where somebody lies over somebody does it matter who is in front.
        let crossing = guests.indices.contains { a in guests[(a + 1)...].contains { tileOf(guests[a]).insetBy(dx: 1, dy: 1).intersects(tileOf($0)) } }
        call.place(parts.isEmpty ? nil : Dictionary(uniqueKeysWithValues: parts.map { ($0.id, $0.part) }), over: crossing ? parts.map { .init(part: $0.part, radius: $0.radius) } : [])
        // In the page's own layer, from its bottom left.
        func inPage(_ r: CGRect) -> CGRect { CGRect(x: r.minX - box.minX, y: box.maxY - r.maxY, width: r.width, height: r.height) }
        func outline(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            let radius = min(radius, r.width / 2, r.height / 2)
            return CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        /// What is over this one, in its own shape. Another guest over it is drawn by the page itself.
        func front(_ i: Int) -> [CGPath] {
            places[(i + 1)...].filter { p in if case let .guest(id) = p.source { !call.cards.contains(id) } else { true } }
                .map { ($0.box.offsetBy(dx: shown.minX, dy: shown.minY), $0.radius) }.filter { $0.0.intersects(tileOf(i)) }.map { outline(inPage($0.0), $0.1) }
        }
        view.layer?.cornerRadius = guests.count == 1 ? places[first].radius : 0
        if guests.count == 1, front(first).isEmpty { view.layer?.mask = nil; return }
        // Only the guests' tiles show, without the cards in front of each.
        var path = CGMutablePath() as CGPath
        for i in guests {
            let tile = inPage(tileOf(i)), radius = guests.count == 1 ? 0 : min(places[i].radius, tile.width / 2, tile.height / 2)
            var one = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
            for r in front(i) { one = one.subtracting(r) }
            path = path.union(one)
        }
        let mask = CAShapeLayer()
        mask.frame = CGRect(origin: .zero, size: box.size)
        mask.path = path
        view.layer?.mask = mask
    }

    // MARK: Moving the floating one

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: bounds.height - p.y)
    }

    private var sourceClickStart: CGPoint?
    private var pendingFocus: DispatchWorkItem?

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        pendingFocus?.cancel()
        pendingFocus = nil
        sourceClickStart = nil
        if let divider = monitorDivider, divider.hit.contains(p) {
            if event.clickCount == 2 { model.scene.resizeMonitors(0.5); return }
            monitorGrab = (divider.tall ? p.y : p.x, model.scene.monitorSplit, divider.tall)
            return
        }
        if event.clickCount == 1, event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
           model.recording, !model.filmsAtHome, reframing == nil {
            sourceClickStart = p
        }
        if stackedPlace != nil {
            if event.clickCount == 2, event.modifierFlags.contains(.option), let at = TakeNoteDraft.place(p, in: shown, floating: nil) {
                return model.addTakeNote(x: at.x, y: at.y)
            }
            stackMouseDown(p, doubleClick: event.clickCount == 2)
            return
        }
        let edge = front?.insetBy(dx: -8, dy: -8)
        if event.clickCount == 2, let place = TakeNoteDraft.place(p, in: shown, floating: edge) { return model.addTakeNote(x: place.x, y: place.y) }
        guard let front, edge?.contains(p) == true else {
            if let spot = spots.last(where: { $0.contains(p) || $0.resizes(at: p) }), spot.moves { carry = (p, spot, spot.resizes(at: p), false) }
            return
        }
        // Where it really is: it may have been kept inside the frame.
        let box = SceneLayout.Box(x: Double((front.midX - shown.minX) / shown.width), y: Double((front.midY - shown.minY) / shown.height),
                            width: Double(front.width / shown.width))
        let nearX = min(abs(p.x - front.minX), abs(p.x - front.maxX)) < 24, nearY = min(abs(p.y - front.minY), abs(p.y - front.maxY)) < 24
        grab = (p, box, nearX && nearY)
    }

    override func mouseDragged(with event: NSEvent) {
        if let start = sourceClickStart, hypot(point(event).x - start.x, point(event).y - start.y) >= 4 {
            sourceClickStart = nil
        }
        if let monitorGrab {
            let p = point(event), span = monitorGrab.tall ? shown.height : shown.width
            let shift = (monitorGrab.tall ? p.y : p.x) - monitorGrab.start
            if span > 0 { model.scene.resizeMonitors(monitorGrab.fraction + Double(shift / span)) }
            return
        }
        if let stackGrab { dragStack(stackGrab, to: point(event)); return }
        if carry != nil { return carry(to: point(event), snaps: !event.modifierFlags.contains(.command)) }
        guard let grab, shown.width > 0 else { return }
        let p = point(event)
        var box = grab.box
        if grab.resize {  // any corner, around the middle
            let x = shown.minX + CGFloat(box.x) * shown.width, y = shown.minY + CGFloat(box.y) * shown.height
            let before = hypot(grab.start.x - x, grab.start.y - y), now = hypot(p.x - x, p.y - y)
            box.width = min(max(box.width * Double(now / max(before, 1)), 0.1), 1)
        } else {
            box.x += Double((p.x - grab.start.x) / shown.width)
            box.y += Double((p.y - grab.start.y) / shown.height)
        }
        model.scene.move(box)
    }

    /// A person being dragged, from where, and whether they moved yet: a click alone does nothing.
    private var carry: (start: CGPoint, spot: PeopleSpots.Spot, resize: Bool, moved: Bool)?

    private func carry(to p: CGPoint, snaps: Bool) {
        guard var now = carry, shown.width > 0 else { return }
        let by = CGSize(width: p.x - now.start.x, height: p.y - now.start.y)
        if !now.moved {
            guard hypot(by.width, by.height) > 3 else { return }
            now.moved = true
            carry = now
            model.scene.hovered = nil
        }
        let box = now.spot.box.offsetBy(dx: -shown.minX, dy: -shown.minY), near: CGFloat = snaps ? 7 : 0
        let corner = (x: now.start.x > now.spot.box.midX ? 1.0 : 0, y: now.start.y > now.spot.box.midY ? 1.0 : 0)
        let to = now.resize ? CardSpot.resize(box, corner: corner, by: by, in: shown.size, near: 0).rect : CardSpot.move(box, by: by, in: shown.size, near: near).rect
        model.scene.place(now.spot.source, at: CardSpot.box(to, in: shown.size), front: true)
    }

    // The buttons of whoever the mouse is on.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hover(point(event)) }
    override func mouseEntered(with event: NSEvent) { hover(point(event)) }
    override func mouseExited(with event: NSEvent) { hover(nil) }

    func hover(_ p: CGPoint?) {
        let new = p.flatMap { p in carry == nil && model.inPodcast ? PeopleSpots.hovered(p, model.scene.spots, now: model.scene.hovered, in: shown) : nil }
        if new != model.scene.hovered { model.scene.hovered = new }
    }

    private func stackMouseDown(_ p: CGPoint, doubleClick: Bool) {
        guard let place = stackedPlace, let scr = place.screenClip, let cam = place.cameraClip else { return }
        let screen = scr.offsetBy(dx: shown.minX, dy: shown.minY)
        let camera = cam.offsetBy(dx: shown.minX, dy: shown.minY)
        let onScreen = screen.contains(p)
        let onCamera = camera.contains(p)
        let mode = model.scene.mode
        let screenTop = mode == .overlay
        let boundary = screenTop ? screen.maxY : screen.minY
        if let selected = reframing, !(selected ? onScreen : onCamera) {
            reframing = nil
            needsLayout = true
            if !doubleClick { return }
        }
        guard onScreen || onCamera else { return }
        if doubleClick {
            reframing = onScreen
            needsLayout = true
        }
        if let selected = reframing, let stack = model.scene.scene.stack {
            let image = selected ? place.screen ?? scr : place.camera
            let panel = selected ? scr : cam
            stackGrab = .pan(screen: selected, start: p, initial: selected ? stack.screenPan : stack.cameraPan,
                             overflow: CGSize(width: image.width - panel.width, height: image.height - panel.height))
        } else if abs(p.y - boundary) <= 10 {
            stackGrab = .resize(start: p.y, height: Double(scr.height / shown.height), screenTop: screenTop)
        } else {
            stackGrab = .swap(start: p, other: onScreen ? camera : screen, original: mode)
        }
    }

    private func dragStack(_ grab: StackGrab, to p: CGPoint) {
        guard shown.height > 0 else { return }
        switch grab {
        case let .resize(start, height, screenTop):
            model.scene.resizeStack(height + Double((p.y - start) / shown.height) * (screenTop ? 1 : -1))
        case let .swap(start, other, original):
            guard abs(p.y - start.y) > 8 else { return }
            let swapped = other.contains(p)
            let next: SceneLayout.Mode = swapped ? (original == .overlay ? .background : .overlay) : original
            model.scene.set(next)
        case let .pan(screen, start, initial, overflow):
            func shifted(_ initial: CGFloat, _ delta: CGFloat, _ overflow: CGFloat) -> CGFloat {
                guard overflow > 0.5 else { return initial }
                return min(max(initial - delta * 2 / overflow, -1), 1)
            }
            model.scene.reframeStack(screen: screen, pan: CGPoint(x: shifted(initial.x, p.x - start.x, overflow.width),
                                                                 y: shifted(initial.y, p.y - start.y, overflow.height)))
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if let divider = monitorDivider {
            let hit = divider.hit
            addCursorRect(CGRect(x: hit.minX, y: bounds.height - hit.maxY, width: hit.width, height: hit.height),
                          cursor: divider.tall ? .resizeUpDown : .resizeLeftRight)
        }
        guard let screen = stackedPlace?.screenClip else { return }
        addCursorRect(shown, cursor: .openHand)
        if reframing == nil {
            let y = model.scene.mode == .overlay ? screen.maxY : screen.minY
            addCursorRect(CGRect(x: shown.minX, y: shown.maxY - y - 10, width: shown.width, height: 20), cursor: .resizeUpDown)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { menu(at: point(event)) }

    /// nil: nothing to lay out there. With someone else in the room, each card has its own.
    func menu(at p: CGPoint) -> NSMenu? { model.scene.others.isEmpty ? screenMenu(p) : cardMenu(p) }

    private func addSourceFocus(to menu: NSMenu, at p: CGPoint) {
        let scene = model.scene
        let choices = LiveSourceChoice.available(in: model)
        let card = cards.last { $0.box.contains(p) }?.source
        if let focused = scene.focusedSource {
            menu.addItem(ActionItem("Show All Sources") { scene.showAllSources() })
            if card == focused { menu.addItem(.separator()); return }
        }
        if choices.count > 1, let choice = choices.first(where: { $0.source == card }) {
            menu.addItem(ActionItem("Focus \(choice.name)") { scene.focus(choice.source) })
        }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
    }

    /// You and the shared screen. Where the two share the picture, all of it has the menu.
    private func screenMenu(_ p: CGPoint) -> NSMenu? {
        let scene = model.scene
        guard shown.contains(p), screenArea?.contains(p) == true || stackedPlace != nil || scene.arrangement != nil || scene.focusedSource != nil else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        addSourceFocus(to: menu, at: p)
        func add(_ title: String, on: Bool = false, _ action: @escaping () -> Void) {
            let item = ActionItem(title, action)
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        add("Add Screen...") { scene.pickScreens() }
        if scene.screenCount > 0 { add("Change Screen...") { scene.chooseScreen() } }
        if scene.screenCount > 1 {
            for source in scene.shared { add("Remove \(scene.screenName(source))") { scene.remove(source) } }
            add("Remove All Screens") { scene.removeScreens() }
        } else if scene.screenCount > 0 {
            add("Remove Screen") { scene.removeScreens() }
        }
        if scene.podcast { add("Record Its Sound", on: scene.wantsSound) { scene.toggleSound() } }
        menu.addItem(.separator())
        for choice in scene.choices { add(choice.menuTitle, on: choice.on) { scene.use(choice.scene) } }
        menu.addItem(.separator())
        if scene.canSwap { add("Swap Sides") { scene.swapSides() } }
        if scene.stacked {
            add("Reframe Screen", on: reframing == true) { [weak self] in self?.reframing = true; self?.needsLayout = true }
            add("Reframe Camera", on: reframing == false) { [weak self] in self?.reframing = false; self?.needsLayout = true }
            if reframing != nil { add("Done Reframing") { [weak self] in self?.reframing = nil; self?.needsLayout = true } }
            if model.isTaking, let at = TakeNoteDraft.place(p, in: shown, floating: nil) {
                add("Add Note Here") { [weak self] in self?.model.addTakeNote(x: at.x, y: at.y) }
            }
        } else if LayoutChoices.canFill(scene.scene) { add("Fill", on: scene.fill) { scene.fill.toggle() } }
        if scene.scene.canGap { add("Margins", on: scene.gaps) { scene.gaps.toggle() } }
        addFaces(to: menu)
        if scene.arrangement == nil { add("Reset Size") { scene.resetSize() } }
        if let one = scene.filmed, scene.filmSize != nil {
            menu.addItem(.separator())
            add("Rotate \(one.kind.name)") { scene.turnFilm() }
            add("Straighten \(one.kind.name)...") { scene.straightening = true }
            add("Easier to Read", on: one.clear == true) { scene.clearFilm(one.clear != true) }
        }
        if scene.screenCount > 0 {
            menu.addItem(.separator())
            HiddenFromScreen.shared.add(scene.hideScreen, to: menu)
        }
        return menu
    }

    /// For the card there: what is about it alone comes first.
    private func cardMenu(_ p: CGPoint) -> NSMenu? {
        let scene = model.scene
        guard scene.sources.count > 1, let card = cards.last(where: { $0.box.contains(p) })?.source else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        addSourceFocus(to: menu, at: p)
        func add(_ title: String, on: Bool = false, enabled: Bool = true, _ action: @escaping () -> Void) {
            let item = ActionItem(title, action)
            item.state = on ? .on : .off
            item.isEnabled = enabled
            menu.addItem(item)
        }
        if card.isScreen {
            add("Add Screen...") { scene.pickScreens() }
            if card == .screen(0) { add("Change Screen...") { scene.chooseScreen() } }
            add(scene.screenCount > 1 ? "Remove \(scene.screenName(card))" : "Remove Screen") { scene.remove(card) }
            add("Record Its Sound", on: scene.wantsSound) { scene.toggleSound() }
            menu.addItem(.separator())
            HiddenFromScreen.shared.add(scene.hideScreen(card), to: menu)
            menu.addItem(.separator())
        }
        if card == .camera2 {
            if model.canSelectSecond(nil) {
                add("Remove Camera 2") { [model] in model.selectSecond(nil) }
                menu.addItem(.separator())
            }
        }
        if case .guest = card, model.call.isOn {
            let call = model.call
            add("Copy Link", enabled: model.rooms.here != nil) { [model] in if let id = model.rooms.here { model.copyLink(id) } }
            if case let .guest(id) = card { add("Remove \(call.name(of: id))...") { [model] in model.removeGuest(id) } }
            add("Leave Room", enabled: call.phase == .on && model.leaving == nil) { [model] in model.leaveRoom() }
            menu.addItem(.separator())
        }
        if !card.isScreen, scene.canBall(card) {
            let on = scene.isBall(card)
            add(on ? "Big Again" : "Little Ball") { scene.ball(card, !on) }
            if scene.canHide(card) { add("Hide \(card == .me ? "Yourself" : model.call.personName(card))") { scene.hide(card) } }
            menu.addItem(.separator())
        }
        let hidden = scene.hiddenPeople
        if !hidden.isEmpty {
            for one in hidden { add("Show \(one == .me ? "Yourself" : model.call.personName(one))") { scene.bringBack(one) } }
            menu.addItem(.separator())
        }
        // Hide and Show of a person are above, by name.
        for (i, group) in LayoutChoices.all(scene.scene, has: scene.sources, about: card, scene.frame).map({ $0.filter { !Self.isAboutAPerson($0, scene.canHide(card) ? card : nil, hidden) } }).filter({ !$0.isEmpty }).enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            for choice in group { add(choice.title, on: choice.on) { scene.use(choice.scene) } }
        }
        let fills = LayoutChoices.canFill(scene.scene)
        if fills || scene.canSwap || scene.scene.canGap || scene.scene.floatsFaces || front != nil { menu.addItem(.separator()) }
        if fills { add("Fill", on: scene.fill) { scene.fill.toggle() } }
        if scene.canSwap { add("Swap Sides") { scene.swapSides() } }
        if scene.scene.canGap { add("Margins", on: scene.gaps) { scene.gaps.toggle() } }
        addFaces(to: menu)
        if front != nil { add("Reset Size") { scene.resetSize() } }
        return menu
    }

    private static func isAboutAPerson(_ choice: LayoutChoice, _ card: CardSource?, _ hidden: [CardSource]) -> Bool {
        card.map { choice.title == "Hide \(SceneLayout.name($0))" } == true || hidden.contains { choice.title == "Show \(SceneLayout.name($0))" }
    }

    /// The shape of the faces, while they float over a screen.
    private func addFaces(to menu: NSMenu) {
        let scene = model.scene
        guard scene.scene.floatsFaces else { return }
        let list = NSMenu(), item = NSMenuItem(title: "Faces", action: nil, keyEquivalent: "")
        list.autoenablesItems = false
        for one in FaceShape.allCases {
            let choice = ActionItem(one.label) { scene.faces = one }
            choice.state = scene.faces == one ? .on : .off
            list.addItem(choice)
        }
        item.submenu = list
        menu.addItem(item)
    }

    private final class ActionItem: NSMenuItem {
        private let run: () -> Void
        init(_ title: String, _ run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(go), keyEquivalent: "")
            target = self
        }
        required init(coder: NSCoder) { fatalError("not used") }
        @objc private func go() { run() }
    }

    override func mouseUp(with event: NSEvent) {
        grab = nil
        stackGrab = nil
        carry = nil
        monitorGrab = nil
        let p = point(event)
        if let start = sourceClickStart {
            let tiles = cards.map { LiveSourceTile(source: $0.source, box: $0.box) }
            if let source = LiveSourceTile.clicked(tiles, at: p, from: start) {
                let choices = LiveSourceChoice.available(in: model)
                if choices.count > 1, choices.contains(where: { $0.source == source }) {
                    // Wait for a possible second click so the note lands on the original picture.
                    let look = model.scene.scene.look
                    let action = DispatchWorkItem { [weak self] in
                        guard let self, self.window != nil, self.model.recording,
                              self.model.scene.scene.look == look else { return }
                        self.model.scene.focus(source)
                    }
                    pendingFocus = action
                    DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: action)
                }
            }
        }
        sourceClickStart = nil
        hover(p)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { model.window = window }
    }

    /// Home and the recorder each have a place for the picture. The call's page goes along with it.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        needsLayout = true
    }
}

struct PreviewArea: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    var home = false
    /// Camera 2 is in the picture itself.
    @State private var second = false
    @State private var sourceFocused = false
    @State private var hoveringSecond = false
    @AppStorage(SecondCameraRows.previewKey) private var showSecondPreview = true
    /// In full screen, the room it leaves for the bars. nil: anywhere else.
    var clear: StageLayout.Kind.Clear?

    var body: some View {
        // While Home films, its picture has what Record's has, and Record's hidden one has nothing.
        let films = model.filmsAtHome
        CameraSurface(model: model, full: model.full, home: home && !films, active: home || model.recording && !films, below: clear?.bottom ?? 0) {
            ZStack {
                // Home and Record attach the same persistent native preview, never two hosts at once.
                if home || !model.previewAtHome {
                    PreviewView(model: model, home: home)
                        .onAppear { updateSourceVisibility() }
                        .onReceive(model.scene.objectWillChange.receive(on: RunLoop.main)) { _ in updateSourceVisibility() }
                }
                if !home, model.recording { StudioSourceLabels(model: model, scene: model.scene) }
                RemoveScreenButton(scene: model.scene, full: model.full, taking: model.isTaking)
                emptyMessage
                if !home, model.inPodcast, !model.pausedHere {
                    SharedStage(call: model.call)
                }
                if home, !films, model.cameraOn, showSecondPreview, !second, !sourceFocused, let image = model.secondPicture {
                    VStack { Spacer(); HStack { Spacer(); secondPreview(image) } }
                        .padding(.horizontal, 12).padding(.bottom, 62)
                }
                if home == films {
                    GeometryReader { geo in
                        if prompter.layout == .overlay, prompter.script != nil {
                            ScriptBox(model: model, prompter: prompter, area: geo.size)
                        }
                    }
                    VStack(spacing: 12) {
                        Spacer()
                        if let flash = model.flash {
                            Text(flash)
                                .font(.system(size: 26, weight: .bold))
                                .padding(.horizontal, 24).padding(.vertical, 12)
                                .background(.black.opacity(0.75), in: Capsule())
                        }
                        HStack(spacing: 12) {
                            if clear == nil { RecBadge(state: model.state, clock: model.clock, base: model.before, not: model.notRecording) }
                            if clear == nil, model.cutting { Badge("Cutting...", color: .orange) }
                            Spacer()
                            if clear == nil, model.ownCard, model.cameraID != nil { Badge("Reference only", color: .gray) }

                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, model.muted && clear == nil ? 0 : 16)
                        if model.muted, clear == nil {
                            Text("MUTED")
                                .font(.system(size: 34, weight: .black))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color.red.opacity(0.9))
                        }
                    }
                    .allowsHitTesting(false)
                    if model.inPodcast {
                        OnScreenOnPicture(model: model.onScreen, scene: model.scene)
                        ReactionsOnPicture(reactions: model.reactions, scene: model.scene)
                        PeopleOnPicture(scene: model.scene, call: model.call, full: model.full)
                    }
                    TakeNoteLayer(model: model, scene: model.scene)
                    if model.cameraOn, showSecondPreview, !second, !sourceFocused, let image = model.secondPicture {
                        VStack {
                            Spacer()
                            HStack { Spacer(); secondPreview(image) }
                        }.padding(.horizontal, 16).padding(.bottom, model.muted && clear == nil ? 68 : 16)
                    }
                }
            }
            .padding(.top, clear?.top ?? 0).padding(.bottom, clear?.bottom ?? 0)
            .overlay(alignment: .bottom) { if let clear, clear.marks { marks.padding(.bottom, max(clear.bottom - StageLayout.Kind.Clear.strip, 0)) } }
        }
    }

    private func updateSourceVisibility() {
        let scene = model.scene
        second = scene.showsSecond || scene.filmed.map { scene.filmSize != nil && scene.scene.shows($0.source) } == true
        sourceFocused = scene.focusedSource != nil
    }

    private func secondPreview(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxWidth: 120, maxHeight: 68)
            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.tile))
            .overlay(RoundedRectangle(cornerRadius: Kit.Corner.tile).strokeBorder(Kit.line))
            .overlay(alignment: .topLeading) {
                Text("Camera 2").font(.kit(.small)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.black.opacity(0.65), in: Capsule()).padding(4)
            }
            .overlay(alignment: .topTrailing) {
                if hoveringSecond {
                    Button {
                        if model.canSelectSecond(nil) { model.selectSecond(nil) }
                        else { showSecondPreview = false }
                    } label: {
                        Image(systemName: model.canSelectSecond(nil) ? "xmark" : "eye.slash").font(.caption.bold()).foregroundStyle(.white)
                            .frame(width: 24, height: 24).background(.black.opacity(0.8), in: Circle())
                    }.buttonStyle(.plain).padding(3)
                        .help(model.canSelectSecond(nil) ? "Remove Camera 2 and keep recorded footage" : "Hide preview only. Camera 2 remains connected.")
                        .accessibilityLabel(model.canSelectSecond(nil) ? "Remove Camera 2" : "Hide preview")
                }
            }
            .contentShape(Rectangle())
            .onHover { hoveringSecond = $0 }
            .contextMenu {
                Button("Remove Camera 2") { model.selectSecond(nil) }.disabled(!model.canSelectSecond(nil))
                Button("Hide preview only") { showSecondPreview = false }
                Button("Camera 2 settings") { model.showCamera = true }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Camera 2, live")
    }

    /// Under a full picture, never on it.
    private var marks: some View {
        HStack(spacing: 12) {
            RecBadge(state: model.state, clock: model.clock, base: model.before, not: model.notRecording)
            if model.cutting { Badge("Cutting...", color: .orange) }
            if model.muted { Badge("MUTED", color: Kit.red) }
            Spacer()
            if model.ownCard, model.cameraID != nil { Badge("Reference only", color: .gray) }
        }
        .padding(.horizontal, 16).frame(height: StageLayout.Kind.Clear.strip)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var emptyMessage: some View {
        if model.prepared, model.cameraAllowed, !model.cameraOn, !model.cameras.isEmpty, model.state == .idle {
            previewChoices(model.previewDeclined ? "Camera off" : "Choose a camera")
        } else if model.prepared, model.ownCard, !model.cameraOn {
            Button("Wake camera and mic") { model.turnOn() }.buttonStyle(.pill).howTo("Camera on and off")
        } else if model.ownCard, model.prepared, model.cameraID == nil {
            VStack(spacing: 10) {
                Image(systemName: "sdcard").font(.system(size: 44)).foregroundStyle(.white.opacity(0.5))
                message(model.isTaking ? "Your camera is recording to its card" : "Your camera records to its own card")
                if model.noReference { Text("The Mac's camera isn't sending a picture. Is the lid closed? You can record without it.").font(.system(size: 15)).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center) }
            }
        } else if model.cameraOn, model.noPicture, !model.scene.hasScreen {
            if model.state == .idle { previewChoices("Camera unavailable", retrying: !model.cameras.isEmpty) }
            else { message("Camera unavailable") }
        } else if !model.prepared {
            message("Checking available cameras...")
        } else if !model.cameraAllowed {
            VStack(spacing: 16) {
                message("OpenCam is not allowed to use the camera")
                SettingsButton(pane: "Privacy_Camera")
            }
        } else if model.cameras.isEmpty {
            VStack(spacing: 10) {
                message(model.detectedCameras.isEmpty ? "No camera connected" : "Choose a camera")
                Text(model.noCameraText).font(.system(size: 14)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center).frame(maxWidth: 460)
                if !model.detectedCameras.isEmpty {
                    Flow(spacing: 8, line: 8) { ForEach(model.detectedCameras) { camera in Button(camera.name) { model.useHiddenCamera(camera.id) }.buttonStyle(.mainPill) } }.frame(maxWidth: 480)
                }
                OpenCameraSettings()
            }
        }
    }

    private func previewChoices(_ status: String, retrying: Bool = false) -> some View {
        PreviewCameraChoices(cameras: model.cameras, selected: model.cameraID, status: status, retrying: retrying, declined: model.previewDeclined,
                             choose: { model.choosePreviewCamera($0, second: $1) }, rest: model.declinePreview)
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.9))
    }
}

/// Direct choices when the preview is off or a detected camera is unavailable.
struct PreviewCameraChoices: View {
    let cameras: [DeviceInfo]
    let selected: String?
    let status: String
    var retrying = false
    var declined = false
    let choose: (String, String?) -> Void
    let rest: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(status).font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.9))
            if retrying { Text("Checking the connection automatically").font(.kit(.small)).foregroundStyle(.quiet) }
            Flow(spacing: 8, line: 8) {
                ForEach(cameras) { camera in
                    Button(camera.name) { choose(camera.id, nil) }.buttonStyle(.mainPill)
                }
            }
            .frame(maxWidth: 480)
            HStack(spacing: 8) {
                if let first = cameras.first(where: { $0.id == selected }) ?? cameras.first {
                    let others = cameras.filter { $0.id != first.id }
                    if others.count == 1, let second = others.first {
                        Button("Both") { choose(first.id, second.id) }.buttonStyle(.pill)
                    } else if others.count > 1 {
                        PillMenu {
                            ForEach(others) { second in Button("\(first.name) + \(second.name)") { choose(first.id, second.id) } }
                        } face: { Text("Two cameras") }
                    }
                }
                Button("Don't use camera", action: rest).buttonStyle(.pill(on: declined))
                OpenCameraSettings()
            }
            .controlSize(.small)
        }
        .padding(16)
        .howTo("Camera, mic and format")
    }
}

/// Opens System Settings at a privacy pane.
struct SettingsButton: View {
    let pane: String

    var body: some View {
        Button("Open System Settings") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                NSWorkspace.shared.open(url)
            }
        }
        .focusable(false)
        .help("Turn on OpenCam there, then open the app again.")
    }
}

struct Badge: View {
    let text: String
    let color: Color

    init(_ text: String, color: Color) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(color, in: Capsule())
    }
}

struct RecBadge: View {
    let state: EngineState
    @ObservedObject var clock: ClockModel
    /// How much of the take there already was.
    var base = 0.0
    @ObservedObject var not: NotRecording

    var body: some View {
        switch state {
        case .idle: if not.isOn { Badge("Not recording", color: Kit.amber) }
        case .finishing: Badge("Saving...", color: .white)
        case .recording, .paused:
            HStack(spacing: 10) {
                Circle().fill(state == .recording ? Kit.red : Kit.amber).frame(width: 11, height: 11)
                Text(state == .recording ? "REC" : "PAUSED")
                Text(clockText(base + clock.time)).monospacedDigit()
            }
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(state == .recording ? .white : Kit.amber)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(.black.opacity(0.7), in: Capsule())
        }
    }
}

func clockText(_ seconds: Double) -> String {
    let s = seconds.isFinite ? max(0, Int(seconds)) : 0
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        : String(format: "%02d:%02d", s / 60, s % 60)
}

func sizeText(_ bytes: Int64) -> String {
    let gb = Double(bytes) / 1e9
    if gb >= 100 { return String(format: "%.0f GB", gb) }
    return gb >= 1 ? String(format: "%.1f GB", gb) : String(format: "%.0f MB", gb * 1000)
}

/// A local view of the incoming track. It never publishes the guest's pixels back into the call.
private struct SharedStage: View {
    @ObservedObject var call: CallModel

    var body: some View {
        if let id = call.focusedScreen, let image = call.screenPreviews[id] {
            ZStack(alignment: .bottom) {
                Color.black
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Image(systemName: "rectangle.on.rectangle")
                    Text(call.name(of: id) + "’s screen").lineLimit(1)
                    Button("Hide") { call.hideGuestScreen(id) }
                }
                .foregroundStyle(.white).padding(10).background(.black.opacity(0.82), in: Capsule())
                .padding(.bottom, 44)
            }
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.purple, lineWidth: 4).allowsHitTesting(false))
        }
    }
}
