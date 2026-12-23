import SwiftUI

/// Which explanation the mouse is over, for the ? key.
@MainActor
enum Hovered {
    static var help: String?
}

private struct HowTo: ViewModifier {
    let entry: String
    let text: String
    let nativeTooltip: Bool
    @State private var inside = false

    func body(content: Content) -> some View {
        Group {
            if nativeTooltip { content.help(text + "\n\nPress ? to read more.") } else { content }
        }
            .onHover { over in
                inside = over
                if over { Hovered.help = entry } else if Hovered.help == entry { Hovered.help = nil }
            }
            .onDisappear { if inside, Hovered.help == entry { Hovered.help = nil } }
    }
}

extension View {
    /// A tooltip. ? opens the How to card at `entry`, which is in the help catalog.
    func howTo(_ entry: String, _ text: String? = nil, nativeTooltip: Bool = true) -> some View {
        modifier(HowTo(entry: entry, text: text ?? HelpCatalog.tip(entry), nativeTooltip: nativeTooltip))
    }
}
