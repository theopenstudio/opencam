import Foundation

/// A part of the editor. Every part is one of these, and works at full width, half, a third and small.
enum EditorPart: String, Codable, CodingKeyRepresentable, CaseIterable {
    case words, picture, inspector, timeline, tools

    var name: String {
        switch self {
        case .words: return "Words"
        case .picture: return "Picture"
        case .inspector: return "Side panel"
        case .timeline: return "Timeline"
        case .tools: return "Tools"
        }
    }

    /// Only as high as what is in it, unless it shares its row with a part that takes any height.
    var hugs: Bool { self == .timeline || self == .tools }

    /// It still works in this, and never gets less while the window has room. Three beside each other and three on top of each other fit in the smallest window.
    var least: CGSize {
        switch self {
        case .words: return CGSize(width: 220, height: 124)
        case .inspector: return CGSize(width: EditorColumns.least, height: 124)
        case .picture: return CGSize(width: 180, height: 140)
        case .timeline: return CGSize(width: 200, height: 146)
        case .tools: return CGSize(width: 180, height: 62)
        }
    }

    /// Made small: this narrow beside others, this low in a row of its own.
    var small: CGSize {
        switch self {
        case .words, .inspector: return CGSize(width: 240, height: 170)
        case .picture: return CGSize(width: 240, height: 200)
        case .timeline: return CGSize(width: 280, height: 150)
        case .tools: return CGSize(width: 190, height: 64)
        }
    }

    /// Who takes what is left in a row, first to last.
    static let fillers: [EditorPart] = [.picture, .timeline, .words, .tools, .inspector]
}

/// Where the parts of the editor are: up to three rows of up to three parts, and at most one part that stands beside two or all of the rows.
/// Only the rules and the sums. `TileLayout` draws it, `EditorTileStore` keeps it.
struct EditorTiles: Codable, Equatable {
    enum Size: Codable, Equatable {
        case small
        /// A part of the row, such as a half.
        case share(Double)
        /// What a handle was dragged to.
        case points(Double)
    }

    struct Row: Codable, Equatable {
        var tiles: [EditorPart]
        /// Split in equal parts, but for the ones with a size of their own. Off, each has its usual width.
        var even = false
        /// How much it gets of the height that rows share. nil: the usual part.
        var height: Double?
    }

    /// A part as high as the rows from `first` to `last`, at one side of them.
    struct Beside: Codable, Equatable {
        var tile: EditorPart, leading: Bool, first: Int, last: Int
    }

    var rows: [Row]
    var beside: Beside?
    /// The ones without a size have their usual one.
    var sizes: [EditorPart: Size] = [:]

    static let most = 3

    /// How the editor was before parts could be moved, and what Reset Layout goes back to.
    static func usual(tall: Bool) -> EditorTiles {
        tall ? EditorTiles(rows: [Row(tiles: [.words, .inspector]), Row(tiles: [.timeline]), Row(tiles: [.tools])], beside: Beside(tile: .picture, leading: false, first: 0, last: 2))
            : EditorTiles(rows: [Row(tiles: [.words, .picture, .inspector]), Row(tiles: [.timeline]), Row(tiles: [.tools])])
    }

    /// Only the widths can be different from the usual layout.
    func isArranged(like other: EditorTiles) -> Bool {
        rows == other.rows && beside == other.beside
    }
}

// MARK: Is it whole

extension EditorTiles {
    var all: [EditorPart] { rows.flatMap(\.tiles) + (beside.map { [$0.tile] } ?? []) }

    private func isBeside(_ row: Int) -> Bool { beside.map { $0.first <= row && row <= $0.last } ?? false }

    /// How many parts are next to each other there, with the one beside the rows.
    private func count(_ row: Int) -> Int { rows[row].tiles.count + (isBeside(row) ? 1 : 0) }

    /// Every part once, nowhere more than three, and no size that makes no sense.
    var isWhole: Bool { isSound && Set(all) == Set(EditorPart.allCases) }

    private var isSound: Bool {
        guard (1...Self.most).contains(rows.count), Set(all).count == all.count, !rows.contains(where: { $0.tiles.isEmpty }) else { return false }
        if let b = beside, b.first < 0 || b.last >= rows.count || b.first >= b.last { return false }
        return rows.indices.allSatisfy { count($0) <= Self.most } && rows.allSatisfy { $0.height.map { $0.isFinite && $0 > 0 } ?? true }
            && sizes.values.allSatisfy {
                switch $0 {
                case .small: return true
                case let .share(s): return s.isFinite && s > 0 && s < 1
                case let .points(p): return p.isFinite && p > 0
                }
            }
    }

    /// With the parts that a later version added, each in the first place that has room. nil when it makes no sense.
    var completed: EditorTiles? {
        guard isSound else { return nil }
        var t = self
        for tile in EditorPart.allCases where !t.all.contains(tile) {
            guard let more = t.adding(tile) else { return nil }
            t = more
        }
        return t.isWhole ? t : nil
    }

