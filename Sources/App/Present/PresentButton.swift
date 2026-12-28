import SwiftUI

/// Beside Add screen, in Record. With more than one monitor it asks which.
struct PresentButton: View {
    @ObservedObject var present: PresentModel
    var compact = false

    var body: some View {
        Button { present.press() } label: {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.inset.filled.and.person.filled")
                if !compact { Text(present.phase == .starting ? "Starting" : "Present") }
            }
        }
        .buttonStyle(.pill).disabled(present.phase != .off).accessibilityLabel("Present").howTo("Present")
        .popover(isPresented: $present.choosing, arrowEdge: .bottom) { PresentChoices(present: present) }
    }
}

/// A picture and the name of each monitor. One click picks it.
struct PresentChoices: View {
    @ObservedObject var present: PresentModel
    private static let width = 190.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which monitor do you present?").font(.kit(.title))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.width), spacing: 12, alignment: .top), count: min(3, max(1, present.choices.count))), alignment: .leading, spacing: 12) {
                ForEach(present.choices) { one in
                    Button { present.start(on: one) } label: { MonitorTile(monitor: one, picture: present.pictures[one.id], width: Self.width) }
                        .buttonStyle(.plain).focusable(false).accessibilityLabel("Present \(one.name)")
                }
            }
        }
        .padding(16).fixedSize()
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

private struct MonitorTile: View {
    let monitor: Monitor, picture: CGImage?, width: Double
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                Kit.fill
                if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit() } else { Image(systemName: "display").font(.system(size: 26, weight: .light)).foregroundStyle(.quiet) }
            }
            .frame(width: width, height: width * 0.625)
            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).strokeBorder(over ? .white.opacity(0.85) : Kit.line, lineWidth: over ? 2 : 1))
            Text(monitor.name).font(.kit(.small)).lineLimit(1).truncationMode(.middle).frame(width: width, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onHover { over = $0 }
    }
}
