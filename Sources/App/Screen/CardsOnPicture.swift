import Document
import SwiftUI

/// Over a picture made of you and a shared screen: click one to select it, drag it, drag its corners, or crop it.
/// Any room can use it. It knows what there is, how it is laid out and where the picture is, and says what should change. It never asks where it is.
struct CardsOnPicture: View {
    let scene: SceneLayout
    /// The frame the layout is for, in pixels, and where that frame shows in this view.
    let frame: CGSize, video: CGRect
    /// The part of this view with the picture in it.
    let seen: CGRect
    let sizes: [CardSource: CGSize]
    var mirrored: Set<CardSource> = [], fixed: Set<CardSource> = []
    var ofScreen = false
    let picked: CardSource?
    @Binding var cropping: Bool
    let pick: (CardSource?) -> Void
    /// A change to the layout. The name is nil while the mouse moves, and what undo calls it when it's done.
    /// Each one starts from how it was before the drag. No body: the drag is over, and what is there stays.
    let change: (_ done: String?, _ body: ((SceneLayout) -> SceneLayout)?) -> Void
    let hide: (CardSource) -> Void
    /// The whole picture of one, to see what a crop leaves out.
    var whole: (CardSource) async -> CGImage? = { _ in nil }
    /// A double-click, as fractions of the picture.
    var twice: (CGPoint) -> Void = { _ in }
    var sourceName: ((CardSource) -> String)? = nil

    /// How close an edge snaps, in points.
    static let near = 7.0
    @State private var start: SceneLayout.Place?
    @State private var guides: [CardSpot.Guide] = []
    @State private var over: CardSource?
    @State private var ghost: CGImage?
    @State private var tools = CGSize(width: 300, height: 40)

    private var k: CGFloat { video.width / max(frame.width, 1) }
    private func places() -> [SceneLayout.Place] { scene.places(in: frame, mirrored: mirrored) { sizes[$0] } }
    private func shown(_ r: CGRect) -> CGRect { CGRect(x: video.minX + r.minX * k, y: video.minY + r.minY * k, width: r.width * k, height: r.height * k) }
    private func name(_ s: CardSource) -> String { sourceName?(s) ?? EditorModel.cardName(s, ofScreen: ofScreen) }

    var body: some View {
        let all = places(), one = all.first { $0.source == picked }
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if let one, cropping {
                    crop(one)
                } else {
                    // The one in front is last, so a click goes to what is seen.
                    ForEach(all.filter { !fixed.contains($0.source) }, id: \.source) { card($0, alone: all.count == 1) }
                }
                ForEach(guides, id: \.self) { g in
                    let at = g.upright ? video.minX + g.at * k : video.minY + g.at * k
                    Rectangle().fill(.yellow).frame(width: g.upright ? 1.5 : seen.width, height: g.upright ? seen.height : 1.5)
                        .position(x: g.upright ? min(max(at, seen.minX + 1), seen.maxX - 1) : seen.midX, y: g.upright ? seen.midY : min(max(at, seen.minY + 1), seen.maxY - 1))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .mask(alignment: .topLeading) { Rectangle().frame(width: seen.width, height: seen.height).offset(x: seen.minX, y: seen.minY) }
            if !cropping, scene.arrangement == .monitors, all.filter({ $0.source.isScreen }).count == 2,
               video.width > 0, video.height > 0 {
                divider
            }
            if let one {
                outline(one)
                if !cropping { ForEach(0..<4, id: \.self) { corner(one, (Double($0 % 2), Double($0 / 2))) } }
                if start == nil, cropping || !tiny || beside { bar(one, count: all.count).fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { tools = $0 }.position(toolsAt(shown(one.box))) }
            }
        }
        .coordinateSpace(name: "cards")
        .task(id: cropping ? picked : nil) {
            ghost = nil
            if cropping, let picked { ghost = await whole(picked) }
        }
    }

