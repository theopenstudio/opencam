import Document

/// One way to lay the cards out, for a menu.
package struct LayoutChoice: Identifiable, Equatable {
    package var title: String
    /// It's how it is now.
    package var on: Bool
    package var scene: SceneLayout
    package var id: String { title }
}

package enum LayoutChoices {
    /// In menu groups. `has`: what is in the take there. `about`: the card that was right-clicked, so "Full Screen" and "Speaker" are about that one. nil: each card is offered by name.
    package static func all(_ now: SceneLayout, has: [CardSource], about: CardSource? = nil, _ shape: FrameShape) -> [[LayoutChoice]] {
        let has = SceneLayout.ordered(has)
        guard has.count > 1 else { return [] }
        let screen = has.contains(where: \.isScreen)
        func one(_ title: String, _ scene: SceneLayout) -> LayoutChoice { .init(title: title, on: scene.look == now.look, scene: scene) }
        func make(_ a: Arrangement, _ main: CardSource? = nil) -> SceneLayout { now.arranged(a, has: has, main: main, shape) }

        var first = [one("Just Me", now.inMode(.camera, shape))]
        if screen { first += [one("Screen Over Me", now.inMode(.overlay, shape)), one("Me Over Screen", now.inMode(.background, shape))] }

        var second: [LayoutChoice]
        if let about {
            let beside = about == .me ? nil : about
            second = [one("Full Screen", make(.solo, about)), one("Side by Side", make(.side, beside)), one("Stacked", make(.stack, beside)), one("Speaker", make(.speaker, about))]
            if about == .me { second.removeFirst() }
        } else {
            second = [one("Side by Side", make(.side)), one("Stacked", make(.stack))]
            second += has.map { one("Speaker, \(SceneLayout.name($0)) Big", make(.speaker, $0)) }
            second += has.filter { $0 != .me }.map { one("Only \(SceneLayout.name($0))", make(.solo, $0)) }
        }
        if screen { second += [one("Screen Beside", make(.beside)), one("Screen Stage", make(.stage))] }
        // The same two cards can be arranged by hand into what is offered already.
        let shown = now.shownCards.filter { has.contains($0) }
        var third: [LayoutChoice] = []
        for s in has where about == nil || about == s || !shown.contains(s) {
            if shown.contains(s) {
                if shown.count > 1 { third.append(.init(title: "Hide \(SceneLayout.name(s))", on: false, scene: now.hiding(s, has: has, shape))) }
            } else {
                third.append(.init(title: "Show \(SceneLayout.name(s))", on: false, scene: now.showing(s, has: has, shape)))
            }
        }
        return [first, second, third].filter { !$0.isEmpty }
    }

    /// The ways worth one click while recording, each on a key of its own that never means another one. Only those that fit what is there.
    /// 1 to 3 are the Record room's. Side by Side and Speaker are about the guest, or whoever else is there.
    package static func quick(_ now: SceneLayout, has: [CardSource], _ shape: FrameShape) -> [(key: Int, choice: LayoutChoice)] {
        let has = SceneLayout.ordered(has)
        guard has.count > 1 else { return [] }
        let screen = has.contains(where: \.isScreen), other = has.first { $0 != .me && !$0.isScreen }
        func one(_ title: String, _ scene: SceneLayout) -> LayoutChoice { .init(title: title, on: scene.look == now.look, scene: scene) }
        func make(_ a: Arrangement, _ main: CardSource? = nil) -> SceneLayout { now.arranged(a, has: has, main: main, shape) }
        var out = [(1, one("Just Me", now.inMode(.camera, shape)))]
        if screen { out += [(2, one("Screen Over Me", now.inMode(.overlay, shape))), (3, one("Me Over Screen", now.inMode(.background, shape)))] }
        out += [(4, one("Side by Side", make(.side))), (5, one("Stacked", make(.stack)))]
        if let other { out.append((6, one("Speaker, \(SceneLayout.name(other)) Big", make(.speaker, other)))) }
        if screen { out += [(7, one("Screen Beside", make(.beside))), (8, one("Screen Stage", make(.stage)))] }
        return out
    }

    /// Where the shared screen can go in this layout, and where it is. Empty where it has no side.
    package static func sides(_ now: SceneLayout, tall: Bool) -> [(title: String, side: ScreenSide, on: Bool)] {
        guard let at = now.screenPlace(tall: tall) else { return [] }
        return [(at.upright ? "Screen on Top" : "Screen on the Left", .first, at.side == .first), (at.upright ? "Screen at the Bottom" : "Screen on the Right", .last, at.side == .last)]
    }

    /// Fill changes something: a screen shows that isn't floating.
    package static func canFill(_ now: SceneLayout) -> Bool { now.arrangement == nil ? now.mode == .background : now.shownCards.contains(where: \.isScreen) }
}
