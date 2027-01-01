import AVFoundation
import Document
import ScreenCaptureKit

/// Shows and records a screen, window or app picked in the macOS picker. Call from the main thread.
package final class ScreenCapture: NSObject {
    /// The picture, for the preview.
    package let display = AVSampleBufferDisplayLayer()
    /// The size of the picture, and the part of it with something in it as fractions from the top left (nil: all). No size when it stops. Main thread.
    package var onChange: ((CGSize?, CGRect?) -> Void)?
    package var onProblem: ((String) -> Void)?
    /// A problem that was said is over. Main thread.
    package var onFine: ((String) -> Void)?
    /// Every new picture as it comes, and the part of it with something in it. Called in the background. For a call, which shows it to the guests.
    package func watch(_ body: ((CVPixelBuffer, CGRect?) -> Void)?) {
        queue.async { [self] in
            onPicture = body
            if let body, let latest { body(latest, cropNow(latest)) }
        }
    }
    /// The last frame from this capture, cropped like the preview. Leaves the call's picture observer alone.
    package func thumbnail(_ done: @escaping (CGImage) -> Void) {
        queue.async { [self] in
            guard let latest else { return }
            thumbnails.make(latest, crop: cropNow(latest), limit: 320, done)
        }
    }
    private lazy var thumbnails = SmallPictures()  // queue
    private var onPicture: ((CVPixelBuffer, CGRect?) -> Void)?  // queue
    private func cropNow(_ image: CVPixelBuffer) -> CGRect? {
        look.flatMap { $0.frame == CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image)) ? $0.crop : nil }
    }

    private let queue = DispatchQueue(label: "recorder.screen", qos: .userInteractive)
    private var stream: SCStream?  // main
    private var watching = false  // main
    private var latest: CVPixelBuffer?  // queue
    private var fresh = false  // queue
    private var urls: ((Int) -> URL)?  // queue
    private var source = 0  // queue
    /// A camera films it, so its pictures come through `film`, each with its own time.
    private var filmed = false  // queue
    private var filmSize: CGSize?  // queue
    /// How a filmed picture is to be looked at, for `display` only. The file gets what the camera sent. On a queue of its own.
    package var develop: ((CVPixelBuffer) -> CVPixelBuffer?)?  // showing
    private let showing = DispatchQueue(label: "recorder.screen.show", qos: .userInteractive)
    private var isShowing = false  // queue
    private let activity = VideoActivity()
    package var writingScreen: Bool { timing && activity.recent }

    private var writer: ScreenWriter?  // queue
    private var timer: DispatchSourceTimer?  // queue
    private var timing = false  // main: a take is in progress
    private var fileSize: CGSize?  // main: the only size still allowed, in a take with too many files already
    /// The take's screen carries on in another file: which, since when, and the part with something in it.
    package var onSource: ((Int, Double, CGRect?) -> Void)?
    private var finishing = DispatchGroup()  // queue
    /// Pictures the files could not take in time, since `begin`. Read it once `finish` is done.
    private(set) var lost = 0  // queue
    private var troubles: [String] = []  // queue
    /// More than anyone needs. After that, one size for the rest of the take.
    private static let most = 24

    // MARK: Hidden apps and windows

    var mac = HideMac.real
    var board = HideBoard.shared
    /// A whole monitor from the picker, apps on the hidden list, and no Screen Recording switch. true shares it as it is. Without this it is not shared.
    package var onAsk: ((@escaping (Bool) -> Void) -> Void)?
    /// The hidden list is applied to what is shared now. Main thread.
    package private(set) var hidesNow = false
    /// `hidesNow` or what is shared changed. Main thread.
    package var onHides: (() -> Void)?
    private var hiding: HideWatch?  // main: of the stream there is
    private var coming: HideWatch?  // main: of the one being made ready
    private var turn = 0  // main: which pick this is
    /// The one stream whose pictures count, and its gate.
    private let lock = NSLock()
    private var live: (stream: ObjectIdentifier, gate: HideGate?)?

    private func tellHides(always: Bool = false) {
        let now = running && monitorID != nil && hiding?.applies == true
        guard always || now != hidesNow else { return }
        hidesNow = now
        onHides?()
    }

    private func watcher(own: Bool) -> HideWatch {
        let watch = HideWatch(mac: mac, board: board, own: { [weak self] in own || self?.hidesOwnApp == true })
        watch.onProblem = { [weak self] why in self?.onProblem?(why) }
        watch.onFine = { [weak self] why in self?.onFine?(why) }
        watch.onChange = { [weak self, weak watch] in if let self, watch === self.hiding { self.tellHides() } }
        watch.onAsk = { [weak self] in self?.onAsk }
        coming = watch
        return watch
    }

    // MARK: Picking

    /// The picker is one for the whole app and tells every capture that asked it before, so each answer is for one of them only.
    private static weak var asking: ScreenCapture?
    /// The answer in the picker is for this one: macOS names its stream, or else it is the one that asked last.
    func isFor(_ stream: SCStream?) -> Bool { stream.map { $0 === self.stream } ?? (Self.asking.map { $0 === self } ?? true) }
    /// Something was picked for it and is shared, or about to be. Main thread.
    package var isSharing: Bool { stream != nil }
    /// The picker was closed with nothing picked, for this one. Main thread.
    package var onCancel: (() -> Void)?

    /// Whether an OpenCam preview can be drawn without appearing in this capture.
    package var allowsPrivatePickerPreview: Bool {
        picked?.style != .display || hiding?.excludesOpenCam == true
    }

    package func choose(windowOrAppOnly: Bool = false) {
        Self.asking = self
        let picker = SCContentSharingPicker.shared
        if !watching {
            picker.add(self)
            watching = true
        }
        var setup = SCContentSharingPickerConfiguration()
        setup.allowedPickerModes = windowOrAppOnly ? [.singleWindow, .singleApplication] : [.singleDisplay, .singleWindow, .singleApplication]
        if let mine = Bundle.main.bundleIdentifier { setup.excludedBundleIDs = [mine] }
        picker.defaultConfiguration = setup
        picker.isActive = true
        picker.present()
    }

    /// Shares a whole display without the picker, with every window of OpenCam left out of it, also ones that open later. macOS has to allow OpenCam to record the screen.
    /// Returns once it is shared. When it can't be, it says why and nothing is shared any more.
    @MainActor package func share(_ display: CGDirectDisplayID, region: CGRect? = nil) async throws {
        try await share(display, own: true, region: region)
    }

    /// `own`: OpenCam's windows stay out of it, also with no call.
    @MainActor private func share(_ display: CGDirectDisplayID, own: Bool, region: CGRect? = nil) async throws {
        turn += 1
        let mine = turn, watch = watcher(own: own)
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            watch.prepare { [self] result in
                guard mine == turn else { return done.resume(throwing: CancellationError()) }
                do {
                    let (content, plan) = try result.get()
                    start(try HideWatch.filter(content, plan, display: display), watch, region: region) { error in
                        if let error { done.resume(throwing: error) } else { done.resume() }
                    }
                } catch {
                    if coming === watch { coming = nil }
                    done.resume(throwing: error)
                }
            }
        }
    }

    @MainActor package func share(window id: CGWindowID) async throws {
        turn += 1
        let request = turn
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard request == turn else { throw CancellationError() }
        guard let window = content.windows.first(where: { $0.windowID == id }),
              let owner = window.owningApplication, owner.processID != ProcessInfo.processInfo.processIdentifier else {
            throw RecorderError("The selected window is no longer available.")
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            start(filter) { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            }
        }
    }

    /// What is shared now, to share it again later without asking. nil: nothing is.
    package var kept: Kept? { picked.map { Kept(filter: $0, region: region) } }
    package struct Kept { fileprivate let filter: SCContentFilter; fileprivate let region: CGRect? }

    /// Puts back what was shared. It throws when that is gone, and then what is shared now is left as it is.
    @MainActor package func share(again kept: Kept) async throws {
        let filter = kept.filter
        // A whole monitor is made anew, as the hidden list may have changed.
        if filter.style == .display, let id = Self.monitor(filter) { return try await share(id, own: kept.region != nil, region: kept.region) }
        guard kept.region == nil else { throw RecorderError("The display for this area is no longer available.") }
        guard Self.isThere(filter) else { throw RecorderError("It is closed.") }
        turn += 1
        coming?.end()
        coming = nil
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            start(filter) { error in if let error { done.resume(throwing: error) } else { done.resume() } }
        }
    }

    /// A window that was closed meanwhile is not there to share. macOS only says which window a filter is of from 15.2.
    private static func isThere(_ filter: SCContentFilter) -> Bool {
        guard #available(macOS 15.2, *), filter.style == .window, let id = filter.includedWindows.first?.windowID else { return true }
        return !((CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [Any]) ?? []).isEmpty
    }

    /// What is on a display now, small and without OpenCam and what is hidden, to pick it by.
    @MainActor package static func still(of display: CGDirectDisplayID, width: Int) async -> CGImage? {
        let (watch, filter) = await withCheckedContinuation { (done: CheckedContinuation<(HideWatch, SCContentFilter?), Never>) in
            let watch = HideWatch(mac: .real, board: .shared, own: { true })
            watch.prepare { result in
                done.resume(returning: (watch, (try? result.get()).flatMap { try? HideWatch.filter($0.0, $0.1, display: display) }))
            }
        }
        defer { watch.end() }
        guard let filter, filter.contentRect.width > 0 else { return nil }
        let setup = SCStreamConfiguration()
        setup.width = width
        setup.height = Int(Double(width) * filter.contentRect.height / filter.contentRect.width)
        setup.showsCursor = false
        let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: setup)
        // Not when the list changed or a hidden app opened meanwhile.
        return watch.settled && watch.gate.lets(watch.now) ? image : nil
    }

    /// Picked in the macOS picker. A whole monitor starts with the hidden list applied already.
    private func take(_ filter: SCContentFilter) {
        turn += 1
        coming?.end()
        coming = nil
        // One window or app is what was picked, also when it is on the list.
        guard filter.style == .display else { return start(filter) }
        let mine = turn, list = board.list, allowed = mac.allowed()
        guard let id = Self.monitor(filter) else {
            if list.isEmpty { return start(filter) }
            return refuse("OpenCam could not tell which monitor that is, so it did not share it. Pick it again.")
        }
        let watch = watcher(own: false)
        if list.isEmpty, !hidesOwnApp || !allowed { return start(filter, watch) }
        if !allowed {
            // With nothing to hide, only our own windows are in question, and that is said once it runs.
            guard let onAsk else { return refuse(HideWatch.refused) }
            return onAsk { [weak self] yes in
                guard let self, mine == self.turn else { return }
                guard yes else { return self.refuse(nil) }
                watch.anyway = true
                self.start(filter, watch)
            }
        }
        watch.prepare { [weak self] result in
            guard let self, mine == self.turn else { return }
            do {
                let (content, plan) = try result.get()
                self.start(try HideWatch.filter(content, plan, display: id), watch)
            } catch {
                // With nothing on the list it is shared as it was picked.
                if self.board.list.isEmpty { return self.start(filter, watch) }
                self.refuse("OpenCam could not hide an app from your screen, so it did not share it: \(error.localizedDescription)")
            }
        }
    }

    private func refuse(_ why: String?) {
        coming?.end()
        coming = nil
        if stream == nil { SCContentSharingPicker.shared.isActive = false }
        if let why { onProblem?(why) }
    }

    package func stop() {
        turn += 1
        coming?.end()
        coming = nil
        stream?.stopCapture { _ in }
        if watching {
            SCContentSharingPicker.shared.remove(self)
            watching = false
        }
        ended()
    }

    private func ended() {
        hiding?.end()
        hiding = nil
        lock.withLock { live = nil }
        running = false
        stream = nil
        picked = nil
        shown = nil
        native = nil
        refit?.cancel()
        SCContentSharingPicker.shared.isActive = false
        queue.async { (self.latest, self.filmed, self.filmSize) = (nil, false, nil) }
        display.flushAndRemoveImage()
        onChange?(nil, nil)
        tellHides(always: true)
    }

    /// Every pixel of it, up to what the encoder takes. Even numbers, for the encoder.
    static func even(_ size: CGSize) -> CGSize {
        let shrink = min(1, 4096 / max(size.width, size.height, 1))
        return CGSize(width: (size.width * shrink / 2).rounded(.down) * 2, height: (size.height * shrink / 2).rounded(.down) * 2)
    }

    /// Region coordinates are relative to the display and measured from its top left.
    package private(set) var region: CGRect?
    private var sourceRect = CGRect.zero

    static func sourceRect(for region: CGRect, in display: CGSize) -> CGRect? {
        guard region.minX.isFinite, region.minY.isFinite, region.width.isFinite, region.height.isFinite,
              CGRect(x: 0, y: 0, width: 1, height: 1).contains(region) else { return nil }
        let rect = CGRect(x: region.minX * display.width, y: region.minY * display.height,
                          width: region.width * display.width, height: region.height * display.height)
        return rect.width >= 16 && rect.height >= 16 ? rect : nil
    }

    private func setup(_ size: CGSize, sound: Bool) -> SCStreamConfiguration {
        let setup = SCStreamConfiguration()
        setup.sourceRect = sourceRect
        setup.width = Int(size.width)
        setup.height = Int(size.height)
        setup.scalesToFit = true
        setup.captureResolution = .best
        setup.queueDepth = 6
        setup.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        setup.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        setup.showsCursor = true
        if sound {
            setup.capturesAudio = true
            setup.excludesCurrentProcessAudio = true
            setup.sampleRate = 48_000
            setup.channelCount = 1
        }
        return setup
    }

    /// `done` hears how it went. Without it, `onProblem` does.
    private func start(_ filter: SCContentFilter, _ watch: HideWatch? = nil, region: CGRect? = nil, done: ((Error?) -> Void)? = nil) {
        if coming === watch { coming = nil }
        let scale = CGFloat(filter.pointPixelScale)
        var points = filter.contentRect.size
        if let region {
            guard filter.style == .display, let rect = Self.sourceRect(for: region, in: points) else {
                done?(RecorderError("Choose an area inside the display."))
                return
            }
            sourceRect = rect
            points = rect.size
        } else {
            sourceRect = .zero
        }
        self.region = region
        var size = Self.even(CGSize(width: points.width * scale, height: points.height * scale))
        if let fileSize { size = fileSize }
        guard size.width >= 2, size.height >= 2 else { done?(RecorderError("macOS sent no picture of it.")); return }
        pick = Self.picked(filter)
        onPicked?(pick)
        let sound = sound, setup = self.setup(size, sound: sound)
        running = false
        let style = filter.style
        native = nil
        refit?.cancel()
        shown = nil
        queue.async { self.style = style; self.look = nil }
        stream?.stopCapture { _ in }
        hiding?.end()
        hiding = watch
        lock.withLock { live = nil }
        let new = SCStream(filter: filter, configuration: setup, delegate: self)
        do { try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue) } catch {
            if let done { done(error) } else { onProblem?("Could not record the screen: \(error.localizedDescription)") }
            return
        }
        lock.withLock { live = (ObjectIdentifier(new), watch?.gate) }
        listening = false
        if sound { listen(to: new) }
        stream = new
        picked = filter
        new.startCapture { [weak self] error in
            DispatchQueue.main.async {
                guard let self, self.stream === new else { done?(error ?? CancellationError()); return }
                if let error {
                    self.ended()
                    if let done { done(error) } else { self.onProblem?("Could not record the screen: \(error.localizedDescription)") }
                } else {
                    self.size = size
                    self.asked = size
                    self.running = true
                    if self.hidesOwnApp, filter.style == .display, !self.mac.allowed() { self.onOwnApp?() }
                    watch?.started(self.link(new, watch))
                    if self.sound != sound { self.tellSound() }
                    if self.shown == nil { self.onChange?(size, nil) }
                    self.tellHides(always: true)
                    done?(nil)
                }
            }
        }
    }

    private func link(_ stream: SCStream, _ watch: HideWatch?) -> HideWatch.Link {
        let id = monitorID
        return .init(update: { content, plan, done in
            do {
                guard let id else { throw RecorderError("OpenCam could not tell which monitor that is.") }
                stream.updateContentFilter(try HideWatch.filter(content, plan, display: id)) { error in DispatchQueue.main.async { done(error) } }
            } catch { done(error) }
        }, ask: { [weak self, weak stream] in
            guard let self, let stream, self.stream === stream else { return }
            stream.updateConfiguration(HideWatch.nudged(self.setup(self.asked, sound: self.sound))) { _ in }
        })
    }

    /// OpenCam's own windows stay out of a whole display that is shared. In a call they would show the guest the call inside the call.
    /// macOS lets an app choose that only when it may record the screen. Without it the display is shared as it is.
    package var hidesOwnApp = false {
        didSet {
            guard hidesOwnApp != oldValue else { return }
            coming?.changed()
            guard stream != nil, picked?.style == .display else { return }
            if !mac.allowed() { if hidesOwnApp { onOwnApp?() } } else { hiding?.changed() }
        }
    }
    private var picked: SCContentFilter? { didSet { monitorID = picked.flatMap(Self.monitor) } }  // main
    /// The monitor that is shared whole. nil: none, or a window or an app. Main thread.
    package private(set) var monitorID: CGDirectDisplayID?

    /// Match only the scope the user picked. An entire display never implicitly
    /// registers every window on it, and a single window never registers its app.
    package var sharedWindowIDs: Set<CGWindowID> {
        guard #available(macOS 15.2, *), let picked, picked.style == .window else { return [] }
        return Set(picked.includedWindows.map(\.windowID))
    }

    package var sharedProcessIDs: Set<pid_t> {
        guard #available(macOS 15.2, *), let picked, picked.style == .application else { return [] }
        return Set(picked.includedApplications.map(\.processID))
    }

    static func monitor(_ filter: SCContentFilter) -> CGDirectDisplayID? {
        guard filter.style == .display else { return nil }
        if #available(macOS 15.2, *), let id = filter.includedDisplays.first?.displayID { return id }
        var id = CGDirectDisplayID(), found: UInt32 = 0
        return CGGetDisplaysWithRect(filter.contentRect, 1, &id, &found) == .success && found == 1 && CGDisplayBounds(id) == filter.contentRect ? id : nil
    }
    /// A whole display is shared with OpenCam on it. Main thread.
    package var onOwnApp: (() -> Void)?

    private var size = CGSize.zero  // main: what the stream is set to
    private var asked = CGSize.zero  // main: what it was last told to be
    /// What was picked, as far as macOS says, each time something is.
    package var onPicked: ((ScreenPick) -> Void)?
    /// The last of those. Main thread.
    package private(set) var pick = ScreenPick()
    /// Its sound is recorded too, in a file of its own during a take. Main thread.
    package var sound = false {
        didSet {
            guard sound != oldValue else { return }
            let on = sound
            queue.async { self.hears = on }
            if running { tellSound() }  // else once it has started
        }
    }

    private func tellSound() {
        guard let stream else { return }
        let on = sound
        if on { listen(to: stream) }
        stream.updateConfiguration(setup(asked, sound: on)) { [weak self] error in
            guard let error, on else { return }
            DispatchQueue.main.async { if self?.stream === stream { self?.onProblem?("Could not record its sound: \(error.localizedDescription)") } }
        }
    }
    private var running = false  // main: the stream has started
    private var listening = false  // main: the stream hands over sound
    private var hears = false  // queue
    private var voice: VoiceWriter?  // queue

    private func listen(to stream: SCStream) {
        guard !listening else { return }
        do {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
            listening = true
        } catch { onProblem?("Could not record its sound: \(error.localizedDescription)") }
    }

    private static func picked(_ filter: SCContentFilter) -> ScreenPick {
        guard #available(macOS 15.2, *) else { return .init() }
        let window = filter.includedWindows.first
        return .init(app: window?.owningApplication?.bundleIdentifier ?? filter.includedApplications.first?.bundleIdentifier, title: window?.title)
    }

    private var native: CGSize?  // main: the window's own size, in pixels
    private var refit: DispatchWorkItem?  // main
    private var shown: Look?  // main
    private var look: Look?  // queue
    private var style = SCShareableContentStyle.none  // queue

    // MARK: Following the window's shape

    /// What one frame shows.
    struct Look: Equatable {
        /// The frame's size in pixels.
        var frame: CGSize
        /// The part with something in it. nil: all of it.
        var crop: CGRect?
        /// The content's own size in pixels.
        var native: CGSize
    }

    /// `content` is in points of the frame. `scale` is pixels for each point, `zoom` how much macOS shrank or grew the content.
    static func look(frame: CGSize, content: CGRect, scale: CGFloat, zoom: CGFloat) -> Look {
        let all = CGRect(origin: .zero, size: frame), none = Look(frame: frame, crop: nil, native: frame)
        var r = CGRect(x: content.minX * scale, y: content.minY * scale, width: content.width * scale, height: content.height * scale)
        if !all.insetBy(dx: -4, dy: -4).contains(r) { r = content }  // in pixels already
        guard all.insetBy(dx: -4, dy: -4).contains(r), r.width >= 16, r.height >= 16, frame.width > 0 else { return none }
        r = r.intersection(all)
        let native = zoom > 0 ? even(CGSize(width: r.width / zoom, height: r.height / zoom)) : frame
        // A line or two of pixels is rounding.
        if r.minX <= 2, r.minY <= 2, all.maxX - r.maxX <= 4, all.maxY - r.maxY <= 4 { return Look(frame: frame, crop: nil, native: native) }
        // A hair inside, where the edge is mixed with black.
        r = r.insetBy(dx: 1, dy: 1)
        return Look(frame: frame, crop: CGRect(x: r.minX / frame.width, y: r.minY / frame.height, width: r.width / frame.width, height: r.height / frame.height), native: native)
    }

    private func seen(_ new: Look, window: Bool) {
        guard stream != nil else { return }
        let changed = shown?.frame != new.frame || shown?.crop != new.crop
        shown = new
        if window { native = new.native }
        if changed { onChange?(new.frame, new.crop) }
        fitLater()
    }

    /// Once the window has stopped changing size, records it at its own size. During a take, that starts another file.
    private func fitLater() {
        refit?.cancel()
        guard let want = fileSize ?? native, stream != nil, want.width >= 2, want.height >= 2 else { return }
        // The same shape and size, give or take rounding.
        guard abs(want.width - asked.width) > 4 || abs(want.height - asked.height) > 4 || (fileSize != nil && want != asked) else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let stream = self.stream else { return }
            let want = self.fileSize ?? want
            self.asked = want
            stream.updateConfiguration(self.setup(want, sound: self.sound)) { error in
                DispatchQueue.main.async { if error == nil, self.stream === stream, self.asked == want { self.size = want } }
            }
        }
        refit = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (fileSize != nil ? 0 : timing ? 1 : 0.4), execute: work)
    }

    // MARK: Recording

    /// Writes the screen beside the take, from now or from when one is picked. Each size gets a file of its own.
    /// `time` is where the take is right now, nil while paused. It is called in the background.
    /// `voice` writes its sound, whenever `sound` is on.
    package func begin(_ url: @escaping (Int) -> URL, voice: VoiceWriter? = nil, time: @escaping () -> CMTime?) {
        timing = true
        queue.async { [self] in
            self.voice = voice
            activity.reset()
            writer = ScreenWriter(url: url(0), activity: activity)
            finishing = DispatchGroup()
            troubles = []
            lost = 0
            source = 0
            urls = url
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 1.0 / 30)
            t.setEventHandler { [weak self] in
                guard let self, let latest = self.latest, let now = time(), let writer = self.writer(for: latest, at: now.seconds) else { return }
                // A still screen sends nothing. Once a second keeps the file healthy.
                guard self.fresh && !self.filmed || now.seconds - writer.last >= 1 else { return }
                self.fresh = false
                writer.append(latest, at: now)
            }
            t.resume()
            timer = t
        }
    }

    /// On `queue`. The file for this picture: the one being written, or the next one when the size is another.
    private func writer(for image: CVPixelBuffer, at now: Double) -> ScreenWriter? {
        guard let writer, let urls else { return nil }
        let dims = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        guard let old = writer.size, old != dims, source + 1 < Self.most else { return writer }
        close(writer, at: now)
        source += 1
        let next = ScreenWriter(url: urls(source), activity: activity), n = source, crop = look.flatMap { $0.frame == dims ? $0.crop : nil }
        self.writer = next
        fresh = true
        DispatchQueue.main.async {
            self.onSource?(n, now, crop)
            if n + 1 >= Self.most, self.timing { self.fileSize = dims; self.fitLater() }
        }
        return next
    }

    // MARK: A camera in place of a screen

    /// A picture of a desk or a board. `t`: where it goes in the take, nil while there is none or it is paused. On any queue.
    package func film(_ image: CVPixelBuffer, at t: CMTime?) {
        queue.async { [self] in
            filmed = true
            latest = image
            // At its own time, not when a timer looks: a hand that moves stays smooth, and in step with your voice.
            if let t, let writer = writer(for: image, at: t.seconds) { writer.append(image, at: t) }
            let size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
            if size != filmSize {
                filmSize = size
                DispatchQueue.main.async { self.onChange?(size, nil) }
            }
            show(image)
        }
    }

    /// Its picture stopped. The file holds the last one until it is back, so it stays as long as the take.
    package func filmStopped() {
        queue.async { [self] in
            guard filmSize != nil else { return }
            filmSize = nil
            DispatchQueue.main.async { self.onChange?(nil, nil) }
        }
    }

    /// The last filmed picture again, after how it is looked at changed.
    package func showAgain() { queue.async { [self] in if filmed, let latest { show(latest) } } }

    /// The next picture as filmed, or the last one there was.
    package func lastFilmed(_ done: @escaping (CVPixelBuffer?) -> Void) { queue.async { [self] in done(filmed ? latest : nil) } }

    /// On `queue`. One at a time: when the Mac is busy the preview skips, never the file.
    private func show(_ image: CVPixelBuffer) {
        guard !isShowing else { return }
        isShowing = true
        showing.async { [self] in
            SecondCapture.show(develop?(image) ?? image, in: display)
            queue.async { self.isShowing = false }
        }
    }

    /// Closes the files. `done` is called on the main thread, with what went wrong with the picture, and with the sound.
    package func finish(at end: Double, done: @escaping (String?, String?) -> Void) {
        fileSize = nil
        timing = false
        fitLater()
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            if let w = writer { close(w, at: end) }
            writer = nil
            let unheard = voice?.finish(at: end)
            voice = nil
            finishing.notify(queue: queue) { [self] in
                let problem = troubles.first
                DispatchQueue.main.async { done(problem, unheard) }
            }
        }
    }

    /// On `queue`.
    func got(_ image: CVPixelBuffer) {
        latest = image
        fresh = true
    }

    func onQueue(_ body: @escaping () -> Void) { queue.async(execute: body) }

    /// On `queue`.
    private func close(_ w: ScreenWriter, at end: Double) {
        finishing.enter()
        let group = finishing
        lost += w.lost
        w.finish(at: end) { [queue] problem in
            queue.async {
                if let problem { self.troubles.append(problem) }
                group.leave()
            }
        }
    }
}

