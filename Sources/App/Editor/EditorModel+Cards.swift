import AVFoundation
import Document
import Editing
import Render
import SwiftUI

/// Everyone and the screen on the picture: moved, resized, cropped and put in front after recording.
/// What changes is the layout saved with the edit, for the stretch of the Layout row where the playhead is. The recordings stay as they are.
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
        sizes[.me] = media.cameraSize(timeline, file: file, at: local, camera: s.scene.shows(.camera2) ? 1 : cameraAtHead)
        if let screen = s.media.file(of: 0, in: s.scene), screen.range.containsTime(EditMedia.time(local)) {
            sizes[.screen(0)] = s.media.layouts(timeline).filmed(0)?.size(of: screen.size) ?? screen.size
        }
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
        let people = podcast || cards(s.media).contains(.camera2)
            ? media?.cardSizes(timeline, file: s.media.movie.lastPathComponent, from: t - s.offset, to: t - s.offset + 0.01) ?? [:] : [:]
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
        // The one that was picked already, at another moment.
        if new != nil { pickedAt = head.recorded }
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

    /// A focus edit can be reversed independently of unrelated edits in the same recording.
    struct SourceFocus {
        let file: String
        let range: Timeline.Range
        let source: CardSource
        let before: [SceneFile.Change]
        let focused: [SceneFile.Change]
    }

    func sourceName(_ source: CardSource) -> String {
        source == .me && !take.ofScreen ? "Camera" : source == .camera2 && take.ofScreen ? "Camera" : itemName(source)
    }

    func focusableSources(at time: Double) -> [CardSource] {
        guard !original, timeline.pictureOn, !blursInRoom else { return [] }
        let active = focusedPart(at: time)
        let layout = layout(at: time)
        return SceneLayout.ordered(cards(at: time)).filter { source in
            guard let run = itemData.recorded[source]?.first(where: { $0.contains(time) }) else { return false }
            guard let active, let layout else { return true }
            return run.start <= active.range.start + layout.offset && run.end >= active.range.end + layout.offset
        }
    }

    func focusedPart(at time: Double) -> SourceFocus? {
        guard let s = layout(at: time) else { return nil }
        let file = s.media.movie.lastPathComponent, local = time - s.offset
        let plan = s.media.layouts(timeline)
        return sourceFocus.last { saved in
            saved.file == file && saved.range.contains(local) &&
                plan.changes.filter { saved.range.contains($0.at) } == saved.focused
        }
    }

    /// Fill the chosen stretch in the edited video. If the source starts or ends within that stretch, only use the recorded portion.
    func focusSource(_ source: CardSource, at time: Double) {
        guard focusableSources(at: time).contains(source), let s = layout(at: time),
              let run = itemData.recorded[source]?.first(where: { $0.contains(time) }) else { return }
        pause()
        endNudge()
        let active = focusedPart(at: time)
        guard active?.source != source else { return }
        let file = s.media.movie.lastPathComponent, has = cards(s.media), shape = frame
        var plan = s.media.layouts(timeline)
        let stretch = plan.stretch(at: time - s.offset, in: s.length).range
        let range = active?.range ?? Timeline.Range(start: max(stretch.start, run.start - s.offset),
                                                    end: min(stretch.end, run.end - s.offset))
        guard range.length > 0.001 else { return }
        if plan.changes.isEmpty { plan.changes = [.init(at: 0, scene: s.scene)] }
        plan.changes[0].at = 0
        plan.cut(at: range.start, in: s.length)
        plan.cut(at: range.end, in: s.length)
        let before = active?.before ?? plan.changes.filter { range.contains($0.at) }
        let focused = before.map { old -> SceneFile.Change in
            var next = old
            next.scene = old.scene.arranged(.solo, has: has, main: source, shape)
            next.scene.monitorSplit = nil
            next.scene.fill = true
            return next
        }
        guard focused != before else { return }
        plan.changes.removeAll { range.contains($0.at) }
        plan.changes.append(contentsOf: focused)
        plan.changes.sort { $0.at < $1.at }
        sourceFocus.append(.init(file: file, range: range, source: source, before: before, focused: focused))
        selection = nil
        change("Focus \(sourceName(source))") { relayout(&$0, file) { $0.changes = plan.changes } }
        if hasSecondCamera { Task { await loadPictures() } }
    }

    func restoreSources(at time: Double) {
        guard let active = focusedPart(at: time) else { return }
        pause()
        selection = nil
        change("Restore Layout") {
            relayout(&$0, active.file) { file in
                file.changes.removeAll { active.range.contains($0.at) }
                file.changes.append(contentsOf: active.before)
                file.changes.sort { $0.at < $1.at }
            }
        }
        if hasSecondCamera { Task { await loadPictures() } }
    }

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
        // A stretch can have faces of more than one shape, and `body` was made from the one that shows.
        let shape = s.scene.faces ?? .circle
        drag { new in relayout(&new, file) { $0.change(in: $0.stretch(at: t, in: length).range) { body($0.shaped(shape)).shaped($0.faces ?? .circle) } } }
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

    /// Off the picture, for the whole bar of it that is picked, or else the one at the playhead.
    func hideCard(_ source: CardSource) { hideBar(source, at: barTime(of: source)) }

    /// A click on the row of layouts. Each has everything in its own place.
    func pickLayout(_ choice: LayoutChoice) {
        layoutRequest?.cancel()
        guard !choice.on else { return }
        pause()
        selection = nil
        lay(choice, at: head.recorded, all: true)
    }

    // MARK: The rows of the timeline

    /// The row of one person or screen.
    struct ItemRow: Equatable {
        var source: CardSource
        var name: String
        /// A screen. People and screens have their own colors, and screens can take each other's place.
        var screen: Bool
        var stretches: [ItemRows.Stretch]
    }

    struct ItemData {
        /// What the Layout row says at every moment, in the take's time.
        var layout: [SceneFile.Shown] = []
        var recorded: [CardSource: [Timeline.Range]] = [:]
        var stretches: [CardSource: [ItemRows.Stretch]] = [:]
        /// Empty with fewer than two items.
        var rows: [ItemRow] = []
    }

    var itemRows: [ItemRow] { original ? [] : itemData.rows }

    /// Where the layouts and the recordings of each item are, over every file of the take.
    func makeItemData() -> ItemData {
        var data = ItemData()
        guard let media, hasLayouts else { return data }
        let shared = take.ofScreen
        var offset = 0.0, breaks: [Double] = []
        for part in media.files(in: .init(start: 0, end: length)) {
            let long = part.range.length
            defer { offset += long }
            guard let m = part.media, cards(m).count > 1 else {
                data.layout.append(.init(range: .init(start: offset, end: offset + long), scene: SceneLayout()))
                if part.media != nil { data.recorded[.me, default: []].append(.init(start: offset, end: offset + long)) }
                continue
            }
            let file = m.layouts(timeline), name = m.movie.lastPathComponent
            // Where a person split the View row, the rows break too.
            breaks += file.changes.filter { $0.starts == true && $0.at < long }.map { offset + $0.at }
            var t = 0.0
            while t < long - 0.001 {
                let stretch = file.stretch(at: t, in: long), end = min(max(stretch.range.end, t + 0.001), long)
                data.layout.append(.init(range: .init(start: offset + t, end: offset + end), scene: stretch.scene))
                t = end
            }
            /// From `a` to `b` of this recording. Files stop a moment apart: a gap that short at an end still counts as recorded.
            func add(_ source: CardSource, _ a: Double, _ b: Double) {
                let a = a < EditMedia.held ? 0 : a, b = b > long - EditMedia.held ? long : b
                if b > a { data.recorded[source, default: []].append(.init(start: offset + a, end: offset + b)) }
                else if data.recorded[source] == nil { data.recorded[source] = [] }
            }
            func add(_ source: CardSource, _ pictures: [Timeline.Picture]?, _ files: [String: EditMedia]) {
                for p in pictures ?? [] {
                    guard let other = files[p.file] else { add(source, 0, 0); continue }
                    add(source, max(p.start ?? 0, -p.offset), min(p.end ?? long, long, other.ownLength - p.offset))
                }
            }
            for source in cards(m) {
                switch source {
                case .me: add(.me, 0, long)
                case .camera2: add(source, timeline.angles?[name], media.fills)
                case let .guest(id): add(source, timeline.guest(id)?.pictures?[name], media.guests)
                case let .screen(n):
                    // Each stretch of a layout can play another of its files.
                    var ranges: [Timeline.Range] = []
                    let changes = file.changes.map(\.at).filter { $0 > 0 && $0 < long }.sorted()
                    for (a, b) in zip([0] + changes, changes + [long]) {
                        guard let one = m.file(of: n, in: file.scene(at: a)) else { continue }
                        let from = max(a, one.range.start.seconds), to = min(b, one.range.end.seconds + (one.range.end.seconds > long - EditMedia.held ? EditMedia.held : 0))
                        guard to > from else { continue }
                        if let last = ranges.last, from <= last.end + 0.001 { ranges[ranges.count - 1].end = to } else { ranges.append(.init(start: from, end: to)) }
                    }
                    if ranges.isEmpty { add(source, 0, 0) }
                    for r in ranges { add(source, r.start, r.end) }
                }
            }
        }
        data.stretches = ItemRows.rows(data.layout, recorded: data.recorded, breaks: breaks)

        var order: [CardSource] = shared ? [.camera2] : [.me]
        order += (timeline.guests ?? []).map { .guest($0.id) }
        order += shared ? [.me] : [.camera2]
        order += data.recorded.keys.compactMap { if case let .screen(n) = $0 { n } else { nil } }.sorted().map { .screen($0) }
        let items = order.filter { data.recorded[$0] != nil }
        guard items.count > 1 else { return data }
        let screens = items.filter { isScreenItem($0) }.count
        data.rows = items.map { source in
            let name: String = switch source {
            case let .guest(id): timeline.guest(id)?.name ?? SceneLayout.name(source)
            case let .screen(n): names[source] ?? (screens > 1 ? "Screen \(n + 1)" : "Screen")
            default: Self.cardName(source, ofScreen: shared)
            }
            return .init(source: source, name: name, screen: isScreenItem(source), stretches: data.stretches[source] ?? [])
        }
        return data
    }

    /// In a screen recording the main picture is a screen.
    private func isScreenItem(_ source: CardSource) -> Bool { source.isScreen || take.ofScreen && source == .me }

    private var screenItems: Set<CardSource> { Set(itemData.rows.filter(\.screen).map(\.source)) }

    func itemName(_ source: CardSource) -> String { itemData.rows.first { $0.source == source }?.name ?? Self.cardName(source, ofScreen: take.ofScreen) }

    /// The bar that is outlined: the selected item's, where it was picked.
    var pickedBar: (source: CardSource, range: Timeline.Range)? {
        guard !original, case let .card(source)? = selection, let range = ItemRows.bar(source, at: pickedAt, itemData.stretches) else { return nil }
        return (source, range)
    }

    /// The moment whose bar Hide is about: where it was picked, if it is the picked one.
    private func barTime(of source: CardSource) -> Double { pickedBar?.source == source ? pickedAt : head.recorded }

    /// A click on a bar. The playhead is moved there by the one who asks.
    func pickBar(_ source: CardSource, at t: Double) {
        pickCard(source)
        pickedAt = t
    }

    /// false: it is all there is in that bar, or it doesn't show there.
    func canHideBar(_ source: CardSource, at t: Double) -> Bool {
        let data = itemData
        guard let bar = ItemRows.bar(source, at: t, data.stretches) else { return false }
        return ItemRows.canHide(source, in: bar, layout: data.layout, recorded: data.recorded)
    }

    /// The same for Hide, as `hideCard` would do it.
    func canHideCard(_ source: CardSource) -> Bool { canHideBar(source, at: barTime(of: source)) }

    /// Hides it for exactly the bar at `t`, over every layout of it, as one undo step. Where nothing else is in the video, it stays.
    func hideBar(_ source: CardSource, at t: Double) {
        let data = itemData
        guard let bar = ItemRows.bar(source, at: t, data.stretches), ItemRows.canHide(source, in: bar, layout: data.layout, recorded: data.recorded) else { return }
        let shape = frame, name = "Hide \(itemName(source))"
        selection = nil
        relayout(name, during: bar) { scene, r, has in
            ItemRows.hides(source, scene, during: r, recorded: data.recorded) ? scene.hiding(source, has: has, shape) : scene
        }
    }

    /// What a click on the empty stretch at `t` would do. nil: nothing.
    func offer(_ source: CardSource, at t: Double) -> ItemRows.Offer? {
        let data = itemData
        return original ? nil : ItemRows.offer(source, at: t, layout: data.layout, recorded: data.recorded, screens: screenItems)
    }

    func offerName(_ source: CardSource, _ move: ItemRows.Move) -> String {
        switch move {
        case .switchTo: "Switch to \(itemName(source))"
        case .show: "Show \(itemName(source))"
        case .add: "Add \(itemName(source))"
        }
    }

    /// Does what `offer` says, as one undo step, and picks the new bar.
    func takeOffer(_ source: CardSource, at t: Double) {
        guard let offer = offer(source, at: t) else { return }
        let shape = frame, shared = take.ofScreen
        selection = nil
        relayout(offerName(source, offer.move), during: offer.range) { scene, _, has in
            if offer.move == .switchTo { return scene.arrangement != nil ? scene.turned(to: source) : scene.arranged(.round, has: has, main: source, shape) }
            // Your face over a screen recording starts in the corner, as the first of its layouts does.
            if shared, source == .camera2, scene.shownCards == [.me], let corner = LayoutChoices.ofScreen(scene, shape).first(where: { $0.title == "Me in the corner" }) { return corner.scene }
            var new = scene.showing(source, has: has, shape)
            if case let .guest(id) = source, id.hasPrefix(Guest.screenPrefix) {
                // Leave existing faces where the host placed them. Start with the entire share visible.
                for other in scene.shownCards where scene.card(other)?.box != nil {
                    new = new.with(other) { $0.box = scene.card(other)?.box }
                }
                new = new.with(source) { $0.whole = true }
            }
            // The screen is never cut to fit.
            if shared, let i = new.cards?.firstIndex(where: { $0.source == .me }) { new.cards![i].whole = true }
            return new
        }
        pickBar(source, at: t)
    }

    /// What would show the other screens too, for the bar of a screen at `t`. nil: there's nothing to add, or more than one shows.
    func allScreens(with source: CardSource, at t: Double) -> (title: String, range: Timeline.Range, others: [CardSource])? {
        let data = itemData, screens = data.rows.filter(\.screen).map(\.source)
        guard screens.count > 1, screens.contains(source), ItemRows.bar(source, at: t, data.stretches) != nil, let part = data.layout.first(where: { $0.range.contains(t) }),
              part.scene.arrangement != .monitors, part.scene.arrangement != .staggered, screens.filter(part.scene.shows).count == 1 else { return nil }
        var range = part.range, others: [CardSource] = []
        for other in screens where other != source {
            guard let run = data.recorded[other]?.first(where: { $0.contains(t) }) else { continue }
            range = .init(start: max(range.start, run.start), end: min(range.end, run.end))
            others.append(other)
        }
        guard !others.isEmpty else { return nil }
        return (screens.count == 2 ? "Show both screens" : "Show all screens", range, others)
    }

    /// The same for the picked bar.
    var showAllScreens: (title: String, range: Timeline.Range, others: [CardSource])? { pickedBar.flatMap { allScreens(with: $0.source, at: pickedAt) } }

    func showOtherScreens() {
        guard let all = showAllScreens else { return }
        let shape = frame
        relayout(all.title.capitalized, during: all.range) { scene, _, has in all.others.reduce(scene) { $0.showing($1, has: has, shape) } }
    }

    /// Every layout that plays during `r`, in the take's time, becomes what `body` makes of it, as one undo step. The layouts are cut at its ends, so nothing outside it changes.
    /// `body` also gets when the layout plays in `r`, and what there is to lay out in that file.
    private func relayout(_ name: String, during r: Timeline.Range, _ body: (SceneLayout, Timeline.Range, [CardSource]) -> SceneLayout) {
        let files = laid
        change(name) { new in
            for s in files {
                let a = max(r.start - s.offset, 0), b = min(r.end - s.offset, s.length), has = cards(s.media, new)
                guard b - a > 0.001 else { continue }
                relayout(&new, s.media.movie.lastPathComponent) { file in
                    file.cut(at: a, in: s.length)
                    file.cut(at: b, in: s.length)
                    file.change(during: .init(start: a, end: b), in: s.length) { scene, part in
                        body(scene, .init(start: part.start + s.offset, end: part.end + s.offset), has)
                    }
                }
            }
        }
        if hasSecondCamera { Task { await loadPictures() } }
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

    var canSplitScreen: Bool { canSplitScreen(at: head.recorded) }
    func canSplitScreen(at t: Double) -> Bool { layout(at: t).map { $0.media.layouts(timeline).canSplit(at: t - $0.offset, in: $0.length) } ?? false }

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
            let at = max(0, t + other.shift)
            guard let read = try? await maker.image(at: EditMedia.time(at)) else { return nil }
            return media.covered(read.image, file: other.media.movie, at: [at, read.actualTime.seconds])
        }
        guard source.isScreen else {
            return source != .me ? nil : await media.cameraFrame(timeline, file: s.media.movie.lastPathComponent, at: t, camera: s.scene.shows(.camera2) ? 1 : cameraAtHead, maxWidth: 1280)
        }
        guard let n = source.screenNumber, let screen = s.media.file(of: n, in: s.scene) else { return nil }
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: screen.url))
        maker.maximumSize = CGSize(width: 1600, height: 1600)
        maker.requestedTimeToleranceBefore = EditMedia.time(0.5)
        maker.requestedTimeToleranceAfter = EditMedia.time(0.5)
        guard let read = try? await maker.image(at: EditMedia.time(t)), var image = media.covered(read.image, file: screen.url, at: [t, read.actualTime.seconds]) else { return nil }
        if let look = s.media.layouts(timeline).filmed(n) { image = FilmedPicture.image(image, look) }
        return image.cropping(to: s.scene.visible(CGSize(width: image.width, height: image.height), of: source)) ?? image
    }
}
