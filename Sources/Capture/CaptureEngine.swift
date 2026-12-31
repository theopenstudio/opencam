import AVFoundation
import CoreAudio
import Document
import Foundation
import IOKit

/// Camera and mic capture. Public API: main thread. Samples: `work`. Session changes: `sessionQueue`.
package final class CaptureEngine: NSObject, CaptureControlling {
    package weak var delegate: CaptureEngineDelegate?
    package let session: AVCaptureSession

    package private(set) var state: EngineState = .idle {
        didSet { if state != oldValue { delegate?.engine(didChangeState: state) } }
    }
    package private(set) var videoDevices: [DeviceInfo] = []
    /// Physically available devices, including ones the person hid.
    package private(set) var detectedVideoDevices: [DeviceInfo] = []
    package private(set) var audioDevices: [DeviceInfo] = []
    /// What each connected mic is: one of its own, a camera's, the Mac's.
    package private(set) var micFacts: [MicFacts] = []
    package private(set) var selectedVideoID: String?
    package private(set) var selectedAudioID: String?
    package private(set) var formats: [FormatInfo] = []
    package private(set) var activeFormat: FormatInfo?
    package private(set) var isMuted = false
    package private(set) var ownCard = UserDefaults.standard.bool(forKey: "ownCard")
    private var standIn: StandIn?
    /// The size of the black picture for a take with no camera, while one is wanted.
    private var withoutCamera: CGSize?  // main
    /// The camera for reference that sends nothing. The Mac's own does that when its lid is closed.
    private var quiet: String?  // main
    private var wantsFrame: ((CVPixelBuffer) -> Void)?  // lock
    private var wantsThumbnail: ((CGImage) -> Void)?  // lock
    private var lastFrames = Date()  // main
    package var noReference: Bool { ownCard && quiet != nil }
    package private(set) var currentFiles: TakeFiles?
    /// A second camera, for a picture only: the id of its device, or nil. Remembered. Never the same as the first.
    package private(set) var secondID: String? = UserDefaults.standard.string(forKey: "secondID")
    /// What it is for. `angle` is camera 2, as always. A desk or a board is a screen, which gets every picture through `onFilm`.
    package private(set) var secondJob = CameraJob.saved  // main
    /// The cameras there are, and what each can do. Read again when they change.
    package private(set) var jobCameras: [JobCamera] = []  // main
    /// Each picture of the desk or the board, and where it goes in the take: nil when none is running, or it is paused. On the camera's queue.
    package var onFilm: ((CVPixelBuffer, CMTime?) -> Void)? {
        get { lock.withLock { _onFilm } }
        set { lock.withLock { _onFilm = newValue } }
    }
    /// Its pictures come, or have stopped: a phone call, a cable, out of range. Main thread.
    package var onFilming: ((Bool) -> Void)?
    private var filmWatch = FilmWatch()  // main
    private var filmLooked = 0.0  // main
    /// Tells people, in a few words, that the second camera has a problem. The take goes on.
    package var onSecondProblem: ((String) -> Void)?
    /// A small live picture of the second camera, on a background queue.
    package var secondPicture: ((CGImage) -> Void)?
    /// Tells people, in a few words, that the camera's picture changed size in the middle of a take, and nil when it is back. No sound.
    package var onPictureChange: ((String?) -> Void)?
    /// A camera or mic of the take was unplugged, and it goes on without: what to say until it is back. nil: everything is there again. Main thread.
    package var onDevices: ((_ missing: String?, _ back: String?) -> Void)?
    /// The camera sent its picture inside black bands, so it was set to the same size the other way up. Says so in a few words.
    package var onTurned: ((String) -> Void)?
    /// Formats turned away from because of black bands, so a camera that bands both ways is not turned back and forth.
    private var turnedFrom: Set<String> = []  // main
    private var watch: PictureWatch?  // main, only in a take
    /// The same between takes, so the next one starts at the camera's own size. For which format.
    private var idleWatch: (format: String, attempt: Int, watch: PictureWatch)?  // main
    private var pictureNotes: [PictureNote] = []  // main
    private var chosen: Choice?  // main: the format the person chose, set again when another app changes it
    private var second: SecondCapture?  // main, only once a second camera is chosen
    private var recordedSecondName: String?  // main, even if the camera is removed

    /// Where takes go. Tests point this elsewhere.
    package var projectFolder: URL?
    var root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Recordings/Recorder")

    private let sessionQueue = DispatchQueue(label: "recorder.session")
    private let hold = CameraHold()  // sessionQueue
    private let work = DispatchQueue(label: "recorder.work", qos: .userInteractive)
    private let videoOut = AVCaptureVideoDataOutput()
    private let audioOut = AVCaptureAudioDataOutput()
    private var videoInput: AVCaptureDeviceInput?  // sessionQueue
    private var audioInput: AVCaptureDeviceInput?  // sessionQueue
    private var cameraOK = false, micOK = false
    private var writer: TakeWriter?  // main
    private var startedAt = Date()
    private var cameraAttempt = 0  // main
    private var reconnecting = false  // main
    private var lensWatch = LensWatch()  // main
    private var usedCamera: AVCaptureDevice?  // main
    /// The lens to go back to, while it is being said again.
    private var lensDue: (device: AVCaptureDevice, ultraWide: Bool)?  // main
    private var takeCodec = VideoCodecChoice.hevc
    private var endingProblem: String?
    private var devices: TakeDevices?  // main, only in a take
    private var startedTime = CMTime.zero, takeSize = (w: 0, h: 0), takeFormat: String?  // main
    private var revived = 0, lastRevive = Date.distantPast  // main
    private var timer: Timer?
    private var lastTick = Date()
    private var lastDeviceCheck = Date.distantPast

    private let lock = NSLock()  // guards everything below
    private var _tap: ((CMSampleBuffer) -> Void)?
    private var _pictures: ((CGImage, Double) -> Void)?
    private var lastPicture = -10.0
    private var face: AVSampleBufferDisplayLayer?, inPill: AVSampleBufferDisplayLayer?
    private let small = SmallPictures()
    private var liveWriter: TakeWriter?
    package func writingCamera(second: Bool) -> Bool {
        let signal = lock.withLock { second ? liveSecond?.videoActivity : liveWriter?.videoActivity }
        return signal?.recent == true
    }

    private var liveSecond: SecondWriter?
    private var secondPreviewSink: ((CVPixelBuffer) -> Void)?
    package func watchAngle(_ sink: ((CVPixelBuffer) -> Void)?) {
        lock.withLock { secondPreviewSink = sink }
    }

    private var _onFilm: ((CVPixelBuffer, CMTime?) -> Void)?
    private var films = CameraJob.saved.kind != nil
    /// A moment on the second camera's clock, in the take. nil: no take.
    private var secondTime: ((CMTime) -> CMTime?)?
    private var frameCount = 0
    private var arriving = (w: 0, h: 0)
    /// Checks in a row, about one a second, that found black bands at both ends of the picture.
    private var bandsInARow = 0
    private var camera = CameraReport()
    private var micChannels = 0
    private var lastAudioAt = Date.distantPast
    private var levelPeak: Float = 0, levelSum: Float = 0, levelCount = 0

    package var audioBufferTap: ((CMSampleBuffer) -> Void)? {
        get { lock.withLock { _tap } }
        set { lock.withLock { _tap = newValue } }
    }

    /// The camera's next frame, once, in the background.
    package func nextFrame(_ done: @escaping (CVPixelBuffer) -> Void) { lock.withLock { wantsFrame = done } }
    /// The next camera frame as a small image. Independent of the callback that finds faces.
    package func nextThumbnail(_ done: @escaping (CGImage) -> Void) { lock.withLock { wantsThumbnail = done } }
    /// Camera 2's next frame, once, in the background.
    package func nextSecondFrame(_ done: @escaping (CVPixelBuffer) -> Void) { second?.nextFrame(done) }
    /// Shows camera 2, while something asks for it.
    package let secondDisplay = AVSampleBufferDisplayLayer()
    /// Main thread.
    package var showsSecond = false { didSet { if showsSecond != oldValue { syncSecondDisplay() } } }

    /// Shows the first camera outside the window, while something asks for it. Fed with the frames that come anyway: a second preview in the session would disturb the take.
    package let faceDisplay = AVSampleBufferDisplayLayer()
    /// Main thread.
    package var showsFace = false {
        didSet {
            guard showsFace != oldValue else { return }
            lock.withLock { face = showsFace ? faceDisplay : nil }
            if !showsFace { faceDisplay.flushAndRemoveImage() }
        }
    }
    /// The same frames once more, small, in the pill of presenter mode. It is there also while your face is hidden.
    package let pillDisplay = AVSampleBufferDisplayLayer()
    /// Main thread.
    package var showsPill = false {
        didSet {
            guard showsPill != oldValue else { return }
            lock.withLock { inPill = showsPill ? pillDisplay : nil }
            if !showsPill { pillDisplay.flushAndRemoveImage() }
        }
    }

    package var pictureTap: ((CGImage, Double) -> Void)? {
        get { lock.withLock { _pictures } }
        set { lock.withLock { _pictures = newValue } }
    }

    private var now: CMTime { takeClock.now }
    /// One timeline for a take, also when the device that keeps the session's time is unplugged.
    private let takeClock: TakeClock
    package var fileTime: CMTime? { lock.withLock { liveWriter }?.map(now) }
    package var report: String { lock.withLock { camera }.text }
    package var currentTime: Double { writer?.seconds(at: now) ?? 0 }
    /// The Mac's own clock (`CMClockGetHostTimeClock`) and the take's time at one moment, in seconds. Their difference stays
    /// the same while a part records, so what others record of the same moments can be lined up with it. nil before the first
    /// frame and while paused. Any thread.
    package var clockPair: (host: Double, file: Double)? {
        let host = CMClockGetHostTimeClock(), t = host.time
        guard let file = lock.withLock({ liveWriter })?.map(takeClock.take(t, from: host)), file.isValid else { return nil }
        return (t.seconds, file.seconds)
    }

    // MARK: setup

    package override init() {
        let session = AVCaptureSession()
        self.session = session
        takeClock = TakeClock { .of(session.synchronizationClock ?? CMClockGetHostTimeClock()) }
        super.init()
    }

    package func prepare(completion: @escaping (Bool, Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { cam in
            AVCaptureDevice.requestAccess(for: .audio) { mic in
                DispatchQueue.main.async {
                    self.cameraOK = cam
                    self.micOK = mic
                    self.begin()
                    completion(cam, mic)
                }
            }
        }
    }

    private func begin() {
        guard timer == nil else { return devicesChanged() }
        CameraLook.shareCenterStage()
        videoOut.alwaysDiscardsLateVideoFrames = false
        videoOut.setSampleBufferDelegate(self, queue: work)
        audioOut.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000.0, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        audioOut.setSampleBufferDelegate(self, queue: work)
        sessionQueue.sync {
            session.beginConfiguration()
            if session.canAddOutput(videoOut) { session.addOutput(videoOut) }
            if session.canAddOutput(audioOut) { session.addOutput(audioOut) }
            session.commitConfiguration()
        }
        let nc = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                self?.devicesChanged(gone: name == AVCaptureDevice.wasDisconnectedNotification
                    ? (n.object as? AVCaptureDevice)?.uniqueID : nil)
            }
        }
        nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] n in
            guard let self else { return }
            let error = (n.userInfo?[AVCaptureSessionErrorKey] as? Error) ?? RecorderError("The camera stopped")
            CameraReport.note("Stopped: \(error)")
            guard self.isOn else { return }
            // A take goes on with what is left. What is missing is looked at, and the session starts again below.
            if self.isTaking { self.devicesChanged() } else { self.delegate?.engine(didFail: error) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard self.isOn else { return }
                self.sessionQueue.async { if !self.session.isRunning { self.session.startRunning() } }
            }
        }
        nc.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] _ in
            CameraReport.note("Interrupted")
            guard self?.isOn == true, self?.ownCard == false else { return }
            self?.delegate?.engine(didFail: RecorderError("macOS interrupted the camera. Another app may be using it."))
        }
        lastTick = Date()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        devicesChanged()
    }

    // MARK: on and off

    package private(set) var isOn = false
    package var isReady: Bool {
        let (ch, w, heard) = lock.withLock { (micChannels, arriving.w, lastAudioAt) }
        return isOn && !reconnecting && w > 0 && ch > 0 && Date().timeIntervalSince(heard) < 2 && Date().timeIntervalSince(lastFrames) < 2
    }

    package func turnOn() {
        guard !isOn, timer != nil else { return }
        isOn = true
        if ownCard {
            quiet = nil
            useCamera(pickCamera(cameraOK ? usableCameras() : []))
        } else {
            useCamera(usableCameras().first { $0.uniqueID == selectedVideoID }, format: activeFormat?.id)
        }
        useMic(Self.mics().first { $0.uniqueID == selectedAudioID })
        updateStandIn()
        syncSecond()
        delegate?.engineDevicesChanged()
    }

    /// Takes the devices out of the session, so their lights go off.
    package func turnOff() {
        guard isOn, state == .idle else { return }
        settleLens()
        isOn = false
        cameraAttempt += 1
        syncSecond()
        let shown = activeFormat
        updateStandIn()
        activeFormat = shown
        sessionQueue.async { [self] in
            session.stopRunning()
            session.beginConfiguration()
            for input in [videoInput, audioInput].compactMap({ $0 }) { session.removeInput(input) }
            videoInput = nil
            audioInput = nil
            session.commitConfiguration()
            work.async { [self] in lock.withLock { arriving = (0, 0); micChannels = 0; frameCount = 0 } }
        }
        delegate?.engineDevicesChanged()
    }

    private var isTaking: Bool { state == .recording || state == .paused }

    private func tick() {
        if state == .idle, Date().timeIntervalSince(lastDeviceCheck) >= 4 {
            lastDeviceCheck = Date()
            let available = cameraOK ? Self.cameras().map { DeviceInfo(id: $0.uniqueID, name: $0.localizedName) } : []
            let heard = micOK ? Self.mics().map { DeviceInfo(id: $0.uniqueID, name: $0.localizedName) } : []
            if Set(available) != Set(detectedVideoDevices) || Set(heard) != Set(audioDevices) { devicesChanged() }
        }
        let dt = Date().timeIntervalSince(lastTick)
        lastTick = Date()
        watchFilm(at: ProcessInfo.processInfo.systemUptime)
        let (count, size) = lock.withLock { () -> (Int, (w: Int, h: Int)) in
            defer { frameCount = 0 }
            return (frameCount, arriving)
        }
        let live = count > 0
        if live { lastFrames = Date() }
        if standIn == nil, selectedVideoID != nil, Self.givesUp(ownCard: ownCard, isOn: isOn, waiting: state == .idle || isTaking && writer?.hasStarted == false, silent: Date().timeIntervalSince(lastFrames)) { giveUp() }
        delegate?.engine(didUpdateVideoStats: Double(count) / max(dt, 0.1), dropped: writer?.dropped ?? 0,
                         width: live ? size.w : 0, height: live ? size.h : 0)
        if isTaking { watchPicture(live ? size : (0, 0)) }
        if state == .idle, isOn, lensWatch.tick(live: live && usedCamera?.isSuspended != true,  // paused on the iPhone
                                         now: ProcessInfo.processInfo.systemUptime) { sayLensAgain() }
        if state == .idle, live { turnIfBanded(size); keepPicture(size) }
        if isTaking { keepGoing() }
    }

    /// Nothing that stops sending ends a take: the file goes on with the last picture and with silence, and the devices are asked again.
    private func keepGoing() {
        if Date().timeIntervalSince(lastDeviceCheck) >= 2 {
            lastDeviceCheck = Date()
            takeDevicesChanged()
        }
        guard state == .recording, let take = writer else { return }
        let long = Date().timeIntervalSince(startedAt), at = now
        if !take.hasStarted, long > 3, standIn == nil {
            // The camera went silent in the very first moment. A black picture opens the file, so the sound is kept from the first word on.
            let size = takeSize, began = startedTime
            work.async { if !take.hasStarted, let black = StandIn.one(size.w, size.h, at: began) { take.appendVideo(black, at: began) } }
            if long > 8 { return end(problem: "No video arrived from the camera") }
        }
        work.async { take.carry(to: at) }
        let silent = Date().timeIntervalSince(lock.withLock { lastAudioAt }), dark = Date().timeIntervalSince(lastFrames)
        if min(silent, dark) < 1 { if silent < 1, dark < 1 { revived = 0 } }
        guard long > Self.stuck, silent > Self.stuck, revived < Self.mostTries, Date().timeIntervalSince(lastRevive) > 10 || revived == 0 else { return }
        // Still connected, and it sends nothing: out of the session and in again, a few times.
        (revived, lastRevive) = (revived + 1, Date())
        CameraReport.note("Nothing arrives in a take, asking the devices again (\(revived))")
        if devices?.cameraAway == true {
            // Out of the session: what is not there can keep the rest from starting.
            sessionQueue.async { [self] in
                guard let gone = videoInput, !gone.device.isConnected else { return }
                session.beginConfiguration()
                session.removeInput(gone)
                videoInput = nil
                session.commitConfiguration()
            }
        } else if dark > Self.stuck, !ownCard, standIn == nil, let id = selectedVideoID { putCameraBack(id) }
        if let mic = Self.mics().first(where: { $0.uniqueID == selectedAudioID && $0.isConnected }) { useMic(mic) }
        sessionQueue.async { [self] in if !session.isRunning { session.startRunning() } }
    }

    /// What is connected, against what the take began with.
    private func takeDevicesChanged(gone: String? = nil) {
        guard isTaking, var now = devices else { return }
        func info(_ all: [AVCaptureDevice]) -> [DeviceInfo] { all.filter(\.isConnected).map { DeviceInfo(id: $0.uniqueID, name: $0.localizedName) } }
        let cameras = AVCaptureDevice.DiscoverySession(deviceTypes: Self.cameraTypes, mediaType: .video, position: .unspecified).devices
        let mics = Self.mics()
        let steps = now.update(cameras: info(cameras), mics: info(mics), gone: gone) { left in
            MicChoice.pick(Self.facts(mics.filter { m in left.contains { $0.id == m.uniqueID } }), chosen: Self.chosenMic())?.id
        }
        guard !steps.isEmpty else { return }
        devices = now
        var back: String?
        func note(_ text: String) {
            CameraReport.note(text + " in a take")
            pictureNotes.append(PictureNote(at: writer?.seconds(at: self.now) ?? 0, text: text))
        }
        for step in steps {
            switch step {
            case .cameraAway: note("Camera unplugged")
            case let .cameraBack(id):
                note("Camera is back")
                back = "The camera is back. Still recording."
                putCameraBack(id)
            case let .micAway(to):
                note("Mic unplugged")
                // With none left the session stays as it is: there is nothing to change it to.
                if let to, let mic = mics.first(where: { $0.uniqueID == to }) { useMic(mic) }
            case let .micBack(id):
                note("Mic is back")
                back = back == nil ? "The mic is back. Still recording." : "The camera and the mic are back. Still recording."
                if let mic = mics.first(where: { $0.uniqueID == id }) { useMic(mic) }
            }
        }
        onDevices?(now.words, back)
    }

    /// The take's camera, in the session again with the size it had. The file keeps its size whatever comes.
    private func putCameraBack(_ id: String) {
        guard let device = Self.cameras().first(where: { $0.uniqueID == id }) else { return }
        useCamera(device, format: takeFormat)
        sessionQueue.async { [self] in if let said = hold.take(videoInput?.device) { CameraReport.note(said) } }
    }

    /// Another app can change the camera's size under a take (it opens the same camera). The take keeps its shape and goes on;
    /// this says so, notes it for the timeline, and sets the chosen format again a few times, off the capture thread.
    private func watchPicture(_ size: (w: Int, h: Int)) {
        guard var w = watch else { return }
        let events = w.update(size: size, now: ProcessInfo.processInfo.systemUptime)
        watch = w
        for event in events {
            let at = writer?.seconds(at: now) ?? 0
            switch event {
            case let .changed(width, height, smaller):
                let other = Self.cameras().first { $0.uniqueID == selectedVideoID }?.isInUseByAnotherApplication == true
                CameraReport.note("Picture changed to \(width)x\(height) in a take\(other ? ", another app has the camera" : "")")
                pictureNotes.append(PictureNote(at: at, text: PictureWatch.noteText(w: width, h: height)))
                onPictureChange?(PictureWatch.notice(w: width, h: height, smaller: smaller, anotherApp: other))
            case let .retry(number):
                putPictureBack(number)
            case let .back(width, height):
                CameraReport.note("Picture is back at \(width)x\(height)")
                pictureNotes.append(PictureNote(at: at, text: PictureWatch.backText(w: width, h: height)))
                onPictureChange?(nil)
            }
        }
    }

    /// Between takes: a browser tab with the same camera sets it to its own size for everybody. Back to the chosen one, a few times each time it happens.
    private func keepPicture(_ size: (w: Int, h: Int)) {
        guard isOn, !ownCard, standIn == nil, let now = activeFormat else { idleWatch = nil; return }
        if idleWatch?.format != now.id || idleWatch?.attempt != cameraAttempt { idleWatch = (now.id, cameraAttempt, PictureWatch(native: (now.width, now.height))) }
        for event in idleWatch?.watch.update(size: size, now: ProcessInfo.processInfo.systemUptime) ?? [] {
            switch event {
            case let .changed(width, height, _): CameraReport.note("Picture changed to \(width)x\(height) with no take, \(now.label) was asked for")
            case let .retry(number): putPictureBack(number)
            case let .back(width, height):
                CameraReport.note("Picture is back at \(width)x\(height)")
                // The next time counts from the start.
                idleWatch = nil
            }
        }
    }

    /// Sets the chosen format again under the device lock. The session is not reconfigured, so no frame is lost; if it fails, the take goes on.
    private func putPictureBack(_ number: Int) {
        guard let choice = chosen else { return }
        CameraReport.note("Setting \(choice.info.label) again (try \(number) of \(PictureWatch.maxTries))")
        sessionQueue.async { [self] in
            guard let device = videoInput?.device else { return }
            do {
                try hold.with(device) {
                    if device.activeFormat != choice.format { device.activeFormat = choice.format }
                    device.activeVideoMinFrameDuration = choice.duration
                    device.activeVideoMaxFrameDuration = choice.duration
                }
            } catch { CameraReport.note("Could not set it again: \(error.localizedDescription)") }
        }
    }

    /// A camera held one way and asked for a frame the other way up sends a small picture inside black bands. Before a take,
    /// once the bands are seen for 3 seconds, it is asked for the same size turned around, which holds all of its picture.
    private func turnIfBanded(_ size: (w: Int, h: Int)) {
        guard lock.withLock({ bandsInARow }) >= 3, !ownCard, standIn == nil, let now = activeFormat,
              now.width == size.w, now.height == size.h, !turnedFrom.contains(now.id),
              let turned = Self.turned(now, in: formats), !turnedFrom.contains(turned.id) else { return }
        lock.withLock { bandsInARow = 0 }
        turnedFrom.insert(now.id)
        CameraReport.note("Black bands at both ends of \(now.label), turning to \(turned.label)")
        selectFormat(turned.id)
        onTurned?(Self.turnedText(from: now, to: turned))
    }

    /// The same size the other way up, at the nearest rate and pixel format. `all` has the best first.
    static func turned(_ now: FormatInfo, in all: [FormatInfo]) -> FormatInfo? {
        FormatInfo.closest(all, size: "\(now.height)x\(now.width)", rate: now.rate, kind: now.kind)
    }

    static func turnedText(from: FormatInfo, to: FormatInfo) -> String {
        "The camera put black bars around its picture at \(from.width)x\(from.height), so it now sends \(to.width)x\(to.height)."
    }

    /// When a picture that's only for reference doesn't come, the take goes without it.
    static func givesUp(ownCard: Bool, isOn: Bool, waiting: Bool, silent: Double) -> Bool { ownCard && isOn && waiting && silent > 3 }

    /// Black instead.
    private func giveUp() {
        CameraReport.note("No reference picture, going on without")
        quiet = selectedVideoID ?? quiet
        useCamera(nil)
        updateStandIn()
        delegate?.engineDevicesChanged()
    }

    // MARK: devices

    static let cameraTypes: [AVCaptureDevice.DeviceType] = [.external, .builtInWideAngleCamera, .continuityCamera]

    /// Every camera there is now, hidden or not.
    package static func present() -> [DeviceInfo] { cameras().map { DeviceInfo(id: $0.uniqueID, name: $0.localizedName) } }

    private static func cameras() -> [AVCaptureDevice] {
        let closed = lidClosed()
        return AVCaptureDevice.DiscoverySession(deviceTypes: cameraTypes, mediaType: .video, position: .unspecified).devices.filter {
            cameraAvailable(connected: $0.isConnected, suspended: $0.isSuspended, builtIn: $0.deviceType == .builtInWideAngleCamera, lidClosed: closed)
        }
    }

    static func cameraAvailable(connected: Bool, suspended: Bool, builtIn: Bool, lidClosed: Bool) -> Bool {
        connected && !suspended && !(builtIn && lidClosed)
    }

    private static func lidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        return (IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.boolValue ?? false
    }

    private static let namesKey = "registeredCameras", hiddenKey = "hiddenCameras"
    /// The name of each camera seen so far, to name one that is away. The key is from when cameras had to be registered.
    private var cameraNames: [String: String] { UserDefaults.standard.dictionary(forKey: Self.namesKey) as? [String: String] ?? [:] }
    package private(set) var hiddenCameras: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: Self.hiddenKey) }
    }

    /// Every camera there is now, without the ones the person hid. A new one needs no setting up.
    private func usableCameras() -> [AVCaptureDevice] {
        let hidden = hiddenCameras
        return Self.cameras().filter { !hidden.contains($0.uniqueID) }
    }

    private func rememberNames(_ available: [AVCaptureDevice]) {
        var names = cameraNames
        for camera in available { names[camera.uniqueID] = camera.localizedName }
        if names != cameraNames { UserDefaults.standard.set(names, forKey: Self.namesKey) }
    }

    /// The name of the camera the person chose, also while it is away. nil: none yet.
    package var chosenCameraName: String? {
        UserDefaults.standard.string(forKey: ownCard ? "referenceID" : "videoID").flatMap { cameraNames[$0] }
    }

    package func hideCamera(_ id: String) {
        guard state == .idle else { return }
        hiddenCameras.insert(id)
        if secondID == id { selectSecond(nil) }
        devicesChanged()
    }

    package func showCamera(_ id: String) {
        guard state == .idle else { return }
        hiddenCameras.remove(id)
        devicesChanged()
    }

    /// What can be changed about the camera in use.
    package var look: CameraLook {
        let all = Self.cameras().map(CameraTraits.init(device:))
        var look = CameraLook.make(selected: all.first { $0.id == selectedVideoID }, centerStageOn: CameraLook.centerStageIsOn)
        // While the lens is being said again, the Mac has the other one for a moment.
        if let lensDue, look.ultraWide { look.ultraWideOn = lensDue.ultraWide }
        return look
    }

    package func setCenterStage(_ on: Bool) {
        CameraLook.setCenterStage(on)
        delegate?.engineDevicesChanged()
    }

    /// Not during a take: the lens is part of the recording.
    package func setUltraWide(_ on: Bool) {
        guard state == .idle, let d = usedCamera else { return }
        lensDue = nil
        Lens.set(ultraWide: on, d)
    }

    /// The phone hears a lens only when the Mac's choice changes, so this picks the other one and then the one in use.
    /// Not with Center Stage, which frames the picture itself.
    package func sayLensAgain() {
        guard state == .idle, lensDue == nil, let d = usedCamera, Lens.hasUltraWide(d), !d.isCenterStageActive else { return }
        let on = Lens.isUltraWide(d)
        lensDue = (d, on)
        Lens.set(ultraWide: !on, d)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.settleLens() }
    }

    private func settleLens() {
        guard let due = lensDue else { return }
        lensDue = nil
        Lens.set(ultraWide: due.ultraWide, due.device)
    }

    private static func mics() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices
    }

    static func isOsmo(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("osmo") || n.contains("dji")
    }

    private func pickCamera(_ all: [AVCaptureDevice]) -> AVCaptureDevice? {
        if ownCard {
            let saved = UserDefaults.standard.string(forKey: "referenceID")
            let found = all.first { saved == nil ? $0.deviceType == .builtInWideAngleCamera : $0.uniqueID == saved }
            // Its lid is closed.
            if let found, found.isSuspended { quiet = found.uniqueID }
            return found?.uniqueID == quiet ? nil : found
        }
        let saved = UserDefaults.standard.string(forKey: "videoID")
        let facts = all.map {
            CameraFacts(id: $0.uniqueID, name: $0.localizedName,
                        kind: $0.isContinuityCamera ? .iPhone : $0.deviceType == .builtInWideAngleCamera ? .builtIn : .external)
        }
        let pick = CameraFacts.pick(facts, saved: saved, hidden: hiddenCameras)
        return all.first { $0.uniqueID == pick?.id }
    }

    /// The mic that was chosen, its name, whether it is a mic of its own, and a lesser mic the person keeps though a better one is connected.
    private static let micID = "audioID", micName = "audioName", micOwn = "audioOwn", micKept = "audioKept"

    /// What each mic is. A camera's own mic is found by its link to the camera, or by the camera's name.
    private static func facts(_ mics: [AVCaptureDevice]) -> [MicFacts] {
        let cameras = AVCaptureDevice.DiscoverySession(deviceTypes: cameraTypes, mediaType: .video, position: .unspecified).devices.map(\.localizedName)
        return mics.map { mic in
            let transport = UInt32(bitPattern: mic.transportType)
            let linked = mic.linkedDevices.contains { $0.hasMediaType(.video) }
            return MicFacts(id: mic.uniqueID, name: mic.localizedName, transport: transport,
                            ofCamera: MicChoice.isCameraMic(name: mic.localizedName, transport: transport, linked: linked, cameras: cameras))
        }
    }

    /// The mic that was chosen, as it is remembered. A USB mic chosen before names were kept has its name in its id.
    private static func chosenMic(_ defaults: UserDefaults = .standard) -> MicChosen {
        let id = defaults.string(forKey: micID)
        return MicChosen(id: id, name: defaults.string(forKey: micName) ?? MicChoice.name(inID: id),
                         own: defaults.object(forKey: micOwn) as? Bool, kept: defaults.string(forKey: micKept))
    }

    /// The name of the mic the person chose, also while it is away. nil: none yet.
    package static var chosenMicName: String? { chosenMic().name }

    /// The mic chosen by hand first. Otherwise a mic of its own before a camera's own mic. `MicChoice` has the order.
    private func pickMic(_ all: [AVCaptureDevice]) -> AVCaptureDevice? {
        let pick = MicChoice.pick(micFacts, chosen: Self.chosenMic())
        return all.first { $0.uniqueID == pick?.id }
    }

    /// Keeps what the chosen mic is, while it is connected: its name, to know it at another plug and to name it when it is away,
    /// and whether it is a mic of its own. With nothing chosen yet, a mic of its own that records becomes the choice.
    private func rememberMic() {
        let d = UserDefaults.standard, saved = d.string(forKey: Self.micID)
        let chosen = micFacts.first(where: { $0.id == saved })
        let adopted = saved == nil ? micFacts.first(where: { $0.id == selectedAudioID && $0.isOwn }) : nil
        guard let mic = chosen ?? adopted else { return }
        if adopted != nil { d.set(mic.id, forKey: Self.micID) }
        if d.string(forKey: Self.micName) != mic.name { d.set(mic.name, forKey: Self.micName) }
        if d.object(forKey: Self.micOwn) as? Bool != mic.isOwn { d.set(mic.isOwn, forKey: Self.micOwn) }
    }

    /// Something to say about the mic that records: the one chosen is away, or a better one is connected.
    package var micAdvice: MicAdvice? { MicChoice.advice(micFacts, using: selectedAudioID, chosen: Self.chosenMic()) }

    /// The mic in use is a camera's own, under the camera's name.
    package var micLikeCamera: Bool { micFacts.first { $0.id == selectedAudioID }?.likeCamera ?? false }

    /// The person wants the mic in use, though a better one is connected. Nothing more is said about it.
    package func keepMic() {
        guard let id = selectedAudioID else { return }
        UserDefaults.standard.set(id, forKey: Self.micKept)
        delegate?.engineDevicesChanged()
    }

    /// Every mic this Mac has, what OpenCam makes of each, and the one it would record with. Opens none of them.
    /// `defaults`: where the app keeps its choices, which is not where a command line reads by itself.
    package static func micReport(_ defaults: UserDefaults = .standard) -> String {
        let all = facts(mics()), chosen = chosenMic(defaults)
        let pick = MicChoice.pick(all, chosen: chosen)
        var lines = all.map { "MIC \($0.name) | \(MicChoice.kind($0)) | rank \(MicChoice.rank($0, chosen: chosen)) | \($0.id)" }
        if all.isEmpty { lines.append("NO MICS") }
        lines.append("CHOSEN \(chosen.name ?? "no name") | \(chosen.id ?? "nothing chosen")")
        lines.append("KEPT \(chosen.kept ?? "none")")
        lines.append("PICK \(pick?.name ?? "none")")
        lines.append("SAYS \(MicChoice.advice(all, using: pick?.id, chosen: chosen)?.text ?? "nothing")")
        return lines.joined(separator: "\n")
    }

    private func devicesChanged(gone: String? = nil) {
        let detected = cameraOK ? Self.cameras() : [], mics = micOK ? Self.mics() : []
        detectedVideoDevices = detected.map { DeviceInfo(id: $0.uniqueID, name: $0.localizedName) }
        rememberNames(detected)
        let hidden = hiddenCameras
        let cams = detected.filter { !hidden.contains($0.uniqueID) }
        videoDevices = cams.map { DeviceInfo(id: $0.uniqueID, name: $0.localizedName) }
        audioDevices = mics.map { DeviceInfo(id: $0.uniqueID, name: $0.localizedName) }
        micFacts = Self.facts(mics)
        if isTaking {
            takeDevicesChanged(gone: gone)
        } else if state == .idle {
            let cam = pickCamera(cams), mic = pickMic(mics)
            if cam?.uniqueID != selectedVideoID { useCamera(cam) }
            if mic?.uniqueID != selectedAudioID { useMic(mic) }
            rememberMic()
            updateStandIn()
        }
        syncSecond()
        delegate?.engineDevicesChanged()
    }

    package func setOwnCard(_ on: Bool, camera: String?) {
        guard state == .idle else { return }
        ownCard = on
        quiet = nil
        UserDefaults.standard.set(on, forKey: "ownCard")
        syncSecond()
        if let camera { UserDefaults.standard.set(camera, forKey: on ? "referenceID" : "videoID") }
        devicesChanged()
    }

    package func goWithoutCamera(_ size: CGSize?) {
        guard state == .idle, size != withoutCamera else { return }
        withoutCamera = size
        updateStandIn()
        delegate?.engineDevicesChanged()
    }

    /// The black picture there is to be: none while a camera is selected. `without`: the size asked for, for a take with no camera.
    static func standInFormat(isOn: Bool, ownCard: Bool, camera: String?, without: CGSize?) -> FormatInfo? {
        guard isOn, camera == nil else { return nil }
        return ownCard ? StandIn.format : without.map(StandIn.format(for:))
    }

    /// The black picture is on when the real one is on a card, or a take goes without one, and there's no camera here to look at.
    private func updateStandIn() {
        let want = timer == nil ? nil : Self.standInFormat(isOn: isOn, ownCard: ownCard, camera: selectedVideoID, without: withoutCamera)
        guard want != standIn?.format else { return }
        standIn = want.map { StandIn($0, on: work, time: { [weak self] in self?.now ?? .zero }, frame: { [weak self] in self?.video($0) }) }
        if let want { activeFormat = want } else if selectedVideoID == nil { activeFormat = nil }
    }

    package func selectVideo(_ id: String) {
        guard state == .idle, let d = usableCameras().first(where: { $0.uniqueID == id }) else { return }
        // An iPhone can film you and your desk, and nothing else twice.
        if secondID == id, jobCamera(id).map({ secondJob.works($0, first: id) }) != true { selectSecond(nil) }
        UserDefaults.standard.set(id, forKey: "videoID")
        useCamera(d)
        updateStandIn()
        syncSecond()
        delegate?.engineDevicesChanged()
    }

    package func selectAudio(_ id: String) {
        guard state == .idle, let d = Self.mics().first(where: { $0.uniqueID == id }) else { return }
        let defaults = UserDefaults.standard
        defaults.set(id, forKey: Self.micID)
        defaults.set(d.localizedName, forKey: Self.micName)
        defaults.removeObject(forKey: Self.micOwn)
        if MicChoice.keeps(id, in: micFacts) { defaults.set(id, forKey: Self.micKept) } else { defaults.removeObject(forKey: Self.micKept) }
        useMic(d)
        rememberMic()
        delegate?.engineDevicesChanged()
    }

    package func selectFormat(_ id: String?) {
        guard state == .idle, let vid = selectedVideoID, let d = Self.cameras().first(where: { $0.uniqueID == vid }) else { return }
        UserDefaults.standard.set(id, forKey: "format:\(vid)")
        useCamera(d)
        delegate?.engineDevicesChanged()
    }

    private struct Choice { let info: FormatInfo, format: AVCaptureDevice.Format, duration: CMTime }

    /// The Osmo Pocket 3 lists 4K above 30 fps, but gives no picture then. Those are H.264 (macOS calls
    /// them 2vuy), and macOS drops every frame as a P-frame. Its 420v formats are MJPEG. Seen in UVCAssistant's log.
    static func works(_ name: String, width: Int, height: Int, fps: Double) -> Bool {
        !(isOsmo(name) && max(width, height) >= 3840 && fps > 30.5)
    }

    /// Everything the camera offers up to 60 frames a second, best first.
    private static func choices(_ device: AVCaptureDevice) -> [Choice] {
        var all: [String: Choice] = [:]
        for f in device.formats {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let kind = CameraReport.name(CMFormatDescriptionGetMediaSubType(f.formatDescription))
            func add(_ fps: Double, _ duration: CMTime) {
                let id = "\(dim.width)x\(dim.height)@\(Int(fps.rounded()))/\(kind)"
                let info = FormatInfo(id: id, width: Int(dim.width), height: Int(dim.height), fps: fps, kind: kind)
                if all[id] == nil { all[id] = Choice(info: info, format: f, duration: duration) }
            }
            for r in f.videoSupportedFrameRateRanges {
                if r.maxFrameRate <= 60.5 { add(r.maxFrameRate, r.minFrameDuration) }
                guard r.maxFrameRate - r.minFrameRate > 0.1 else { continue }
                for fps in [24, 25, 30, 48, 50, 60] where r.minFrameRate <= Double(fps) && Double(fps) <= r.maxFrameRate {
                    add(Double(fps), CMTime(value: 1, timescale: CMTimeScale(fps)))
                }
            }
        }
        return all.values.sorted { before($0.info, $1.info, camera: device.localizedName) }
    }

    /// What Auto prefers: something that works, then the best picture, then the usual pixel format.
    static func before(_ a: FormatInfo, _ b: FormatInfo, camera: String) -> Bool {
        let ok = [a, b].map { works(camera, width: $0.width, height: $0.height, fps: $0.fps) }
        if a.size == b.size, ok[0] != ok[1] { return ok[0] }
        if a.size != b.size || a.rate != b.rate { return isBetter(a, b) }
        func rank(_ f: FormatInfo) -> Int { f.kind.hasPrefix("420") ? 0 : f.kind == "2vuy" || f.kind == "yuvs" ? 1 : 2 }
        return (rank(a), a.kind) < (rank(b), b.kind)
    }

    private var savedFormat: String? { selectedVideoID.flatMap { UserDefaults.standard.string(forKey: "format:\($0)") } }
    package var isAuto: Bool { savedFormat == nil }
    package var linkSpeed: Int? { selectedVideoID.flatMap(USBLink.speed) }
    package var smaller: FormatInfo? { activeFormat.flatMap { Self.smaller(than: $0, in: formats) } }

    /// The best of the next size down, of the same shape: wide stays wide.
    static func smaller(than now: FormatInfo, in all: [FormatInfo]) -> FormatInfo? {
        all.first { $0.width * $0.height < now.width * now.height && ($0.width > $0.height) == (now.width > now.height) }
    }

    package func reconnect() {
        guard state == .idle, !reconnecting, let id = selectedVideoID else { return }
        guard isOn else { return turnOn() }
        reconnecting = true
        cameraAttempt += 1
        lock.withLock { arriving = (0, 0) }
        CameraReport.note("Reconnecting")
        sessionQueue.async { [self] in
            session.stopRunning()
            if let old = videoInput { session.removeInput(old) }
            videoInput = nil
            Thread.sleep(forTimeInterval: 1)
            DispatchQueue.main.async { [self] in
                reconnecting = false
                guard isOn, state == .idle, selectedVideoID == id else { return }
                useCamera(Self.cameras().first { $0.uniqueID == id }, format: activeFormat?.id)
                delegate?.engineDevicesChanged()
            }
        }
    }

    /// In Auto, when nothing has arrived some seconds after a size was set.
    private func trySmaller(after attempt: Int) {
        guard attempt == cameraAttempt, isOn, !ownCard, state == .idle, isAuto, lock.withLock({ camera.frames }) == 0,
              let from = activeFormat, let to = smaller, let device = Self.cameras().first(where: { $0.uniqueID == selectedVideoID }) else { return }
        CameraReport.note("Nothing arrived at \(from.label), trying \(to.label)")
        useCamera(device, format: to.id)
        delegate?.engineDevicesChanged()
        delegate?.engine(didTrySmaller: from, to: to)
    }

    /// Landscape first, then the biggest picture. Cameras often offer the same size both ways up (the Osmo does),
    /// which is a tie on area alone.
    static func isBetter(_ a: FormatInfo, _ b: FormatInfo) -> Bool {
        let wide = (a.width > a.height, b.width > b.height)
        if wide.0 != wide.1 { return wide.0 }
        return (a.width * a.height, a.fps, Double(a.width)) > (b.width * b.height, b.fps, Double(b.width))
    }

    private func useCamera(_ device: AVCaptureDevice?, format wanted: String? = nil) {
        cameraAttempt += 1
        let attempt = cameraAttempt
        settleLens()
        lensWatch.started()
        usedCamera = device
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.trySmaller(after: attempt) }
        lastFrames = Date()
        selectedVideoID = device?.uniqueID
        let all = device.map(Self.choices) ?? []
        formats = all.map(\.info)
        let saved = device.flatMap { UserDefaults.standard.string(forKey: "format:\($0.uniqueID)") }
        let name = wanted ?? saved
        // Older versions saved only the size.
        let choice = all.first { $0.info.id == name } ?? all.first { $0.info.size == name } ?? all.first
        activeFormat = choice?.info
        chosen = choice
        guard isOn else { return }
        sessionQueue.async { [self] in
            lock.withLock { arriving = (0, 0); camera = CameraReport() }
            hold.release()
            // Holding the device lock until the session runs stops macOS swapping the format back to a preset.
            let locked = device.map { (try? $0.lockForConfiguration()) != nil } ?? false
            defer { if locked { device?.unlockForConfiguration() } }
            session.beginConfiguration()
            if let old = videoInput { session.removeInput(old) }
            videoInput = nil
            var problem: Error?
            if let device {
                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    if session.canAddInput(input) {
                        session.addInput(input)
                        videoInput = input
                    } else { problem = RecorderError("Could not use \(device.localizedName)") }
                } catch { problem = error }
            }
            func apply() {
                guard locked, videoInput != nil, let device, let choice else { return }
                device.activeFormat = choice.format
                device.activeVideoMinFrameDuration = choice.duration
                device.activeVideoMaxFrameDuration = choice.duration
            }
            apply()
            // Frames come at the format's own size: the settings name a pixel layout only.
            videoOut.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            ]
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
            if let device, let choice, device.activeFormat != choice.format { apply() }
            if let device {
                let asked = CameraReport.asked(device, output: CameraReport.name(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
                lock.withLock { camera.asked = asked }
                CameraReport.note(asked + (USBLink.speed(cameraID: device.uniqueID).map { "\nUSB: \($0) Mb/s" } ?? ""))
                sessionQueue.asyncAfter(deadline: .now() + 5) { [self] in
                    guard videoInput?.device === device else { return }
                    CameraReport.note(report.components(separatedBy: "\n").last ?? "")
                }
            }
            if let problem { DispatchQueue.main.async { self.delegate?.engine(didFail: problem) } }
        }
    }

    private func useMic(_ device: AVCaptureDevice?) {
        selectedAudioID = device?.uniqueID
        guard isOn else { return }
        sessionQueue.async { [self] in
            lock.withLock { micChannels = 0 }
            let camera = hold.isHeld ? nil : videoInput?.device  // a take holds it already
            let locked = camera.map { (try? $0.lockForConfiguration()) != nil } ?? false
            defer { if locked { camera?.unlockForConfiguration() } }
            session.beginConfiguration()
            if let old = audioInput { session.removeInput(old) }
            audioInput = nil
            var problem: Error?
            if let device {
                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    if session.canAddInput(input) {
                        session.addInput(input)
                        audioInput = input
                    } else { problem = RecorderError("Could not use \(device.localizedName)") }
                } catch { problem = error }
            }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
            if let problem { DispatchQueue.main.async { self.delegate?.engine(didFail: problem) } }
        }
    }

    // MARK: transport

    @discardableResult package func start(codec wanted: VideoCodecChoice, small: Bool = false) throws -> TakeFiles {
        guard state == .idle else { throw RecorderError("Already recording") }
        // A take that did not start leaves no black picture behind.
        defer { if state == .idle { goWithoutCamera(nil) } }
        guard !reconnecting else { throw RecorderError("The camera is reconnecting. Wait for its preview.") }
        settleLens()
        if ownCard, isOn, standIn == nil, lock.withLock({ arriving.w }) == 0 || Date().timeIntervalSince(lastFrames) > 2 { giveUp() }
        guard standIn != nil || videoDevices.contains(where: { $0.id == selectedVideoID }) else { throw RecorderError("No camera connected") }
        guard selectedAudioID != nil else { throw RecorderError("No mic connected") }
        let (ch, w, heard) = lock.withLock { (micChannels, arriving.w, lastAudioAt) }
        guard w > 0 || standIn != nil else { throw RecorderError("The camera is not sending video yet. Wait a moment or replug it.") }
        guard ch > 0, Date().timeIntervalSince(heard) < 2 else {
            throw RecorderError("The mic is not sending sound yet. Pick another mic or replug it.")
        }
        let date = Date(), codec = small ? .hevc : wanted
        takeClock.begin()
        let files = try Self.newFiles(root: root, date: date, folder: projectFolder)
        let take = TakeWriter(files: files, codec: codec, fps: activeFormat?.fps ?? 30, channels: ch, small: small)
        take.onProblem = { [weak self] msg in DispatchQueue.main.async { self?.end(problem: msg) } }
        if isMuted { take.setMuted(true, at: now) }
        let first = lock.withLock { arriving }
        watch = PictureWatch(native: (first.w, first.h))
        pictureNotes = []
        startedAt = date
        startedTime = now
        takeSize = first.w > 0 ? (first.w, first.h) : (activeFormat?.width ?? 1280, activeFormat?.height ?? 720)
        takeFormat = activeFormat?.id
        (revived, lastRevive) = (0, date)
        let camera = videoDevices.first { $0.id == selectedVideoID }, mic = audioDevices.first { $0.id == selectedAudioID }
        // A picture for reference isn't worth a word: the real one is on the camera's own card.
        devices = TakeDevices(camera: ownCard || standIn != nil ? nil : camera, mic: mic, connected: detectedVideoDevices + audioDevices)
        takeCodec = codec
        endingProblem = nil
        writer = take
        currentFiles = files
        lock.withLock { liveWriter = take }
        recordedSecondName = nil
        beginSecond(for: files, main: take)
        // Until the take ends, through pauses: a call that opens this camera can't change its picture.
        sessionQueue.async { [self] in if let said = hold.take(videoInput?.device) { CameraReport.note(said) } }
        state = .recording
        return files
    }

    static func newFiles(root: URL, date: Date, folder chosen: URL? = nil) throws -> TakeFiles {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let folder = chosen ?? root.appendingPathComponent(f.string(from: date))
        let package = Package.of(folder.appendingPathComponent("x.mov"))
        if let package { try Package.create(package) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        f.dateFormat = "yyyyMMdd_HHmmss"
        let base = "REC_" + f.string(from: date)
        var name = base, n = 2
        func taken(_ s: String) -> Bool {
            [".mov", ".WAV", ".take.json"].contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent(s + $0).path) }
                || package.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("takes/\(s).json").path) } == true
        }
        while taken(name) { name = "\(base)_\(n)"; n += 1 }
        return TakeFiles(movie: folder.appendingPathComponent(name + ".mov"), wav: folder.appendingPathComponent(name + ".WAV"),
                         folder: folder, baseName: name)
    }

    package func pause() {
        guard state == .recording else { return }
        writer?.pause(at: now)
        state = .paused
    }

    package func resume() {
        guard state == .paused else { return }
        writer?.resume(at: now)
        state = .recording
    }

    package func setMuted(_ muted: Bool) {
        isMuted = muted
        writer?.setMuted(muted, at: now)
    }

    package func stop() { end(problem: nil) }

    /// Writes someone else's voice on the timeline of the take in progress. nil: there is none.
    package func voiceWriter(to url: URL) -> VoiceWriter? {
        guard let take = lock.withLock({ liveWriter }) else { return nil }
        return VoiceWriter(url: url, take: take) { [takeClock] in takeClock.take($0, from: CMClockGetHostTimeClock()) }
    }

    /// The second camera's file in the take in progress, once it has a picture.
    package var secondFile: (file: URL, offset: Double, name: String?)? {
        guard let two = lock.withLock({ liveSecond }), let offset = two.offset else { return nil }
        return (two.url, offset, recordedSecondName)
    }

    /// No sound for this long, from a mic that is connected, means something is stuck. The take goes on, and the devices are asked again.
    static let stuck = 4.0
    /// How often devices that are there and send nothing are taken out and put in again, in a row.
    static let mostTries = 3

    private func end(problem: String?) {
        guard isTaking, let take = writer, let files = currentFiles else { return }
        take.pause(at: now)  // nothing after this moment is kept
        sessionQueue.async { [self] in hold.release() }
        watch = nil
        onPictureChange?(nil)
        endingProblem = problem
        state = .finishing
        onDevices?(nil, nil)
        let name = { (list: [DeviceInfo], id: String?) in list.first { $0.id == id }?.name }
        // As it began, also when another mic helped out for a while.
        let camera = devices?.camera?.name ?? name(videoDevices, selectedVideoID) ?? (standIn != nil ? "No picture" : videoInput?.device.localizedName ?? "Camera")
        let mic = devices?.mic?.name ?? name(audioDevices, selectedAudioID) ?? audioInput?.device.localizedName ?? "Mic"
        let (began, codec, fps) = (startedAt, takeCodec, activeFormat?.fps ?? 30)
        let secondName = recordedSecondName
        // Give samples already in flight time to arrive, then close the files.
        work.asyncAfter(deadline: .now() + 0.4) { [self] in
            let two = lock.withLock {
                defer { (liveWriter, secondTime, liveSecond) = (nil, nil, nil) }
                return liveSecond
            }
            take.finish { s in
                let deliver = { (other: SecondResult?) in
                    DispatchQueue.main.async {
                        self.writer = nil
                        self.currentFiles = nil
                        self.withoutCamera = nil
                        self.updateStandIn()
                        self.state = .idle
                        self.takeClock.end()
                        self.devices = nil
                        var result = TakeResult(
                            files: files, startedAt: began, durationSeconds: s.duration, width: s.width, height: s.height,
                            fps: fps, droppedFrames: s.dropped, codec: codec, cameraName: camera, micName: mic,
                            sampleRate: 48000, problem: self.endingProblem ?? s.problem, second: other)
                        result.pictureNotes = self.pictureNotes
                        self.pictureNotes = []
                        self.delegate?.engine(didFinishTake: result)
                        self.devicesChanged()
                    }
                }
                if let two {
                    // The take never waits long for the second camera's file.
                    let once = Once()
                    two.finish { t in
                        guard once.first else { return }
                        guard t.duration > 0 || !two.isDetached else { return deliver(nil) }
                        deliver(SecondResult(file: two.url, offset: t.offset, duration: t.duration, width: t.width, height: t.height, problem: t.problem, cameraName: secondName))
                    }
                    DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                        if once.first { deliver(SecondResult(file: two.url, offset: 0, duration: 0, width: 0, height: 0, problem: "Its file did not close in time. It's beside the take.")) }
                    }
                } else {
                    deliver(nil)
                }
            }
        }
    }
}