    /// The side panel goes by the words. Anything else gets a row, at the bottom.
    private func adding(_ tile: EditorPart) -> EditorTiles? {
        var ways: [EditorTiles] = []
        func join(_ row: Int) {
            var t = self
            t.rows[row].tiles.append(tile)
            ways.append(t)
        }
        func own(_ at: Int) {
            var t = self
            t.open(at, [tile], inside: false)
            ways.append(t)
        }
        if tile == .inspector, let words = row(of: .words) { join(words); own(words + 1) } else { own(rows.count) }
        rows.indices.reversed().forEach(join)
        return ways.first { $0.isSound }
    }

    func row(of tile: EditorPart) -> Int? { rows.firstIndex { $0.tiles.contains(tile) } }
}

// MARK: Changing it

extension EditorTiles {
    /// Where a dragged part can land.
    enum Drop: Hashable {
        /// In the row of this part, before or after it.
        case beside(EditorPart, leading: Bool)
        /// In a row of its own, over or under the row of this part.
        case row(EditorPart, above: Bool)
        /// At the side of these rows, as high as they are.
        case edge(leading: Bool, first: Int, last: Int)
    }

    /// What the grip's menu does.
    enum Act: String, CaseIterable {
        case left = "Move Left", right = "Move Right", up = "Move Up", down = "Move Down"
        case full = "Full Width", half = "Half", third = "Third", small = "Small"
        case tall = "Full Height", two = "Two Rows High"

        static let moves: [Act] = [.left, .right, .up, .down], widths: [Act] = [.full, .half, .third, .small], heights: [Act] = [.tall, .two]
    }

    /// A new row. `inside`: the part beside the rows gets longer with it.
    private mutating func open(_ at: Int, _ tiles: [EditorPart], inside: Bool) {
        rows.insert(Row(tiles: tiles), at: at)
        guard var b = beside else { return }
        if inside || at > b.first && at <= b.last { b.last += 1 } else if at <= b.first { b.first += 1; b.last += 1 }
        beside = b
    }

    private mutating func close(_ row: Int) {
        rows.remove(at: row)
        guard var b = beside else { return }
        if row < b.first { b.first -= 1; b.last -= 1 } else if row <= b.last { b.last -= 1 }
        beside = b
    }

    private mutating func take(_ tile: EditorPart) {
        if beside?.tile == tile { beside = nil }
        if let r = row(of: tile) {
            rows[r].tiles.removeAll { $0 == tile }
            if rows[r].tiles.isEmpty { close(r) }
        }
    }

    /// The others in the row share it evenly from now on.
    private mutating func split(_ row: Int, but tile: EditorPart? = nil) {
        rows[row].even = true
        for t in rows[row].tiles where t != tile && sizes[t] != .small { sizes[t] = nil }
    }

    /// A part beside only one row is just a part of that row. Then nil if there is no room for it all.
    /// A side panel that is closed is in nobody's way: it moves to where there is room.
    private func settled(_ shown: Set<EditorPart>) -> EditorTiles? {
        var t = self
        if let b = t.beside, b.first >= b.last {
            t.beside = nil
            guard t.rows.indices.contains(b.first) else { return nil }
            t.rows[b.first].tiles.insert(b.tile, at: b.leading ? 0 : t.rows[b.first].tiles.count)
            t.split(b.first)
        }
        if t.isWhole { return t }
        guard !shown.contains(.inspector) else { return nil }
        t.take(.inspector)
        if let b = t.beside, b.first >= b.last { return nil }
        guard let more = t.adding(.inspector), more.isWhole else { return nil }
        return more
    }

    /// The layout with this part moved there. nil: there is no room, or nothing would change.
    func moved(_ tile: EditorPart, to drop: Drop, shown: Set<EditorPart>) -> EditorTiles? {
        var t = self
        let from = row(of: tile)
        switch drop {
        case let .beside(target, leading):
            guard target != tile, let to = row(of: target) else { return nil }
            t.take(tile)
            guard let r = t.row(of: target), let at = t.rows[r].tiles.firstIndex(of: target) else { return nil }
            t.rows[r].tiles.insert(tile, at: leading ? at : at + 1)
            if from != to {
                if sizes[tile] != .small { t.sizes[tile] = nil }
                t.split(r, but: tile)
            }
        case let .row(target, above):
            guard target != tile else { return nil }
            t.take(tile)
            if let b = t.beside, b.tile == target { t.open(above ? b.first : b.last + 1, [tile], inside: false) } else {
                guard let r = t.row(of: target) else { return nil }
                t.open(above ? r : r + 1, [tile], inside: t.isBeside(r))
            }
            if sizes[tile] != .small { t.sizes[tile] = nil }
        case let .edge(leading, first, last):
            guard rows.indices.contains(first), rows.indices.contains(last), first < last else { return nil }
            // The same rows, also when taking the part out closes one of them.
            let kept = (first...last).compactMap { rows[$0].tiles.first { $0 != tile } }
            t.take(tile)
            guard t.beside == nil else { return nil }
            let at = kept.compactMap(t.row)
            guard let a = at.min(), let b = at.max(), a < b else { return nil }
            t.beside = Beside(tile: tile, leading: leading, first: a, last: b)
            if beside?.tile != tile, sizes[tile] != .small { t.sizes[tile] = nil }
        }
        return t.settled(shown).flatMap { $0 == self ? nil : $0 }
    }

