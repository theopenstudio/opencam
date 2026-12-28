import AVFoundation
import Document
import Editing
import ImageIO
import Interop
import Render
import SwiftUI

/// Something in the project's assets, and what it takes to lay it over the take.
struct EditorAsset: Identifiable, Equatable {
    let item: ProjectAssets.Item
    /// In pixels, upright.
    let size: CGSize
    /// 0: a picture.
    let length: Double

    var id: String { item.file }
    var asset: Layer.Asset { item.asset }
    /// To lay a video over a sentence. A picture can't.
    var cover: Cover? { item.kind == .video ? Cover(.made(asset), name: item.name, length: length) : nil }

    /// For the panel, which shows the library's clips too.
    var clip: LibraryClip {
        var c = LibraryClip(id: MadeClips.id(asset))
        (c.name, c.title, c.file, c.length) = (item.file, item.name, item.url, length)
        return c
    }

    static func == (a: Self, b: Self) -> Bool { a.item == b.item && a.size == b.size && a.length == b.length }

    /// nil: it can't be opened. Reads the disk.
    static func look(_ url: URL, _ kind: ProjectAssets.Kind) async -> (size: CGSize, length: Double)? {
        if kind == .picture {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = (all[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (all[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w > 0, h > 0 else { return nil }
            let turned = ((all[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) >= 5
            return (turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h), 0)
        }
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let (size, turn, range) = try? await track.load(.naturalSize, .preferredTransform, .timeRange), range.duration.seconds > 0 else { return nil }
        let shown = CGRect(origin: .zero, size: size).applying(turn)
        return shown.width != 0 && shown.height != 0 ? (CGSize(width: abs(shown.width), height: abs(shown.height)), range.duration.seconds) : nil
    }
}

extension EditorModel {
    /// Where something is dropped.
    enum Spot: Equatable {
        /// On the picture, in shares of it from its top left. It starts at the playhead.
        case picture(x: Double, y: Double)
        /// On the timeline, in the recording.
        case time(Double)
        /// Where the take is split, before this part. It goes in between, and what follows plays later. nil: at the end.
        case between(Timeline.Section?)
        case playhead
    }

    static let pictureSeconds = 10.0

    var takesDrops: Bool { ready && !original && !closed }

    // MARK: The project's assets

    func readAssets() async {
        let movie = take.movie, known = assets
        let found = await Task.detached(priority: .userInitiated) { () -> [EditorAsset] in
            var out: [EditorAsset] = []
            for item in ProjectAssets.list(for: movie) {
                if let had = known.first(where: { $0.item == item }) { out.append(had) } else if let l = await EditorAsset.look(item.url, item.kind) { out.append(.init(item: item, size: l.size, length: l.length)) }
            }
            return out
        }.value
        if !closed, found != assets { assets = found }
    }

    /// Dropped on the panel, or beside the picture: only kept with the project.
    func addAssets(_ urls: [URL]) {
        Task {
            let new = await bringIn(urls)
            guard !new.isEmpty, !closed else { return }
            openFootage()
            onSay?(new.count == 1 ? "\(new[0].item.name) is in this project's assets" : "\(new.count) files are in this project's assets")
        }
    }

    /// Dropped on the picture or the timeline: kept with the project, then laid there.
    func drop(_ urls: [URL], at spot: Spot) async {
        // Where the playhead is now, not where it is once a long video was copied.
        let t = time(of: spot), new = await bringIn(urls)
        guard !new.isEmpty, !closed else { return }
        await put(new, at: spot, from: t)
    }

    /// Between two parts, or on top.
    func put(_ all: [EditorAsset], at spot: Spot, from t: Double? = nil) async {
        guard case let .between(target) = spot else { return lay(all, at: spot, from: t) }
        guard takesDrops else { return onSay?("Wait until the take is ready, then drop it again") ?? () }
        await insert(all.map { ($0.item.name, Timeline.Fill.name($0.asset), 0, $0.item.kind == .picture ? Self.pictureSeconds : nil) }, before: target)
    }

    /// Copies them in. What it can't use is said, and left out.
    private func bringIn(_ urls: [URL]) async -> [EditorAsset] {
        guard !urls.isEmpty else { return [] }
        copying += 1
        defer { copying -= 1 }
        let movie = take.movie
        let (new, odd, why) = await Task.detached(priority: .userInitiated) { () -> ([EditorAsset], Int, String?) in
            var new: [EditorAsset] = [], odd = 0, why: String?
            for url in urls {
                guard let kind = ProjectAssets.kind(url), let l = await EditorAsset.look(url, kind) else { odd += 1; continue }
                do {
                    let item = try ProjectAssets.add(url, for: movie)
                    if !new.contains(where: { $0.item == item }) { new.append(.init(item: item, size: l.size, length: l.length)) }
                } catch { why = "\(url.lastPathComponent) could not be copied. \(error.localizedDescription)" }
            }
            return (new, odd, why)
        }.value
        guard !closed else { return [] }
        await readAssets()
        if let why { onSay?(why) } else if odd > 0 {
            onSay?(new.isEmpty ? "OpenCam takes PNG, JPG, HEIC and GIF pictures, and MOV, MP4 and M4V videos" : "\(odd) \(odd == 1 ? "file was" : "files were") left out: not a picture or a video OpenCam can open")
        }
        return new
    }

    // MARK: Laying them over the take

    private func time(of spot: Spot) -> Double { if case let .time(t) = spot { t } else { head.recorded } }

    /// One undo for all of them. Several come one after the other.
    func lay(_ all: [EditorAsset], at spot: Spot, from t: Double? = nil) {
        lay(all.map { a in
            (a.item.kind == .picture ? .picture : .broll, a.size, a.item.kind == .picture ? Self.pictureSeconds : a.length, a.item.name, { $0.asset = a.asset })
        }, at: spot, from: t ?? time(of: spot))
    }

    /// A clip from the library. It keeps the clip's id, and nothing is copied.
    func lay(_ c: Cover, at spot: Spot) async {
        if case let .between(target) = spot {
            guard takesDrops else { return onSay?("Wait until the take is ready, then drop it again") ?? () }
            let file = switch c.source {
            case let .library(id): Timeline.Fill.name(clip: id)
            case let .made(asset): Timeline.Fill.name(asset)
            }
            return await insert([(c.name, file, c.from, nil)], before: target)
        }
        let t = time(of: spot)
        var size = CGSize(width: 16, height: 9), length = c.length
        if case let .library(id) = c.source, case let .file(url, _) = await LayerLibrary.assets.clip(id, original: false), let l = await EditorAsset.look(url, .video) {
            size = l.size
            if length <= 0 { length = l.length }
        }
        guard !closed else { return }
        // A moment that was found by its words starts there.
        let from = length > 0 ? min(max(c.from, 0), max(0, length - 1)) : c.from
        lay([(.broll, size, length > 0 ? length - from : Self.pictureSeconds, c.name, { l in
            switch c.source {
            case let .library(id): l.clip = id
            case let .made(asset): l.asset = asset
            }
            l.from = from
        })], at: spot, from: t)
    }

    private typealias Laid = (kind: Layer.Kind, size: CGSize, seconds: Double, name: String, put: (inout Layer) -> Void)

    private func lay(_ all: [Laid], at spot: Spot, from t: Double) {
        guard takesDrops else { return onSay?("Wait until the take is ready, then drop it again") ?? () }
        let frame = frameSize == .zero ? self.frame.size(camera: CGSize(width: max(take.width, 1), height: max(take.height, 1))) : frameSize
        var new: [Layer] = [], at = t
        for one in all {
            guard let r = timeline.place(for: one.seconds, from: at, pieces) else { break }
            var l = Layer(one.kind, start: r.start, end: r.end)
            l.name = one.name
            one.put(&l)
            if case let .picture(x, y) = spot { l.box = .half(one.size, in: frame, x: x, y: y) } else if one.kind == .picture { l.box = .half(one.size, in: frame, x: 0.5, y: 0.5) }
            new.append(l)
            at = r.end
        }
        guard let first = new.first else { return }
        if playing { pause() }
        let panel = inspector
        change(new.count > 1 ? "Add \(new.count) Layers" : "Add \(first.kind?.title ?? "Layer")") { t in new.forEach { t.addLayer($0) } }
        selectLayer(first.id)
        // The panel stays for the next one.
        if panel == .footage || panel == .chat { inspector = panel }
        onSay?(new.count > 1 ? "\(new.count) layers added, one after the other" : "\(first.label) shows from \(Layer.clock(first.start)) to \(Layer.clock(first.end)). Drag it to move it")
    }
}

// MARK: Dropping

/// What is being dragged, from Finder or from the panel.
@MainActor
enum DroppedThings {
    static func files(_ providers: [NSItemProvider]) async -> [URL] {
        var out: [URL] = []
        for p in providers where p.canLoadObject(ofClass: URL.self) {
            let url: URL? = await withCheckedContinuation { done in _ = p.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) } }
            if let url, url.isFileURL { out.append(url) }
        }
        return out
    }

    private static func words(_ p: NSItemProvider?) async -> String? {
        guard let p, p.canLoadObject(ofClass: String.self) else { return nil }
        return await withCheckedContinuation { done in _ = p.loadObject(ofClass: String.self) { text, _ in done.resume(returning: text) } }
    }

    static func take(_ info: DropInfo, _ edit: EditorModel, at spot: EditorModel.Spot) -> Bool {
        let files = info.itemProviders(for: [.fileURL]), text = info.itemProviders(for: [.plainText]).first
        let asset = edit.laying.carriedAsset, cover = edit.laying.carried
        (edit.laying.carriedAsset, edit.laying.carried) = (nil, nil)
        Task {
            // Words can be handed over as if they were a file too. Only a real file is one.
            let urls = await Self.files(files)
            if !urls.isEmpty { return await edit.drop(urls, at: spot) }
            // Only what left the panel, and nothing else that happens to be text.
            let name = await words(text)
            if let asset, asset.item.name == name { await edit.put([asset], at: spot) } else if let cover, cover.name == name { await edit.lay(cover, at: spot) }
        }
        return true
    }

    static func can(_ info: DropInfo, _ edit: EditorModel) -> Bool {
        edit.takesDrops && (info.hasItemsConforming(to: [.fileURL]) || info.hasItemsConforming(to: [.plainText]) && (edit.laying.carried != nil || edit.laying.carriedAsset != nil))
    }
}

private struct Dropping: DropDelegate {
    let edit: EditorModel
    let spot: (CGPoint) -> EditorModel.Spot
    @Binding var at: CGPoint?
    /// Let go. SwiftUI tells about the mouse once more after that, which would bring the outline back for good.
    @Binding var landed: Bool

    func validateDrop(info: DropInfo) -> Bool { DroppedThings.can(info, edit) }
    func dropEntered(info: DropInfo) {
        landed = false
        at = info.location
    }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        if !landed { at = info.location }
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) { at = nil }
    func performDrop(info: DropInfo) -> Bool {
        landed = true
        at = nil
        return DroppedThings.take(info, edit, at: spot(info.location))
    }
}

/// On the picture: what is dropped lies where it's let go.
struct DropOnPicture: ViewModifier {
    @ObservedObject var edit: EditorModel
    @State private var at: CGPoint?
    @State private var landed = false
    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        let v = LayerOnPicture.video(edit.frameSize, in: size)
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .overlay(alignment: .topLeading) {
                if let at {
                    ZStack(alignment: .topLeading) {
                        Rectangle().strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [6])).frame(width: v.width, height: v.height).offset(x: v.minX, y: v.minY)
                        Image(systemName: "plus.circle.fill").font(.system(size: 24)).foregroundStyle(.white).shadow(radius: 3).position(at)
                    }
                    .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .plainText], delegate: Dropping(edit: edit, spot: { Self.spot($0, v) }, at: $at, landed: $landed))
    }

    static func spot(_ p: CGPoint, _ v: CGRect) -> EditorModel.Spot {
        guard v.width > 0, v.height > 0 else { return .playhead }
        return .picture(x: min(max((p.x - v.minX) / v.width, 0), 1), y: min(max((p.y - v.minY) / v.height, 0), 1))
    }
}

