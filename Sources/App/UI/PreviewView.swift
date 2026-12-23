import AVFoundation
import Capture
import Combine
import Document
import Editing
import SwiftUI

/// The camera picture. One layer for the life of the window: rebuilding it would disturb the session.
struct PreviewView: NSViewRepresentable {
    let model: AppModel

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        take(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { take(view) }

    private func take(_ view: NSView) {
        let preview = model.preview
        guard preview.superview !== view else { return }
        preview.frame = view.bounds
        preview.autoresizingMask = [.width, .height]
        view.addSubview(preview)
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
        screen.videoGravity = .resize
        clip.addSublayer(screen)
        second.videoGravity = .resize
        secondBox.addSublayer(second)
        cameraBox.addSublayer(preview)
        cameraBox.addSublayer(played)
        played.player = model.playback.player
        played.isHidden = true
        for layer in [cameraBox, secondBox, clip] {
            layer.masksToBounds = true
            frameLayer.addSublayer(layer)
        }
        model.scene.onLayout = { [weak self] in self?.needsLayout = true }
        // The camera's size can change at any time, and a paused take's playback comes and goes.
        sizes = model.objectWillChange
            .merge(with: model.clock.$width.removeDuplicates().map { _ in },
                   model.clock.$bar.map { $0.playhead != nil }.removeDuplicates().map { _ in })
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.needsLayout = true }
    }

    /// The paused take's picture shows in place of the camera once a place is picked on the bar.
    nonisolated static func showsPlayback(paused: Bool, loaded: Bool, playhead: Bool) -> Bool { paused && loaded && playhead }

    private let frameLayer = CALayer()
    private let preview = AVCaptureVideoPreviewLayer()
    /// A paused take playing back, placed, mirrored and zoomed exactly as the camera is, so nothing jumps.
    private let played = AVPlayerLayer()
    private var screen: AVSampleBufferDisplayLayer { model.scene.screen.display }
    /// Shows only the part of the screen with something in it.
    private let clip = CALayer()
    /// Show only the part of each camera that is in its place.
    private let cameraBox = CALayer(), secondBox = CALayer()
    private lazy var second: AVSampleBufferDisplayLayer = (model.engine as? CaptureEngine)?.secondDisplay ?? AVSampleBufferDisplayLayer()
    private var sizes: AnyCancellable?
    /// The floating one, from the top left of the view.
    private var front: CGRect?
    private var shown = CGRect.zero
    private var screenArea: CGRect?
    /// Where each card is, back to front, from the top left of the view.
    private var cards: [(source: CardSource, box: CGRect)] = []
    private var grab: (start: CGPoint, box: SceneLayout.Box, resize: Bool)?

