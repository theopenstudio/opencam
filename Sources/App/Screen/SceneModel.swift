import Capture
import Carbon.HIToolbox
import CoreMedia
import Document
import Editing
import Render
import SwiftUI

/// The layout on screen right now, and the changes made during a take.
@MainActor
final class SceneModel: ObservableObject {
    let screen = ScreenCapture()
    /// The monitors recorded at the same time as `screen`, one capture each, by their number from 1. A number is never used twice in a take.
    private(set) var monitors: [Int: ScreenCapture] = [:]
    /// The size of each that has a picture.
    @Published private(set) var monitorSizes: [Int: CGSize] = [:]
    /// Stopped in the middle of a take. Their files are closed with it, so each is as long as the take, like the first one's.
    private var stopped: [Int: ScreenCapture] = [:]
    private var nextMonitor = 1
    /// The most screens Add screen gives a take: with more, none of them could be read.
    static let most = 4
    /// The numbers of those Add screen made. Presenter mode makes and takes away its own, and leaves these.
    private var added: Set<Int> = []
    /// Asks which screen, window or app a capture takes. Tests answer themselves.
    var ask: (ScreenCapture) -> Void = { $0.choose() }
    /// The take they write beside, and its clock. nil: none.
    private var taking: (movie: URL, time: () -> CMTime?)?
    /// Which file of each is being written, when they changed, and when their sizes did.
    private var monitorFiles: [Int: Int] = [:]
    private var monitorSwitches: [(at: Double, number: Int, file: Int)] = []
    private var monitorResized: [Int: Double] = [:]
    /// The desk or the board the second camera films, and how it is looked at. Its number is one of `monitors`. nil: none. See SceneModel+Film.
    @Published var filmed: FilmedScreen?
    /// How big its picture is as filmed.
    var filmRaw: CGSize?
    let filmView = FilmedPreview()
    /// Its picture stopped: the layout before that, and the one since. It comes back to the first.
    var away: (was: SceneLayout, left: SceneLayout)?
    @Published var search = BoardSearch.off
    /// Its corners are open to be dragged.
    @Published var straightening = false
    var searching: Task<Void, Never>?
    static var searches = 15, searchPause = 0.8
    /// The X on it, with no take running: its camera goes off.
    var onFilmOff: (() -> Void)?
    /// The screen the mouse is on, for when the main one goes away.
    var preferred: (() -> CardSource?)?

    @Published var frame = FrameShape(rawValue: UserDefaults.standard.string(forKey: "frame") ?? "") ?? .native {
        didSet {
            UserDefaults.standard.set(frame.rawValue, forKey: "frame")
            boxes = [:]
            stack = .init()
            // A layout that doesn't look right in a vertical frame isn't offered there: the screen goes above you.
            if arrangement != nil, !choices.contains(where: \.on), sources == [.me, .screen(0)] { lay(SceneLayout(mode: .overlay)) }
            changed()
        }
    }
    @Published private(set) var mode = SceneLayout.Mode.camera
    /// How the two share the picture. nil: what `mode` says.
    @Published private(set) var arrangement: Arrangement?
    @Published private(set) var cards: [Card]?
    /// The Studio: a guest or camera 2 can be in the picture too, and what is shared can be heard. The layouts are the same ones in every room: they only follow `sources`.
    @Published var podcast = false {
        didSet {
            guard podcast != oldValue else { return }
            follow()
            if podcast { if let kept, time?() == nil { lay(kept) } } else if arrangement != nil, cards?.contains(where: { $0.source != .me && !$0.source.isScreen }) == true || !choices.contains(where: \.on) {
                // One that Record has too stays. With the others in it, or not in Record's row, it waits for the Studio.
                kept = scene
                lay(SceneLayout(mode: !hasScreen || mode == .camera ? .camera : mode))
            } else { kept = nil }
            if podcast { callCame() }
            soundChanged()
            onLayout?()
        }
    }
    /// What is shared, as far as macOS says.
    private(set) var pick = ScreenPick()
    /// What was said about a picked app that is on the hidden list, once.
    private var toldHidden: String?
    /// Its sound is recorded as a guest's voice: by itself for a call, or because the person said so. Only in the Studio.
    @Published private(set) var wantsSound = false
    var recordsSound: Bool { podcast && wantsSound && screenSize != nil }
    /// The Mac's own speakers play, so the mic hears the guest too.
    @Published private(set) var onSpeakers = false
    /// The call was laid out beside you. Once, so it never undoes what the person picks after.
    private var laidCall = false
    /// The Studio's layout, while another room is on.
    private var kept: SceneLayout?
    /// The guests who came by link and have a card, in the order they came: the cards show the call. Only in the Studio.
    @Published private(set) var linked: [String] = []
    /// The first guest who came by link was laid out beside you. Once a call, so it never undoes what the person picks after.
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
    /// Space between the tiles, where a layout can have it.
    @Published var gaps = UserDefaults.standard.object(forKey: "tileGaps") as? Bool ?? true {
        willSet { if newValue != gaps, !restoring { willChange?(false) } }
        didSet {
            UserDefaults.standard.set(gaps, forKey: "tileGaps")
            if !restoring { changed() }
        }
    }
    /// How the faces that float over a screen are cut. The same for everybody.
    @Published var faces = UserDefaults.standard.string(forKey: "faceShape").flatMap(FaceShape.init) ?? .circle {
        willSet { if newValue != faces, !restoring { willChange?(false) } }
        didSet {
            UserDefaults.standard.set(faces.rawValue, forKey: "faceShape")
            guard !restoring else { return }
            // What was put by hand keeps its height and middle.
            var was = scene
            was.faces = oldValue == .circle ? nil : oldValue
            cards = was.shaped(faces).cards
            changed()
        }
    }
    /// The picture behind the tiles in the Studio.
    struct Ground: Equatable {
        /// Which one it is, in the Studio's list, and where that is.
        let id: String, url: URL
        /// Its copy in the take's project. nil: there is no take yet.
        var file: String?
    }
    @Published private(set) var ground: Ground? { didSet { if ground?.id != oldValue?.id { onGround?(ground?.id) } } }
    var onGround: ((String?) -> Void)?
    /// The one to show live. Record never has it.
    var liveGround: URL? { podcast ? ground?.url : nil }
    /// Something behind the tiles can be seen, as it is laid out now.
    var showsBehind: Bool {
        let there = sources, camera = CGSize(width: 16, height: 9), size = picture?.size ?? frame.size(camera: camera)
        return scene.showsBehind(in: size) { !there.contains($0) ? nil : $0.isScreen ? self.size(of: $0) : $0 == .camera2 ? secondSize : camera }
    }

