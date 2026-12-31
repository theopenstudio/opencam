import CoreGraphics
import Foundation

/// What a card shows. Saved as words: `me`, `camera2`, `screen:0`, `guest:<id>`.
package enum CardSource: Hashable, Codable {
    /// The first camera.
    case me
    case camera2
    /// A shared screen, from 0. Which of its files plays is in the layout's `source`.
    case screen(Int)
    /// Someone else in the take, by the id in the take's list of guests.
    case guest(String)

    package var isScreen: Bool { if case .screen = self { true } else { false } }

    package var word: String {
        switch self {
        case .me: "me"
        case .camera2: "camera2"
        case let .screen(n): "screen:\(n)"
        case let .guest(id): "guest:\(id)"
        }
    }

    package init?(word: String) {
        let parts = word.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count) {
        case ("me", 1): self = .me
        case ("camera2", 1): self = .camera2
        case ("screen", 2): guard let n = Int(parts[1]), n >= 0 else { return nil }; self = .screen(n)
        case ("guest", 2): self = .guest(parts[1])
        default: return nil
        }
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer(), word = try c.decode(String.self)
        guard let one = CardSource(word: word) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown card \(word)") }
        self = one
    }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(word)
    }
}

/// One source in an arrangement.
package struct Card: Codable, Equatable {
    package var source: CardSource
    /// It's in the take, and doesn't show here.
    package var hidden: Bool?
    /// Where the face is in its own picture, as fractions from the top left. What is cut off a picture never goes through it. nil: not known, so it's cut from the middle.
    package var face: CGRect?
    /// Where a person put it: its center and width, as fractions of the frame from the top left. It keeps the shape the layout gives it. nil: the layout's own place. New in 1.99.23, like the two after it.
    package var box: SceneLayout.Box?
    /// The part of its picture a person chose to show in its box. nil: the layout's own part.
    package var crop: Crop?
    /// In front of the ones with a lower number. nil: 0. The same number: the layout's own order.
    package var level: Int?
    /// A circle, where it's one of the small ones in `speaker`: the face over a screen recording. nil: the shape of its picture. New in 1.107.
    package var circle: Bool?

    /// All of it shows, like a shared screen, though it's a camera's card: the main picture of a screen recording. New in 1.107.
    package var whole: Bool?
    /// A person as a little ball: a small circle on top of the layout, which is made as if they weren't in it. nil: a tile, or a face, like the others. New in 1.139.
    package var ball: Bool?

    /// What is in the middle of the box, as fractions of the card's picture as filmed, from the top left, and how much closer it is than just filling the box.
    package struct Crop: Codable, Equatable {
        package var x: Double, y: Double, zoom: Double

        package init(x: Double = 0.5, y: Double = 0.5, zoom: Double = 1) {
            self.x = x
            self.y = y
            self.zoom = zoom
        }

        package static let zooms = 1.0...8.0
    }

    package init(_ source: CardSource, hidden: Bool = false, face: CGRect? = nil) {
        self.source = source
        self.hidden = hidden ? true : nil
        self.face = face
    }
}

/// How the cards share the picture.
package enum Arrangement: String, Codable, CaseIterable, Hashable {
    /// One card fills the picture.
    case solo
    /// Beside each other, the same size.
    case side
    /// On top of each other, the same size.
    case stack
    /// The first card is big, the others are small in the corner.
    case speaker
    /// The screen in the middle, the people in a row above it.
    case stage
    /// The screen big on one side, the people in a column beside it. In a vertical frame, the people are in a row under it.
    case beside
    /// Beside each other from edge to edge, the screen on two thirds. New in 1.99.19, like the two after it.
    case wider
    /// The screen fills the picture, the people are in small circles in a bottom corner.
    case round
    /// The screen a little smaller, the people upright over its edge.
    case edge
    /// Several monitors, the same size, the people in circles over the main one. New in 1.119, like the one after it.
    case monitors
    /// The main monitor big, the others smaller over its corner, the people in circles over the main one.
    case staggered

    package var label: String {
        switch self {
        case .solo: "Full screen"
        case .side: "Side by side"
        case .stack: "Stacked"
        case .speaker: "Speaker"
        case .stage: "Screen stage"
        case .beside: "Screen beside"
        case .wider: "Side by side, screen wider"
        case .round: "Round in the corner"
        case .edge: "On the edge"
        case .monitors: "Monitors side by side"
        case .staggered: "Monitors staggered"
        }
    }
}

