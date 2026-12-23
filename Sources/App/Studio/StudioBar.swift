import Document
import Editing
import SwiftUI

/// The layouts that fit who is in the room, one click each, with the key that does the same.
struct LayoutStrip: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        let shape = scene.isTall ? CGSize(width: 9, height: 16) : CGSize(width: 16, height: 9)
        HStack(spacing: 4) {
            ForEach(LayoutChoices.quick(scene.scene, has: scene.sources, scene.frame), id: \.key) { one in
                Button { scene.use(one.choice.scene) } label: {
                    HStack(spacing: 5) {
                        LayoutSketch(scene: one.choice.scene, has: scene.sources, frame: shape).frame(width: scene.isTall ? 13 : 36, height: 20)
                        Text("\(one.key)").font(.kit(.tag)).monospacedDigit()
                    }
                    .padding(.horizontal, 6).frame(height: 28)
                    .plate(Kit.Corner.small, on: one.choice.on)
                    .overlay(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).strokeBorder(one.choice.on ? .white.opacity(0.7) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).focusable(false)
                .howTo("Layouts on one key", "\(one.choice.title). Press \(one.key).")
                .accessibilityLabel(one.choice.title).accessibilityAddTraits(one.choice.on ? .isSelected : [])
            }
        }
    }
}

/// Everything about the shared screen, live. Only there while one is shared.
struct ScreenMenu: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        let fills = LayoutChoices.canFill(scene.scene), sides = LayoutChoices.sides(scene.scene, tall: scene.isTall)
        PillMenu {
            Button("Change Screen...") { scene.chooseScreen() }
            Divider()
            Toggle("Fit: Show All of It", isOn: Binding(get: { !scene.fill }, set: { _ in scene.fill = false })).disabled(!fills)
            Toggle("Fill: Cover Its Place", isOn: Binding(get: { scene.fill }, set: { _ in scene.fill = true })).disabled(!fills)
            if !sides.isEmpty {
                Divider()
                ForEach(sides, id: \.side) { one in Toggle(one.title, isOn: Binding(get: { one.on }, set: { _ in scene.put(one.side) })) }
            }
            Divider()
            if let size = scene.recorded { Text("Recorded at \(Int(size.width))x\(Int(size.height))") }
            Button("Stop Sharing") { scene.screen.stop() }
        } face: {
            Image(systemName: "display")
            Text("Screen")
        }
        .fixedSize().howTo("Screen menu")
    }
}

/// What the bottom row keeps out of the way: marks with keys of their own, the script's place, and starting over.
struct StudioMore: View {
    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    @State private var panel = MarkSettings.Panel.cutIn
    @State private var shown = false

    var body: some View {
        Menu {
            Button("Cut In  (I)") { model.markIn() }.disabled(!model.isTaking)
            Button("Cut Out  (O)") { model.markOut() }.disabled(!model.isTaking || !model.cutting)
            Button("Back Line  (B)") { model.back() }.disabled(prompter.script == nil)
            Menu("How Far They Go") {
                Button("Cut In...") { open(.cutIn) }
                Button("Cut Out...") { open(.cutOut) }
                Button("Back Line...") { open(.back) }
                Button("Scrap...") { open(.scrap) }
            }
            Divider()
            Button("Script: Beside, Over or Off  (T)") { model.nextLayout() }
            if model.isTaking, model.over == nil {
                Divider()
                Button("Restart  (Cmd R)") { model.cancelTake(startOver: true) }
                Button("Cancel Recording  (Cmd Delete)", role: .destructive) { model.cancelTake() }
            }
        } label: { ControlFace(title: "More", key: "", icon: "ellipsis") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).focusable(false)
            .howTo("The bottom row in the Studio")
            .popover(isPresented: $shown, arrowEdge: .top) { MarkSettingsView(settings: model.markSettings, panel: panel).kitSheet() }
    }

    private func open(_ one: MarkSettings.Panel) {
        panel = one
        shown = true
    }
}
