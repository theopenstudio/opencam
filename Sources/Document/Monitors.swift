import CoreGraphics
import Foundation

// Several monitors recorded at the same time. The first is `screen:0`, as every shared screen always was. The others are `screen:1`, `screen:2` and so on, each whole, in files of its own.
// The first screen in a layout's cards is the main one: the monitor the mouse was on. It is noted in every way of showing them, so one can become another later.

/// How the monitors share the picture.
package enum MonitorWay: String, CaseIterable, Identifiable {
    /// Only the main one, and it changes with the mouse.
    case follow
    /// All of them, the same size.
    case side
    /// The main one big, the others smaller and over its corner.
    case staggered
    package var id: String { rawValue }
    package var label: String { switch self { case .follow: "Follow my mouse"; case .side: "Side by side"; case .staggered: "Staggered" } }
    package var menuTitle: String { switch self { case .follow: "Follow My Mouse"; case .side: "Side by Side"; case .staggered: "Staggered" } }
    package var arrangement: Arrangement { switch self { case .follow: .round; case .side: .monitors; case .staggered: .staggered } }
}

extension CardSource {
    /// Which of the screens recorded at the same time it is, from 0. nil: not a screen.
    package var screenNumber: Int? { if case let .screen(n) = self { n } else { nil } }
}

extension SceneLayout {
    /// The monitor the mouse was on, or the only screen.
    package var mainScreen: CardSource? { shownCards.first(where: \.isScreen) ?? cards?.first { $0.source.isScreen }?.source }

    /// How the monitors show here. nil: none does, or it's a layout from before there could be several.
    package var way: MonitorWay? {
        switch arrangement {
        case .monitors?: .side
        case .staggered?: .staggered
        case nil: nil
        default: shownCards.contains(where: \.isScreen) ? .follow : nil
        }
    }

    /// Your face floats over the main screen, where it was put.
    package var floats: Bool { arrangement == .round || arrangement == .monitors || arrangement == .staggered }

    /// Which file of a screen plays, from 0.
    package func file(of screen: Int) -> Int {
        guard screen > 0 else { return source ?? 0 }
        return files.flatMap { $0.indices.contains(screen - 1) ? $0[screen - 1] : nil } ?? 0
    }

    package mutating func use(file: Int, of screen: Int) {
        guard screen > 0 else { source = file; return }
        var all = files ?? []
        while all.count < screen { all.append(0) }
        all[screen - 1] = file
        files = all.contains { $0 != 0 } ? all : nil
    }

    /// The part of a screen's picture with something in it. Only a shared window has another size than its file, and that is always the first screen.
    package func visible(_ size: CGSize, of source: CardSource) -> CGRect { source == .screen(0) ? visible(size) : CGRect(origin: .zero, size: size) }

    /// The same layout about another monitor: it takes the main one's place, or changes places with it where all of them show.
    package func turned(to screen: CardSource) -> SceneLayout {
        guard arrangement != nil, screen.isScreen, var all = cards, let from = all.firstIndex(where: { $0.source.isScreen && $0.hidden != true }), all[from].source != screen else { return self }
        var new = self
        if let to = all.firstIndex(where: { $0.source == screen && $0.hidden != true }) {
            let one = all.remove(at: to)
            all.insert(one, at: from)
        } else {
            // What was done by hand is about the place, so it stays there.
            let old = all[from]
            all.removeAll { $0.source == screen }
            guard let at = all.firstIndex(where: { $0.source == old.source }) else { return self }
            var one = old
            one.source = screen
            all[at] = one
            all.append(Card(old.source, hidden: true))
        }
        new.cards = all
        return new
    }

    /// The monitors another way, with your face at the same place on the main one. `size`: as for `places`.
    package func showing(_ way: MonitorWay, has: [CardSource], _ shape: FrameShape, in frame: CGSize, size: (CardSource) -> CGSize?) -> SceneLayout {
        guard self.way != nil, self.way != way, has.filter(\.isScreen).count > 1, let main = mainScreen else { return self }
        let me = shows(.me)
        var new = arranged(me ? way.arrangement : way == .follow ? .solo : way.arrangement, has: has, main: main, shape)
        if !me { new = new.hiding(.me, has: has, shape) }
        for card in cards ?? [] where card.ball == true && new.shows(card.source) { new = new.with(card.source) { ($0.ball, $0.box, $0.crop, $0.level) = (true, card.box, card.crop, card.level) } }
        for card in cards ?? [] where !card.source.isScreen && card.ball != true && card.box != nil && new.shows(card.source) {
            guard floats, let box = moved(card.source, onto: new, in: frame, size: size) else { continue }
            new = new.with(card.source) { $0.box = box }
        }
        return new
    }

