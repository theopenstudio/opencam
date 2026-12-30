import AVFoundation
import Document
import Vision

/// Finds faces on the edited video's own frames, to place captions by them. On this Mac, with Apple's Vision: no picture leaves it.
package final class FaceFinder: @unchecked Sendable {
    /// Faces in one frame, as shares of it from the top left.
    package typealias Look = @Sendable (CGImage) throws -> [Layer.Box]

    package static let vision: Look = { image in
        // The newest way, and where it sees nobody the one before it, which sometimes still does.
        var found: [VNFaceObservation] = []
        for way in VNDetectFaceRectanglesRequest.supportedRevisions.sorted().suffix(2).reversed() where found.isEmpty {
            let ask = VNDetectFaceRectanglesRequest()
            ask.revision = way
            try VNImageRequestHandler(cgImage: image).perform([ask])
            found = ask.results ?? []
        }
        return found.map { f in
            let b = f.boundingBox
            return .init(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
        }
    }

    private let look: Look, lock = NSLock()
    /// What was found, by the moment in the edited video, for the picture as it was then.
    private var picture: Picture?, found: [Int: [Layer.Box]] = [:]

    /// The edit as it matters here, and which of its files were open then.
    private struct Picture: Equatable { var edit: Timeline, files: Set<String>, room: Bool }

    package init(_ look: @escaping Look = FaceFinder.vision) { self.look = look }

    /// Only what moves or changes the picture a face is in.
    static func bare(_ t: Timeline) -> Timeline {
        var t = t
        t.layers = (t.layers ?? []).filter { $0.kind == .zoom && $0.isUsable }
        (t.blurs, t.notes, t.generalNotes, t.grade, t.grade2, t.gradeParts, t.sound, t.declined) = (nil, nil, nil, nil, nil, nil, nil, nil)
        (t.stars, t.quiet) = ([], [])
        (t.voiceSplits, t.pictureSplits, t.dark) = (nil, nil, nil)
        (t.voiceOn, t.clean, t.volume) = (false, false, 1)
        return t
    }

    private func known(_ t: Picture) -> [Int: [Layer.Box]] {
        lock.lock()
        defer { lock.unlock() }
        if picture != t { (picture, found) = (t, [:]) }
        return found
    }

    private func keep(_ faces: [Layer.Box], at tick: Int, of t: Picture) {
        lock.lock()
        defer { lock.unlock() }
        if picture == t { found[tick] = faces }
    }

    /// The moments to look at for each caption, in twentieths of a second of the edited video. Where the person is hidden there is nothing to look at.
    static func moments(_ captions: [Layer], _ t: Timeline, _ pieces: [Timeline.Piece]) -> [String: [Int]] {
        var all = t
        all.layers = captions
        let runs = all.layerRuns(pieces), most = max(1, min(3, 900 / max(runs.count, 1)))
        var hidden = t
        hidden.layers = (t.layers ?? []).filter { $0.isUsable && !$0.isHidden && [.broll, .picture].contains($0.kind) && $0.box.width >= 0.95 && $0.box.height >= 0.95 }
        let covered = hidden.layerRuns(pieces)
        var out: [String: [Int]] = [:]
        for r in runs {
            let n = min(most, max(1, Int((r.length / 0.8).rounded(.up))))
            for i in 0..<n {
                let s: Double = r.start + r.length * (Double(i) + 0.5) / Double(n)
                if !covered.contains(where: { s >= $0.start && s < $0.end }) { out[r.layer.id, default: []].append(Int((s * 20).rounded())) }
            }
        }
        return out
    }

    /// What is on the picture while each caption shows. Slow the first time, and never on the main thread. `progress`: from 0 to 1.
    package func scenes(for captions: [Layer], in t: Timeline, _ media: EditMedia, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> [String: CaptionPlace.Scene] {
        try await Task.detached(priority: .userInitiated) { [self] in
            let bare = Self.bare(t), pieces = media.pieces(t), moments = Self.moments(captions, t, pieces)
            let now = Picture(edit: bare, files: Set(media.fills.keys), room: media.room(t) != nil)
            var have = known(now)
            let wanted = Set(moments.values.joined()).subtracting(have.keys).sorted()
            if !wanted.isEmpty, media.hasPicture, t.pictureOn {
                let job = AIActivity("Caption placement", take: media.movie, tool: "Apple Vision")
                try await job.run {
                    let built = try media.build(bare, pieces: pieces, picture: true, voice: false)
                    let maker = AVAssetImageGenerator(asset: built.asset)
                    maker.videoComposition = built.video
                    maker.appliesPreferredTrackTransform = true
                    maker.maximumSize = CGSize(width: 720, height: 720)
                    let near = CMTime(value: 1, timescale: 10)
                    (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (near, near)
                    let last = max(0, built.asset.duration.seconds - 1 / Double(max(media.fps, 24)))
                    for (n, tick) in wanted.enumerated() {
                        try Task.checkCancellation()
                        // A frame that can't be read is as one without a face.
                        let image = try? await maker.image(at: EditMedia.time(min(Double(tick) / 20, last))).image
                        let faces = try image.map { i in try autoreleasepool { try look(i) } } ?? []
                        have[tick] = faces
                        keep(faces, at: tick, of: now)
                        progress(Double(n + 1) / Double(wanted.count))
                    }
                } summary: { "\(wanted.count) frames checked" }
            }
            var out: [String: CaptionPlace.Scene] = [:]
            for l in captions {
                let faces = (moments[l.id] ?? []).compactMap { have[$0] }
                out[l.id] = CaptionPlace.Scene(faces: faces, taken: t.over(l).taken.map(\.box))
            }
            return out
        }.valueCancelling()
    }
}

private extension Task where Failure == Error {
    /// The value, and stopped when the one that waits for it is.
    func valueCancelling() async throws -> Success { try await withTaskCancellationHandler { try await value } onCancel: { cancel() } }
}