    /// Picked by the person. It needs room around the tiles, so Margins goes on. One step to undo.
    func use(ground new: Ground?) {
        guard new != ground || new != nil && !gaps else { return }
        willChange?(false)
        restoring = true
        if new != nil, !gaps { gaps = true }
        restoring = false
        ground = new
        changed()
    }

    /// The same one, or the one from the last time, as a take starts: nothing to undo.
    func start(ground new: Ground?) {
        ground = new
        onLayout?()
    }
    /// A take went to the Studio while it ran: the picture behind the tiles is part of it from here.
    func keep(ground new: Ground) {
        ground = new
        changed()
    }
    /// Which end the shared screen is at, in a layout where it can be at either. nil: the layout's own way.
    @Published private(set) var screenSide: ScreenSide?
    private var restoring = false
    private var boxes: [SceneLayout.Mode: SceneLayout.Box] = [:]
    private var stack = SceneLayout.Stack()
    /// The screen file being written.
    private var source: Int?
    /// Every time the screen's file or shape changed in this take. Undo must not lose them.
    private var switches: [(at: Double, source: Int?, crop: CGRect?)] = []
    /// When the size last changed, which starts a new file a moment later.
    private var resized: Double?
    private(set) var file = SceneFile()
    private let pointerHistory = PointerHistory()

    var recordedFile: SceneFile {
        var out = file
        if !pointerHistory.changes.isEmpty { out.pointerHistory = pointerHistory.changes }
        return out
    }
    /// Presenter mode is on. Noted on every change of the take from then.
    var keepsPresenterLayout: () -> Bool = { false }
    var presenting = false { didSet { if presenting != oldValue { onMoved?() } } }

    /// Presenter mode, a screen or a person changed the layout, not the person's own hand: there is no step to undo for it.
    var onMoved: (() -> Void)?
    /// Before something changes. true: something is being dragged.
    var willChange: ((Bool) -> Void)?

    struct Saved { let mode: SceneLayout.Mode, boxes: [SceneLayout.Mode: SceneLayout.Box], stack: SceneLayout.Stack, arrangement: Arrangement?, cards: [Card]?, fill: Bool, gaps: Bool, faces: FaceShape, ground: Ground?, screenSide: ScreenSide?, file: SceneFile; var filmed: FilmedScreen? = nil; var splitShare: Double? = nil; var beforeFocus: SceneLayout? = nil }
    var saved: Saved { .init(mode: mode, boxes: boxes, stack: stack, arrangement: arrangement, cards: cards, fill: fill, gaps: gaps, faces: faces, ground: ground, screenSide: screenSide, file: file, filmed: filmed, splitShare: splitShare, beforeFocus: beforeFocus) }

    /// Back to how it was, as if it never changed.
    func restore(_ old: Saved) {
        guard old.mode == .camera || hasScreen else { return }
        mode = old.mode
        splitShare = old.splitShare
        beforeFocus = old.beforeFocus
        arrangement = old.arrangement
        cards = old.cards
        screenSide = old.screenSide
        restoring = true
        if fill != old.fill { fill = old.fill }
        if gaps != old.gaps { gaps = old.gaps }
        if faces != old.faces { faces = old.faces }
        restoring = false
        ground = old.ground
        boxes = old.boxes
        stack = old.stack
        file = old.file
        let last = old.file.changes.last?.at ?? 0
        for s in switches where s.at > last {
            var now = file.scene(at: s.at)
            now.source = s.source
            now.crop = s.crop
            file.add(now, at: s.at)
        }
        for s in monitorSwitches where s.at > last { file.use(s.file, crop: nil, of: s.number, from: s.at) }
        // It can have come since, or be another one.
        if let now = filmed, let one = old.filmed, one.screen == now.screen, one.kind == now.kind { look(one, step: false) }
        noteFilm()
        onLayout?()
    }

    var onProblem: ((String) -> Void)?
    /// What was said is over.
    var onFine: ((String) -> Void)?
    /// What is shared changed, or its shape did.
    var onShared: (() -> Void)?
    /// For the preview.
    var onLayout: (() -> Void)?
    /// Where the take is, nil when there is none.
    var time: (() -> Double?)?
    /// The layout for a screen that is being picked.
    private var wanted: SceneLayout?
    private var keys: GlobalKeys?
    /// Tests have none: they would answer in every app on the Mac.
    var makesKeys = true
    var onPauseKey: (() -> Void)?

    init() {
        screen.onChange = { [weak self] size, crop in MainActor.assumeIsolated { self?.screenChanged(size, crop) } }
        screen.onSource = { [weak self] n, t, crop in MainActor.assumeIsolated { self?.sourceChanged(n, t, crop) } }
        screen.onPicked = { [weak self] pick in MainActor.assumeIsolated { self?.picked(pick) } }
        screen.onProblem = { [weak self] why in MainActor.assumeIsolated { self?.onProblem?(why) } }
        hides(screen)
    }

