import AVFoundation
import Document
import Editing
import Render
import SwiftUI

/// Everyone and the screen on the picture: moved, resized, cropped and put in front after recording.
/// What changes is the layout saved with the edit, for the stretch of the Screen row where the playhead is. The recordings stay as they are.
extension EditorModel {
    /// What the picture is made of where the playhead is.
    struct CardStage: Equatable {
        var scene: SceneLayout
        /// The frame the cards are placed in, in pixels.
        var frame: CGSize
        /// Where that frame is on the shown picture, as fractions from the top left. Not all of it with a frame expansion around the camera.
        var area: CGRect
        var sizes: [CardSource: CGSize]
        var mirrored: Set<CardSource>
        /// Shown, but not to be moved.
        var fixed: Set<CardSource>

        var places: [SceneLayout.Place] { scene.places(in: frame, mirrored: mirrored) { sizes[$0] } }
    }

    /// nil: only the camera was recorded there, or what plays there isn't this recording.
    var cardStage: CardStage? {
        guard let media, !original, timeline.pictureOn, frameSize.width > 0, !inOtherPart else { return nil }
        let t = head.recorded
        guard let s = layout(at: t) else { return nil }
        let file = s.media.movie.lastPathComponent, local = t - s.offset
        var sizes: [CardSource: CGSize] = [:]
        sizes[.me] = media.cameraSize(timeline, file: file, at: local, camera: cameraAtHead)
        if let screen = s.media.file(of: 0, in: s.scene), screen.range.containsTime(EditMedia.time(local)) { sizes[.screen(0)] = screen.size }
        sizes.merge(otherSizes(at: t)) { $1 }
        var frame = frameSize, area = CGRect(x: 0, y: 0, width: 1, height: 1), fixed: Set<CardSource> = []
        if blursInRoom, let look = media.room(timeline), let camera = sizes[.me] {
            // The take's own picture sits in the expansion's camera box, cut in from its sides in a vertical one.
            let seen = look.tall ? RoomCanvas.tallCrop(camera: camera, size: look.keep) : CGRect(origin: .zero, size: camera), box = blurArea
            frame = camera
            area = CGRect(x: box.minX - seen.minX / seen.width * box.width, y: box.minY - seen.minY / seen.height * box.height,
                          width: camera.width / seen.width * box.width, height: camera.height / seen.height * box.height)
            fixed = [.me]
        }
        return CardStage(scene: s.scene, frame: frame, area: area, sizes: sizes, mirrored: timeline.flipped == true ? [.me, .camera2] : [], fixed: fixed)
    }

    /// How big the pictures of camera 2, the guests and the other monitors are at `t`, of those there are.
    func otherSizes(at t: Double) -> [CardSource: CGSize] {
        guard let s = layout(at: t) else { return [:] }
        let people = podcast ? media?.cardSizes(timeline, file: s.media.movie.lastPathComponent, from: t - s.offset, to: t - s.offset + 0.01) ?? [:] : [:]
        return people.merging(monitorSizes(s.media, s.scene, at: t - s.offset)) { $1 }
    }

    /// The file with the picture of camera 2 or a guest at a time of a recording, and how far ahead of the recording it is.
    private func otherFile(_ source: CardSource, in file: String, at local: Double) -> (media: EditMedia, shift: Double)? {
        func at(_ all: [Timeline.Picture]?) -> Timeline.Picture? { (all ?? []).last { local >= ($0.start ?? 0) && local < ($0.end ?? .infinity) } }
        switch source {
        case .camera2: return at(timeline.angles?[file]).flatMap { p in media?.fills[p.file].map { ($0, p.offset) } }
        case let .guest(id): return at(timeline.guest(id)?.pictures?[file]).flatMap { p in media?.guests[p.file].map { ($0, p.offset) } }
        case .me, .screen: return nil
        }
    }

    /// The one selected, if it shows where the playhead is.
    var pickedCard: CardSource? {
        guard case let .card(source)? = selection, !playing, moveEnd == nil, let stage = cardStage, stage.places.contains(where: { $0.source == source }), !stage.fixed.contains(source) else { return nil }
        return source
    }

