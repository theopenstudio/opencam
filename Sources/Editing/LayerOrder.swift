import Document
import Foundation

/// Where a layer goes among the others that lie over the picture.
package enum Restack: CaseIterable, Sendable {
    case forward, backward, front, back

    package var title: String {
        switch self {
        case .forward: "Bring Forward"
        case .backward: "Send Backward"
        case .front: "Bring to Front"
        case .back: "Send to Back"
        }
    }
}

package extension Timeline {
    /// B-roll, pictures, graphics and captions, the one drawn first at the front of the list and the one on top at the end.
    func stack() -> [Layer] {
        let placed = (layers ?? []).enumerated().filter { $0.element.isUsable && $0.element.kind?.isPlaced == true }
        return placed.sorted { a, b in
            (a.element.depth, a.element.start, a.element.end, a.offset) < (b.element.depth, b.element.start, b.element.end, b.offset)
        }.map(\.element)
    }

    /// Zooms and the placed layers that show at `t`, the one drawn first at the front of the list, as the preview and the export draw them.
    func paintOrder(at t: Double) -> [Layer] {
        let shown = (layers ?? []).enumerated().filter { item in
            let l = item.element
            return l.isUsable && !l.isHidden && t >= l.start && t < l.end && (l.kind?.isPlaced == true || l.kind == .zoom)
        }
        return shown.sorted { a, b in (a.element.depth, a.offset) < (b.element.depth, b.offset) }.map(\.element)
    }

    /// Whether `restack` would change anything.
    func canRestack(_ id: String, _ move: Restack) -> Bool {
        var copy = self
        return copy.restack(id, move)
    }

    /// Moves a layer up or down among the ones it shares the picture with. Forward and Backward pass the next layer that shows at the same time as it,
    /// since passing one that can't be seen with it would change nothing. Front and Back pass them all.
    /// Then every placed layer is given its own place, so what the preview and the export draw is what was picked.
    @discardableResult mutating func restack(_ id: String, _ move: Restack) -> Bool {
        var all = stack()
        guard let i = all.firstIndex(where: { $0.id == id }) else { return false }
        let one = all[i]
        let to: Int
        switch move {
        case .forward:
            guard let j = all[(i + 1)...].firstIndex(where: { $0.overlaps(one) && !$0.isHidden }) else { return false }
            to = j
        case .backward:
            guard let j = all[..<i].lastIndex(where: { $0.overlaps(one) && !$0.isHidden }) else { return false }
            to = j
        case .front:
            guard i < all.count - 1 else { return false }
            to = all.count - 1
        case .back:
            guard i > 0 else { return false }
            to = 0
        }
        all.remove(at: i)
        all.insert(one, at: to)
        // Each place is at least where its kind goes by itself, so a layer added later still lands as it always did: new B-roll under the captions, not over them.
        var under = -Double.infinity
        for layer in all {
            let place = max(layer.kindDepth, under + 1)
            under = place
            if layer.z != place { changeLayer(layer.id) { $0.z = place } }
        }
        return true
    }

    // MARK: Captions

    /// A caption cut in two before word `word`, at `time` in the recording. The first part keeps its id and its start, and ends at `time`. The second starts there, with a new id,
    /// and has the rest of the words. Both keep the look, the place and who added them. Only the words and the times change: the recording and the clip's file are not touched.
    /// nil: it can't be cut there.
    @discardableResult mutating func splitCaption(_ id: String, before word: Int, at time: Double) -> (first: String, second: String)? {
        guard let i = layers?.firstIndex(where: { $0.id == id }), let l = layers?[i], l.kind == .caption, l.isUsable, l.length >= 2 * Layer.shortest,
              let words = l.words, let cut = CaptionSplit.split(words, before: word), time.isFinite else { return nil }
        let t = min(max(time, l.start + Layer.shortest), l.end - Layer.shortest)
        var first = l, second = l
        first.words = cut.first
        first.end = t
        second.id = UUID().uuidString
        second.words = cut.second
        second.start = t
        second.enter = .cut
        // What it was made for stays with the first part, so taking a job back brings the note back once.
        second.answered = nil
        second.note = nil
        layers?[i] = first
        layers?.insert(second, at: i + 1)
        return (first.id, second.id)
    }

    /// A caption without word `word`. The caption's other words stay, and so does its time. Its only word can't be left out: delete the caption.
    @discardableResult mutating func removeCaptionWord(_ id: String, word: Int) -> Bool {
        guard let l = layer(id), l.kind == .caption, let words = l.words, let new = CaptionSplit.removing(words, word: word) else { return false }
        changeLayer(id) { $0.words = new }
        return true
    }
}