/// On the timeline: near a split it goes in between, anywhere else it lies on top from there. What is drawn while dragging says which.
struct DropOnTime: ViewModifier {
    @ObservedObject var edit: EditorModel
    let perPoint: Double
    /// Where the Picture and Voice rows are. nil: these rows only take what lies on top.
    var rows: ClosedRange<Double>?
    @State private var at: CGPoint?
    @State private var landed = false
    static let reach = 10.0

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) { if let at { mark(at).allowsHitTesting(false) } }
            .onDrop(of: [.fileURL, .plainText], delegate: Dropping(edit: edit, spot: { spot($0) }, at: $at, landed: $landed))
    }

    private func gap(_ p: CGPoint) -> (before: Timeline.Section?, view: Double)? {
        guard let rows, rows.contains(p.y) else { return nil }
        return edit.gap(at: edit.left + p.x * perPoint, reach: Self.reach * perPoint)
    }

    func spot(_ p: CGPoint) -> EditorModel.Spot {
        if let gap = gap(p) { return .between(gap.before) }
        return .time(edit.recorded(at: edit.left + p.x * perPoint))
    }

    private func mark(_ p: CGPoint) -> some View {
        GeometryReader { geo in
            let width = geo.size.width, top = rows?.lowerBound ?? 0, tall = rows.map { $0.upperBound - $0.lowerBound } ?? geo.size.height
            if let gap = gap(p) {
                let x = min(max((gap.view - edit.left) / perPoint, 4), width - 4)
                // As while a part is moved.
                RoundedRectangle(cornerRadius: 3).fill(.yellow).frame(width: 6, height: tall + 8).position(x: x, y: top + tall / 2)
                if rows != nil { says("Goes in between", x, width) }
            } else {
                let place = shown(p), x = place.lowerBound, w = min(place.upperBound, width) - max(x, 0)
                if w > 4 {
                    RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.18))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [6])))
                        .frame(width: w, height: tall).offset(x: max(x, 0), y: top)
                }
                Rectangle().fill(.white).frame(width: 2).offset(x: p.x - 1)
                if rows != nil { says("Lies on top", p.x, width) }
            }
        }
    }

    private func says(_ text: String, _ x: Double, _ width: Double) -> some View {
        DragHint(text: text).position(x: min(max(x, 70), max(70, width - 70)), y: 11)
    }

    /// From where to where it would show, in points. A file from Finder isn't read until it is dropped, so how long it is isn't known yet.
    private func shown(_ p: CGPoint) -> ClosedRange<Double> {
        let carried = edit.laying.carried.map { $0.length - $0.from } ?? edit.laying.carriedAsset.map { _ in EditorModel.pictureSeconds } ?? 0
        guard carried > 0, let r = edit.timeline.place(for: carried, from: edit.recorded(at: edit.left + p.x * perPoint), edit.pieces) else { return p.x...p.x }
        let axis = edit.axis, a = (axis.view(r.start) + axis.added(at: r.start) - edit.left) / perPoint, b = (axis.view(r.end) - edit.left) / perPoint
        return a...max(a, b)
    }
}
