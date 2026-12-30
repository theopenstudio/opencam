import Document
import Editing
import SwiftUI

/// Under the timeline: one row for each kind of layer the take has, in the same time as the rows above.
struct LayerStrip: View {
    @ObservedObject var edit: EditorModel
    @Environment(\.fit) private var fit
    @Environment(\.tile) private var tile
    private static let gap = 3.0

    /// One row, and how many show before they scroll. The words need the room in a smaller window.
    private static func rows(_ fit: Double) -> (height: Double, most: Int) { (fit < 0.8 ? 18 : 22, fit < 0.8 ? 2 : fit < 0.95 ? 3 : 6) }

    /// How high it is, with the gap over it. 0 without layers.
    @MainActor static func height(_ edit: EditorModel, _ fit: Double, gap over: Double) -> Double {
        let kinds = kinds(edit.timeline).count, (row, most) = rows(fit)
        return kinds == 0 || edit.original ? 0 : Double(min(kinds, most)) * (row + gap) - gap + over
    }

    static func kinds(_ t: Timeline) -> [Layer.Kind] {
        let there = Set((t.layers ?? []).filter(\.isUsable).compactMap(\.kind))
        return Layer.Kind.allCases.filter(there.contains)
    }

    var body: some View {
        let kinds = Self.kinds(edit.timeline)
        if !kinds.isEmpty, !edit.original {
            let (row, most) = Self.rows(fit)
            let all = Double(kinds.count) * (row + Self.gap) - Self.gap, shown = Double(min(kinds.count, most)) * (row + Self.gap) - Self.gap
            ScrollViewReader { reader in
            ScrollView(.vertical, showsIndicators: kinds.count > most) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: Self.gap) {
                        ForEach(kinds, id: \.self) { kind in
                            LayerRowName(edit: edit, kind: kind, slim: tile.slim, size: fit < 0.8 ? 11 : 12, height: row).id(kind)
                        }
                    }
                    .frame(width: tile.slim ? EditTimeline.iconsWidth : max(116, 140 * fit), alignment: tile.slim ? .center : .leading)
                    .howTo("Layers")
                    GeometryReader { geo in
                        let per = max(edit.span, 0.1) / edit.zoom / max(geo.size.width, 1)
                        ZStack(alignment: .topLeading) {
                            VStack(spacing: Self.gap) {
                                ForEach(kinds, id: \.self) { kind in LayerRow(edit: edit, kind: kind, per: per, height: row, width: geo.size.width) }
                            }
                            HeadLine(head: edit.head, axis: edit.axis, left: edit.left, perPoint: per).allowsHitTesting(false)
                        }
                        .clipped()
                        .modifier(DropOnTime(edit: edit, perPoint: per))
                    }
                    // As wide as the red plus beside the rows above, so the times line up.
                    Color.clear.frame(width: 30)
                }
                .frame(height: all)
            }
            .frame(height: shown)
            .scrollDisabled(kinds.count <= most)
            .onAppear { if let kind = edit.selectedLayer?.kind { reader.scrollTo(kind) } }
            .onChange(of: edit.selectedLayer?.kind) { _, kind in if let kind { reader.scrollTo(kind) } }
            }
        }
    }
}

/// The name of a row, with its eye: there under the mouse, and for as long as the row is hidden.
struct LayerRowName: View {
    @ObservedObject var edit: EditorModel
    let kind: Layer.Kind
    let slim: Bool, size: Double, height: Double
    @State var hovered = false

    var body: some View {
        let all = edit.timeline.layers(kind), can = all.contains(where: \.canHide), off = can && all.allSatisfy(\.isHidden)
        let eye = can && (hovered || off)
        let tip = "\(off ? "Show" : "Hide") \(kind.row)"
        HStack(spacing: 4) {
            if !slim {
                Text(kind.row).font(.system(size: size)).lineLimit(1).foregroundStyle(off ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary))
                Spacer(minLength: 0)
            } else if !eye {
                Circle().fill(kind.color).frame(width: 9, height: 9)
            }
            if eye {
                Button { edit.hideRow(kind, !off) } label: {
                    Image(systemName: off ? "eye.slash" : "eye").font(.system(size: size)).frame(width: 20, height: height).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).help(off ? "\(tip). They are not in the video now." : "\(tip). They stay on the timeline.")
                .howTo("Hide on the timeline")
            }
        }
        .frame(maxWidth: .infinity, alignment: slim ? .center : .leading)
        .frame(height: height)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .contextMenu { LayerRowMenu(edit: edit, kind: kind) }
        .help(slim ? kind.row : "")
        .accessibilityElement().accessibilityLabel(off ? "\(kind.row), hidden" : kind.row)
        .accessibilityAction(named: tip) { if can { edit.hideRow(kind, !off) } }
    }
}