/// Which end of the layout the shared screen is at.
package enum ScreenSide: String, Codable, CaseIterable, Hashable {
    /// Left, or on top.
    case first
    /// Right, or at the bottom.
    case last
}

extension SceneLayout {
    /// Where one card is. Counted from the top left of the frame.
    package struct Place: Equatable {
        package var source: CardSource
        /// What shows.
        package var box: CGRect
        /// Where the card's whole picture is (a screen's: the part with something in it). Bigger than the box where it's cut off.
        package var picture: CGRect
        package var radius: CGFloat

        package init(source: CardSource, box: CGRect, picture: CGRect, radius: CGFloat) {
            self.source = source
            self.box = box
            self.picture = picture
            self.radius = radius
        }
    }

    /// Behind cards that don't fill the picture: red, green and blue.
    package static let backdrop = (0.09, 0.09, 0.1)

    /// Only the first camera, filling the picture.
    package var isJustMe: Bool { arrangement == nil && mode == .camera }
    /// A room goes around the first camera. With a screen behind it, with the two on top of each other in a vertical frame (`tall`), with cards, or with the camera moved by hand, there is none.
    package func takesRoom(tall: Bool) -> Bool { arrangement == nil && card(.me)?.isPlaced != true && mode != .background && !(tall && stack != nil && mode != .camera) }

    /// What makes two layouts the same kind: moving or cropping one doesn't change it.
    package struct Look: Hashable {
        package var arrangement: Arrangement?
        package var mode: Mode
        package var cards: [CardSource]
        package var balls: Set<CardSource> = []
    }
    package var look: Look { .init(arrangement: arrangement, mode: arrangement == nil ? mode : .camera, cards: arrangement == nil ? [] : shownCards, balls: Set(balls)) }

    /// The cards that aren't hidden, in order.
    package var shownCards: [CardSource] {
        guard arrangement == nil else { return (cards ?? []).filter { $0.hidden != true }.map(\.source) }
        return mode == .camera ? [.me] : [.me, .screen(0)]
    }

    package func shows(_ source: CardSource) -> Bool { shownCards.contains(source) }

    /// In plain words, for the editor's row and the pictures of layouts. `tall`: the frame is, where the two can be on top of each other.
    /// `names`: what a screen is called that isn't a screen but a desk or a board. See `SceneFile.names`.
    package func label(tall: Bool = false, names: [CardSource: String] = [:]) -> String {
        guard let main = mainScreen, let name = names[main], arrangement != nil else { return ownLabel(tall: tall) }
        if arrangement == .solo { return "Only \(name.lowercased())" }
        if arrangement == .stack, shownCards.count == 2, shows(.me) { return "\(name) above me" }
        if arrangement == .round, shownCards.count == 2, shows(.me) { return "Me over \(name.lowercased())" }
        return ownLabel(tall: tall).replacingOccurrences(of: "Screen", with: name).replacingOccurrences(of: "screen", with: name.lowercased())
    }

    private func ownLabel(tall: Bool) -> String {
        let shown = shownCards, justUs = shown.count == 2 && shown.contains(.me) && shown.contains(where: \.isScreen)
        switch arrangement {
        case .solo?: return "Only \(Self.name(shown.first ?? .me).lowercased())"
        case .beside? where justUs: return "Screen beside me"
        case .round? where justUs: return "Round me in the corner"
        case .edge? where justUs: return "Me on the edge"
        case let one?: return one.label
        case nil: break
        }
        let stacked = tall && stack != nil
        switch mode {
        case .camera: return "Just me"
        case .overlay: return stacked ? "Screen above me" : "Screen over me"
        case .background: return stacked ? "Me above screen" : "Me over screen"
        }
    }