extension ScreenCapture: SCContentSharingPickerObserver {
    package func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { if self.isFor(stream) { self.take(filter) } }
    }

    package func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async {
            guard self.isFor(stream), self.stream == nil else { return }
            picker.isActive = false
            self.onCancel?()
        }
    }

    package func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async {
            guard self.isFor(nil) else { return }
            self.onProblem?("Could not open the screen picker: \(error.localizedDescription)")
            if self.stream == nil { self.onCancel?() }
        }
    }
}

extension ScreenCapture: SCStreamDelegate, SCStreamOutput {
    package func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { if self.stream === stream { self.ended() } }
    }

    package func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        // Only from the stream there is, and only while nothing on the hidden list can be in it.
        guard let now = lock.withLock({ live }), now.stream == ObjectIdentifier(stream) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sb)
        if type == .audio {
            if hears, let voice, now.gate?.hears(time) != false, let samples = VoiceWriter.mono(sb) { voice.append(samples, pts: CMSampleBufferGetPresentationTimeStamp(sb)) }
            return
        }
        guard type == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete, let image = CMSampleBufferGetImageBuffer(sb),
              now.gate?.lets(time) != false else { return }
        got(image)
        func rect(_ key: SCStreamFrameInfo) -> CGRect? { (info[key] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        func number(_ key: SCStreamFrameInfo) -> CGFloat? { (info[key] as? NSNumber).map { CGFloat(truncating: $0) } }
        let window = style == .window
        if window || style == .application, let part = window ? rect(.contentRect) : rect(.boundingRect) ?? rect(.contentRect) {
            let new = Self.look(frame: CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image)),
                                content: part, scale: number(.scaleFactor) ?? 1, zoom: number(.contentScale) ?? 1)
            if new != look {
                look = new
                DispatchQueue.main.async { if self.stream === stream { self.seen(new, window: window) } }
            }
        }
        onPicture?(image, cropNow(image))
        if let list = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(list) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        if display.status == .failed { display.flush() }
        display.enqueue(sb)
    }
}

