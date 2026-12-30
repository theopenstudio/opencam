import AppKit
import Document
import SwiftUI

// You and your guests on the live picture: drag one, make them a little ball, hide them and bring them back.
// All of it is the layout, noted in the take at that moment. Nobody's recording changes, and whoever is hidden is still in the call.

/// The sums for where people are on a picture and what the mouse is on. In points from the top left.
enum PeopleSpots {
    struct Spot: Equatable {
        var source: CardSource
        var box: CGRect
        var radius: CGFloat
        var ball = false
        /// It isn't all of the picture, so it can be dragged.
        var moves = true
        var round: Bool { radius > min(box.width, box.height) * 0.45 }

        func contains(_ p: CGPoint) -> Bool {
            guard box.contains(p) else { return false }
            return !round || box.width != box.height || hypot(p.x - box.midX, p.y - box.midY) <= box.width / 2
        }

        /// Its rim, on a slant, makes it bigger and smaller.
        func resizes(at p: CGPoint) -> Bool {
            let near = min(20, min(box.width, box.height) / 4)
            if round {
                let x = p.x - box.midX, y = p.y - box.midY, r = box.width / 2
                return abs(hypot(x, y) - r) < near * 0.7 && min(abs(x), abs(y)) > r * 0.45
            }
            return min(abs(p.x - box.minX), abs(p.x - box.maxX)) < near && min(abs(p.y - box.minY), abs(p.y - box.maxY)) < near
        }
    }

    static let bar = CGSize(width: 66, height: 34)

    /// Where the two buttons of one go: low in a tile, under a small face, over it where there is no room, and always on the picture.
    static func bar(for s: Spot, in picture: CGRect) -> CGRect {
        let small = s.box.height < 150 || s.box.width < 110, h = bar.height, w = bar.width
        var y = small ? s.box.maxY + 4 : s.box.maxY - h - 10
        if small, y + h > picture.maxY - 2 { y = s.box.minY - h - 4 }
        y = min(max(y, picture.minY + 2), picture.maxY - h - 2)
        return CGRect(x: min(max(s.box.midX - w / 2, picture.minX + 2), picture.maxX - w - 2), y: y, width: w, height: h)
    }

    /// Whose buttons show with the mouse at `p`. Who has them keeps them while it is on its way to them. `spots`: back to front.
    static func hovered(_ p: CGPoint, _ spots: [Spot], now: CardSource?, in picture: CGRect) -> CardSource? {
        if let now, let s = spots.first(where: { $0.source == now }) {
            let bar = bar(for: s, in: picture)
            if bar.insetBy(dx: -6, dy: -6).contains(p) { return now }
            // Between a small face and its buttons.
            let across = bar.union(CGRect(x: bar.minX, y: s.box.midY, width: bar.width, height: 1))
            if across.contains(p) { return now }
        }
        return spots.last { $0.contains(p) }?.source
    }
}

extension SceneModel {
    /// The frame's size, near enough for shares of it.
    var frameNow: CGSize { frame.size(camera: pictureSize?(.me) ?? CGSize(width: 1920, height: 1080)) }
    func sizeNow(_ source: CardSource) -> CGSize? {
        guard sources.contains(source) else { return nil }
        return pictureSize?(source) ?? size(of: source) ?? (source == .camera2 ? secondSize : nil) ?? CGSize(width: 1280, height: 720)
    }

    // MARK: Little balls

    func canBall(_ source: CardSource) -> Bool { !source.isScreen && scene.shows(source) && scene.shownCards.filter(sources.contains).count > 1 }
    func isBall(_ source: CardSource) -> Bool { scene.isBall(source) }

    /// A small circle that can be dragged anywhere, or a face like the others again.
    func ball(_ source: CardSource, _ on: Bool) {
        guard on != isBall(source), !on || canBall(source) else { return }
        let now = scene
        if !on { lastBalls[source] = now.card(source)?.box }
        // Where it floats already it gets small where it is. A tile goes where its ball was last.
        step(now.balling(source, on, at: on && now.arrangement != nil && !now.floatsFaces ? lastBalls[source] : nil, in: frameNow, size: sizeNow))
    }

    // MARK: Hidden

    /// People who are here and not in the picture, in the Studio. Camera 2 is a camera, not a person.
    var hiddenPeople: [CardSource] {
        guard withPeople else { return [] }
        return sources.filter { !$0.isScreen && $0 != .camera2 && !scene.shows($0) }
    }
    /// In the Studio with a guest there. With only your own cameras, Hide is a layout like the others.
    fileprivate var withPeople: Bool { podcast && sources.contains { if case .guest = $0 { true } else { false } } }
    func canHide(_ source: CardSource) -> Bool { withPeople && !source.isScreen && source != .camera2 && scene.shows(source) && scene.shownCards.filter(sources.contains).count > 1 }

    /// Out of the picture. They are still in the call, heard and recorded.
    func hide(_ source: CardSource) {
        guard canHide(source) else { return }
        let was = scene, base = beforeHiding.flatMap { $0.now == was.look ? $0 : nil } ?? (was: was, hidden: [], now: was.look)
        hovered = nil
        step(was.hiding(source, has: sources, frame))
        beforeHiding = (Self.updated(base.was, from: was), base.hidden + [source], scene.look)
    }

