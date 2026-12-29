import AVFoundation
import AppKit
import ImageIO
import Render
import SwiftUI

/// Small pictures for the Library, read and made small away from the main thread, and kept while there is room.
final class Thumbs: @unchecked Sendable {
    static let shared = Thumbs()

    private let kept = NSCache<NSString, CGImage>()
    private let reading = OperationQueue()

    init() {
        kept.totalCostLimit = 160 << 20
        reading.maxConcurrentOperationCount = 4
        reading.qualityOfService = .userInitiated
    }

    /// Something is covered now that wasn't: every picture is read again.
    func forget() { kept.removeAllObjects() }

    private static func key(_ url: URL, _ size: Int) -> NSString { "\(size) \(url.path)" as NSString }

    /// What is here already, so a cell that comes back on screen doesn't blink.
    func ready(_ url: URL?, _ size: Int) -> CGImage? { url.flatMap { kept.object(forKey: Self.key($0, size)) } }

    /// `size` is its longest side. A video gives a picture from its start.
    func picture(_ url: URL, _ size: Int) async -> CGImage? {
        let key = Self.key(url, size)
        if let found = kept.object(forKey: key) { return found }
        let job = Job()
        let image: CGImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                reading.addOperation { done.resume(returning: job.stopped ? nil : Self.read(url, size)) }
            }
        } onCancel: { job.stop() }
        if let image { kept.setObject(image, forKey: key, cost: image.bytesPerRow * image.height) }
        return image
    }

    private final class Job: @unchecked Sendable {
        private let lock = NSLock()
        private var off = false
        var stopped: Bool { lock.withLock { off } }
        func stop() { lock.withLock { off = true } }
    }

    private static func read(_ url: URL, _ size: Int) -> CGImage? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 {
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size, kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
        }
        let maker = AVAssetImageGenerator(asset: LibraryPlayer.asset(url))
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: size, height: size)
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (.positiveInfinity, .positiveInfinity)
        var actual = CMTime.zero
        guard let image = try? maker.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: &actual) else { return nil }
        return KeyCovers.covered(image, movie: url, at: [1, actual.seconds])
    }
}

/// A picture that fills its place, or a plain dark tile until it is there.
struct Thumb: View {
    let url: URL?
    var size = 480
    var fill = true
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            if let image = image ?? Thumbs.shared.ready(url, size) {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if url == nil {
                Image(systemName: "film").font(.system(size: 22, weight: .light)).foregroundStyle(.quiet)
            }
        }
        .task(id: url) {
            image = Thumbs.shared.ready(url, size)
            if image == nil, let url { image = await Thumbs.shared.picture(url, size) }
        }
    }
}
