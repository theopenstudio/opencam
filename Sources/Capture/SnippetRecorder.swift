import AVFoundation
import CoreGraphics
import Document
import ScreenCaptureKit

/// What a quick screen recording films.
package enum SnippetTarget {
    /// A part of a display, in points from its top left.
    case area(CGDirectDisplayID, CGRect)
    case window(CGWindowID)
    case display(CGDirectDisplayID)
    /// Picked in macOS's own picker, which needs no permission.
    case picked(SCContentFilter)
}

package struct SnippetResult {
    package let files: TakeFiles
    package let startedAt: Date
    package let duration: Double
    package let width: Int, height: Int, fps: Double, dropped: Int
    /// The face, filmed at the same time.
    package let face: SecondResult?
    /// The Mac's own sound was written beside the take.
    package let hasSound: Bool
    package let problem: String?
}

/// A quick screen recording. The screen is the take's main picture, so the video has the shape of what was picked, and everything that works on a take works on it.
/// The mic goes in the take's WAV, the face in a file of its own as camera 2, the Mac's sound in another. All on one clock, the Mac's.
/// It shares nothing with `CaptureEngine`: the main window's camera and mic are left as they are.
/// Call from the main thread.
package final class SnippetRecorder: NSObject {
    package enum State: Equatable { case idle, starting, recording, paused, finishing }

    package private(set) var state = State.idle { didSet { if state != oldValue { onState?(state) } } }
    package var onState: ((State) -> Void)?
    /// How loud the mic is, 0 to 1, about ten times a second.
    package var onLevel: ((Float) -> Void)?
    /// Something is missing, and the recording goes on.
    package var onTrouble: ((String) -> Void)?
    /// What `onTrouble` said is over.
    package var onFine: ((String) -> Void)?
    /// Whether the hidden list is applied. nil: it is no whole monitor or part of one.
    package var hidesNow: Bool? { watches.last?.applies }
    /// The files are closed.
    package var onFinish: ((SnippetResult) -> Void)?
    package static let fps = 30.0

    let work = DispatchQueue(label: "recorder.snippet", qos: .userInteractive)
    private let micQueue = DispatchQueue(label: "recorder.snippet.mic")
    private var stream: SCStream?  // main
    private var files: TakeFiles?  // main
    private var startedAt = Date()  // main
    private var endedBy: String?  // main
    private weak var face: SecondCapture?  // main
    /// Which start this is. macOS can take long to answer, and the answer to an old one is not for a new one.  main
    private var turn = 0
    /// The size of the video. It stays the same when something else is picked in the middle.  main
    private var size = CGSize.zero
    private var hasSound = false  // main

    private var mic: AVCaptureSession?  // micQueue
    private var micID: String?  // main
    private let micOut = AVCaptureAudioDataOutput()

    private let lock = NSLock()
    private var _take: TakeWriter?
    private var _second: SecondWriter?
    /// What the mic's times are on.
    private var _micClock: CMClock?
    private var take: TakeWriter? { lock.withLock { _take } }
    /// The one whose pictures count, and whether one has come from it.
    private var _source: ObjectIdentifier?, _came = false, _gate: HideGate?

    // On `work`.
    private var latest: CVPixelBuffer?
    private var format: CMVideoFormatDescription?
    private var timer: DispatchSourceTimer?
    private var voice: VoiceWriter?
    private var level: Float = 0, levelAt = Date.distantPast
    private var told = false

    var mac = HideMac.real
    var board = HideBoard.shared
    /// As `ScreenCapture.onAsk`, for a whole monitor from the picker.
    package var onAsk: ((@escaping (Bool) -> Void) -> Void)?
    private var watches: [HideWatch] = []  // main: of the streams there are

    package override init() {
        super.init()
        micOut.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000.0, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        micOut.setSampleBufferDelegate(self, queue: work)
        NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let session = n.object as? AVCaptureSession, self.micQueue.sync(execute: { session === self.mic }) else { return }
            self.onTrouble?("The mic stopped. The screen is still being recorded.")
        }
    }

    private static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    // MARK: The mic

    /// Opens the mic before anything is recorded, so the first word is in it. nil: no mic.
    package func listen(to device: AVCaptureDevice?) {
        guard device?.uniqueID != micID else { return }
        micID = device?.uniqueID
        micQueue.async { [self] in
            if let old = mic {
                old.stopRunning()
                old.beginConfiguration()
                old.inputs.forEach(old.removeInput)
                old.removeOutput(micOut)
                old.commitConfiguration()
                mic = nil
            }
            guard let device else { return }
            let session = AVCaptureSession()
            do {
                let input = try AVCaptureDeviceInput(device: device)
                session.beginConfiguration()
                guard session.canAddInput(input), session.canAddOutput(micOut) else { throw RecorderError("it is in use") }
                session.addInput(input)
                session.addOutput(micOut)
                session.commitConfiguration()
                session.startRunning()
                mic = session
                lock.withLock { _micClock = session.synchronizationClock }
            } catch {
                DispatchQueue.main.async { self.onTrouble?("\(device.localizedName) could not be used: \(error.localizedDescription)") }
            }
        }
    }

    // MARK: Start

    /// Names nobody has used, in a project's media folder.
    package static func newFiles(in folder: URL) throws -> TakeFiles { try CaptureEngine.newFiles(root: folder, date: Date(), folder: folder) }

    /// The face's file and its time against the screen's, from its first picture on. For the note that saves a recording that is cut short.
    package var faceFile: (url: URL, offset: Double)? {
        guard let second = lock.withLock({ _second }), let offset = second.offset else { return nil }
        return (second.url, offset)
    }

    /// The size of the video that is being recorded.
    package var frame: CGSize { size }

    /// Every pixel of it. Even numbers, for the encoder.
    package static func pixels(_ size: CGSize, scale: CGFloat) -> CGSize {
        ScreenCapture.even(CGSize(width: size.width * scale, height: size.height * scale))
    }

    /// `hide`: windows of ours that must not be in the picture. `face`: a camera that is running already.
    /// `size`: of the recording this goes into. Another shape gets black bars. nil: every pixel of what was picked.
    @MainActor package func start(_ target: SnippetTarget, files: TakeFiles, face: SecondCapture?, sound: Bool, hide: [CGWindowID], size fixed: CGSize? = nil) async throws {
        guard state == .idle else { return }
        state = .starting
        turn += 1
        let mine = turn
        do {
            let (filter, source, seen, watch) = try await look(at: target, hide: hide)
            guard state == .starting, mine == turn else { return }
            size = fixed ?? seen
            hasSound = sound
            let setup = Self.setup(size, seen: seen, source: source, sound: sound)
            let new = try open(filter, setup, sound: sound)
            use(new, watch)
            stream = new
            begin(files, face: face, sound: sound)
            try await new.startCapture()
            // Stopped meanwhile, when there was nothing to stop yet.
            if stream !== new { try? await new.stopCapture() } else { follow(new, watch, setup, target) }
        } catch {
            guard mine == turn, state == .starting else { return }
            stream = nil
            abandon()
            throw error
        }
    }

    private func open(_ filter: SCContentFilter, _ setup: SCStreamConfiguration, sound: Bool) throws -> SCStream {
        let new = SCStream(filter: filter, configuration: setup, delegate: self)
        try new.addStreamOutput(self, type: .screen, sampleHandlerQueue: work)
        if sound { try new.addStreamOutput(self, type: .audio, sampleHandlerQueue: work) }
        return new
    }

    private func use(_ one: SCStream, _ watch: HideWatch?) {
        lock.withLock { (_source, _came, _gate) = (ObjectIdentifier(one), false, watch?.gate) }
        if let watch { watches.append(watch) }
    }

    /// The stream runs: from now on its filter follows the hidden list.
    private func follow(_ stream: SCStream, _ watch: HideWatch?, _ setup: SCStreamConfiguration, _ target: SnippetTarget) {
        guard let watch else { return }
        let id: CGDirectDisplayID? = switch target {
        case .display(let id), .area(let id, _): id
        case .picked(let filter): ScreenCapture.monitor(filter)
        case .window: nil
        }
        watch.started(.init(update: { content, plan, done in
            do {
                guard let id else { throw RecorderError("OpenCam could not tell which monitor that is.") }
                stream.updateContentFilter(try HideWatch.filter(content, plan, display: id)) { error in DispatchQueue.main.async { done(error) } }
            } catch { done(error) }
        }, ask: { [weak stream] in stream?.updateConfiguration(HideWatch.nudged(setup)) { _ in } }))
    }

    private func drop(_ watch: HideWatch?) {
        watch?.end()
        watches.removeAll { $0 === watch }
    }

    private func unwatch() {
        watches.forEach { $0.end() }
        watches = []
    }

    /// Something else on the screen, in the same video. Only while it's paused. When it can't be recorded, what was there before stays, and nothing is lost.
    @MainActor package func change(to target: SnippetTarget, hide: [CGWindowID]) async throws {
        guard state == .paused, let old = stream else { return }
        let mine = turn
        let (filter, source, seen, watch) = try await look(at: target, hide: hide)
        guard state == .paused, mine == turn, stream === old else { return }
        let setup = Self.setup(size, seen: seen, source: source, sound: hasSound)
        let new = try open(filter, setup, sound: hasSound)
        let before = lock.withLock { _gate }, kept = watches
        // Its pictures count from its first one. Until then the last one from before is held.
        use(new, watch)
        stream = new
        do {
            try await new.startCapture()
            if stream === new { follow(new, watch, setup, target) }
            for _ in 0..<150 where !lock.withLock({ _came }) && stream === new { try await Task.sleep(for: .milliseconds(20)) }
            // Stopped meanwhile.
            guard stream === new else { try? await new.stopCapture(); try? await old.stopCapture(); return }
            guard lock.withLock({ _came }) else { throw RecorderError("macOS sent no picture of it.") }
            kept.forEach(drop)
            try? await old.stopCapture()
        } catch {
            guard stream === new else { try? await old.stopCapture(); return }
            drop(watch)
            lock.withLock { (_source, _came, _gate) = (ObjectIdentifier(old), false, before) }
            stream = old
            // What changed meanwhile reached the old filter, and its new picture was not listened to.
            kept.forEach { $0.changed() }
            try? await new.stopCapture()
            throw error
        }
    }

    /// Where a picture of one shape goes in a video of another: as big as fits, in the middle.
    package static func fitted(_ seen: CGSize, in size: CGSize) -> CGRect {
        guard seen.width > 0, seen.height > 0 else { return CGRect(origin: .zero, size: size) }
        let k = min(size.width / seen.width, size.height / seen.height), w = seen.width * k, h = seen.height * k
        // A pixel or two is rounding, not a bar.
        if size.width - w < 3, size.height - h < 3 { return CGRect(origin: .zero, size: size) }
        return CGRect(x: ((size.width - w) / 2).rounded(), y: ((size.height - h) / 2).rounded(), width: w.rounded(), height: h.rounded())
    }

    private static func setup(_ size: CGSize, seen: CGSize, source: CGRect?, sound: Bool) -> SCStreamConfiguration {
        let setup = SCStreamConfiguration()
        setup.width = Int(size.width)
        setup.height = Int(size.height)
        if let source { setup.sourceRect = source }
        setup.scalesToFit = true
        let place = fitted(seen, in: size)
        if place.size != size {
            setup.destinationRect = place
            setup.backgroundColor = .black
        }
        setup.captureResolution = .best
        setup.queueDepth = 6
        setup.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        setup.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        setup.showsCursor = true
        setup.ignoreShadowsSingleWindow = true
        if sound {
            setup.capturesAudio = true
            setup.excludesCurrentProcessAudio = true
            setup.sampleRate = 48_000
            setup.channelCount = 1
        }
        return setup
    }

    /// The filter, the part of it, its size, and for a whole monitor what keeps the hidden list out of it, ready before the first picture.
    @MainActor private func look(at target: SnippetTarget, hide: [CGWindowID]) async throws -> (SCContentFilter, CGRect?, CGSize, HideWatch?) {
        func size(_ filter: SCContentFilter) -> CGSize { Self.pixels(filter.contentRect.size, scale: CGFloat(filter.pointPixelScale)) }
        switch target {
        case .window(let id):
            let all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let one = all.windows.first(where: { $0.windowID == id }) else { throw RecorderError("That window is closed.") }
            let filter = SCContentFilter(desktopIndependentWindow: one)
            return (filter, nil, size(filter), nil)
        case .display(let id):
            let (filter, watch) = try await whole(id, watcher(own: true, hide: Set(hide)))
            return (filter, nil, size(filter), watch)
        case .area(let id, let rect):
            let (filter, watch) = try await whole(id, watcher(own: true, hide: Set(hide)))
            return (filter, rect, Self.pixels(rect.size, scale: CGFloat(filter.pointPixelScale)), watch)
        case .picked(let picked):
            // One window or app is what was picked.
            guard picked.style == .display else { return (picked, nil, size(picked), nil) }
            let watch = watcher(own: false, hide: nil)
            if board.list.isEmpty { return (picked, nil, size(picked), watch) }
            if !mac.allowed() {
                guard let onAsk, await withCheckedContinuation({ done in onAsk { done.resume(returning: $0) } }) else { throw RecorderError(HideWatch.refused) }
                watch.anyway = true
                return (picked, nil, size(picked), watch)
            }
            guard let id = ScreenCapture.monitor(picked) else { throw RecorderError("OpenCam could not tell which monitor that is. Pick it again.") }
            let (filter, _) = try await whole(id, watch)
            return (filter, nil, size(filter), watch)
        }
    }

    private func watcher(own: Bool, hide: Set<CGWindowID>?) -> HideWatch {
        let watch = HideWatch(mac: mac, board: board, own: { own }, hide: hide)
        watch.onProblem = { [weak self] why in self?.onTrouble?(why) }
        watch.onFine = { [weak self] why in self?.onFine?(why) }
        watch.onAsk = { [weak self] in self?.onAsk }
        return watch
    }

    @MainActor private func whole(_ id: CGDirectDisplayID, _ watch: HideWatch) async throws -> (SCContentFilter, HideWatch) {
        try await withCheckedThrowingContinuation { done in
            watch.prepare { result in done.resume(with: Result { let (content, plan) = try result.get(); return (try HideWatch.filter(content, plan, display: id), watch) }) }
        }
    }

    /// Everything but the screen itself, so a test can hand over pictures of its own.
    func begin(_ files: TakeFiles, face: SecondCapture? = nil, sound: Bool = false) {
        if state == .idle { state = .starting }
        self.files = files
        self.face = face
        startedAt = Date()
        endedBy = nil
        let take = TakeWriter(files: files, codec: .hevc, fps: Self.fps, channels: 1)
        take.onProblem = { [weak self] why in DispatchQueue.main.async { self?.stop(because: why) } }
        var second: SecondWriter?
        if let face, face.isRunning {
            let w = SecondWriter(url: SecondResult.url(beside: files), fps: face.fps) { [weak take, weak face] t in
                take?.map(CMSyncConvertTime(t, from: face?.clock ?? CMClockGetHostTimeClock(), to: CMClockGetHostTimeClock()))
            }
            w.onProblem = { [weak self] why in DispatchQueue.main.async { self?.onTrouble?("Your camera stopped: \(why). The screen is still being recorded.") } }
            face.onFrame = { [weak w] in w?.appendVideo($0) }
            second = w
        }
        lock.withLock { (_take, _second) = (take, second) }
        work.async { [self] in
            voice = sound ? VoiceWriter(url: Guest.voiceURL(for: files.movie), take: take) : nil
            told = false
            latest = nil
            // Strict, or macOS may hold the timer back to save power, and fewer pictures are written.
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: work)
            t.schedule(deadline: .now(), repeating: 1 / Self.fps, leeway: .milliseconds(2))
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume()
            timer = t
        }
    }

    /// Nothing was recorded.
    private func abandon() {
        unwatch()
        face?.onFrame = nil
        lock.withLock { (_take, _second) = (nil, nil) }
        work.async { [self] in
            timer?.cancel()
            (timer, voice, latest) = (nil, nil, nil)
        }
        files = nil
        state = .idle
    }

    /// On `work`. A picture thirty times a second, also of a screen where nothing moves: macOS sends only what changed.
    private func tick() {
        guard let latest, let take else { return }
        if format.map({ !CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: latest) }) ?? true {
            format = nil
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: latest, formatDescriptionOut: &format)
        }
        guard let format else { return }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(Self.fps)), presentationTimeStamp: Self.now, decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: latest, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sb)
        guard let sb else { return }
        take.appendVideo(sb)
        guard !told, take.hasStarted else { return }
        told = true
        DispatchQueue.main.async { [self] in if state == .starting { state = .recording } }
    }

    /// A picture of the screen. On any queue.
    func got(_ image: CVPixelBuffer) { work.async { self.latest = image } }

    // MARK: While it records

    /// Seconds recorded so far, without the pauses.
    package var seconds: Double { take?.seconds(at: Self.now) ?? 0 }

    package func pause() {
        guard state == .recording else { return }
        take?.pause(at: Self.now)
        state = .paused
    }

    package func resume() {
        guard state == .paused else { return }
        take?.resume(at: Self.now)
        state = .recording
    }

    /// Silence is written while it's on.
    package func mute(_ on: Bool) { take?.setMuted(on, at: Self.now) }

    // MARK: The end

    /// `because`: it ended by itself. Everything up to now is kept.
    package func stop(because why: String? = nil) {
        // Not even begun: macOS is still being asked for the picture.
        if state == .starting, files == nil { return abandon() }
        guard state == .recording || state == .paused || state == .starting, let take, let files else { return }
        take.pause(at: Self.now)  // nothing after this moment is kept
        endedBy = why
        state = .finishing
        unwatch()
        stream?.stopCapture { _ in }
        stream = nil
        let second = lock.withLock { _second }, began = startedAt, size = { (s: TakeWriter.Summary) in (s.width, s.height) }
        // Sound already on its way still gets in.
        work.asyncAfter(deadline: .now() + 0.2) { [self] in
            timer?.cancel()
            timer = nil
            latest = nil
            let voice = voice
            self.voice = nil
            lock.withLock { (_take, _second) = (nil, nil) }
            take.finish { [self] s in
                work.async { [self] in
                    let unheard = voice?.finish(at: s.duration)
                    let heard = voice.map { FileManager.default.fileExists(atPath: $0.url.path) } ?? false
                    let deliver = { (face: SecondResult?) in
                        DispatchQueue.main.async { [self] in
                            self.face?.onFrame = nil
                            self.files = nil
                            let why = endedBy ?? s.problem ?? unheard ?? face?.problem
                            state = .idle
                            onFinish?(SnippetResult(files: files, startedAt: began, duration: s.duration, width: size(s).0, height: size(s).1,
                                                    fps: Self.fps, dropped: s.dropped, face: face?.duration ?? 0 > 0 ? face : nil, hasSound: heard, problem: why))
                        }
                    }
                    guard let second else { return deliver(nil) }
                    second.finish { f in
                        deliver(SecondResult(file: second.url, offset: f.offset, duration: f.duration, width: f.width, height: f.height, problem: f.problem))
                    }
                }
            }
        }
    }
}

