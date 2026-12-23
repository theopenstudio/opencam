import Capture
import Carbon.HIToolbox
import Document
import Editing
import SwiftUI

/// The layout on screen right now, and the changes made during a take.
@MainActor
final class SceneModel: ObservableObject {
    let screen = ScreenCapture()

    @Published var frame = FrameShape(rawValue: UserDefaults.standard.string(forKey: "frame") ?? "") ?? .native {
        didSet {
            UserDefaults.standard.set(frame.rawValue, forKey: "frame")
            boxes = [:]
            changed()
        }
    }
    @Published private(set) var mode = SceneLayout.Mode.camera
    /// How the cards share the picture. nil: what `mode` says.
    @Published private(set) var arrangement: Arrangement?
    @Published private(set) var cards: [Card]?
    /// The Studio: more than one person can share the picture. In the Record room there is only what `mode` says.
    @Published var podcast = false {
        didSet {
            guard podcast != oldValue else { return }
            if podcast { if let kept, time?() == nil { lay(kept) } } else if arrangement != nil {
                kept = scene
                lay(SceneLayout(mode: screenSize == nil || mode == .camera ? .camera : mode))
            } else { kept = nil }
            if podcast { callCame() }
            soundChanged()
            keysChanged()
            onLayout?()
        }
    }
    /// What is shared, as far as macOS says.
    private var pick = ScreenPick()
    /// Its sound is recorded as a guest's voice: by itself for a call, or because the person said so. Only in the Studio.
    @Published private(set) var wantsSound = false
    var recordsSound: Bool { podcast && wantsSound && screenSize != nil }
    /// The Mac's own speakers play, so the mic hears the guest too.
    @Published private(set) var onSpeakers = false
    /// The call was laid out beside you. Once, so it never undoes what the person picks after.
    private var laidCall = false
    /// The Studio's layout, while another room is on.
    private var kept: SceneLayout?
    /// A guest who came by link: their card shows the call. Only in the Studio.
    @Published private(set) var linked: String?
    /// The guest who came by link was laid out beside you. Once a call, so it never undoes what the person picks after.
    private var laidLink = false
    /// Camera 2's picture, when it is on. Only its shape matters.
    @Published private(set) var secondSize: CGSize?
    /// How far the camera's picture is zoomed in, from the middle or from where pan says. 1 is not at all. The recording is never cropped.
    @Published private(set) var zoom = 1.0
    @Published private(set) var panX = 0.0
    @Published private(set) var panY = 0.0
    /// The picked screen. nil: none.
    @Published private(set) var screenSize: CGSize?
    /// The part of it with something in it, as fractions. nil: all of it.
    private(set) var crop: CGRect?
    /// With you over the screen: the screen covers the picture, edges cut off.
    @Published var fill = UserDefaults.standard.bool(forKey: "screenFill") {
        willSet { if newValue != fill, !restoring { willChange?(false) } }
        didSet {
            UserDefaults.standard.set(fill, forKey: "screenFill")
            if !restoring { changed() }
        }
    }
    /// Which end the shared screen is at, in a layout where it can be at either. nil: the layout's own way.
    @Published private(set) var screenSide: ScreenSide?
    private var restoring = false
    private var boxes: [SceneLayout.Mode: SceneLayout.Box] = [:]
    /// The screen file being written.
    private var source: Int?
    /// Every time the screen's file or shape changed in this take. Undo must not lose them.
    private var switches: [(at: Double, source: Int?, crop: CGRect?)] = []
    /// When the size last changed, which starts a new file a moment later.
    private var resized: Double?
    private(set) var file = SceneFile()

    /// Before something changes. true: something is being dragged.
    var willChange: ((Bool) -> Void)?

    struct Saved { let mode: SceneLayout.Mode, boxes: [SceneLayout.Mode: SceneLayout.Box], arrangement: Arrangement?, cards: [Card]?, fill: Bool, screenSide: ScreenSide?, file: SceneFile }
    var saved: Saved { .init(mode: mode, boxes: boxes, arrangement: arrangement, cards: cards, fill: fill, screenSide: screenSide, file: file) }

