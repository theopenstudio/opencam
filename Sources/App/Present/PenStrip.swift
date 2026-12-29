import AppKit
import SwiftUI

/// Four colors, thin and thick, undo, clear and the pen's key, on the same glass as the pill and right by it.
struct PenStrip: View {
    var color = PenColor.red
    var width = PenWidth.thin
    var undo = false, clear = false
    /// nil: keys are turned off.
    var key: SnippetKey.Use?
    var model: PenModel?

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(PenColor.allCases) { one in
                    button("\(one.label) pen", on: one == color) { model?.color = one } label: {
                        Circle().fill(Color(hex: one.hex)).frame(width: 15, height: 15)
                            .overlay(Circle().strokeBorder(.black.opacity(0.45), lineWidth: 1))
                            .overlay { if one == color { Circle().strokeBorder(.white, lineWidth: 2).frame(width: 22, height: 22) } }
                    }
                    .accessibilityAddTraits(one == color ? .isSelected : [])
                }
            }
            line
            HStack(spacing: 2) {
                ForEach(PenWidth.allCases) { one in
                    button("\(one.label) line", on: one == width) { model?.width = one } label: {
                        Capsule().fill(.white).frame(width: 14, height: one == .thin ? 2.5 : 7)
                    }
                    .accessibilityAddTraits(one == width ? .isSelected : [])
                }
            }
            line
            HStack(spacing: 2) {
                button("Undo the last line", says: said("Undo the last line", "Command Z")) { model?.undo() } label: { icon("arrow.uturn.backward") }
                    .disabled(!undo).opacity(undo ? 1 : 0.4)
                button("Clear all lines", says: "Clear all lines.") { model?.clear() } label: { icon("eraser") }
                    .disabled(!clear).opacity(clear ? 1 : 0.4)
            }
            if let key {
                Text(SnippetKey.saved(key).shown).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity).padding(.leading, 4)
                    .help("Turns the pen on and off, from any app. Esc turns it off.")
                    .accessibilityLabel("Pen key: \(SnippetKey.saved(key).spoken)")
            }
        }
        .padding(.horizontal, 6)
        .frame(width: PillPlaces.strip.width, height: PillPlaces.strip.height, alignment: .leading)
        .foregroundStyle(.white)
        .icy(PillPlaces.strip.height / 2)
        .environment(\.colorScheme, .dark)
        // The dot is for drawing: here it is the arrow.
        .onHover { if $0 { model?.unpoint() } }
        .padding(Icy.shadow)
        .accessibilityElement(children: .contain).accessibilityLabel("Pen")
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 16).padding(.horizontal, 5) }

    private func icon(_ name: String) -> some View { Image(systemName: name).font(.system(size: 11.5, weight: .bold)) }

    private func said(_ what: String, _ keys: String) -> String { "\(what). \(keys) while the pen is on." }

    private func button(_ name: String, says: String? = nil, on: Bool = false, _ act: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: act) {
            label().frame(width: PillPlaces.button, height: PillPlaces.button).background(.white.opacity(on ? 0.24 : 0), in: Circle()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).help(says ?? name).accessibilityLabel(name)
    }
}
