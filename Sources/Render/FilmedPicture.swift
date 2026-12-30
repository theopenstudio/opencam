import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Document
import Foundation
import Vision

/// How a filmed desk or board is drawn: made straight, turned, easier to read. The preview, the editor and the export all use this one, so what you see is what is saved.
package enum FilmedPicture {
    /// `image`: the whole picture as filmed, from 0, 0. The one that comes back is `one.size(of:)` big, from 0, 0.
    package static func draw(_ image: CIImage, _ one: FilmedScreen) -> CIImage {
        guard !one.isPlain, image.extent.width > 1, image.extent.height > 1 else { return image }
        let raw = image.extent.size
        var out = image
        if let c = one.usable {
            let flat = one.flat(raw)
            func at(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * raw.width, y: (1 - p.y) * raw.height) }
            let f = CIFilter.perspectiveCorrection()
            f.inputImage = image.clampedToExtent()
            (f.topLeft, f.topRight, f.bottomRight, f.bottomLeft) = (at(c[0]), at(c[1]), at(c[2]), at(c[3]))
            if let straight = f.outputImage, straight.extent.width > 1, !straight.extent.isInfinite {
                let e = straight.extent
                out = straight.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
                    .transformed(by: CGAffineTransform(scaleX: flat.width / e.width, y: flat.height / e.height), highQualityDownsample: true)
                    .clampedToExtent().cropped(to: CGRect(origin: .zero, size: flat))
            }
        }
        if one.clear == true { out = clear(out) }
        guard one.quarter > 0 else { return out }
        // To the right, as seen: down the page in Core Image's own direction.
        let turned = out.oriented([.up, .right, .down, .left][one.quarter])
        return turned.transformed(by: CGAffineTransform(translationX: -turned.extent.minX, y: -turned.extent.minY))
    }

    /// The most it lifts a dark corner, in light. About one and a half times as bright to the eye.
    static let mostLift = 2.2
    /// How much of the even light there is in what is shown. The rest is the picture as filmed.
    static let share: Float = 0.7

    /// Evens out the light on the board and lifts white and ink a little. Every point is only made lighter or darker by how bright the board is around it, so nothing is drawn that was not there.
    static func clear(_ image: CIImage) -> CIImage {
        let whole = image.extent, small = 160 / max(whole.width, whole.height)
        // The board without what is on it: thin dark lines are gone once the lightest point nearby is taken.
        let less = image.clampedToExtent().transformed(by: CGAffineTransform(scaleX: small, y: small), highQualityDownsample: true)
        let light = CIFilter.morphologyMaximum()
        light.inputImage = less
        light.radius = 5
        let soft = CIFilter.gaussianBlur()
        soft.inputImage = light.outputImage
        soft.radius = 7
        let floor = CGFloat(1 / mostLift), clamp = CIFilter.colorClamp()
        clamp.inputImage = soft.outputImage?.transformed(by: CGAffineTransform(scaleX: 1 / small, y: 1 / small)).cropped(to: whole)
        clamp.minComponents = CIVector(x: floor, y: floor, z: floor, w: 1)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        let divide = CIFilter.divideBlendMode()
        divide.inputImage = clamp.outputImage
        divide.backgroundImage = image
        guard let even = divide.outputImage?.cropped(to: whole) else { return image }
        let mix = CIFilter.mix()
        mix.inputImage = even
        mix.backgroundImage = image
        mix.amount = share
        // White a little whiter and ink a little darker. What is in the middle stays.
        let tone = CIFilter.toneCurve()
        tone.inputImage = mix.outputImage
        tone.point0 = CGPoint(x: 0, y: 0)
        tone.point1 = CGPoint(x: 0.25, y: 0.2)
        tone.point2 = CGPoint(x: 0.5, y: 0.5)
        tone.point3 = CGPoint(x: 0.75, y: 0.8)
        tone.point4 = CGPoint(x: 1, y: 1)
        return tone.outputImage?.cropped(to: whole) ?? image
    }

    /// The same for a still picture, for the editor and the small pictures.
    package static func image(_ image: CGImage, _ one: FilmedScreen?) -> CGImage {
        guard let one, !one.isPlain else { return image }
        let out = draw(CIImage(cgImage: image), one)
        return context.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: image.colorSpace ?? CGColorSpaceCreateDeviceRGB()) ?? image
    }

    static let context = CIContext(options: [.cacheIntermediates: false])
}

