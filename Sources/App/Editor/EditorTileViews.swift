import SwiftUI

/// How much room a part of the editor has. A part with little of it shows its essentials. Outside the editor there is no end to it.
struct TileRoom: Equatable {
    var width = Double.infinity, height = Double.infinity
    /// Someone made it small.
    var small = false
    /// Too narrow for words beside the timeline's rows, or on the tools.
    var slim: Bool { width < 420 }
}

private struct TileRoomKey: EnvironmentKey { static let defaultValue = TileRoom() }
private struct TileOverKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var tile: TileRoom {
        get { self[TileRoomKey.self] }
        set { self[TileRoomKey.self] = newValue }
    }
    /// The mouse is over the part, so its grip shows.
    fileprivate var overTile: Bool {
        get { self[TileOverKey.self] }
        set { self[TileOverKey.self] = newValue }
    }
}

/// A part that is being dragged by its grip. Its own object, so only what follows the mouse is drawn again.
@MainActor
final class TileDrag: ObservableObject {
    struct Held: Equatable {
        let part: EditorPart
        var at: CGPoint
        /// Where it lands. nil: it stays where it is.
        var drop: EditorTiles.Drop?
    }

    @Published private(set) var held: Held?
    /// Where the mouse went down in a drag that Esc ended. The rest of that drag does nothing.
    private var over: CGPoint?

    func move(_ part: EditorPart, from start: CGPoint, to at: CGPoint, drop: EditorTiles.Drop?) {
        guard over != start else { return }
        over = nil
        let new = Held(part: part, at: at, drop: drop)
        from = start
        if new != held { held = new }
    }
    private var from = CGPoint.zero

    /// Let go. Where to put it, if anywhere.
    func end() -> EditorTiles.Drop? {
        let drop = held?.drop
        held = nil
        over = nil
        return drop
    }

    /// Esc. True if something was being dragged.
    func cancel() -> Bool {
        guard held != nil else { return false }
        over = from
        held = nil
        return true
    }
}

/// Where everything was put the last time, for what the mouse does with it. Changing it draws nothing.
final class TilePlan {
    var plan = EditorTiles.Plan(), natural: [EditorPart: Double] = [:]
}

/// The layout that shows, and what the grips and handles do to it.
@MainActor
struct TileHost {
    let drag: TileDrag
    let tiles: EditorTiles, room: EditorTiles.Room, tall: Bool, last: TilePlan
    nonisolated static let space = "editorTiles"

    func save(_ new: EditorTiles) { EditorTileStore.save(new, tall: tall) }
    func reset() { EditorTileStore.reset(tall: tall) }
    func can(_ act: EditorTiles.Act, _ part: EditorPart) -> Bool { tiles.doing(act, part, shown: room.shown) != nil }
    func act(_ act: EditorTiles.Act, _ part: EditorPart) { if let new = tiles.doing(act, part, shown: room.shown) { save(new) } }

    func moved(_ part: EditorPart, from start: CGPoint, to at: CGPoint) {
        drag.move(part, from: start, to: at, drop: tiles.drop(part, at: at, plan: last.plan, in: room))
    }

    func dropped() {
        let part = drag.held?.part, drop = drag.end()
        guard let part, let drop, let new = tiles.moved(part, to: drop, shown: room.shown) else { return }
        save(new)
    }
}