    func pickCard(_ source: CardSource?) {
        pause()
        let new = source.map { Selection.card($0) }
        if selection != new { cropping = false; selection = new }
    }

    /// In a screen recording the main picture is the screen, and camera 2 is you.
    static func cardName(_ source: CardSource, ofScreen: Bool) -> String { ofScreen && source == .me ? "Screen" : ofScreen && source == .camera2 ? "Me" : SceneLayout.name(source) }

    /// The stretch a change goes to, in the take's time.
    var cardStretch: Timeline.Range? {
        guard let s = layout(at: head.recorded) else { return nil }
        let r = s.media.layouts(timeline).stretch(at: head.recorded - s.offset, in: s.length).range
        return .init(start: r.start + s.offset, end: r.end + s.offset)
    }

    // MARK: Changing it

    /// Changes the stretch where the playhead is. `done` nil: while the mouse moves. Otherwise the drag is over, and is one undo step by that name.
    /// Every change starts from how it was before the drag, so the end of one gives no `body`: what is there stays.
    func changeCards(done: String?, _ body: ((SceneLayout) -> SceneLayout)?) {
        endNudge()
        if let body { dragCards(body) }
        if let done { endDrag(done) }
    }

    private func dragCards(_ body: (SceneLayout) -> SceneLayout) {
        guard let s = layout(at: head.recorded) else { return }
        let t = head.recorded - s.offset, file = s.media.movie.lastPathComponent, length = s.length
        drag { new in relayout(&new, file) { $0.change(in: $0.stretch(at: t, in: length).range, body) } }
        showLayers()
    }