    @Published private var splitShare: Double?
    var monitorSplit: Double { splitShare ?? 0.5 }
    @Published var previewSourceTiles: [LiveSourceTile] = []
    @Published private var beforeFocus: SceneLayout?
    var focusedSource: CardSource? {
        guard beforeFocus != nil, scene.shownCards.count == 1, let one = scene.shownCards.first, sources.contains(one) else { return nil }
        return one
    }

    func focus(_ source: CardSource) {
        guard sources.contains(source), sources.count > 1, focusedSource != source else { return }
        let prior = beforeFocus ?? scene
        let target = scene.arranged(.solo, has: sources, main: source, frame)
        beforeFocus = prior
        use(target)
    }

    func showAllSources() {
        let saved = beforeFocus
        beforeFocus = nil
        if let saved, Set(saved.shownCards) == Set(sources) {
            use(saved)
        } else {
            let screens = sources.filter(\.isScreen).count
            use(scene.arranged(screens > 1 ? .monitors : frame == .tall ? .stack : sources.count > 2 ? .speaker : .side, has: sources, main: scene.mainScreen, frame))
        }
    }

    func resizeMonitors(_ fraction: Double) {
        guard arrangement == .monitors, scene.shownCards.filter(\.isScreen).count == 2 else { return }
        let value = SceneLayout.boundedSplit(fraction)
        guard value != splitShare else { return }
        willChange?(true)
        splitShare = value
        changed()
    }

    var scene: SceneLayout {
        var result = SceneLayout(mode: mode, box: box, crop: crop, fill: (arrangement != nil || mode == .background) && fill ? true : nil, source: source, files: fileNumbers,
                    zoom: zoom > 1.0001 ? zoom : nil, panX: zoom > 1.0001 && panX != 0 ? panX : nil, panY: zoom > 1.0001 && panY != 0 ? panY : nil,
                    stack: stacked ? stack : nil, arrangement: arrangement, cards: cards, screenSide: arrangement == nil ? nil : screenSide, gaps: arrangement == nil ? nil : gaps, faces: arrangement == nil || faces == .circle ? nil : faces, behind: podcast ? ground?.file : nil)
        if arrangement == .monitors { result.monitorSplit = splitShare }
        return result
    }
    var stacked: Bool { frame == .tall && arrangement == nil && mode != .camera }
    func isMode(_ one: SceneLayout.Mode) -> Bool { arrangement == nil && mode == one }
    /// Who else the room has: camera 2 and guests. The room says so, and the layouts follow.
    @Published private(set) var others: [CardSource] = []
    /// What there is to lay out: you, the others in the room, and the screen.
    var sources: [CardSource] { [.me] + others + (screenSize == nil ? [] : [.screen(0)]) + monitorSizes.keys.sorted().map { .screen($0) } }
    /// A screen, window or monitor is in the take.
    var hasScreen: Bool { screenSize != nil || !monitorSizes.isEmpty }
    /// The picture of a screen.
    func size(of source: CardSource) -> CGSize? {
        guard case let .screen(n) = source else { return nil }
        return n == 0 ? screenSize : monitorSizes[n]
    }
    /// The one the layout is about, and its picture.
    private var main: (source: CardSource, size: CGSize)? {
        for source in [scene.mainScreen].compactMap({ $0 }) + sources where source.isScreen {
            if let size = size(of: source) { return (source, size) }
        }
        return nil
    }
    var mainSize: CGSize? { main?.size }
    /// What records a screen, once it has a picture.
    func capture(of source: CardSource) -> ScreenCapture? {
        guard case let .screen(n) = source, size(of: source) != nil else { return nil }
        return n == 0 ? screen : monitors[n]
    }
    private var fileNumbers: [Int]? {
        guard let last = monitorFiles.filter({ $0.value != 0 }).keys.max() else { return nil }
        return (1...last).map { monitorFiles[$0] ?? 0 }
    }
    var soloAngle = false { didSet { if oldValue != soloAngle { follow() } } }
    private func follow() {
        let camera: [CardSource] = (podcast || soloAngle) && secondSize != nil ? [.camera2] : []
        let now: [CardSource] = camera + (podcast ? linked.map { .guest($0) } : [])
        if now != others { others = now }
    }
    /// Camera 2 shows in the picture.
    var showsSecond: Bool { secondSize != nil && arrangement != nil && scene.shows(.camera2) }

    // MARK: Layouts

    /// What the row of pictures shows, in its order, which is also the number keys'. Empty with only you.
    var choices: [LayoutChoice] { LayoutChoices.row(rowScene, has: sources, frame, names: names) }
    /// The layout now, and the side the screen would go to in the next one.
    var rowScene: SceneLayout {
        var now = scene
        (now.screenSide, now.gaps, now.faces) = (screenSide, gaps, faces == .circle ? nil : faces)
        return now
    }

    /// A layout from the row or a menu.
    func use(_ new: SceneLayout) {
        guard new.look != scene.look else { return }
        willChange?(false)
        lay(new)
        changed()
        if arrangement != nil { onArranged?() }
        // Its main screen may be another one, which the guests see.
        onShared?()
    }

    /// A layout nobody picked, so there is nothing to undo: the mouse went to another monitor.
    func arrange(_ new: SceneLayout) {
        guard new.mode != mode || new.arrangement != arrangement || new.cards != cards else { return }
        onMoved?()
        lay(new)
        changed()
        if arrangement != nil { onArranged?() }
        onShared?()
    }

    /// The layout on this number. False: there is none.
    @discardableResult func quick(_ key: Int) -> Bool {
        let all = choices
        guard all.indices.contains(key - 1) else { return false }
        use(all[key - 1].scene)
        return true
    }