    override func layout() {
        super.layout()
        let clock = model.clock, scene = model.scene.scene
        var camera = CGSize(width: clock.width, height: clock.height)
        if camera.width < 1 { camera = model.format.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 16, height: 9) }
        let shape = model.scene.frame.size(camera: camera)
        let k = min(bounds.width / shape.width, bounds.height / shape.height)
        let size = CGSize(width: shape.width * k, height: shape.height * k)
        shown = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        let screenSize = model.scene.screenSize, secondSize = model.scene.secondSize, mirrored = model.isMirrored(model.cameraID)
        let old = scene.place(in: size, camera: camera, screen: screenSize), arranged = scene.arrangement != nil
        // Back to front.
        var places: [SceneLayout.Place] = []
        if arranged {
            places = scene.places(in: size, mirrored: mirrored ? [.me, .camera2] : []) { source in
                switch source {
                case .me: camera
                case .camera2: secondSize
                case .screen: screenSize
                case let .guest(id): model.call.size(of: id)
                }
            }
        } else {
            places = [.init(source: .me, box: old.camera, picture: old.camera, radius: scene.mode == .background ? old.radius : 0)]
            if let r = old.screen { places.insert(.init(source: .screen(0), box: r, picture: r, radius: scene.mode == .overlay ? old.radius : 0), at: scene.mode == .overlay ? 1 : 0) }
        }
        // Layers count from the bottom left.
        func flipped(_ r: CGRect, in h: CGFloat) -> CGRect { CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameLayer.frame = shown
        let b = SceneLayout.backdrop
        frameLayer.backgroundColor = arranged ? CGColor(srgbRed: b.0, green: b.1, blue: b.2, alpha: 1) : nil
        let playing = Self.showsPlayback(paused: model.pausedHere, loaded: model.playbackLoaded, playhead: clock.bar.playhead != nil)
        preview.isHidden = playing
        played.isHidden = !playing
        // All of the camera, even if its size is not known yet.
        preview.videoGravity = model.scene.frame == .native && scene.isJustMe ? .resizeAspect : .resizeAspectFill
        played.videoGravity = preview.videoGravity
        for (source, box) in [(CardSource.me, cameraBox), (.camera2, secondBox), (.screen(0), clip)] {
            guard let i = places.firstIndex(where: { $0.source == source }) else { box.isHidden = true; continue }
            let p = places[i]
            box.isHidden = false
            box.frame = flipped(p.box, in: size.height)
            box.cornerRadius = p.radius
            box.zPosition = CGFloat(i)
            // Where the whole picture is, in the box.
            let inside = p.picture.offsetBy(dx: -p.box.minX, dy: -p.box.minY)
            if source.isScreen, let whole = screenSize {
                let part = scene.visible(whole), k = p.picture.width / part.width
                screen.frame = flipped(CGRect(x: inside.minX - part.minX * k, y: inside.minY - part.minY * k, width: whole.width * k, height: whole.height * k), in: p.box.height)
            } else {
                for layer in source == .me ? [preview, played] as [CALayer] : [second] {
                    layer.transform = CATransform3DIdentity
                    layer.frame = flipped(inside, in: p.box.height)
                    if mirrored { layer.transform = CATransform3DMakeScale(-1, 1, 1) }
                }
            }
        }
        CATransaction.commit()
        (model.engine as? CaptureEngine)?.showsSecond = model.scene.showsSecond
        front = arranged ? nil : old.front(scene.mode)?.offsetBy(dx: shown.minX, dy: shown.minY)
        cards = places.map { ($0.source, $0.box.offsetBy(dx: shown.minX, dy: shown.minY).intersection(shown)) }
        placeCall(places)
        screenArea = cards.last { $0.source.isScreen }?.box
        let corner = screenArea.map { CGPoint(x: $0.maxX - 18, y: $0.minY + 18) }
        let picture = shown
        if picture != model.scene.picture { DispatchQueue.main.async { [model] in if model.scene.picture != picture { model.scene.picture = picture } } }
        if corner != model.scene.corner { DispatchQueue.main.async { [model] in if model.scene.corner != corner { model.scene.corner = corner } } }
    }

