import AppKit
import AVFoundation
import Call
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

struct PresenterSource: Identifiable {
    enum Status {
        case waiting, live, recording, paused, offline, remote

        init(_ value: String) {
            switch value {
            case "REC": self = .recording
            case "Paused": self = .paused
            case "Waiting": self = .waiting
            case "Offline": self = .offline
            case "Remote": self = .remote
            default: self = .live
            }
        }

        var isAvailable: Bool { self != .waiting && self != .offline }

        var label: String {
            switch self {
            case .waiting: "Waiting"
            case .live: "Preview"
            case .recording: "Recording"
            case .paused: "Paused"
            case .offline: "Offline"
            case .remote: "Remote"
            }
        }
    }

    let source: CardSource, name: String, status: Status, icon: String, shown: Bool
    var id: CardSource { source }
}

/// Presenter mode: a whole monitor is shown with your face floating on it, and OpenCam's window is out of the way.
/// It is on with or without a take. A take that runs goes on with the monitor in it.
///
/// It never starts a recording by itself. Record on its pill, or its key, does. It owns no recording. The take is AppModel's, the screen is SceneModel's, and where the face is goes into the take's layout, so all of it can be changed in the editor.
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

    @Published private(set) var phase = Phase.off { didSet { app.floatingControls.sync() } }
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
    @Published var choosing = false {
        didSet {
            guard choosing != oldValue else { return }
            // Closed without picking: the next time is not a stream.
            if !choosing { streams = false }
            app.objectWillChange.send()
        }
    }
    @Published private(set) var choices: [Monitor] = []
    /// What is on each of them, small.
    @Published private(set) var pictures: [CGDirectDisplayID: CGImage] = [:]
    /// Where your face floats.
    private(set) var circle = CGRect.zero
    /// Where your guests' do, beside it: one window with a circle for each.
    private(set) var row = PresentPlaces.Row()
    /// The view as it was last, for when a guest comes or goes.
    private var last: PresentView?
    /// Hide My Face was picked. It holds through a guest coming or going.
    private var hid = false
    /// Guests who are hidden. They are still in the call, heard and recorded.
    private(set) var hiddenGuests: Set<String> = []
    /// Who is a little ball, on the monitor and in the video.
    private(set) var balls: Set<CardSource> = []
    /// Current session positions belong to identities, even when an earlier guest leaves.
    private var guestCenters: [String: CGPoint] = [:]
    /// The guest who was dragged last.
    private(set) var dragged: String?
    /// A line that is up for a few seconds: the link is copied, or why it can't be.
    private var notice: Door?
    private var noticeEnds: Task<Void, Never>?
    var noticeFor = 5.0
    /// What is open from the pill.
    @Published private(set) var pillOpen = PillOpen.none
    /// The newest line of the chat that was here, so only a new one is said.
    var seenLine: UUID?
    var panelCopied = false, mailSent = false, mailOpen = false
    /// Your site is sending it, it went, or it may have gone and the next click opens your mail app.
    var mailSending = false, mailDone = false, mailUnsure = false
    /// Goes up each time the line is emptied after a send, so the line on screen is too.
    var mailCleared = 0
    /// Goes up when the take ends, so a late answer is for nobody.
    var mailTurn = 0
    var mailNote: String?
    var mailText = ""
    /// The stream is being opened for a mail, so nothing is copied and nothing says it was.
    var quietOpening = false
    /// How whoever knocked looked, for after they are in.
    var panelPictures: [String: NSImage] = [:]
    /// The monitor on its way into the take. No other is switched meanwhile.
    private(set) var adding: CGDirectDisplayID?
    private var addTurn = 0
    /// `screen` was given to a monitor of presenter mode.
    private var took = false
    /// The app has no window on the screen, and must not quit because of that.
    private(set) var keepsOpen = false
    /// OpenCam's window is out of the way and the pill and the rims are up: while presenting, and from when the monitors are shared.
    private(set) var isAway = false
    /// Presenter mode went off in a take with no camera, and left its monitor in it. It is given back when the take ends.
    private var holds = false
    private var takeEnds: AnyCancellable?
    /// Record was pressed on the pill, and the take has not begun.
    private(set) var startingTake = false
    private var starting: Task<Void, Never>?
    /// It was on in a room, and that room had a call: without a take, it goes off when they go.
    private var hadRoom = false, hadCall = false

    unowned let app: AppModel
    private let store = UserDefaults.standard
    private(set) lazy var windows = PresentWindows(self)
    /// Drawing on the screen while you present.
    private(set) lazy var pen = PenModel(self)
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
    /// The take as it was before presenter mode, to give back.
    private struct Before {
        let layout: SceneLayout
        /// Shares again what was on `screen`. nil: nothing was.
        let screen: (() async throws -> Void)?
        let others: [CardSource]
        let sound: Bool
    }
    private var before: Before?
    /// The screen is on its way back.
    private var returning: Task<Void, Never>?

    // macOS, for tests to put their own in place of.
    lazy var there: () -> [Monitor] = { [weak self] in Monitor.all(first: self?.app.window) }
    var isAllowed: () -> Bool = { CGPreflightScreenCaptureAccess() }
    lazy var share: (CGDirectDisplayID) async throws -> Void = { [weak self] in try await self?.app.scene.screen.share($0) }
    lazy var unshare: () -> Void = { [weak self] in self?.app.scene.screen.stop() }
    /// What is on `screen` now, as a way to put it there again. nil: nothing is.
    lazy var keep: () -> (() async throws -> Void)? = { [weak self] in
        guard let screen = self?.app.scene.screen, self?.app.scene.screenSize != nil, let kept = screen.kept else { return nil }
        return { try await screen.share(again: kept) }
    }
    var shareMore: (CGDirectDisplayID, ScreenCapture) async throws -> Void = { try await $1.share($0) }
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
    // The stream, for tests too.
    lazy var openStream: (_ copies: Bool) -> Bool = { [weak self] in self?.app.openStream(copies: $0) == true }
    lazy var copyStreamLink: () -> Void = { [weak self] in self?.app.copyStreamLink() }
    lazy var shareAgain: () -> Void = { [weak self] in self?.app.shareAgain() }
    lazy var isStreaming: () -> Bool = { [weak self] in self?.app.isStreaming == true }
    lazy var knocks: () -> [CallKnock] = { [weak self] in self?.app.rooms.waiting ?? [] }
    /// The call's page, which also draws the guests.
    lazy var pageView: () -> NSView? = { [weak self] in self?.app.call.page?.view }
    /// Tells the page where each guest goes in its view.
    lazy var placePage: ([String: CGRect]?, Bool) -> Void = { [weak self] in self?.app.call.place($0, round: $1) }
    /// Who has a place in the picture.
    lazy var cards: () -> [String] = { [weak self] in self?.app.call.cards ?? [] }
    /// There is a call, so there is a chat.
    lazy var inStream: () -> Bool = { [weak self] in self?.app.call.isOn == true }
    lazy var streamName: () -> String = { [weak self] in self?.app.call.room ?? "" }
    lazy var openStreamQuietly: () -> Bool = { [weak self] in self?.app.openStream(copies: false) == true }
    /// One mail with the link to all of them, in your mail app. false: why was said.
    lazy var mailLink: ([String]) -> Bool = { [weak self] people in
        guard let rooms = self?.app.rooms, let id = rooms.here else { return false }
        return rooms.mailLink(in: id, to: people)
    }
    /// Sending it through your site. nil: it can't go that way, so `mailLink` is it.
    lazy var siteMail: ([String]) -> (() async -> InviteMail.Outcome)? = { [weak self] people in
        guard let rooms = self?.app.rooms, let id = rooms.here else { return nil }
        return rooms.siteMail(in: id, to: people)
    }
    /// Everybody who is in the call.
    lazy var people: () -> [CallGuest] = { [weak self] in self?.app.call.guests ?? [] }
    lazy var removePerson: (String) -> Void = { [weak self] in self?.app.call.remove($0) }
    lazy var knockPictures: () -> [String: NSImage] = { [weak self] in self?.app.rooms.faces ?? [:] }
    var still: (Monitor) async -> CGImage? = { SnippetWindows.isOff ? nil : await ScreenCapture.still(of: $0.id, width: 440) }

    init(_ app: AppModel) {
        self.app = app
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }.store(in: &always)
        // The camera was turned off as the Mac went to sleep, and your face would be black.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification).sink { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.isOn { self.app.wakeToPresent() } }
        }.store(in: &always)
    }
    private var always: Set<AnyCancellable> = []

    var isOn: Bool { phase == .on }
    /// The one your face is on: the one the mouse is on, of those recorded.
    // A place for the controls is independent of permission to capture a display.
    private var controlDisplay: Monitor?
    var usesStudioSources: Bool { controlDisplay != nil }
    var monitor: Monitor? { followDisplay ?? controlDisplay ?? monitors.first { $0.id == mainID } ?? monitors.first }
    var isWatchingMouse: Bool { timer != nil }
    private func number(_ one: Monitor) -> Int { numbers[one.id] ?? 0 }
    private func source(_ one: Monitor) -> CardSource { .screen(number(one)) }
    private func under(_ at: CGPoint) -> Monitor? { monitors.first { NSMouseInRect(at, $0.frame, false) } }
    var isPaused: Bool { app.state == .paused }
    /// The last take is still being closed, so the next can't begin yet.
    var saving: Bool { app.state == .finishing || app.hasTake && !app.isTaking }
    /// Why Record on the pill waits, as the word it says then. nil: it can be clicked.
    var busy: String? { startingTake ? "Starting" : saving ? "Saving" : nil }
    /// The menu bar item while it is on: green while nothing records, orange when somebody is in the room and it doesn't,
    /// red with the time while it does, orange with the time when paused.
    var mark: (tint: NSColor, title: String, says: String) {
        guard app.isTaking else {
            return app.notRecording.isOn ? (.systemOrange, "Not recording", "Presenter mode with a guest, not recording") : (.systemGreen, "Presenting", "Presenter mode, not recording")
        }
        let time = SnippetPlaces.clock(seconds)
        return isPaused ? (.systemOrange, "Paused " + time, "Presenter mode, recording paused") : (.systemRed, time, "Presenter mode, recording")
    }
    var seconds: Double { app.clock.time }
    /// Your face floats while it is in the picture.
    var showsFace: Bool { isOn && app.scene.scene.shows(.me) }
    /// No camera, so your card would be black: it is in no layout.
    var faceless: Bool { app.cameraID == nil && !app.ownCard }
    /// You are left out of the view: there is no camera, or Hide My Face was picked.
    private var hides: Bool { hid || faceless }

    // MARK: A stream

    /// The Stream button was pressed: once the monitors are picked, people can join by a link.
    @Published var streams = false
    /// The monitor you are on, which is what guests see. nil: not presenting.
    var liveSource: CardSource? {
        guard isOn else { return nil }
        if sourceMode != nil {
            return app.scene.scene.shownCards.first(where: \.isScreen)
        }
        if usesStudioSources { return app.scene.shared.first { app.scene.scene.shows($0) } }
        return monitor.map(source)
    }
    /// The call's page is in a small window of Present's, not in OpenCam's own.
    var holdsCall: Bool { isAway }

    // MARK: Guests and the door

    /// Who has a circle beside yours, in the order they came.
    var guestIDs: [String] {
        let all = cards()
        return Array((all.isEmpty ? app.scene.linked : all).prefix(CallModel.mostCards))
    }
    var hasGuest: Bool { !guestIDs.isEmpty }
    /// The ones who aren't hidden. `row` has a circle for each.
    var seenGuests: [String] {
        if sourceMode != nil { return guestIDs.filter { app.scene.scene.shows(.guest($0)) } }
        return hiddenGuests.isEmpty ? guestIDs : guestIDs.filter { !hiddenGuests.contains($0) }
    }
    /// Under the mouse.
    func guestName(_ id: String) -> String { app.call.name(of: id) }
    private var guestCards: [CardSource] { seenGuests.map(CardSource.guest) }
    /// Everything there is to lay out, with everybody who has a place.
    private var inTake: [CardSource] {
        // Screens added beside are recorded, and not shown in presenter mode.
        let screens = usesStudioSources ? app.scene.shared : monitors.map(source), rest = app.scene.others.filter { if case .guest = $0 { false } else { true } }
        return [.me] + guestCards + rest + screens
    }

    // MARK: Source rail

    private enum SourceMode {
        case focused(CardSource)
        case pinned(CardSource)
        case following(CardSource?)
        case activeSpeaker(screen: CardSource)
    }

    @Published private var sourceMode: SourceMode?
    private var sourceLook: SceneLayout.Look?
    private var beforeRail: SceneLayout?
    private var speakerTimer: Timer?
    private var speaker = PresenterSpeaker()
    private var knownRailScreens: Set<CardSource> = []
    private var followDisplay: Monitor?
    private var followClickMonitor: Any?
    var windowForFollowClick: @MainActor (CGPoint) -> (CGWindowID, pid_t)? = { PresentModel.window(at: $0) }
    lazy var sourceForFollowWindow: @MainActor (CGWindowID, pid_t) -> CardSource? = { [weak self] id, pid in
        guard let self else { return nil }
        let captures = app.scene.shared.compactMap { source in self.app.scene.capture(of: source).map { (source, $0) } }
        return captures.first { $0.1.sharedWindowIDs.contains(id) }?.0
            ?? captures.first { $0.1.sharedProcessIDs.contains(pid) }?.0
    }
    private var peopleOnRail: [CardSource] { guestIDs.map(CardSource.guest) }
    private var configuredRailSources: [CardSource] {
        var all: [CardSource] = [.me]
        if app.scene.secondSize != nil || (app.secondID != nil && app.jobNow == .angle) { all.append(.camera2) }
        all += peopleOnRail + app.scene.shared
        if let desk = app.scene.filmed?.source { all.append(desk) }
        return all
    }

    private func ready(_ source: CardSource) -> Bool {
        switch source {
        case .me: return !faceless && (app.cameraOn || app.ownCard)
        case .camera2: return app.scene.secondSize != nil
        case let .guest(id): return people().first { $0.id == id }?.camera ?? guestIDs.contains(id)
        case .screen: return app.scene.size(of: source) != nil
        }
    }

    private var railReady: [CardSource] { configuredRailSources.filter(ready) }

    var sourceRail: [PresenterSource] {
        configuredRailSources.map { item in
            let name: String, icon: String
            switch item {
            case .me: (name, icon) = ("Camera", "video")
            case .camera2: (name, icon) = ("Camera 2", "video")
            case let .guest(id): (name, icon) = (guestName(id), "person")
            case .screen:
                name = monitors.first { source($0) == item }?.name ?? app.scene.screenName(item)
                icon = app.scene.filmedKinds[item]?.icon ?? "display"
            }
            let capture = PresenterSource.Status(app.sourceRecordingStatus(item))
            let status: PresenterSource.Status = ready(item) || capture == .offline ? capture : .waiting
            return PresenterSource(source: item, name: name, status: status, icon: icon, shown: app.scene.scene.shows(item))
        }
    }

    var focusedSource: CardSource? {
        switch sourceMode {
        case let .focused(source)?, let .pinned(source)?: source
        default: nil
        }
    }

    var pinnedSource: CardSource? {
        guard case let .pinned(source)? = sourceMode else { return nil }
        return source
    }

    var followingMe: Bool {
        if case .following? = sourceMode { return true }
        return false
    }

    var followedSource: CardSource? {
        guard case let .following(source)? = sourceMode else { return nil }
        return source
    }

    func pin(_ source: CardSource) {
        guard isOn, ready(source), configuredRailSources.contains(source) else { return }
        if beforeRail == nil { beforeRail = app.scene.scene }
        stopSpeaker()
        stopFollowing()
        sourceMode = pinnedSource == source ? .focused(source) : .pinned(source)
        applyRail(undoable: true)
        watchMouse()
        windows.sync()
    }

    func followMe() {
        guard isOn, !followingMe else { return }
        if beforeRail == nil { beforeRail = app.scene.scene }
        stopSpeaker()
        pending = nil
        let here = displayAt(mouse())
        let screen = here.flatMap(displaySource) ?? railScreen
        if let screen, let here, displaySource(here) == screen { putFollowControls(on: here) }
        sourceMode = .following(screen)
        applyRail(undoable: true)
        watchMouse()
        if !SnippetWindows.isOff {
            followClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                MainActor.assumeIsolated { self?.followClick() }
            }
        }
        windows.sync()
    }

    private func stopFollowing() {
        if let followClickMonitor { NSEvent.removeMonitor(followClickMonitor) }
        followClickMonitor = nil
        let moved = followDisplay
        followDisplay = nil
        if let moved, let monitor, moved.id != monitor.id {
            circle = spot(on: monitor)
            row = guestRow(on: monitor)
        }
        pending = nil
    }

    private func displayAt(_ point: CGPoint) -> Monitor? {
        there().first { NSMouseInRect(point, $0.frame, false) } ?? under(point)
    }

    private func displaySource(_ display: Monitor) -> CardSource? {
        if let one = monitors.first(where: { $0.id == display.id }), ready(source(one)) { return source(one) }
        return app.scene.shared.first { app.scene.capture(of: $0)?.monitorID == display.id }
    }

    static func window(at point: CGPoint) -> (CGWindowID, pid_t)? {
        guard let first = NSScreen.screens.first?.frame,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return nil }
        for window in windows {
            guard window[kCGWindowLayer] as? Int == 0, (window[kCGWindowAlpha] as? Double ?? 1) > 0.05,
                  let id = window[kCGWindowNumber] as? CGWindowID,
                  let pid = window[kCGWindowOwnerPID] as? pid_t, pid != getpid(),
                  let bounds = window[kCGWindowBounds] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  SnippetPlaces.flipped(rect, first: first).contains(point) else { continue }
            return (id, pid)
        }
        return nil
    }

    func followClick() {
        guard followingMe, !moving, !windows.isDragging else { return }
        let at = mouse()
        guard let display = displayAt(at) else { return }
        let target = windowForFollowClick(at).flatMap { id, pid in sourceForFollowWindow(id, pid) } ?? displaySource(display)
        if let target { follow(target, on: display) }
    }

    private func putFollowControls(on display: Monitor) {
        guard monitor?.id != display.id else { return }
        followDisplay = display
        if monitors.contains(where: { $0.id == display.id }) { mainID = display.id }
        circle = spot(on: display)
        row = guestRow(on: display)
    }

    private func follow(_ source: CardSource, on display: Monitor) {
        pending = nil
        let moved = monitor?.id != display.id
        putFollowControls(on: display)
        if followedSource != source {
            sourceMode = .following(source)
            applyRail(undoable: false)
        } else if moved {
            placeFace(step: false)
        }
        windows.sync()
    }

    var showingActiveSpeakerWithScreen: Bool {
        if case .activeSpeaker? = sourceMode { return true }
        return false
    }

    private var railScreen: CardSource? {
        let screens = railReady.filter { app.scene.shared.contains($0) }
        return focusedSource.flatMap { screens.contains($0) ? $0 : nil }
            ?? app.scene.scene.mainScreen.flatMap { screens.contains($0) ? $0 : nil }
            ?? screens.first
    }

    var canShowActiveSpeakerWithScreen: Bool {
        railScreen != nil && railReady.contains { $0 == .me || peopleOnRail.contains($0) }
    }

    func focus(_ source: CardSource) {
        guard isOn, ready(source), configuredRailSources.contains(source), focusedSource != source else { return }
        if beforeRail == nil { beforeRail = app.scene.scene }
        stopSpeaker()
        stopFollowing()
        sourceMode = .focused(source)
        applyRail(undoable: true)
        watchMouse()
    }

    func showAllSources() {
        guard isOn else { return }
        let old = beforeRail
        leaveRail()
        (hid, hiddenGuests) = (false, [])
        let there = railReady
        guard let first = there.first else { return }
        let screen = there.first(where: \.isScreen), scene = app.scene.scene, shape = app.scene.frame
        let next: SceneLayout
        if let old, Set(old.shownCards) == Set(there) { next = old }
        else {
            let layout: Arrangement
            switch there.filter(\.isScreen).count {
            case 0: layout = there.count > 2 ? .stage : .side
            case 1: layout = .stage
            default: layout = .monitors
            }
            next = railScene(scene, layout, there, main: screen ?? first, shape)
        }
        app.scene.step(next)
        if let monitor { row = guestRow(on: monitor) }
        shareAgain()
        windows.sync()
    }

    func showActiveSpeakerWithScreen() {
        guard isOn, canShowActiveSpeakerWithScreen, let screen = railScreen else { return }
        if beforeRail == nil { beforeRail = app.scene.scene }
        stopSpeaker()
        stopFollowing()
        sourceMode = .activeSpeaker(screen: screen)
        applyRail(undoable: true)
        watchMouse()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyRail(undoable: false) }
        }
        RunLoop.main.add(timer, forMode: .common)
        speakerTimer = timer
    }

    private func stopSpeaker() {
        speakerTimer?.invalidate()
        speakerTimer = nil
        speaker = PresenterSpeaker()
    }

    private func leaveRail() {
        stopSpeaker()
        stopFollowing()
        sourceMode = nil
        sourceLook = nil
        beforeRail = nil
        watchMouse()
    }

    /// Keep the named source first and visible even when other camera/screen cards arrive later.
    private func railScene(_ scene: SceneLayout, _ arrangement: Arrangement, _ there: [CardSource], main: CardSource, _ shape: FrameShape) -> SceneLayout {
        let has = [.me] + there.filter { $0 != .me }
        var new = scene.arranged(there.count == 1 ? .solo : arrangement, has: has, main: main, shape)
        if new.arrangement != nil {
            for source in has { new = new.with(source) { $0.hidden = there.contains(source) ? nil : true } }
        }
        return new
    }

    private func onlyPinnedOrFollowed(_ source: CardSource, in scene: SceneLayout, shape: FrameShape, withHost: Bool) -> SceneLayout {
        let floats = source.isScreen && withHost
        let has: [CardSource] = source == .me ? [.me] : [.me, source]
        let view = scene.arranged(floats ? .round : .solo, has: has, main: source, shape)
        return floats ? monitor.map { boxed(view, on: $0) } ?? view : view
    }

    private func applyRail(undoable: Bool) {
        guard isOn, let sourceMode else { return }
        let scene = app.scene.scene, shape = app.scene.frame, there = railReady
        let next: SceneLayout
        switch sourceMode {
        case let .focused(main):
            guard there.contains(main) else { return showAllSources() }
            let visible = there.filter { $0 == main || !hiddenPeople.contains($0) }
            next = railScene(scene, .speaker, visible, main: main, shape)
        case let .pinned(main):
            guard there.contains(main) else { return showAllSources() }
            next = onlyPinnedOrFollowed(main, in: scene, shape: shape, withHost: there.contains(.me))
        case let .following(screen):
            let target = screen.flatMap { there.contains($0) ? $0 : nil } ?? railScreen
            if target != screen { self.sourceMode = .following(target) }
            guard let target else {
                useRail(scene.inMode(.camera, shape), undoable: undoable)
                return
            }
            next = onlyPinnedOrFollowed(target, in: scene, shape: shape, withHost: there.contains(.me))
        case let .activeSpeaker(screen):
            guard there.contains(screen) else { return showAllSources() }
            let guests = people()
            let eligible = there.filter { $0 == .me || peopleOnRail.contains($0) }
            let levels: [(CardSource, Float)] = eligible.map { one in
                if case let .guest(id) = one {
                    return (one, guests.first { $0.id == id }?.mic == true ? app.call.meter(of: id).rms : -100)
                }
                return (one, app.muted ? -100 : app.meter.rms)
            }
            let face = speaker.pick(from: levels, at: now())
            let available = [.me, screen] + eligible.filter { $0 != .me }
            let new = scene.arranged(face == nil ? .solo : .round, has: available, main: screen, shape)
            next = available.filter { $0 != screen }.reduce(new) { scene, source in
                scene.with(source) { $0.hidden = source == face ? nil : true }
            }
        }
        useRail(next, undoable: undoable)
    }

    private func useRail(_ next: SceneLayout, undoable: Bool) {
        let current = app.scene.scene
        sourceLook = next.look
        guard next.look != current.look else { return }
        if undoable { app.scene.step(next) } else { app.scene.arrange(next) }
        if let monitor { row = guestRow(on: monitor) }
        shareAgain()
        windows.sync()
    }

    private func railSourcesChanged(screens: Bool = false) {
        guard isOn else { return }
        if screens {
            let shared = app.scene.shared
            let added = shared.last { !knownRailScreens.contains($0) }
            let hadSource = !knownRailScreens.isEmpty
            knownRailScreens = Set(shared)
            if usesStudioSources, hadSource, shared.isEmpty { back(); return }
            if let added, !moving, adding == nil, (usesStudioSources || !monitors.map(source).contains(added)), pinnedSource == nil, !followingMe {
                focus(added)
                return
            }
        }
        if sourceMode != nil { applyRail(undoable: false) }
        windows.sync()
    }

    /// What the small card near your face says.
    enum Door: Equatable {
        /// May the recording end? It goes on meanwhile.
        case ending(EndQuestion)
        case knock(CallKnock, more: Int, letting: Bool)
        case copied
        /// What became of the take that ended.
        case done(String)
        case cant(String)
        /// Once, the first time: the pill can be moved.
        case tip
        /// Somebody came in: a recording started by itself, or nothing is recorded, which stays until something is done about it.
        case guest(NotRecording.Notice)
        /// What a guest wrote, while the chat is closed.
        case message(from: String, name: String, text: String)
    }

    var door: Door? {
        guard isOn else { return nil }
        if let asked = app.ending { return asked.why == .session ? nil : .ending(asked) }
        let all = knocks()
        if let one = all.first { return .knock(one, more: all.count - 1, letting: app.rooms.letting[one.id] != nil) }
        // What is up for a few seconds goes first, as this one stays. A message waits behind it: the chat's button counts it.
        if let said = app.notRecording.notice {
            if case .message? = notice { return .guest(said) }
            return notice ?? .guest(said)
        }
        return notice
    }

    /// The button on your face, and the menu: a stream is opened, or its link is copied again.
    func invite() {
        if isStreaming() { copyStreamLink() } else if !openStream(true) { return say(.cant(app.problem ?? "The room could not be opened.")) }
        linkCopied()
    }

    /// Said for a few seconds, as the window that would say it is hidden.
    func linkCopied() { say(.copied) }

    /// By the pill, for a few seconds.
    func say(_ what: Door) {
        guard isOn else { return }
        notice = what
        windows.sync()
        noticeEnds?.cancel()
        noticeEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.noticeFor ?? 0))
            guard let self, !Task.isCancelled else { return }
            (notice, panelCopied) = (nil, false)
            windows.sync()
        }
    }

    // MARK: The pill

    /// The chevron, and the menu.
    func setOpen(_ new: PillOpen) {
        guard isOn, new != pillOpen else { return }
        if pillOpen == .all { closeMail() }
        windows.releaseKeys()
        pillOpen = new
        windows.sync()
    }

    /// The chat is open, so its last message needn't be said by the pill.
    func forgetMessage() { if case .message? = notice { notice = nil } }

    func toggleControls() { setOpen(pillOpen == .all ? .none : .all) }

    /// A click somewhere else.
    func clickedAway() { if pillOpen == .all { setOpen(.none) } }

    /// Where it was dragged to, on whichever monitor it is. nil: by your face, and it goes along with it.
    var pillPlace: PillPlaces.Place? {
        get { (store.array(forKey: "presentPillPlace") as? [Double]).flatMap { $0.count == 2 ? .init(x: $0[0], y: $0[1]) : nil } }
        set { store.set(newValue.map { [$0.x, $0.y] }, forKey: "presentPillPlace") }
    }
    /// Where it is while the mouse has it.
    private(set) var pillDrag: CGRect?

    func pillMoved(to new: CGRect) {
        guard isAway, new != windows.pillRect else { return }
        // Moved, so nobody has to say that it can be.
        store.set(true, forKey: Self.tipKey)
        if case .tip? = notice { notice = nil }
        pillDrag = new
        windows.placeControls()
    }

    /// The mouse let go of it. On another recorded monitor, that one is the main one now, as with your face. Past an edge it is at the edge.
    private func pillDropped() {
        guard let at = pillDrag else { return }
        pillDrag = nil
        guard let monitor else { return }
        let other = under(CGPoint(x: at.midX, y: at.midY)).flatMap { $0.id == monitor.id || !isOn || moving ? nil : $0 }
        // Near its place at your face, it is there again, right in the middle, and goes along.
        let home = PillPlaces.pill(at.size, face: PillPlaces.over(circle, in: monitor.room, of: monitor.frame), guests: seenGuests.isEmpty ? [] : row.circles, in: monitor.room)
        if other == nil, PillPlaces.isNear(at, home) { return putPill(nil) }
        pillPlace = PillPlaces.place(of: at, in: (other ?? monitor).room)
        if let other { turn(to: other) }
    }

    /// Picked in a menu. nil: by your face again.
    func putPill(_ place: PillPlaces.Place?) {
        pillPlace = place
        if let monitor {
            let kept = roomy(circle, on: monitor)
            if kept != circle {
                circle = kept
                row = guestRow(on: monitor)
                placeFace()
            }
        }
        windows.sync()
    }

    /// While the pill is at your face, your face leaves the room for it: under it, in the middle. A pill of its own place asks for none.
    /// A little ball goes anywhere, and the pill goes over or beside it.
    private func roomy(_ face: CGRect, on m: Monitor) -> CGRect { pillPlace == nil && !isBall(.me) ? PillPlaces.over(face, in: m.room, of: m.frame) : face }

    static let tipKey = "presentPillTip"
    lazy var tellsTip: () -> Bool = { [weak self] in !SnippetWindows.isOff && self?.store.bool(forKey: PresentModel.tipKey) == false }

    // MARK: Views

    /// The one picked last. A new take that is presented starts with it.
    var view: PresentView { store.string(forKey: "presentView").flatMap(PresentView.init) ?? .over }

    /// The one the layout is now, also when a key picked it. nil: none of them.
    var shownView: PresentView? {
        let now = app.scene.scene, there = inTake, shown = now.shownCards.filter { there.contains($0) }
        let screen = shown.contains(where: \.isScreen), guests = guestCards
        // Everybody, and no screen.
        let us = !screen && !guests.isEmpty && shown.contains(.me) && guests.allSatisfy(shown.contains)
        switch now.arrangement {
        case .round?, .monitors?, .staggered?: return screen ? .over : nil
        case .beside?: return screen ? .beside : nil
        case .stage?: return screen ? .above : us ? .people : nil
        case .side?: return us ? .people : nil
        case .solo?: return screen && shown.count == 1 ? .screen : nil
        case nil: return now.mode == .camera && guests.isEmpty ? .people : nil
        default: return nil
        }
    }

    /// Also in the middle of a take.
    func setView(_ new: PresentView) {
        guard !usesStudioSources else { return }
        leaveRail()
        objectWillChange.send()
        store.set(new.rawValue, forKey: "presentView")
        guard isOn, let monitor else { return }
        (last, hid) = (new, false)
        app.scene.use(shown(new, on: monitor))
        windows.sync()
    }

    // The display hosting the controls is not a capture. Keep Studio's real cards and layout.
    private func readStudioFaces() {
        let hidden = app.scene.hiddenPeople
        hid = hidden.contains(.me)
        hiddenGuests = Set(guestIDs.filter { hidden.contains(.guest($0)) })
    }

    private func updateStudioFaces(_ change: (SceneModel) -> Void) {
        guard let monitor else { return }
        change(app.scene)
        readStudioFaces()
        row = guestRow(on: monitor)
        windows.sync()
    }

    /// A guest came or went: the view is laid out again, with their circles in place.
    func guestsChanged() {
        guard isOn, let monitor else { return }
        // Whoever left and comes back is seen again.
        if usesStudioSources { readStudioFaces() } else { hiddenGuests.formIntersection(guestIDs) }
        row = guestRow(on: monitor)
        if sourceMode != nil {
            applyRail(undoable: false)
            windows.sync()
            return
        }
        if usesStudioSources { windows.sync(); return }
        let want = hid ? view == .screen ? .over : view : faceless ? view : last ?? view
        app.scene.arrange(shown(want, on: monitor))
        windows.sync()
    }

    /// Without you, and with whoever else is there where they were.
    private func hidingFace(_ layout: SceneLayout, on monitor: Monitor, among all: [Monitor]? = nil) -> SceneLayout {
        let has = inTake.filter { !$0.isScreen } + (all ?? monitors).map(source)
        return boxed(layout.hiding(.me, has: has, app.scene.frame), on: monitor, among: all)
    }

    /// The view as it is shown: without you while you are left out.
    private func shown(_ view: PresentView, on main: Monitor, among all: [Monitor]? = nil, way: MonitorWay? = nil) -> SceneLayout {
        guard hides else { return layout(view, on: main, among: all, way: way) }
        // People, with nobody but you and no camera, would be a black picture.
        let want = faceless && view == .people && !hasGuest ? .over : view
        return hidingFace(layout(want, on: main, among: all, way: way), on: main, among: all)
    }

    // MARK: Starting

    /// What is in the way of it, in one line. nil: nothing.
    var inTheWay: String? {
        if SnippetModel.shared.isOn { return "OpenCam is recording your screen. Stop that first, then turn on presenter mode." }
        if app.inLobby { return "Enter a room first, then turn on presenter mode." }
        if app.over != nil { return "You're recording into a take. Finish that first, then turn on presenter mode." }
        if app.state == .finishing || app.hasTake && !app.isTaking { return "Your last take is still being saved. Try again in a moment." }
        return nil
    }

    /// Open Presenter only for a source already chosen in the screen picker.
    func requestPresenter() {
        if isOn { back(); return }
        guard phase == .off else { return }
        if let why = inTheWay { app.problem = why; return }
        guard !app.scene.shared.isEmpty else {
            app.problem = "Use Add screen to choose a source before turning on Presenter mode."
            return
        }
        choosing = true
    }

    var additionalShares: [CardSource] {
        let managed = Set(monitors.map(source))
        return app.scene.shared.filter { !managed.contains($0) }
    }

    /// The button, and the keys from any app.
    func toggle() {
        switch phase {
        case .on: back()
        case .off:
            if let why = inTheWay { app.problem = why; return }
            streams = false
            offer()
            choosing = true
        case .starting: break
        }
    }

    /// Keep existing captures by identity. Never capture the display just to host the pill.
    func useStudioSources(_ selected: Set<CardSource>, addScreen: Bool = false) {
        guard phase == .off, let host = there().first else { return }
        if let why = inTheWay { app.problem = why; return }
        choosing = false
        phase = .starting
        work = Task {
            await returning?.value
            // A display retained from a camera-less take now belongs to Studio.
            if holds { (before, numbers, took, holds, takeEnds) = (nil, [:], false, false, nil) }
            for source in app.scene.shared where !selected.contains(source) { app.scene.remove(source) }
            controlDisplay = host
            readStudioFaces()
            balls = Set(app.scene.scene.balls.filter { $0 == .me || guestCards.contains($0) })
            circle = spot(on: host)
            row = guestRow(on: host)
            app.scene.presenting = true
            if !app.isTaking { app.wakeToPresent() }
            leave([], addScreen: addScreen)
            begin()
        }
    }

    /// On. The same monitors as the last time, without asking, while all of them are connected.
    func press(streams: Bool = false) {
        guard phase == .off, isFree() else { return }
        self.streams = streams
        let all = there()
        if !streams, all.count > 1, hasLastUsed(all) { return start(on: all.filter { lastUsed.contains($0.id) }) }
        offer()
        guard choices.count > 1 else {
            if let one = choices.first { start(on: one) } else { app.problem = "OpenCam can't find a monitor for presenter mode." }
            return
        }
        choosing = true
    }

    /// The list again, to pick other ones.
    func choose() {
        guard phase == .off, isFree() else { return }
        streams = false
        offer()
        if choices.count > 1 { choosing = true }
    }

    private var lastUsed: Set<CGDirectDisplayID> { Set((store.array(forKey: "presentMonitors") as? [Int] ?? []).map { CGDirectDisplayID($0) }) }
    /// The ones of the last time are picked and all of them are connected.
    func hasLastUsed(_ there: [Monitor]) -> Bool {
        let last = lastUsed
        return !last.isEmpty && last.isSubset(of: there.map(\.id))
    }

    /// The monitors there are, ticked as the last time, with a picture of each when there are several: for the list and the invite.
    func offer() {
        choices = there()
        // The same ones as the last time, so it's two clicks.
        ticked = lastUsed.intersection(choices.map(\.id))
        if ticked.isEmpty, let first = choices.first { ticked = [first.id] }
        pictures.removeAll()
        guard isAllowed() else { return }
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
        leaveRail()
        objectWillChange.send()
        store.set(new.rawValue, forKey: "presentWay")
        guard isOn, monitors.count > 1, let monitor else { return }
        let scene = app.scene, now = scene.scene
        guard now.way != new else { return }
        let camera = size
        var next = now.showing(new, has: inTake, scene.frame, in: camera) { scene.size(of: $0) ?? camera }
        // A layout without a monitor in it has no way of its own: it is laid out as at the start.
        if next == now { next = layout(.over, on: monitor, way: new) }
        if hides { next = hidingFace(next, on: monitor) }
        scene.use(next)
    }

    private func isFree() -> Bool {
        if let why = inTheWay { app.problem = why; return false }
        guard !isAllowed() else { return true }
        app.problem = "macOS doesn't let OpenCam record your screen yet. Turn it on in the list, then turn on presenter mode again."
        SnippetModel.shared.askPermission { [weak self] in
            self?.app.problem = nil
            self?.app.show("You can turn on presenter mode now")
        }
        return false
    }

    func start(on one: Monitor) { start(on: [one]) }

    /// The window stays until the monitors are in the take, so a failure is said where the person is looking.
    /// In the order given they are `screen`, then the ones recorded beside it.
    /// `copies`: a stream puts its link on the clipboard. Not when the invite copied or mailed it already.
    func start(on chosen: [Monitor], copies: Bool = true) {
        let wantsStream = streams
        choosing = false
        streams = false
        guard phase == .off, let first = chosen.first, isFree() else { return }
        store.set(chosen.map { Int($0.id) }, forKey: "presentMonitors")
        phase = .starting
        let had = app.isTaking
        // Left in the take when it was turned off, beside `screen`: not needed once these are shared.
        let spare = holds ? numbers.values.filter { $0 != 0 } : []
        work = Task {
            // What was there is noted once it is back from the last time.
            await returning?.value
            // Who is hidden or a little ball in the Studio is that here too.
            hid = app.scene.hiddenPeople.contains(.me)
            hiddenGuests = Set(app.scene.hiddenPeople.compactMap { if case let .guest(id) = $0 { id } else { nil } })
            balls = Set(app.scene.scene.balls.filter { $0 == .me || guestCards.contains($0) })
            if !holds { before = Before(layout: app.scene.scene, screen: keep(), others: app.scene.others, sound: app.scene.wantsSound) }
            let main = chosen.count > 1 ? chosen.first { NSMouseInRect(mouse(), $0.frame, false) } ?? first : first
            numbers = [first.id: 0]
            mainID = main.id
            // The ones beside it first, so all are there when the first comes and lays them out.
            for one in chosen.dropFirst() {
                do { numbers[one.id] = try await app.scene.addMonitor { try await shareMore(one.id, $0) } }
                catch { return fail("OpenCam could not record \(one.name): \(error.localizedDescription)") }
            }
            circle = spot(on: main)
            row = guestRow(on: main)
            app.scene.expect(shown(view, on: main, among: chosen))
            // Noted with the layout that comes with the monitor.
            app.scene.presenting = true
            took = true
            do { try await share(first.id) } catch { return fail("OpenCam could not record that monitor: \(error.localizedDescription)") }
            // Stopped by hand meanwhile: that is what the person wants.
            if had, !app.isTaking { return fail(nil) }
            // The room is opened while the window is still there. When it can't be, why is said there, and nothing starts: a stream is what was asked for.
            let opened = wantsStream && openStream(copies)
            if wantsStream, !opened { return fail(app.problem ?? "The room could not be opened. Try again.") }
            for n in spare { app.scene.removeMonitor(n) }
            if !had {
                // Opening the room can lay out the Studio's own again.
                if opened { app.scene.arrange(shown(view, on: main, among: chosen)) }
                // Your face floats, so the camera comes on. Nothing is recorded.
                app.wakeToPresent()
            }
            // The window goes now. A camera that is warming up is not waited for.
            leave(chosen)
            guard app.scene.screenSize != nil else { return fail(Self.lost(first, there(), faceless: faceless, taking: app.isTaking)) }
            begin()
            if opened, copies { linkCopied() } else if door == nil, tellsTip() {
                store.set(true, forKey: Self.tipKey)
                say(.tip)
            }
        }
    }

    /// OpenCam's window goes, and the rims and the pill show, also before the take has begun.
    private func leave(_ chosen: [Monitor], addScreen: Bool = false) {
        monitors = chosen
        (isAway, keepsOpen) = (true, true)
        pillOpen = .none
        seenLine = app.call.chat.lines.last?.id
        windows.sync()
        windows.hideMain(addScreen: addScreen)
    }

    /// The window is on its way back. Its last small window closes a moment before the big one is up.
    private func letQuit() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in if self?.isAway == false { self?.keepsOpen = false } }
    }

    /// Record on the pill, and its key: a take begins the way Record's does. When it can't, presenter mode stays on and says why.
    func record() {
        guard isOn, !app.isTaking, busy == nil else { return }
        startingTake = true
        (notice, app.problem) = (nil, nil)
        // With no camera to wait for, a black picture the size of the screen stands in for it, so an export is not made smaller.
        if faceless, let size = app.scene.screenSize ?? monitor.flatMap({ app.scene.size(of: source($0)) }) { app.engine.goWithoutCamera(size) }
        app.recordNew()
        if app.isTaking { return began() }
        windows.sync()
        starting = Task { [weak self] in
            await self?.started()
            if !Task.isCancelled { self?.began() }
        }
    }

    /// Record, as a person presses it: not when it is the second click of a double one on End.
    func pressRecord() { if !app.isSamePress { record() } }

    private func began() {
        (startingTake, starting) = (false, nil)
        guard isOn else { return }
        if app.isTaking {
            if faceless { say(.cant("No camera is connected, so only your screen and your voice are recorded.")) }
        } else {
            app.engine.goWithoutCamera(nil)
            let why = app.problem ?? "The recording could not start. Try again."
            app.problem = nil
            // With a guest here it stays, with Record beside it.
            if !app.notRecording.failed(why) { say(.cant(why)) }
        }
        windows.sync()
        menu.changed()
        checkRoom()
    }

    /// The take that hasn't begun is taken back: with no camera, the black picture that stands in for it is only for presenter mode.
    func stopStarting() {
        starting?.cancel()
        (startingTake, starting) = (false, nil)
        if app.warming { app.stopWarming() }
        app.engine.goWithoutCamera(nil)
        windows.sync()
    }

    /// The camera can take some seconds. When it doesn't come, Record says why itself.
    private func started() async {
        while !app.isTaking, app.warming { try? await Task.sleep(for: .milliseconds(50)) }
        for _ in 0..<20 where !app.isTaking && app.problem == nil { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func fail(_ why: String?) {
        app.scene.expect(nil)
        app.engine.goWithoutCamera(nil)
        phase = .off
        (hid, hiddenGuests, balls) = (false, [], [])
        if isAway {
            (isAway, monitors, pillDrag) = (false, [], nil)
            windows.sync()
            letQuit()
        }
        if let why { app.problem = why }
        giveBack(keeping: holds && app.isTaking)
    }

    /// Takes the monitors of presenter mode out of the take, and puts back what was there. Screens added beside stayed in it all along.
    /// `keeping`: the take has no camera and goes on, so its first monitor stays, or the rest of it would be black.
    /// What was shared with Add screen before comes back all the same.
    private func giveBack(keeping: Bool = false) {
        if keeping, let was = before, was.screen == nil, let kept = numbers.values.sorted().first(where: { app.scene.size(of: .screen($0)) != nil }) {
            return hold(.screen(kept), was)
        }
        (holds, takeEnds) = (false, nil)
        let was = before, ours = numbers.values.filter { $0 != 0 }, screen = app.scene.screenSize != nil, took = took
        (before, numbers, self.took) = (nil, [:], false)
        // Something to share again: the mark stays on the monitor's picture until that has come.
        let again = took ? was?.screen : nil
        if again == nil { app.scene.presenting = false }
        for n in ours { app.scene.removeMonitor(n) }
        guard let was else { return }
        guard let again else {
            if took, screen { unshare() }
            return lay(was)
        }
        app.scene.expect(restored(was))
        app.scene.presenting = false
        returning = Task {
            do {
                try await again()
                if app.scene.wantsSound != was.sound { app.scene.toggleSound() }
            } catch {
                app.scene.expect(nil)
                unshare()
                lay(was)
                app.problem = "OpenCam could not share your screen again: \(error.localizedDescription)" + (app.isTaking ? " Your take goes on without it." : "")
            }
        }
    }

    /// Leaves one monitor in the picture, and the rest goes. The others are given back when the take ends.
    private func hold(_ one: CardSource, _ was: Before) {
        for n in numbers.values where n != 0 && .screen(n) != one { app.scene.removeMonitor(n) }
        numbers = numbers.filter { .screen($0.value) == one }
        app.scene.presenting = false
        let has = app.scene.sources
        app.scene.arrange(restored(was).showing(one, has: has, app.scene.frame).hiding(.me, has: has, app.scene.frame))
        holds = true
        takeEnds = app.$state.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.phase == .off, !self.app.isTaking { self.giveBack() } }
        }
    }

    private func lay(_ was: Before) { app.scene.arrange(restored(was)) }

    /// The layout from before, with whoever came meanwhile in it too.
    private func restored(_ was: Before) -> SceneLayout {
        var new = was.layout
        for one in app.scene.others where !was.others.contains(one) { new = new.showing(one, has: app.scene.sources, app.scene.frame) }
        return new
    }

    private func begin() {
        knownRailScreens = Set(app.scene.shared)
        phase = .on
        last = view
        (holds, takeEnds) = (false, nil)
        (hadRoom, hadCall) = (app.rooms.here != nil, app.call.isLive)
        menu.present = self
        // Values are sent just before they change, so each is looked at a moment later.
        func watch<T>(_ what: Published<T>.Publisher, _ act: @escaping @MainActor (PresentModel) -> Void) {
            what.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
                MainActor.assumeIsolated { if let self, self.isOn { act(self) } }
            }.store(in: &watching)
        }
        watch(app.$state) { $0.stateChanged() }
        watch(app.$muted) { $0.windows.sync() }
        watch(app.$cameraOn) { $0.railSourcesChanged() }
        watch(app.scene.$secondSize) { $0.railSourcesChanged() }
        watch(app.clock.$time) { $0.menu.tick() }
        watch(app.scene.$screenSize) { $0.screensStopped(); $0.railSourcesChanged(screens: true) }
        watch(app.scene.$monitorSizes) { $0.screensStopped(); $0.railSourcesChanged(screens: true) }
        watch(app.scene.$cards) { $0.layoutChanged() }
        // Picked in a menu of OpenCam's, or undone.
        watch(app.scene.$faces) { $0.reshape() }
        watch(app.scene.$mode) { $0.layoutChanged() }
        // The layouts hear of a guest first, and lay out their own way. This comes after.
        watch(app.scene.$others) { $0.guestsChanged() }
        watch(app.call.$phase) { $0.callChanged() }
        watch(app.call.$state) { $0.callChanged() }
        watch(app.call.$shown) { $0.callChanged() }
        watch(app.call.$cards) { $0.guestsChanged() }
        watch(app.call.chat.$lines) { $0.chatChanged() }
        watch(app.call.chat.$unread) { $0.chatChanged() }
        watch(app.call.$phase) { $0.checkRoom() }
        watch(app.rooms.$here) {
            $0.checkRoom()
            guard $0.isOn, $0.app.rooms.here != nil else { return }
            if $0.quietOpening { $0.quietOpening = false } else { $0.linkCopied() }
        }
        app.rooms.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.isOn { self.windows.sync() } }
        }.store(in: &watching)
        app.notRecording.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isOn else { return }
                self.windows.sync()
                self.menu.changed()
            }
        }.store(in: &watching)
        app.scene.preferred = { [weak self] in
            guard let self, let on = under(mouse()) else { return nil }
            return source(on)
        }
        if !usesStudioSources, let monitor {
            row = guestRow(on: monitor)
            // Somebody came while it was starting.
            // Also a camera that came, or one that isn't there, since the layout was made.
            if hasGuest || !app.scene.others.isEmpty || app.scene.scene.shows(.me) == faceless { app.scene.arrange(shown(view, on: monitor)) }
        }
        app.scene.onArranged?()
        pen.start()
        windows.sync()
        watchMouse()
        // One may have stopped while the camera was starting.
        screensStopped()
        shareAgain()
    }

    /// The call opened, closed, or somebody is in it: the guest's window follows.
    private func callChanged() {
        if sourceMode != nil { applyRail(undoable: false) }
        if let monitor { row = guestRow(on: monitor) }
        windows.sync()
    }

    // MARK: While it's on

    func togglePause() { app.pressPause() }
    /// The key for record, as everywhere. In a room it records, pauses and goes on. By yourself it starts, and asks before it stops.
    func recordKey() { if app.isTaking { app.recordKey() } else { pressRecord() } }
    /// Alone the take ends, and the window comes back as soon as it has. In a room it asks.
    func stop() { app.end(.stop) }
    /// Asks. Then the take goes to the Trash, and the window comes back and offers to put it back.
    func cancel() { app.end(.cancel) }

    /// OpenCam is back, and a take that runs goes on, without the monitor.
    func back(_ why: String? = nil) {
        guard isOn else { return }
        // Record was pressed, so with a camera the take begins all the same, in OpenCam's window.
        if startingTake, faceless || why != nil { stopStarting() }
        end()
        if let why { app.problem = why }
    }

    private func end() {
        phase = .off
        leaveRail()
        app.scene.closePicker()
        isAway = false
        pillDropped()
        // The menu bar's Present sets nothing, so it must not find the last stream's wish.
        streams = false
        watching = []
        monitors = []
        controlDisplay = nil
        noticeEnds?.cancel()
        guestCenters.removeAll()
        (notice, last, hid, hiddenGuests, balls, dragged) = (nil, nil, false, [], [], nil)
        closeMail()
        mailTurn += 1
        mailSending = false
        (pillOpen, seenLine) = (.none, nil)
        (panelCopied, mailSent, quietOpening, panelPictures) = (false, false, false, [:])
        adding = nil
        addTurn += 1
        starting?.cancel()
        (startingTake, starting, hadRoom, hadCall) = (false, nil, false, false)
        watchMouse()
        app.scene.preferred = nil
        pen.end()
        windows.sync()
        menu.present = nil
        giveBack(keeping: faceless && app.isTaking)
        shareAgain()
        letQuit()
    }

    private func stateChanged() {
        // Alone, the window comes back as the take ends. In a room the people are still there, so it stays on.
        guard app.isTaking || app.rooms.here != nil else { return end() }
        windows.sync()
        menu.changed()
    }

    /// The take that ended is saved. `words` says what became of it. In a room presenter mode is still on;
    /// when something went wrong, or the room is gone, OpenCam comes back.
    func takeSaved(_ words: String) {
        guard isOn, !app.isTaking else { return }
        guard app.problem == nil, app.rooms.here != nil else { return end() }
        say(.done(words))
        menu.changed()
        checkRoom()
    }

    /// The room was left or closed, or its call ended, with nothing recording: the window must not stay hidden with nobody there.
    private func checkRoom() {
        guard isOn else { return }
        if app.rooms.here != nil { hadRoom = true }
        if app.call.isLive { hadCall = true }
        guard !app.hasTake, !app.isTaking, !startingTake else { return }
        if hadRoom && app.rooms.here == nil || hadCall && !app.call.isLive { end() }
    }

    /// A monitor's picture stopped. With others left the take goes on with them. With none, OpenCam comes back.
    private func screensStopped() {
        guard isOn, !moving else { return }
        let lost = monitors.filter { app.scene.size(of: source($0)) == nil }
        guard let first = lost.first else { return }
        let now = there()
        let taking = app.isTaking
        guard lost.count < monitors.count else { return back(Self.lost(first, now, faceless: faceless, taking: taking)) }
        let why = lost.map { Self.dropped($0, now, taking: taking) }.joined(separator: " ")
        // With no take the window stays away, so it is said by the pill.
        if taking { app.problem = why } else { say(.cant(why)) }
        leaveOut(lost)
        laidAgain()
    }

    private func leaveOut(_ lost: [Monitor]) {
        let was = monitor
        monitors.removeAll { one in lost.contains { $0.id == one.id } }
        for one in lost { numbers[one.id] = nil }
        pending = nil
        if let was, lost.contains(where: { $0.id == was.id }), let next = under(mouse()) ?? monitors.first {
            mainID = next.id
            circle = spot(on: next)
            row = guestRow(on: next)
        }
    }

    private func laidAgain() {
        // A layout with a card less starts its places anew, so your face is put back where it is.
        let layout = app.scene.scene
        if let monitor, layout.floats || !balls.isEmpty { app.scene.arrange(boxed(layout, on: monitor)) }
        windows.sync()
        watchMouse()
        shareAgain()
    }

    static func lost(_ one: Monitor, _ there: [Monitor], faceless: Bool = false, taking: Bool = true) -> String {
        let after = taking ? "Your take goes on with \(faceless ? "only your voice" : "just you")." : "Presenter mode is off."
        return (there.contains { $0.id == one.id } ? "macOS stopped sharing your monitor. " : "\(one.name) was unplugged. ") + after
    }

    /// One of several.
    static func dropped(_ one: Monitor, _ there: [Monitor], taking: Bool = true) -> String {
        let after = taking ? "Your take goes on without it." : "Presenter mode goes on without it."
        return (there.contains { $0.id == one.id } ? "macOS stopped sharing \(one.name). " : "\(one.name) was unplugged. ") + after
    }

    /// One was plugged in, taken out or changed. One that comes back is not added again by itself.
    func screensChanged() {
        let now = there()
        if choosing || app.invite.isOpen {
            choices = now
            ticked.formIntersection(now.map(\.id))
        }
        let previousFollowDisplay = followDisplay
        if let previousFollowDisplay { followDisplay = now.first { $0.id == previousFollowDisplay.id } }
        if isOn, let host = controlDisplay {
            guard let next = now.first(where: { $0.id == host.id }) ?? now.first else { return back() }
            controlDisplay = next
            let display = followDisplay ?? next
            circle = spot(on: display)
            row = guestRow(on: display)
            windows.sync()
            return
        }
        guard isOn, !moving, let first = monitors.first else { return }
        let gone = monitors.filter { one in !now.contains { $0.id == one.id } }
        guard gone.count < monitors.count else { return back(Self.lost(monitor ?? first, now, faceless: faceless, taking: app.isTaking)) }
        for one in gone {
            if number(one) == 0 { unshare() } else { app.scene.removeMonitor(number(one)) }
        }
        if !gone.isEmpty { screensStopped() }
        var changed = previousFollowDisplay != followDisplay
        for i in monitors.indices {
            guard let same = now.first(where: { $0.id == monitors[i].id }), same != monitors[i] else { continue }
            monitors[i] = same
            changed = true
        }
        // What is open lists what is connected.
        guard changed, let monitor else { return windows.sync() }
        circle = spot(on: monitor)
        row = guestRow(on: monitor)
        windows.sync()
        placeFace()
    }

    // MARK: Screens on and off

    /// One monitor into the take that is going on, or out of it, in the same files. The last one stays.
    func turn(_ one: Monitor, on: Bool) {
        guard isOn, !usesStudioSources, !moving, adding == nil else { return }
        if on { add(one) } else { remove(one) }
    }

    private func add(_ one: Monitor) {
        guard !monitors.contains(where: { $0.id == one.id }), there().contains(where: { $0.id == one.id }) else { return }
        adding = one.id
        addTurn += 1
        let turn = addTurn
        windows.sync()
        work = Task {
            var capture: ScreenCapture?, number: Int?, failed: String?
            do {
                number = try await app.scene.addMonitor {
                    capture = $0
                    try await shareMore(one.id, $0)
                }
            } catch { failed = error.localizedDescription }
            // Back to OpenCam or Stop meanwhile: that is what the person wants.
            guard turn == addTurn, isOn else {
                capture?.stop()
                if let number, app.scene.monitors[number] === capture { app.scene.removeMonitor(number) }
                return
            }
            adding = nil
            if failed == nil, number.flatMap({ app.scene.size(of: .screen($0)) }) == nil || !there().contains(where: { $0.id == one.id }) {
                failed = "It is not there any more."
                if let number { app.scene.removeMonitor(number) }
            }
            if let failed { return say(.cant("OpenCam could not record \(one.name): \(failed) \(app.isTaking ? "Your take goes on" : "Presenter mode goes on") without it.")) }
            guard let number else { return }
            monitors.append(one)
            numbers[one.id] = number
            if pinnedSource == nil, !followingMe {
                if sourceMode == nil, way != .follow, let monitor, let view = shownView {
                    // Adding a display must respect a deliberately chosen multi-monitor layout.
                    let choice = view == .screen && (hid || faceless && !hasGuest) ? .over : view
                    app.scene.arrange(shown(choice, on: monitor, way: way))
                } else {
                    focus(.screen(number))
                }
            }
            if let monitor { row = guestRow(on: monitor) }
            rememberMonitors()
            windows.sync()
            watchMouse()
            shareAgain()
        }
    }

    private func remove(_ one: Monitor) {
        guard monitors.count > 1, let same = monitors.first(where: { $0.id == one.id }) else { return }
        let n = number(same)
        // Out of the list first, so its picture stopping is not taken for one that was lost.
        leaveOut([same])
        if n == 0 { unshare() } else { app.scene.removeMonitor(n) }
        rememberMonitors()
        laidAgain()
    }

    private func rememberMonitors() { store.set(monitors.map { Int($0.id) }, forKey: "presentMonitors") }

    /// The take goes on, on this one. Only with one monitor in it.
    func move(to new: Monitor) {
        guard isOn, !moving, adding == nil, monitors.count == 1, let old = monitor, new.id != old.id else { return }
        moving = true
        let spot = spot(on: new), beside = guestRow(on: new, beside: spot), had = number(old)
        // The same view about the new one. A layout of your own stays as it is, unless it was about a screen that goes.
        let view = shownView, want = view == .people ? nil : view ?? (had != 0 ? .over : nil)
        var next = want.map { layout($0, on: new, among: [new], screen: 0, at: (spot, beside)) } ?? app.scene.scene
        if hides, want != nil { next = next.hiding(.me, has: [.me] + guestCards + [.screen(0)], app.scene.frame) }
        if hides || !balls.isEmpty { next = boxed(next, on: new, among: [new], at: (spot, beside)) }
        app.scene.expect(next)
        work = Task {
            defer { moving = false }
            do { try await share(new.id) } catch {
                app.scene.expect(nil)
                let after = app.isTaking ? "Your take goes on with \(faceless ? "only your voice" : "just you")." : "Presenter mode is off."
                return back("OpenCam could not record that monitor: \(error.localizedDescription) \(after)")
            }
            guard isOn else { return }
            guard app.scene.screenSize != nil else { return back(Self.lost(new, there(), faceless: faceless, taking: app.isTaking)) }
            // The one that was left was recorded beside `screen`.
            if had != 0 { app.scene.removeMonitor(had) }
            monitors = [new]
            numbers = [new.id: 0]
            mainID = new.id
            (circle, row) = (spot, beside)
            windows.sync()
            shareAgain()
        }
    }

    // MARK: Following the mouse

    /// A few times a second while following or while several presenter monitors are shared.
    private func watchMouse() {
        guard isOn, followingMe || monitors.count > 1 else {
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
        if followingMe {
            guard let display = displayAt(mouse()), display.id != monitor?.id, let target = displaySource(display) else { pending = nil; return }
            guard let waiting = pending, waiting.id == display.id else { pending = (display.id, now()); return }
            guard now() - waiting.since >= Self.dwell else { return }
            follow(target, on: display)
            return
        }
        guard sourceMode == nil else { return }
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
        row = guestRow(on: one)
        if sourceMode == nil {
            let new = app.scene.scene.turned(to: source(one))
            app.scene.arrange(boxed(new, on: one))
        }
        if face { windows.sync() }
        shareAgain()
    }

    /// All of it as `view` has it, with `main` as the main monitor. `way`: how several show, over the screen. `screen`: the number `main` gets, when it isn't in the take yet.
    private func layout(_ view: PresentView, on main: Monitor, among all: [Monitor]? = nil, way: MonitorWay? = nil, screen: Int? = nil, at spots: (CGRect, PresentPlaces.Row)? = nil) -> SceneLayout {
        let all = all ?? monitors, one = screen.map(CardSource.screen) ?? source(main)
        let people = inTake.filter { !$0.isScreen }, has = people + (screen == nil ? all.map(source) : [one])
        let now = app.scene.scene, frame = app.scene.frame
        func make(_ a: Arrangement, _ about: CardSource?, _ there: [CardSource]) -> SceneLayout { now.arranged(a, has: there, main: about, frame) }
        // A view that isn't over the screen has little balls on it too.
        func small(_ l: SceneLayout) -> SceneLayout { balls.isEmpty ? l : boxed(l, on: main, among: all, at: spots) }
        switch view {
        case .over: return boxed(make(all.count > 1 ? (way ?? self.way).arrangement : .round, one, has), on: main, among: all, at: spots)
        case .beside: return small(make(.beside, one, has))
        case .above: return small(make(.stage, one, has))
        case .people:
            // Side by side takes two. With more, a row without the screen gives everybody the same size.
            switch guestCards.count {
            case 0: return make(.solo, .me, has)
            case 1: return small(make(.side, guestCards[0], has))
            default: return small(make(.stage, nil, people))
            }
        case .screen: return make(.solo, one, has)
        }
    }

    /// With your card and your guests' where their circles are on `monitor`, over the main screen of the layout. In a layout where nobody floats, as it was.
    /// Little balls are where they are on the monitor in every layout.
    private func boxed(_ layout: SceneLayout, on monitor: Monitor, among all: [Monitor]? = nil, at spots: (CGRect, PresentPlaces.Row)? = nil) -> SceneLayout {
        let floats = layout.floats
        guard floats || !balls.isEmpty else { return layout }
        let displays = Dictionary((all ?? monitors).map { (source($0), $0.frame.size) }) { a, _ in a }
        let sizes = app.scene.shared.reduce(into: displays) { all, source in
            if all[source] == nil { all[source] = app.scene.size(of: source) }
        }
        let frame = size, mine = spots?.0 ?? circle, theirs = spots?.1 ?? row
        func box(_ circle: CGRect, _ who: CardSource) -> SceneLayout.Box {
            let ratio = shape(of: who).ratio
            var box = PresentPlaces.box(circle, on: monitor.frame, in: layout, frame: frame, sizes: sizes, ball: isBall(who))
            // Side by side a monitor is small, and a face on it must still be seen.
            if floats, layout.arrangement != .round {
                box.width = max(box.width, (isBall(who) ? 0.05 : 0.08) * Double(ratio))
                if let seen = layout.ownPlaces(in: frame, size: { $0.isScreen ? sizes[$0] : frame }).first(where: { $0.source == layout.mainScreen })?.box { box = box.kept(in: seen, frame, ratio: ratio) }
            }
            return isBall(who) ? box.kept(in: CGRect(origin: .zero, size: frame), frame) : box
        }
        var new = layout, taken: [(box: SceneLayout.Box, ratio: CGFloat)] = []
        // The widths below are of faces this shape.
        if floats { new.faces = faceShape == .circle ? nil : faceShape }
        for (who, circle) in [(CardSource.me, mine)] + zip(guestCards, theirs.circles) where layout.shows(who) {
            // One who has the picture to themselves is no ball, and a tile is the layout's.
            let ball = isBall(who) && layout.canBall(who)
            guard floats || ball else { continue }
            var at = box(circle, who)
            if !taken.isEmpty { at = PresentPlaces.apart(at, ratio: shape(of: who).ratio, from: taken, in: frame) }
            new = new.with(who) { ($0.box, $0.ball) = (at, ball ? true : nil) }
            taken.append((at, shape(of: who).ratio))
        }
        return new
    }

    // MARK: Your face

    var faceSize: FaceSize {
        get { store.string(forKey: "presentFaceSize").flatMap(FaceSize.init) ?? .medium }
        set {
            store.set(newValue.rawValue, forKey: "presentFaceSize")
            guard let monitor else { return }
            circle = resized(on: monitor)
            row = guestRow(on: monitor)
            windows.sync()
            placeFace()
        }
    }

    /// How your face and your guests' are cut, on the monitor and in the video. Also in the middle of a take.
    var faceShape: FaceShape {
        get { app.scene.faces }
        set {
            guard newValue != app.scene.faces else { return }
            objectWillChange.send()
            app.scene.faces = newValue
            reshape()
            // The video's faces go where the monitor's are, as part of that same step.
            placeFace(step: false)
        }
    }

    /// The faces on the monitor take the shape picked: the same height and middle, moved only as far as needed to stay on it and off each other.
    private func reshape() {
        guard isOn, let monitor else { return }
        circle = resized(on: monitor)
        if balls.isEmpty, own.isEmpty, let kept = PresentPlaces.reshaped(row, ratio: faceShape.ratio, beside: circle, in: monitor.frame) {
            row = kept
            if hasGuest { rememberGuests(on: monitor) }
        } else {
            row = guestRow(on: monitor)
        }
        windows.sync()
    }

    /// Your face at its size and shape now, around the middle it has.
    private func resized(on m: Monitor) -> CGRect {
        let s = shape(of: .me).size(diameter(on: m))
        return roomy(SnippetPlaces.kept(CGRect(x: circle.midX - s.width / 2, y: circle.midY - s.height / 2, width: s.width, height: s.height), in: m.frame), on: m)
    }

    /// How high your face is, whatever its shape.
    private func diameter(on m: Monitor) -> Double { isBall(.me) ? Self.ball(on: m) : faceHeight(on: m) }
    /// A little ball is the same size for everybody, whatever the faces are.
    static func ball(on m: Monitor) -> Double { max(56, SnippetPlaces.face(on: m.frame) * 0.42) }
    private func faceHeight(on m: Monitor) -> Double { min(SnippetPlaces.face(on: m.frame) * faceSize.scale, min(m.frame.width, m.frame.height) * 0.8, m.frame.width * 0.8 / faceShape.ratio) }

    /// Where it was the last time, else at the bottom right, where the layout has it too.
    func spot(on m: Monitor) -> CGRect {
        let d = diameter(on: m), s = shape(of: .me).size(d), r = m.frame
        guard let at = store.array(forKey: "presentFacePlace") as? [Double], at.count == 2 else {
            let start = SnippetPlaces.faceStart(on: m.room, right: true, size: d)
            return roomy(SnippetPlaces.kept(CGRect(x: start.maxX - s.width, y: start.minY, width: s.width, height: s.height), in: r), on: m)
        }
        return roomy(SnippetPlaces.kept(CGRect(x: r.minX + at[0] * r.width - s.width / 2, y: r.maxY - at[1] * r.height - d / 2, width: s.width, height: d), in: r), on: m)
    }

    /// It was dragged. In the video it goes along. Onto another recorded monitor, that one is the main one.
    func faceMoved(to new: CGRect) {
        guard var monitor, new != circle else { return }
        let other = under(CGPoint(x: new.midX, y: new.midY)).flatMap { $0.id == monitor.id ? nil : $0 }
        monitor = other ?? monitor
        let target = roomy(SnippetPlaces.kept(new, in: monitor.frame), on: monitor)
        if other == nil && !seenGuests.isEmpty {
            rememberGuests(on: monitor)
            circle = PresentPlaces.free(target, from: row.circles, in: monitor.frame)
        } else { circle = target }
        let at = SnippetPlaces.card(circle, on: monitor.frame)
        store.set([at.x, at.y], forKey: "presentFacePlace")
        if other != nil { row = guestRow(on: monitor) }
        // The window is where it was dragged to already.
        if let other { turn(to: other, moving: false) } else { placeFace() }
        windows.syncGuest()
        windows.placeControls()
    }

    // MARK: Your guests' faces

    /// The first one where it was the last time, else a column beside yours.
    /// Whoever was dragged is where they were left.
    private func guestRow(on m: Monitor, beside face: CGRect? = nil) -> PresentPlaces.Row {
        let all = guestIDs, seen = seenGuests, n = max(1, all.count), r = m.frame, face = face ?? circle
        let height = faceHeight(on: m), d = PresentPlaces.guest(n, face: height, in: r), own = self.own
        func at(_ slot: Int) -> CGPoint? { (all.indices.contains(slot) ? guestCenters[all[slot]] ?? own[slot] : nil).map { CGPoint(x: r.minX + $0.x * r.width, y: r.maxY - $0.y * r.height) } }
        let first = seen.first.flatMap { all.firstIndex(of: $0) } ?? 0
        let anchor = pillPlace == nil ? face : windows.pillRect ?? face
        let base = PresentPlaces.row(n, size: d, ratio: faceShape.ratio, at: at(first), beside: anchor, in: r)
        // The call page keeps a placeholder while nobody is visible.
        guard !seen.isEmpty else { return PresentPlaces.Row(circles: Array(base.circles.prefix(1))) }
        guard anchor != face || !balls.isEmpty || !guestCenters.isEmpty || !own.isEmpty || seen != all else { return base }
        var circles: [CGRect] = []
        for id in seen {
            let i = all.firstIndex(of: id) ?? 0
            let who = CardSource.guest(id), s = isBall(who) ? CGSize(width: Self.ball(on: m), height: Self.ball(on: m)) : base.circles[i].size
            let middle = at(i) ?? CGPoint(x: base.circles[i].midX, y: base.circles[i].midY)
            let want = SnippetPlaces.kept(CGRect(x: middle.x - s.width / 2, y: middle.y - s.height / 2, width: s.width, height: s.height), in: r)
            let avoid = (hides ? [] : [face]) + (anchor == face ? [] : [anchor])
            circles.append(PresentPlaces.free(want, from: avoid + circles, in: r))
        }
        return .init(circles: circles)
    }

    /// Where each was left, by the order they are in: their middle as parts of the monitor, from its top left.
    private var own: [Int: CGPoint] {
        get {
            var out: [Int: CGPoint] = [:]
            if let one = store.array(forKey: "presentGuestPlace") as? [Double], one.count == 2 { out[0] = CGPoint(x: one[0], y: one[1]) }
            let more = store.array(forKey: "presentGuestPlaces") as? [Double] ?? []
            for i in 0..<more.count / 2 where more[i * 2] >= 0 { out[i + 1] = CGPoint(x: more[i * 2], y: more[i * 2 + 1]) }
            return out
        }
        set {
            store.set(newValue[0].map { [Double($0.x), Double($0.y)] }, forKey: "presentGuestPlace")
            let last = newValue.keys.max() ?? 0
            var more: [Double] = []
            for i in 0..<last { more += newValue[i + 1].map { [Double($0.x), Double($0.y)] } ?? [-1, -1] }
            store.set(more.isEmpty ? nil : more, forKey: "presentGuestPlaces")
        }
    }

    /// One of them was dragged. On the monitor and in the video only they move.
    func guestMoved(_ id: String, to new: CGRect) {
        guard isOn, let monitor, let i = seenGuests.firstIndex(of: id), row.circles.indices.contains(i), new.origin != row.circles[i].origin else { return }
        row.circles[i] = SnippetPlaces.kept(new, in: monitor.frame)
        dragged = id
        rememberGuests(on: monitor)
        place([.guest(id)])
        windows.syncGuest()
    }

    /// The mouse let go of a face, or of the pill.
    func dragEnded() {
        pillDropped()
        guestDropped()
        windows.sync()
    }

    /// The mouse let go of them. Left over somebody, they go beside them.
    func guestDropped() {
        guard isOn, let monitor, let id = dragged else { return }
        dragged = nil
        guard let i = seenGuests.firstIndex(of: id), row.circles.indices.contains(i) else { return }
        var others = row.circles
        others.remove(at: i)
        let free = PresentPlaces.free(row.circles[i], from: (hides ? [] : [circle]) + others, in: monitor.frame)
        guard free != row.circles[i] else { return }
        row.circles[i] = free
        rememberGuests(on: monitor)
        place([.guest(id)])
    }

    /// With several, all of them: once one is moved by itself the others stay where they are too.
    private func rememberGuests(on m: Monitor) {
        var new = own
        for (id, c) in zip(seenGuests, row.circles) {
            guard let slot = guestIDs.firstIndex(of: id) else { continue }
            new[slot] = CGPoint(x: (c.midX - m.frame.minX) / m.frame.width, y: (m.frame.maxY - c.midY) / m.frame.height)
            guestCenters[id] = new[slot]
        }
        if new != own { own = new }
    }

    func stackFaces() {
        guard let monitor, isOn else { return }
        guestCenters.removeAll()
        own = [:]
        balls = []
        circle = resized(on: monitor)
        if usesStudioSources { return updateStudioFaces { $0.stackFaces() } }
        showFaces(only: nil)
    }

    func showFaces(only: CardSource?) {
        guard isOn, let monitor else { return }
        if only != nil { rememberGuests(on: monitor) }
        if usesStudioSources { return updateStudioFaces { $0.showFaces(only: only) } }
        hid = only != nil && only != .me
        hiddenGuests = Set(guestIDs.filter { only != nil && only != .guest($0) })
        row = guestRow(on: monitor)
        app.scene.step(shown(view == .screen ? .over : view, on: monitor))
        windows.sync()
    }

    // MARK: Little balls and who is hidden

    func isBall(_ who: CardSource) -> Bool { balls.contains(who) }
    /// A little ball is always round.
    func shape(of who: CardSource) -> FaceShape { isBall(who) ? .circle : faceShape }

    /// Small and round, or a face like the others again, around the same middle. The same in the video.
    func ball(_ who: CardSource, _ on: Bool) {
        guard isOn, let monitor, on != isBall(who), who == .me ? !faceless : seenGuests.contains(where: { .guest($0) == who }) else { return }
        // The others stay where they are.
        if who != .me, seenGuests.count > 1 { rememberGuests(on: monitor) }
        if on { balls.insert(who) } else { balls.remove(who) }
        if who == .me { circle = resized(on: monitor) }
        row = guestRow(on: monitor)
        let now = app.scene.scene
        // A tile of the layout goes back to its place.
        app.scene.use(boxed(now.shows(who) ? now.with(who) { ($0.ball, $0.box, $0.crop, $0.level) = (nil, nil, nil, nil) } : now, on: monitor))
        windows.sync()
    }

    /// People who are here and not in the picture, you first.
    var hiddenPeople: [CardSource] { (isOn && hid && !faceless ? [.me] : []) + guestIDs.filter(hiddenGuests.contains).map(CardSource.guest) }

    /// Out of the picture and off the monitor. They are still in the call, heard and recorded.
    func hide(_ who: CardSource) {
        guard case let .guest(id) = who else { return showFace(false) }
        guard isOn, let monitor, seenGuests.contains(id) else { return }
        let scene = app.scene, now = scene.scene, has = inTake
        if seenGuests.count > 1 { rememberGuests(on: monitor) }
        if usesStudioSources { return updateStudioFaces { $0.hide(who) } }
        hiddenGuests.insert(id)
        row = guestRow(on: monitor)
        if now.shows(who) {
            // Never an empty picture: with nobody left it is the monitor.
            let left = now.shownCards.contains { $0 != who && has.contains($0) }
            scene.use(left ? boxed(now.hiding(who, has: has, scene.frame), on: monitor) : now.arranged(.solo, has: has, main: source(monitor), scene.frame))
        }
        windows.sync()
    }

    /// Back in the picture, where they were.
    func bringBack(_ who: CardSource) {
        guard case let .guest(id) = who else { return showFace(true) }
        if usesStudioSources { return updateStudioFaces { $0.bringBack(who) } }
        guard isOn, let monitor, hiddenGuests.remove(id) != nil else { return }
        row = guestRow(on: monitor)
        let scene = app.scene
        switch shownView {
        // With the last one hidden it was only the monitor. Picked as a view, it stays that.
        case .screen: if view != .screen { scene.use(shown(view, on: monitor)) }
        case let now?: scene.use(shown(now, on: monitor))
        case nil: scene.use(boxed(scene.scene.showing(who, has: inTake, scene.frame), on: monitor))
        }
        windows.sync()
    }

    /// Hidden is a layout too: only the monitor, or the monitor and your guest. The camera is still recorded.
    func showFace(_ on: Bool) {
        guard let monitor, !(on && faceless) else { return }
        let scene = app.scene, now = scene.scene, way = now.way ?? self.way
        if usesStudioSources {
            return updateStudioFaces { scene in
                if on { scene.bringBack(.me) } else { scene.hide(.me) }
            }
        }
        hid = !on
        if on {
            scene.use(layout(view == .screen ? .over : view, on: monitor, way: way))
        } else if guestCards.contains(where: now.shows) || monitors.count > 1 && way != .follow {
            scene.use(hidingFace(now, on: monitor))
        } else {
            scene.use(now.arranged(.solo, has: inTake, main: source(monitor), scene.frame))
        }
        windows.sync()
    }

    /// Only where a face floats over a monitor is it where you see it. In another layout, the layout says where it is.
    private func placeFace(step: Bool = true) { place([.me] + guestCards, step: step) }

    private func place(_ who: [CardSource], step: Bool = true) {
        let layout = app.scene.scene
        guard let monitor, layout.floats || !balls.isEmpty else { return }
        let new = boxed(layout, on: monitor)
        for one in who where layout.shows(one) && (layout.floats || layout.isBall(one)) {
            if let box = new.card(one)?.box { app.scene.place(one, at: box, step: step) }
        }
    }

    /// Another layout was picked with the keys.
    private func layoutChanged() {
        let now = app.scene.scene
        if sourceMode != nil {
            if now.look == sourceLook {
                windows.sync()
                return
            }
            if pinnedSource != nil || followingMe {
                applyRail(undoable: false)
                return
            }
            leaveRail()
        }
        if let controlDisplay {
            readStudioFaces()
            row = guestRow(on: controlDisplay)
            windows.sync()
            return
        }
        // A key can pick a layout with you in it, which would be black.
        if faceless, now.shows(.me), let monitor {
            let without = hidingFace(now, on: monitor)
            return app.scene.arrange(without.shows(.me) ? shown(view, on: monitor) : without)
        }
        if now.shows(.me) { hid = false }
        // Undone, or picked in a menu of OpenCam's: who is hidden or a ball is what the layout says.
        let seen = guestIDs.filter { hiddenGuests.contains($0) && now.shows(.guest($0)) }
        hiddenGuests.subtract(seen)
        let were = balls
        for one in [CardSource.me] + guestCards where now.shows(one) { if now.isBall(one) { balls.insert(one) } else if now.shownCards.count > 1 { balls.remove(one) } }
        if let monitor, balls != were || !seen.isEmpty {
            if were.contains(.me) != balls.contains(.me) { circle = resized(on: monitor) }
            row = guestRow(on: monitor)
        }
        if let shown = shownView { last = shown }
        if now.floats, ([.me] + guestCards).contains(where: { now.shows($0) && now.card($0)?.box == nil }) { placeFace() }
        windows.sync()
    }

    /// The finished picture.
    private var size: CGSize {
        let c = app.clock, w = c.width > 0 ? c.width : app.format?.width ?? 16, h = c.height > 0 ? c.height : app.format?.height ?? 9
        return app.scene.frame.size(camera: CGSize(width: w, height: h))
    }
}

