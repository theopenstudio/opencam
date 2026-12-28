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
    /// What is in the take now. One for now. It's a list so there can be more.
    @Published private(set) var monitors: [Monitor] = []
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
    private var watching: Set<AnyCancellable> = []
    private var work: Task<Void, Never>?

    // macOS, for tests to put their own in place of.
    lazy var there: () -> [Monitor] = { [weak self] in Monitor.all(first: self?.app.window) }
    var isAllowed: () -> Bool = { CGPreflightScreenCaptureAccess() }
    lazy var share: (CGDirectDisplayID) async throws -> Void = { [weak self] in try await self?.app.scene.screen.share($0) }
    lazy var unshare: () -> Void = { [weak self] in self?.app.scene.screen.stop() }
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
    var monitor: Monitor? { monitors.first }
    var isPaused: Bool { app.state == .paused }
    var seconds: Double { app.clock.time }
    /// Your face floats while it is in the picture.
    var showsFace: Bool { isOn && app.scene.scene.shows(.me) }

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
    func press() {
        guard phase == .off, isFree() else { return }
        choices = there()
        guard choices.count > 1 else {
            if let one = choices.first { start(on: one) } else { app.problem = "OpenCam can't find a monitor to present." }
            return
        }
        choosing = true
        for one in choices { Task { if let picture = await still(one) { pictures[one.id] = picture } } }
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

    /// The window stays until the monitor is in the take, so a failure is said where the person is looking.
    func start(on new: Monitor) {
        choosing = false
        guard phase == .off, isFree() else { return }
        phase = .starting
        let had = app.isTaking
        work = Task {
            circle = spot(on: new)
            app.scene.expect(round(on: new))
            do { try await share(new.id) } catch { return fail("OpenCam could not record that monitor: \(error.localizedDescription)") }
            // Stopped by hand meanwhile: that is what the person wants.
            if had { guard app.isTaking else { return fail(nil) } } else {
                app.recordNew()
                await started()
                guard app.isTaking else { return fail(nil) }
            }
            guard app.scene.screenSize != nil else { return fail(Self.lost(new, there())) }
            begin(new)
        }
    }

    /// The camera can take some seconds. When it doesn't come, Record says why itself.
    private func started() async {
        while !app.isTaking, app.warming { try? await Task.sleep(for: .milliseconds(50)) }
        for _ in 0..<20 where !app.isTaking && app.problem == nil { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func fail(_ why: String?) {
        app.scene.expect(nil)
        if app.scene.screenSize != nil { unshare() }
        phase = .off
        if let why { app.problem = why }
    }

    private func begin(_ new: Monitor) {
        monitors = [new]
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
        watch(app.scene.$screenSize) { $0.screenChanged() }
        watch(app.scene.$cards) { $0.layoutChanged() }
        watch(app.scene.$mode) { $0.layoutChanged() }
        app.scene.onArranged?()
        windows.sync()
        windows.hideMain()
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
        windows.sync()
        menu.present = nil
        if app.scene.screenSize != nil { unshare() }
        // Its last small window closes a moment before the big one is up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in if self?.phase == .off { self?.keepsOpen = false } }
    }

    private func stateChanged() {
        guard app.isTaking else { return end() }
        menu.changed()
    }

    private func screenChanged() {
        guard app.scene.screenSize == nil, !moving, let monitor else { return }
        back(Self.lost(monitor, there()))
    }

    static func lost(_ one: Monitor, _ there: [Monitor]) -> String {
        there.contains { $0.id == one.id } ? "macOS stopped sharing your monitor. Your take goes on with just you." : "\(one.name) was unplugged. Your take goes on with just you."
    }

    /// One was plugged in, taken out or changed.
    func screensChanged() {
        let now = there()
        if choosing { choices = now }
        guard isOn, !moving, let monitor else { return }
        guard let same = now.first(where: { $0.id == monitor.id }) else { return back(Self.lost(monitor, now)) }
        guard same != monitor else { return }
        monitors = [same]
        circle = spot(on: same)
        windows.sync()
        placeFace()
    }

    /// The take goes on, on this one.
    func move(to new: Monitor) {
        guard isOn, !moving, new.id != monitor?.id else { return }
        moving = true
        let spot = spot(on: new)
        app.scene.expect(app.scene.arrangement == .round ? round(on: new, at: spot) : app.scene.scene)
        work = Task {
            defer { moving = false }
            do { try await share(new.id) } catch {
                app.scene.expect(nil)
                return back("OpenCam could not record that monitor: \(error.localizedDescription) Your take goes on with just you.")
            }
            guard isOn else { return }
            guard app.scene.screenSize != nil else { return back(Self.lost(new, there())) }
            monitors = [new]
            circle = spot
            windows.sync()
        }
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

    /// It was dragged. In the video it goes along.
    func faceMoved(to new: CGRect) {
        guard let monitor, new != circle else { return }
        circle = SnippetPlaces.kept(new, in: monitor.frame)
        let at = SnippetPlaces.card(circle, on: monitor.frame)
        store.set([at.x, at.y], forKey: "presentFacePlace")
        placeFace()
    }

    /// Hidden is a layout too: only the monitor. The camera is still recorded.
    func showFace(_ on: Bool) {
        guard let monitor else { return }
        let scene = app.scene
        scene.use(on ? round(on: monitor) : scene.scene.arranged(.solo, has: scene.sources, main: .screen(0), scene.frame))
        windows.sync()
    }

    /// Round me in the corner, with the circle where it is on the monitor.
    private func round(on m: Monitor, at spot: CGRect? = nil) -> SceneLayout {
        let new = app.scene.scene.arranged(.round, has: [.me, .screen(0)], app.scene.frame)
        return new.with(.me) { $0.box = PresentPlaces.box(spot ?? circle, on: m.frame, in: new, frame: size) }
    }

    /// Only in the round layout is it where you see it. In another one, the layout says where you are.
    private func placeFace() {
        guard let monitor, app.scene.arrangement == .round else { return }
        app.scene.place(.me, at: PresentPlaces.box(circle, on: monitor.frame, in: app.scene.scene, frame: size))
    }

    /// Another layout was picked with the keys.
    private func layoutChanged() {
        if app.scene.arrangement == .round, app.scene.scene.card(.me)?.box == nil { placeFace() }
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
    static func box(_ circle: CGRect, on monitor: CGRect, in layout: SceneLayout, frame: CGSize) -> SceneLayout.Box {
        let at = SnippetPlaces.card(circle, on: monitor)
        var whole = layout
        whole.crop = nil
        guard frame.width > 0, frame.height > 0,
              let seen = whole.ownPlaces(in: frame, size: { $0.isScreen ? monitor.size : frame }).first(where: \.source.isScreen)?.picture else { return at }
        // In a vertical video the monitor is a narrow band, and your face would be a dot.
        let least = frame.height > frame.width ? 0.3 : 0
        return .init(x: (seen.minX + at.x * seen.width) / frame.width, y: (seen.minY + at.y * seen.height) / frame.height, width: max(least, at.width * seen.width / frame.width))
    }
}