    private var divider: some View {
        let tall = frame.height > frame.width
        let gap = min(video.width, video.height) * 0.025
        let length = (tall ? video.height : video.width) - 3 * gap
        let offset = gap * 1.5 + CGFloat(scene.monitorSplit ?? 0.5) * length
        let x = tall ? video.midX : video.minX + offset
        let y = tall ? video.minY + offset : video.midY
        return Capsule().fill(.white).frame(width: tall ? 34 : 4, height: tall ? 4 : 34)
            .shadow(radius: 2).frame(width: tall ? 56 : 20, height: tall ? 20 : 56)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("cards"))
                .onChanged { drag in
                    let at = tall ? drag.location.y - video.minY : drag.location.x - video.minX
                    let share = SceneLayout.boundedSplit(Double((at - gap * 1.5) / max(1, length)))
                    change(nil) { old in var next = old; next.monitorSplit = share; return next }
                }
                .onEnded { _ in change("Resize screens", nil) })
            .onTapGesture(count: 2) {
                change("Reset screens") { old in var next = old; next.monitorSplit = nil; return next }
            }
            .accessibilityLabel("Resize screens")
            .howTo("Focus a source")
            .position(x: x, y: y).opacity(seen.contains(CGPoint(x: x, y: y)) ? 1 : 0)
    }

    // MARK: One card

    private func card(_ p: SceneLayout.Place, alone: Bool) -> some View {
        let r = shown(p.box), on = picked == p.source, fills = r.insetBy(dx: -1, dy: -1).contains(seen)
        return Rectangle().fill(.white.opacity(0.001))
            .overlay(RoundedRectangle(cornerRadius: p.radius * k).strokeBorder(.white.opacity(0.7), lineWidth: 1.5).opacity(over == p.source && !on ? 1 : 0))
            .frame(width: max(r.width, 1), height: max(r.height, 1)).contentShape(Rectangle())
            .onHover { over = $0 ? p.source : over == p.source ? nil : over }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("cards"))
                .onChanged { g in
                    // One that is all of the picture is selected first, so a stray drag doesn't move everything.
                    guard on || !fills || start != nil else { return }
                    if start == nil { start = p; pick(p.source) }
                    guard let start else { return }
                    let new = CardSpot.move(start.box, by: CGSize(width: g.translation.width / k, height: g.translation.height / k), in: frame, near: snap)
                    guides = new.guides
                    put(p.source, new.rect, done: nil)
                }
                .onEnded { _ in end("Move \(name(p.source))") })
            .simultaneousGesture(SpatialTapGesture(count: 2, coordinateSpace: .named("cards")).onEnded { g in
                twice(CGPoint(x: (g.location.x - seen.minX) / seen.width, y: (g.location.y - seen.minY) / seen.height))
            })
            .simultaneousGesture(TapGesture().onEnded { pick(p.source) })
            .contextMenu { menu(p, count: alone ? 1 : 2) }
            .pointer(on || !fills ? .move : nil)
            .offset(x: r.minX, y: r.minY)
            .accessibilityElement().accessibilityLabel(p.source.isScreen ? "Screen on the picture" : "Your face on the picture")
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityAction { pick(p.source) }
    }

    private func outline(_ p: SceneLayout.Place) -> some View {
        let r = shown(p.box).intersection(seen.insetBy(dx: 1, dy: 1))
        return RoundedRectangle(cornerRadius: shown(p.box) == r ? p.radius * k : 0).strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: cropping ? [6, 4] : []))
            .shadow(color: .black.opacity(0.6), radius: 1.5)
            .frame(width: max(r.width, 1), height: max(r.height, 1)).offset(x: r.minX, y: r.minY).allowsHitTesting(false).accessibilityHidden(true)
    }

    private func corner(_ p: SceneLayout.Place, _ c: (Double, Double)) -> some View {
        CornerDot(at: c, of: shown(p.box), inside: seen, gesture: DragGesture(minimumDistance: 1, coordinateSpace: .named("cards"))
            .onChanged { g in
                if start == nil { start = p }
                guard let start else { return }
                let new = CardSpot.resize(start.box, corner: (c.0, c.1), by: CGSize(width: g.translation.width / k, height: g.translation.height / k), in: frame, near: snap)
                guides = new.guides
                put(p.source, new.rect, done: nil)
            }
            .onEnded { _ in end("Resize \(name(p.source))") })
    }

    /// Off while Command is held.
    private var snap: CGFloat { NSEvent.modifierFlags.contains(.command) ? 0 : Self.near / k }

    private func put(_ source: CardSource, _ r: CGRect, done: String?) {
        let box = CardSpot.box(r, in: frame)
        change(done) { $0.with(source) { $0.box = box } }
    }

    private func end(_ name: String) {
        guides = []
        guard start != nil else { return }
        start = nil
        change(name, nil)
    }

    // MARK: Cropping

    /// The whole picture, faint outside the box. Dragging it chooses what is in the box.
    private func crop(_ p: SceneLayout.Place) -> some View {
        let r = shown(p.picture), box = shown(p.box)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.001)).contentShape(Rectangle()).onTapGesture { cropping = false }
            ZStack {
                Color.black.opacity(0.55)
                if let ghost { Image(decorative: ghost, scale: 1).resizable().opacity(0.5) }
            }
            .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
            .mask(alignment: .topLeading) {
                Path { $0.addRect(seen); $0.addPath(Path(roundedRect: box, cornerRadius: p.radius * k)) }.fill(style: FillStyle(eoFill: true))
            }
            .allowsHitTesting(false)
            Rectangle().fill(.white.opacity(0.001)).frame(width: r.width, height: r.height).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("cards"))
                    .onChanged { g in
                        if start == nil { start = p }
                        guard let start else { return }
                        let c = CardSpot.cropped(start, by: CGSize(width: g.translation.width / k, height: g.translation.height / k), mirrored: mirrored.contains(p.source))
                        change(nil) { $0.with(p.source) { $0.crop = c } }
                    }
                    .onEnded { _ in end("Crop \(name(p.source))") })
                .pointer(.move).offset(x: r.minX, y: r.minY)
                .accessibilityLabel("What shows of the \(p.source.isScreen ? "screen" : "camera")")
        }
    }

    // MARK: Its buttons

    /// Under the box, or over it, or inside it where there is no room.
    private func toolsAt(_ r: CGRect) -> CGPoint {
        let h = tools.height / 2 + 10, half = tools.width / 2 + 6
        if beside { return CGPoint(x: seen.minX - half, y: seen.midY) }
        let y = r.maxY + h + tools.height / 2 < seen.maxY ? r.maxY + h : r.minY - h - tools.height / 2 > seen.minY ? r.minY - h : min(r.maxY, seen.maxY) - h
        return CGPoint(x: seen.width > half * 2 ? min(max(r.midX, seen.minX + half), seen.maxX - half) : seen.midX, y: y)
    }

    private var tiny: Bool { seen.height < 150 }
    /// Next to a very small picture, so they don't cover it.
    private var beside: Bool { tiny && seen.minX > tools.width + 12 }

    private func bar(_ p: SceneLayout.Place, count: Int) -> some View {
        let small = seen.width < 520
        return HStack(spacing: 5) {
            if cropping {
                if !tiny { Image(systemName: "minus.magnifyingglass").accessibilityHidden(true) }
                Slider(value: Binding(get: { log2(CardSpot.crop(p, mirrored: false).zoom) }, set: { zoom(p, pow(2, $0)) }), in: 0...log2(Card.Crop.zooms.upperBound)) { if !$0 { change("Crop \(name(p.source))", nil) } }
                    .frame(width: tiny ? 56 : small ? 80 : 140).accessibilityLabel("Zoom")
                if !tiny { Image(systemName: "plus.magnifyingglass").accessibilityHidden(true) }
                Button("Done") { cropping = false }.buttonStyle(.pillMain).focusable(false)
            } else {
                if !small { Text(name(p.source)).font(.caption.bold()).lineLimit(1).frame(maxWidth: 95) }
                tool("Crop", "crop", small) { cropping = true }
                if count > 1 {
                    if !ofScreen, scene.canBall(p.source) {
                        let on = scene.isBall(p.source)
                        tool(on ? "Big again" : "Little ball", on ? "arrow.up.left.and.arrow.down.right" : "circle.circle", small) { ball(p.source, !on) }
                    }
                    let front = isFront(p.source)
                    tool(front ? "To back" : "To front", front ? "square.3.layers.3d.bottom.filled" : "square.3.layers.3d.top.filled", small) { change(order(front)) { $0.putting(p.source, front: !front) } }
                    tool("Hide", "eye.slash", small) { hide(p.source) }
                }
                if scene.card(p.source)?.isPlaced == true { tool("Reset", "arrow.counterclockwise", small) { change("Reset \(name(p.source))") { $0.reset(p.source) } } }
            }
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
        .padding(6).glass(20)
    }

    private func tool(_ title: String, _ icon: String, _ small: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 5) { Image(systemName: icon); if !small { Text(title).fixedSize() } } }
            .buttonStyle(.pill).focusable(false).howTo("Move your face and the screen", small ? "\(title)." : nil).accessibilityLabel(title)
    }

    private func ball(_ source: CardSource, _ on: Bool) {
        cropping = false
        change(on ? "Little Ball" : "Big Again") { $0.balling(source, on, in: frame) { sizes[$0] } }
    }

    private func isFront(_ source: CardSource) -> Bool { places().last?.source == source }
    private func order(_ front: Bool) -> String { front ? "Send to Back" : "Bring to Front" }

    private func zoom(_ p: SceneLayout.Place, _ to: Double) {
        let m = mirrored.contains(p.source), c = CardSpot.cropped(p, zoom: to / CardSpot.crop(p, mirrored: m).zoom, mirrored: m)
        change(nil) { $0.with(p.source) { $0.crop = c } }
    }

    @ViewBuilder private func menu(_ p: SceneLayout.Place, count: Int) -> some View {
        PictureNoteAction()
        Button("Crop \(name(p.source))") { pick(p.source); cropping = true }
        if count > 1 {
            if !ofScreen, scene.canBall(p.source) {
                let on = scene.isBall(p.source)
                Button("\(on ? "Big Again" : "Little Ball"): \(name(p.source))") { ball(p.source, !on) }
            }
            let front = isFront(p.source)
            Button(order(front)) { change(order(front)) { $0.putting(p.source, front: !front) } }
            Button("Hide \(name(p.source))") { hide(p.source) }
        }
        if scene.card(p.source)?.isPlaced == true { Button("Reset \(name(p.source))") { change("Reset \(name(p.source))") { $0.reset(p.source) } } }
    }
}

/// A corner to drag. Kept inside the picture, so it can be caught when what it belongs to goes past the edge.
struct CornerDot<G: Gesture>: View {
    let at: (Double, Double), of: CGRect, inside: CGRect
    let gesture: G

    /// Smaller on something small, so its middle can still be dragged.
    private var reach: CGFloat { max(8, min(20, min(of.width, of.height) / 2.5)) }

    var body: some View {
        Circle().fill(.white).frame(width: 10, height: 10).shadow(radius: 2)
            .frame(width: reach, height: reach).contentShape(Rectangle()).pointer(.resize(at.0, at.1))
            .highPriorityGesture(gesture)
            .position(x: min(max(of.minX + at.0 * of.width, inside.minX + 7), inside.maxX - 7), y: min(max(of.minY + at.1 * of.height, inside.minY + 7), inside.maxY - 7))
            .accessibilityHidden(true)
    }
}
