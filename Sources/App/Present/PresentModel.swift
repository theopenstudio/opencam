import AppKit
import AVFoundation
import Capture
import Combine
import Document

/// A monitor that can be presented. Places are macOS's own: counted from the bottom left of the first display.
struct Monitor: Identifiable, Equatable {
    let id: CGDirectDisplayID
    var name: String
    var frame: CGRect
    /// Without the menu bar and the Dock.
    var room: CGRect

    /// The one OpenCam's window is on comes first.
    @MainActor static func all(first window: NSWindow?) -> [Monitor] {
        let here = window?.screen?.displayID
        let all = NSScreen.screens.compactMap { s in s.displayID.map { Monitor(id: $0, name: s.localizedName, frame: s.frame, room: s.visibleFrame) } }
        return all.filter { $0.id == here } + all.filter { $0.id != here }
    }
}

/// Present: the take goes on with a whole monitor in it, OpenCam's window is out of the way, and your face floats on that monitor.
///
/// It owns no recording. The take is AppModel's, the screen is SceneModel's, and where the face is goes into the take's layout, so all of it can be changed in the editor.
/// Whatever goes wrong here, the take is left alone and the window comes back.
@MainActor
final class PresentModel: ObservableObject {
    enum Phase { case off, starting, on }

    enum FaceSize: String, CaseIterable, Identifiable {
        case small, medium, large
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var scale: Double { switch self { case .small: 0.65; case .medium: 1; case .large: 1.5 } }
    }

    @Published private(set) var phase = Phase.off
    /// The monitors in the take now, in the order of their numbers.
    @Published private(set) var monitors: [Monitor] = []
    /// Which screen of the take each is: 0 is `screen`, the others are recorded beside it.
    private var numbers: [CGDirectDisplayID: Int] = [:]
    /// The monitors in the take, by their number.
    var recorded: [(number: Int, frame: CGRect)] { monitors.map { (number($0), $0.frame) } }
    /// The one the mouse is on. Your face floats there.
    private var mainID: CGDirectDisplayID?
    /// The ones ticked in the list.
    @Published var ticked: Set<CGDirectDisplayID> = []
    /// More than one is connected, and the person is picking.
    @Published var choosing = false { didSet { if choosing != oldValue { app.objectWillChange.send() } } }
    @Published private(set) var choices: [Monitor] = []
    /// What is on each of them, small.
    @Published private(set) var pictures: [CGDirectDisplayID: CGImage] = [:]
    /// Where your face floats.
    private(set) var circle = CGRect.zero
    /// The app has no window on the screen, and must not quit because of that.
    private(set) var keepsOpen = false

    unowned let app: AppModel
    private let store = UserDefaults.standard
    private(set) lazy var windows = PresentWindows(self)
    /// The menu bar item, the Dock menu and the keys, which quick recordings have too.
    var menu: SnippetMenu { SnippetModel.shared.windows.menu }
    /// Another monitor is on its way.
    private var moving = false
    /// Asks where the mouse is, only while several monitors are recorded.
    private var timer: Timer?
    /// Another monitor the mouse is on, and since when.
    private var pending: (id: CGDirectDisplayID, since: Double)?
    /// How long the mouse stays on a monitor before the video goes there.
    static let dwell = 1.0
    private var watching: Set<AnyCancellable> = []
    private var work: Task<Void, Never>?

    // macOS, for tests to put their own in place of.
    lazy var there: () -> [Monitor] = { [weak self] in Monitor.all(first: self?.app.window) }
    var isAllowed: () -> Bool = { CGPreflightScreenCaptureAccess() }
    lazy var share: (CGDirectDisplayID) async throws -> Void = { [weak self] in try await self?.app.scene.screen.share($0) }
    lazy var unshare: () -> Void = { [weak self] in self?.app.scene.screen.stop() }
    var shareMore: (CGDirectDisplayID, ScreenCapture) async throws -> Void = { try await $1.share($0) }
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    lazy var inCall: () -> Bool = { [weak self] in self?.app.call.isOn == true }
    var still: (Monitor) async -> CGImage? = { SnippetWindows.isOff ? nil : await ScreenCapture.still(of: $0.id, width: 440) }

