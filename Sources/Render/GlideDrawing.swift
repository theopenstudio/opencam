import AVFoundation
import CoreImage
import Document

/// The picture while one layout becomes the next. See `Glide`.
extension SceneCompositor {
    /// What there is to draw at one moment.
    struct Moment {
        var size: CGSize, camera: CIImage?, screen: CIImage?, others: [CardSource: CIImage] = [:], cube: Data?
        /// In the edited video's time.
        var now: Double
        /// The room at this moment, if a layout takes one.
        var room: GradedRoom?
        var tall: Bool { size.height > size.width }
        /// How big the other cards' pictures are, also of one that has just stopped.
        func sizes(_ stop: Glide.Stop) -> [CardSource: CGSize] { stop.sizes.merging(others.mapValues(\.extent.size)) { $1 } }
    }

    static func moving(_ stops: [Glide.Stop], _ plan: SceneInstruction, _ m: Moment) -> CIImage {
        guard let last = stops.last else { return CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: m.size)) }
        let inside = stops.map { m.room != nil && $0.scene.takesRoom(tall: m.tall) }
        // Into a room, or out of it, is another picture altogether: one becomes the other.
        guard Set(inside).count == 1 else {
            return stops.reduce(CIImage?.none) { under, stop in
                let (blurs, parts) = masks(stops, plan, m, onto: [space(stop.scene, size: m.size, camera: m.camera?.extent.size, screen: m.screen?.extent.size ?? stop.sizes[.screen(0)], others: m.sizes(stop), room: m.room?.look, flipped: plan.flipped)])
                let still = frame(stop.scene, size: m.size, camera: m.camera, screen: m.screen, cube: m.cube, blurs: blurs, parts: parts, at: 0, room: m.room, others: m.others, flipped: plan.flipped, chosen: plan.chosen)
                return under.map { mix($0, still, stop.share) } ?? still
            } ?? CIImage.empty()
        }
        let (blurs, parts) = masks(stops, plan, m, onto: spaces(stops, plan, m, inRoom: inside[0]))
        return frame(last.scene, size: m.size, camera: m.camera, screen: m.screen, cube: m.cube, blurs: blurs, parts: parts, at: 0, room: inside[0] ? m.room : nil, others: m.others, flipped: plan.flipped, chosen: plan.chosen, stops: stops)
    }

    /// Everything where it is on the way. `pictures` without one that shows leaves its place empty.
    static func gliding(_ stops: [Glide.Stop], size: CGSize, _ pictures: [CardSource: CIImage], flipped: Bool, chosen: Bool) -> CIImage {
        let whole = CGRect(origin: .zero, size: size), b = SceneLayout.backdrop, now = Glide.picture(stops) { stop in places(stop, stops, size, flipped: flipped) { pictures[$0]?.extent.size } }
        let k = CGFloat(now.backdrop), ground = CIColor(red: b.0 * k, green: b.1 * k, blue: b.2 * k, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? .black
        var drawn: [CardSource: CIImage] = [:]
        for (source, tile) in now.tiles where tile.seen > 0.001 {
            guard let image = pictures[source], let scene = stops.last(where: { $0.scene.shows(source) })?.scene, tile.place.box.width > 0.5, tile.place.box.height > 0.5 else { continue }
            let p = tile.place, box = CGRect(x: p.box.minX, y: size.height - p.box.maxY, width: p.box.width, height: p.box.height)
            var one = fit(source.isScreen ? cropped(image, scene) : image, p.picture, size: size, round: 0, sharp: source.isScreen, careful: chosen)
            one = p.radius > 0.01 ? rounded(one, box, p.radius) : one.cropped(to: box)
            if tile.seen < 0.999 { one = one.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: tile.seen)]) }
            drawn[source] = one
        }
        var out: CIImage?, had = 0.0
        for (order, share) in now.orders where share > 0.001 {
            let one = order.compactMap { drawn[$0] }.reduce(CIImage(color: ground).cropped(to: whole)) { $1.composited(over: $0) }.cropped(to: whole)
            had += share
            out = out.map { mix($0, one, share / had) } ?? one
        }
        return out ?? CIImage(color: ground).cropped(to: whole)
    }

    private static func mix(_ a: CIImage, _ b: CIImage, _ k: Double) -> CIImage {
        k <= 0 ? a : k >= 1 ? b : a.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: b, kCIInputTimeKey: k]).cropped(to: a.extent)
    }

    /// Where everything is in one of the layouts. One that has just stopped has no picture any more: the others leave from where they were beside it.
    private static func places(_ stop: Glide.Stop, _ stops: [Glide.Stop], _ size: CGSize, flipped: Bool, _ real: (CardSource) -> CGSize?) -> [SceneLayout.Place] {
        return stop.scene.places(in: size, mirrored: flipped ? [.me, .camera2] : []) { real($0) ?? (stops.last?.scene.shows($0) == true ? nil : stop.sizes[$0]) }
    }

    // MARK: Masks

    /// Where everything is on the way: one for each order there is from back to front.
    private static func spaces(_ stops: [Glide.Stop], _ plan: SceneInstruction, _ m: Moment, inRoom: Bool) -> [MaskSpace] {
        guard !plan.blurs.isEmpty else { return [] }
        let look = inRoom ? m.room?.look : nil, camera = m.camera?.extent.size
        // The same sums as the drawing: in a room, on the camera's own picture.
        let flipped = plan.flipped && look == nil, canvas = look == nil ? m.size : camera ?? m.size
        let sizes: [CardSource: CGSize] = m.others.mapValues(\.extent.size).merging([.me: camera ?? m.size, .screen(0): m.screen?.extent.size].compactMapValues { $0 }) { $1 }
        let now = Glide.picture(stops) { stop in places(stop, stops, canvas, flipped: flipped) { sizes[$0] } }
        let kept = look.map { $0.tall ? RoomCanvas.tallCrop(camera: canvas, size: $0.keep) : CGRect(origin: .zero, size: canvas) }
        return now.orders.filter { $0.share > 0.001 }.map { one in
            var space = MaskSpace(size: kept?.size ?? canvas, places: now.places(one.order).map { p in
                var p = p
                if let kept { (p.box, p.picture) = (p.box.offsetBy(dx: -kept.minX, dy: -kept.minY), p.picture.offsetBy(dx: -kept.minX, dy: -kept.minY)) }
                return p
            })
            space.clear = now.clear
            return space
        }
    }

    /// Each mask on what it covers, in `spaces`. What was covered in any of the layouts is covered until everything has arrived, so nothing shows for a moment.
    private static func masks(_ stops: [Glide.Stop], _ plan: SceneInstruction, _ m: Moment, onto spaces: [MaskSpace]) -> ([Blur], [UUID: [MaskPart]]) {
        guard !plan.blurs.isEmpty, let last = stops.last else { return ([], [:]) }
        let now = Timeline.recorded(last.seen, plan.pieces)
        var blurs: [Blur] = [], parts: [UUID: [MaskPart]] = [:]
        for b in plan.blurs {
            var all: [MaskPart] = [], done: [(was: SceneLayout, box: Blur.Box)] = []
            for stop in stops {
                let then = Timeline.recorded(stop.seen, plan.pieces)
                guard b.covers(then) else { continue }
                let before = plan.before[b.id], was = before.map { SceneInstruction.scene($0.edited, at: stop.seen) } ?? stop.scene
                // The pictures of a layout from before still play, so one that moves goes on over them too.
                for t in then != now && b.covers(now) ? [then, now] : [then] {
                    let box = b.box(at: t)
                    if done.contains(where: { $0.was == was && $0.box == box }) { continue }
                    done.append((was, box))
                    // Its size when it showed, also if it stopped since.
                    let screen = m.screen?.extent.size ?? stop.sizes[.screen(0)]
                    let others = before?.sizes.last { $0.at <= stop.seen + 0.0005 }?.sizes ?? m.sizes(stop)
                    for here in spaces {
                        all += b.parts(at: t, was: was, all: before?.take ?? [], into: here) { space($0, size: m.size, camera: m.camera?.extent.size, screen: screen, others: others, room: m.room?.look, flipped: plan.flipped) }
                    }
                }
            }
            guard !all.isEmpty else { continue }
            // Also one that ended as the move began.
            var one = b
            (one.start, one.end) = (-.infinity, .infinity)
            blurs.append(one)
            parts[b.id] = all
        }
        return (blurs, parts)
    }
}