// MARK: samples (work queue)

extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    package func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        output === videoOut ? video(sb) : audio(sb)
    }

    package func captureOutput(_ output: AVCaptureOutput, didDrop sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOut { lock.withLock { liveWriter }?.countDrop() }
    }

    private func video(_ sb: CMSampleBuffer) {
        guard let fmt = CMSampleBufferGetFormatDescription(sb) else { return }
        let dim = CMVideoFormatDescriptionGetDimensions(fmt)
        let take = lock.withLock { () -> TakeWriter? in
            frameCount += 1
            arriving = (Int(dim.width), Int(dim.height))
            camera.frames += 1
            return liveWriter
        }
        if lock.withLock({ camera.frames % 30 == 1 }) {
            let pixels = CMSampleBufferGetImageBuffer(sb)
            let light = pixels.flatMap(CameraReport.brightness), bands = take == nil ? pixels.flatMap(Bars.inside) : nil
            lock.withLock {
                camera.got = "\(dim.width)x\(dim.height) \(CameraReport.name(CMFormatDescriptionGetMediaSubType(fmt)))"
                camera.brightness = light
                bandsInARow = bands == nil ? 0 : bandsInARow + 1
            }
        }
        // The take's own time for it, which goes on when the session gets another clock.
        let pts = CMSampleBufferGetPresentationTimeStamp(sb), time = take == nil ? pts : takeClock.take(pts)
        take?.appendVideo(sb, at: time)
        let shows = lock.withLock { [face, inPill].compactMap { $0 } }
        if !shows.isEmpty, let pixels = CMSampleBufferGetImageBuffer(sb) { for layer in shows { SecondCapture.show(pixels, in: layer) } }
        if let done = lock.withLock({ defer { wantsFrame = nil }; return wantsFrame }), let pixels = CMSampleBufferGetImageBuffer(sb) { done(pixels) }
        if let thumbnail = lock.withLock({ defer { wantsThumbnail = nil }; return wantsThumbnail }),
           let pixels = CMSampleBufferGetImageBuffer(sb) { small.make(pixels, limit: 320, thumbnail) }
        if let take, let pixels = CMSampleBufferGetImageBuffer(sb), let tap = pictureTap,
           let t = take.map(time)?.seconds,
           t >= lastPicture + SmallPictures.every || t < lastPicture {
            lastPicture = t
            small.make(pixels) { tap($0, t) }
        }
    }

    private func audio(_ sb: CMSampleBuffer) {
        guard let fmt = CMSampleBufferGetFormatDescription(sb),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee,
              asbd.mFormatID == kAudioFormatLinearPCM, asbd.mBitsPerChannel == 32,
              let block = CMSampleBufferGetDataBuffer(sb) else { return }
        let ch = Int(asbd.mChannelsPerFrame)
        let bytes = CMBlockBufferGetDataLength(block)
        guard ch > 0, bytes > 0 else { return }
        var samples = [Float](repeating: 0, count: bytes / 4)
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: (bytes / 4) * 4, destination: &samples)

        var peak: Float = 0, sum: Float = 0
        for s in samples { peak = max(peak, abs(s)); sum += s * s }
        var report: (Float, Float)?
        let (take, tap) = lock.withLock { () -> (TakeWriter?, ((CMSampleBuffer) -> Void)?) in
            micChannels = ch
            lastAudioAt = Date()
            levelPeak = max(levelPeak, peak)
            levelSum += sum
            levelCount += samples.count
            if levelCount >= 2400 * ch {
                report = (levelPeak, (levelSum / Float(levelCount)).squareRoot())
                (levelPeak, levelSum, levelCount) = (0, 0, 0)
            }
            return (liveWriter, _tap)
        }
        if let (p, r) = report {
            func db(_ v: Float) -> Float { v > 0.00001 ? 20 * log10(v) : -100 }
            DispatchQueue.main.async { self.delegate?.engine(didUpdateAudioLevel: db(p), rmsDB: db(r)) }
        }
        let pts = CMSampleBufferGetPresentationTimeStamp(sb)
        if let take { take.appendAudio(samples, channels: ch, pts: takeClock.take(pts)) }
        tap?(sb)
    }
}