    /// The rows someone can see now.
    private func seen(_ shown: Set<EditorPart>) -> [Int] { rows.indices.filter { r in rows[r].tiles.contains(where: shown.contains) } }

    /// What the menu's choice makes of it. nil: it can't be done here, or it is so already.
    func doing(_ act: Act, _ tile: EditorPart, shown: Set<EditorPart>) -> EditorTiles? {
        if let b = beside, b.tile == tile { return doingBeside(act, b, shown) }
        guard let r = row(of: tile), let i = rows[r].tiles.firstIndex(of: tile) else { return nil }
        let seen = seen(shown), at = seen.firstIndex(of: r) ?? 0
        let mates = rows[r].tiles.filter { $0 != tile && shown.contains($0) }
        let above = at > 0 ? seen[at - 1] : nil, below = at + 1 < seen.count ? seen[at + 1] : nil
        var t = self
        switch act {
        case .left:
            guard let next = rows[r].tiles[..<i].last(where: shown.contains) else { return nil }
            return moved(tile, to: .beside(next, leading: true), shown: shown)
        case .right:
            guard let next = rows[r].tiles[(i + 1)...].first(where: shown.contains) else { return nil }
            return moved(tile, to: .beside(next, leading: false), shown: shown)
        case .up, .down:
            let up = act == .up, next = up ? above : below
            if let mate = mates.first {
                if let own = moved(tile, to: .row(mate, above: up), shown: shown) { return own }
                return next.flatMap { rows[$0].tiles.last(where: shown.contains) }.flatMap { moved(tile, to: .beside($0, leading: false), shown: shown) }
            }
            guard let next else { return nil }
            t.rows.swapAt(r, next)
            return t.settled(shown)
        case .full:
            if mates.isEmpty {
                guard sizes[tile] != nil else { return nil }
                t.sizes[tile] = nil
                return t
            }
            return onItsOwn(tile, at: r, shown)
        case .half, .third:
            let share = act == .half ? 0.5 : 1.0 / 3
            if mates.isEmpty {
                // Beside what is in the next row.
                let next = [below.map { ($0, true) }, above.map { ($0, false) }].compactMap { $0 }
                for (row, leading) in next {
                    let line = rows[row].tiles.filter(shown.contains)
                    guard let by = leading ? line.first : line.last, var new = moved(tile, to: .beside(by, leading: leading), shown: shown), let r = new.row(of: tile) else { continue }
                    new.split(r)
                    new.sizes[tile] = .share(share)
                    return new
                }
                return nil
            }
            t.split(r)
            t.sizes[tile] = .share(share)
            return t == self ? nil : t
        case .small:
            t.sizes[tile] = sizes[tile] == .small ? nil : .small
            return t
        case .tall, .two:
            let leading = i * 2 < rows[r].tiles.count - 1 || rows[r].tiles.count == 1 && tile == .words
            if act == .tall { return moved(tile, to: .edge(leading: leading, first: 0, last: rows.count - 1), shown: shown) }
            guard rows.count == Self.most else { return nil }
            let first = min(r, 1)
            guard let new = moved(tile, to: .edge(leading: leading, first: first, last: first + 1), shown: shown), new.rows.count == Self.most else { return nil }
            return new
        }
    }

    private func doingBeside(_ act: Act, _ b: Beside, _ shown: Set<EditorPart>) -> EditorTiles? {
        var t = self
        switch act {
        case .left, .right:
            guard b.leading == (act == .right) else { return nil }
            t.beside?.leading.toggle()
        case .up, .down: return nil
        case .full:
            t.take(b.tile)
            t.sizes[b.tile] = nil
            t.open(b.first, [b.tile], inside: false)
            return t.merged(keeping: b.first, shown)
        case .half: t.sizes[b.tile] = .share(0.5)
        case .third: t.sizes[b.tile] = .share(1.0 / 3)
        case .small: t.sizes[b.tile] = sizes[b.tile] == .small ? nil : .small
        case .tall, .two:
            let all = b.first == 0 && b.last == rows.count - 1
            if act == .tall, !all { t.beside?.first = 0; t.beside?.last = rows.count - 1 } else if act == .two, all, rows.count == Self.most { t.beside?.last = 1 } else {
                // Off again: into the first of its rows, or a row of its own.
                t.take(b.tile)
                if sizes[b.tile] != .small { t.sizes[b.tile] = nil }
                t.rows[b.first].tiles.insert(b.tile, at: b.leading ? 0 : t.rows[b.first].tiles.count)
                t.split(b.first, but: b.tile)
                return t.settled(shown)
            }
            return t.settled(shown)
        }
        return t == self ? nil : t
    }