    /// The finished picture is taller than it is wide.
    var isTall: Bool { picture.map { $0.height > $0.width } ?? (frame == .tall) }
    var canSwap: Bool { scene.screenPlace(tall: isTall) != nil }
    /// The screen goes to the other end of the layout, and you to where it was.
    func swapSides() {
        guard let new = scene.swapped(tall: isTall) else { return }
        willChange?(false)
        screenSide = new.screenSide
        changed()
    }

    private func lay(_ new: SceneLayout) {
        beforeFocus = nil
        splitShare = new.monitorSplit
        mode = new.mode
        arrangement = new.arrangement
        // Faces are the shape picked here, also in a layout from before it was picked.
        cards = new.floats ? new.shaped(faces).cards : new.cards
    }

    /// Faces are found a moment after a layout is picked. Not a change of its own to undo.
    var onArranged: (() -> Void)?
    func knows(_ face: CGRect, in source: CardSource) {
        let new = scene.knowing(face, in: source)
        guard arrangement != nil, new != scene else { return }
        cards = new.cards
        // Found right after the switch: it counts from the switch, so the finished picture doesn't jump.
        if let t = time?(), let last = file.changes.last, last.scene.look == new.look, t - last.at < 1 { file.changes[file.changes.count - 1].scene = scene }
        changed()
    }

    /// Camera 2 came, went or changed shape. Its card stays in the layout, so it's back when the camera is.
    func secondChanged(_ size: CGSize?) {
        guard size != secondSize else { return }
        secondSize = size
        follow()
        onLayout?()
    }

    /// Who has a card from the call changed. The first one is laid out beside you, as a call's window is, and each next one joins
    /// what is there. Close empty places when guests leave, keeping any active screen.
    func linkedChanged(_ ids: [String]) {
        guard ids != linked else { return }
        let had = linked
        var remaining = scene
        if podcast {
            for id in had where !ids.contains(id) {
                remaining = remaining.hiding(.guest(id), has: sources, frame)
            }
        }
        linked = ids
        follow()
        guard let first = ids.first else {
            laidLink = false
            if remaining != scene {
                lay(remaining)
                changed()
                onArranged?()
            } else { onLayout?() }
            return
        }
        guard podcast else { onLayout?(); return }
        var new = remaining, coming = ids.filter { !had.contains($0) }
        if !laidLink {
            laidLink = true
            // With a screen in the picture they join it. The screen stays, whichever monitor it is.
            new = new.shownCards.contains { $0.isScreen && sources.contains($0) } ? new.showing(.guest(first), has: sources, frame)
                : new.arranged(frame == .tall ? .stack : .side, has: sources, main: .guest(first), frame)
            coming = ids.filter { $0 != first }
        }
        // Whoever has a card already is as you left it.
        for id in coming where new.cards?.contains(where: { $0.source == .guest(id) }) != true { new = new.showing(.guest(id), has: sources, frame) }
        guard new != scene else { onLayout?(); return }
        lay(new)
        changed()
        onArranged?()
    }

    /// No second camera is picked any more.
    func secondRemoved() {
        if secondSize != nil { secondSize = nil }
        follow()
        guard arrangement != nil, cards?.contains(where: { $0.source == .camera2 }) == true else { return }
        lay(scene.hiding(.camera2, has: sources + [.camera2], frame))
        changed()
    }
    /// How big the screen is in its video.
    var recorded: CGSize? { main.map { scene.visible($0.size, of: $0.source).size } }
    /// Where each screen's button to remove it goes, in the preview.
    @Published var corners: [CardSource: CGPoint] = [:]
    /// Where the whole frame is, in the preview.
    @Published var picture: CGRect?
    /// Where each person is in the preview who can be moved, hidden or made a little ball there. See PeopleOnPicture.
    @Published var spots: [PeopleSpots.Spot] = []
    /// Whose buttons show: the one under the mouse.
    @Published var hovered: CardSource?
    /// How big everybody's picture is. The preview knows.
    var pictureSize: ((CardSource) -> CGSize?)?
    /// How it was before somebody was hidden, who was since, and what that looks like, so bringing them back puts everything where it was.
    var beforeHiding: (was: SceneLayout, hidden: [CardSource], now: SceneLayout.Look)?
    /// Where each little ball was last.
    var lastBalls: [CardSource: SceneLayout.Box] = [:]

    /// A change to who shows and how, as one step to undo.
    func step(_ new: SceneLayout) {
        guard new != scene else { return }
        willChange?(false)
        lay(new)
        changed()
        if arrangement != nil { onArranged?() }
    }

    /// Also during a take, when it is noted at that moment.
    func setZoom(_ z: Double, panX x: Double? = nil, panY y: Double? = nil) {
        zoom = min(max(z, 1), SceneLayout.mostZoom)
        panX = min(max(x ?? panX, -1), 1)
        panY = min(max(y ?? panY, -1), 1)
        if x != nil { stack.cameraPan.x = panX }
        if y != nil { stack.cameraPan.y = panY }
        changed()
    }

    func resetSize() {
        guard arrangement == nil, mode != .camera else { return }
        willChange?(false)
        boxes[mode] = nil
        stack = .init()
        changed()
    }

    func resizeStack(_ height: Double) {
        guard stacked else { return }
        let height = min(max(height, SceneLayout.Stack.heightRange.lowerBound), SceneLayout.Stack.heightRange.upperBound)
        guard stack.height != height else { return }
        willChange?(true)
        stack.height = height
        changed()
    }