    package static func name(_ source: CardSource, _ names: [CardSource: String] = [:]) -> String {
        if let name = names[source] { return name }
        return switch source {
        case .me: "Me"
        case .camera2: "Camera 2"
        case let .screen(n): n == 0 ? "Screen" : "Screen \(n + 1)"
        case .guest: "Guest"
        }
    }

    // MARK: Changing it

    /// One of the three ways from before cards. What the cards knew is let go.
    package func inMode(_ mode: Mode, _ shape: FrameShape) -> SceneLayout {
        var new = self
        new.arrangement = nil
        new.monitorSplit = nil
        new.cards = nil
        new.screenSide = nil
        new.gaps = nil
        new.faces = nil
        new.mode = mode
        new.box = Self.box(for: mode, shape)
        if mode != .camera, shape == .tall, stack == nil { new.stack = .init() }
        if mode != .background { new.fill = nil }
        return new
    }

    /// `arrangement` with what is in the take (`has`, which always has `me`). `main`: the card it is about, so the one that fills the picture, is big, or is beside you.
    package func arranged(_ arrangement: Arrangement, has: [CardSource], main: CardSource? = nil, _ shape: FrameShape) -> SceneLayout {
        let order = Self.ordered(has)
        guard order.count > 1 else { return inMode(.camera, shape) }
        let main = main.flatMap { order.contains($0) ? $0 : nil }
        // Only two layouts show more than one screen. The others show the main one.
        let shared = main?.isScreen == true ? main : mainScreen.flatMap { order.contains($0) ? $0 : nil } ?? order.first(where: \.isScreen)
        let one = order.filter { !$0.isScreen || $0 == shared }
        var on: [CardSource]
        switch arrangement {
        case .solo: on = [main ?? .me]
        case .side, .stack: on = [.me, main.flatMap { $0 == .me ? nil : $0 } ?? Self.partner(one)]
        case .speaker: on = [main ?? .me]; on += one.filter { $0 != on[0] }
        case .stage, .beside, .wider, .round, .edge: on = one
        case .monitors, .staggered: on = one + order.filter { $0.isScreen && $0 != shared }
        }
        if on == [.me] { return inMode(.camera, shape) }
        return with(arrangement, on, off: order.filter { !on.contains($0) }, shape)
    }

    /// Without one of its cards. The last one always stays.
    package func hiding(_ source: CardSource, has: [CardSource], _ shape: FrameShape) -> SceneLayout {
        let on = shownCards.filter { has.contains($0) }, left = on.filter { $0 != source }
        guard left.count < on.count else { return self }
        if left.isEmpty { return source == .me ? self : inMode(.camera, shape) }
        if left == [.me] { return inMode(.camera, shape) }
        // One monitor that is left fills the picture, with you in the corner.
        let several = arrangement == .monitors || arrangement == .staggered, next = several && left.filter(\.isScreen).count == 1 ? Arrangement.round : arrangement ?? .side
        return with(left.count == 1 ? .solo : next, left, off: Self.ordered(has).filter { !left.contains($0) }, shape, keeping: true)
    }

    /// With a card that was hidden, or wasn't there.
    package func showing(_ source: CardSource, has: [CardSource], _ shape: FrameShape) -> SceneLayout {
        let on = shownCards.filter { has.contains($0) }
        guard has.contains(source), !on.contains(source) else { return self }
        let all = on + [source]
        var next = arrangement == nil || arrangement == .solo ? (shape == .tall ? .stack : .side) : arrangement!
        if source.isScreen, on.contains(where: \.isScreen), next != .monitors, next != .staggered { next = .monitors }
        // Two people and a screen in equal shares would leave the screen too small to read.
        if next == .side || next == .stack, all.contains(where: \.isScreen), all.filter({ !$0.isScreen }).count > 1 { next = .beside }
        return with(next, next == .speaker ? all : Self.ordered(all), off: Self.ordered(has).filter { !all.contains($0) }, shape, keeping: true)
    }

