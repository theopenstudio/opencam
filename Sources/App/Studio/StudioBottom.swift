import SwiftUI

/// The Bottom panel: under the Stage in the Studio. Your words, a row of small icons that open the Side panel, and the picture's numbers.
/// Dragged down, it folds away in steps: first the numbers, then the rest, and a handle stays to bring it back.
struct StudioBottom: View {
    enum Fold: Int, CaseIterable {
        case all, words, away

        /// The step nearest to a panel this high. `numbers` and `words`: how high each part is.
        static func nearest(_ height: Double, words: Double, numbers: Double) -> Fold {
            if height < words / 2 { return .away }
            return height < words + numbers / 2 ? .words : .all
        }
        func height(words: Double, numbers: Double) -> Double { self == .away ? 0 : self == .words ? words : words + numbers }
    }

    static let key = "studioBottom", lastKey = "studioBottomLast"

    @ObservedObject var model: AppModel
    @ObservedObject var prompter: PrompterModel
    /// Between the Stage and this, where the handle is.
    let gap: Double
    @AppStorage(StudioBottom.key) private var fold = Fold.all
    /// What a click on the handle brings back.
    @AppStorage(StudioBottom.lastKey) private var last = Fold.all
    @AppStorage(StudioPanel.tabKey) private var tab = StudioPanel.Tab.people
    @AppStorage(StudioPanel.hiddenKey) private var hidden = false
    @State private var start: Double?
    @State private var words = 170.0
    @Environment(\.fit) private var fit

    private var numbers: Double { fit < 0.8 ? 60 : 78 }

    var body: some View {
        Group {
            if fold == .away { handle.frame(maxWidth: .infinity).glass(Kit.Corner.small) } else {
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        TimelineStrip(model: model, clock: model.clock).tourStop(.recordingBar)
                        icons
                    }
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { words = $0 }
                    if fold == .all {
                        KitLine().padding(.horizontal, 14)
                        VideoPanel(clock: model.clock, lowDisk: model.lowDisk).apart().frame(height: numbers - 1)
                    }
                }
                .padding(.top, 8)
                .glass()
                .overlay(alignment: .top) { handle.offset(y: -(gap + GripBar.reach) / 2) }
            }
        }
    }

    // MARK: The handle

    private var handle: some View {
        GripBar(upright: false, held: start != nil)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { g in
                    let from = start ?? fold.height(words: words, numbers: numbers)
                    start = from
                    set(.nearest(from - g.translation.height, words: words, numbers: numbers))
                }
                .onEnded { _ in start = nil })
            .onTapGesture { if fold == .away { set(last) } }
            .howTo("Bottom panel", fold == .away ? "Click, or drag up, to bring back your words and the numbers." : "Drag down to fold this away, for a bigger picture.")
            .accessibilityElement().accessibilityLabel("Bottom panel").accessibilityAddTraits(.isButton)
            .accessibilityValue(fold == .all ? "Words and numbers" : fold == .words ? "Words" : "Folded away")
            .accessibilityAction { set(fold == .away ? last : .away) }
    }

    private func set(_ new: Fold) {
        guard new != fold else { return }
        withAnimation(Kit.move) { fold = new }
        if new != .away { last = new }
    }

    // MARK: The icons

    private var icons: some View {
        HStack(spacing: 8) {
            icon(model.muted ? "mic.slash" : "mic", "Mic and sound", .settings, section: StudioSettings.sound)
            // In the lobby the Side panel has the rooms.
            if !model.inLobby {
                icon("person.2", "People", .people)
                icon("text.alignleft", "Script", .script)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
    }

    private func icon(_ image: String, _ name: String, _ to: StudioPanel.Tab, section: String? = nil) -> some View {
        let on = !hidden && tab == to
        return Button { StudioPanel.show(to, section: section, model) } label: { Image(systemName: image) }
            .buttonStyle(RoundStyle(size: 26, on: on)).focusable(false)
            .howTo("Bottom panel", "\(name). Opens it in the Side panel.").accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