/// A sustained, clearly louder voice wins. Silence holds the last speaker until somebody else talks.
struct PresenterSpeaker {
    private var current: CardSource?
    private var candidate: (source: CardSource, since: Double)?

    mutating func pick(from levels: [(source: CardSource, db: Float)], at time: Double) -> CardSource? {
        let strongest = levels.max { $0.db < $1.db }
        guard let current, let level = levels.first(where: { $0.source == current }) else {
            self.current = strongest.flatMap { $0.db > -42 ? $0.source : nil } ?? levels.first?.source
            candidate = nil
            return self.current
        }
        guard let strongest, strongest.source != current, strongest.db > -42, strongest.db >= level.db + 5 else {
            candidate = nil
            return current
        }
        guard let candidate, candidate.source == strongest.source else {
            self.candidate = (strongest.source, time)
            return current
        }
        guard time - candidate.since >= 0.65 else { return current }
        self.current = strongest.source
        self.candidate = nil
        return strongest.source
    }
}

/// Only sums, so they are tested without a screen.
enum PresentPlaces {
    /// Your guests' faces on the monitor, in the order they came, and the window around them.
    struct Row: Equatable {
        var circles: [CGRect] = []
        var rect: CGRect { circles.dropFirst().reduce(circles.first ?? .zero) { $0.union($1) } }
        func moved(by d: CGSize) -> Row { Row(circles: circles.map { $0.offsetBy(dx: d.width, dy: d.height) }) }
        /// None of them is over your face.
        func isFree(of face: CGRect) -> Bool { circles.allSatisfy { !$0.insetBy(dx: 0.25, dy: 0.25).intersects(face.insetBy(dx: 0.25, dy: 0.25)) } }
    }