    /// Where the shared screen is, in a layout where it can be at either end. nil: it can't. `tall`: the frame is.
    package func screenPlace(tall: Bool) -> (side: ScreenSide, upright: Bool)? {
        guard let arrangement, shownCards.count > 1, shownCards.contains(where: \.isScreen) else { return nil }
        switch arrangement {
        case .solo, .speaker, .monitors, .staggered: return nil
        case .side: return (screenSide ?? .last, false)
        case .stack, .stage: return (screenSide ?? .last, true)
        case .beside, .wider, .edge: return (screenSide ?? .first, tall)
        case .round: return (screenSide ?? .first, false)
        }
    }

    /// The same layout with the screen at its other end. nil: it has no ends. `tall`: the frame is.
    package func swapped(tall: Bool) -> SceneLayout? {
        guard let at = screenPlace(tall: tall) else { return nil }
        var new = self
        new.screenSide = at.side == .first ? .last : .first
        return new
    }

    /// Two or more tiles share the frame in rows, so there can be space between them. The other layouts have their own, and one alone has none.
    package var canGap: Bool {
        let tiles = self.tiles
        guard let arrangement, tiles.count > 1 else { return false }
        switch arrangement {
        case .side, .stack, .wider: return true
        case .solo, .speaker, .monitors, .staggered: return false
        // Without a screen, or without people, these are a row.
        case .stage, .beside, .round, .edge: return !tiles.contains(where: \.isScreen) || tiles.allSatisfy(\.isScreen)
        }
    }

    /// Where the face is in a card's picture.
    package func knowing(_ face: CGRect?, in source: CardSource) -> SceneLayout {
        guard let i = cards?.firstIndex(where: { $0.source == source }) else { return self }
        var new = self
        new.cards![i].face = face
        return new
    }

    /// `keeping`: one comes or goes and the others stay as they were. A little ball stays one where it is, and so does a face that floats over a screen in the same layout.
    private func with(_ arrangement: Arrangement, _ on: [CardSource], off: [CardSource], _ shape: FrameShape, keeping: Bool = false) -> SceneLayout {
        var new = self
        new.arrangement = arrangement
        if arrangement != .monitors { new.monitorSplit = nil }
        new.stack = nil
        // On, unless somebody turned it off.
        new.gaps = gaps ?? true
        let faces = Dictionary((cards ?? []).compactMap { c in c.face.map { (c.source, $0) } }) { $1 }
        let round = Set((cards ?? []).filter { $0.circle == true }.map(\.source))
        new.cards = on.map { Card($0, face: faces[$0]) } + off.map { Card($0, hidden: true, face: faces[$0]) }
        let whole = Set((cards ?? []).filter { $0.whole == true }.map(\.source))
        for i in new.cards!.indices {
            if round.contains(new.cards![i].source) { new.cards![i].circle = true }
            if whole.contains(new.cards![i].source) { new.cards![i].whole = true }
            guard keeping, let was = card(new.cards![i].source), !was.source.isScreen, was.ball == true || floats && arrangement == self.arrangement else { continue }
            (new.cards![i].ball, new.cards![i].box, new.cards![i].crop, new.cards![i].level) = (was.ball, was.box, was.crop, was.level)
        }
        // What a version from before cards shows.
        new.mode = on.contains(where: \.isScreen) ? .background : .camera
        new.box = Self.box(for: new.mode, shape)
        return new
    }

