import SwiftUI

/// Where the parts of Record and of the editor go. One layout for all of them, so the camera picture stays the same view when only its place changes.
struct StageLayout: Layout {
    enum Slot { case top, side, picture, lane, tools }
    enum Kind {
        /// The picture over the bar, the script beside them, the buttons across the bottom.
        case record
        /// The words and the picture side by side, the timeline and the tools across the bottom.
        case wide
        /// A tall picture the full height on the right. The words, the timeline and the tools on the left.
        case tall
        /// The picture is all there is. It makes room for the buttons while they show, and only a script takes room beside it.
        case full

        /// `bar`: where the bar at the top ends, with a gap under it.
        static let over = (widest: 1120.0, below: 24.0, edge: 12.0, bar: 74.0)

        /// What a full picture leaves free above and below it, so nothing lies over it.
        struct Clear: Equatable {
            var top = 0.0, bottom = 0.0
            /// The strip under the picture has the time and what is wrong. With the buttons there, they say it.
            var marks = false
            static let strip = 48.0

            /// `still`: a recording is on, so the picture keeps its place when the bars go.
            /// `notices`: where they end. With none, that is where the bar at the top ends. `buttons`: how high the bars at the bottom reach.
            init(shown: Bool, still: Bool, marks: Bool, notices: Double, buttons: Double) {
                top = shown || still || notices > over.bar + 1 ? max(notices, over.bar) : 0
                bottom = shown || still ? buttons : marks ? Self.strip : 0
                self.marks = marks && !shown
            }
        }
        /// What a script takes of a full picture's width, so it never covers what is recorded.
        /// `picked`: how wide the person dragged what is beside it.
        static func script(_ width: Double, picked: Double? = nil) -> Double {
            picked.map { min(max($0, EditorColumns.least) + 2 * over.edge, width / 2) } ?? min(420, width / 3)
        }
    }

    var kind: Kind, gap = Kit.gap
    /// How wide the side is, or the picture when it's tall.
    var column: Double
    /// The width the person dragged it to. It stays within the window.
    var picked: Double?

    private func frames(_ views: Subviews, _ size: CGSize) -> [(LayoutSubview, CGRect)] {
        func height(_ slot: Slot, _ width: Double) -> Double {
            views.filter { $0[StageSlot.self] == slot }.map { Double($0.sizeThatFits(.init(width: width, height: nil)).height) }.max() ?? 0
        }
        let has = { (slot: Slot) in views.contains { $0[StageSlot.self] == slot } }
        var out: [Slot: CGRect] = [:]
        let w = Double(size.width), h = Double(size.height)
        let side = has(.side) ? kind == .wide ? min(max(picked ?? column, EditorColumns.least), w / 2) : min(picked.map { max($0, EditorColumns.least) } ?? column, w / 2) : 0, rest = side > 0 ? w - side - gap : w
        let topWidth = kind == .record ? rest : w
        let top = has(.top) ? height(.top, topWidth) : 0, y = top > 0 ? top + gap : 0
        out[.top] = CGRect(x: 0, y: 0, width: topWidth, height: top)
        switch kind {
        case .record, .wide:
            let tools = has(.tools) ? height(.tools, w) : 0, bottom = h - (tools > 0 ? tools + gap : 0)
            out[.tools] = CGRect(x: 0, y: h - tools, width: w, height: tools)
            let lane = has(.lane) ? height(.lane, kind == .wide ? w : rest) : 0, middle = max(0, bottom - y - (lane > 0 ? lane + gap : 0))
            if kind == .wide {
                out[.lane] = CGRect(x: 0, y: bottom - lane, width: w, height: lane)
                out[.side] = CGRect(x: 0, y: y, width: side, height: middle)
                out[.picture] = CGRect(x: side > 0 ? side + gap : 0, y: y, width: rest, height: middle)
            } else {
                out[.lane] = CGRect(x: 0, y: bottom - lane, width: rest, height: lane)
                out[.picture] = CGRect(x: 0, y: y, width: rest, height: middle)
                out[.side] = CGRect(x: rest + gap, y: 0, width: side, height: max(0, bottom))
            }
        case .tall:
            // As tall as there is room for, with the play bar under it, so a big window has a big picture.
            let usual = min(max(column, (h - y - 56) * 9 / 16), w * (column < 300 ? 0.5 : 0.4))
            let picture = picked.map { min(max($0, EditorColumns.least), w * 0.6) } ?? usual, left = w - picture - gap
            let tools = has(.tools) ? height(.tools, left) : 0, lane = has(.lane) ? height(.lane, left) : 0
            let bottom = h - (tools > 0 ? tools + gap : 0)
            out[.picture] = CGRect(x: left + gap, y: y, width: picture, height: max(0, h - y))
            out[.tools] = CGRect(x: 0, y: h - tools, width: left, height: tools)
            out[.lane] = CGRect(x: 0, y: bottom - lane, width: left, height: lane)
            out[.side] = CGRect(x: 0, y: y, width: left, height: max(0, bottom - y - (lane > 0 ? lane + gap : 0)))
        case .full:
            let (widest, below, edge, _) = Kind.over, script = has(.side) ? Kind.script(w, picked: picked) : 0, rest = w - script
            let bar = min(widest, max(0, rest - 2 * edge)), x = (rest - bar) / 2
            let tools = has(.tools) ? height(.tools, bar) : 0, name = has(.top) ? height(.top, bar) : 0
            out[.picture] = CGRect(x: 0, y: 0, width: rest, height: h)
            out[.side] = CGRect(x: rest + edge, y: edge, width: max(0, script - 2 * edge), height: max(0, h - 2 * edge))
            out[.tools] = CGRect(x: x, y: h - below - tools, width: bar, height: tools)
            out[.top] = CGRect(x: x, y: h - below - tools - gap - name, width: bar, height: name)
        }
        return views.map { ($0, out[$0[StageSlot.self]] ?? .zero) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1000, height: 700))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in frames(subviews, bounds.size) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }
}

private struct StageSlot: LayoutValueKey { static let defaultValue = StageLayout.Slot.picture }

extension View {
    func stage(_ slot: StageLayout.Slot) -> some View { layoutValue(key: StageSlot.self, value: slot) }
}