private struct LayerRow: View {
    @ObservedObject var edit: EditorModel
    let kind: Layer.Kind
    let per: Double, height: Double, width: Double
    /// The layer being dragged, and where its start and end were on the timeline.
    @State private var held: (id: String, start: Double, end: Double)?
    /// Where the mouse last was on a bar, in the timeline's time, for Split Here.
    @State private var pointed: Double?

    var body: some View {
        let axis = edit.axis
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.05)).contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { p in edit.clearSelection(); edit.seek(edit.recorded(at: edit.left + p.x * per)) }
                .contextMenu { LayerRowMenu(edit: edit, kind: kind) }
            ForEach(edit.timeline.layers(kind), id: \.id) { l in
                // Also where the part it's on was copied to.
                ForEach(Array(edit.views(.init(start: l.start, end: l.end), axis).enumerated()), id: \.offset) { _, r in
                    let x = (r.start - edit.left) / per, w = max(r.length / per, 6)
                    if x < width, x + w > 0 { bar(l, w, axis, from: r.start).offset(x: x) }
                }
                .zIndex(edit.selection == .layer(l.id) ? 1 : 0)
            }
        }
        .frame(height: height)
    }

    private func bar(_ l: Layer, _ w: Double, _ axis: Timeline.Axis, from: Double) -> some View {
        let on = edit.selection == .layer(l.id), shape = RoundedRectangle(cornerRadius: 5, style: .continuous), lost = edit.missing(l) != nil, off = l.isHidden
        return HStack(spacing: 3) {
            if off, w > 16 { Image(systemName: "eye.slash").font(.system(size: 9)).foregroundStyle(on ? Color(Layer.Kind.ink) : .white) }
            if lost { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(on ? Color(Layer.Kind.ink) : Kit.amber) }
            if w > 24 { Text(l.label).font(.system(size: 11, weight: .semibold)).lineLimit(1).foregroundStyle(on ? Color(Layer.Kind.ink) : .white) }
        }
        .padding(.horizontal, on ? 8 : 6)
        .frame(width: w, height: height, alignment: .leading)
        .background(kind.color.opacity(on ? 0.95 : 0.38), in: shape)
        .overlay(shape.strokeBorder(on ? .white : kind.color.opacity(0.75), lineWidth: on ? 2 : 1))
        .overlay { if on, w > 20 { HStack { grip; Spacer(minLength: 0); grip }.padding(.horizontal, 3) } }
        // Hidden: faded, and still there to click, move and show again.
        .opacity(off ? (on ? 0.6 : 0.4) : 1)
        .contentShape(shape)
        .pointer(.move)
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { g in move(l, axis, g.translation.width) { t, v, n in t.moveLayer(l.id, to: v, in: n) } }
            .onEnded { _ in end("Move \(kind.title)") })
        .onTapGesture { edit.selectLayer(l.id) }
        .overlay(alignment: .leading) { edge(l, true, w, axis) }
        .overlay(alignment: .trailing) { edge(l, false, w, axis) }
        .help(lost ? edit.missing(l) ?? "" : off ? "\(l.label), \(l.when). Hidden: not in the video. Right-click to show it." : "\(l.label), \(l.when). Drag to move, drag an end to trim.")
        .onContinuousHover(coordinateSpace: .local) { if case let .active(p) = $0 { pointed = from + p.x * per } }
        .contextMenu { LayerMenu(edit: edit, id: l.id, at: pointed) }
        .accessibilityElement().accessibilityLabel("\(kind.title), \(l.label), \(l.when)\(off ? ", hidden" : "")").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { edit.selectLayer(l.id) }
    }

    private var grip: some View { Capsule().fill(Color(Layer.Kind.ink).opacity(0.6)).frame(width: 2, height: height * 0.45) }

    private func edge(_ l: Layer, _ start: Bool, _ w: Double, _ axis: Timeline.Axis) -> some View {
        Color.clear.frame(width: min(7, w / 3)).contentShape(Rectangle())
            .pointer(.sideways)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { g in
                    if held == nil { edit.selectLayer(l.id) }
                    move(l, axis, g.translation.width, end: !start) { t, v, n in t.trimLayer(l.id, start: start, to: v, in: n) }
                }
                .onEnded { _ in end("Trim \(kind.title)") })
    }

    /// Where its start, or its end, was dragged to, in recording time.
    private func move(_ l: Layer, _ axis: Timeline.Axis, _ dx: Double, end: Bool = false, _ body: @escaping (inout Timeline, Double, Double) -> Void) {
        if held?.id != l.id {
            edit.selectLayer(l.id)
            held = (l.id, axis.view(l.start), axis.view(l.end))
        }
        guard let held else { return }
        let to = edit.recorded(at: min(max((end ? held.end : held.start) + dx * per, 0), axis.total)), n = edit.length
        edit.dragLayer(l.id) { body(&$0, to, n) }
    }

    private func end(_ name: String) {
        held = nil
        edit.endDrag(name)
    }
}