    /// Me, guests, camera 2, then screens.
    package static func ordered(_ sources: [CardSource]) -> [CardSource] {
        func rank(_ s: CardSource) -> Int { switch s { case .me: 0; case .guest: 1; case .camera2: 2; case .screen: 3 } }
        return sources.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// Who goes beside you: a guest, else the screen, else camera 2.
    private static func partner(_ has: [CardSource]) -> CardSource {
        has.first { if case .guest = $0 { true } else { false } } ?? has.first(where: \.isScreen) ?? has.first { $0 != .me } ?? .me
    }

    /// Somewhere in the frame no tile covers what is behind them. Corners don't count. `size`: as for `places`.
    package func showsBehind(in frame: CGSize, size: (CardSource) -> CGSize?) -> Bool {
        let whole = CGRect(origin: .zero, size: frame), boxes = places(in: frame, size: size).map { $0.box.intersection(whole) }.filter { !$0.isNull }
        func lines(_ all: [CGFloat], to end: CGFloat) -> [CGFloat] { ([0, end] + all).sorted() }
        let xs = lines(boxes.flatMap { [$0.minX, $0.maxX] }, to: frame.width), ys = lines(boxes.flatMap { [$0.minY, $0.maxY] }, to: frame.height), least = min(frame.width, frame.height) * 0.002
        for (a, b) in zip(xs, xs.dropFirst()) where b - a > least {
            for (c, d) in zip(ys, ys.dropFirst()) where d - c > least && !boxes.contains(where: { $0.contains(CGPoint(x: (a + b) / 2, y: (c + d) / 2)) }) { return true }
        }
        return false
    }

    // MARK: Where they go

    /// Where each card is, back to front. `size`: how big a source's picture is, nil when there is none there, which counts as hidden.
    /// People fill their place and are cut to it, keeping the face. A screen keeps all of itself, unless Fill is on.
    /// `mirrored`: the pictures drawn the other way around.
    /// Then what a person moved, cropped or put in front by hand.
    package func places(in frame: CGSize, mirrored: Set<CardSource> = [], size: (CardSource) -> CGSize?) -> [Place] {
        byHand(ownPlaces(in: frame, mirrored: mirrored, size: size), in: frame, mirrored: mirrored)
    }

    /// The layout's own places.
    package func ownPlaces(in frame: CGSize, mirrored: Set<CardSource> = [], size: (CardSource) -> CGSize?) -> [Place] {
        if arrangement == nil { return modePlaces(in: frame, size: size) }
        func real(_ s: CardSource) -> CGSize? {
            guard let whole = size(s), whole.width > 0, whole.height > 0 else { return nil }
            return s.isScreen ? visible(whole, of: s).size : whole
        }
        var there = shownCards.compactMap { s in real(s).map { (source: s, size: $0) } }
        // Never an empty picture while the camera is there.
        if there.isEmpty { there = real(.me).map { [(.me, $0)] } ?? [] }
        guard !there.isEmpty, frame.width > 0, frame.height > 0 else { return [] }
        // Little balls are on top of a layout that is made without them. One that is alone fills the picture, like anybody.
        let small = there.count > 1 ? there.filter { card($0.source)?.ball == true } : []
        if !small.isEmpty {
            var rest = self
            for s in small { rest = rest.with(s.source) { $0.hidden = true } }
            let under = small.count == there.count ? [] : rest.ownPlaces(in: frame, mirrored: mirrored, size: size)
            return under + zip(small, Self.ballPlaces(small.count, in: frame)).map { card, r in
                .init(source: card.source, box: r, picture: covering(card.source, card.size, r, mirrored: mirrored.contains(card.source), centered: true), radius: r.width / 2)
            }
        }
        let W = frame.width, H = frame.height, least = min(W, H), gap = least * 0.025, tall = H > W

        /// One card in its place.
        func put(_ card: (source: CardSource, size: CGSize), _ cell: CGRect, radius: CGFloat = 0, padded: Bool = true) -> Place {
            if card.source.isScreen || cards?.first(where: { $0.source == card.source })?.whole == true, fill != true {
                let inside = padded ? cell.insetBy(dx: gap, dy: gap) : cell
                let k = min(inside.width / card.size.width, inside.height / card.size.height)
                let r = CGRect(x: inside.midX - card.size.width * k / 2, y: inside.midY - card.size.height * k / 2, width: card.size.width * k, height: card.size.height * k)
                return Place(source: card.source, box: r, picture: r, radius: padded ? least * 0.015 : radius)
            }
            return Place(source: card.source, box: cell, picture: covering(card.source, card.size, cell, mirrored: mirrored.contains(card.source)), radius: radius)
        }

        /// One in a row with space around it. All of them have the same corners.
        func tile(_ card: (source: CardSource, size: CGSize), _ cell: CGRect) -> Place { put(card, cell, radius: gap, padded: false) }

        func row(_ across: Bool) -> [Place] {
            let n = CGFloat(there.count), screens = there.filter(\.source.isScreen), people = there.filter { !$0.source.isScreen }
            let order = screenSide == nil ? there : screenSide == .first ? screens + people : people + screens
            return order.enumerated().map { i, card in
                let i = CGFloat(i)
                if gaps == true {
                    let w = across ? (W - gap * (n + 1)) / n : W - gap * 2, h = across ? H - gap * 2 : (H - gap * (n + 1)) / n
                    return tile(card, CGRect(x: gap + (across ? (w + gap) * i : 0), y: gap + (across ? 0 : (h + gap) * i), width: w, height: h))
                }
                return put(card, across ? CGRect(x: W / n * i, y: 0, width: W / n, height: H) : CGRect(x: 0, y: H / n * i, width: W, height: H / n))
            }
        }

        let whole = CGRect(origin: .zero, size: frame)
        if there.count == 1 || arrangement == .solo { return [put(there[0], whole, padded: false)] }
        switch arrangement! {
        case .solo: return []
        case .side: return row(true)
        case .stack: return row(false)
        case .speaker:
            let small = there.dropFirst()
            func circle(_ s: CardSource) -> Bool { cards?.first { $0.source == s }?.circle == true }
            var boxes = small.map { card -> CGSize in
                if circle(card.source) { return CGSize(width: least * 0.3, height: least * 0.3) }
                let w = W * (tall ? 0.34 : 0.24), h = w * card.size.height / card.size.width, k = min(1, H * 0.3 / h)
                return CGSize(width: w * k, height: h * k)
            }
            let room = H - gap * CGFloat(boxes.count + 1), k = min(1, room / boxes.reduce(0) { $0 + $1.height })
            boxes = boxes.map { CGSize(width: $0.width * k, height: $0.height * k) }
            var bottom = H - gap, out = [put(there[0], whole, padded: false)]
            for (card, b) in zip(small, boxes) {
                out.append(put(card, CGRect(x: W - gap - b.width, y: bottom - b.height, width: b.width, height: b.height), radius: min(b.width, b.height) * (circle(card.source) ? 0.5 : 0.06), padded: false))
                bottom -= b.height + gap
            }
            return out
        case .stage:
            let people = there.filter { !$0.source.isScreen }
            guard let screen = there.first(where: \.source.isScreen), !people.isEmpty else { return row(!tall) }
            var h = H * (tall ? 0.2 : 0.26)
            let wide = people.reduce(0) { $0 + h * $1.size.width / $1.size.height }, space = W - gap * CGFloat(people.count + 1)
            h *= min(1, space / wide)
            let room = CGSize(width: W - gap * 2, height: H - h - gap * 3)
            let k = min(room.width / screen.size.width, room.height / screen.size.height)
            let s = fill == true ? room : CGSize(width: screen.size.width * k, height: screen.size.height * k)
            let under = screenSide == .first, top = (H - h - gap - s.height) / 2, row = under ? top + s.height + gap : top, widths = people.map { h * $0.size.width / $0.size.height }
            var x = (W - widths.reduce(0, +) - gap * CGFloat(people.count - 1)) / 2
            var out = [put(screen, CGRect(x: (W - s.width) / 2, y: under ? top : top + h + gap, width: s.width, height: s.height), radius: least * 0.015, padded: false)]
            for (card, w) in zip(people, widths) {
                out.append(put(card, CGRect(x: x, y: row, width: w, height: h), radius: min(w, h) * 0.06))
                x += w + gap
            }
            return out
        case .beside:
            let people = there.filter { !$0.source.isScreen }
            guard let screen = there.first(where: \.source.isScreen), !people.isEmpty else { return row(!tall) }
            let n = CGFloat(people.count), after = screenSide == .last
            /// The screen as big as it gets in its room.
            func fit(_ room: CGSize) -> CGSize {
                let k = min(room.width / screen.size.width, room.height / screen.size.height)
                return fill == true ? room : CGSize(width: screen.size.width * k, height: screen.size.height * k)
            }
            let s: CGSize, each: CGSize
            if tall {
                s = fit(CGSize(width: W - gap * 2, height: H * 0.5))
                let w = (W - gap * (n + 1)) / n
                each = CGSize(width: w, height: min(H - s.height - gap * 3, w * 1.4))
            } else {
                // One person has the shape of a camera's picture. More are cut closer, so each is bigger.
                let w = W * (n == 1 ? 0.3 : 0.26)
                s = fit(CGSize(width: W - w - gap * 3, height: H - gap * 2))
                each = CGSize(width: w, height: min((H - gap * (n + 1)) / n, w * (n == 1 ? 9 / 16 : 1.2)))
            }
            // The two together in the middle of the frame, each in the middle of the other.
            let long = tall ? s.height + gap + each.height : s.width + gap + each.width, from = ((tall ? H : W) - long) / 2
            let screenAt = after ? from + (tall ? each.height : each.width) + gap : from, peopleAt = after ? from : from + (tall ? s.height : s.width) + gap
            let r = tall ? CGRect(x: (W - s.width) / 2, y: screenAt, width: s.width, height: s.height) : CGRect(x: screenAt, y: (H - s.height) / 2, width: s.width, height: s.height)
            var out = [put(screen, r, radius: least * 0.015, padded: false)]
            let step = (tall ? each.width : each.height) + gap
            var at = ((tall ? W : H) - step * n + gap) / 2
            for card in people {
                let cell = tall ? CGRect(x: at, y: peopleAt, width: each.width, height: each.height) : CGRect(x: peopleAt, y: at, width: each.width, height: each.height)
                out.append(put(card, cell, radius: min(each.width, each.height) * 0.06))
                at += step
            }
            return out
        case .wider:
            let people = there.filter { !$0.source.isScreen }
            guard let screen = there.first(where: \.source.isScreen), !people.isEmpty else { return row(!tall) }
            // A screen is wide, so in a vertical frame it needs less than half to show whole.
            let long = tall ? H : W, part = long * (tall ? 0.4 : 2 / 3), rest = long - part, n = CGFloat(people.count), after = screenSide == .last
            let from = after ? rest : 0, others = after ? 0 : part
            if gaps == true {
                // The same shares of what is left without the space.
                let big = (long - gap * 3) * (tall ? 0.4 : 2 / 3), small = long - gap * 3 - big, wide = (tall ? W : H) - gap * 2, each = (wide - gap * (n - 1)) / n
                let from = after ? gap * 2 + small : gap, others = after ? gap : gap * 2 + big
                return [tile(screen, tall ? CGRect(x: gap, y: from, width: wide, height: big) : CGRect(x: from, y: gap, width: big, height: wide))] + people.enumerated().map { i, card in
                    let at = gap + (each + gap) * CGFloat(i)
                    return tile(card, tall ? CGRect(x: at, y: others, width: each, height: small) : CGRect(x: others, y: at, width: small, height: each))
                }
            }
            return [put(screen, tall ? CGRect(x: 0, y: from, width: W, height: part) : CGRect(x: from, y: 0, width: part, height: H))] + people.enumerated().map { i, card in
                let i = CGFloat(i)
                return put(card, tall ? CGRect(x: W / n * i, y: others, width: W / n, height: rest) : CGRect(x: others, y: H / n * i, width: rest, height: H / n))
            }
        case .round:
            let people = there.filter { !$0.source.isScreen }
            guard let screen = there.first(where: \.source.isScreen), !people.isEmpty else { return row(!tall) }
            let back = put(screen, whole, padded: false), n = CGFloat(people.count), edge = gap * 1.5, shape = faces ?? .circle
            // Every shape is as high as the circle. Wide ones that don't fit beside each other get smaller, all the same.
            let d = min(least * (tall ? 0.4 : 0.3), (W - edge * (n + 1)) / n / shape.ratio), w = d * shape.ratio
            // In a vertical frame a whole screen is a band in the middle: the face hangs on its corner, not far under it.
            let y = tall ? min(H - edge - d, back.box.maxY - d * 0.3) : H - edge - d
            return [back] + people.enumerated().map { i, card in
                let from = edge + (w + edge) * CGFloat(i)
                return put(card, CGRect(x: screenSide == .last ? from : W - from - w, y: y, width: w, height: d), radius: shape.radius(d))
            }
        case .monitors, .staggered:
            guard there.contains(where: \.source.isScreen) else { return row(!tall) }
            return monitorPlaces(there, in: frame) { put($0, $1, radius: $2, padded: false) }
        case .edge:
            let people = there.filter { !$0.source.isScreen }
            guard let screen = there.first(where: \.source.isScreen), !people.isEmpty else { return row(!tall) }
            let n = CGFloat(people.count), after = screenSide == .last
            // Upright, three to four. Sixty hundredths of it is past the screen's edge.
            let h = min(tall ? H * 0.34 : H * 0.54, tall ? .infinity : (H - gap * (n + 1)) / n), w = min(h * 0.75, tall ? (W - gap * (n + 1)) / n : .infinity), past = (tall ? h : w) * 0.6
            let room = CGSize(width: W - gap * 2 - (tall ? 0 : past), height: H - gap * 2 - (tall ? past : 0))
            let k = min(room.width / screen.size.width, room.height / screen.size.height)
            let s = fill == true ? room : CGSize(width: screen.size.width * k, height: screen.size.height * k)
            let from = ((tall ? H : W) - (tall ? s.height : s.width) - past) / 2, screenAt = after ? from + past : from
            let cardAt = after ? from : screenAt + (tall ? s.height : s.width) + past - (tall ? h : w)
            let r = tall ? CGRect(x: (W - s.width) / 2, y: screenAt, width: s.width, height: s.height) : CGRect(x: screenAt, y: (H - s.height) / 2, width: s.width, height: s.height)
            var out = [put(screen, r, radius: least * 0.015, padded: false)]
            var at = ((tall ? W : H) - ((tall ? w : h) + gap) * n + gap) / 2
            for card in people {
                out.append(put(card, CGRect(x: tall ? at : cardAt, y: tall ? cardAt : at, width: w, height: h), radius: w * 0.08))
                at += (tall ? w : h) + gap
            }
            return out
        }
    }

    /// `size` grown until it covers `box`, from the middle, moved only as far as the face needs. In a narrow place the face is in the middle. The first camera's zoom counts too.
    private func covering(_ source: CardSource, _ size: CGSize, _ box: CGRect, mirrored: Bool, centered: Bool = false) -> CGRect {
        var k = max(box.width / size.width, box.height / size.height)
        let zoomed = source == .me && isZoomed
        if zoomed { k *= CGFloat(min(zoom ?? 1, Self.mostZoom)) }
        let w = size.width * k, h = size.height * k, spareX = max(0, w - box.width), spareY = max(0, h - box.height)
        let px = zoomed ? CGFloat(min(max(panX ?? 0, -1), 1)) : 0, py = zoomed ? CGFloat(min(max(panY ?? 0, -1), 1)) : 0
        var x = -spareX * (1 + px) / 2, y = -spareY * (1 + py) / 2
        if !zoomed, var face = cards?.first(where: { $0.source == source })?.face {
            if mirrored { face.origin.x = 1 - face.maxX }
            let narrow = centered || arrangement == .wider || arrangement == .round || arrangement == .edge
            func shift(_ at: CGFloat, _ from: CGFloat, _ to: CGFloat, _ length: CGFloat, _ spare: CGFloat) -> CGFloat {
                // Wider than the place, or a place so narrow that next to its edge looks cut off: its middle.
                let new = to - from > length || narrow ? length / 2 - (from + to) / 2 : at + from < 0 ? -from : at + to > length ? length - to : at
                return min(0, max(-spare, new))
            }
            x = shift(x, face.minX * w, face.maxX * w, box.width, spareX)
            y = shift(y, face.minY * h, face.maxY * h, box.height, spareY)
        }
        return CGRect(x: box.minX + x, y: box.minY + y, width: w, height: h)
    }
}