/// The screen's own file, on the take's timeline.
package final class ScreenWriter {
    private(set) var last = -1.0
    private(set) var count = 0
    /// Pictures that came while the encoder was still busy.
    private(set) var lost = 0
    private(set) var size: CGSize?
    private let url: URL
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var held: CVPixelBuffer?
    private var problem: String?

    private let activity: VideoActivity
    init(url: URL, activity: VideoActivity = VideoActivity()) {
        self.url = url
        self.activity = activity
    }

    func append(_ image: CVPixelBuffer, at t: CMTime) {
        guard problem == nil else { return }
        let dims = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        if writer == nil {
            do { try open(dims) } catch { problem = error.localizedDescription; return }
            // Starts at zero like the camera, even if the screen was picked later.
            if t.seconds > 0.001 { put(image, .zero) }
        }
        guard dims == size else { return }
        put(image, t)
    }

    private func put(_ image: CVPixelBuffer, _ t: CMTime) {
        guard let input, let adaptor, t.seconds > last else { return }
        guard input.isReadyForMoreMediaData else { lost += 1; return }
        if adaptor.append(image, withPresentationTime: t) {
            last = t.seconds
            activity.accept()
            held = image
            count += 1
        } else {
            problem = writer?.error?.localizedDescription ?? "The screen file stopped accepting frames"
        }
    }

    private func open(_ dims: CGSize) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { throw RecorderError("\(url.lastPathComponent) already exists") }
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        w.movieFragmentInterval = TakeWriter.piece
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: Int(dims.width), AVVideoHeightKey: Int(dims.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Self.bits(dims), AVVideoMaxKeyFrameIntervalDurationKey: 1],
        ])
        i.expectsMediaDataInRealTime = true
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i)
        guard w.canAdd(i) else { throw RecorderError("This Mac cannot record that screen size") }
        w.add(i)
        guard w.startWriting() else { throw w.error ?? RecorderError("Could not start the screen file") }
        w.startSession(atSourceTime: .zero)
        (writer, input, adaptor, size) = (w, i, a, dims)
    }

    /// Enough for small text, at any size.
    static func bits(_ size: CGSize) -> Int { min(max(Int(size.width * size.height * 30 * 0.15), 20_000_000), 60_000_000) }

    func finish(at end: Double, done: @escaping (String?) -> Void) {
        guard let writer, let input, writer.status == .writing else { return done(problem) }
        if let held, end - 0.01 > last { put(held, CMTime(seconds: end - 0.01, preferredTimescale: 48000)) }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: max(end, last + 0.01), preferredTimescale: 48000))
        writer.finishWriting { done(self.problem ?? (writer.status == .completed ? nil : writer.error?.localizedDescription)) }
    }
}