    func reframeStack(screen: Bool, pan: CGPoint) {
        guard stacked, (screen ? stack.screenPan : stack.cameraPan) != pan else { return }
        willChange?(true)
        if screen { stack.screenPan = pan } else { stack.cameraPan = pan }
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
            wanted = SceneLayout(mode: new)
            ask(screen)
            return
        }
        guard !isMode(new) else { return }
        willChange?(false)
        lay(SceneLayout(mode: new))
        changed()
    }

    func chooseScreen() {
        // With someone else in the picture, a new screen joins what is there.
        wanted = arrangement != nil ? others.isEmpty ? scene : nil : SceneLayout(mode: mode == .camera ? .overlay : mode)
        ask(screen)
    }

    private var shareOrder: [CardSource] = []

    var outgoingScreen: CardSource? {
        if let focusedSource { return shared.contains(focusedSource) ? focusedSource : nil }
        return shareOrder.last { shared.contains($0) && scene.shows($0) }
            ?? shared.last { scene.shows($0) }
    }

    private func noteShare(_ source: CardSource) {
        shareOrder.removeAll { $0 == source || !shared.contains($0) }
        shareOrder.append(source)
    }

    /// The screens in the take, counted. A desk or a board isn't one.
    var screenCount: Int { shared.count }

    /// Add screen: one more screen, window or app beside what is there, with a capture and a file of its own. Before a take and during one.
    var displayPicker: SnippetPanel?
    var desktopWindowPicker: [SnippetPanel] = []
    var addingDisplays = false

    func addScreen() { addScreen(using: ask) }

    func addScreen(using pick: (ScreenCapture) -> Void) {
        dropUnpicked()
        guard hasScreen else {
            wanted = arrangement != nil ? others.isEmpty ? scene : nil : SceneLayout(mode: mode == .camera ? .overlay : mode)
            return pick(screen)
        }
        guard screenCount < Self.most else {
            onProblem?("\(Self.most) screens is the most a take can have. Remove one to add another.")
            return
        }
        // The first one's place is free again.
        guard screenSize != nil else {
            // Next to a desk that shows it joins it. Next to only you it is as the first screen always was.
            wanted = arrangement == nil ? SceneLayout(mode: .overlay) : nil
            return pick(screen)
        }
        let n = nextMonitor, capture = monitor(n)
        added.insert(n)
        capture.onCancel = { [weak self] in MainActor.assumeIsolated { self?.dropUnpicked() } }
        capture.onProblem = { [weak self] why in
            MainActor.assumeIsolated {
                guard let self else { return }
                let there = self.monitorSizes[n] != nil
                self.onProblem?(there ? "\(self.screenName(.screen(n))): \(why) The rest is recorded as before." : "\(why) The screen was not added.")
                if !there { self.dropUnpicked() }
            }
        }
        pick(capture)
    }

    /// One that was asked for and never picked goes, and its number is free again.
    private func dropUnpicked() {
        for n in added.sorted(by: >) where monitors[n] != nil && monitorSizes[n] == nil && monitors[n]?.isSharing != true {
            let capture = monitors[n]!
            capture.onChange = nil
            capture.stop()
            // It never had a picture, so it has no file.
            capture.finish(at: 0) { _, _ in }
            monitors[n] = nil
            added.remove(n)
            if n == nextMonitor - 1 { nextMonitor = n }
        }
    }

    /// Takes one screen out of the take. The others go on.
    func remove(_ source: CardSource) {
        guard case let .screen(n) = source else { return }
        if source == filmed?.source {
            // During a take it goes on being recorded, so it can be shown again, or later in the editor.
            if time?() == nil { onFilmOff?() } else { use(scene.hiding(source, has: sources, frame)) }
            return
        }
        if n == 0 { screen.stop() } else { removeMonitor(n) }
    }

    /// One Add screen made has its first picture: all the screens side by side, your face on the main one.
    private func joined() {
        guard sources.filter(\.isScreen).count > 1 else { return }
        let me = scene.shows(.me)
        var new = scene.arranged(arrangement == .staggered ? .staggered : .monitors, has: sources, main: scene.mainScreen, frame)
        if !me { new = new.hiding(.me, has: sources, frame) }
        onMoved?()
        lay(new)
        changed()
        onArranged?()
    }

    /// The next screen that comes is laid out like this. nil: none is coming after all.
    func expect(_ new: SceneLayout?) { wanted = new }

    /// Puts one card where it was dragged to outside the window. One drag is one step to undo.
    /// `step`: false where it goes along with a change that is already a step of its own. `front`: over whatever it is dragged across.
    func place(_ source: CardSource, at box: SceneLayout.Box, step: Bool = true, front: Bool = false) {
        guard arrangement != nil, scene.shows(source), scene.card(source)?.box != box else { return }
        if step { willChange?(true) }
        let now = scene
        let lifts = front && now.shownCards.contains { $0 != source && (now.card($0)?.level ?? 0) >= (now.card(source)?.level ?? 0) }
        cards = (lifts ? now.putting(source, front: true) : now).with(source) { $0.box = box }.cards
        changed()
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
        let had = sources, others = monitorSizes.isEmpty
        // The others stay as they are. With only you left, it is just you.
        if size == nil, others { lay(arrangement != nil && !self.others.isEmpty ? scene.hiding(.screen(0), has: sources, frame) : SceneLayout()) }
        crop = new
        let first = screenSize == nil
        if first != (size == nil) { onMoved?() }
        screenSize = size
        let note = size == nil || screen.monitorID != nil ? nil : HiddenFromScreen.shared.note(picked: pick.app)
        if note != toldHidden {
            toldHidden = note
            if let note { onProblem?(note) }
        }
        if let t = time?() { switches.append((t, source, new)) }
        if size == nil {
            // With other monitors still in the take, only this one's card goes.
            if others { soundAndKeysOff() } else if !first { gone(.screen(0), had: had) }
        } else {
            if first { noteShare(.screen(0)) }
            if !keepsPresenterLayout(), focusedSource == nil {
                if let wanted { lay(wanted) } else if first, arrangement != nil { lay(scene.showing(.screen(0), has: sources, frame)) }
            }
            wanted = nil
            callCame()
            keysOn()
        }
        changed()
        onShared?()
    }

    /// So they work while you are in the app you are showing, or at the board.
    private func keysOn() {
        guard keys == nil, makesKeys else { return }
        let numbers = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        keys = GlobalKeys(numbers + [kVK_Space]) { [weak self] i in
            guard let self else { return }
            if i < numbers.count { self.quick(i + 1) } else { self.onPauseKey?() }
        }
    }

    private func soundAndKeysOff() {
        keys = nil
        pick = ScreenPick()
        laidCall = false
        wantsSound = false
        soundChanged()
    }

    // MARK: What a camera films. The rest is in SceneModel+Film.

    /// A capture for it, on a number of its own.
    func newFilm() -> (Int, ScreenCapture) { let n = nextMonitor; return (n, monitor(n)) }
    func capture(number n: Int) -> ScreenCapture? { monitors[n] }
    func note(_ one: FilmedScreen) { file.set(one) }

    func filmCame(_ n: Int, _ size: CGSize, raw: CGSize) {
        if let filmRaw, filmRaw != raw { monitorResized[n] = time?() }
        filmRaw = raw
        let first = monitorSizes[n] == nil
        guard monitorSizes[n] != size else { return }
        monitorSizes[n] = size
        if first { keysOn() }
        onLayout?()
        onShared?()
    }

    /// Its picture stopped. Its file and its number stay, for when it is back.
    func filmLeft(_ n: Int) {
        let had = sources
        monitorSizes[n] = nil
        if hasScreen { gone(.screen(n), had: had) } else { noScreenLeft() }
        changed()
    }

    // MARK: More monitors

    /// Another monitor, recorded beside `screen` in a file of its own. `share` gets its capture going. Returns its number.
    func addMonitor(_ share: (ScreenCapture) async throws -> Void) async throws -> Int {
        let n = nextMonitor, capture = monitor(n)
        do { try await share(capture) } catch {
            removeMonitor(n)
            throw error
        }
        return n
    }

    /// A capture beside `screen`, on its number, written with the take when one runs.
    private func monitor(_ n: Int) -> ScreenCapture {
        let capture = ScreenCapture()
        nextMonitor = n + 1
        capture.onChange = { [weak self, weak capture] size, _ in MainActor.assumeIsolated { self?.monitorChanged(n, capture, size) } }
        capture.onSource = { [weak self] file, t, _ in MainActor.assumeIsolated { self?.monitorSource(n, file, t) } }
        // Whatever goes wrong with one, the camera and the other monitors are left alone.
        capture.onProblem = { [weak self] why in MainActor.assumeIsolated { self?.onProblem?("Monitor \(n + 1): \(why) The rest is recorded as before.") } }
        hides(capture)
        capture.hidesOwnApp = screen.hidesOwnApp
        monitors[n] = capture
        record(n, capture)
        return capture
    }

    private func record(_ n: Int, _ capture: ScreenCapture) {
        guard let taking else { return }
        capture.begin({ SceneFile.monitorURL(for: taking.movie, n, $0) }, time: taking.time)
    }

    private func monitorChanged(_ n: Int, _ capture: ScreenCapture?, _ size: CGSize?) {
        guard let capture, monitors[n] === capture else { return }
        guard let size else { return dropMonitor(n) }
        let new = monitorSizes[n] == nil
        if monitorSizes[n] != size { monitorResized[n] = time?() }
        monitorSizes[n] = size
        if new {
            noteShare(.screen(n))
            if added.contains(n), !keepsPresenterLayout(), focusedSource == nil { joined() }
        }
        onLayout?()
        onShared?()
    }

    private func monitorSource(_ n: Int, _ new: Int, _ t: Double) {
        monitorFiles[n] = new
        // What was noted since the size changed was about this file already.
        let from = monitorResized[n].map { t - $0 < 0.5 ? min($0, t) : t } ?? t
        monitorResized[n] = nil
        monitorSwitches.append((from, n, new))
        file.use(new, crop: nil, of: n, from: from)
        onLayout?()
    }

    /// It stopped. Its card is hidden from now on, and if it was the main one another is.
    private func dropMonitor(_ n: Int) {
        guard let capture = monitors[n] else { return }
        let had = sources, shown = monitorSizes[n] != nil
        monitors[n] = nil
        monitorSizes[n] = nil
        added.remove(n)
        if taking != nil { stopped[n] = capture }
        if taking == nil, monitors.isEmpty { nextMonitor = 1 }
        guard shown else { return }
        if hasScreen { gone(.screen(n), had: had) } else { noScreenLeft() }
        changed()
        onShared?()
    }

    func removeMonitor(_ n: Int) {
        guard let capture = monitors[n] else { return }
        capture.onChange = nil
        capture.stop()
        dropMonitor(n)
    }

    /// The monitors presenter mode records beside `screen`, not those Add screen made. `all`: those too.
    /// The layout is left to what happens to `screen`: it is stopped after this, or has stopped already.
    func removeMonitors(all: Bool = false) {
        var had = false
        let before = sources, desk = filmed?.screen
        var left: [CardSource] = []
        for (n, capture) in monitors where n != desk && (all || !added.contains(n)) {
            had = had || monitorSizes[n] != nil
            if monitorSizes[n] != nil { left.append(.screen(n)) }
            capture.onChange = nil
            capture.stop()
            if taking != nil { stopped[n] = capture }
            monitors[n] = nil
            monitorSizes[n] = nil
            added.remove(n)
        }
        if taking == nil, monitors.isEmpty { nextMonitor = 1 }
        if had, !hasScreen {
            noScreenLeft()
            changed()
        } else if had {
            // A desk goes on by itself, so a layout about one that went is about the desk now.
            if filmSize != nil {
                for one in left { gone(one, had: before) }
                changed()
            }
            onShared?()
        }
    }

    /// Remove screen: every screen there is.
    func removeScreens() {
        removeMonitors(all: true)
        screen.stop()
    }

    private func noScreenLeft() {
        // The card that shows may be a monitor's, not the first screen's. Those are gone from `sources` already.
        let cards = scene.shownCards.filter(\.isScreen)
        var new = scene
        for one in cards { new = new.hiding(one, has: sources + cards, frame) }
        onMoved?()
        lay(arrangement != nil && !others.isEmpty ? new : SceneLayout())
        soundAndKeysOff()
        onShared?()
    }

    /// One screen of several went away. `had`: what there was with it.
    private func gone(_ one: CardSource, had: [CardSource]) {
        let left = had.filter { $0.isScreen && $0 != one && size(of: $0) != nil }
        guard let first = left.first else { return }
        var new = scene
        if new.mainScreen == one {
            let to = preferred?().flatMap { left.contains($0) ? $0 : nil } ?? first
            if new.arrangement != nil { new = new.turned(to: to) } else if new.shows(one) { new = new.arranged(.round, has: [.me, to], main: to, frame) }
        }
        onMoved?()
        lay(new.hiding(one, has: had, frame))
    }

    /// The take has begun: each monitor beside `screen` is written too, on the same clock.
    func beginMonitors(_ movie: URL, pointerTime: (() -> CMTime?)? = nil, time: @escaping () -> CMTime?) {
        taking = (movie, time)
        for (n, capture) in monitors { record(n, capture) }
        pointerHistory.begin(time: pointerTime ?? time) { [weak self] in
            guard let self else { return [] }
            return self.shared.compactMap { source in
                guard let n = source.screenNumber, let capture = self.capture(of: source) else { return nil }
                return PointerHistory.Source(screen: n, display: capture.monitorID,
                                             windows: capture.sharedWindowIDs, processes: capture.sharedProcessIDs)
            }
        }
    }

    /// Closes the files of every screen. `done` hears on the main thread what went wrong with `screen`, with its sound, and with another monitor.
    func finish(at end: Double, done: @escaping (String?, String?, String?) -> Void) {
        pointerHistory.finish(at: end)
        let all = monitors.merging(stopped) { a, _ in a }
        taking = nil
        stopped = [:]
        nextMonitor = (monitors.keys.max() ?? 0) + 1
        guard !all.isEmpty else { return screen.finish(at: end) { done($0, $1, nil) } }
        let group = DispatchGroup()
        var why: String?, unheard: String?, other: String?
        group.enter()
        screen.finish(at: end) { why = $0; unheard = $1; group.leave() }
        for (n, capture) in all.sorted(by: { $0.key < $1.key }) {
            group.enter()
            capture.finish(at: end) { problem, _ in
                if let problem, other == nil { other = "\(self.names[.screen(n)] ?? "Screen \(n + 1)") was not saved: \(problem) The rest is fine." }
                group.leave()
            }
        }
        group.notify(queue: .main) { done(why, unheard, other) }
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
        if let t = time?() { file.add(scene, at: t, presenter: presenting) }
        onLayout?()
    }

    func begin() {
        source = nil
        switches = []
        resized = nil
        monitorFiles = [:]
        monitorSwitches = []
        monitorResized = [:]
        stopped = [:]
        nextMonitor = (monitors.keys.max() ?? 0) + 1
        file = SceneFile(frame: frame, smooth: true, filmed: filmed.map { [$0] })
        file.add(scene, at: 0, presenter: presenting)
    }
}

