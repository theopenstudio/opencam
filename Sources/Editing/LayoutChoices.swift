import Document

/// One way to lay the cards out, for a menu.
package struct LayoutChoice: Identifiable, Equatable {
    package var title: String
    /// It's how it is now.
    package var on: Bool
    package var scene: SceneLayout
    package var id: String { title }
    /// As a menu writes it: Me on the Edge.
    package var menuTitle: String {
        title.split(separator: " ").enumerated().map { i, word in i > 0 && ["by", "in", "on", "the"].contains(word) ? String(word) : word.prefix(1).uppercased() + word.dropFirst() }.joined(separator: " ")
    }
}

package enum LayoutChoices {
    /// In menu groups. `has`: what is in the take there. `about`: the card that was right-clicked, so "Full Screen" and "Speaker" are about that one. nil: each card is offered by name.
    package static func all(_ now: SceneLayout, has: [CardSource], about: CardSource? = nil, _ shape: FrameShape, names: [CardSource: String] = [:]) -> [[LayoutChoice]] {
        let has = SceneLayout.ordered(has)
        guard has.count > 1 else { return [] }
        let screen = has.contains(where: \.isScreen)
        func one(_ title: String, _ scene: SceneLayout) -> LayoutChoice { .init(title: title, on: scene.look == now.look, scene: scene) }
        func make(_ a: Arrangement, _ main: CardSource? = nil) -> SceneLayout { now.arranged(a, has: has, main: main, shape) }

        var first = [one("Just Me", now.inMode(.camera, shape))]
        if has.contains(.screen(0)) { first += [one("Screen Over Me", now.inMode(.overlay, shape)), one("Me Over Screen", now.inMode(.background, shape))] }

        var second: [LayoutChoice]
        if let about {
            let beside = about == .me ? nil : about
            second = [one("Full Screen", make(.solo, about)), one("Side by Side", make(.side, beside)), one("Stacked", make(.stack, beside)), one("Speaker", make(.speaker, about))]
            if about == .me { second.removeFirst() }
        } else {
            second = [one("Side by Side", make(.side)), one("Stacked", make(.stack))]
            second += has.map { one("Speaker, \(SceneLayout.name($0, names)) Big", make(.speaker, $0)) }
            second += has.filter { $0 != .me }.map { one("Only \(SceneLayout.name($0, names))", make(.solo, $0)) }
        }
        if has.filter(\.isScreen).count > 1 { second += [one("Monitors Side by Side", make(.monitors)), one("Monitors Staggered", make(.staggered))] }
        if screen { second += [one("Screen Beside", make(.beside)), one("Screen Stage", make(.stage))] }
        // The same two cards can be arranged by hand into what is offered already.
        let shown = now.shownCards.filter { has.contains($0) }
        var third: [LayoutChoice] = []
        for s in has where about == nil || about == s || !shown.contains(s) {
            if shown.contains(s) {
                if shown.count > 1 { third.append(.init(title: "Hide \(SceneLayout.name(s, names))", on: false, scene: now.hiding(s, has: has, shape))) }
            } else {
                third.append(.init(title: "Show \(SceneLayout.name(s, names))", on: false, scene: now.showing(s, has: has, shape)))
            }
        }
        return [first, second, third].filter { !$0.isEmpty }
    }

    /// The ways worth one click, in the order of the row of pictures. The first is on key 1, the next on 2, and so on. Only those that fit what is there and the frame.
    /// The menus, the keys and the editor use the same list, so a layout has one name and one number.
    /// `names`: which screens are a desk or a board that a camera films, and what each is called.
    package static func row(_ now: SceneLayout, has: [CardSource], _ shape: FrameShape, names: [CardSource: String] = [:]) -> [LayoutChoice] {
        let has = SceneLayout.ordered(has), tall = shape == .tall
        guard has.count > 1 else { return [] }
        let screen = has.contains(where: \.isScreen), other = has.first { $0 != .me && !$0.isScreen }
        func one(_ scene: SceneLayout, _ title: String? = nil) -> LayoutChoice {
            // A take from before the two could be on top of each other has them floating in its vertical frame. That is another layout.
            let same = scene.look == now.look && (!tall || (scene.stack != nil) == (now.stack != nil) || scene.isJustMe)
            return .init(title: title ?? scene.label(tall: tall, names: names), on: same, scene: scene)
        }
        func make(_ a: Arrangement, _ main: CardSource? = nil) -> SceneLayout { now.arranged(a, has: has, main: main, shape) }
        var out = [one(now.inMode(.camera, shape))]
        let screens = has.filter(\.isScreen)
        if let first = screens.first, screens.count > 1 || first != .screen(0) {
            // Monitors recorded at the same time, or what is left of them. Each layout is about the main one.
            let main = now.mainScreen.flatMap { has.contains($0) ? $0 : nil } ?? first
            if screens.count > 1, screens.contains(where: { names[$0] != nil }) {
                // Your screen and your desk are different things to show, so each has a number of its own, which stays the same whichever is big.
                out += screens.map { one(make(.round, $0), "Me over \(SceneLayout.name($0, names).lowercased())") }
                if screens.count == 2 { out.append(one(make(.monitors), "All side by side")) }
                if !tall { out += [.beside, .side].map { one(make($0)) } }
                return out + screens.map { one(make(.solo, $0), "Only \(SceneLayout.name($0, names).lowercased())") }
            }
            out.append(one(make(.round)))
            // A desk above you, in a vertical video.
            if tall, names[first] != nil { out.append(one(make(.stack, first))) }
            if screens.count > 1 { out += [one(make(.monitors)), one(make(.staggered))] }
            if !tall { out += [.beside, .side, .wider, .edge].map { one(make($0)) } }
            return out + [one(make(.solo, main))]
        }
        if screen { out += [one(now.inMode(.overlay, shape)), one(now.inMode(.background, shape))] }
        if let other {
            if screen { out.append(one(make(.beside))) }
            out += [one(make(.side)), one(make(.stack)), one(make(.speaker, other), "Speaker, \(SceneLayout.name(other).lowercased()) big")]
            if screen { out.append(one(make(.stage))) }
        } else {
            // The rest are too narrow, or look like Screen above me, in a vertical frame.
            out += (tall ? [.round] : [.beside, .side, .wider, .round, .edge]).map { one(make($0)) }
        }
        // Last, so the others keep their numbers.
        if let shared = has.first(where: \.isScreen) { out.append(one(make(.solo, shared))) }
        return out
    }

    /// For a screen recording with your face: there the first card is the screen, and camera 2 is you.
    package static func ofScreen(_ now: SceneLayout, _ shape: FrameShape) -> [LayoutChoice] {
        let has: [CardSource] = [.me, .camera2]
        func one(_ title: String, _ scene: SceneLayout) -> LayoutChoice {
            var scene = scene
            if let i = scene.cards?.firstIndex(where: { $0.source == .me }) { scene.cards![i].whole = true }
            return .init(title: title, on: scene.look == now.look, scene: scene)
        }
        // The circle stays where it was put, also after another layout was tried.
        var corner = now.arranged(.speaker, has: has, main: .me, shape)
        if let i = corner.cards?.firstIndex(where: { $0.source == .camera2 }) {
            corner.cards![i].circle = true
            if now.look == corner.look { corner.cards![i].box = now.card(.camera2)?.box }
        }
        return [one("Only the screen", now.inMode(.camera, shape)), one("Me in the corner", corner), one("Side by side", now.arranged(.side, has: has, main: .camera2, shape)),
                one("Stacked", now.arranged(.stack, has: has, main: .camera2, shape)), one("Only me", now.arranged(.solo, has: has, main: .camera2, shape))]
    }

    /// What a layout of a screen recording is called.
    package static func ofScreenName(_ scene: SceneLayout) -> String? { ofScreen(scene, .wide).first(where: \.on)?.title }

    /// Where the shared screen can go in this layout, and where it is. Empty where it has no side.
    package static func sides(_ now: SceneLayout, tall: Bool) -> [(title: String, side: ScreenSide, on: Bool)] {
        guard let at = now.screenPlace(tall: tall) else { return [] }
        // The screen is everywhere there: it is you who moves.
        if now.arrangement == .round { return [("Me on the Right", .first, at.side == .first), ("Me on the Left", .last, at.side == .last)] }
        return [(at.upright ? "Screen on Top" : "Screen on the Left", .first, at.side == .first), (at.upright ? "Screen at the Bottom" : "Screen on the Right", .last, at.side == .last)]
    }

    /// Fill changes something: a screen shows that isn't floating.
    package static func canFill(_ now: SceneLayout) -> Bool { now.arrangement == nil ? now.mode == .background && now.stack == nil : now.shownCards.contains(where: \.isScreen) }
}