/// Everything in the editor under its header.
struct EditorTilesView: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel
    let size: CGSize, gap: Double
    @Environment(\.fit) private var fit
    @State private var last = TilePlan()
    // Read by the store. Here, so a change shows.
    @AppStorage(EditorTileStore.key(tall: false)) private var wideTiles = ""
    @AppStorage(EditorTileStore.key(tall: true)) private var tallTiles = ""
    @AppStorage(EditorColumns.words) private var words = 0.0
    @AppStorage(EditorColumns.tall) private var tallWidth = 0.0
    @AppStorage(EditorColumns.panel) private var panel = 0.0

    /// A separate column leaves enough room for the editor's regular tiles. In a
    /// narrower window, AI Overlays takes the saved side panel's place instead.
    nonisolated static func overlayDockWidth(in width: Double, gap: Double, open: Bool) -> Double? {
        let dock = min(360, max(320, width * 0.30))
        return open && width - dock - gap >= 650 ? dock : nil
    }

    var body: some View {
        let _ = (wideTiles, tallTiles, words, tallWidth, panel)
        let tall = EditorView.kind(edit) == .tall, tiles = EditorTileStore.load(tall: tall)
        let dock = Self.overlayDockWidth(in: size.width, gap: gap, open: edit.showOverlays)
        let tileSize = CGSize(width: size.width - (dock.map { $0 + gap } ?? 0), height: size.height)
        let inspects = edit.showOverlays || edit.showsInspector
        let inTiles = inspects && dock == nil
        let room = EditorTiles.Room(size: tileSize, gap: gap, fit: fit, shown: Set(EditorPart.allCases).subtracting(inTiles ? [] : [.inspector]),
                                    waits: !edit.showOverlays && edit.selectedLayer == nil && edit.inspector != .footage && edit.inspector != .chat)
        // Which handles there are and what is covered doesn't depend on how high anything is.
        let sketch = tiles.plan(in: room) { _, _ in 100 }
        let host = TileHost(drag: edit.tiling, tiles: tiles, room: room, tall: tall, last: last)
        // Always the same parts in the same order, so moving one never makes it anew: the player plays on, and lists stay where they were scrolled to.
        TileLayout(tiles: tiles, room: room, last: last, dock: dock) {
            ItemsPanel(model: model, edit: edit).tourStop(.panel, when: sketch.covered != .words && !edit.showOverlays)
                .modifier(FlexibleTile(part: .words, host: host, sketch: sketch))
            EditorPicture(model: model, edit: edit, host: host)
                .modifier(FlexibleTile(part: .picture, host: host, sketch: sketch))
            if inspects {
                InspectorPanel(model: model, edit: edit)
                    .tourStop(.panel, when: edit.showOverlays)
                    .modifier(FlexibleTile(part: .inspector, host: host, sketch: sketch, grippable: dock == nil))
            }
            EditTimeline(edit: edit) { model.recordMore() }
                .modifier(HuggingTile(part: .timeline, host: host, sketch: sketch)).tourStop(.timeline)
            EditorBar(model: model, edit: edit)
                .modifier(HuggingTile(part: .tools, host: host, sketch: sketch))
            ForEach(sketch.handles.keys.sorted { "\($0)" < "\($1)" }, id: \.self) { TileHandle(handle: $0, host: host).layoutValue(key: TileSlot.self, value: .handle($0)) }
        }
        .overlay(alignment: .topLeading) { TileDragMarks(drag: edit.tiling, host: host) }
        .coordinateSpace(name: TileHost.space)
        .onDisappear { _ = edit.tiling.end() }
    }
}

// MARK: Placing

private enum TileSlot: LayoutValueKey, Equatable {
    static let defaultValue = TileSlot.part(.picture)
    case part(EditorPart), handle(EditorTiles.Handle)
}

/// Puts the parts where `EditorTiles` says, and the handles in the gaps.
private struct TileLayout: Layout {
    let tiles: EditorTiles, room: EditorTiles.Room, last: TilePlan
    let dock: Double?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: room.size.width + (dock.map { $0 + room.gap } ?? 0), height: room.size.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var room = room, natural: [EditorPart: Double] = [:]
        room.size = CGSize(width: bounds.width - (dock.map { $0 + room.gap } ?? 0), height: bounds.height)
        let plan = tiles.plan(in: room) { part, width in
            let height = subviews.first { $0[TileSlot.self] == .part(part) }.map { Double($0.sizeThatFits(.init(width: width, height: nil)).height) } ?? 0
            natural[part] = height
            return height
        }
        last.plan = plan
        last.natural = natural
        for view in subviews {
            var frame: CGRect
            switch view[TileSlot.self] {
            case let .part(part):
                if part == .inspector, let dock {
                    frame = CGRect(x: room.size.width + room.gap, y: 0, width: dock, height: bounds.height)
                } else {
                    frame = plan.frames[part] ?? .zero
                }
            case let .handle(h):
                frame = plan.handles[h] ?? .zero
                // A little wider than the gap, so it's easy to grab.
                let more = (GripBar.reach - room.gap) / 2
                frame = frame.insetBy(dx: h.upright ? -more : 0, dy: h.upright ? 0 : -more)
            }
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }
}

