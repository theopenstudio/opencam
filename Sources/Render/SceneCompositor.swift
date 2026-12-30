import AVFoundation
import CoreImage
import Document

/// One stretch of the edited video that plays one recording's file, whose frames were stretched to the file's size from some moment on.
struct ShapeRun {
    /// In the edited video's time.
    var at: Double, end: Double
    /// Where `at` is in the file.
    var fileStart: Double
    var fixes: [Timeline.ShapeFix]

    /// The true shape of the frame shown at `t`, if it was stretched.
    func ratio(at t: Double) -> Double? {
        guard t >= at - ShapeRun.slack, t < end - ShapeRun.slack else { return nil }
        let fileTime = fileStart + t - at
        return fixes.last { $0.ratio != nil && $0.covers(fileTime) }?.ratio
    }

    static let slack = 0.0005
}

/// A card's picture that plays on a track of its own: camera 2, or a guest.
struct CardTrack {
    let source: CardSource
    let track: CMPersistentTrackID
    /// How it is turned, and its color, from when. In time order.
    let turns: [(at: Double, transform: CGAffineTransform)]
    let cubes: [(at: Double, cube: Data?)]
    /// A monitor's: when it has a picture. nil: whenever its track gives one.
    var has: [CMTimeRange]? = nil
    /// A desk or a board that a camera filmed: how it is looked at, from when.
    var films: [(at: Double, look: FilmedScreen?)] = []
}

/// The layouts a mask was drawn over.
package struct MasksBefore {
    var edited: [SceneFile.Change] = [], take: [SceneFile.Change] = []
    /// How big the other cards' pictures are, from when.
    var sizes: [(at: Double, sizes: [CardSource: CGSize])] = []
}