    /// Gives it a row, right where it was. With three rows there already, the ones it leaves join the row next to them.
    private func onItsOwn(_ tile: EditorPart, at r: Int, _ shown: Set<EditorPart>) -> EditorTiles? {
        var t = self
        t.take(tile)
        t.sizes[tile] = nil
        t.open(r, [tile], inside: isBeside(r))
        return t.merged(keeping: r, shown)
    }

    /// Two rows become one when there are too many, but never the one to keep.
    private func merged(keeping r: Int, _ shown: Set<EditorPart>) -> EditorTiles? {
        if rows.count <= Self.most { return settled(shown) }
        let pairs = rows.indices.dropLast().filter { $0 != r && $0 + 1 != r }
        // The nearest first.
        for a in pairs.sorted(by: { abs($0 - r) < abs($1 - r) }) {
            var t = self
            t.rows[a].tiles += t.rows[a + 1].tiles
            t.rows[a + 1].tiles = []
            t.close(a + 1)
            t.split(a)
            if let done = t.settled(shown) { return done }
        }
        return nil
    }

    /// Which of the menu's choices it is now, for the ticks.
    func isNow(_ act: Act, _ tile: EditorPart, shown: Set<EditorPart>) -> Bool {
        let size = sizes[tile]
        if act == .small { return size == .small }
        if let b = beside, b.tile == tile {
            switch act {
            case .tall: return b.first == 0 && b.last == rows.count - 1
            case .two: return !(b.first == 0 && b.last == rows.count - 1)
            case .half: return size == .share(0.5)
            case .third: return size == .share(1.0 / 3)
            default: return false
            }
        }
        guard size != .small, let r = row(of: tile) else { return false }
        let line = rows[r].tiles.filter(shown.contains), n = line.count + (isBeside(r) ? 1 : 0)
        let equal = rows[r].even && !isBeside(r) && line.allSatisfy { sizes[$0] == nil }
        switch act {
        case .full: return n == 1
        case .half: return n > 1 && size == .share(0.5) || equal && n == 2
        case .third: return n > 1 && size == .share(1.0 / 3) || equal && n == 3
        default: return false
        }
    }
}

// MARK: The sums

extension EditorTiles {
    /// What there is to lay it out in.
    struct Room: Equatable {
        /// Everything under the header.
        var size: CGSize
        var gap = 12.0, fit = 1.0
        /// All of them, but for a side panel that is closed.
        var shown: Set<EditorPart> = Set(EditorPart.allCases)
        /// The side panel has nothing selected, so in little room the words stay in front of it.
        var waits = false
    }

    /// A bar between two parts, to drag.
    enum Handle: Hashable {
        /// Between two parts of a row.
        case across(EditorPart, EditorPart)
        /// Between the part beside the rows and the rows.
        case beside
        /// Over or under the timeline: how high its rows are.
        case timeline(above: Bool)
        /// Between two rows that share the height.
        case rows(Int, Int)

        var upright: Bool {
            switch self {
            case .across, .beside: return true
            case .timeline, .rows: return false
            }
        }
    }

    struct Plan: Equatable {
        var frames: [EditorPart: CGRect] = [:]
        /// It is behind the side panel, or the side panel behind the words, for as long as there is no room for both.
        var covered: EditorPart?
        /// Each lies in the gap it is about.
        var handles: [Handle: CGRect] = [:]
        /// Every row someone can see, with what is beside it left out.
        var rows: [Int: CGRect] = [:]
        /// The timeline or the tools where they don't choose their own height: beside a part that takes any.
        var fills: Set<EditorPart> = []
    }

    /// Beside a tall picture there is no room for the words and the side panel both in less than this. Then they take turns.
    static let both = 560.0

    /// Never more than there is. Those under their least get it, from the ones that have more.
    private static func settle(_ values: [Double], _ least: [Double], _ total: Double) -> [Double] {
        let need = least.reduce(0, +)
        guard total > need else { return least.map { max($0 * total / max(need, 1), 0) } }
        let up = zip(values, least).map { max($0, $1) }, over = up.reduce(0, +) - total, slack = zip(up, least).map { $0 - $1 }.reduce(0, +)
        guard over > 0, slack > 0 else { return up }
        return zip(up, least).map { $0 - ($0 - $1) * over / slack }
    }

    /// The width it has until someone changes it. nil: it takes what is left.
    private func usual(_ tile: EditorPart, _ row: Int, _ width: Double, _ fit: Double) -> Double? {
        if rows[row].even { return nil }
        switch tile {
        case .words: return max(250, 380 * fit)
        case .inspector: return isBeside(row) ? min(340, width * 0.44) : max(EditorColumns.least, 320 * fit)
        case .picture, .timeline, .tools: return nil
        }
    }