// MARK: second camera

/// True the first time it's asked.
private final class Once {
    private let lock = NSLock()
    private var asked = false
    var first: Bool { lock.withLock { defer { asked = true }; return !asked } }
}

extension CaptureEngine {
    /// A take has one file for camera 2. Removing the camera ends that file's coverage.
    package func canSelectSecond(_ id: String?, for job: CameraJob? = nil) -> Bool {
        let job = job ?? (isTaking ? .angle : secondJob)
        if let id {
            guard let camera = jobCamera(id), job.works(camera, first: selectedVideoID) else { return false }
        }
        if state == .idle { return true }
        guard isTaking, !ownCard, job == .angle else { return false }
        if id == nil { return secondID != nil && secondJob == .angle }
        return withoutCamera == nil && secondID == nil && lock.withLock { liveSecond == nil }
    }

    /// Another camera than the first, to record at the same time. nil: none.
    package func selectSecond(_ id: String?) {
        if state == .idle, let id, id == selectedVideoID { return }
        selectSecond(id, for: isTaking ? .angle : secondJob)
    }

    func setSecond(_ id: String?, _ job: CameraJob) {
        if isTaking, id == nil { lock.withLock { liveSecond }?.detach() }
        secondID = id
        UserDefaults.standard.set(id, forKey: "secondID")
        setJob(job)
        if isTaking, id != nil, let files = currentFiles, let take = writer { beginSecond(for: files, main: take, from: now) }
        delegate?.engineDevicesChanged()
    }