/// What to draw when, for one edited video.
package final class SceneInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    package let timeRange: CMTimeRange
    package let enablePostProcessing = false
    package let containsTweening = true
    package let requiredSourceTrackIDs: [NSValue]?
    package let passthroughTrackID: CMPersistentTrackID
    let camera: CMPersistentTrackID, screen: CMPersistentTrackID?
    /// With several monitors, when the first one has a picture. nil: whenever its track gives one.
    let screenHas: [CMTimeRange]?
    /// How the camera is turned, from when. In time order.
    let turns: [(at: Double, transform: CGAffineTransform)]
    let scenes: [SceneFile.Change]
    let blurs: [Blur]
    /// For each mask that follows what it covers: the layouts it was drawn over, in the edited video's time and in the take's.
    let before: [UUID: MasksBefore]
    let pieces: [Timeline.Piece]
    /// The camera's color cube from when, in the edited video's time. nil: as it is. Made once, here.
    let cubes: [(at: Double, cube: Data?)]
    /// Where the camera's frames were stretched. Empty: nowhere.
    let shapes: [ShapeRun]
    /// The room the camera sits in. nil: none.
    let room: RoomLook?
    /// Where camera 2 is the camera drawn, in the edited video's time. There the picture is as without a room.
    let second: [(at: Double, end: Double)]
    /// Where the picture is hidden, in the edited video's time: black, with the layers still over it. Empty: nowhere.
    let dark: [Timeline.Range]
    /// Drawn over the finished picture, in this order.
    let layers: [LayerDraw]
    /// The pictures of cards beside the camera and the screen.
    let cards: [CardTrack]
    /// The cameras' pictures are the other way around.
    let flipped: Bool
    /// The video's size was picked, not the camera's: a room's inner picture is made as big as it shows, and what gets much smaller is made smaller with care.
    let chosen: Bool
    /// How each layout is come to, in a take with smooth moves. Empty: they cut.
    package let glides: [Glide.Step]
    /// The last picture of each one that leaves in a move, on a track of its own.
    let stills: [CardSource: CMPersistentTrackID]
    /// The pictures behind the tiles, by file name, as large as the frame. One that couldn't be read isn't here: the plain color shows.
    let grounds: [String: CIImage]
    /// The covers over keys and passwords, on each track that has any.
    let covers: [CMPersistentTrackID: [CoverRun]]

    /// `scenes` in time order, in the edited video's time.
    init(_ range: CMTimeRange, camera: CMPersistentTrackID, screen: CMPersistentTrackID?, screenHas: [CMTimeRange]? = nil, turns: [(at: Double, transform: CGAffineTransform)], scenes: [SceneFile.Change],
         blurs: [Blur] = [], before: [UUID: MasksBefore] = [:], pieces: [Timeline.Piece] = [], colors: [(at: Double, grade: Grade?)] = [], shapes: [ShapeRun] = [], room: RoomLook? = nil,
         second: [(at: Double, end: Double)] = [], passthrough: CMPersistentTrackID? = nil, layers: [LayerDraw] = [], cards: [CardTrack] = [], flipped: Bool = false, chosen: Bool = false, glides: [Glide.Step] = [], stills: [CardSource: CMPersistentTrackID] = [:], grounds: [String: CIImage] = [:],
         covers: [CMPersistentTrackID: [CoverRun]] = [:], dark: [Timeline.Range] = []) {
        self.covers = covers
        self.dark = dark
        self.grounds = grounds
        self.cards = cards
        self.stills = stills
        self.glides = glides
        self.flipped = flipped
        self.chosen = chosen
        self.layers = layers
        self.shapes = shapes
        self.room = room
        self.second = second
        passthroughTrackID = passthrough ?? kCMPersistentTrackID_Invalid
        cubes = colors.map { ($0.at, $0.grade.flatMap { GradeTools.cube($0) }) }
        self.blurs = blurs
        self.before = before
        self.pieces = pieces
        timeRange = range
        self.camera = camera
        self.screen = screen
        self.screenHas = screenHas
        self.turns = turns
        self.scenes = scenes
        requiredSourceTrackIDs = passthrough == nil ? ([camera, screen].compactMap { $0 } + cards.map(\.track) + stills.values.sorted() + Set(layers.compactMap { if case let .track(id, _) = $0.source { id } else { nil } }).sorted()).map { NSNumber(value: $0) } : nil
    }

    /// The true shape of the camera's frame at `t` of the edited video, if the file stretched it.
    func shapeRatio(at t: Double) -> Double? { shapes.lazy.compactMap { $0.ratio(at: t) }.first }

    /// Camera 2 is drawn at `t` of the edited video.
    func secondCamera(at t: Double) -> Bool { second.contains { t >= $0.at - ShapeRun.slack && t < $0.end - ShapeRun.slack } }

    /// An export holds the last frame of a track that ended, so what was unplugged is told by the times.
    static func has(_ all: [CMTimeRange]?, at t: Double) -> Bool { all?.contains { t >= $0.start.seconds - 0.002 && t < $0.end.seconds - 0.0005 } ?? true }

    func turn(at t: Double) -> CGAffineTransform { turns.last { $0.at <= t + 0.0005 }?.transform ?? turns.first?.transform ?? .identity }

    func cube(at t: Double) -> Data? { cubes.last { $0.at <= t + 0.0005 }?.cube }

    func scene(at t: Double) -> SceneLayout { Self.scene(scenes, at: t) }

    static func scene(_ scenes: [SceneFile.Change], at t: Double) -> SceneLayout {
        var low = 0, high = scenes.count  // the first one after t
        while low < high {
            let mid = (low + high) / 2
            if scenes[mid].at <= t + 0.0005 { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? scenes[low - 1].scene : SceneLayout()
    }
}

/// Draws the camera and the screen into one frame.
package final class SceneCompositor: NSObject, AVVideoCompositing {
    private static let pixels: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    package let sourcePixelBufferAttributes: [String: Any]? = pixels
    package let requiredPixelBufferAttributesForRenderContext: [String: Any] = pixels
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let queue = DispatchQueue(label: "recorder.scene")
    /// The room and desk with the last grade drawn in, made once and kept while the room and grade stay the same. Only touched on `queue`.
    private var graded: (source: CIImage, cube: Data, room: CIImage, desk: CIImage?)?

    package func renderContextChanged(_ new: AVVideoCompositionRenderContext) {}

    package func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async { [self] in
            guard let plan = request.videoCompositionInstruction as? SceneInstruction, let out = request.renderContext.newPixelBuffer() else {
                return request.finish(with: CocoaError(.featureUnsupported))
            }
            let size = request.renderContext.size
            let now = request.compositionTime.seconds, scene = plan.scene(at: now)
            // Covered here, on the file's own picture, so nothing that is done with it after can show what is under.
            let image = { (id: CMPersistentTrackID?) -> CIImage? in
                guard let id, let frame = request.sourceFrame(byTrackID: id) else { return nil }
                let picture = CIImage(cvPixelBuffer: frame)
                guard let runs = plan.covers[id] else { return picture }
                return KeyCovers.draw(runs.flatMap { $0.boxes(at: now) }, on: picture)
            }
            let stops = Glide.stops(plan.glides, at: now)
            /// When one that is on its way out left. nil: it shows now, or it isn't there at all.
            func left(_ source: CardSource) -> Double? { scene.shows(source) ? nil : stops.dropLast().last { $0.scene.shows(source) }?.seen }
            let went = left(.me), when = went ?? now
            var camera = image(went == nil ? plan.camera : plan.stills[.me]).map { Self.upright($0, plan.turn(at: when)) }
            if let ratio = plan.shapeRatio(at: when), let c = camera { camera = Self.unstretched(c, to: ratio) }
            let cube = plan.cube(at: now)
            // Background, and camera 2, are drawn as without a room, at the frame's size.
            let room = plan.room.flatMap { look in !scene.takesRoom(tall: size.height > size.width) || plan.secondCamera(at: now) ? nil : gradedRoom(look, cube) }
            var others: [CardSource: CIImage] = [:]
            for card in plan.cards where scene.arrangement != nil && scene.shows(card.source) || left(card.source) != nil {
                let went = left(card.source), now = went ?? now
                if went == nil, !SceneInstruction.has(card.has, at: now) { continue }
                guard let frame = image(went == nil ? card.track : plan.stills[card.source]) else { continue }
                var up = Self.upright(frame, card.turns.last { $0.at <= now + 0.0005 }?.transform ?? card.turns.first?.transform ?? .identity)
                if let look = (card.films.last { $0.at <= now + 0.0005 } ?? card.films.first)?.look { up = FilmedPicture.draw(up, look) }
                others[card.source] = card.cubes.last { $0.at <= now + 0.0005 }?.cube.map { GradeTools.apply(cube: $0, to: up) } ?? up
            }
            let screen = image(left(.screen(0)) != nil ? plan.stills[.screen(0)] : SceneInstruction.has(plan.screenHas, at: now) ? plan.screen : nil), recorded = plan.blurs.isEmpty ? 0 : Timeline.recorded(now, plan.pieces)
            var parts: [UUID: [MaskPart]] = [:]
            for b in plan.blurs where b.covers(recorded) {
                guard let before = plan.before[b.id] else { continue }
                let sizes = before.sizes.last { $0.at <= now + 0.0005 }?.sizes ?? [:]
                parts[b.id] = b.parts(at: recorded, was: SceneInstruction.scene(before.edited, at: now), now: scene, all: before.take) {
                    Self.space($0, size: size, camera: camera?.extent.size, screen: screen?.extent.size, others: sizes, room: plan.secondCamera(at: now) ? nil : plan.room, flipped: plan.flipped)
                }
            }
            var picture = stops.count > 1
                ? Self.moving(stops, plan, .init(size: size, camera: camera, screen: screen, others: others, cube: cube, now: now, room: plan.secondCamera(at: now) ? nil : plan.room.map { gradedRoom($0, cube) }))
                : Self.frame(scene, size: size, camera: camera, screen: screen, cube: cube, blurs: plan.blurs, parts: parts, at: recorded, room: room, others: others, flipped: plan.flipped, chosen: plan.chosen, grounds: plan.grounds)
            if plan.dark.contains(where: { now >= $0.start - 0.0005 && now < $0.end - 0.0005 }) { picture = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size)) }
            if !plan.layers.isEmpty { picture = LayerDraw.draw(plan.layers, on: picture, size: size, at: now) { request.sourceFrame(byTrackID: $0) } }
            context.render(picture, to: out, bounds: CGRect(origin: .zero, size: size), colorSpace: Self.space(of: request.sourceFrame(byTrackID: plan.camera)))
            request.finish(withComposedVideoFrame: out)
        }
    }

    /// The room and desk with `cube` drawn in by `gradedRoom(_:cube:)`, rendered once per room and grade.
    private func gradedRoom(_ look: RoomLook, _ cube: Data?) -> GradedRoom {
        guard let cube else { return Self.gradedRoom(look, cube: nil) }
        if let g = graded, g.source === look.image, Self.same(g.cube, cube) { return (look, g.room, g.desk) }
        let made = Self.gradedRoom(look, cube: cube)
        func kept(_ image: CIImage) -> CIImage {
            context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: GradeTools.space).map { CIImage(cgImage: $0) } ?? image
        }
        let room = kept(made.room), desk = made.desk.map(kept)
        graded = (look.image, cube, room, desk)
        return (look, room, desk)
    }

    /// The same cube: the same bytes in memory, or else equal bytes.
    private static func same(_ a: Data, _ b: Data) -> Bool {
        let shared = a.withUnsafeBytes { x in b.withUnsafeBytes { y in x.count == y.count && x.baseAddress == y.baseAddress } }
        return shared || a == b
    }

    /// The color the camera's frames are in, so writing them back moves nothing. Frames without a tag are read as sRGB.
    private static func space(of frame: CVPixelBuffer?) -> CGColorSpace {
        if let frame, let tags = CVBufferCopyAttachments(frame, .shouldPropagate), let space = CVImageBufferCreateColorSpaceFromAttachments(tags)?.takeRetainedValue() { return space }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }

    /// The track's rotation, which counts from the top left. Core Image counts from the bottom left.
    static func upright(_ image: CIImage, _ t: CGAffineTransform) -> CIImage {
        guard !t.isIdentity else { return image }
        let flip = CGAffineTransform(scaleX: 1, y: -1)
        let turned = image.transformed(by: flip.concatenating(t).concatenating(flip))
        return turned.transformed(by: CGAffineTransform(translationX: -turned.extent.minX, y: -turned.extent.minY))
    }

    /// A frame that was stretched to the file's size, back to the shape it had. Whatever frames it next fills the frame with it, as with any camera of that shape.
    static func unstretched(_ image: CIImage, to ratio: Double) -> CIImage {
        let w = image.extent.width, h = image.extent.height
        let size = unstretched(image.extent.size, to: ratio)
        guard size != image.extent.size else { return image }
        let scaled = image.transformed(by: CGAffineTransform(scaleX: size.width / w, y: size.height / h))
        return scaled.transformed(by: CGAffineTransform(translationX: -scaled.extent.minX, y: -scaled.extent.minY))
    }

    /// The size `unstretched(_:to:)` gives a frame of `size`.
    package static func unstretched(_ size: CGSize, to ratio: Double) -> CGSize {
        let w = size.width, h = size.height
        guard w > 0, h > 0, ratio > 0, abs(w / h - ratio) > 0.001 else { return size }
        return ratio > w / h ? CGSize(width: w, height: max(1, (w / ratio).rounded())) : CGSize(width: max(1, (h * ratio).rounded()), height: h)
    }

    /// A room with the take's grade already drawn into its pictures.
    typealias GradedRoom = (look: RoomLook, room: CIImage, desk: CIImage?)

    /// `stops`: the layouts it is on its way between. Empty: `scene`, as it is.
    /// One finished frame, from the upright camera. The camera is graded by `cube`, then the layout and the blurs are drawn.
    /// With `room` (not in Background), that is done at the camera's own size, as the take looks without a room: the inner picture.
    /// The inner picture, blurs and screen box included, then sits in the room's camera box, so a blur stays over what it hid. Without a camera frame the room shows alone.
    static func frame(_ scene: SceneLayout, size: CGSize, camera: CIImage?, screen: CIImage?, cube: Data?, blurs: [Blur], parts: [UUID: [MaskPart]] = [:], at recorded: Double, room: GradedRoom?,
                      others: [CardSource: CIImage] = [:], flipped: Bool = false, chosen: Bool = false, stops: [Glide.Stop] = [], grounds: [String: CIImage] = [:]) -> CIImage {
        func draw(_ size: CGSize, _ camera: CIImage?, others: [CardSource: CIImage] = [:], flipped: Bool = false, grounds: [String: CIImage] = [:]) -> CIImage {
            stops.isEmpty ? Self.draw(scene, size: size, camera: camera, screen: screen, others: others, flipped: flipped, chosen: chosen, grounds: grounds)
                : gliding(stops, size: size, others.merging([.me: camera, .screen(0): screen].compactMapValues { $0 }) { $1 }, flipped: flipped, chosen: chosen, grounds: grounds)
        }
        let camera = camera.map { c in cube.map { GradeTools.apply(cube: $0, to: c) } ?? c }
        let masks = blurs.map { (blur: $0, parts: parts[$0.id]) }
        if let room, scene.takesRoom(tall: size.height > size.width) {
            let inner = camera.map { c in
                var picture = draw(chosen ? innerSize(c.extent.size, room.look, size) : c.extent.size, c)
                // A vertical expansion takes the middle of the picture, cut in from its sides; its blurs are fractions of that part.
                if room.look.tall { picture = cut(picture, to: RoomCanvas.tallCrop(camera: picture.extent.size, size: room.look.keep)) }
                return blurs.isEmpty ? picture : Blur.draw(masks, at: recorded, on: picture, size: picture.extent.size)
            }
            // No camera picture: the room with the whole box filled, so the frame it was made around never shows.
            let alone = inner == nil ? room.look.empty.map { e in cube.map { GradeTools.apply(cube: $0, to: e) } ?? e } : nil
            return Self.room(alone ?? room.room, desk: room.desk, place: room.look.place, size: size, camera: inner, matte: room.look.matte)
        }
        var picture = draw(size, camera, others: others, flipped: flipped, grounds: grounds)
        if !blurs.isEmpty { picture = Blur.draw(masks, at: recorded, on: picture, size: size) }
        return picture
    }

    /// The size a room's inner picture has to be so its pixels are the frame's own, for a camera of `camera`.
    private static func innerSize(_ camera: CGSize, _ look: RoomLook, _ size: CGSize) -> CGSize {
        let kept = look.shape(of: camera)
        guard kept.width > 0, kept.height > 0 else { return camera }
        let k = roomTarget(camera: kept, place: look.place, size: size).width / kept.width
        return CGSize(width: max(2, (camera.width * k).rounded()), height: max(2, (camera.height * k).rounded()))
    }

    /// The picture masks are fractions of in a layout, and where everything is on it: the same sums as `frame`.
    package static func space(_ scene: SceneLayout, size: CGSize, camera: CGSize?, screen: CGSize?, others: [CardSource: CGSize] = [:], room: RoomLook?, flipped: Bool) -> MaskSpace {
        // Without a camera picture just now, what was where is still known.
        let camera = camera ?? size, sizes: [CardSource: CGSize] = others.merging([.me: camera, .screen(0): screen].compactMapValues { $0 }) { $1 }
        guard let room, scene.takesRoom(tall: size.height > size.width) else {
            return .init(size: size, places: scene.places(in: size, mirrored: flipped ? [.me, .camera2] : []) { sizes[$0] })
        }
        let kept = room.tall ? RoomCanvas.tallCrop(camera: camera, size: room.keep) : CGRect(origin: .zero, size: camera)
        return .init(size: kept.size, places: scene.places(in: camera) { sizes[$0] }.map { p in
            var p = p
            p.box = p.box.offsetBy(dx: -kept.minX, dy: -kept.minY)
            p.picture = p.picture.offsetBy(dx: -kept.minX, dy: -kept.minY)
            return p
        })
    }

    /// `image` cut to `r`, a rect from its top left, and moved so its corner is at 0, 0.
    static func cut(_ image: CIImage, to r: CGRect) -> CIImage {
        let from = CGRect(x: r.minX, y: image.extent.height - r.maxY, width: r.width, height: r.height)
        return image.cropped(to: from).transformed(by: CGAffineTransform(translationX: -from.minX, y: -from.minY))
    }

    static func draw(_ scene: SceneLayout, size: CGSize, camera: CIImage?, screen: CIImage?, others: [CardSource: CIImage] = [:], flipped: Bool = false, chosen: Bool = false, grounds: [String: CIImage] = [:]) -> CIImage {
        let whole = CGRect(origin: .zero, size: size), ground = scene.behind.flatMap { grounds[$0] }
        if scene.arrangement != nil || scene.isPlaced { return arranged(scene, size: size, others.merging([.me: camera, .screen(0): screen].compactMapValues { $0 }) { $1 }, flipped: flipped, chosen: chosen, ground: ground) }
        var out = ground ?? CIImage(color: .black).cropped(to: whole)
        guard let camera else { return out }
        let place = scene.place(in: size, camera: camera.extent.size, screen: screen?.extent.size)
        if let screen, let r = place.screen {
            let over = scene.mode == .overlay
            func clipped(_ image: CIImage, to panel: CGRect?) -> CIImage {
                guard let panel else { return image }
                return image.cropped(to: CGRect(x: panel.minX, y: size.height - panel.maxY, width: panel.width, height: panel.height))
            }
            let cam = clipped(fit(camera, place.camera, size: size, round: over ? 0 : place.radius, careful: chosen), to: place.cameraClip)
            let scr = clipped(fit(cropped(screen, scene), r, size: size, round: over ? place.radius : 0, sharp: true), to: place.screenClip)
            out = (over ? scr : cam).composited(over: (over ? cam : scr).composited(over: out))
        } else {
            out = fit(camera, place.camera, size: size, round: 0, careful: chosen).composited(over: out)
        }
        return out.cropped(to: whole)
    }

    /// The cards of an arrangement, or of a layout changed by hand, each in its place. A card without a picture now isn't there, and the rest share the frame.
    private static func arranged(_ scene: SceneLayout, size: CGSize, _ pictures: [CardSource: CIImage], flipped: Bool, chosen: Bool, ground: CIImage?) -> CIImage {
        let whole = CGRect(origin: .zero, size: size)
        var out = ground ?? plainGround(pictures.isEmpty ? nil : scene, whole)
        for p in scene.places(in: size, mirrored: flipped ? [.me, .camera2] : [], size: { pictures[$0]?.extent.size }) {
            guard let image = pictures[p.source] else { continue }
            let screen = p.source.isScreen
            // Only the first screen can be a shared window, smaller than its file.
            var one = fit(p.source == .screen(0) ? cropped(image, scene) : image, p.picture, size: size, round: 0, sharp: screen, careful: chosen)
            let box = CGRect(x: p.box.minX, y: size.height - p.box.maxY, width: p.box.width, height: p.box.height)
            if p.radius > 0 {
                one = rounded(one, box, p.radius)
            } else if scene.arrangement != nil || !p.box.insetBy(dx: -0.01, dy: -0.01).contains(p.picture) {
                one = one.cropped(to: box)
            }  // All of it shows in one of the three modes: its edges stay as soft as they always were.
            out = one.composited(over: out)
        }
        return out.cropped(to: whole)
    }

    /// The color behind the tiles of a layout without a picture there. The three modes have black, also when something in them was moved.
    static func plainGround(_ scene: SceneLayout?, _ whole: CGRect) -> CIImage {
        let b = SceneLayout.backdrop
        return CIImage(color: scene?.arrangement == nil ? .black : CIColor(red: b.0, green: b.1, blue: b.2, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? .black).cropped(to: whole)
    }

    static func rounded(_ image: CIImage, _ box: CGRect, _ radius: CGFloat) -> CIImage {
        let mask = CIFilter(name: "CIRoundedRectangleGenerator", parameters: ["inputExtent": CIVector(cgRect: box), "inputRadius": radius, "inputColor": CIColor.white])!.outputImage!
        return image.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: mask])
    }

    /// The part of the screen the layout keeps.
    static func cropped(_ image: CIImage, _ scene: SceneLayout) -> CIImage {
        guard scene.crop != nil else { return image }
        // Whole pixels, so no black leaks in at the edges.
        let part = scene.visible(image.extent.size), x = part.minX.rounded(.up), y = part.minY.rounded(.up)
        let keep = CGRect(x: x, y: y, width: max(1, part.maxX.rounded(.down) - x), height: max(1, part.maxY.rounded(.down) - y))
        let r = CGRect(x: keep.minX, y: image.extent.height - keep.maxY, width: keep.width, height: keep.height)
        return image.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
    }

    /// `image` stretched into `r`, a rect from the top left of a frame of `size`. `careful`: less than half as big, it would otherwise skip pixels.
    static func fit(_ image: CIImage, _ r: CGRect, size: CGSize, round: CGFloat, sharp: Bool = false, careful: Bool = false) -> CIImage {
        let target = CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height)
        let kx = r.width / image.extent.width, ky = r.height / image.extent.height
        var one: CIImage
        if sharp && ky < 0.999 || careful && ky < 0.499 {
            // Keeps small text readable.
            one = image.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: ky, kCIInputAspectRatioKey: kx / ky])
                .cropped(to: CGRect(origin: .zero, size: r.size)).transformed(by: CGAffineTransform(translationX: target.minX, y: target.minY))
        } else {
            one = image.transformed(by: CGAffineTransform(scaleX: kx, y: ky).concatenating(CGAffineTransform(translationX: target.minX, y: target.minY)))
        }
        if round > 0 { one = rounded(one, target, round) }
        return one
    }

    /// The room, the take's picture in the camera box and the desk layer over both. `cube` (the take's grade) goes on the room and the desk; `camera` is the inner picture, already graded and blurred, as `frame` makes it. nil: as they are.
    package static func drawRoom(_ look: RoomLook, size: CGSize, camera: CIImage, cube: Data?) -> CIImage {
        let g = gradedRoom(look, cube: cube)
        return room(g.room, desk: g.desk, place: look.place, size: size, camera: camera, matte: look.matte)
    }

    /// The room and desk with `cube` drawn in. Playing keeps a rendered copy of this; drawing a single frame uses it as it is.
    static func gradedRoom(_ look: RoomLook, cube: Data?) -> GradedRoom {
        func graded(_ image: CIImage) -> CIImage { cube.map { GradeTools.apply(cube: $0, to: image) } ?? image }
        return (look, graded(look.image), look.desk.map(graded))
    }

    /// The feather on the camera's left, right and top edges: 16 pixels at 1440 tall, scaled with the frame.
    static func feather(_ size: CGSize) -> CGFloat { 16 * size.height / 1440 }

    /// Where a camera picture of `camera` size sits in a frame of `size`: kept to its shape, fitted into `place` (fractions from the top left), centered, in whole pixels.
    /// y up, in pixels. The one place this is worked out, for the picture and for where blurs live in the editor.
    package static func roomTarget(camera: CGSize, place: CGRect, size: CGSize) -> CGRect {
        let box = CGRect(x: place.minX * size.width, y: (1 - place.maxY) * size.height, width: place.width * size.width, height: place.height * size.height)
        guard camera.width > 0, camera.height > 0 else { return box }
        let k = min(box.width / camera.width, box.height / camera.height)
        let w = (camera.width * k).rounded(), h = (camera.height * k).rounded()
        return CGRect(x: (box.midX - w / 2).rounded(), y: (box.midY - h / 2).rounded(), width: w, height: h)
    }

    /// `roomTarget` as fractions of the frame from the top left: the part of the frame the take's own picture fills.
    package static func roomArea(camera: CGSize, place: CGRect, size: CGSize) -> CGRect {
        let t = roomTarget(camera: camera, place: place, size: size)
        return CGRect(x: t.minX / size.width, y: 1 - t.maxY / size.height, width: t.width / size.width, height: t.height / size.height)
    }

    /// `room` and `desk` (canvas-sized) scaled to the frame, and `camera` kept to its shape and centered in `place` (fractions from the top left) between them.
    /// The camera's left, right and top edges fade into the room. Its bottom edge is a hard line: the room's desk was pulled up to start right under it (`RoomCanvas.layers`),
    /// so the camera's bottom row meets the desk's top row and arms the camera cut off go behind the desk. The desk layer is never drawn over the camera's picture,
    /// so a hand or the mic crossing the bottom is never cut. No camera: the desk is drawn over the room, as the room's own picture.
    /// With `matte` (the room's own, canvas-sized), the camera shows where it is white instead: the fade then starts a little inside an edge wherever the model painted over the frame there.
    static func room(_ room: CIImage, desk: CIImage?, place: CGRect, size: CGSize, camera: CIImage?, matte: CIImage? = nil) -> CIImage {
        let whole = CGRect(origin: .zero, size: size)
        func toFrame(_ image: CIImage) -> CIImage {
            image.transformed(by: CGAffineTransform(scaleX: size.width / room.extent.width, y: size.height / room.extent.height))
        }
        guard let camera else { return (desk.map { toFrame($0).composited(over: toFrame(room)) } ?? toFrame(room)).cropped(to: whole) }
        let c = camera.extent, target = roomTarget(camera: c.size, place: place, size: size), w = target.width, h = target.height
        let fitted = camera.clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -c.minX, y: -c.minY).concatenating(CGAffineTransform(scaleX: w / c.width, y: h / c.height))
                .concatenating(CGAffineTransform(translationX: target.minX, y: target.minY)))
            .cropped(to: target)
        if let matte {
            return fitted.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: toFrame(room), kCIInputMaskImageKey: toFrame(matte).cropped(to: target)]).cropped(to: whole)
        }
        let f = feather(size)
        // Clear to white over `f`, from each faded edge inward: left, right and top. None at the bottom.
        // A side that is the frame's own edge (a vertical expansion's camera spans the width) has nothing beyond it to fade into.
        var ramps: [(CGPoint, CGPoint)] = []
        if target.minX > 0.5 { ramps.append((CGPoint(x: target.minX, y: 0), CGPoint(x: target.minX + f, y: 0))) }
        if target.maxX < size.width - 0.5 { ramps.append((CGPoint(x: target.maxX, y: 0), CGPoint(x: target.maxX - f, y: 0))) }
        ramps.append((CGPoint(x: 0, y: target.maxY), CGPoint(x: 0, y: target.maxY - f)))
        let mask = ramps.reduce(CIImage(color: .white).cropped(to: target)) { mask, ramp in
            CIFilter(name: "CILinearGradient", parameters: [
                "inputPoint0": CIVector(cgPoint: ramp.0), "inputPoint1": CIVector(cgPoint: ramp.1),
                "inputColor0": CIColor.black, "inputColor1": CIColor.white,
            ])!.outputImage!.cropped(to: target).applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: mask])
        }
        return fitted.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: toFrame(room), kCIInputMaskImageKey: mask]).cropped(to: whole)
    }
}