    /// Who takes what is left in the row.
    private func filler(_ tiles: [EditorPart], _ fixed: (EditorPart) -> Bool) -> EditorPart? {
        let order = EditorPart.fillers.filter(tiles.contains)
        return order.first { !fixed($0) } ?? order.first { sizes[$0] != .small } ?? order.first
    }

    private func isFixed(_ tile: EditorPart, _ row: Int) -> Bool { sizes[tile] != nil || usual(tile, row, 1000, 1) != nil }

    private func widths(_ tiles: [EditorPart], _ row: Int, _ width: Double, _ room: Room) -> [Double] {
        guard tiles.count > 1 else { return tiles.map { _ in width } }
        let free = width - room.gap * Double(tiles.count - 1)
        var out: [Double?] = tiles.map { tile in
            switch sizes[tile] {
            case nil: return usual(tile, row, width, room.fit)
            case .small?: return tile.small.width
            case let .share(s)?: return free * s
            case let .points(p)?: return max(p, min(EditorColumns.least, tile.small.width))
            }
        }
        if tiles.allSatisfy({ sizes[$0] == .small }) { out = tiles.map { _ in nil } }
        if !out.contains(where: { $0 == nil }), let last = filler(tiles, { isFixed($0, row) }), let i = tiles.firstIndex(of: last) { out[i] = nil }
        let left = out.filter { $0 == nil }.count
        // The words never take more than half. What else was dragged leaves room for the rest.
        if let i = tiles.firstIndex(of: .words), let w = out[i], sizes[.words] != .small { out[i] = min(w, width / 2) }
        for (i, tile) in tiles.enumerated() where tile != .words {
            guard case .points? = sizes[tile], let w = out[i] else { continue }
            let others = out.enumerated().reduce(0.0) { $0 + ($1.offset == i ? 0 : $1.element ?? 0) }
            out[i] = max(min(EditorColumns.least, tile.small.width), min(w, free - others - EditorColumns.rest * Double(left)))
        }
        let taken: Double = out.compactMap { $0 }.reduce(0, +), rest = (free - taken) / Double(max(left, 1))
        return Self.settle(out.map { $0 ?? rest }, tiles.map { Double($0.least.width) }, free)
    }

    /// How wide the part beside the rows is.
    private func besideWidth(_ b: Beside, _ seen: [Int], _ room: Room) -> Double {
        let w = Double(room.size.width), h = Double(room.size.height), free = w - room.gap, column = max(240, 400 * room.fit)
        let wide: Double
        switch sizes[b.tile] {
        case nil:
            switch b.tile {
            // As tall as there is room for, with the play bar under it, so a big window has a big picture.
            case .picture: wide = min(max(column, (h - 56) * 9 / 16), w * (column < 300 ? 0.5 : 0.4))
            case .words: wide = max(250, 380 * room.fit)
            case .inspector: wide = max(EditorColumns.least, 320 * room.fit)
            case .timeline: wide = free * 0.5
            case .tools: wide = max(b.tile.small.width, 240 * room.fit)
            }
        case .small?: wide = b.tile.small.width
        case let .share(s)?: wide = free * s
        case let .points(p)?: wide = min(max(p, min(EditorColumns.least, b.tile.small.width)), w * 0.6)
        }
        let need = seen.filter { isBeside($0) }.map { r -> Double in
            let tiles = rows[r].tiles.filter(room.shown.contains)
            if Set(tiles) == [.words, .inspector] { return EditorPart.words.least.width }
            return tiles.map(\.least.width).reduce(0, +) + room.gap * Double(tiles.count - 1)
        }.max() ?? 0
        return Self.settle([wide, free - wide], [b.tile.least.width, need], free)[0]
    }

    /// How wide each part is. It doesn't depend on how high anything is.
    func widths(in room: Room) -> [EditorPart: Double] {
        lines(room).reduce(into: [:]) { out, line in for (tile, _, w) in line.tiles { out[tile] = w } }
            .merging(beside.flatMap { room.shown.contains($0.tile) ? [$0.tile: besideWidth($0, seen(room.shown), room)] : nil } ?? [:]) { $1 }
    }

    private struct Line { var row: Int, x: Double, width: Double, tiles: [(tile: EditorPart, x: Double, width: Double)], covered: EditorPart? }

    private func lines(_ room: Room) -> [Line] {
        let seen = seen(room.shown), w = Double(room.size.width)
        let stands = beside.flatMap { room.shown.contains($0.tile) ? $0 : nil }, wide = stands.map { besideWidth($0, seen, room) } ?? 0
        return seen.map { r in
            let by = stands != nil && isBeside(r), width = by ? w - wide - room.gap : w
            var x = by && stands?.leading == true ? wide + room.gap : 0
            let tiles = rows[r].tiles.filter(room.shown.contains)
            if by, Set(tiles) == [.words, .inspector], width < Self.both {
                return Line(row: r, x: x, width: width, tiles: tiles.map { ($0, x, width) }, covered: room.waits ? .inspector : .words)
            }
            let start = x
            let placed = zip(tiles, widths(tiles, r, width, room)).map { tile, w -> (tile: EditorPart, x: Double, width: Double) in
                defer { x += w + room.gap }
                return (tile, x, w)
            }
            return Line(row: r, x: start, width: width, tiles: placed, covered: nil)
        }
    }

