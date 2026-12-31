import Document
import Editing
import SwiftUI

/// A moment on the View row.
struct LayoutSpot: Identifiable, Equatable {
    let time: Double, x: Double
    var id: Double { time }
}

/// The ways to lay out a moment of the take, for a right-click on the Screen or View row: the same ones, with the same names, as while recording.
struct LayoutChoicesMenu: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        ForEach(edit.layoutChoices(at: time)) { item($0) }
        let more = edit.moreLayouts(at: time)
        if !more.isEmpty { Divider() }
        ForEach(more) { item($0) }
        SourceFocusMenu(edit: edit, time: time)
        MonitorItems(edit: edit, time: time)
        let on = edit.fills(at: time), gaps = edit.gaps(at: time), swaps = edit.canSwap(at: time)
        let faces = edit.faces(at: time)
        if swaps || on != nil || gaps != nil || faces != nil || edit.canBack(at: time) { Divider() }
        if swaps { Button("Swap Sides") { edit.swapSides(at: time) } }
        if let on { Toggle("Fill", isOn: Binding(get: { on }, set: { _ in edit.toggleFill(at: time) })) }
        if let gaps { Toggle("Margins", isOn: Binding(get: { gaps }, set: { _ in edit.toggleGaps(at: time) })) }
        if let faces { Menu("Faces") { FaceChoices(shape: faces) { edit.setFaces($0, at: time) } } }
        if edit.canBack(at: time) { Menu("Background") { BackgroundChoices(edit: edit, time: time) } }
        Divider()
        LayoutChangesPicker(edit: edit)
    }

    private func item(_ choice: LayoutChoice) -> some View {
        Toggle(choice.menuTitle, isOn: Binding(get: { choice.on }, set: { _ in if !choice.on { edit.lay(choice, at: time) } }))
    }
}

/// What can be behind the tiles of one part: nothing, one of the Studio's pictures, or another one.
struct BackgroundChoices: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        let now = edit.background(at: time), all = edit.studioBackgrounds()
        // The copy in the project begins with the name of the one it was made from.
        let on = now.flatMap { now in all.first { ProjectAssets.name(now) == $0.url.deletingPathExtension().lastPathComponent }?.url }
        Toggle("None", isOn: Binding(get: { now == nil }, set: { _ in if now != nil { edit.setBackground(nil, at: time) } }))
        ForEach(all, id: \.url) { one in Toggle(one.name, isOn: Binding(get: { on == one.url }, set: { _ in if on != one.url { edit.setBackground(one.url, at: time) } })) }
        // One picked here, or one that is off the Studio's list.
        if let now, on == nil { Toggle(UUID(uuidString: ProjectAssets.name(now)) == nil ? ProjectAssets.name(now) : "This picture", isOn: .constant(true)) }
        Divider()
        Button("Choose a Picture...") {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.png, .jpeg, .heic, .gif]
            if panel.runModal() == .OK, let url = panel.url { edit.setBackground(url, at: time) }
        }
    }
}

/// The same, as pictures, over the View row. Stays open, so ways can be tried.
struct LayoutPicker: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        let shape = edit.frameSize, has = edit.cards(at: time)
        VStack(alignment: .leading, spacing: 12) {
            KitLabel("View")
            // Over a screen: the set views. Every other way is under More.
            let views = edit.hasViews(at: time)
            if views { ViewChoices(edit: edit, time: time) }
            else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 10), count: 4), alignment: .leading, spacing: 10) {
                    ForEach(edit.layoutChoices(at: time)) { choice in
                        Button { edit.lay(choice, at: time) } label: {
                            VStack(spacing: 5) {
                                LayoutSketch(scene: choice.scene, has: has, frame: shape, ofScreen: edit.take.ofScreen)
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
            }
            Flow(spacing: 8) {
                SourceFocusPill(edit: edit, time: time)
                if views {
                    PillMenu {
                        ForEach(edit.layoutChoices(at: time) + edit.moreLayouts(at: time)) { choice in
                            Toggle(choice.menuTitle, isOn: Binding(get: { choice.on }, set: { _ in if !choice.on { edit.lay(choice, at: time) } }))
                        }
                    } face: { Text("More views") }
                    .fixedSize()
                } else {
                    ForEach(edit.moreLayouts(at: time)) { choice in Button(choice.title) { edit.lay(choice, at: time) }.buttonStyle(.pill(on: choice.on)) }
                }
                if edit.canSwap(at: time) { Button("Swap sides") { edit.swapSides(at: time) }.buttonStyle(.pill).howTo("Swap sides") }
                if let on = edit.fills(at: time) { Button("Fill") { edit.toggleFill(at: time) }.buttonStyle(.pill(on: on)).howTo("Fill") }
                if let gaps = edit.gaps(at: time) { Button("Margins") { edit.toggleGaps(at: time) }.buttonStyle(.pill(on: gaps)).howTo("Margins") }
                if let faces = edit.faces(at: time) { PillMenu { FaceChoices(shape: faces) { edit.setFaces($0, at: time) } } face: { Text("Faces") }.fixedSize().howTo("Faces") }
                if edit.canBack(at: time) { PillMenu { BackgroundChoices(edit: edit, time: time) } face: { Text("Background") }.fixedSize().howTo("Background") }
            }
        }
        .focusable(false)
        .padding(16)
        .frame(width: 478)
    }
}