    /// The call's page, in its guest's card: a view of its own over the picture, with the cards in front of it cut out of it, so
    /// they show. It goes beside this view, not in it: this one holds its own layers, which can't hold views. With no card it
    /// waits under the picture, where it can't be seen and the call isn't slowed down.
    private func placeCall(_ places: [SceneLayout.Place]) {
        guard let view = model.call.page?.view, let holder = superview else { return }
        let i = model.call.shown.flatMap { id in places.firstIndex { $0.source == .guest(id) } }
        let over = (holder.subviews.firstIndex(of: view) ?? -1) > (holder.subviews.firstIndex(of: self) ?? -1)
        if view.superview !== holder || over != (i != nil) { holder.addSubview(view, positioned: i != nil ? .above : .below, relativeTo: self) }
        // Views count from the bottom left, the cards from the top left.
        func inHolder(_ r: CGRect) -> CGRect { holder.convert(CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height), from: self) }
        guard let i else {
            view.frame = inHolder(shown.width >= 2 && shown.height >= 2 ? shown : CGRect(x: 0, y: 0, width: 320, height: 180))
            view.layer?.cornerRadius = 0
            view.layer?.mask = nil
            return
        }
        let box = places[i].box.offsetBy(dx: shown.minX, dy: shown.minY).intersection(shown)
        view.frame = inHolder(box)
        view.layer?.cornerRadius = places[i].radius
        let front = places[(i + 1)...].map { $0.box.offsetBy(dx: shown.minX, dy: shown.minY) }.filter { $0.intersects(box) }
        guard !front.isEmpty else { view.layer?.mask = nil; return }
        let path = CGMutablePath()
        path.addRect(CGRect(origin: .zero, size: box.size))
        // In the page's own layer, from its bottom left.
        for r in front { path.addRect(CGRect(x: r.minX - box.minX, y: box.maxY - r.maxY, width: r.width, height: r.height)) }
        let mask = CAShapeLayer()
        mask.frame = CGRect(origin: .zero, size: box.size)
        mask.path = path
        mask.fillRule = .evenOdd
        view.layer?.mask = mask
    }

    // MARK: Moving the floating one

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: bounds.height - p.y)
    }

    override func mouseDown(with event: NSEvent) {
        let p = point(event)
        let edge = front?.insetBy(dx: -8, dy: -8)
        if event.clickCount == 2, let place = TakeNoteDraft.place(p, in: shown, floating: edge) { return model.addTakeNote(x: place.x, y: place.y) }
        guard let front, edge?.contains(p) == true else { return }
        // Where it really is: it may have been kept inside the frame.
        let box = SceneLayout.Box(x: Double((front.midX - shown.minX) / shown.width), y: Double((front.midY - shown.minY) / shown.height),
                            width: Double(front.width / shown.width))
        let nearX = min(abs(p.x - front.minX), abs(p.x - front.maxX)) < 24, nearY = min(abs(p.y - front.minY), abs(p.y - front.maxY)) < 24
        grab = (p, box, nearX && nearY)
    }

    override func mouseDragged(with event: NSEvent) {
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

    override func menu(for event: NSEvent) -> NSMenu? { menu(at: point(event)) }

    /// nil: nothing to lay out there.
    func menu(at p: CGPoint) -> NSMenu? { model.scene.podcast ? cardMenu(p) : screenMenu(p) }

    /// The Record room's: only the shared screen has one.
    private func screenMenu(_ p: CGPoint) -> NSMenu? {
        guard let screenArea, screenArea.contains(p) else { return nil }
        let scene = model.scene, menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, on: Bool = false, _ action: @escaping () -> Void) {
            let item = ActionItem(title, action)
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        add("Change Screen...") { scene.chooseScreen() }
        add("Remove Screen") { scene.screen.stop() }
        menu.addItem(.separator())
        add("Just Me") { scene.set(.camera) }
        add("Screen Over Me", on: scene.mode == .overlay) { scene.set(.overlay) }
        add("Me Over Screen", on: scene.mode == .background) { scene.set(.background) }
        menu.addItem(.separator())
        if scene.mode == .background { add("Fill", on: scene.fill) { scene.fill.toggle() } }
        add("Reset Size") { scene.resetSize() }
        return menu
    }

    /// The Studio's, for the card there.
    private func cardMenu(_ p: CGPoint) -> NSMenu? {
        let scene = model.scene
        guard scene.sources.count > 1, let card = cards.last(where: { $0.box.contains(p) })?.source else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, on: Bool = false, enabled: Bool = true, _ action: @escaping () -> Void) {
            let item = ActionItem(title, action)
            item.state = on ? .on : .off
            item.isEnabled = enabled
            menu.addItem(item)
        }
        if card.isScreen {
            add("Change Screen...") { scene.chooseScreen() }
            add("Remove Screen") { scene.screen.stop() }
            add("Record Its Sound", on: scene.wantsSound) { scene.toggleSound() }
            menu.addItem(.separator())
        }
        if card == .camera2 {
            add("Remove Camera 2", enabled: model.state == .idle) { [model] in model.selectSecond(nil) }
            menu.addItem(.separator())
        }
        if case .guest = card, model.call.isOn {
            let call = model.call
            add("Copy Guest Link", enabled: call.phase == .on) { call.copyLink() }
            add("End Call", enabled: call.phase == .on && model.state == .idle) { call.end() }
            menu.addItem(.separator())
        }
        for (i, group) in LayoutChoices.all(scene.scene, has: scene.sources, about: card, scene.frame).enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            for choice in group { add(choice.title, on: choice.on) { scene.use(choice.scene) } }
        }
        let fills = LayoutChoices.canFill(scene.scene)
        if fills || front != nil { menu.addItem(.separator()) }
        if fills { add("Fill", on: scene.fill) { scene.fill.toggle() } }
        for one in LayoutChoices.sides(scene.scene, tall: scene.isTall) { add(one.title, on: one.on) { scene.put(one.side) } }
        if front != nil { add("Reset Size") { scene.resetSize() } }
        return menu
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

    override func mouseUp(with event: NSEvent) { grab = nil }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { model.window = window }
    }
}