    /// An arrow key on the selected card, in points of a picture 1000 high. Presses right after each other are one undo step. false: no card is selected.
    func nudge(_ x: Double, _ y: Double) -> Bool {
        guard let source = pickedCard, let stage = cardStage else { return false }
        var by = nudging?.by ?? .zero
        by = CGSize(width: by.width + x, height: by.height + y)
        nudging?.end.cancel()
        let before = nudging == nil ? timeline : nil
        if before == nil { drag { _ in } }  // Back to before the first press, and then all of them at once.
        guard let start = cardStage?.places.first(where: { $0.source == source }) else { return true }
        let k = min(stage.frame.width, stage.frame.height) / 1000, frame = stage.frame, name: String, crop = cropping
        if crop {
            let c = CardSpot.cropped(start, by: CGSize(width: by.width * k, height: by.height * k), mirrored: stage.mirrored.contains(source))
            name = "Crop \(Self.cardName(source, ofScreen: take.ofScreen))"
            dragCards { $0.with(source) { $0.crop = c } }
        } else {
            let box = CardSpot.box(CardSpot.move(start.box, by: CGSize(width: by.width * k, height: by.height * k), in: frame, near: 0).rect, in: frame)
            name = "Move \(Self.cardName(source, ofScreen: take.ofScreen))"
            dragCards { $0.with(source) { $0.box = box } }
        }
        nudging = (name, by, Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { self?.endNudge() }
        })
        return true
    }

    func endNudge() {
        guard let n = nudging else { return }
        nudging = nil
        n.end.cancel()
        endDrag(n.name)
    }

    func hideCard(_ source: CardSource) {
        guard let s = layout(at: head.recorded), s.scene.shows(source), s.scene.shownCards.count > 1 else { return }
        selection = nil
        lay(s.scene.hiding(source, has: cards(s.media), frame), at: head.recorded)
    }

    /// A click on the row of layouts. Each has everything in its own place.
    func pickLayout(_ choice: LayoutChoice) {
        guard !choice.on else { return }
        selection = nil
        lay(choice, at: head.recorded, all: true)
    }

    // MARK: From one layout to the next

    /// One choice for the whole take.
    var smooth: Bool { media?.isSmooth(timeline) ?? false }
    func setSmooth(_ on: Bool) { if on != smooth { change("Layout Changes") { $0.smooth = on } } }

    /// When what is on its way at the playhead has arrived, in the edited video's time. nil: nothing moves there.
    var moveEnd: Double? {
        guard let media, !original, smooth else { return nil }
        return Glide.end(glides(media), at: place).flatMap { $0 < pieces.reduce(0) { $0 + $1.length } ? $0 : nil }
    }

    /// Asked for all the time while a card is selected, so they are only made again when the layouts or the cuts changed.
    private func glides(_ media: EditMedia) -> [Glide.Step] {
        if let made = glidesMade, made.movie == media.movie, made.parts == media.more.count, made.pieces == pieces, made.scenes == timeline.scenes { return made.steps }
        let steps = media.glides(timeline, pieces)
        glidesMade = .init(movie: media.movie, parts: media.more.count, pieces: pieces, scenes: timeline.scenes, steps: steps)
        return steps
    }
    struct GlidesMade { var movie: URL, parts: Int, pieces: [Timeline.Piece], scenes: [String: [SceneFile.Change]]?, steps: [Glide.Step] }

    /// Something is about to be placed by hand. That is for where everything stays, not for a moment on the way there.
    func waitForMove() { if !playing, let end = moveEnd { go(to: end) } }

    // MARK: The stretch

    var canSplitScreen: Bool { layout(at: head.recorded).map { $0.media.layouts(timeline).canSplit(at: head.recorded - $0.offset, in: $0.length) } ?? false }

    /// What is after the playhead can then be laid out on its own.
    func splitScreen() {
        guard canSplitScreen, let s = layout(at: head.recorded) else { return }
        let t = head.recorded - s.offset
        change("Split Screen") { relayout(&$0, s.media.movie.lastPathComponent) { $0.split(at: t, in: s.length) } }
    }

    func canJoinScreen(at t: Double) -> Bool { layout(at: t).map { $0.media.layouts(timeline).isSplit(at: t - $0.offset, in: $0.length) } ?? false }
    func joinScreen(at t: Double) {
        guard let s = layout(at: t) else { return }
        change("Join Screen") { relayout(&$0, s.media.movie.lastPathComponent) { $0.join(at: t - s.offset, in: s.length) } }
    }

    /// Every stretch of the take is laid out as it is here.
    func layoutForAll() {
        guard let now = layout(at: head.recorded)?.scene else { return }
        change("Layout for the Whole Take") { new in
            for file in laidFiles { relayout(&new, file) { f in
                if f.changes.isEmpty { f.changes = [.init(at: 0, scene: SceneLayout())] }
                for i in f.changes.indices { f.changes[i].scene = f.changes[i].scene.laidOut(as: now); f.changes[i].starts = nil }
            } }
        }
    }

    // MARK: Looking at all of it

    /// The whole picture of a card where the playhead is, for cropping. As recorded, mirrored if the take is.
    func cardPicture(_ source: CardSource) async -> CGImage? {
        guard let media, let s = layout(at: head.recorded) else { return nil }
        let t = head.recorded - s.offset
        if let other = otherFile(source, in: s.media.movie.lastPathComponent, at: t) {
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: other.media.movie))
            maker.appliesPreferredTrackTransform = true
            maker.maximumSize = CGSize(width: 1280, height: 1280)
            return try? await maker.image(at: EditMedia.time(max(0, t + other.shift))).image
        }
        guard source.isScreen else { return source != .me ? nil : await media.cameraFrame(timeline, file: s.media.movie.lastPathComponent, at: t, camera: cameraAtHead, maxWidth: 1280) }
        guard let n = source.screenNumber, let screen = s.media.file(of: n, in: s.scene) else { return nil }
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: screen.url))
        maker.maximumSize = CGSize(width: 1600, height: 1600)
        maker.requestedTimeToleranceBefore = EditMedia.time(0.5)
        maker.requestedTimeToleranceAfter = EditMedia.time(0.5)
        guard let image = try? await maker.image(at: EditMedia.time(t)).image else { return nil }
        return image.cropping(to: s.scene.visible(CGSize(width: image.width, height: image.height), of: source)) ?? image
    }
}