/// Everything about the shared screen, live: its layouts, its side and how it fits. The same in every room.
struct ScreenMenu: View {
    @ObservedObject var scene: SceneModel
    var compact = false
    /// A take records it now.
    var recording = false
    @ObservedObject var hidden = HiddenFromScreen.shared
    var focusChoices: [LiveSourceChoice] = []
    /// Home shows its own picture card in place of the words.
    var tip = true

    var body: some View {
        let shared = scene.hideScreen, said = hidden.said(shared).map { "Privacy: " + $0 }
        let fills = LayoutChoices.canFill(scene.scene)
        // Only a desk or a board is there: nothing of the Mac shows, so there is nothing to hide.
        let desk = scene.screenCount == 0 ? scene.filmed?.kind : nil
        PillMenu {
            if focusChoices.count > 1 {
                if scene.focusedSource != nil { Button("Show all sources") { scene.showAllSources() } }
                ForEach(focusChoices) { choice in
                    Button { scene.focus(choice.source) } label: {
                        Label("Focus \(choice.name)", systemImage: scene.focusedSource == choice.source ? "checkmark" : choice.icon)
                    }
                }
                Divider()
            }
            Button("Add screen...") { scene.pickScreens() }
            if scene.screenCount > 0 { Button("Change screen...") { scene.chooseScreen() } }
            if scene.screenCount > 1 {
                ForEach(scene.shared, id: \.self) { source in Button("Remove \(scene.screenName(source))") { scene.remove(source) } }
                Button("Remove all screens") { scene.removeScreens() }
            } else if scene.screenCount > 0 {
                Button("Remove screen") { scene.removeScreens() }
            }
            if scene.podcast { Toggle("Record its sound", isOn: Binding(get: { scene.wantsSound }, set: { _ in scene.toggleSound() })) }
            Divider()
            ForEach(scene.choices) { choice in Toggle(choice.title, isOn: Binding(get: { choice.on }, set: { _ in scene.use(choice.scene) })) }
            let floating = scene.scene.floatsFaces
            if scene.canSwap || fills || scene.scene.canGap || floating { Divider() }
            if scene.canSwap { Button("Swap sides") { scene.swapSides() } }
            if fills { Toggle("Fill", isOn: Binding(get: { scene.fill }, set: { scene.fill = $0 })) }
            if scene.scene.canGap { Toggle("Margins", isOn: $scene.gaps) }
            if floating { Menu("Faces") { FaceChoices(shape: scene.faces) { scene.faces = $0 } } }
            if let size = scene.recorded { Text("Screen \(Int(size.width))x\(Int(size.height))") }
            if scene.filmed != nil { Divider(); FilmItems(scene: scene) }
            if scene.screenCount > 0 {
                Divider()
                HideItems(items: hidden.items(shared))
            }
        } face: {
            if let desk {
                Image(systemName: desk.icon)
                if !compact { Text(desk.name) }
            } else {
                HideIcon(recording: recording)
                if !compact { Text("Screen") }
            }
            if desk == nil, let said {
                if !compact { Text(said).foregroundStyle(.quiet) }
                else if said == "Nothing is hidden" { Image(systemName: "eye") } else { Text("\(hidden.count)").foregroundStyle(.quiet) }
            }
        }
        .onAppear { hidden.look() }
        .onHover { if $0 { hidden.look() } }
        .accessibilityLabel([desk.map { "\($0.name) layout" } ?? "Screen layout", desk == nil ? said : nil].compactMap { $0 }.joined(separator: ", ")).howTo("Add screen", nativeTooltip: tip)
    }
}