    /// Back to how it was, as if it never changed.
    func restore(_ old: Saved) {
        guard old.mode == .camera || screenSize != nil else { return }
        mode = old.mode
        arrangement = old.arrangement
        cards = old.cards
        screenSide = old.screenSide
        restoring = true
        if fill != old.fill { fill = old.fill }
        restoring = false
        boxes = old.boxes
        file = old.file
        let last = old.file.changes.last?.at ?? 0
        for s in switches where s.at > last {
            var now = file.scene(at: s.at)
            now.source = s.source
            now.crop = s.crop
            file.add(now, at: s.at)
        }
        onLayout?()
    }

    var onProblem: ((String) -> Void)?
    /// For the preview.
    var onLayout: (() -> Void)?
    /// Where the take is, nil when there is none.
    var time: (() -> Double?)?
    private var wanted: SceneLayout.Mode?
    private var keys: GlobalKeys?
    private var keyCount = 0
    var onPauseKey: (() -> Void)?

    init() {
        screen.onChange = { [weak self] size, crop in MainActor.assumeIsolated { self?.screenChanged(size, crop) } }
        screen.onSource = { [weak self] n, t, crop in MainActor.assumeIsolated { self?.sourceChanged(n, t, crop) } }
        screen.onPicked = { [weak self] pick in MainActor.assumeIsolated { self?.picked(pick) } }
        screen.onProblem = { [weak self] why in MainActor.assumeIsolated { self?.onProblem?(why) } }
    }

    var scene: SceneLayout {
        SceneLayout(mode: mode, box: box, crop: crop, fill: (arrangement != nil || mode == .background) && fill ? true : nil, source: source,
                    zoom: zoom > 1.0001 ? zoom : nil, panX: zoom > 1.0001 && panX != 0 ? panX : nil, panY: zoom > 1.0001 && panY != 0 ? panY : nil,
                    arrangement: arrangement, cards: cards, screenSide: arrangement == nil ? nil : screenSide)
    }
    /// What there is to lay out.
    var sources: [CardSource] {
        var all: [CardSource] = [.me]
        if podcast, secondSize != nil { all.append(.camera2) }
        if podcast, let linked { all.append(.guest(linked)) }
        if screenSize != nil { all.append(.screen(0)) }
        return all
    }
    /// Camera 2 shows in the picture.
    var showsSecond: Bool { secondSize != nil && arrangement != nil && scene.shows(.camera2) }
    func isMode(_ one: SceneLayout.Mode) -> Bool { arrangement == nil && mode == one }

    /// A layout from a menu.
    func use(_ new: SceneLayout) {
        guard new.look != scene.look else { return }
        willChange?(false)
        lay(new)
        changed()
        if arrangement != nil { onArranged?() }
    }

    /// The layout on this key, if it fits who is in the room.
    @discardableResult func quick(_ key: Int) -> Bool {
        guard let one = LayoutChoices.quick(scene, has: sources, frame).first(where: { $0.key == key }) else { return false }
        use(one.choice.scene)
        return true
    }

    /// The finished picture is taller than it is wide.
    var isTall: Bool { picture.map { $0.height > $0.width } ?? (frame == .tall) }
    /// Moves the shared screen to the other end of the layout.
    func put(_ side: ScreenSide) {
        guard let now = scene.screenPlace(tall: isTall), now.side != side else { return }
        willChange?(false)
        screenSide = side
        changed()
    }

    private func lay(_ new: SceneLayout) {
        mode = new.mode
        arrangement = new.arrangement
        cards = new.cards
    }

    /// Faces are found a moment after a layout is picked. Not a change of its own to undo.
    var onArranged: (() -> Void)?
    func knows(_ face: CGRect, in source: CardSource) {
        let new = scene.knowing(face, in: source)
        guard arrangement != nil, new != scene else { return }
        cards = new.cards
        changed()
    }

    /// Camera 2 came, went or changed shape. Its card stays in the layout, so it's back when the camera is.
    func secondChanged(_ size: CGSize?) {
        guard size != secondSize else { return }
        secondSize = size
        onLayout?()
    }

    /// The call's guest came, or the call is over. The first one is laid out beside you, as a call's window is.
    /// When they go, their card stays in the layout and the others take its place, so it's back when they are.
    func linkedChanged(_ id: String?) {
        guard id != linked else { return }
        linked = id
        guard let id else {
            laidLink = false
            return
        }
        if podcast, !laidLink {
            laidLink = true
            // With a screen in the picture they join it. The screen stays.
            lay(scene.shows(.screen(0)) ? scene.showing(.guest(id), has: sources, frame) : scene.arranged(frame == .tall ? .stack : .side, has: sources, main: .guest(id), frame))
            changed()
            onArranged?()
        } else {
            onLayout?()
        }
    }