    func setJob(_ job: CameraJob) {
        secondJob = job
        lock.withLock { films = job.kind != nil }
        syncSecond()
    }

    /// The device that films: Desk View is one of its own, beside the camera it belongs to.
    private func secondDevice() -> AVCaptureDevice? {
        guard let id = secondID, let camera = usableCameras().first(where: { $0.uniqueID == id }), secondJob.works(JobCamera(camera), first: selectedVideoID) else { return nil }
        return secondJob == .desk ? camera.companionDeskViewCamera ?? camera : camera
    }

    /// A picture of the second camera, on its queue.
    func gotSecond(_ sb: CMSampleBuffer) {
        let (two, film, time, sink) = lock.withLock { (liveSecond, films ? _onFilm : nil, secondTime, films ? nil : secondPreviewSink) }
        two?.appendVideo(sb)
        if let sink, let pixels = CMSampleBufferGetImageBuffer(sb) { sink(pixels) }
        if let film, let pixels = CMSampleBufferGetImageBuffer(sb) { film(pixels, time?(CMSampleBufferGetPresentationTimeStamp(sb))) }
    }

    /// About once a second.
    func watchFilm(at now: Double) {
        let last = secondJob.kind != nil && second?.isRunning == true ? second?.lastFrame : nil
        if let on = filmWatch.tick(last: last, now: now) { onFilming?(on) }
        // A phone that is busy says nothing, also not when it is free again. So it is looked for.
        if secondJob.kind != nil, secondID != nil, isOn, !filmWatch.on, now - filmLooked > 3 {
            filmLooked = now
            syncSecond()
        }
    }

