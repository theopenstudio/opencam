import Call
import SwiftUI

/// The small card near your face while you present: who waits to come in, that the link is copied, or why nobody can join.
/// The main window is hidden then, so this is where it is said. It makes no sound and never takes the front.
struct PresentDoor: View {
    let says: PresentModel.Door
    /// How whoever waits looks. nil: their page sent no picture.
    var face: NSImage?
    var letIn: () -> Void = {}
    var deny: () -> Void = {}
    /// Around the card, so its shadow fades out before the window ends.
    static let room = 48.0

    var body: some View {
        card
            .padding(14)
            .foregroundStyle(.white)
            .floatingGlass(Kit.Corner.card)
            .fixedSize()
            .padding(Self.room)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var card: some View {
        switch says {
        case .copied:
            Label("Link copied. Send it to who should join.", systemImage: "link").font(.kit(.row))
        case let .cant(why):
            Label(why, systemImage: "exclamationmark.triangle.fill").font(.kit(.row)).frame(width: 270, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        case let .knock(one, more, letting):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    picture(one.name)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(one.name) wants to join").font(.kit(.title)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if more > 0 { Text("and \(more) more").font(.kit(.small)).foregroundStyle(.quiet) }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Not now", action: deny).buttonStyle(.pill)
                    Button(letting ? "Letting in" : "Let in", action: letIn).buttonStyle(.pillMain).disabled(letting)
                }
            }
            .frame(width: 270)
        }
    }

    private func picture(_ name: String) -> some View {
        Group {
            if let face {
                Image(nsImage: face).resizable().scaledToFill()
            } else {
                Text(String(name.prefix(1)).uppercased()).font(.system(size: 19, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(Kit.on)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Kit.line))
        .accessibilityHidden(true)
    }
}
