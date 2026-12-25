import Document
import Editing
import SwiftUI

/// The ways to lay out a moment of the take, for a right-click on the Screen row: the same ones, with the same names, as while recording.
struct LayoutChoicesMenu: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        ForEach(edit.layoutChoices(at: time)) { choice in
            Toggle(choice.menuTitle, isOn: Binding(get: { choice.on }, set: { _ in if !choice.on { edit.lay(choice, at: time) } }))
        }
        let on = edit.fills(at: time), gaps = edit.gaps(at: time), swaps = edit.canSwap(at: time)
        if swaps || on != nil || gaps != nil { Divider() }
        if swaps { Button("Swap Sides") { edit.swapSides(at: time) } }
        if let on { Toggle("Fill", isOn: Binding(get: { on }, set: { _ in edit.toggleFill(at: time) })) }
        if let gaps { Toggle("Margins", isOn: Binding(get: { gaps }, set: { _ in edit.toggleGaps(at: time) })) }
        Divider()
        LayoutChangesPicker(edit: edit)
    }
}

/// A small drawing of a layout, from the same sums as the real one.
struct LayoutSketch: View {
    /// `frame`: the shape of the finished picture. `camera` and `screen`: the shapes of what is in it.
    let scene: SceneLayout, has: [CardSource], frame: CGSize
    var camera = CGSize(width: 16, height: 9), screen = CGSize(width: 16, height: 9)

    static func color(_ source: CardSource) -> Color {
        switch source {
        case .me: .blue
        case .camera2: .orange
        case .screen: .teal
        case .guest: .purple
        }
    }

    var body: some View {
        Canvas { c, size in
            let shape = frame.width > 0 && frame.height > 0 ? frame : CGSize(width: 16, height: 9), k = min(size.width / shape.width, size.height / shape.height)
            let f = CGSize(width: shape.width * k, height: shape.height * k), all = CGRect(origin: .zero, size: f)
            c.translateBy(x: (size.width - f.width) / 2, y: (size.height - f.height) / 2)
            c.clip(to: Path(roundedRect: all, cornerRadius: 4))
            c.fill(Path(all), with: .color(.black.opacity(0.45)))
            var boxes: [(source: CardSource, box: CGRect, round: Bool)]
            if scene.arrangement != nil {
                boxes = scene.places(in: f) { has.contains($0) ? $0.isScreen ? screen : camera : nil }.map { ($0.source, $0.box, $0.radius > min($0.box.width, $0.box.height) * 0.49) }
            } else {
                let p = scene.place(in: f, camera: camera, screen: screen)
                boxes = [(.me, p.cameraClip ?? p.camera, false)]
                if let r = p.screenClip ?? p.screen { boxes.insert((.screen(0), r, false), at: scene.mode == .overlay ? 1 : 0) }
            }
            for one in boxes {
                let r = one.box.intersection(all).insetBy(dx: 0.75, dy: 0.75)
                let path = Path(roundedRect: r, cornerRadius: one.round ? r.width / 2 : min(3, r.width * 0.15))
                c.fill(path, with: .color(Self.color(one.source)))
                // So one over the other can be told apart.
                c.stroke(path, with: .color(.black.opacity(0.55)), lineWidth: 0.75)
                if min(r.width, r.height) > 9 {
                    c.draw(Text(Image(systemName: one.source.isScreen ? "display" : "person.fill")).font(.system(size: min(min(r.width, r.height) * 0.5, 16))).foregroundColor(.white), at: CGPoint(x: r.midX, y: r.midY))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