    /// Whether a second camera is running, and not recording the same one.
    package var secondOn: Bool { second?.isRunning == true }

    /// The second camera runs when the first does, and only for a camera of the Mac's own recording. Called whenever something changes.
    func syncSecond() {
        jobCameras = cameraOK ? usableCameras().map(JobCamera.init) : []
        let device = secondDevice()
        // A take with no camera gets none in its middle.
        let want = isOn && !ownCard && !(isTaking && withoutCamera != nil) ? device : nil
        if let want {
            if second == nil {
                let s = SecondCapture()
                s.onFrame = { [weak self] sb in self?.gotSecond(sb) }
                s.onPicture = { [weak self] image in self?.secondPicture?(image) }
                s.onError = { [weak self] why in self?.secondFailed(why) }
                second = s
            }
            second?.start(want)
            syncSecondDisplay()
        } else if let second, second.isRunning {
            second.stop()
            // A desk or a board says so itself, once its picture has stopped.
            if isTaking, isOn, !ownCard, secondID != nil, secondID != selectedVideoID, secondJob.kind == nil { secondFailed("The second camera was unplugged.") }
        }
    }

    fileprivate func syncSecondDisplay() {
        second?.display = showsSecond ? secondDisplay : nil
        if !showsSecond { secondDisplay.flushAndRemoveImage() }
    }

