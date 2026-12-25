import SwiftUI

/// How wide the parts of the editor are. Each is as wide as fits the window until its handle is dragged, then it keeps that width in every take.
enum EditorColumns {
    /// The words beside a wide video, the tall video beside the words, and the footage or layer panel.
    static let words = "editorWordsWidth", tall = "editorTallWidth", panel = "editorPanelWidth"
    /// The footage panel doesn't fit in less, and would cover its own handle.
    static let least = 240.0
    /// What is left for the video, or for the words beside a panel.
    static let rest = 260.0

    static func key(_ kind: StageLayout.Kind) -> String { kind == .tall ? tall : words }

    /// What was dragged for this key. nil: never, or put back.
    static func picked(_ key: String) -> Double? {
        let w = UserDefaults.standard.double(forKey: key)
        return w > 0 ? w : nil
    }

    /// The panel's width with this much room for it and what's beside it. `usual` is its width until it's dragged.
    static func panel(_ picked: Double, usual: Double, room: Double, gap: Double) -> Double {
        picked > 0 ? max(least, min(picked, room - gap - rest)) : usual
    }
}

/// How every handle between two parts looks: a clear bar, brighter and thicker under the mouse and while it's dragged. It shows on any wallpaper.
struct GripBar: View {
    /// The bar stands between two parts side by side, or lies between two on top of each other.
    let upright: Bool
    var held = false
    @State private var over = false
    /// How wide the part is that takes the mouse.
    static let reach = 14.0

    var body: some View {
        let on = held || over, thick = on ? 6.0 : 5.0
        Capsule().fill(.white.opacity(on ? 1 : 0.65))
            .overlay { Capsule().strokeBorder(.black.opacity(0.3), lineWidth: 0.5) }
            .frame(width: upright ? thick : 48, height: upright ? 48 : thick)
            .shadow(color: .black.opacity(0.35), radius: 1.5)
            .frame(maxWidth: upright ? nil : .infinity, maxHeight: upright ? .infinity : nil)
            .frame(width: upright ? Self.reach : nil, height: upright ? nil : Self.reach)
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .animation(.easeOut(duration: 0.12), value: on)
            .pointer(upright ? .sideways : .upDown)
    }
}

/// The handle between two parts side by side. Goes on the part whose width it changes, and sits in the gap beside it.
/// Drag it to resize, double-click it for the usual width.
struct ColumnGrip: ViewModifier {
    let edge: HorizontalEdge
    let gap: Double
    /// The How to entry about it.
    let help: String
    @AppStorage private var width: Double
    @State private var start: Double?

    init(_ key: String, edge: HorizontalEdge, gap: Double, help: String = "Resize the editor's parts") {
        self.help = help
        self.edge = edge
        self.gap = gap
        _width = AppStorage(wrappedValue: 0, key)
    }

    static func dragged(from start: Double, by x: Double, edge: HorizontalEdge) -> Double { max(EditorColumns.least, start + (edge == .trailing ? x : -x)) }

    func body(content: Content) -> some View {
        content.overlay {
            GeometryReader { geo in
                GripBar(upright: true, held: start != nil)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { g in
                            // From how wide it is now, which can be less than what was picked in a bigger window.
                            if start == nil { start = geo.size.width }
                            width = Self.dragged(from: start ?? geo.size.width, by: g.translation.width, edge: edge).rounded()
                        }
                        .onEnded { _ in start = nil })
                    .onTapGesture(count: 2) { width = 0 }
                    .howTo(help, "Drag to make this side wider or narrower. Double-click for the usual size.")
                    .offset(x: edge == .trailing ? geo.size.width + (gap - GripBar.reach) / 2 : -(gap + GripBar.reach) / 2)
            }
        }
    }
}

/// The handle above the timeline, in the gap over it. Drag up for a taller timeline, double-click for the usual height.
struct TimelineGrip: ViewModifier {
    let gap: Double
    @Environment(\.fit) private var fit
    @AppStorage("timelineSize") private var scale = 1.0
    @State private var start: Double?

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            GripBar(upright: false, held: start != nil)
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { g in
                        if start == nil { start = scale }
                        scale = min(max((start ?? 1) - g.translation.height / (124 * fit), 0.6), 2)
                    }
                    .onEnded { _ in start = nil })
                .onTapGesture(count: 2) { scale = 1 }
                .howTo("Resize the editor's parts", "Drag up for a taller timeline, or down for a bigger picture. Double-click for the usual size.")
                .offset(y: -(gap + GripBar.reach) / 2)
        }
    }
}