    /// Back in the picture, where they were. After another layout was picked they join that one.
    func bringBack(_ source: CardSource) {
        guard sources.contains(source), !scene.shows(source) else { return }
        guard let base = beforeHiding, base.now == scene.look, base.was.shows(source) else { return step(scene.showing(source, has: sources, frame)) }
        let was = Self.updated(base.was, from: scene), rest = base.hidden.filter { $0 != source }
        step(rest.reduce(was) { $0.hiding($1, has: sources, frame) })
        beforeHiding = rest.isEmpty ? nil : (was, rest, scene.look)
    }

    /// `old` with where everybody was put since.
    private static func updated(_ old: SceneLayout, from now: SceneLayout) -> SceneLayout {
        var new = old
        for card in now.cards ?? [] where card.hidden != true && !card.source.isScreen && new.shows(card.source) {
            guard card.ball == true || new.arrangement == now.arrangement else { continue }
            new = new.with(card.source) { ($0.ball, $0.box, $0.crop, $0.level) = (card.ball, card.box, card.crop, card.level) }
        }
        return new
    }
}

/// On the live picture: the buttons of the person under the mouse, and who is hidden.
struct PeopleOnPicture: View {
    @ObservedObject var scene: SceneModel
    @ObservedObject var call: CallModel
    @ObservedObject var full: FullPicture
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let v = scene.picture ?? .zero
        ZStack(alignment: .topLeading) {
            ForEach(scene.spots, id: \.source) { spot in
                let bar = PeopleSpots.bar(for: spot, in: v), on = scene.hovered == spot.source
                buttons(spot).frame(width: bar.width, height: bar.height).position(x: bar.midX, y: bar.midY)
                    // Found by VoiceOver and the keyboard also without the mouse over them.
                    .opacity(on ? 1 : 0.001).allowsHitTesting(on)
            }
            if !scene.hiddenPeople.isEmpty, v.width > 1 {
                HiddenPeople(people: scene.hiddenPeople, name: name) { scene.bringBack($0) }
                    .frame(maxWidth: max(v.width - 24, 40), alignment: .leading)
                    .offset(x: v.minX + 12, y: v.minY + 12)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Alone there is nobody to move, so the tour waits with it.
        .tourStop(.people, when: scene.withPeople)
        .animation(still ? nil : .easeOut(duration: 0.15), value: scene.hovered)
        .animation(still ? nil : Kit.move, value: scene.hiddenPeople)
        .opacity(full.on && !full.shown ? 0 : 1).allowsHitTesting(!full.on || full.shown)
    }

    private func name(_ s: CardSource) -> String { call.personName(s) }

    private func buttons(_ spot: PeopleSpots.Spot) -> some View {
        let who = name(spot.source), you = spot.source == .me
        return HStack(spacing: 6) {
            if scene.canBall(spot.source) {
                PictureButton(icon: spot.ball ? "arrow.up.left.and.arrow.down.right" : "circle.circle", name: spot.ball ? "Make \(you ? "yourself" : who) big again" : "Make \(you ? "yourself" : who) a little ball") { scene.ball(spot.source, !spot.ball) }
                    .howTo("Move, shrink and hide people", spot.ball ? "Big again." : "A little ball, to drag anywhere.")
            }
            if scene.canHide(spot.source) {
                PictureButton(icon: "eye.slash", name: "Hide \(you ? "yourself" : who)") { scene.hide(spot.source) }
                    .howTo("Move, shrink and hide people", "Hide \(you ? "yourself" : who). \(you ? "You are" : "They are") still heard and recorded.")
            }
        }
    }
}

extension CallModel {
    /// A person in the picture, in words.
    func personName(_ source: CardSource) -> String {
        if case let .guest(id) = source { return name(of: id) }
        return source == .me ? "You" : SceneLayout.name(source)
    }
}

/// A round button on the picture itself: white on nearly black, so it reads over anything and tints nothing around it.
struct PictureButton: View {
    let icon: String, name: String
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.black.opacity(over ? 0.9 : 0.72), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.35)))
        }
        .buttonStyle(.plain).focusable(false).onHover { over = $0 }.accessibilityLabel(name)
    }
}

/// Who is hidden, small, and one click to bring them back. In the Studio on the picture, and never in it.
struct HiddenPeople: View {
    let people: [CardSource]
    let name: (CardSource) -> String
    let show: (CardSource) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { ForEach(people, id: \.self) { chip($0, words: true) } }
            HStack(spacing: 6) { ForEach(people, id: \.self) { chip($0, words: false) } }
            VStack(alignment: .leading, spacing: 4) { ForEach(people, id: \.self) { chip($0, words: false) } }
        }
    }

    private func chip(_ one: CardSource, words: Bool) -> some View {
        let who = name(one)
        return Button { show(one) } label: {
            HStack(spacing: 6) {
                Image(systemName: "eye.slash").font(.system(size: 11, weight: .semibold))
                Text(!words ? who : who == "You" ? "You're hidden" : "\(who) hidden").font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.tail)
                Text("Show").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 8).frame(height: 20).background(.white.opacity(0.22), in: Capsule())
            }
            .foregroundStyle(.white)
            .padding(.leading, 10).padding(.trailing, 4).frame(height: 28)
            .background(.black.opacity(0.72), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.3)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false)
        .howTo("Move, shrink and hide people", "\(who == "You" ? "You are" : "\(who) is") hidden, still heard and recorded. Click to show.")
        .accessibilityLabel("\(who) hidden. Show")
    }
}
