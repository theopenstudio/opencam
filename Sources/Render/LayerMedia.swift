import AVFoundation
import CoreImage
import Document
import ImageIO

/// What a clip in the library is right now, on this Mac.
package enum LayerSource: Sendable {
    /// `small`: a light copy, good enough to look at and never to export.
    case file(URL, small: Bool)
    /// Why it can't be shown, and what to do. A whole sentence for the person, such as which drive to plug in.
    case missing(String)
}

/// Turns the id a B-roll layer keeps into a file. The Footage library supplies one, in `LayerLibrary.assets`.
package protocol LayerAssets: Sendable {
    /// `original`: for an export. Anything but the original, or `.missing`, stops the export.
    func clip(_ id: String, original: Bool) async -> LayerSource
}

/// No library connected.
package struct NoLayerAssets: LayerAssets {
    package init() {}
    package func clip(_ id: String, original: Bool) async -> LayerSource { .missing("Connect your footage library to find it.") }
}

package enum LayerLibrary {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var current: any LayerAssets = NoLayerAssets()
    /// Set once, when the app opens.
    package static var assets: any LayerAssets {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

/// The file behind one layer, opened.
package struct LayerMedia {
    enum Content {
        case video(AVAssetTrack, range: CMTimeRange, transform: CGAffineTransform, sound: AVAssetTrack?, soundRange: CMTimeRange)
        case still(CIImage)
        case sound(AVAssetTrack, range: CMTimeRange)
        case missing(String)
    }
    let content: Content
    /// A light copy of the real file. Never exported.
    package let isSmall: Bool
    /// A GIF or one from the internet: it plays again when it ends. Anything else stays on its last frame.
    package private(set) var loops = false
    /// Which fields this was opened for, so a layer that now shows something else is opened again.
    package let key: String
    // Tracks do not keep their assets alive.
    private let asset: AVAsset?

    /// Why it can't be shown. nil: it can.
    package var missing: String? { if case let .missing(why) = content { return why } else { return nil } }
    /// Its picture's size in pixels, upright. nil: it has none.
    package private(set) var size: CGSize?
    /// How long its clip is. nil: a picture, or missing.
    package var length: Double? {
        switch content {
        case let .video(_, range, _, _, _), let .sound(_, range): return range.duration.seconds
        default: return nil
        }
    }

    /// nil: the layer has no file. A zoom and a transition have none, and a caption the app writes itself has none.
    package static func key(_ l: Layer) -> String? {
        switch l.kind {
        case .zoom, .transition, nil: return nil
        case .caption: return l.clipIsCurrent ? l.asset.map { "job/\($0.job)/\($0.file)" } : nil
        case .broll where l.clip != nil: return "library/\(l.clip!)"
        default: return l.asset.map { "job/\($0.job)/\($0.file)" } ?? "none"
        }
    }

    private init(_ content: Content, small: Bool = false, key: String, asset: AVAsset? = nil) {
        self.content = content
        isSmall = small
        self.key = key
        self.asset = asset
        if case let .still(image) = content { size = image.extent.size }
    }

    static func open(_ l: Layer, key: String, near movie: URL, original: Bool, assets: any LayerAssets) async -> LayerMedia {
        var url: URL, small: Bool
        var loops = false
        if l.kind == .broll, let id = l.clip {
            switch await assets.clip(id, original: original) {
            case let .file(file, light): (url, small) = (file, light)
            case let .missing(why): return .init(.missing(why), key: key)
            }
            guard FileManager.default.fileExists(atPath: url.path) else { return .init(.missing("Its file is not there any more."), key: key) }
        } else {
            guard let asset = l.asset else { return .init(.missing("It has no file."), key: key) }
            guard let file = Layer.find(asset, near: movie) else { return .init(.missing("Its file, \((asset.file as NSString).lastPathComponent), is not in the \(asset.job == Layer.you ? "project's assets any more. Drop it in again" : "job's folder any more. Ask Claude to make it again"), or delete it."), key: key) }
            (url, small) = (file, false)
        }
        let broken = LayerMedia(.missing("Its file, \(url.lastPathComponent), can't be opened."), key: key)
        if l.kind != .sound, l.kind != .broll || l.clip == nil {
            loops = url.lastPathComponent.hasPrefix("gif-")
            if let film = await MovingPicture.film(of: url) { (url, loops) = (film, true) }
        }
        if l.kind != .sound, let image = picture(url) { return .init(.still(image), small: small, key: key) }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let sound = try? await asset.loadTracks(withMediaType: .audio).first
        let soundRange = (try? await sound?.load(.timeRange)) ?? .zero
        if l.kind == .sound {
            guard let sound, !soundRange.isEmpty else { return broken }
            return .init(.sound(sound, range: soundRange), key: key, asset: asset)
        }
        guard let track = try? await asset.loadTracks(withMediaType: .video).first, let range = try? await track.load(.timeRange), !range.isEmpty,
              let transform = try? await track.load(.preferredTransform) else { return broken }
        var out = LayerMedia(.video(track, range: range, transform: transform, sound: sound, soundRange: soundRange), small: small, key: key, asset: asset)
        out.loops = loops
        if let size = try? await track.load(.naturalSize).applying(transform) { out.size = CGSize(width: abs(size.width), height: abs(size.height)) }
        return out
    }

    /// A picture file, upright and decoded, at most as wide as a 4K frame. nil: it isn't one.
    static func picture(_ url: URL) -> CIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 3840, kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { return nil }
        return CIImage(cgImage: image)
    }
}

/// A layer whose file can't be used for an export.
package struct LayerProblem: LocalizedError, Equatable {
    package let label: String, why: String
    package var errorDescription: String? { "\u{201C}\(label)\u{201D} can't be exported. \(why)" }
}

package extension EditMedia {
    /// Opens the files of `t`'s layers that are not open yet, and lets go of the others. `original`: for an export, every one again as the real file.
    mutating func openLayers(_ t: Timeline, original: Bool = false, assets: any LayerAssets = LayerLibrary.assets) async {
        var open: [String: LayerMedia] = [:]
        // Halves of a split caption play the clip of the one they were, so that one's file is opened too.
        for l in (t.layers ?? []) + t.joinedLayers {
            guard l.isUsable, let key = LayerMedia.key(l), open[key] == nil else { continue }
            // One that was missing may be there by now.
            if !original, let had = layers[key], had.missing == nil { open[key] = had } else {
                open[key] = await LayerMedia.open(l, key: key, near: movie, original: original, assets: assets)
            }
        }
        layers = open
    }

    func layerMedia(_ l: Layer) -> LayerMedia? { LayerMedia.key(l).flatMap { layers[$0] } }

    /// Opens footage that was put in. `original`: for an export, only the real file will do. Throws why not, in words for the person.
    static func openFootage(_ name: String, near movie: URL, original: Bool, assets: any LayerAssets = LayerLibrary.assets) async throws -> EditMedia {
        let place = Timeline.Fill.footage(name)
        var url: URL?, small = false, why = "Its file is not in the project any more. Drop it in again, or delete it."
        if let id = place.clip {
            switch await assets.clip(id, original: original) {
            case let .file(file, light): (url, small) = (file, light)
            case let .missing(reason): why = reason
            }
        } else if let asset = place.asset { url = Layer.find(asset, near: movie) }
        guard var url, FileManager.default.fileExists(atPath: url.path) else { throw LayerProblem(label: name, why: why) }
        if original, small { throw LayerProblem(label: name, why: "Only a small copy of it is here. Connect the drive its original is on.") }
        if let film = await MovingPicture.film(of: url) {
            url = film
        } else if ProjectAssets.kind(url) == .picture {
            url = try await StillMovie.make(from: url)
        }
        var media = try await EditMedia.open(movie: url, wav: nil)
        guard media.hasPicture else { throw LayerProblem(label: name, why: "Its file, \(url.lastPathComponent), can't be opened.") }
        media.isFootage = true
        media.isSmall = small
        return media
    }

    /// Footage in the video that can't be exported as it is. Left out, everything after it would play earlier.
    func footageProblems(_ t: Timeline) -> [LayerProblem] {
        t.cuts.filter { $0.on && $0.gone != true }.compactMap { cut in
            guard let file = cut.fill?.file, Timeline.Fill.isFootage(file), fills[file]?.isSmall != false else { return nil }
            return .init(label: cut.why, why: fills[file] == nil ? "Its file can't be found. Connect the drive it is on, or delete it." : "Only a small copy of it is here. Connect the drive its original is on.")
        }
    }

    /// Layers that can't be exported as they are, by start. Nothing is ever left out of a video, or shown small, without a word.
    func layerProblems(_ t: Timeline) -> [LayerProblem] {
        var seen = Set<String>()
        return t.layerRuns(pieces(t)).compactMap { run in
            let l = run.layer
            // One that is hidden and silent gives the video nothing, so its file isn't needed.
            guard seen.insert(l.id).inserted, !l.isHidden || l.volume > 0, let key = LayerMedia.key(l) else { return nil }
            guard let media = layers[key] else { return .init(label: l.label, why: "Its file was not opened.") }
            if let why = media.missing { return .init(label: l.label, why: why) }
            return media.isSmall ? .init(label: l.label, why: "Only a small copy of it is here. Connect the drive its original is on.") : nil
        }
    }
}
