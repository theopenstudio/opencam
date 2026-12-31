import Document
import Editing
import SwiftUI

/// Your face and the screen on the editor's picture, to select, move and crop.
struct CardLayer: View {
    @ObservedObject var edit: EditorModel
    /// Not the real playhead while playing: nothing here moves with it then.
    @ObservedObject var watched: Playhead

    var body: some View {
        GeometryReader { geo in
            let seen = LayerOnPicture.video(edit.frameSize, in: geo.size)
            if seen.width > 1, !edit.playing, edit.blurTool == nil, edit.typing == nil, let stage = edit.cardStage {
                CardsOnPicture(scene: stage.scene, frame: stage.frame, video: BlurLayer.inside(stage.area, of: LayerOnPicture.zoomed(seen, edit.timeline, at: edit.head.recorded)), seen: seen,
                               sizes: stage.sizes, mirrored: stage.mirrored, fixed: stage.fixed, ofScreen: edit.take.ofScreen, picked: edit.pickedCard, cropping: $edit.cropping,
                               pick: { edit.pickCard($0) }, change: { edit.changeCards(done: $0, $1) }, hide: { edit.hideCard($0) }, whole: { await edit.cardPicture($0) }, twice: { p in
                    guard p.x >= 0, p.y >= 0, p.x <= 1, p.y <= 1 else { return }
                    edit.addNote(x: p.x, y: p.y, playing: false)
                }, sourceName: { edit.sourceName($0) })
            }
        }
    }
}

/// What shows where the playhead is: the row of layouts Record has, and what a change is for.
struct EditorLayoutBar: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var head: Playhead

    var body: some View {
        if let stage = edit.cardStage {
            let choices = edit.layoutChoices(at: head.recorded)
            HStack(spacing: 8) {
                LayoutRow(sources: edit.cards(at: head.recorded), current: stage.scene, shape: edit.frame, frame: edit.frameSize, camera: stage.sizes[.me] ?? CGSize(width: 16, height: 9),
                          screen: stage.sizes[.screen(0)].map { stage.scene.visible($0).size } ?? CGSize(width: 16, height: 9), keys: edit.podcast || !edit.hasSecondCamera,
                          ofScreen: edit.take.ofScreen, offered: choices, pick: edit.pickLayout)
                .environment(\.screenShapes, edit.screenShapes(at: head.recorded)).environment(\.filmedKinds, edit.filmedKinds)
                .frame(maxWidth: .infinity, alignment: .leading)
                SourceFocusPill(edit: edit, time: head.recorded)
                PillMenu { LayoutPartMenu(edit: edit, time: head.recorded, scene: stage.scene) } face: { Text("This part") }
                    .fixedSize().focusable(false).howTo("Layout for a part or the whole take")
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .glass(20)
        }
    }

}

/// The same in one menu, where there is no room for the row.
struct EditorLayoutMenu: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var head: Playhead

    var body: some View {
        if edit.cardStage != nil {
            PillMenu { EditorLayoutItems(edit: edit, head: head) } face: { Text("View") }
                .fixedSize().focusable(false).howTo("Layout for a part or the whole take")
        }
    }
}

/// What is in that menu.
struct EditorLayoutItems: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var head: Playhead

    var body: some View {
        if let stage = edit.cardStage {
            ForEach(edit.layoutChoices(at: head.recorded)) { choice in
                Toggle(choice.menuTitle, isOn: Binding(get: { choice.on }, set: { _ in edit.pickLayout(choice) }))
            }
            SourceFocusMenu(edit: edit, time: head.recorded)
            Divider()
            LayoutPartMenu(edit: edit, time: head.recorded, scene: stage.scene)
        }
    }
}

struct SourceFocusPill: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        let sources = edit.focusableSources(at: time), active = edit.focusedPart(at: time)
        if sources.count > 1 || active != nil {
            PillMenu {
                SourceFocusItems(edit: edit, time: time, sources: sources, active: active)
            } face: {
                Image(systemName: "viewfinder")
                Text(active.map { edit.sourceName($0.source) } ?? "Sources")
                    .lineLimit(1).frame(maxWidth: 96)
            }
            .fixedSize().focusable(false).howTo("Focus a source")
            .accessibilityLabel(active.map { "Focused source, \(edit.sourceName($0.source))" } ?? "Focus a source")
        }
    }
}

struct SourceFocusMenu: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        let sources = edit.focusableSources(at: time), active = edit.focusedPart(at: time)
        if sources.count > 1 || active != nil {
            Menu(active.map { edit.sourceName($0.source) } ?? "Focus Source") {
                SourceFocusItems(edit: edit, time: time, sources: sources, active: active)
            }
        }
    }
}

private struct SourceFocusItems: View {
    @ObservedObject var edit: EditorModel
    let time: Double, sources: [CardSource], active: EditorModel.SourceFocus?

    var body: some View {
        ForEach(sources, id: \.self) { source in
            Toggle(edit.sourceName(source), isOn: Binding(get: { active?.source == source }, set: { on in
                if on { edit.focusSource(source, at: time) }
            }))
        }
        if active != nil {
            Divider()
            Button("Restore Layout") { edit.restoreSources(at: time) }
        }
    }
}

private struct LayoutPartMenu: View {
    @ObservedObject var edit: EditorModel
    let time: Double, scene: SceneLayout

    var body: some View {
        let t = time
        MonitorItems(edit: edit, time: t)
        if edit.hasSeveral || edit.filmed(at: t) != nil { Divider() }
        Button("Use for the Whole Take") { edit.layoutForAll() }
        Button("Split View Here") { edit.splitScreen() }.disabled(!edit.canSplitScreen).howTo("Split")
        if edit.canJoinScreen(at: t) { Button("Join with the Part Before") { edit.joinScreen(at: t) } }
        Divider()
        if edit.canSwap(at: t) { Button("Swap Sides") { edit.swapSides(at: t) } }
        if let on = edit.fills(at: t) { Toggle("Fill", isOn: Binding(get: { on }, set: { _ in edit.toggleFill(at: t) })) }
        if let gaps = edit.gaps(at: t) { Toggle("Margins", isOn: Binding(get: { gaps }, set: { _ in edit.toggleGaps(at: t) })) }
        if let faces = edit.faces(at: t) { Menu("Faces") { FaceChoices(shape: faces) { edit.setFaces($0, at: t) } } }
        if edit.canBack(at: t) { Menu("Background") { BackgroundChoices(edit: edit, time: t) } }
        Button("Reset Places") { edit.changeCards(done: "Reset Places") { $0.reset() } }.disabled(!scene.isPlaced)
        Divider()
        LayoutChangesPicker(edit: edit)
    }
}
