import Document
import Render
import SwiftUI

/// The picture with its blurs, while one is being dragged. The video itself catches up when the mouse is let go.
@MainActor
final class LiveBlur: ObservableObject {
    @Published private(set) var image: CGImage?
    private var key: (Timeline, Double, CGRect)?
    private var still: StillFrame?
    private var loading: Task<Void, Never>?
    private var wanted: ([(blur: Blur, parts: [MaskPart]?)], Double)?
    private var drawing = false
    private var showing = false

    /// Gets the frame, so the first drag starts at once. `area` is where blurs live, as fractions of the frame from the top left (`EditorModel.blurArea`):
    /// only that part is kept, so with a room the blurs are drawn on the take's own picture inside the camera box.
    func prepare(_ media: EditMedia, _ timeline: Timeline, _ pieces: [Timeline.Piece], at output: Double, area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) {
        var bare = timeline
        bare.blurs = nil
        if let key, key.0 == bare, abs(key.1 - output) < 0.001, key.2 == area { return }
        key = (bare, output, area)
        still = nil
        loading?.cancel()
        loading = Task { [weak self] in
            let new = try? await media.still(bare, pieces: pieces, at: output, area: area)
            guard let self, !Task.isCancelled else { return }
            if new == nil { self.key = nil }
            self.still = new
            self.draw()
        }
    }

    func show(_ masks: [(blur: Blur, parts: [MaskPart]?)], at t: Double) {
        showing = true
        wanted = (masks, t)
        draw()
    }

    func hide() {
        showing = false
        wanted = nil
        if image != nil { image = nil }
    }

    /// Always the newest. Ones the Mac had no time for are skipped.
    private func draw() {
        guard !drawing, let still, let (masks, t) = wanted else { return }
        wanted = nil
        drawing = true
        Task.detached(priority: .userInteractive) {
            let new = still.drawn(masks, at: t)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.drawing = false
                if self.showing, let new { self.image = new }
                self.draw()
            }
        }
    }
}

struct LiveBlurView: View {
    @ObservedObject var live: LiveBlur

    var body: some View {
        if let image = live.image { Image(decorative: image, scale: 1).resizable().allowsHitTesting(false) }
    }
}

/// What the mouse would do here.
extension View {
    @ViewBuilder func pointer(_ kind: Pointer?) -> some View {
        if #available(macOS 15, *) {
            pointerStyle(kind.map(\.style))
        } else {
            onContinuousHover { if case .active = $0, let kind { kind.cursor.set() } else { NSCursor.arrow.set() } }
        }
    }
}

enum Pointer: Equatable {
    /// Where on the frame being resized, from the top left: 0, 0.5 or 1 each way.
    case resize(Double, Double), sideways, upDown, move

    @available(macOS 15, *) var style: PointerStyle {
        switch self {
        case .move: return .grabIdle
        case .sideways: return .columnResize
        case .upDown: return .rowResize
        case let .resize(x, y):
            switch (x, y) {
            case (0, 0): return .frameResize(position: .topLeading)
            case (1, 0): return .frameResize(position: .topTrailing)
            case (0, 1): return .frameResize(position: .bottomLeading)
            case (1, 1): return .frameResize(position: .bottomTrailing)
            case (0, _): return .frameResize(position: .leading)
            case (1, _): return .frameResize(position: .trailing)
            case (_, 0): return .frameResize(position: .top)
            case (_, 1): return .frameResize(position: .bottom)
            default: return .grabIdle
            }
        }
    }

    var cursor: NSCursor {
        switch self {
        case .move: return .openHand
        case .sideways, .resize(0, 0.5), .resize(1, 0.5): return .resizeLeftRight
        case .upDown, .resize(0.5, 0), .resize(0.5, 1): return .resizeUpDown
        case .resize: return .crosshair
        }
    }
}

/// A small hint beside the mouse.
struct DragHint: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.black.opacity(0.85), in: Capsule())
            .allowsHitTesting(false)
    }
}