/// What every part gets: its grip while the mouse is over it, and its place.
private struct TileFrame: ViewModifier {
    let part: EditorPart, covered: Bool
    @State private var over = false

    func body(content: Content) -> some View {
        content
            .environment(\.overTile, over)
            .onHover { over = $0 }
            // Behind the other panel it is still there, so what was typed and where it was scrolled to stay.
            .opacity(covered ? 0 : 1).allowsHitTesting(!covered).accessibilityHidden(covered)
            .layoutValue(key: TileSlot.self, value: .part(part))
    }
}

/// A part that takes any height, such as the words. It knows both its sizes.
private struct FlexibleTile: ViewModifier {
    let part: EditorPart, host: TileHost, sketch: EditorTiles.Plan
    var grippable = true

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .overlay(alignment: .topLeading) { if grippable && part != .picture { TileGrip(part: part, host: host, drag: host.drag).offset(x: 18, y: 1) } }
                .frame(width: geo.size.width, height: geo.size.height)
                .environment(\.tile, TileRoom(width: geo.size.width, height: geo.size.height, small: host.tiles.sizes[part] == .small))
        }
        .modifier(TileFrame(part: part, covered: sketch.covered == part))
    }
}

/// A part that is as high as what is in it. With less room it scrolls. In a row with a part that takes any height it gets as high as that.
private struct HuggingTile: ViewModifier {
    let part: EditorPart, host: TileHost, sketch: EditorTiles.Plan
    @State private var height = Double.infinity

    func body(content: Content) -> some View {
        ScrollView(.vertical) {
            content.environment(\.tile, TileRoom(width: sketch.frames[part].map { Double($0.width) } ?? .infinity, height: sketch.fills.contains(part) ? height : .infinity, small: host.tiles.sizes[part] == .small))
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        .overlay(alignment: .topLeading) { TileGrip(part: part, host: host, drag: host.drag).offset(x: 18, y: 0) }
        .glass()
        .modifier(TileFrame(part: part, covered: false))
    }
}

// MARK: The grip

/// Moves a part. In the part's own edge, there while the mouse is over the part. It looks like the handles, with dots for "take it".
struct TileGrip: View {
    let part: EditorPart, host: TileHost
    @ObservedObject var drag: TileDrag
    @Environment(\.overTile) private var shows
    @State private var over = false
    static let size = CGSize(width: 34, height: 8)
    /// All of them show, for pictures.
    static var shown = false

    var body: some View {
        let held = drag.held?.part == part, on = held || over, clear = on ? 1 : (shows || Self.shown) && drag.held == nil ? 0.65 : 0
        // Only the drawing goes, so VoiceOver always finds it.
        Capsule().fill(.white.opacity(clear))
            .overlay { Capsule().strokeBorder(.black.opacity(clear > 0 ? 0.3 : 0), lineWidth: 0.5) }
            .overlay { HStack(spacing: 3) { ForEach(0..<4, id: \.self) { _ in Circle().fill(.black.opacity(clear * 0.6)).frame(width: 2.5, height: 2.5) } } }
            .frame(width: Self.size.width, height: Self.size.height)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .pointer(.move)
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(TileHost.space))
                .onChanged { host.moved(part, from: $0.startLocation, to: $0.location) }
                .onEnded { _ in host.dropped() })
            .contextMenu { TileMenu(part: part, host: host) }
            .howTo("Rearrange the editor", "Drag to move \(part.name). Right-click for its size and place.")
            .accessibilityElement().accessibilityLabel("Move \(part.name)").accessibilityAddTraits(.isButton)
            .accessibilityActions {
                ForEach(EditorTiles.Act.allCases.filter { host.can($0, part) }, id: \.self) { act in Button(act.rawValue) { host.act(act, part) } }
                Button("Reset Layout") { host.reset() }
            }
    }
}

/// Everything the drag can do, and the sizes.
private struct TileMenu: View {
    let part: EditorPart, host: TileHost

    var body: some View {
        Section(part.name) {
            ForEach(EditorTiles.Act.moves, id: \.self) { act in Button(act.rawValue) { host.act(act, part) }.disabled(!host.can(act, part)) }
        }
        Divider()
        sizes(EditorTiles.Act.widths)
        Divider()
        sizes(EditorTiles.Act.heights)
        Divider()
        Button("Reset Layout") { host.reset() }
    }

