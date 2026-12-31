import CoreImage
import CoreVideo

/// Small copies of the camera's picture, for the recording bar.
final class SmallPictures: @unchecked Sendable {
    static let every = 1.5
    private let queue = DispatchQueue(label: "recorder.small", qos: .utility)
    private let context = CIContext(options: [.cacheIntermediates: false])

    func make(_ pixels: CVPixelBuffer, crop: CGRect? = nil, limit: CGFloat? = nil, _ done: @escaping (CGImage) -> Void) {
        queue.async { [context] in
            let image = CIImage(cvPixelBuffer: pixels), full = image.extent
            let part: CGRect
            if let crop {
                part = CGRect(x: crop.minX * full.width, y: (1 - crop.maxY) * full.height,
                              width: crop.width * full.width, height: crop.height * full.height).integral.intersection(full)
            } else {
                part = full
            }
            guard part.width > 0, part.height > 0 else { return }
            let scale = limit.map { min(1, $0 / max(part.width, part.height)) } ?? 72 / part.height
            let small = image.cropped(to: part).transformed(by: .init(scaleX: scale, y: scale))
            if let out = context.createCGImage(small, from: small.extent.integral) { done(out) }
        }
    }
}