    /// Rows that are as high as what is in them. The others share what is left.
    private func hugging(_ lines: [Line], _ shown: Set<EditorPart>) -> [Bool] {
        var hugs = lines.map { l in l.tiles.allSatisfy { $0.tile.hugs || sizes[$0.tile] == .small } }
        // Something takes the rest: the picture before the words.
        if !hugs.contains(false) {
            let best = [EditorPart.picture, .words, .inspector].compactMap { t in lines.firstIndex { $0.tiles.contains { $0.tile == t } } }.first
            hugs[best ?? hugs.count - 1] = false
        }
        // And one of the rows beside a part does.
        if let b = beside, shown.contains(b.tile), let last = lines.lastIndex(where: { isBeside($0.row) }), !lines.indices.contains(where: { isBeside(lines[$0].row) && !hugs[$0] }) { hugs[last] = false }
        return hugs
    }

    /// Where everything goes. `natural`: how high a part is by itself at this width, asked only for those that hug.
    ///
    /// When there isn't room for it all, the rows that share the height give it up first, down to their least. Then the timeline, then the tools: what is in them scrolls.
    /// In less than that, everything gets smaller by the same part. Nothing ever lies over something else.
    func plan(in room: Room, natural: (EditorPart, Double) -> Double) -> Plan {
        let lines = lines(room), h = Double(room.size.height), w = Double(room.size.width)
        guard !lines.isEmpty else { return Plan() }
        let hugs = hugging(lines, room.shown), free = h - room.gap * Double(lines.count - 1)
        func low(_ tile: EditorPart) -> Double { sizes[tile] == .small && tile.hugs ? min(tile.least.height, tile.small.height) : tile.least.height }
        var least = lines.map { l in l.tiles.map { low($0.tile) }.max() ?? 0 }
        var heights = zip(lines, hugs).map { l, hug -> Double in
            guard hug else { return 0 }
            return l.tiles.map { t in t.tile.hugs ? sizes[t.tile] == .small ? min(natural(t.tile, t.width), t.tile.small.height) : natural(t.tile, t.width) : t.tile.small.height }.max() ?? 0
        }
        for i in lines.indices where hugs[i] { least[i] = min(least[i], heights[i]) }
        // The part beside the rows needs its least too.
        if let b = beside, room.shown.contains(b.tile) {
            let there = lines.indices.filter { isBeside(lines[$0].row) }, has = there.map { least[$0] }.reduce(0, +) + room.gap * Double(max(there.count - 1, 0))
            if has < b.tile.least.height, let grows = there.first(where: { !hugs[$0] }) { least[grows] += b.tile.least.height - has }
        }
        if least.reduce(0, +) >= free { heights = Self.settle(least, least, free) } else {
            let grow = lines.indices.filter { !hugs[$0] }, floor = grow.map { least[$0] }.reduce(0, +)
            var left = free - heights.reduce(0, +)
            if left < floor {
                for tile in [EditorPart.timeline, .tools, .words] {
                    for i in lines.indices where hugs[i] && left < floor && (tile == .words || lines[i].tiles.contains { $0.tile == tile }) {
                        let give = min(floor - left, heights[i] - least[i])
                        heights[i] -= give
                        left += give
                    }
                }
            }
            let shares = grow.map { i in rows[lines[i].row].height ?? (lines[i].tiles.contains { $0.tile == .picture } ? 1.4 : 1) }, sum = shares.reduce(0, +)
            for (i, v) in zip(grow, Self.settle(shares.map { left * $0 / sum }, grow.map { least[$0] }, left)) { heights[i] = v }
        }

        var plan = Plan(), y = 0.0
        for (i, l) in lines.enumerated() {
            for t in l.tiles { plan.frames[t.tile] = CGRect(x: t.x, y: y, width: t.width, height: heights[i]) }
            plan.rows[l.row] = CGRect(x: l.x, y: y, width: l.width, height: heights[i])
            if !hugs[i] { plan.fills.formUnion(l.tiles.map(\.tile).filter(\.hugs)) }
            if let c = l.covered { plan.covered = c } else {
                for (a, b) in zip(l.tiles, l.tiles.dropFirst()) { plan.handles[.across(a.tile, b.tile)] = CGRect(x: a.x + a.width, y: y, width: room.gap, height: heights[i]) }
            }
            if i + 1 < lines.count, let handle = handle(lines[i], lines[i + 1], hugs[i], hugs[i + 1]) {
                let same = isBeside(l.row) && isBeside(lines[i + 1].row) || beside.map { !room.shown.contains($0.tile) } ?? false
                plan.handles[handle] = CGRect(x: same ? l.x : 0, y: y + heights[i], width: same ? l.width : w, height: room.gap)
            }
            y += heights[i] + room.gap
        }
        if let b = beside, room.shown.contains(b.tile) {
            let there = lines.compactMap { isBeside($0.row) ? plan.rows[$0.row] : nil }
            if let top = there.first, let end = there.last {
                let wide = w - top.width - room.gap, high = end.maxY - top.minY
                if b.tile.hugs { plan.fills.insert(b.tile) }
                plan.frames[b.tile] = CGRect(x: b.leading ? 0 : top.width + room.gap, y: top.minY, width: wide, height: high)
                plan.handles[.beside] = CGRect(x: b.leading ? wide : top.width, y: top.minY, width: room.gap, height: high)
            }
        }
        return plan
    }