    /// No second camera is picked any more.
    func secondRemoved() {
        if secondSize != nil { secondSize = nil }
        guard arrangement != nil, cards?.contains(where: { $0.source == .camera2 }) == true else { return }
        lay(scene.hiding(.camera2, has: sources + [.camera2], frame))
        changed()
    }
    /// How big the screen is in its video.
    var recorded: CGSize? { screenSize.map { scene.visible($0).size } }
    /// Where the button to remove the screen goes, in the preview.
    @Published var corner: CGPoint?
    /// Where the whole frame is, in the preview.
    @Published var picture: CGRect?

    /// Also during a take, when it is noted at that moment.
    func setZoom(_ z: Double, panX x: Double? = nil, panY y: Double? = nil) {
        zoom = min(max(z, 1), SceneLayout.mostZoom)
        panX = min(max(x ?? panX, -1), 1)
        panY = min(max(y ?? panY, -1), 1)
        changed()
    }

    func resetSize() {
        guard arrangement == nil, mode != .camera else { return }
        willChange?(false)
        boxes[mode] = nil
        changed()
    }

    var box: SceneLayout.Box { boxes[mode] ?? SceneLayout.box(for: mode, frame) }

    func move(_ new: SceneLayout.Box) {
        guard arrangement == nil, mode != .camera else { return }
        willChange?(true)
        boxes[mode] = new
        changed()
    }

    func set(_ new: SceneLayout.Mode) {
        if new != .camera, screenSize == nil {
            wanted = new
            screen.choose()
            return
        }
        guard !isMode(new) else { return }
        willChange?(false)
        lay(SceneLayout(mode: new))
        changed()
    }

    func chooseScreen() {
        wanted = arrangement != nil ? nil : mode == .camera ? .overlay : mode
        screen.choose()
    }

    private func picked(_ new: ScreenPick) {
        pick = new
        laidCall = false
        wantsSound = new.isCall
        soundChanged()
    }

    func toggleSound() {
        wantsSound.toggle()
        soundChanged()
    }

    private func soundChanged() {
        screen.sound = podcast && wantsSound
        if screen.sound { speakersChanged() }
    }

    /// Asked while it matters: headphones can come and go.
    func speakersChanged() {
        let now = Speakers.builtIn
        if now != onSpeakers { onSpeakers = now }
    }

    /// You and your guest share the picture.
    private func callCame() {
        guard podcast, pick.isCall, screenSize != nil, !laidCall else { return }
        laidCall = true
        lay(scene.arranged(frame == .tall ? .stack : .side, has: sources, main: .screen(0), frame))
        onArranged?()
    }

    private func screenChanged(_ size: CGSize?, _ new: CGRect?) {
        if size != screenSize { resized = time?() }
        if size == nil, arrangement != nil { lay(scene.hiding(.screen(0), has: sources, frame)) }
        crop = new
        let first = screenSize == nil
        screenSize = size
        if let t = time?() { switches.append((t, source, new)) }
        if size == nil {
            if arrangement == nil { mode = .camera }
            keysChanged()
            pick = ScreenPick()
            laidCall = false
            wantsSound = false
            soundChanged()
        } else {
            if let wanted { lay(SceneLayout(mode: wanted)) } else if first, arrangement != nil { lay(scene.showing(.screen(0), has: sources, frame)) }
            wanted = nil
            callCame()
            keysChanged()
        }
        changed()
    }

