import AVFoundation
import CoreImage
import Document

/// One frame of the edited video without its blurs, to try blurs on quickly.
package final class StillFrame: @unchecked Sendable {
    private let picture: CIImage
    private let context = CIContext(options: [.cacheIntermediates: false])

    package init(_ image: CGImage) { picture = CIImage(cgImage: image) }

    package func drawn(_ masks: [(blur: Blur, parts: [MaskPart]?)], at t: Double) -> CGImage? {
        context.createCGImage(Blur.draw(masks, at: t, on: picture, size: picture.extent.size), from: picture.extent)
    }

    /// `area`, fractions of a picture from the top left, in whole pixels of a picture `width` by `height`, never outside it.
    package static func pixels(_ area: CGRect, width: Int, height: Int) -> CGRect {
        let w = CGFloat(width), h = CGFloat(height)
        let x0 = (area.minX * w).rounded(), y0 = (area.minY * h).rounded(), x1 = (area.maxX * w).rounded(), y1 = (area.maxY * h).rounded()
        return CGRect(x: max(0, x0), y: max(0, y0), width: min(w, x1) - max(0, x0), height: min(h, y1) - max(0, y0))
    }
}

package extension EditMedia {
    /// `output` is in the edited video's time. Only `area` of the frame is kept, as fractions from the top left: the whole frame unless a room is on.
    func still(_ t: Timeline, pieces: [Timeline.Piece], at output: Double, size: CGFloat = 1600, area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) async throws -> StillFrame {
        var bare = t
        bare.blurs = nil
        // Blurs go under the layers, and are placed on the picture as it is without a zoom.
        bare.layers = nil
        let built = try build(bare, pieces: pieces, picture: true, voice: false)
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: size, height: size)
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        // Nothing is drawn at the very end.
        let last = max(0, built.asset.duration.seconds - 1 / Double(max(fps, 24)))
        let image = try await maker.image(at: Self.time(min(output, last))).image
        guard area != CGRect(x: 0, y: 0, width: 1, height: 1) else { return StillFrame(image) }
        return StillFrame(image.cropping(to: StillFrame.pixels(area, width: image.width, height: image.height)) ?? image)
    }
}