    /// The timeline is as high as someone made it, so a handle next to it is about that. Two rows that share the height trade it.
    private func handle(_ a: Line, _ b: Line, _ aHugs: Bool, _ bHugs: Bool) -> Handle? {
        func isTimeline(_ l: Line, _ hugs: Bool) -> Bool { hugs && sizes[.timeline] != .small && l.tiles.contains { $0.tile == .timeline } }
        if isTimeline(b, bHugs) { return .timeline(above: true) }
        if isTimeline(a, aHugs) { return aHugs && bHugs ? nil : .timeline(above: false) }
        return aHugs || bHugs ? nil : .rows(a.row, b.row)
    }
}

// MARK: The handles

extension EditorTiles {
    /// After a handle was dragged this far, from where everything was as the drag began. Only the two parts beside the handle change.
    func resized(_ handle: Handle, by: Double, from plan: Plan, shown: Set<EditorPart>) -> EditorTiles {
        var t = self
        func low(_ tile: EditorPart) -> Double { min(EditorColumns.least, max(tile.least.width, tile.small.width)) }
        switch handle {
        case let .across(a, b):
            guard let r = row(of: a), let wa = plan.frames[a]?.width, let wb = plan.frames[b]?.width else { return self }
            let line = rows[r].tiles.filter(shown.contains), rest = filler(line, { isFixed($0, r) })
            var by = by
            // With neither of them taking what is left, one gets what the other gives.
            if a != rest, b != rest { by = min(max(by, low(a) - wa), max(wb - low(b), 0)) }
            if a != rest { t.sizes[a] = .points(max(low(a), wa + by).rounded()) }
            if b != rest { t.sizes[b] = .points(max(low(b), wb - by).rounded()) }
            for c in line where c != a && c != b && c != rest && !isFixed(c, r) { if let w = plan.frames[c]?.width { t.sizes[c] = .points(w.rounded()) } }
        case .beside:
            guard let b = beside, let w = plan.frames[b.tile]?.width else { return self }
            t.sizes[b.tile] = .points(max(low(b.tile), w + (b.leading ? by : -by)).rounded())
        case let .rows(a, b):
            guard let ha = plan.rows[a]?.height, let hb = plan.rows[b]?.height else { return self }
            func low(_ r: Int) -> Double { rows[r].tiles.filter(shown.contains).map { Double($0.least.height) }.max() ?? 0 }
            let by = min(max(by, min(low(a) - ha, 0)), max(hb - low(b), 0))
            for r in rows.indices { if let h = plan.rows[r]?.height { t.rows[r].height = h } }
            t.rows[a].height = ha + by
            t.rows[b].height = hb - by
        case .timeline: break
        }
        return t
    }

    /// Double-clicked: the usual size again.
    func usualSize(_ handle: Handle) -> EditorTiles {
        var t = self
        switch handle {
        case let .across(a, b): for tile in [a, b] { if case .points? = sizes[tile] { t.sizes[tile] = nil } }
        case .beside: if let b = beside { t.sizes[b.tile] = nil }
        case .rows: for r in rows.indices { t.rows[r].height = nil }
        case .timeline: break
        }
        return t
    }
}

// MARK: Where a drag lands

extension EditorTiles {
    /// The nearest place that has room for it. nil over itself, and where nothing would change.
    func drop(_ tile: EditorPart, at p: CGPoint, plan: Plan, in room: Room) -> Drop? {
        let w = Double(room.size.width), g = room.gap
        // The very sides of the editor are for as high as the rows, or as two of them when it is where those meet.
        if p.x < 20 || p.x > w - 20, let edge = edge(tile, leading: p.x < w / 2, y: p.y, plan, room) { return edge }
        guard let (over, frame) = plan.frames.first(where: { $0.key != plan.covered && $0.value.insetBy(dx: -g / 2 - 0.5, dy: -g / 2 - 0.5).contains(p) }), over != tile, frame.width > 0, frame.height > 0 else { return nil }
        let u = (p.x - frame.minX) / frame.width, v = (p.y - frame.minY) / frame.height
        let ways: [(Double, Drop)] = [(u, .beside(over, leading: true)), (1 - u, .beside(over, leading: false)), (v, .row(over, above: true)), (1 - v, .row(over, above: false))]
        return ways.sorted { $0.0 < $1.0 }.map(\.1).first { moved(tile, to: $0, shown: room.shown) != nil }
    }