/// Draws the live picture of a desk or a board. One for each, used on one queue at a time.
package final class FilmedPreview {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var pool: (size: CGSize, pool: CVPixelBufferPool)?
    private let lock = NSLock()
    private var _look: FilmedScreen?
    package var look: FilmedScreen? {
        get { lock.withLock { _look } }
        set { lock.withLock { _look = newValue } }
    }

    package init() {}

    /// nil: it is shown as it is.
    package func buffer(_ pixels: CVPixelBuffer) -> CVPixelBuffer? {
        guard let look, !look.isPlain else { return nil }
        let image = FilmedPicture.draw(CIImage(cvPixelBuffer: pixels), look), size = image.extent.size
        if pool?.size != size {
            var new: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferWidthKey: Int(size.width), kCVPixelBufferHeightKey: Int(size.height), kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                                               kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &new)
            pool = new.map { (size, $0) }
        }
        var out: CVPixelBuffer?
        guard let pool = pool?.pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let out else { return nil }
        CVBufferPropagateAttachments(pixels, out)
        let space = CVBufferCopyAttachments(pixels, .shouldPropagate).flatMap { CVImageBufferCreateColorSpaceFromAttachments($0)?.takeRetainedValue() }
        context.render(image, to: out, bounds: image.extent, colorSpace: space ?? CGColorSpace(name: CGColorSpace.itur_709))
        return out
    }
}

/// Finds the four corners of a whiteboard, or of a sheet on the wall, by itself. With Apple's own Vision, on this Mac.
package enum BoardFinder {
    /// As fractions from the top left: top left, top right, bottom right, bottom left. nil: none is clear enough.
    package static func corners(in pixels: CVPixelBuffer) -> [CGPoint]? { find(VNImageRequestHandler(cvPixelBuffer: pixels), CIImage(cvPixelBuffer: pixels)) }
    package static func corners(in image: CGImage) -> [CGPoint]? { find(VNImageRequestHandler(cgImage: image), CIImage(cgImage: image)) }

    private static func find(_ handler: VNImageRequestHandler, _ image: CIImage) -> [CGPoint]? {
        let ask = VNDetectRectanglesRequest()
        ask.minimumAspectRatio = 0.25
        ask.maximumAspectRatio = 1
        ask.minimumSize = 0.25
        ask.quadratureTolerance = 35
        ask.minimumConfidence = 0.5
        ask.maximumObservations = 8
        try? handler.perform([ask])
        let all = (ask.results ?? []).map { r in [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft].map { CGPoint(x: min(max($0.x, 0), 1), y: min(max(1 - $0.y, 0), 1)) } }
        // A board is big and light. A door or a screen that is off is only big.
        return all.filter { FilmedScreen.works($0) && area($0) > 0.08 }.max { area($0) * (0.3 + light($0, image)) < area($1) * (0.3 + light($1, image)) }
    }

    static func area(_ c: [CGPoint]) -> Double { abs((0..<4).reduce(0.0) { $0 + c[$1].x * c[($1 + 1) % 4].y - c[($1 + 1) % 4].x * c[$1].y }) / 2 }

    /// How light it is in the middle of it, 0 to 1.
    private static func light(_ c: [CGPoint], _ image: CIImage) -> Double {
        let x = c.map(\.x).sorted(), y = c.map(\.y).sorted(), e = image.extent
        let r = CGRect(x: e.minX + x[1] * e.width, y: e.minY + (1 - y[2]) * e.height, width: max(1, (x[2] - x[1]) * e.width), height: max(1, (y[2] - y[1]) * e.height))
        let f = CIFilter.areaAverage()
        f.inputImage = image
        f.extent = r
        guard let out = f.outputImage else { return 0 }
        var p = [UInt8](repeating: 0, count: 4)
        FilmedPicture.context.render(out, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return Double(Int(p[0]) + Int(p[1]) + Int(p[2])) / 765
    }

    /// Found twice in about the same place counts: once can be a shadow, or the phone still being put down.
    package static func agree(_ a: [CGPoint]?, _ b: [CGPoint]?) -> Bool {
        guard let a, let b, a.count == 4, b.count == 4 else { return false }
        return zip(a, b).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 0.03 }
    }
}

package extension FilmedPicture {
    /// A small still of a picture as filmed.
    static func still(_ pixels: CVPixelBuffer, width: Double) -> CGImage? {
        let image = CIImage(cvPixelBuffer: pixels), k = min(1, width / max(1, image.extent.width))
        let small = image.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true)
        return context.createCGImage(small, from: small.extent.integral)
    }
}
