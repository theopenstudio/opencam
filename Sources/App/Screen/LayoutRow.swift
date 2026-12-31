import Document
import Editing
import SwiftUI

/// The layouts that fit what is in the room, as small pictures. One click each, and the first ones' numbers are on the keys 1, 2, 3 and so on.
/// Any room with a live picture can use it: it only needs to know what there is, how it is now, and what to do with a pick.
struct LayoutRow: View {
    let sources: [CardSource], current: SceneLayout, shape: FrameShape
    /// The shape of the finished picture, and of what is in it, so each drawing is like the real one.
    var frame = CGSize(width: 16, height: 9), camera = CGSize(width: 16, height: 9), screen = CGSize(width: 16, height: 9)
    /// The number keys pick them here too.
    var keys = true
    /// On as many lines as it takes, for a place that is narrow and tall.
    var wraps = false
    /// Draw screen recordings with the display as the main picture.
    var ofScreen = false
    // Use the exact choices that the keyboard and menus use. A desk changes the row.
    var offered: [LayoutChoice]?
    let pick: (LayoutChoice) -> Void

    var body: some View {
        let choices = offered ?? LayoutChoices.row(current, has: sources, shape)
        if wraps, !choices.isEmpty {
            Flow(spacing: 5, line: 5) { pictures(choices, 24, 5) }
                .accessibilityElement(children: .contain).accessibilityLabel("Layout")
        } else if !choices.isEmpty {
            // The pictures get smaller first, then the row scrolls. It never gets taller.
            ViewThatFits(in: .horizontal) {
                row(choices, 30, 10)
                row(choices, 22, 5)
                ScrollViewReader { to in
                    ScrollView(.horizontal, showsIndicators: false) { row(choices, 22, 5) }
                        .onAppear { to.scrollTo(choices.first(where: \.on)?.id) }
                        .onChange(of: choices.first(where: \.on)?.id) { _, id in withAnimation(Kit.move) { to.scrollTo(id) } }
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel("Layout")
        }
    }

    private func row(_ choices: [LayoutChoice], _ height: Double, _ side: Double) -> some View {
        HStack(spacing: side / 2) { pictures(choices, height, side) }
    }

    private func pictures(_ choices: [LayoutChoice], _ height: Double, _ side: Double) -> some View {
        let ratio = frame.width > 0 && frame.height > 0 ? frame.width / frame.height : 16.0 / 9
        return ForEach(Array(choices.enumerated()), id: \.element.id) { i, choice in
                Button { pick(choice) } label: {
                    HStack(spacing: 5) {
                        LayoutSketch(scene: choice.scene, has: sources, frame: CGSize(width: ratio, height: 1), camera: camera, screen: screen, ofScreen: ofScreen)
                            .frame(width: height * ratio, height: height)
                        if keys { Text("\(i + 1)").font(.kit(.tag)).monospacedDigit() }
                    }
                    .padding(.horizontal, side).padding(.vertical, 4)
                    .plate(Kit.Corner.small, on: choice.on)
                    .overlay(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).strokeBorder(choice.on ? .white : .clear, lineWidth: 2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).focusable(false).id(choice.id)
                .howTo("Layouts", keys ? "\(choice.title). Press \(i + 1)." : "\(choice.title).")
                .accessibilityLabel(keys ? "\(choice.title), key \(i + 1)" : choice.title).accessibilityAddTraits(choice.on ? .isSelected : [])
            }
    }
}

/// The row for what is live. Nothing at all while there is only you.
struct LiveLayoutRow: View {
    @ObservedObject var scene: SceneModel
    var wraps = false

    var body: some View {
        let frame = scene.picture?.size ?? (scene.frame == .tall ? CGSize(width: 9, height: 16) : CGSize(width: 16, height: 9))
        LayoutRow(sources: scene.sources, current: scene.rowScene, shape: scene.frame, frame: frame,
                  camera: scene.frame == .native ? frame : CGSize(width: 16, height: 9), screen: scene.mainSize ?? CGSize(width: 16, height: 9), wraps: wraps, offered: scene.choices) { scene.use($0.scene) }
            .environment(\.filmedKinds, scene.filmedKinds)
    }
}