    /// How big each guest is: as you, and smaller with three or four, so a large face of yours doesn't cover the monitor with theirs.
    static func guest(_ count: Int, face: Double, in monitor: CGRect) -> Double {
        count > 2 ? min(face * 0.8, min(monitor.width, monitor.height) * 0.22) : face
    }

    /// `count` faces, `size` high and `ratio` times as wide. The first is at `middle` when that is free, else beside your face, left of it first.
    /// Stack towards the longer edge. When nothing fits, shrink the column.
    static func row(_ count: Int, size: Double, ratio: CGFloat = 1, at middle: CGPoint?, beside face: CGRect, in monitor: CGRect) -> Row {
        var d = size
        while true {
            let w = d * ratio, gap = max(6, d * 0.06), space = max(8, face.height * 0.08)
            let away = (face.width + w) / 2 + space, over = (face.height + d) / 2 + space
            func laid(_ first: CGPoint) -> Row? {
                let step = (d + gap) * (first.y > monitor.midY ? -1 : 1)
                let row = Row(circles: (0..<count).map { CGRect(x: first.x - w / 2, y: first.y + step * Double($0) - d / 2, width: w, height: d) })
                let all = row.rect
                guard all.width <= monitor.width + 0.5, all.height <= monitor.height + 0.5 else { return nil }
                let inside = SnippetPlaces.kept(all, in: monitor)
                let moved = row.moved(by: CGSize(width: inside.minX - all.minX, height: inside.minY - all.minY))
                return moved.isFree(of: face) ? moved : nil
            }
            let beside = [CGPoint(x: face.midX - away, y: face.midY), CGPoint(x: face.midX + away, y: face.midY),
                          CGPoint(x: face.midX, y: face.midY + over), CGPoint(x: face.midX, y: face.midY - over)]
            for first in (middle.map { [$0] } ?? []) + beside {
                if let row = laid(first) { return row }
            }
            // Smaller than this nobody is anybody.
            guard d > 40 else { return Row(circles: (0..<count).map { CGRect(x: monitor.minX + Double($0) * (w + gap), y: monitor.maxY - d, width: w, height: d) }) }
            d *= 0.9
        }
    }

