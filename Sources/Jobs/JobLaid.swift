import Document
import Foundation

/// What a job has on one of its takes right now. Read from the take itself, so it also holds for jobs from before the app kept count, and for what the person changed since.
package struct JobLaid: Equatable, Sendable {
    package var movie: URL
    /// The take's own title, as it is now.
    package var title: String?
    package var layers: [Layer]
    /// When the take was last saved.
    package var saved: Date?

    package init(movie: URL, title: String? = nil, layers: [Layer], saved: Date? = nil) {
        self.movie = movie
        self.title = title
        self.layers = layers
        self.saved = saved
    }

    /// "1 transition, 2 pictures", in the order they show.
    package var words: String {
        var order: [Layer.Kind] = [], count: [Layer.Kind: Int] = [:]
        for k in layers.sorted(by: { $0.start < $1.start }).compactMap(\.kind) {
            if count[k] == nil { order.append(k) }
            count[k, default: 0] += 1
        }
        return order.map { k in
            let n = count[k]!, name = k == .broll ? "B-roll clip" : k.rawValue
            return "\(n) \(name)\(n == 1 ? "" : "s")"
        }.joined(separator: ", ")
    }

    /// The one that says most in a picture: something on the film rather than over all of it.
    package var face: Layer? {
        func whole(_ l: Layer) -> Bool { l.kind?.isPlaced != true || l.box.width * l.box.height > 0.9 }
        let all = layers.filter { $0.kind != .sound }.sorted { $0.start < $1.start }
        return all.first { !whole($0) } ?? all.first ?? layers.first
    }
}

package extension Job {
    /// The words every job from Make Overlays starts with.
    static let overlaysStart = "Add overlays to this take"
    static let approvedOverlaysStart = overlaysStart + " using only these approved suggestions"
    var approvedOnly: Bool { sentence.hasPrefix(Self.approvedOverlaysStart) }
    /// It was sent by Make Overlays.
    var isFromOverlays: Bool { sentence.hasPrefix(Self.overlaysStart) }
    /// It made no video, and isn't meant to: what it makes is on the take.
    var isOnTake: Bool { results.isEmpty && (overlays != nil || isFromOverlays) }
}

package extension JobStore {
    /// When this take was last saved. nil: never.
    static func saved(_ movie: URL) -> Date? {
        let url = TakeStore.url(for: movie) ?? Edit.url(for: movie)
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// The first of its takes that has layers of this job. `had`: what was read before, used again when that take wasn't saved since.
    func laid(_ job: Job, had: JobLaid? = nil) -> JobLaid? {
        for movie in job.inputs.filter({ $0.kind == .take }).map({ now($0).url }) {
            let saved = Self.saved(movie)
            if let had, had.movie == movie, had.saved == saved, saved != nil { return had }
            guard let edit = try? Edit.load(for: movie) else { continue }
            let own = (edit.timeline?.layers ?? []).filter { $0.by == job.id && $0.isUsable }
            if !own.isEmpty { return .init(movie: movie, title: edit.title, layers: own, saved: saved) }
        }
        return nil
    }
}