/// Picks a screen, window or app. Every click adds one more.
struct AddScreenButton: View {
    @ObservedObject var scene: SceneModel
    var compact = false
    var tip = true

    var body: some View {
        Button { scene.pickScreens() } label: {
            HStack(spacing: 5) {
                Image(systemName: "plus.rectangle.on.rectangle")
                if !compact { Text("Add screen") }
            }
        }
        .buttonStyle(.pill).accessibilityLabel("Add screen").howTo("Add screen", nativeTooltip: tip)
    }
}

/// The three shapes of the faces, in a menu.
struct FaceChoices: View {
    let shape: FaceShape, pick: (FaceShape) -> Void

    var body: some View {
        ForEach(FaceShape.allCases) { one in Toggle(one.label, isOn: Binding(get: { shape == one }, set: { _ in if shape != one { pick(one) } })) }
    }
}

/// On each shared screen, in the preview: its own X.
struct RemoveScreenButton: View {
    @ObservedObject var scene: SceneModel
    @ObservedObject var full: FullPicture
    var taking = false

    var body: some View {
        let several = scene.screenCount > 1
        ForEach(scene.corners.keys.sorted { ($0.screenNumber ?? 0) < ($1.screenNumber ?? 0) }, id: \.self) { source in
            let film = source == scene.filmed?.source
            let name = film ? "\(taking ? "Hide" : "Turn off") \(scene.screenName(source).lowercased())" : several ? "Remove \(scene.screenName(source))" : "Remove screen"
            Button { scene.remove(source) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 22)).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7))
            }
            .buttonStyle(.plain).focusable(false)
            .accessibilityLabel(name)
            .howTo("Remove screen", film ? (taking ? "Hides it from the video. It goes on being recorded, so you can show it again." : "Turns the second camera off.") : several ? name : nil)
            .opacity(full.on && !full.shown ? 0 : 1).allowsHitTesting(!full.on || full.shown)
            .position(scene.corners[source] ?? .zero)
        }
    }
}

