import Document
import Foundation

package extension Timeline {
    func layer(_ id: String) -> Layer? { layers?.first { $0.id == id } }

    /// One of the kinds this version knows, by start.
    func layers(_ kind: Layer.Kind) -> [Layer] { (layers ?? []).filter { $0.kind == kind && $0.isUsable }.sorted { ($0.start, $0.end) < ($1.start, $1.end) } }

    /// Where something has to lie in the recording to show for `seconds` from `t`, whatever is cut there. At the very end, where it would hardly show, it starts earlier.
    /// `pieces`: what plays. nil: nothing does.
    func place(for seconds: Double, from t: Double, _ pieces: [Piece]) -> Range? {
        var plays: [Range] = []
        for p in pieces.filter({ $0.fill?.isHere != true && $0.span.length > 0 }).map(\.span).sorted(by: { $0.start < $1.start }) {
            if let last = plays.last, p.start <= last.end { plays[plays.count - 1].end = max(last.end, p.end) } else { plays.append(p) }
        }
        guard seconds > 0, let first = plays.first, let last = plays.last else { return nil }
        var left = seconds, start: Double?, end = t
        for p in plays where p.end > t && left > 0 {
            let a = max(p.start, t), n = min(p.end - a, left)
            if start == nil { start = a }
            (end, left) = (a + n, left - n)
        }
        if let start, seconds - left >= min(seconds, 1) - 0.001 { return .init(start: start, end: end) }
        (left, end) = (seconds, first.start)
        for p in plays.reversed() where left > 0 {
            let n = min(p.length, left)
            (end, left) = (p.end - n, left - n)
        }
        return .init(start: end, end: last.end)
    }

    // MARK: Changing

    mutating func addLayer(_ layer: Layer) { layers = (layers ?? []) + [layer] }

    mutating func changeLayer(_ id: String, _ body: (inout Layer) -> Void) {
        guard let i = layers?.firstIndex(where: { $0.id == id }) else { return }
        body(&layers![i])
        layers![i].id = id
    }

    /// Starts at `t`, as long as it was.
    mutating func moveLayer(_ id: String, to t: Double, in length: Double) {
        changeLayer(id) {
            let n = min($0.length, length)
            $0.start = min(max(0, t), max(0, length - n))
            $0.end = $0.start + n
        }
    }

    /// Moves one end. B-roll keeps showing the same moment at the same time, so a later start also starts later in its clip.
    mutating func trimLayer(_ id: String, start: Bool, to t: Double, in length: Double) {
        changeLayer(id) {
            if start {
                var new = min(max(0, t), $0.end - Layer.shortest)
                if $0.kind == .broll {
                    new = max(new, $0.start - $0.from)  // its clip has nothing before its first frame
                    $0.from += new - $0.start
                }
                $0.start = new
            } else {
                $0.end = max(min(length, t), $0.start + Layer.shortest)
            }
        }
    }

    /// Shows another part of the clip, for the same time. `clip`: how long the clip is, when that is known.
    mutating func slideLayer(_ id: String, from: Double, clip: Double? = nil) {
        changeLayer(id) { l in l.from = max(0, min(from, clip.map { max(0, $0 - l.length) } ?? from)) }
    }

    /// A copy right after it, or over it at the end. It is the person's: undoing the job leaves it.
    mutating func duplicateLayer(_ id: String, in length: Double) -> String? {
        guard var copy = layer(id) else { return nil }
        let asset = copy.asset
        copy.id = UUID().uuidString
        copy.by = Layer.you
        (copy.goesOn, copy.whole) = (nil, nil)
        // Its file is still the job's.
        if let asset { copy.asset = asset }
        let n = copy.length
        copy.start = max(0, min(copy.end, length - n))
        copy.end = copy.start + n
        addLayer(copy)
        return copy.id
    }

    /// Out of the picture, or back. A sound stays as it is.
    mutating func hideLayers(_ ids: Set<String>, _ hidden: Bool) {
        for i in (layers ?? []).indices where ids.contains(layers![i].id) && layers![i].canHide { layers![i].isHidden = hidden }
    }

    mutating func removeLayers(_ ids: Set<String>) { layers?.removeAll { ids.contains($0.id) } }

    /// Everything one job added that is still there. The notes its layers took the place of come back.
    mutating func removeLayers(by job: String) {
        for note in (layers ?? []).filter({ $0.by == job }).compactMap(\.answered) where !(notes ?? []).contains(where: { $0.id == note.id }) { addNote(note) }
        layers?.removeAll { $0.by == job }
    }

    /// Adds a job's layers. A note one of them was made for has done its work, and would cover it: the layer keeps it, and it leaves the picture.
    mutating func addLayers(_ new: [Layer]) {
        let old = notes ?? [], done = Set(new.compactMap(\.note))
        layers = (layers ?? []) + new.map { l in
            var l = l
            l.answered = old.first { $0.id == l.note }
            return l
        }
        for n in old where done.contains(n.id) { removeNote(n.id) }
    }

    /// Who added layers, the person first, then jobs in the order their first layer comes.
    var layerOwners: [(by: String, layers: [Layer])] {
        let all = (layers ?? []).sorted { $0.start < $1.start }
        var order: [String] = []
        for l in all where !order.contains(l.by) { order.append(l.by) }
        return order.sorted { a, _ in a == Layer.you }.map { by in (by, all.filter { $0.by == by }) }
    }
}

package extension Layer.Box {
    static let smallest = 0.04

    /// Its middle stays on the picture, so it can always be caught again.
    private func kept() -> Self {
        var b = self
        b.x = min(max(x + width / 2, 0), 1) - width / 2
        b.y = min(max(y + height / 2, 0), 1) - height / 2
        return b
    }

    func moved(_ dx: Double, _ dy: Double) -> Self {
        var b = self
        b.x += dx
        b.y += dy
        return b.kept()
    }

    /// Something `width` by `height`, in its own shape, at most half as wide and half as tall as the picture, around a point and whole inside it.
    static func half(_ size: CGSize, in picture: CGSize, x: Double, y: Double) -> Self {
        guard size.width > 0, size.height > 0, picture.width > 0, picture.height > 0 else { return .init(x: 0.25, y: 0.25, width: 0.5, height: 0.5) }
        let k = min(0.5 * picture.width / size.width, 0.5 * picture.height / size.height)
        let w = size.width * k / picture.width, h = size.height * k / picture.height
        return .init(x: min(max(x - w / 2, 0), 1 - w), y: min(max(y - h / 2, 0), 1 - h), width: w, height: h)
    }

    /// As wide as `width`, around its own middle, in the same shape.
    func scaled(to width: Double) -> Self {
        guard self.width > 0, height > 0 else { return self }
        let k = max(width, Self.smallest) / self.width
        return .init(x: x + self.width * (1 - k) / 2, y: y + height * (1 - k) / 2, width: self.width * k, height: height * k)
    }

    /// A corner (0 or 1 across, 0 or 1 down) dragged to a place. The corner across from it stays, and so does the shape.
    func resized(corner gx: Double, _ gy: Double, to px: Double, _ py: Double) -> Self {
        guard width > 0, height > 0 else { return self }
        let fx = gx == 0 ? x + width : x, fy = gy == 0 ? y + height : y
        let k = max((gx == 0 ? fx - px : px - fx) / width, (gy == 0 ? fy - py : py - fy) / height, Self.smallest / min(width, height))
        let w = width * k, h = height * k
        return .init(x: gx == 0 ? fx - w : fx, y: gy == 0 ? fy - h : fy, width: w, height: h)
    }
}