    /// The same row another shape: the first keeps its middle and the others go on the way they did. Moved only as far as it takes
    /// to be on the monitor and off your face. nil: it can't be done like that.
    static func reshaped(_ row: Row, ratio: CGFloat, beside face: CGRect, in monitor: CGRect) -> Row? {
        guard let first = row.circles.first else { return nil }
        let d = first.height, w = d * ratio, gap = max(6, d * 0.06), space = max(8, face.height * 0.08)
        let next = row.circles.count > 1 ? row.circles[1] : first
        let upright = abs(next.midY - first.midY) > 1, sign: Double = (upright ? next.midY < first.midY : next.midX < first.midX) ? -1 : 1
        let step = ((upright ? d : w) + gap) * sign
        let new = Row(circles: row.circles.indices.map { CGRect(x: first.midX + (upright ? 0 : step * Double($0)) - w / 2, y: first.midY + (upright ? step * Double($0) : 0) - d / 2, width: w, height: d) })
        guard new.rect.width <= monitor.width + 0.5, new.rect.height <= monitor.height + 0.5 else { return nil }
        func inside(_ one: Row) -> Row {
            let all = one.rect, to = SnippetPlaces.kept(all, in: monitor)
            return one.moved(by: CGSize(width: to.minX - all.minX, height: to.minY - all.minY))
        }
        let here = inside(new)
        if here.isFree(of: face) { return here }
        let all = here.rect
        let ways = [CGSize(width: face.minX - space - all.maxX, height: 0), CGSize(width: face.maxX + space - all.minX, height: 0),
                    CGSize(width: 0, height: face.maxY + space - all.minY), CGSize(width: 0, height: face.minY - space - all.maxY)]
        return ways.sorted { abs($0.width) + abs($0.height) < abs($1.width) + abs($1.height) }.lazy.map { inside(here.moved(by: $0)) }.first { $0.isFree(of: face) }
    }

