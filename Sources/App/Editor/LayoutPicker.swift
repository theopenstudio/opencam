import Document
import Editing
import SwiftUI

/// A moment on the Layout row.
struct LayoutSpot: Identifiable, Equatable {
    let time: Double, x: Double
    var id: Double { time }
}

/// The ways to lay out a moment of the take, for a right-click and the Picture menu.
struct LayoutChoicesMenu: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        let groups = edit.layoutChoices(at: time)
        ForEach(groups.indices, id: \.self) { i in
            if i > 0 { Divider() }
            ForEach(groups[i]) { choice in
                Toggle(choice.title, isOn: Binding(get: { choice.on }, set: { _ in if !choice.on { edit.lay(choice, at: time) } }))
            }
        }
        if let on = edit.fills(at: time) {
            Divider()
            Toggle("Fill", isOn: Binding(get: { on }, set: { _ in edit.toggleFill(at: time) }))
        }
        ForEach(edit.screenSides(at: time), id: \.side) { one in Toggle(one.title, isOn: Binding(get: { one.on }, set: { _ in edit.putScreen(one.side, at: time) })) }
    }
}

/// The same, as pictures, over the Layout row. Stays open, so ways can be tried.
struct LayoutPicker: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        let groups = edit.layoutChoices(at: time), shape = edit.frameSize, has = edit.cards(at: time)
        VStack(alignment: .leading, spacing: 12) {
            KitLabel("Layout")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 10), count: 4), alignment: .leading, spacing: 10) {
                ForEach(groups.prefix(2).flatMap { $0 }) { choice in
                    Button { edit.lay(choice, at: time) } label: {
                        VStack(spacing: 5) {
                            LayoutSketch(scene: choice.scene, has: has, frame: shape)
                                .frame(width: 96, height: 60)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(choice.on ? Color.accentColor : .clear, lineWidth: 2).padding(-3))
                            Text(choice.title).font(.system(size: 11)).multilineTextAlignment(.center).lineLimit(2).frame(height: 28, alignment: .top)
                        }
                        .frame(width: 104)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(choice.on ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                ForEach(groups.dropFirst(2).flatMap { $0 }) { choice in Button(choice.title) { edit.lay(choice, at: time) }.buttonStyle(.pill) }
                if let on = edit.fills(at: time) { Button("Fill") { edit.toggleFill(at: time) }.buttonStyle(.pill(on: on)).howTo("Fill") }
                ForEach(edit.screenSides(at: time), id: \.side) { one in Button(one.title) { edit.putScreen(one.side, at: time) }.buttonStyle(.pill(on: one.on)).howTo("Screen menu") }
            }
        }
        .focusable(false)
        .padding(16)
    }
}

/// A small drawing of a layout, from the same sums as the real one.
struct LayoutSketch: View {
    let scene: SceneLayout, has: [CardSource], frame: CGSize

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
            let shape = frame.width > 0 ? frame : CGSize(width: 16, height: 9), k = min(size.width / shape.width, size.height / shape.height)
            let f = CGSize(width: shape.width * k, height: shape.height * k)
            c.translateBy(x: (size.width - f.width) / 2, y: (size.height - f.height) / 2)
            c.clip(to: Path(roundedRect: CGRect(origin: .zero, size: f), cornerRadius: 4))
            c.fill(Path(CGRect(origin: .zero, size: f)), with: .color(.white.opacity(0.14)))
            let camera = CGSize(width: 16, height: 9)
            var boxes: [(CardSource, CGRect)]
            if scene.arrangement != nil {
                boxes = scene.places(in: f) { has.contains($0) ? camera : nil }.map { ($0.source, $0.box) }
            } else {
                let p = scene.place(in: f, camera: camera, screen: camera)
                boxes = [(.me, p.camera)]
                if let r = p.screen { boxes.insert((.screen(0), r), at: scene.mode == .overlay ? 1 : 0) }
            }
            for (source, box) in boxes {
                let r = box.insetBy(dx: 1, dy: 1)
                c.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(Self.color(source).opacity(0.9)))
                if r.height > 12 {
                    let icon = source.isScreen ? "display" : "person.fill"
                    c.draw(Text(Image(systemName: icon)).font(.system(size: min(r.height * 0.45, 16))).foregroundColor(.white), at: CGPoint(x: r.intersection(CGRect(origin: .zero, size: f)).midX, y: r.midY))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The ways to lay out what is live, in the Studio.
struct LiveLayoutItems: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        let groups = LayoutChoices.all(scene.scene, has: scene.sources, scene.frame)
        ForEach(groups.indices, id: \.self) { i in
            if i > 0 { Divider() }
            ForEach(groups[i]) { choice in Toggle(choice.title, isOn: Binding(get: { choice.on }, set: { _ in scene.use(choice.scene) })) }
        }
    }
}