    private func sizes(_ acts: [EditorTiles.Act]) -> some View {
        ForEach(acts, id: \.self) { act in
            let on = host.tiles.isNow(act, part, shown: host.room.shown)
            Toggle(act.rawValue, isOn: Binding(get: { on }, set: { _ in host.act(act, part) })).disabled(!on && !host.can(act, part))
        }
    }
}

/// While a part is dragged: a bar in the gap where it lands, and a small map of what the editor becomes. Neither goes over the picture.
private struct TileDragMarks: View {
    @ObservedObject var drag: TileDrag
    let host: TileHost
    private static let map = CGSize(width: 112, height: 70)

    var body: some View {
        if let held = drag.held {
            let room = host.room.size, new = held.drop.flatMap { host.tiles.moved(held.part, to: $0, shown: host.room.shown) }
            if let drop = held.drop {
                let gap = host.tiles.mark(drop, plan: host.last.plan, in: host.room), upright = gap.width < gap.height
                Capsule().fill(.white)
                    .overlay { Capsule().strokeBorder(.black.opacity(0.35), lineWidth: 0.5) }
                    .frame(width: upright ? 6 : gap.width, height: upright ? gap.height : 6)
                    .position(x: gap.midX, y: gap.midY)
            }
            let card = EditorTiles.aside(CGSize(width: Self.map.width + 20, height: Self.map.height + 42), near: held.at, picture: host.last.plan.frames[.picture], in: room)
            VStack(alignment: .leading, spacing: 6) {
                map(new ?? host.tiles, held.part)
                Text(new == nil ? "Stays here" : held.part.name).font(.kit(.small)).lineLimit(1)
            }
            .padding(10).frame(width: card.width, height: card.height, alignment: .topLeading)
            .background(Color(hex: 0x1a1c22), in: RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).strokeBorder(Kit.line) }
            .position(x: card.midX, y: card.midY)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func map(_ tiles: EditorTiles, _ part: EditorPart) -> some View {
        let room = host.room, scale = min(Self.map.width / max(room.size.width, 1), Self.map.height / max(room.size.height, 1)), natural = host.last.natural
        let plan = tiles.plan(in: room) { p, _ in natural[p] ?? 100 }
        return ZStack(alignment: .topLeading) {
            ForEach(EditorPart.allCases.filter { plan.frames[$0] != nil && plan.covered != $0 }, id: \.self) { p in
                let f = plan.frames[p] ?? .zero
                RoundedRectangle(cornerRadius: 2).fill(.white.opacity(p == part ? 1 : 0.28))
                    .frame(width: max(f.width * scale - 1, 1), height: max(f.height * scale - 1, 1)).offset(x: f.minX * scale, y: f.minY * scale)
            }
        }
        .frame(width: Self.map.width, height: Self.map.height, alignment: .topLeading)
    }
}

// MARK: The handles

/// Between two parts. Drag it to trade room between them, double-click it for the usual size.
private struct TileHandle: View {
    let handle: EditorTiles.Handle, host: TileHost
    @Environment(\.fit) private var fit
    @AppStorage("timelineSize") private var scale = 1.0
    /// How everything was as the drag began.
    @State private var start: (plan: EditorTiles.Plan, tiles: EditorTiles, scale: Double)?

    var body: some View {
        GripBar(upright: handle.upright, held: start != nil)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { g in
                    let from = start ?? (host.last.plan, host.tiles, scale)
                    if start == nil { start = from }
                    if case let .timeline(above) = handle {
                        scale = min(max(from.scale + (above ? -1 : 1) * g.translation.height / (124 * fit), 0.6), 2)
                    } else {
                        host.save(from.tiles.resized(handle, by: handle.upright ? g.translation.width : g.translation.height, from: from.plan, shown: host.room.shown))
                    }
                }
                .onEnded { _ in start = nil })
            .onTapGesture(count: 2) { if case .timeline = handle { scale = 1 } else { host.save(host.tiles.usualSize(handle)) } }
            .howTo("Resize the editor's parts", help)
    }

    private var help: String {
        switch handle {
        case .across, .beside: return "Drag to make this side wider or narrower. Double-click for the usual size."
        case .timeline: return "Drag to make the timeline higher or lower. Double-click for the usual size."
        case .rows: return "Drag to share the height between these two. Double-click for the usual sizes."
        }
    }
}