    /// Where a card that floats over the main screen is in `other`, over the main screen there.
    private func moved(_ source: CardSource, onto other: SceneLayout, in frame: CGSize, size: (CardSource) -> CGSize?) -> Box? {
        func on(_ s: SceneLayout) -> CGRect? { s.ownPlaces(in: frame, size: size).first { $0.source == s.mainScreen }?.picture }
        guard let from = on(self), let to = on(other), from.width > 0, from.height > 0, let p = places(in: frame, size: size).first(where: { $0.source == source })?.box else { return nil }
        let x = to.minX + (p.midX - from.minX) / from.width * to.width, y = to.minY + (p.midY - from.minY) / from.height * to.height
        let width = p.width / from.width * to.width / frame.width, ratio = (faces ?? .circle).ratio
        // The least is about its height, so it's the same for every shape.
        return Box(x: Double(x / frame.width), y: Double(y / frame.height), width: max((frame.height > frame.width ? 0.3 : 0.08) * Double(ratio), Double(width))).kept(in: to, frame, ratio: ratio)
    }

    /// The places of `monitors` and `staggered`: the screens, and people's faces over the main one. `there`: what has a picture, in the layout's order.
    func monitorPlaces(_ there: [(source: CardSource, size: CGSize)], in frame: CGSize, put: ((source: CardSource, size: CGSize), CGRect, CGFloat) -> Place) -> [Place] {
        let W = frame.width, H = frame.height, least = min(W, H), gap = least * 0.025, tall = H > W, corner = least * 0.015
        let screens = there.filter(\.source.isScreen), people = there.filter { !$0.source.isScreen }
        guard let main = screens.first else { return [] }
        var out: [Place]
        if arrangement == .monitors, screens.count == 2, let monitorSplit {
            let first = CGFloat(Self.boundedSplit(monitorSplit))
            let room = (tall ? H : W) - 3 * gap
            let all = screens.sorted { ($0.source.screenNumber ?? 0) < ($1.source.screenNumber ?? 0) }
            out = all.enumerated().map { index, card in
                let span = room * (index == 0 ? first : 1 - first)
                let start = index == 0 ? gap : gap * 2 + room * first
                let cell = tall ? CGRect(x: gap, y: start, width: W - gap * 2, height: span)
                                : CGRect(x: start, y: gap, width: span, height: H - gap * 2)
                return put(card, cell, corner)
            }
        } else if arrangement == .monitors {
            // As they are numbered, so nothing changes places when the mouse goes to another one.
            let all = screens.sorted { ($0.source.screenNumber ?? 0) < ($1.source.screenNumber ?? 0) }, n = CGFloat(all.count)
            // As close together as they fit, in the middle.
            let k = tall ? min((W - gap * 2) / all.map(\.size.width).max()!, (H - gap * (n + 1)) / all.map(\.size.height).reduce(0, +) )
                : (W - gap * (n + 1)) / n
            let sizes = all.map { one -> CGSize in
                let f = tall ? k : min(k / one.size.width, (H - gap * 2) / one.size.height)
                return CGSize(width: one.size.width * f, height: one.size.height * f)
            }
            var at = tall ? (H - sizes.map(\.height).reduce(0, +) - gap * (n - 1)) / 2 : gap
            out = zip(all, sizes).map { one, s in
                let r = tall ? CGRect(x: (W - s.width) / 2, y: at, width: s.width, height: s.height) : CGRect(x: at + (k - s.width) / 2, y: (H - s.height) / 2, width: s.width, height: s.height)
                at += (tall ? s.height : k) + gap
                return put(one, r, corner)
            }
        } else {
            func fit(_ s: CGSize, _ room: CGSize) -> CGSize { let k = min(room.width / s.width, room.height / s.height); return CGSize(width: s.width * k, height: s.height * k) }
            let rest = Array(screens.dropFirst()), n = CGFloat(rest.count)
            if tall {
                let big = fit(main.size, CGSize(width: W - gap * 2, height: H * 0.55)), each = (W * 0.62 - gap * (n - 1)) / n
                let small = rest.map { fit($0.size, CGSize(width: each, height: H * 0.3)) }, up = (small.map(\.height).max() ?? 0) * 0.7, top = (H - big.height - up) / 2
                out = [put(main, CGRect(x: (W - big.width) / 2, y: top + up, width: big.width, height: big.height), corner)]
                var x = W - gap
                for (one, s) in zip(rest, small) {
                    x -= s.width
                    out.append(put(one, CGRect(x: x, y: top, width: s.width, height: s.height), corner))
                    x -= gap
                }
            } else {
                // The big one at the bottom left, the others down from the top right, over its corner.
                let big = fit(main.size, CGSize(width: W * 0.78, height: H * 0.78)), room = CGSize(width: W * 0.4, height: min(H * 0.4, (H - gap * (n + 1)) / n))
                out = [put(main, CGRect(x: gap, y: H - gap - big.height, width: big.width, height: big.height), corner)]
                var y = gap
                for one in rest {
                    let s = fit(one.size, room)
                    out.append(put(one, CGRect(x: W - gap - s.width, y: y, width: s.width, height: s.height), corner))
                    y += s.height + gap
                }
            }
        }
        guard let under = out.first(where: { $0.source == main.source })?.box, !people.isEmpty else { return out }
        let n = CGFloat(people.count), edge = min(under.width, under.height) * 0.04, shape = faces ?? .circle
        let d = min(min(under.width, under.height) * 0.34, (under.width - edge * (n + 1)) / n / shape.ratio), w = d * shape.ratio
        return out + people.enumerated().map { i, one in put(one, CGRect(x: under.maxX - (w + edge) * CGFloat(i + 1), y: under.maxY - edge - d, width: w, height: d), shape.radius(d)) }
    }
}

