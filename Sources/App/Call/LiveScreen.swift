import Call
import CoreImage
import CoreVideo
import Foundation

/// The shared screen on its way to the guests: the newest picture of it, made ready for the call's page when it asks.
/// The recording doesn't come through here. It has every pixel, whatever the call sends.
final class LiveScreen: @unchecked Sendable {
    /// Where the page gets it. `PageFiles` answers.
    static let path = "/screen.jpg"
    /// Small text stays sharp at this size, and a call can carry it.
    static let most = CGSize(width: 1920, height: 1200)
    static let fps = 24.0

    /// There is a new picture. On the main thread, never more often than `fps`, and once a second for a screen that is still.
    var onPicture: (@MainActor () -> Void)?

    private let queue = DispatchQueue(label: "local.recorder.call.screen", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var picture: CVPixelBuffer?, crop: CGRect?  // queue
    private var fresh = false, told = 0.0  // queue
    private var timer: DispatchSourceTimer?  // queue

    /// How big the guests get a screen of this size: its own, or as big as fits.
    static func size(of screen: CGSize, crop: CGRect?) -> CGSize {
        let own = CGSize(width: screen.width * (crop?.width ?? 1), height: screen.height * (crop?.height ?? 1))
        let shrink = min(1, most.width / max(own.width, 1), most.height / max(own.height, 1))
        return CGSize(width: max(2, (own.width * shrink / 2).rounded() * 2), height: max(2, (own.height * shrink / 2).rounded() * 2))
    }

    /// From the screen's own queue. `crop`: the part with something in it, as fractions from the top left.
    func got(_ new: CVPixelBuffer, crop: CGRect?) {
        queue.async { [self] in
            (picture, self.crop, fresh) = (new, crop, true)
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 1 / Self.fps)
            t.setEventHandler { [weak self] in self?.tell() }
            t.resume()
            timer = t
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel()
            (timer, picture, crop, fresh) = (nil, nil, nil, false)
        }
    }

    private func tell() {
        let now = ProcessInfo.processInfo.systemUptime
        guard picture != nil, fresh || now - told >= 1 else { return }
        told = now
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.onPicture?() } }
    }

    /// A peek must never consume the frame destined for the guests.
    func preview(_ done: @escaping @MainActor (Data?) -> Void) {
        queue.async { [self] in
            let data = picture.flatMap { Self.jpeg($0, crop: crop, in: context) }
            DispatchQueue.main.async { done(data) }
        }
    }

    /// The picture as a JPEG, or nil when it is the one asked for last. `done` is on the main thread.
    func next(_ done: @escaping @MainActor (Data?) -> Void) {
        queue.async { [self] in
            let data = fresh ? picture.flatMap { Self.jpeg($0, crop: crop, in: context) } : nil
            fresh = false
            DispatchQueue.main.async { MainActor.assumeIsolated { done(data) } }
        }
    }

    static func jpeg(_ buffer: CVPixelBuffer, crop: CGRect?, in context: CIContext) -> Data? {
        let all = CIImage(cvPixelBuffer: buffer), full = all.extent
        let c = crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let part = CGRect(x: c.minX * full.width, y: (1 - c.maxY) * full.height, width: c.width * full.width, height: c.height * full.height).integral.intersection(full)
        guard part.width >= 2, part.height >= 2 else { return nil }
        let size = size(of: full.size, crop: crop)
        let scaled = all.cropped(to: part).transformed(by: CGAffineTransform(translationX: -part.minX, y: -part.minY))
            .transformed(by: CGAffineTransform(scaleX: size.width / part.width, y: size.height / part.height), highQualityDownsample: true)
            .cropped(to: CGRect(origin: .zero, size: size))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return context.jpegRepresentation(of: scaled, colorSpace: space, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.9])
    }
}


/// Retired callbacks can arrive after the next source was selected.
final class SharedFrameFeed: @unchecked Sendable {
    private let live: LiveScreen
    private let lock = NSLock()
    private var active = true

    init(_ live: LiveScreen) { self.live = live }
    func send(_ frame: CVPixelBuffer, crop: CGRect?) {
        lock.withLock { if active { live.got(frame, crop: crop) } }
    }
    func end() {
        lock.withLock {
            active = false
            live.stop()
        }
    }
}
