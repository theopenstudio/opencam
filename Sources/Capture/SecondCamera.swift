import AVFoundation
import CoreImage
import Document
import Foundation

/// What a second camera recorded during a take.
package struct SecondResult: Equatable {
    package let file: URL
    /// Its time is the recording's time plus this, in seconds.
    package let offset: Double
    package let duration: Double
    package let width: Int, height: Int
    package let problem: String?
    package var cameraName: String? = nil
}

/// The second camera's movie: picture only, on the main take's own timeline.
///
/// A frame goes where `map` says (the main take's file time: pauses left out, nothing before its first frame).
/// The file starts at the first frame kept, so `offset` is minus that file time. Nothing here can stop the main take.
/// `appendVideo` and `finish` run on one queue.
package final class SecondWriter {
    package struct Summary { package let duration: Double, width: Int, height: Int, offset: Double, problem: String? }

    package let url: URL
    private let captureFPS: () -> Double
    private var fps = 30.0
    private let map: (CMTime) -> CMTime?
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var origin: CMTime?
    private var last = CMTime.invalid
    private var size = (w: 0, h: 0)
    private let lock = NSLock()
    /// One thing at a time: frames, and the end.
    private let io = NSLock()
    private var closed = false
    private var _problem: String?
    private var detached = false
    /// Called once, on whatever queue broke it.
    package var onProblem: ((String) -> Void)?
    package var problem: String? { lock.withLock { _problem } }
    let videoActivity = VideoActivity()
    package var hasFrames: Bool { lock.withLock { last.isValid } }
    var isDetached: Bool { lock.withLock { detached } }
    private var _offset: Double?
    /// Its time against the take's. nil before its first picture.
    var offset: Double? { lock.withLock { _offset } }

    package init(url: URL, fps: @autoclosure @escaping () -> Double, map: @escaping (CMTime) -> CMTime?) {
        self.url = url
        self.captureFPS = fps
        self.map = map
    }

    /// End this angle's coverage. Keep its file open until the take is finalized.
    func detach() { lock.withLock { detached = true } }

    package func appendVideo(_ sb: CMSampleBuffer) {
        io.lock()
        defer { io.unlock() }
        guard !closed, lock.withLock({ !detached && _problem == nil }), CMSampleBufferDataIsReady(sb) else { return }
        guard let t = map(CMSampleBufferGetPresentationTimeStamp(sb)) else { return }
        if writer == nil {
            let rate = captureFPS()
            fps = rate > 1 ? rate : 30
            do { try open(first: sb) } catch { return fail(error.localizedDescription) }
            origin = t
            lock.withLock { _offset = -t.seconds }
        }
        guard let input, let origin else { return }
        let at = t - origin
        if last.isValid, at <= last { return }
        guard input.isReadyForMoreMediaData else { return }
        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sb), presentationTimeStamp: at, decodeTimeStamp: .invalid)
        var copy: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sb, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy)
        guard let copy, input.append(copy) else {
            return fail(writer?.error?.localizedDescription ?? "The second camera's file stopped accepting frames")
        }
        lock.withLock { last = at }
        videoActivity.accept()
    }

    private func open(first sb: CMSampleBuffer) throws {
        guard let format = CMSampleBufferGetFormatDescription(sb) else { throw RecorderError("Unreadable video frame") }
        let dim = CMVideoFormatDescriptionGetDimensions(format)
        size = (Int(dim.width), Int(dim.height))
        guard !FileManager.default.fileExists(atPath: url.path) else { throw RecorderError("\(url.lastPathComponent) already exists") }
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        w.movieFragmentInterval = TakeWriter.piece
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: size.w, AVVideoHeightKey: size.h,
            // A frame of another size is fitted, never stretched.
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: VideoCodecChoice.hevcRate(width: size.w, height: size.h, fps: fps),
                AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()), AVVideoMaxKeyFrameIntervalDurationKey: 1,
            ] as [String: Any],
        ], sourceFormatHint: format)
        v.expectsMediaDataInRealTime = true
        guard w.canAdd(v) else { throw RecorderError("This Mac cannot encode \(size.w)x\(size.h) for the second camera") }
        w.add(v)
        guard w.startWriting() else { throw w.error ?? RecorderError("Could not start the second camera's file") }
        w.startSession(atSourceTime: .zero)
        (writer, input) = (w, v)
    }

    private func fail(_ message: String) {
        let first = lock.withLock { () -> Bool in
            guard _problem == nil else { return false }
            _problem = message
            return true
        }
        if first { onProblem?(message) }
    }

    /// Closes the file with what it has. A failed camera still leaves a file up to its last frame.
    package func finish(done: @escaping (Summary) -> Void) {
        io.lock()
        closed = true
        io.unlock()
        guard let writer, let input, last.isValid, let origin else {
            return done(Summary(duration: 0, width: size.w, height: size.h, offset: 0, problem: problem ?? "No video arrived from the second camera"))
        }
        let end = last + CMTime(seconds: 1 / fps, preferredTimescale: 600_000)
        let summary = { [self] (extra: String?) in
            Summary(duration: end.seconds, width: size.w, height: size.h, offset: -origin.seconds, problem: problem ?? extra)
        }
        guard writer.status == .writing else { return done(summary(writer.error?.localizedDescription)) }
        input.markAsFinished()
        writer.endSession(atSourceTime: end)
        writer.finishWriting { done(summary(writer.status == .completed ? nil : writer.error?.localizedDescription ?? "The second camera's file did not close cleanly")) }
    }
}