    /// In a vertical video the faces are made bigger than on the monitor. One that would be over another goes to a free place beside or above you.
    /// `ratio`: of all of them, their width for a height of 1.
    static func apart(_ their: SceneLayout.Box, ratio: CGFloat = 1, from taken: [(box: SceneLayout.Box, ratio: CGFloat)], in frame: CGSize) -> SceneLayout.Box {
        guard frame.width > 0, frame.height > 0, let first = taken.first else { return their }
        func free(_ b: SceneLayout.Box) -> Bool {
            taken.allSatisfy {
                abs(b.x - $0.box.x) * frame.width >= (b.width + $0.box.width) / 2 * frame.width - 1
                    || abs(b.y - $0.box.y) * frame.height >= (b.width / ratio + $0.box.width / $0.ratio) / 2 * frame.width - 1
            }
        }
        if free(their) { return their }
        let step = (their.width + first.box.width) / 2 * 1.04
        for up in 0..<5 {
            for over in [0, -1, 1, -2, 2, -3, 3] {
                var new = their
                (new.x, new.y) = (first.box.x + Double(over) * step, first.box.y - Double(up) * step * frame.width / ratio / frame.height)
                if new.x >= new.width / 2, new.x <= 1 - new.width / 2, new.y >= 0, free(new) { return new }
            }
        }
        return their
    }

