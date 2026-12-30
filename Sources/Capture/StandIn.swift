import AVFoundation

/// A black picture, for takes whose real picture is on the camera's own card, and for takes with no camera.
final class StandIn {
    static let format = FormatInfo(id: "stand-in", width: 1280, height: 720, fps: 30)
    let format: FormatInfo
    private let timer: DispatchSourceTimer

    /// The same at another size. Even numbers, for the encoder.
    static func format(for size: CGSize) -> FormatInfo {
        FormatInfo(id: Self.format.id, width: Int(size.width) / 2 * 2, height: Int(size.height) / 2 * 2, fps: Self.format.fps)
    }

    /// `frame` is called on `queue`, 30 times a second.
    init(_ format: FormatInfo = StandIn.format, on queue: DispatchQueue, time: @escaping () -> CMTime, frame: @escaping (CMSampleBuffer) -> Void) {
        timer = DispatchSource.makeTimerSource(queue: queue)
        self.format = format
        let picture = Self.black(format)
        timer.schedule(deadline: .now(), repeating: 1 / format.fps)
        timer.setEventHandler {
            guard let picture, let sample = Self.sample(picture, time()) else { return }
            frame(sample)
        }
        timer.resume()
    }

    deinit { timer.cancel() }

    /// One black picture of this size.
    static func one(_ width: Int, _ height: Int, at time: CMTime) -> CMSampleBuffer? {
        black(FormatInfo(id: format.id, width: max(2, width / 2 * 2), height: max(2, height / 2 * 2), fps: format.fps)).flatMap { sample($0, time) }
    }

    private static func black(_ format: FormatInfo) -> CVPixelBuffer? {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, format.width, format.height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out)
        guard let out else { return nil }
        CVPixelBufferLockBaseAddress(out, [])
        for p in 0..<2 {
            memset(CVPixelBufferGetBaseAddressOfPlane(out, p), p == 0 ? 16 : 128,
                   CVPixelBufferGetBytesPerRowOfPlane(out, p) * CVPixelBufferGetHeightOfPlane(out, p))
        }
        CVPixelBufferUnlockBaseAddress(out, [])
        return out
    }

    private static func sample(_ picture: CVPixelBuffer, _ time: CMTime) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?, out: CMSampleBuffer?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: picture, formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: picture, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &out)
        return out
    }
}