    private func secondFailed(_ why: String) {
        CameraReport.note("Second camera: \(why)")
        onSecondProblem?(why + (isTaking ? " The take goes on without it." : ""))
    }

    /// Creates the writer at take start or when an angle joins the take.
    func beginSecond(for files: TakeFiles, main take: TakeWriter, from first: CMTime? = nil) {
        guard !ownCard else { return }
        // Each session has a clock of its own, often its mic's or camera's. The take's times are on the first one's.
        let time: (CMTime) -> CMTime? = { [weak take, weak self, takeClock] t in
            let onTakeClock = takeClock.take(t, from: self?.second?.clock ?? CMClockGetHostTimeClock())
            if let first, onTakeClock < first { return nil }
            return take?.map(onTakeClock)
        }
        // Also with none there yet: a phone can come in the middle of a take.
        if secondJob.kind != nil { return lock.withLock { secondTime = time } }
        guard let second, second.isRunning else { return }
        let w = SecondWriter(url: SecondResult.url(beside: files), fps: second.fps, map: time)
        w.onProblem = { [weak self] why in DispatchQueue.main.async { self?.secondFailed(why + " What it recorded is kept.") } }
        recordedSecondName = jobCamera(secondID)?.name
        lock.withLock { liveSecond = w }
    }
}
