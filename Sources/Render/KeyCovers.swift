import CoreImage
import Document
import Foundation

/// The covers over keys and passwords. They are drawn on the screen file's own picture, before anything else is done with it,
/// so they are right in every layout, crop, move and cut. One solid color: blurred text can sometimes be worked out.
package enum KeyCovers {
    /// Half a picture, on both sides of a moment.
    static let slack = 0.025
    private static let gray = CIColor(red: 0.16, green: 0.16, blue: 0.17, alpha: 1, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!

    /// What is covered around `t` of the file: every time a key shows, also two of one key at once.
    static func boxes(_ keys: [FoundKey], at t: Double) -> [Blur.Box] {
        var out: [Blur.Box] = []
        for key in keys {
            for span in key.spans where span.covers(t - slack) || span.covers(t) || span.covers(t + slack) {
                var one = key
                one.spans = [span]
                for moment in [t - slack, t, t + slack] {
                    if let box = one.box(at: min(max(moment, span.start), span.end)), out.last != box { out.append(box) }
                }
            }
        }
        return out
    }

    /// `picture` with every box covered. A box grows to whole pixels and by its corner's radius, so nothing under it is left, round corners and all.
    static func draw(_ boxes: [Blur.Box], on picture: CIImage) -> CIImage {
        let e = picture.extent
        return boxes.reduce(picture) { out, b in
            // From the top left, as the boxes are. Core Image counts from the bottom left.
            let x0 = (b.x * e.width).rounded(.down), x1 = ((b.x + b.width) * e.width).rounded(.up)
            let y0 = (b.y * e.height).rounded(.down), y1 = ((b.y + b.height) * e.height).rounded(.up)
            guard x1 >= x0, y1 >= y0, [x0, x1, y0, y1].allSatisfy(\.isFinite) else { return CIImage(color: gray).cropped(to: e) }
            let radius = min(8, max(2, ((y1 - y0) * 0.2).rounded(.up)))
            let box = CGRect(x: e.minX + x0 - radius, y: e.minY + e.height - y1 - radius, width: x1 - x0 + radius * 2, height: y1 - y0 + radius * 2)
            return SceneCompositor.rounded(CIImage(color: gray).cropped(to: box), box, radius).composited(over: out).cropped(to: e)
        }
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// A still picture of a screen file, covered. nil when it can't be drawn: then it isn't shown at all.
    static func draw(_ boxes: [Blur.Box], on image: CGImage) -> CGImage? {
        guard !boxes.isEmpty else { return image }
        let picture = draw(boxes, on: CIImage(cgImage: image))
        return context.createCGImage(picture, from: picture.extent, format: .RGBA8, colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    /// A picture read straight from a take's own movie, for a thumbnail: covered as its video would be. `at`: the moments it may be of, in the file.
    package static func covered(_ image: CGImage, movie: URL, at: [Double]) -> CGImage? {
        guard let keys = (try? Edit.load(for: movie))?.keys?.covered[movie.lastPathComponent] else { return image }
        return draw(at.flatMap { boxes(keys, at: $0) }, on: image)
    }
}

extension KeysFound {
    /// Only what is covered, by file name. Files with nothing to cover aren't in it.
    package var covered: [String: [FoundKey]] { files.mapValues { $0.found.filter(\.isCovered) }.filter { !$0.value.isEmpty } }
}

/// One stretch of a track of the edited video that plays a file with covers.
struct CoverRun {
    /// In the edited video's time.
    let at: Double, end: Double
    /// Where `at` is in the file, and where its pictures stop: past that, the last one is held.
    let fileStart: Double, fileEnd: Double
    let keys: [FoundKey]
    /// A held still of one that left: what was covered at these moments of the file, all the way.
    var still: [Double]? = nil

    func boxes(at t: Double) -> [Blur.Box] {
        guard t >= at - KeyCovers.slack, t < end + KeyCovers.slack else { return [] }
        if let still { return still.flatMap { KeyCovers.boxes(keys, at: $0) } }
        return KeyCovers.boxes(keys, at: min(max(fileStart + t - at, fileStart), fileEnd))
    }

    /// Something of it is covered at some moment.
    var covers: Bool {
        if let still { return still.contains { !KeyCovers.boxes(keys, at: $0).isEmpty } }
        return keys.contains { $0.spans.contains { $0.end + KeyCovers.slack >= fileStart && $0.start - KeyCovers.slack <= max(fileEnd, fileStart) + 0.01 } }
    }
}

extension EditMedia {
    /// Covers what `found` says is covered, from the next build on. `open` does it with what is saved.
    package mutating func cover(_ found: KeysFound?) { keys = found?.covered ?? [:] }

    /// A picture read straight from a screen file of the take, covered. `at`: the moments it may be of, in that file.
    package func covered(_ image: CGImage, file: URL, at: [Double]) -> CGImage? {
        guard let keys = keys[file.lastPathComponent] else { return image }
        return KeyCovers.draw(at.flatMap { KeyCovers.boxes(keys, at: $0) }, on: image)
    }

    /// The screen files to look at for keys: of this, what was recorded after it and over parts of it. Footage isn't looked at.
    package var keyFiles: [(name: String, url: URL)] {
        Self.screenFiles(of: ([self] + more.compactMap(\.media) + fills.keys.sorted().compactMap { fills[$0] }).filter { !$0.isFootage }.map(\.movie))
    }

    /// The same, without opening the take.
    package static func keyFiles(for movie: URL, edit: Edit) -> [(name: String, url: URL)] {
        let parts = (edit.more ?? []).map(\.file) + edit.files.sorted()
        return screenFiles(of: [movie] + parts.filter { !Timeline.Fill.isFootage($0) }.compactMap { find($0, near: movie) })
    }

    /// Of each recording: its own movie when that is the screen, then the screens recorded beside it.
    private static func screenFiles(of movies: [URL]) -> [(name: String, url: URL)] {
        var seen: Set<String> = [], out: [(String, URL)] = []
        for movie in movies where seen.insert(movie.lastPathComponent).inserted {
            let own = Take.load(for: movie)?.isOfScreen == true ? [movie] : []
            for url in own + SceneFile.allScreenURLs(for: movie) { out.append((url.lastPathComponent, url)) }
        }
        return out
    }
}