private struct FilmedKindsKey: EnvironmentKey { static let defaultValue: [CardSource: FilmedScreen.Kind] = [:] }
private struct ScreenShapesKey: EnvironmentKey { static let defaultValue: [CardSource: CGSize] = [:] }

extension EnvironmentValues {
    /// Which screens are a desk or a board, for the mark on their drawing.
    var filmedKinds: [CardSource: FilmedScreen.Kind] {
        get { self[FilmedKindsKey.self] }
        set { self[FilmedKindsKey.self] = newValue }
    }
    /// The shape of each monitor's picture, where a take has several.
    var screenShapes: [CardSource: CGSize] {
        get { self[ScreenShapesKey.self] }
        set { self[ScreenShapesKey.self] = newValue }
    }
}

/// A small drawing of a layout, from the same sums as the real one.
struct LayoutSketch: View {
    /// `frame`: the shape of the finished picture. `camera` and `screen`: the shapes of what is in it.
    let scene: SceneLayout, has: [CardSource], frame: CGSize
    var camera = CGSize(width: 16, height: 9), screen = CGSize(width: 16, height: 9)
    /// The main picture is a screen, and camera 2 is you.
    var ofScreen = false
    @Environment(\.screenShapes) private var shapes
    @Environment(\.filmedKinds) private var kinds

    private func isScreen(_ s: CardSource) -> Bool { s.isScreen || ofScreen && s == .me }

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
                boxes = scene.places(in: f) { has.contains($0) ? $0.isScreen ? shapes[$0] ?? screen : camera : nil }.map { ($0.source, $0.box, $0.radius > min($0.box.width, $0.box.height) * 0.49) }
            } else {
                let p = scene.place(in: f, camera: camera, screen: screen)
                boxes = [(.me, p.cameraClip ?? p.camera, false)]
                if let r = p.screenClip ?? p.screen { boxes.insert((.screen(0), r, false), at: scene.mode == .overlay ? 1 : 0) }
            }
            for one in boxes {
                let r = one.box.intersection(all).insetBy(dx: 0.75, dy: 0.75)
                let path = Path(roundedRect: r, cornerRadius: one.round ? r.width / 2 : min(3, r.width * 0.15))
                c.fill(path, with: .color(Self.color(ofScreen ? one.source == .me ? .screen(0) : .me : one.source)))
                // So one over the other can be told apart.
                c.stroke(path, with: .color(.black.opacity(0.55)), lineWidth: 0.75)
                // Several monitors have their numbers, so they can be told apart.
                let film = kinds[one.source], number = film == nil && has.filter(\.isScreen).count > 1 ? one.source.screenNumber : nil
                if min(r.width, r.height) > (number == nil ? 9 : 6) {
                    let mark = number.map { Text("\($0 + 1)").bold() } ?? Text(Image(systemName: film?.icon ?? (isScreen(one.source) ? "display" : "person.fill")))
                    c.draw(mark.font(.system(size: min(max(min(r.width, r.height) * (number == nil ? 0.5 : 0.65), number == nil ? 0 : 8), 16))).foregroundColor(.white), at: CGPoint(x: r.midX, y: r.midY))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