struct PreviewArea: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    /// Camera 2 is in the picture itself.
    @State private var second = false

    var body: some View {
        ZStack {
            PreviewView(model: model).onReceive(model.scene.objectWillChange.receive(on: RunLoop.main)) { _ in second = model.scene.showsSecond }
            RemoveScreenButton(scene: model.scene)
            emptyMessage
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
                    RecBadge(state: model.state, clock: model.clock, base: model.before)
                    if model.cutting { Badge("Cutting...", color: .orange) }
                    Spacer()
                    if model.ownCard, model.cameraID != nil { Badge("Reference only", color: .gray) }
                    // Only to look at. It is not recorded here.
                    if model.isTaking, !second, let image = model.secondPicture {
                        Image(decorative: image, scale: 1).resizable().scaledToFit().frame(height: 90)
                            .clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.6), lineWidth: 1))
                            .accessibilityLabel("Camera 2, live")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, model.muted ? 0 : 16)
                if model.muted {
                    Text("MUTED")
                        .font(.system(size: 34, weight: .black))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.red.opacity(0.9))
                }
            }
            .allowsHitTesting(false)
            TakeNoteLayer(model: model, scene: model.scene)
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private var emptyMessage: some View {
        if model.prepared, model.cameraAllowed, !model.cameraOn, model.ownCard || !model.cameras.isEmpty {
            Button { model.turnOn() } label: {
                VStack(spacing: 10) {
                    Image(systemName: "video.slash").font(.system(size: 44)).foregroundStyle(.white.opacity(0.5))
                    message("The camera and mic are off")
                    Text("Click to turn them on. Or press R to record.").font(.system(size: 14)).foregroundStyle(.white.opacity(0.75))
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).howTo("Camera on and off")
        } else if model.ownCard, model.prepared, model.cameraID == nil {
            VStack(spacing: 10) {
                Image(systemName: "sdcard").font(.system(size: 44)).foregroundStyle(.white.opacity(0.5))
                message(model.isTaking ? "Your camera is recording to its card" : "Your camera records to its own card")
                if model.noReference { Text("The Mac's camera isn't sending a picture. Is the lid closed? You can record without it.").font(.system(size: 15)).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center) }
            }
        } else if !model.prepared {
            message("Starting the camera...")
        } else if !model.cameraAllowed {
            VStack(spacing: 16) {
                message("OpenCam is not allowed to use the camera")
                SettingsButton(pane: "Privacy_Camera")
            }
        } else if model.cameras.isEmpty {
            VStack(spacing: 10) {
                message("No camera found")
                Text("Plug one in and turn it on. If it has a webcam mode, choose that.").font(.system(size: 14)).foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.9))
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

    var body: some View {
        switch state {
        case .idle: EmptyView()
        case .finishing: Badge("Saving...", color: .white)
        case .recording, .paused:
            HStack(spacing: 10) {
                Circle().fill(state == .recording ? Kit.red : Kit.amber).frame(width: 11, height: 11)
                Text(state == .recording ? "REC" : "PAUSED")
                Text(clockText(base + clock.time)).monospacedDigit()
            }
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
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