/// Control, Option and a key, in any app.
final class GlobalKeys {
    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    private let action: @MainActor (Int) -> Void
    private let ids: Range<Int>

    /// `first`: the number of the first one. Each set of keys needs numbers of its own, or it would answer for another's.
    init(_ codes: [Int], first: Int = 0, with modifiers: Int = controlKey | optionKey, action: @escaping @MainActor (Int) -> Void) {
        self.action = action
        ids = first..<first + codes.count
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let keys = Unmanaged<GlobalKeys>.fromOpaque(me!).takeUnretainedValue()
            guard keys.ids.contains(Int(id.id)) else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { keys.action(Int(id.id) - keys.ids.lowerBound) }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (i, code) in codes.enumerated() {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), UInt32(modifiers), EventHotKeyID(signature: 0x46544331, id: UInt32(first + i)),
                                GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }

    deinit {
        for ref in refs { if let ref { UnregisterEventHotKey(ref) } }
        if let handler { RemoveEventHandler(handler) }
    }
}

/// Screen composition and frame choices, at the right of the camera's single line of controls.
struct SceneBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel
    var compact = false
    /// Home has Add screen and the Screen menu in the row above the picture.
    var screens = true

    var body: some View {
        HStack(spacing: compact ? 4 : 7) {
            if screens {
                if !scene.hasScreen {
                    AddScreenButton(scene: scene, compact: compact)
                } else {
                    ScreenMenu(scene: scene, compact: compact, recording: model.state == .recording,
                               focusChoices: LiveSourceChoice.available(in: model))
                }
            }
            PillMenu {
                Picker("Frame", selection: $scene.frame) { ForEach(FrameShape.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.inline).labelsHidden()
            } face: {
                Image(systemName: "aspectratio")
                if !compact { Text(scene.frame.label) }
            }
            .fixedSize().disabled(model.state != .idle).accessibilityLabel("Frame: \(scene.frame.label)").howTo("Frame", model.held)
        }
        .fixedSize().focusable(false).tourStop(.screen, when: screens)
    }
}