    init(_ app: AppModel) {
        self.app = app
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }.store(in: &always)
    }
    private var always: Set<AnyCancellable> = []

    var isOn: Bool { phase == .on }
    /// The one your face is on: the one the mouse is on, of those recorded.
    var monitor: Monitor? { monitors.first { $0.id == mainID } ?? monitors.first }
    var isWatchingMouse: Bool { timer != nil }
    private func number(_ one: Monitor) -> Int { numbers[one.id] ?? 0 }
    private func source(_ one: Monitor) -> CardSource { .screen(number(one)) }
    private func under(_ at: CGPoint) -> Monitor? { monitors.first { NSMouseInRect(at, $0.frame, false) } }
    var isPaused: Bool { app.state == .paused }
    var seconds: Double { app.clock.time }
    /// Your face floats while it is in the picture.
    var showsFace: Bool { isOn && app.scene.scene.shows(.me) }

    // MARK: A stream

    /// The Stream button was pressed: once the monitors are picked, people can join by a link.
    @Published private(set) var streams = false
    /// The monitor you are on, which is what guests see. nil: not presenting.
    var liveSource: CardSource? { isOn ? monitor.map(source) : nil }
    /// The call's page is in a small window of Present's, not in OpenCam's own.
    var holdsCall: Bool { isOn }

    // MARK: Starting

    /// What is in the way of it, in one line. nil: nothing.
    var inTheWay: String? {
        if SnippetModel.shared.isOn { return "OpenCam is recording your screen. Stop that first, then present." }
        if inCall() || app.inPodcast { return "You can't present during a call. Leave it first, then present." }
        if app.over != nil { return "You're recording into a take. Finish that first, then present." }
        if app.state == .finishing || app.hasTake && !app.isTaking { return "Your last take is still being saved. Try again in a moment." }
        return nil
    }

    /// The button.
    func press(streams: Bool = false) {
        guard phase == .off, isFree() else { return }
        self.streams = streams
        choices = there()
        guard choices.count > 1 else {
            if let one = choices.first { start(on: one) } else { app.problem = "OpenCam can't find a monitor to present." }
            return
        }
        // The same ones as the last time, so it's two clicks.
        let last = Set((store.array(forKey: "presentMonitors") as? [Int] ?? []).map { CGDirectDisplayID($0) })
        ticked = last.intersection(choices.map(\.id))
        if ticked.isEmpty { ticked = [choices[0].id] }
        choosing = true
        for one in choices { Task { if let picture = await still(one) { pictures[one.id] = picture } } }
    }

    func tick(_ one: Monitor) { ticked.formSymmetricDifference([one.id]) }
    var allTicked: Bool { !choices.isEmpty && choices.allSatisfy { ticked.contains($0.id) } }
    func tickAll() { ticked = allTicked ? [] : Set(choices.map(\.id)) }
    func startTicked() { start(on: choices.filter { ticked.contains($0.id) }) }

    /// How several monitors show. Remembered.
    var way: MonitorWay { store.string(forKey: "presentWay").flatMap(MonitorWay.init) ?? .follow }
    /// What is ticked in the menu: how it is now, else what is remembered.
    var shownWay: MonitorWay { isOn ? app.scene.scene.way ?? way : way }

    /// Also in the middle of a take.
    func setWay(_ new: MonitorWay) {
        objectWillChange.send()
        store.set(new.rawValue, forKey: "presentWay")
        guard isOn, monitors.count > 1, let monitor else { return }
        let scene = app.scene, now = scene.scene
        guard now.way != new else { return }
        let camera = size
        var next = now.showing(new, has: scene.sources, scene.frame, in: camera) { scene.size(of: $0) ?? camera }
        // A layout without a monitor in it has no way of its own: it is laid out as at the start.
        if next == now { next = layout(new, on: monitor) }
        scene.use(next)
    }

    private func isFree() -> Bool {
        if let why = inTheWay { app.problem = why; return false }
        guard !isAllowed() else { return true }
        app.problem = "macOS doesn't let OpenCam record your screen yet. Turn it on in the list, then click Present again."
        SnippetModel.shared.askPermission { [weak self] in
            self?.app.problem = nil
            self?.app.show("You can present now")
        }
        return false
    }

    func start(on one: Monitor) { start(on: [one]) }

    /// The window stays until the monitors are in the take, so a failure is said where the person is looking.
    /// In the order given they are `screen`, then the ones recorded beside it.
    func start(on chosen: [Monitor]) {
        choosing = false
        guard phase == .off, let first = chosen.first, isFree() else { return }
        store.set(chosen.map { Int($0.id) }, forKey: "presentMonitors")
        phase = .starting
        let had = app.isTaking
        work = Task {
            let main = chosen.count > 1 ? chosen.first { NSMouseInRect(mouse(), $0.frame, false) } ?? first : first
            numbers = [first.id: 0]
            mainID = main.id
            // The ones beside it first, so all are there when the first comes and lays them out.
            for one in chosen.dropFirst() {
                do { numbers[one.id] = try await app.scene.addMonitor { try await shareMore(one.id, $0) } }
                catch { return fail("OpenCam could not record \(one.name): \(error.localizedDescription)") }
            }
            circle = spot(on: main)
            app.scene.expect(chosen.count > 1 ? layout(way, on: main, among: chosen) : round(on: main))
            do { try await share(first.id) } catch { return fail("OpenCam could not record that monitor: \(error.localizedDescription)") }
            // Stopped by hand meanwhile: that is what the person wants.
            if had { guard app.isTaking else { return fail(nil) } } else {
                app.recordNew()
                await started()
                guard app.isTaking else { return fail(nil) }
            }
            guard app.scene.screenSize != nil else { return fail(Self.lost(first, there())) }
            begin(chosen)
        }
    }

    /// The camera can take some seconds. When it doesn't come, Record says why itself.
    private func started() async {
        while !app.isTaking, app.warming { try? await Task.sleep(for: .milliseconds(50)) }
        for _ in 0..<20 where !app.isTaking && app.problem == nil { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func fail(_ why: String?) {
        app.scene.expect(nil)
        app.scene.removeMonitors()
        if app.scene.screenSize != nil { unshare() }
        numbers = [:]
        phase = .off
        if let why { app.problem = why }
    }

    private func begin(_ chosen: [Monitor]) {
        monitors = chosen
        phase = .on
        keepsOpen = true
        menu.present = self
        // Values are sent just before they change, so each is looked at a moment later.
        func watch<T>(_ what: Published<T>.Publisher, _ act: @escaping @MainActor (PresentModel) -> Void) {
            what.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
                MainActor.assumeIsolated { if let self, self.isOn { act(self) } }
            }.store(in: &watching)
        }
        watch(app.$state) { $0.stateChanged() }
        watch(app.clock.$time) { $0.menu.tick() }
        watch(app.scene.$screenSize) { $0.screensStopped() }
        watch(app.scene.$monitorSizes) { $0.screensStopped() }
        watch(app.scene.$cards) { $0.layoutChanged() }
        watch(app.scene.$mode) { $0.layoutChanged() }
        app.scene.preferred = { [weak self] in
            guard let self, let on = under(mouse()) else { return nil }
            return source(on)
        }
        app.scene.onArranged?()
        windows.sync()
        windows.hideMain()
        watchMouse()
        // One may have stopped while the camera was starting.
        screensStopped()
    }

    // MARK: While it's on

    func togglePause() { app.togglePause() }
    /// Ends the take. The window comes back as soon as it has.
    func stop() { app.stop() }

    /// OpenCam is back in Record and the take goes on, without the monitor.
    func back(_ why: String? = nil) {
        guard isOn else { return }
        end()
        if let why { app.problem = why }
    }

    private func end() {
        phase = .off
        watching = []
        monitors = []
        numbers = [:]
        watchMouse()
        app.scene.preferred = nil
        windows.sync()
        menu.present = nil
        let had = app.scene.screenSize != nil
        app.scene.removeMonitors()
        if had { unshare() }
        // Its last small window closes a moment before the big one is up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in if self?.phase == .off { self?.keepsOpen = false } }
    }

    private func stateChanged() {
        guard app.isTaking else { return end() }
        menu.changed()
    }

    /// A monitor's picture stopped. With others left the take goes on with them. With none, OpenCam comes back.
    private func screensStopped() {
        guard isOn, !moving else { return }
        let lost = monitors.filter { app.scene.size(of: source($0)) == nil }
        guard let first = lost.first else { return }
        let now = there()
        guard lost.count < monitors.count else { return back(Self.lost(first, now)) }
        let was = monitor
        monitors.removeAll { one in lost.contains { $0.id == one.id } }
        for one in lost { numbers[one.id] = nil }
        app.problem = lost.map { Self.dropped($0, now) }.joined(separator: " ")
        pending = nil
        if let was, lost.contains(where: { $0.id == was.id }), let next = under(mouse()) ?? monitors.first {
            mainID = next.id
            circle = spot(on: next)
        }
        // A layout with a card less starts its places anew, so your face is put back where it is.
        let layout = app.scene.scene
        if let monitor, layout.floats, layout.shows(.me) { app.scene.arrange(boxed(layout, on: monitor)) }
        windows.sync()
        watchMouse()
    }

    static func lost(_ one: Monitor, _ there: [Monitor]) -> String {
        there.contains { $0.id == one.id } ? "macOS stopped sharing your monitor. Your take goes on with just you." : "\(one.name) was unplugged. Your take goes on with just you."
    }

    /// One of several.
    static func dropped(_ one: Monitor, _ there: [Monitor]) -> String {
        there.contains { $0.id == one.id } ? "macOS stopped sharing \(one.name). Your take goes on without it." : "\(one.name) was unplugged. Your take goes on without it."
    }

    /// One was plugged in, taken out or changed. One that comes back is not added again by itself.
    func screensChanged() {
        let now = there()
        if choosing {
            choices = now
            ticked.formIntersection(now.map(\.id))
        }
        guard isOn, !moving, let first = monitors.first else { return }
        let gone = monitors.filter { one in !now.contains { $0.id == one.id } }
        guard gone.count < monitors.count else { return back(Self.lost(monitor ?? first, now)) }
        for one in gone {
            if number(one) == 0 { unshare() } else { app.scene.removeMonitor(number(one)) }
        }
        if !gone.isEmpty { screensStopped() }
        var changed = false
        for i in monitors.indices {
            guard let same = now.first(where: { $0.id == monitors[i].id }), same != monitors[i] else { continue }
            monitors[i] = same
            changed = true
        }
        guard changed, let monitor else { return }
        circle = spot(on: monitor)
        windows.sync()
        placeFace()
    }

    /// The take goes on, on this one. Only with one monitor in it.
    func move(to new: Monitor) {
        guard isOn, !moving, monitors.count == 1, let old = monitor, new.id != old.id else { return }
        moving = true
        let spot = spot(on: new), had = number(old)
        app.scene.expect(had != 0 || app.scene.arrangement == .round ? round(on: new, at: spot, screen: 0) : app.scene.scene)
        work = Task {
            defer { moving = false }
            do { try await share(new.id) } catch {
                app.scene.expect(nil)
                return back("OpenCam could not record that monitor: \(error.localizedDescription) Your take goes on with just you.")
            }
            guard isOn else { return }
            guard app.scene.screenSize != nil else { return back(Self.lost(new, there())) }
            // The one that was left was recorded beside `screen`.
            if had != 0 { app.scene.removeMonitor(had) }
            monitors = [new]
            numbers = [new.id: 0]
            mainID = new.id
            circle = spot
            windows.sync()
        }
    }

    // MARK: Following the mouse

    /// A few times a second, only with several monitors.
    private func watchMouse() {
        guard isOn, monitors.count > 1 else {
            timer?.invalidate()
            (timer, pending) = (nil, nil)
            return
        }
        guard timer == nil else { return }
        let new = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    /// The video goes to another monitor only after the mouse has stayed there: passing over one changes nothing.
    func look() {
        guard isOn, !moving, !windows.isDragging else { return }
        guard let over = under(mouse()), over.id != monitor?.id else { pending = nil; return }
        guard let waiting = pending, waiting.id == over.id else { pending = (over.id, now()); return }
        guard now() - waiting.since >= Self.dwell else { return }
        turn(to: over)
    }

    /// This one is the main one now. It is noted in every way of showing them, so the way can be changed later.
    private func turn(to one: Monitor, moving face: Bool = true) {
        guard app.scene.size(of: source(one)) != nil else { return }
        pending = nil
        mainID = one.id
        if face { circle = spot(on: one) }
        var new = app.scene.scene.turned(to: source(one))
        if new.floats, new.shows(.me) { new = boxed(new, on: one) }
        app.scene.arrange(new)
        if face { windows.sync() }
    }

    /// All of them, laid out a way, with `main` as the main one.
    private func layout(_ way: MonitorWay, on main: Monitor, among all: [Monitor]? = nil) -> SceneLayout {
        let all = all ?? monitors
        let new = app.scene.scene.arranged(way.arrangement, has: [.me] + all.map(source), main: source(main), app.scene.frame)
        return boxed(new, on: main, among: all)
    }

    /// With your card where the circle is on `monitor`, over the main screen of the layout.
    private func boxed(_ layout: SceneLayout, on monitor: Monitor, among all: [Monitor]? = nil, at spot: CGRect? = nil) -> SceneLayout {
        let sizes = Dictionary((all ?? monitors).map { (source($0), $0.frame.size) }) { a, _ in a }
        var box = PresentPlaces.box(spot ?? circle, on: monitor.frame, in: layout, frame: size, sizes: sizes)
        // Side by side a monitor is small, and your face on it must still be seen.
        if layout.arrangement != .round {
            box.width = max(box.width, 0.08)
            if let seen = layout.ownPlaces(in: size, size: { $0.isScreen ? sizes[$0] : size }).first(where: { $0.source == layout.mainScreen })?.box { box = box.kept(in: seen, size) }
        }
        return layout.with(.me) { $0.box = box }
    }

    // MARK: Your face

    var faceSize: FaceSize {
        get { store.string(forKey: "presentFaceSize").flatMap(FaceSize.init) ?? .medium }
        set {
            store.set(newValue.rawValue, forKey: "presentFaceSize")
            guard let monitor else { return }
            let d = diameter(on: monitor)
            circle = SnippetPlaces.kept(CGRect(x: circle.midX - d / 2, y: circle.midY - d / 2, width: d, height: d), in: monitor.frame)
            windows.sync()
            placeFace()
        }
    }

    private func diameter(on m: Monitor) -> Double { min(SnippetPlaces.face(on: m.frame) * faceSize.scale, min(m.frame.width, m.frame.height) * 0.8) }

    /// Where it was the last time, else at the bottom right, where the layout has it too.
    func spot(on m: Monitor) -> CGRect {
        let d = diameter(on: m), r = m.frame
        guard let at = store.array(forKey: "presentFacePlace") as? [Double], at.count == 2 else { return SnippetPlaces.faceStart(on: m.room, right: true, size: d) }
        return SnippetPlaces.kept(CGRect(x: r.minX + at[0] * r.width - d / 2, y: r.maxY - at[1] * r.height - d / 2, width: d, height: d), in: r)
    }

    /// It was dragged. In the video it goes along. Onto another recorded monitor, that one is the main one.
    func faceMoved(to new: CGRect) {
        guard var monitor, new != circle else { return }
        let other = under(CGPoint(x: new.midX, y: new.midY)).flatMap { $0.id == monitor.id ? nil : $0 }
        monitor = other ?? monitor
        circle = SnippetPlaces.kept(new, in: monitor.frame)
        let at = SnippetPlaces.card(circle, on: monitor.frame)
        store.set([at.x, at.y], forKey: "presentFacePlace")
        // The window is where it was dragged to already.
        if let other { turn(to: other, moving: false) } else { placeFace() }
    }

    /// Hidden is a layout too: only the monitor. The camera is still recorded.
    func showFace(_ on: Bool) {
        guard let monitor else { return }
        let scene = app.scene, now = scene.scene, way = now.way ?? self.way
        if on {
            scene.use(monitors.count > 1 ? layout(way, on: monitor) : round(on: monitor))
        } else if monitors.count > 1, way != .follow {
            scene.use(now.hiding(.me, has: scene.sources, scene.frame))
        } else {
            scene.use(now.arranged(.solo, has: scene.sources, main: source(monitor), scene.frame))
        }
        windows.sync()
    }

    /// Round me in the corner, with the circle where it is on the monitor.
    private func round(on m: Monitor, at spot: CGRect? = nil, screen: Int? = nil) -> SceneLayout {
        let one = CardSource.screen(screen ?? number(m))
        let new = app.scene.scene.arranged(.round, has: [.me, one], main: one, app.scene.frame)
        return new.with(.me) { $0.box = PresentPlaces.box(spot ?? circle, on: m.frame, in: new, frame: size) }
    }

    /// Only where your face floats over a monitor is it where you see it. In another layout, the layout says where you are.
    private func placeFace() {
        let layout = app.scene.scene
        guard let monitor, layout.floats, layout.shows(.me), let box = boxed(layout, on: monitor).card(.me)?.box else { return }
        app.scene.place(.me, at: box)
    }

    /// Another layout was picked with the keys.
    private func layoutChanged() {
        if app.scene.scene.floats, app.scene.scene.card(.me)?.box == nil { placeFace() }
        windows.sync()
    }

    /// The finished picture.
    private var size: CGSize {
        let c = app.clock, w = c.width > 0 ? c.width : app.format?.width ?? 16, h = c.height > 0 ? c.height : app.format?.height ?? 9
        return app.scene.frame.size(camera: CGSize(width: w, height: h))
    }
}

/// Only sums, so they are tested without a screen.
enum PresentPlaces {
    /// A circle on the monitor as the place of your card in the video, wherever that layout shows the monitor: with bars around it, or cut off by Fill.
    /// `sizes`: of each screen in the layout, where they differ. The circle goes over the main one.
    static func box(_ circle: CGRect, on monitor: CGRect, in layout: SceneLayout, frame: CGSize, sizes: [CardSource: CGSize] = [:]) -> SceneLayout.Box {
        let at = SnippetPlaces.card(circle, on: monitor)
        var whole = layout
        whole.crop = nil
        guard frame.width > 0, frame.height > 0,
              let seen = whole.ownPlaces(in: frame, size: { $0.isScreen ? sizes[$0] ?? monitor.size : frame }).first(where: { $0.source == whole.mainScreen })?.picture else { return at }
        // In a vertical video the monitor is a narrow band, and your face would be a dot.
        let least = frame.height > frame.width ? 0.3 : 0
        return .init(x: (seen.minX + at.x * seen.width) / frame.width, y: (seen.minY + at.y * seen.height) / frame.height, width: max(least, at.width * seen.width / frame.width))
    }
}