    /// So they work while you are in the app you are showing. The Studio has more layouts, each on its own number.
    private func keysChanged() {
        guard screenSize != nil else { return keys = nil }
        var codes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3]
        if podcast { codes += [kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8] }
        let layouts = codes.count
        guard keyCount != layouts || keys == nil else { return }
        keyCount = layouts
        // The old ones are let go first: a key can be taken only once.
        keys = nil
        keys = GlobalKeys(codes + [kVK_Space]) { [weak self] i in
            guard let self else { return }
            if i == layouts { self.onPauseKey?() } else if i < 3 { self.set(SceneLayout.Mode.allCases[i]) } else { self.quick(i + 1) }
        }
    }

    private func sourceChanged(_ n: Int, _ t: Double, _ new: CGRect?) {
        source = n
        if screenSize != nil { crop = new }
        // What was noted since the size changed was about this file already.
        let from = resized.map { t - $0 < 0.5 ? min($0, t) : t } ?? t
        resized = nil
        for i in switches.indices where switches[i].at >= from { switches[i].source = n }
        switches.append((from, n, new))
        switches.sort { $0.at < $1.at }
        file.use(n, crop: new, from: from)
        onLayout?()
    }

    private func changed() {
        if let t = time?() { file.add(scene, at: t) }
        onLayout?()
    }

    func begin() {
        source = nil
        switches = []
        resized = nil
        file = SceneFile(frame: frame)
        file.add(scene, at: 0)
    }
}

/// On the shared screen, in the preview.
struct RemoveScreenButton: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        if let at = scene.corner {
            Button { scene.screen.stop() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 22)).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7))
            }
            .buttonStyle(.plain).focusable(false)
            .accessibilityLabel("Remove screen")
            .howTo("Remove screen")
            .position(at)
        }
    }
}

/// Control, Option and a key, in any app.
final class GlobalKeys {
    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    private let action: @MainActor (Int) -> Void

    init(_ codes: [Int], action: @escaping @MainActor (Int) -> Void) {
        self.action = action
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let keys = Unmanaged<GlobalKeys>.fromOpaque(me!).takeUnretainedValue()
            MainActor.assumeIsolated { keys.action(Int(id.id)) }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (i, code) in codes.enumerated() {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x46544331, id: UInt32(i)),
                                GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }

    deinit {
        for ref in refs { if let ref { UnregisterEventHotKey(ref) } }
        if let handler { RemoveEventHandler(handler) }
    }
}

/// Frame, screen and layout, above the picture.
struct SceneBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel

    var body: some View {
        Flow(spacing: 8) {
            PillMenu {
                Picker("Frame", selection: $scene.frame) { ForEach(FrameShape.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.inline).labelsHidden()
            } face: {
                Image(systemName: "aspectratio")
                Text(scene.frame.label)
            }
            .fixedSize()
            .disabled(model.state != .idle)
            .howTo("Frame", model.held)
            if scene.podcast { studio } else { screen }
        }
        .focusable(false)
        .tourStop(.screen)
    }

    /// The Studio's: the screen's menu, a layout in one click, the rest of them, and the panel beside the picture.
    @ViewBuilder private var studio: some View {
        if scene.screenSize != nil { ScreenMenu(scene: scene) }
        if scene.sources.count > 1 {
            PillMenu { LiveLayoutItems(scene: scene) } face: {
                Image(systemName: "rectangle.split.2x1")
                Text(scene.scene.label)
            }
            .fixedSize().howTo("Side by side")
        }
        PeoplePill(call: model.call)
        if scene.sources.count > 1 { LayoutStrip(scene: scene) }
    }

    @ViewBuilder private var screen: some View {
        Button { scene.chooseScreen() } label: { Label(scene.screenSize != nil ? "Change screen..." : "Add screen...", systemImage: "display") }
            .buttonStyle(.pill).howTo("Add screen")
        if scene.screenSize != nil {
            Button("Remove screen") { scene.screen.stop() }.buttonStyle(.pill).howTo("Remove screen")
            layout("Just me", "1", .camera)
            layout("Screen over me", "2", .overlay)
            layout("Me over screen", "3", .background)
        }
        if scene.screenSize != nil {
            if LayoutChoices.canFill(scene.scene) { Button("Fill") { scene.fill.toggle() }.buttonStyle(.pill(on: scene.fill)).howTo("Fill") }
        }
        if let size = scene.recorded {
            Text("Screen \(Int(size.width))x\(Int(size.height))").font(.system(size: 12, design: .monospaced)).foregroundStyle(.quiet)
                .fixedSize().howTo("Add screen", "The size your screen is recorded at.")
        }
    }

    private func layout(_ title: String, _ key: String, _ mode: SceneLayout.Mode) -> some View {
        Button { scene.set(mode) } label: {
            HStack(spacing: 6) { Text(title); KeyCap(key) }
        }
        .buttonStyle(.pill(on: scene.isMode(mode)))
        .howTo(title)
    }
}
