import Document
import Editing
import SwiftUI

/// Over the picture: what is on it now, to click, drag and resize.
struct LayerOnPicture: View {
    @ObservedObject var edit: EditorModel
    /// Not the real playhead while playing: nothing here moves with it then.
    @ObservedObject var watched: Playhead

    var body: some View {
        GeometryReader { geo in
            let v = Self.video(edit.frameSize, in: geo.size), t = edit.head.recorded
            if v.width > 1, !edit.original, !edit.playing, edit.blurTool == nil, edit.timeline.pictureOn {
                ZStack(alignment: .topLeading) {
                    // The one drawn on top is last, so a click goes to what is seen.
                    ForEach(edit.timeline.paintOrder(at: t), id: \.id) { l in
                        if l.kind == .zoom { zoom(l, v) } else { placed(l, v) }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .coordinateSpace(name: "layers")
            }
        }
    }

    /// Where the video shows, in a space of this size.
    static func video(_ frame: CGSize, in size: CGSize) -> CGRect {
        guard frame.width > 0, frame.height > 0 else { return .zero }
        let k = min(size.width / frame.width, size.height / frame.height), w = frame.width * k, h = frame.height * k
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    @ViewBuilder private func placed(_ l: Layer, _ v: CGRect) -> some View {
        let on = edit.selection == .layer(l.id), b = l.box, color = l.kind?.color ?? .white
        let r = CGRect(x: v.minX + b.x * v.width, y: v.minY + b.y * v.height, width: b.width * v.width, height: b.height * v.height)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.001)).overlay(Rectangle().strokeBorder(color, lineWidth: 2).opacity(on ? 1 : 0))
                .frame(width: max(r.width, 1), height: max(r.height, 1)).offset(x: r.minX, y: r.minY)
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("layers"))
                    .onChanged { g in
                        if !on { edit.selection = .layer(l.id) }
                        edit.dragLayer(l.id) { $0.changeLayer(l.id) { $0.box = $0.box.moved(g.translation.width / v.width, g.translation.height / v.height) } }
                    }
                    .onEnded { _ in edit.endDrag("Move \(l.kind?.title ?? "Layer")") })
                .onTapGesture { edit.selectLayer(l.id) }
                .contextMenu { LayerMenu(edit: edit, id: l.id) }
                .pointer(.move)
                // Over the whole picture it would take every click, so it's picked on the strip or in the words.
                .allowsHitTesting(!l.isWhole)
                .accessibilityLabel("\(l.kind?.title ?? "Layer"), \(l.label)")
            if on {
                ForEach(0..<4, id: \.self) { i in dot(l, (Double(i % 2), Double(i / 2)), r, v) }
            }
        }
    }

    private func dot(_ l: Layer, _ c: (Double, Double), _ r: CGRect, _ v: CGRect) -> some View {
        // Kept inside, so the corners of one over the whole picture can be caught.
        let x = min(max(r.minX + c.0 * r.width, v.minX + 7), v.maxX - 7), y = min(max(r.minY + c.1 * r.height, v.minY + 7), v.maxY - 7)
        return Circle().fill(.white).frame(width: 10, height: 10).shadow(radius: 2)
            .frame(width: 20, height: 20).contentShape(Rectangle()).pointer(.resize(c.0, c.1))
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("layers"))
                .onChanged { g in
                    edit.dragLayer(l.id) { $0.changeLayer(l.id) { $0.box = $0.box.resized(corner: c.0, c.1, to: (g.location.x - v.minX) / v.width, (g.location.y - v.minY) / v.height) } }
                }
                .onEnded { _ in edit.endDrag("Resize \(l.kind?.title ?? "Layer")") })
            .position(x: x, y: y)
    }

    /// Drag the picture itself to choose what a zoom is on.
    @ViewBuilder private func zoom(_ l: Layer, _ v: CGRect) -> some View {
        if edit.selection == .layer(l.id) {
            Rectangle().fill(.white.opacity(0.001)).overlay(Rectangle().strokeBorder(Layer.Kind.zoom.color, lineWidth: 2))
                .frame(width: v.width, height: v.height).offset(x: v.minX, y: v.minY)
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("layers"))
                    .onChanged { g in
                        edit.dragLayer(l.id) { $0.changeLayer(l.id) { z in
                            let half = 0.5 / max(z.amount, 1)
                            z.x = min(max(min(max(z.x, half), 1 - half) - g.translation.width / v.width / z.amount, half), 1 - half)
                            z.y = min(max(min(max(z.y, half), 1 - half) - g.translation.height / v.height / z.amount, half), 1 - half)
                        } }
                    }
                    .onEnded { _ in edit.endDrag("Move Zoom") })
                .onTapGesture { edit.clearSelection() }
                .pointer(.move)
                .contextMenu { LayerMenu(edit: edit, id: l.id) }
        }
    }

    /// Where the picture without its zoom would be, so what is drawn on it is in its place while it's zoomed.
    static func zoomed(_ v: CGRect, _ t: Timeline, at time: Double) -> CGRect {
        var v = v
        for l in t.layers(.zoom) where time >= l.start && time < l.end && l.amount > 1 {
            let half = 0.5 / l.amount, x = min(max(l.x, half), 1 - half) - half, y = min(max(l.y, half), 1 - half) - half
            v = CGRect(x: v.minX - x * l.amount * v.width, y: v.minY - y * l.amount * v.height, width: v.width * l.amount, height: v.height * l.amount)
        }
        return v
    }
}