extension EditMedia {
    /// Whether the layouts of the take glide into each other: as changed in the editor, else as recorded. One choice for all of it: the first recording in it that has a screen or layouts decides. So one from before stays as it was, also when something new is recorded into it.
    package func isSmooth(_ t: Timeline) -> Bool { t.smooth ?? ([self] + more.compactMap(\.media)).first { $0.scenes != nil || $0.hasScreen }?.scenes?.smooth ?? false }

    /// How each layout of the edited video is come to. Empty: they cut.
    package func glides(_ t: Timeline, _ pieces: [Timeline.Piece]) -> [Glide.Step] {
        guard isSmooth(t) else { return [] }
        var out: [Glide.Step] = [], total = 0.0, end: (file: URL, at: Double)?, known: [URL: (changes: [SceneFile.Change], kinds: [Glide.Kind])] = [:]
        for piece in pieces {
            let from = piece.fill.flatMap { fills[$0.file] } ?? self
            for (from, r) in (piece.fill?.parts ?? [piece.span]).flatMap({ from.files(in: $0) }) {
                defer { total += r.length; end = from.map { ($0.movie, r.end) } }
                guard let from else { out.append(.init(at: total, scene: SceneLayout(), kind: .cut)); continue }
                let plan = from.layouts(t)
                if known[from.movie] == nil {
                    let all = plan.changes.sorted { $0.at < $1.at }
                    known[from.movie] = (all, Glide.kinds(all))
                }
                let (all, kinds) = known[from.movie]!, near = 0.002
                let beside = cardSizes(t, file: from.movie.lastPathComponent, from: r.start, to: r.end)
                func sizes(_ s: SceneLayout) -> [CardSource: CGSize] {
                    var out = beside
                    out[.screen(0)] = from.screens.indices.contains(s.source ?? 0) ? from.screens[s.source ?? 0]?.size : nil
                    return out
                }
                let first = plan.scene(at: r.start + near), same = end?.file == from.movie, on = end.map { $0.file == from.movie && abs($0.at - r.start) < near } ?? false
                // Only split there: a change right at the split still moves. Where something was cut away, only what was already on its way goes on. Another recording is there at once.
                let kind: Glide.Kind = on ? all.firstIndex { abs($0.at - r.start) < near }.map { kinds[$0] } ?? .same : same && Glide.kinds([out.last?.scene, first].compactMap { $0 }.map { .init(at: 0, scene: $0) }).last == .same ? .same : .cut
                out.append(.init(at: total, scene: first, kind: out.isEmpty ? .cut : kind, sizes: sizes(first)))
                for (c, kind) in zip(all, kinds) where c.at > r.start + near && c.at < r.end { out.append(.init(at: total + c.at - r.start, scene: c.scene, kind: kind, sizes: sizes(c.scene))) }
            }
        }
        return out.contains { $0.kind == .move } ? out : []
    }
}
