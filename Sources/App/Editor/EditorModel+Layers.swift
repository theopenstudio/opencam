import AVFoundation
import Document
import Editing
import Render
import SwiftUI

/// What the editor keeps about layers that is not in the take.
@MainActor
final class Laying {
    fileprivate var opening: Task<Void, Never>?
    /// The real files, opened for one export.
    fileprivate var originals: [String: LayerMedia]?
    /// The same for footage that was put in between parts, and which of it was looked for.
    fileprivate var footage: [String: EditMedia] = [:], sought = Set<String>()
    fileprivate var shown = Date.distantPast, next: Task<Void, Never>?
    /// Where faces are in this take, and captions being placed by them.
    let faces = FaceFinder()
    var placing: Task<Void, Never>?
    /// The clip that is being dragged from the library.
    var carried: Cover?
    /// The same for something in the project's assets, also a picture.
    var carriedAsset: EditorAsset?
}

extension EditorModel {
    // MARK: Their files

    private func keys(_ t: Timeline) -> Set<String> { Set(((t.layers ?? []) + t.joinedLayers).filter(\.isUsable).compactMap(LayerMedia.key)) }

    /// A layer added, changed or brought back by undo may need a file that isn't open. The rest plays meanwhile.
    func openNewLayers() {
        guard let media, !keys(timeline).isSubset(of: media.layers.keys) else { return }
        laying.opening?.cancel()
        laying.opening = Task { [weak self] in
            guard var open = self?.media, let t = self?.timeline else { return }
            await open.openLayers(t)
            guard let self, !self.closed, !Task.isCancelled else { return }
            self.setLayers(open.layers)
            self.laying.opening = nil
            self.rebuild()
        }
    }

    /// Looks again for the files that were missing, such as after a drive was plugged in.
    func findMissingLayers() {
        Task {
            guard var open = media else { return }
            await open.openLayers(timeline)
            guard !closed else { return }
            setLayers(open.layers)
            let found = await Self.footage(footage(timeline).subtracting(open.fills.keys), near: take.movie, original: false)
            guard !closed else { return }
            addFootage(found)
            rebuild()
        }
    }

    /// Footage plays between its parts.
    var hasFootage: Bool { !footage(timeline).isEmpty }

    /// The footage that plays between the take's parts.
    private func footage(_ t: Timeline) -> Set<String> { Set(t.cuts.filter { $0.on && $0.gone != true }.compactMap { $0.fill?.file }.filter(Timeline.Fill.isFootage)) }

    private nonisolated static func footage(_ names: Set<String>, near movie: URL, original: Bool) async -> [String: EditMedia] {
        var out: [String: EditMedia] = [:]
        for name in names { out[name] = try? await EditMedia.openFootage(name, near: movie, original: original) }
        return out
    }

    /// nil: its file is fine, or still being opened.
    func missing(_ l: Layer) -> String? { media?.layerMedia(l)?.missing }

    /// An export never uses a light copy, so the real files are opened for each one.
    var hasOriginals: Bool { keys(timeline).isSubset(of: (laying.originals ?? [:]).keys) && footage(timeline).isSubset(of: laying.sought) }

    func openOriginals(then go: @escaping () -> Void) {
        Task {
            guard var open = media else { return }
            await open.openLayers(timeline, original: true)
            let names = footage(timeline), found = await Self.footage(names, near: take.movie, original: true)
            guard !closed else { return }
            (laying.originals, laying.footage, laying.sought) = (open.layers, found, names)
            go()
        }
    }

    /// The take with the real files, for one export. The next one opens them again.
    func takeOriginals() -> EditMedia? {
        var out = media
        if let originals = laying.originals { out?.layers = originals }
        // One whose real file isn't here is left out, and then the export says so and stops.
        for name in laying.sought { out?.fills[name] = laying.footage[name] }
        (laying.originals, laying.footage, laying.sought) = (nil, [:], [])
        return out
    }

    // MARK: Changing

    var selectedLayer: Layer? { if case let .layer(id)? = selection { return timeline.layer(id) } else { return nil } }

    /// Selects it everywhere. The playhead only moves if the layer doesn't show where it is.
    func selectLayer(_ id: String) {
        guard let l = timeline.layer(id) else { return }
        selection = .layer(id)
        let t = head.recorded
        if t < l.start || t >= l.end { pause(); seek(l.start) }
    }

    private static func name(_ l: Layer?) -> String { l?.kind?.title ?? "Layer" }

    func changeLayer(_ id: String, _ name: String? = nil, _ body: (inout Layer) -> Void) {
        change(name ?? "Change \(Self.name(timeline.layer(id)))") { $0.changeLayer(id, body) }
    }

    func moveLayer(_ id: String, to t: Double) { change("Move \(Self.name(timeline.layer(id)))") { $0.moveLayer(id, to: t, in: length) } }
    func trimLayer(_ id: String, start: Bool, to t: Double) { change("Trim \(Self.name(timeline.layer(id)))") { $0.trimLayer(id, start: start, to: t, in: length) } }

    /// While the mouse moves. `endDrag` makes it one undo.
    func dragLayer(_ id: String, _ body: (inout Timeline) -> Void) {
        drag { body(&$0) }
        showLayers()
    }

    func duplicateLayer(_ id: String) {
        var new: String?
        change("Duplicate \(Self.name(timeline.layer(id)))") { new = $0.duplicateLayer(id, in: length) }
        if let new { selectLayer(new) }
    }

    func deleteLayer(_ id: String) {
        let name = Self.name(timeline.layer(id))
        if selection == .layer(id) { selection = nil }
        change("Delete \(name)") { $0.removeLayers([id]) }
    }

    /// One piece out of the picture, or back, in one undo. It stays on the timeline.
    func hideLayer(_ id: String, _ hidden: Bool) {
        change("\(hidden ? "Hide" : "Show") \(Self.name(timeline.layer(id)))") { $0.hideLayers([id], hidden) }
    }

    /// A whole row of the timeline: every caption and banner, or every picture, and so on.
    func hideRow(_ kind: Layer.Kind, _ hidden: Bool) {
        let ids = Set(timeline.layers(kind).map(\.id))
        change("\(hidden ? "Hide" : "Show") \(kind.row)") { $0.hideLayers(ids, hidden) }
    }

    /// Everything one job added that is still there, in one undo.
    func takeBack(job: String) {
        let n = timeline.layers?.filter { $0.by == job }.count ?? 0
        guard n > 0 else { return }
        change("Take Back \(n) \(n == 1 ? "Layer" : "Layers")") { $0.removeLayers(by: job) }
    }

    /// The same item with its layers drawn anew, at most 20 times a second, so dragging one shows it where it will be.
    func showLayers() {
        laying.next?.cancel()
        let wait = 0.05 - Date().timeIntervalSince(laying.shown)
        guard wait <= 0 else {
            laying.next = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                if !Task.isCancelled { self?.showLayers() }
            }
            return
        }
        laying.shown = Date()
        guard let media, let item = player.currentItem, !original,
              let built = try? media.build(timeline, pieces: pieces, picture: timeline.pictureOn, voice: timeline.voiceOn),
              built.asset.tracks.map(\.trackID) == item.asset.tracks.map(\.trackID), built.asset.duration == item.asset.duration else { return }
        item.videoComposition = built.video
    }
}