extension SnippetRecorder: SCStreamDelegate, SCStreamOutput {
    package func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [self] in
            guard self.stream === stream else { return }
            // Stopped in the menu bar's own screen recording menu, which is as good a Stop as ours.
            let asked = (error as? SCStreamError)?.code == .userStopped
            stop(because: asked ? nil : "What was being recorded went away, so the recording stopped. Everything up to then is saved.")
        }
    }

    package func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        let (ours, gate) = lock.withLock { (_source == ObjectIdentifier(stream), _gate) }
        guard ours else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sb)
        if type == .audio {
            if let voice, gate?.hears(time) != false, let samples = VoiceWriter.mono(sb) { voice.append(samples, pts: CMSampleBufferGetPresentationTimeStamp(sb)) }
            return
        }
        guard type == .screen, let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete, let image = CMSampleBufferGetImageBuffer(sb),
              gate?.lets(time) != false else { return }
        latest = image  // on `work` already
        lock.withLock { _came = true }
    }
}

extension SnippetRecorder: AVCaptureAudioDataOutputSampleBufferDelegate {
    package func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let fmt = CMSampleBufferGetFormatDescription(sb), let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee,
              asbd.mFormatID == kAudioFormatLinearPCM, asbd.mBitsPerChannel == 32, asbd.mChannelsPerFrame > 0, let block = CMSampleBufferGetDataBuffer(sb) else { return }
        let count = CMBlockBufferGetDataLength(block) / 4
        guard count > 0 else { return }
        var samples = [Float](repeating: 0, count: count)
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 4, destination: &samples)
        let host = CMClockGetHostTimeClock(), clock = lock.withLock { _micClock } ?? host
        hear(samples, channels: Int(asbd.mChannelsPerFrame), at: CMSyncConvertTime(CMSampleBufferGetPresentationTimeStamp(sb), from: clock, to: host))
    }

    /// On `work`, or before anything is recorded.
    func hear(_ samples: [Float], channels: Int, at pts: CMTime) {
        level = max(level, samples.reduce(0) { max($0, abs($1)) })
        if Date().timeIntervalSince(levelAt) > 0.1 {
            let now = level
            (level, levelAt) = (0, Date())
            DispatchQueue.main.async { self.onLevel?(now) }
        }
        take?.appendAudio(samples, channels: channels, pts: pts)
    }
}