/// The second camera's own session, at the camera's own best format. It sends frames and nothing else:
/// no sound, and nothing it does touches the first camera's session.
package final class SecondCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "recorder.second", qos: .userInteractive)
    private let sessionQueue = DispatchQueue(label: "recorder.second.session")
    private let output = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private let lock = NSLock()
    private var _onFrame: ((CMSampleBuffer) -> Void)?
    private var _onPicture: ((CGImage) -> Void)?
    private var _fps = 30.0
    private var _last: Double?
    private var _display: AVSampleBufferDisplayLayer?
    private var wantsFrame: ((CVPixelBuffer) -> Void)?
    private var lastPicture = Date.distantPast
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var observer: NSObjectProtocol?
    package private(set) var deviceID: String?

    /// On the capture queue.
    package var onFrame: ((CMSampleBuffer) -> Void)? {
        get { lock.withLock { _onFrame } }
        set { lock.withLock { _onFrame = newValue } }
    }
    /// A small picture a few times a second, on the capture queue.
    package var onPicture: ((CGImage) -> Void)? {
        get { lock.withLock { _onPicture } }
        set { lock.withLock { _onPicture = newValue } }
    }
    /// Shows every frame in a layer, apart from the session, so showing it never disturbs what is recorded. nil: nowhere.
    package var display: AVSampleBufferDisplayLayer? {
        get { lock.withLock { _display } }
        set { lock.withLock { _display = newValue } }
    }
    package func nextFrame(_ done: @escaping (CVPixelBuffer) -> Void) { lock.withLock { wantsFrame = done } }
    /// Main thread.
    package var onError: ((String) -> Void)?
    package var fps: Double { lock.withLock { _fps } }
    package var isRunning: Bool { deviceID != nil }
    /// When its last picture came, on the Mac's own clock. nil: none since it started.
    var lastFrame: Double? { lock.withLock { _last } }
    /// What its frames' times are on.
    var clock: CMClock { session.synchronizationClock ?? CMClockGetHostTimeClock() }

    /// Main thread. Returns at once; the camera starts on its own queue.
    package func start(_ device: AVCaptureDevice) {
        guard deviceID != device.uniqueID else { return }
        stop()
        deviceID = device.uniqueID
        lock.withLock { _last = nil }
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.setSampleBufferDelegate(self, queue: queue)
        observer = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
            self?.onError?("The second camera stopped.")
        }
        sessionQueue.async { [self] in
            // Its own best size, never a preset: set before the session runs, and held.
            let choice = Self.best(device)
            let locked = (try? device.lockForConfiguration()) != nil
            defer { if locked { device.unlockForConfiguration() } }
            session.beginConfiguration()
            do {
                let new = try AVCaptureDeviceInput(device: device)
                guard session.canAddInput(new), session.canAddOutput(output) else { throw RecorderError("Could not use \(device.localizedName)") }
                session.addInput(new)
                session.addOutput(output)
                input = new
            } catch {
                session.commitConfiguration()
                DispatchQueue.main.async { self.onError?(error.localizedDescription) }
                return
            }
            func apply() {
                guard locked, let choice else { return }
                device.activeFormat = choice.format
                device.activeVideoMinFrameDuration = choice.duration
                device.activeVideoMaxFrameDuration = choice.duration
                lock.withLock { _fps = choice.fps }
            }
            apply()
            session.commitConfiguration()
            session.startRunning()
            if let choice, device.activeFormat != choice.format { apply() }
        }
    }

    /// Main thread.
    package func stop() {
        guard deviceID != nil else { return }
        deviceID = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        sessionQueue.async { [self] in
            session.stopRunning()
            session.beginConfiguration()
            if let input { session.removeInput(input) }
            session.removeOutput(output)
            input = nil
            session.commitConfiguration()
        }
    }

    /// The same pixels in a buffer of their own, so the one being recorded is not touched.
    static func show(_ pixels: CVPixelBuffer, in layer: AVSampleBufferDisplayLayer) {
        var format: CMVideoFormatDescription?, copy: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
        guard let format else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixels, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &copy)
        guard let copy, let list = CMSampleBufferGetSampleAttachmentsArray(copy, createIfNecessary: true), CFArrayGetCount(list) > 0 else { return }
        CFDictionarySetValue(unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self), Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                             Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        if layer.status == .failed { layer.flush() }
        layer.enqueue(copy)
    }

    private struct Pick { let format: AVCaptureDevice.Format, duration: CMTime, fps: Double }

    /// What the engine calls best for a camera: landscape, biggest, fastest up to 60, and one that works.
    private static func best(_ device: AVCaptureDevice) -> Pick? {
        var all: [(FormatInfo, Pick)] = []
        for f in device.formats {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            for r in f.videoSupportedFrameRateRanges where r.maxFrameRate <= 60.5 {
                let info = FormatInfo(id: "\(dim.width)x\(dim.height)@\(Int(r.maxFrameRate.rounded()))", width: Int(dim.width), height: Int(dim.height), fps: r.maxFrameRate)
                all.append((info, Pick(format: f, duration: r.minFrameDuration, fps: r.maxFrameRate)))
            }
        }
        return all.sorted { CaptureEngine.before($0.0, $1.0, camera: device.localizedName) }.first?.1
    }

    package func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        lock.withLock { _last = ProcessInfo.processInfo.systemUptime; return _onFrame }?(sb)
        let (layer, once) = lock.withLock { defer { wantsFrame = nil }; return (_display, wantsFrame) }
        if let pixels = CMSampleBufferGetImageBuffer(sb) {
            once?(pixels)
            if let layer { Self.show(pixels, in: layer) }
        }
        guard let picture = lock.withLock({ _onPicture }), Date().timeIntervalSince(lastPicture) > 0.33, let pixels = CMSampleBufferGetImageBuffer(sb) else { return }
        lastPicture = Date()
        let image = CIImage(cvPixelBuffer: pixels)
        let scale = 120 / max(1, image.extent.height)
        let small = image.transformed(by: .init(scaleX: scale, y: scale))
        if let out = context.createCGImage(small, from: small.extent.integral) { picture(out) }
    }
}