    /// The place nearest to this one that is over nobody: beside, over or under one of them, and inside the monitor. As it is when it is free already, or when nothing is.
    static func free(_ r: CGRect, from taken: [CGRect], in monitor: CGRect) -> CGRect {
        func clear(_ a: CGRect) -> Bool { taken.allSatisfy { !a.insetBy(dx: 0.25, dy: 0.25).intersects($0.insetBy(dx: 0.25, dy: 0.25)) } }
        if clear(r) { return r }
        var tries: [CGRect] = []
        func add(_ x: Double, _ y: Double) { tries.append(SnippetPlaces.kept(CGRect(x: x, y: y, width: r.width, height: r.height), in: monitor)) }
        let xs = [r.minX] + taken.flatMap { [$0.minX - 8 - r.width, $0.maxX + 8] }, ys = [r.minY] + taken.flatMap { [$0.minY - 8 - r.height, $0.maxY + 8] }
        for x in xs { for y in ys { add(x, y) } }
        return tries.filter(clear).min { hypot($0.midX - r.midX, $0.midY - r.midY) < hypot($1.midX - r.midX, $1.midY - r.midY) } ?? r
    }

    /// A face on the monitor as the place of your card in the video, wherever that layout shows the monitor: with bars around it, or cut off by Fill.
    /// `sizes`: of each screen in the layout, where they differ. The circle goes over the main one.
    static func box(_ circle: CGRect, on monitor: CGRect, in layout: SceneLayout, frame: CGSize, sizes: [CardSource: CGSize] = [:], ball: Bool = false) -> SceneLayout.Box {
        let at = SnippetPlaces.card(circle, on: monitor)
        var whole = layout
        whole.crop = nil
        guard frame.width > 0, frame.height > 0,
              let seen = whole.ownPlaces(in: frame, size: { $0.isScreen ? sizes[$0] ?? monitor.size : frame }).first(where: { $0.source == whole.mainScreen })?.picture else { return at }
        // In a vertical video the monitor is a narrow band, and your face would be a dot. The least is about its height.
        let least = frame.height > frame.width && circle.height > 0 ? (ball ? 0.16 : 0.3) * circle.width / circle.height : 0
        return .init(x: (seen.minX + at.x * seen.width) / frame.width, y: (seen.minY + at.y * seen.height) / frame.height, width: max(least, at.width * seen.width / frame.width))
    }
}