    private func edge(_ tile: EditorPart, leading: Bool, y: Double, _ plan: Plan, _ room: Room) -> Drop? {
        var ways: [Drop] = []
        for (a, b) in zip(rows.indices, rows.indices.dropFirst()) where rows.count == Self.most {
            if let r = plan.rows[a], abs(y - (r.maxY + room.gap / 2)) < 36 { ways.append(.edge(leading: leading, first: a, last: b)) }
        }
        ways.append(.edge(leading: leading, first: 0, last: rows.count - 1))
        return ways.first { moved(tile, to: $0, shown: room.shown) != nil }
    }

    /// The bar that says so. It lies in the gap, or beside the parts, and never on one.
    func mark(_ drop: Drop, plan: Plan, in room: Room) -> CGRect {
        let g = room.gap, w = Double(room.size.width)
        switch drop {
        case let .beside(t, leading):
            guard let f = plan.frames[t] else { return .zero }
            return CGRect(x: leading ? f.minX - g : f.maxX, y: f.minY, width: g, height: f.height)
        case let .row(t, above):
            var line = plan.frames[t] ?? .zero
            if beside?.tile == t { line = CGRect(x: 0, y: line.minY, width: w, height: line.height) } else if let r = row(of: t), let f = plan.rows[r] { line = f }
            return CGRect(x: line.minX, y: above ? line.minY - g : line.maxY, width: line.width, height: g)
        case let .edge(leading, first, last):
            let there = (first...last).compactMap { plan.rows[$0] }, top = there.map(\.minY).min() ?? 0, end = there.map(\.maxY).max() ?? 0
            return CGRect(x: leading ? -g : w, y: top, width: g, height: end - top)
        }
    }
}

extension EditorTiles {
    /// Where the map under the mouse goes: near it, inside the editor, and never over the picture. There is room next to the picture in every layout.
    static func aside(_ card: CGSize, near p: CGPoint, picture: CGRect?, in size: CGSize) -> CGRect {
        func inside(_ x: Double, _ y: Double) -> CGRect { CGRect(x: min(max(x, 0), max(size.width - card.width, 0)), y: min(max(y, 0), max(size.height - card.height, 0)), width: card.width, height: card.height) }
        let first = inside(p.x + 16, p.y + 16)
        guard let picture, first.intersects(picture) else { return first }
        return [inside(picture.minX - card.width, first.minY), inside(picture.maxX, first.minY), inside(first.minX, picture.minY - card.height), inside(first.minX, picture.maxY)]
            .filter { !$0.intersects(picture) }.min { hypot($0.midX - p.x, $0.midY - p.y) < hypot($1.midX - p.x, $1.midY - p.y) } ?? first
    }
}

// MARK: Kept from take to take

/// One layout for wide videos and one for tall ones, in the app's settings.
enum EditorTileStore {
    static func key(tall: Bool) -> String { tall ? "editorTilesTall" : "editorTilesWide" }

    private struct Saved: Codable { var version = 1, tiles: EditorTiles }

    /// What was saved. The usual layout, with the widths someone dragged, when nothing was or it can't be read.
    static func load(tall: Bool, _ defaults: UserDefaults = .standard) -> EditorTiles {
        if let text = defaults.string(forKey: key(tall: tall)), let saved = try? JSONDecoder().decode(Saved.self, from: Data(text.utf8)), let whole = saved.tiles.completed { return whole }
        var t = EditorTiles.usual(tall: tall)
        for (tile, key) in widths(tall: tall) { if let w = EditorColumns.picked(key, defaults) { t.sizes[tile] = .points(w) } }
        return t
    }

    /// The widths that have been saved since before parts could move. The recorder's view of a take uses them too.
    private static func widths(tall: Bool) -> [EditorPart: String] {
        tall ? [.picture: EditorColumns.tall, .inspector: EditorColumns.panel] : [.words: EditorColumns.words, .inspector: EditorColumns.panel]
    }

    static func save(_ tiles: EditorTiles, tall: Bool, _ defaults: UserDefaults = .standard) {
        let old = widths(tall: tall)
        let plain = tiles.isArranged(like: .usual(tall: tall)) && tiles.sizes.allSatisfy { tile, size in
            if case .points = size { return old[tile] != nil }
            return false
        }
        if plain {
            for (tile, key) in old { if case let .points(w)? = tiles.sizes[tile] { defaults.set(w, forKey: key) } else { defaults.set(0.0, forKey: key) } }
            defaults.removeObject(forKey: key(tall: tall))
        } else if let data = try? JSONEncoder().encode(Saved(tiles: tiles)) {
            defaults.set(String(decoding: data, as: UTF8.self), forKey: key(tall: tall))
        }
    }

    /// Everything in its first place, at its usual size.
    static func reset(tall: Bool, _ defaults: UserDefaults = .standard) {
        ([key(tall: tall), "timelineSize"] + widths(tall: tall).values).forEach { defaults.removeObject(forKey: $0) }
    }
}