extension SceneLayout.Box {
    /// A face moved so all of it is in `r`, as far as it fits. `ratio`: its width for a height of 1.
    package func kept(in r: CGRect, _ frame: CGSize, ratio: CGFloat = 1) -> Self {
        guard frame.width > 0, frame.height > 0 else { return self }
        let wide = CGFloat(width) * frame.width / 2
        func at(_ v: Double, _ low: CGFloat, _ high: CGFloat, _ whole: CGFloat, _ half: CGFloat) -> Double {
            return Double((high - low < half * 2 ? (low + high) / 2 : min(max(CGFloat(v) * whole, low + half), high - half)) / whole)
        }
        var new = self
        (new.x, new.y) = (at(x, r.minX, r.maxX, frame.width, wide), at(y, r.minY, r.maxY, frame.height, wide / ratio))
        return new
    }
}

extension SceneFile {
    /// Where a monitor recorded beside the first one is. `screen` is 1 or more. It ends in `.screen.mov` too, so versions before 1.119 don't take it for a take. It has a file for each size it had, like the first.
    package static func monitorURL(for movie: URL, _ screen: Int, _ file: Int = 0) -> URL {
        guard screen > 0 else { return screenURL(for: movie, file) }
        return movie.deletingPathExtension().appendingPathExtension(file == 0 ? "monitor\(screen + 1).screen.mov" : "monitor\(screen + 1).\(file + 1).screen.mov")
    }

    /// The files of each monitor beside the first one, in order. The first is `screen:1`. One without files in the middle is empty, so the rest keep their numbers.
    package static func monitorURLs(for movie: URL) -> [[URL]] {
        let start = movie.deletingPathExtension().lastPathComponent + ".monitor"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: movie.deletingLastPathComponent().path)) ?? []
        let numbers = names.compactMap { name -> Int? in
            guard name.hasPrefix(start), name.hasSuffix(".screen.mov") else { return nil }
            return name.dropFirst(start.count).split(separator: ".").first.flatMap { Int($0) }
        }
        guard let last = numbers.max(), last > 1, last < 100 else { return [] }
        return (1..<last).map { n in
            var out: [URL] = []
            while FileManager.default.fileExists(atPath: monitorURL(for: movie, n, out.count).path) { out.append(monitorURL(for: movie, n, out.count)) }
            return out
        }
    }

    /// Every file with a screen in it, of all monitors: for copying, moving, counting and throwing away.
    package static func allScreenURLs(for movie: URL) -> [URL] { screenURLs(for: movie) + monitorURLs(for: movie).flatMap { $0 } }

    /// Which screen a file holds, by its name: 0 for `X.screen.mov` and `X.2.screen.mov`, 1 for `X.monitor2.screen.mov`. nil: it isn't one.
    package static func screenNumber(ofFile name: String) -> Int? {
        guard name.hasSuffix(".screen.mov") else { return nil }
        let parts = name.dropLast(11).split(separator: ".", omittingEmptySubsequences: false)
        // The number of the size comes after the monitor's.
        for word in parts.dropFirst().suffix(2).reversed() where word.hasPrefix("monitor") {
            if let n = Int(word.dropFirst(7)), n > 1 { return n - 1 }
        }
        return 0
    }

    /// A screen's picture beside a take, never a take of its own.
    package static func isScreenFile(_ name: String) -> Bool { screenNumber(ofFile: name) != nil }

    /// All monitors in the take another way, everywhere they show. When each was the main one stays.
    package mutating func show(_ way: MonitorWay, has: [CardSource], in size: CGSize, picture: (CardSource) -> CGSize?) {
        for i in changes.indices { changes[i].scene = changes[i].scene.showing(way, has: has, frame, in: size, size: picture) }
    }
}
