import Document
import Editing
import SwiftUI

extension Blur.Shape {
    var label: String {
        switch self {
        case .box: return "Box"
        case .round: return "Rounded box"
        case .oval: return "Oval"
        case .drawn: return "Draw it"
        }
    }

    var icon: String {
        switch self {
        case .box: return "rectangle"
        case .round: return "rectangle.roundedtop"
        case .oval: return "oval"
        case .drawn: return "scribble"
        }
    }
}

/// Over the picture: draws new blurs, and moves and reshapes the ones there.
struct BlurLayer: View {
    @ObservedObject var edit: EditorModel
    /// Not the real playhead while playing: nothing here moves with it then.
    @ObservedObject var watched: Playhead
    private var head: Playhead { edit.head }
    @State private var from: CGPoint?
    @State private var to: CGPoint?
    @State private var stroke: [CGPoint] = []
    /// The blur the mouse is over, and whether it is on one of its dots.
    @State private var over: UUID?
    @State private var onDot = false
    /// Which of the things it covers is being dragged.
    @State private var dragged: CardSource??

    /// The dots, from the top left.
    private static let grips: [(Double, Double)] = [(0, 0), (0.5, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (0.5, 1), (1, 1)]

    var body: some View {
        GeometryReader { geo in
            let v = video(in: geo.size)
            if v.width > 1, !edit.original {
                ZStack(alignment: .topLeading) {
                    LiveBlurView(live: edit.live).frame(width: v.width, height: v.height).offset(x: v.minX, y: v.minY)
                    if let tool = edit.blurTool {
                        drawing(tool, v)
                    } else if !edit.playing {
                        ForEach(edit.timeline.hidden.filter { $0.covers(head.recorded) }) { shape($0, v) }
                        if let id = over, let b = edit.timeline.blur(id), b.covers(head.recorded), let box = edit.maskParts(b).map({ $0.first?.box }) ?? b.box(at: head.recorded) { hint(box, v) }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .coordinateSpace(name: "blur")
            }
        }
        .onChange(of: edit.blurTool) { from = nil; to = nil; stroke = [] }
    }

    /// Where blurs live on screen: the shown frame, or with a room the camera box in it (`EditorModel.blurArea`).
    private func video(in size: CGSize) -> CGRect {
        let frame = edit.frameSize
        guard frame.width > 0, frame.height > 0 else { return .zero }
        let k = min(size.width / frame.width, size.height / frame.height)
        let w = frame.width * k, h = frame.height * k
        return Self.inside(edit.blurArea, of: LayerOnPicture.zoomed(CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h), edit.timeline, at: head.recorded))
    }

    /// `area`, fractions from the top left, within `shown`. The whole area is `shown` itself.
    static func inside(_ area: CGRect, of shown: CGRect) -> CGRect {
        CGRect(x: shown.minX + area.minX * shown.width, y: shown.minY + area.minY * shown.height, width: area.width * shown.width, height: area.height * shown.height)
    }

    private func place(_ p: CGPoint, _ v: CGRect) -> Blur.Point {
        .init(x: min(max((p.x - v.minX) / v.width, 0), 1), y: min(max((p.y - v.minY) / v.height, 0), 1))
    }

    private func spot(_ p: Blur.Point, _ v: CGRect) -> CGPoint { CGPoint(x: v.minX + p.x * v.width, y: v.minY + p.y * v.height) }

    private func box(_ from: CGPoint, _ to: CGPoint, _ v: CGRect) -> Blur.Box {
        let a = place(from, v), b = place(to, v)
        return .init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private func hint(_ b: Blur.Box, _ v: CGRect) -> some View {
        DragHint(text: onDot ? "Drag to resize" : "Drag to move. Right-click for more.")
            .position(x: min(max(v.minX + (b.x + b.width / 2) * v.width, v.minX + 110), max(v.maxX - 110, v.minX + 110)),
                      y: min(max(v.minY + b.y * v.height - 22, v.minY + 14), v.maxY - 14))
    }

    // MARK: A new one

    @ViewBuilder private func drawing(_ tool: Blur.Shape, _ v: CGRect) -> some View {
        Color.black.opacity(0.001).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("blur"))
                .onChanged { g in
                    if from == nil { from = g.startLocation; stroke = [g.startLocation] }
                    to = g.location
                    if let last = stroke.last, hypot(g.location.x - last.x, g.location.y - last.y) > 6 { stroke.append(g.location) }
                    if tool != .drawn { edit.tryBlur(Blur(tool, box: box(g.startLocation, g.location, v), from: head.recorded, to: head.recorded + 1)) }
                }
                .onEnded { g in
                    let dragged = hypot(g.translation.width, g.translation.height) > 8 || stroke.count > 3
                    defer { from = nil; to = nil; stroke = [] }
                    if !dragged, tool != .drawn { edit.live.hide() }
                    if tool == .drawn {
                        if dragged, edit.blurCorners.isEmpty {
                            edit.blurCorners = stroke.map { place($0, v) }
                            edit.finishDrawing()
                        } else if let last = edit.blurCorners.last.map({ spot($0, v) }), hypot(last.x - g.location.x, last.y - g.location.y) < 6 {
                            edit.finishDrawing()  // double-click
                        } else {
                            edit.blurCorners.append(place(g.location, v))
                        }
                    } else if dragged {
                        edit.addBlur(tool, box(g.startLocation, g.location, v))
                    }
                })
        Path { p in
            if tool == .drawn {
                p.addLines(edit.blurCorners.map { spot($0, v) })
                if edit.blurCorners.isEmpty { p.addLines(stroke) }
                for c in edit.blurCorners.map({ spot($0, v) }) { p.addEllipse(in: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)) }
            } else if let from, let to {
                let r = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
                if tool == .oval { p.addEllipse(in: r) } else { p.addRect(r) }
            }
        }
        .stroke(.white, lineWidth: 2).shadow(radius: 2).allowsHitTesting(false)
        Text(tool == .drawn ? "Draw around what to hide, or click its corners and double-click to finish. Esc cancels." : "Drag over what to hide. Esc cancels.")
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(.purple.opacity(0.9), in: Capsule())
            .frame(maxWidth: .infinity).padding(12).allowsHitTesting(false)
    }

    // MARK: One that is there

    /// Each thing a mask covers has its outline, where that is now. What is changed by hand gets a mask of its own.
    private func shape(_ blur: Blur, _ v: CGRect) -> some View {
        let t = head.recorded, on = edit.selection == .blur(blur.id), parts = edit.maskParts(blur)
        let outline = outline(blur, parts, v)
        // With more than one, the first drag says which.
        let b: Blur.Box? = if let parts { parts.count == 1 ? parts[0].box : nil } else { blur.box(at: t) }
        let source = parts?.first?.source, reach = on ? b.map { handles(blur, $0, v) } ?? Path() : Path()
        return ZStack(alignment: .topLeading) {
            outline.fill(.white.opacity(0.001))
            outline.stroke(.white.opacity(on ? 1 : 0.6), style: StrokeStyle(lineWidth: on ? 2 : 1, dash: on ? [] : [5, 4])).shadow(radius: 2).allowsHitTesting(false)
            if on, let b {
                if blur.shape == .drawn {
                    ForEach(blur.points.indices, id: \.self) { i in
                        handle(spot(.init(x: b.x + blur.points[i].x * b.width, y: b.y + blur.points[i].y * b.height), v), .move) { to in
                            let p = place(to, v)
                            change(blur.id, source) { if i < $0.points.count { $0.points[i] = .init(x: (p.x - b.x) / b.width, y: (p.y - b.y) / b.height) } }
                        }
                    }
                } else {
                    ForEach(Self.grips.indices, id: \.self) { i in
                        let (gx, gy) = Self.grips[i]
                        handle(spot(.init(x: b.x + gx * b.width, y: b.y + gy * b.height), v), .resize(gx, gy)) { to in
                            let p = place(to, v), x2 = b.x + b.width, y2 = b.y + b.height
                            let x = gx == 0 ? min(p.x, x2 - 0.01) : b.x, y = gy == 0 ? min(p.y, y2 - 0.01) : b.y
                            let new = Blur.Box(x: x, y: y, width: gx == 1 ? max(p.x - x, 0.01) : x2 - x, height: gy == 1 ? max(p.y - y, 0.01) : y2 - y)
                            change(blur.id, source) { $0.place(new, at: t) }
                        }
                    }
                }
            }
        }
        .contentShape(outline.union(reach))
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("blur"))
            .onChanged { g in
                edit.selection = .blur(blur.id)
                guard hypot(g.translation.width, g.translation.height) >= 2 else { return }
                if dragged == nil {
                    let p = CGPoint(x: (g.startLocation.x - v.minX) / v.width, y: (g.startLocation.y - v.minY) / v.height)
                    dragged = .some((parts?.last { $0.path.contains(p) } ?? parts?.first)?.source)
                }
                change(blur.id, dragged ?? nil) { $0.place($0.box(at: t).moved(g.translation.width / v.width, g.translation.height / v.height), at: t) }
            }
            .onEnded { _ in dragged = nil; edit.endMaskDrag() })
        .pointer(.move)
        .onHover { inside in
            if inside { over = blur.id; edit.prepareLive() } else if over == blur.id { over = nil }
        }
        .contextMenu { PictureNoteAction(); BlurMenu(edit: edit, id: blur.id) }
    }

    private func outline(_ blur: Blur, _ parts: [MaskPart]?, _ v: CGRect) -> Path {
        guard let parts else { return Path(blur.path(at: head.recorded, in: v.size)).offsetBy(dx: v.minX, dy: v.minY) }
        let to = CGAffineTransform(scaleX: v.width, y: v.height).concatenating(CGAffineTransform(translationX: v.minX, y: v.minY))
        return Path { p in for part in parts { p.addPath(Path(part.path).applying(to)) } }
    }

    private func change(_ id: UUID, _ source: CardSource?, _ body: (inout Blur) -> Void) {
        edit.dragMask { t in
            edit.ownMask(id, source, in: &t)
            t.changeBlur(id, body)
        }
    }

    /// Handles stick out of the shape, and still have to catch the mouse.
    private func handles(_ blur: Blur, _ b: Blur.Box, _ v: CGRect) -> Path {
        let all = blur.shape == .drawn ? blur.points.map { Blur.Point(x: b.x + $0.x * b.width, y: b.y + $0.y * b.height) }
            : Self.grips.map { Blur.Point(x: b.x + $0.0 * b.width, y: b.y + $0.1 * b.height) }
        return Path { p in for c in all.map({ spot($0, v) }) { p.addEllipse(in: CGRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16)) } }
    }

    private func handle(_ at: CGPoint, _ pointer: Pointer, move: @escaping (CGPoint) -> Void) -> some View {
        Circle().fill(.white).frame(width: 10, height: 10).shadow(radius: 2)
            .frame(width: 18, height: 18).contentShape(Rectangle())
            .pointer(pointer)
            .onHover { onDot = $0 }
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("blur"))
                .onChanged { move($0.location) }
                .onEnded { _ in edit.endMaskDrag() })
            .position(at)
    }
}

struct BlurMenu: View {
    let edit: EditorModel
    let id: UUID
    /// Where the mouse is on its bar, in the timeline's time.
    var at: Double?

    var body: some View {
        SplitItem(edit: edit, view: at, can: { edit.canSplitBlur(id, at: $0) }, split: { edit.splitBlur(id, at: $0) })
        Button("Duplicate") { edit.duplicateBlur(id) }
        Button("Delete") { edit.deleteBlur(id) }
    }
}

/// The settings of the selected blurs. A change is made to all of them.
struct BlurSettings: View {
    @ObservedObject var edit: EditorModel
    let blurs: [Blur]
    private var blur: Blur { blurs[0] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(blurs.count == 1 ? "This blur" : "All \(blurs.count) blurs").font(.system(size: 12, weight: .bold)).foregroundStyle(.quiet)
                Spacer()
            }
            row("Strength", blur.strength) { $0.strength = $1 }.howTo("How it looks", "How much it hides.")
            row("Soft edge", blur.feather) { $0.feather = $1 }.howTo("How it looks", "How gently it fades into the picture.")
            Toggle("Squares instead of blur", isOn: set(blur.pixels) { $0.pixels = $1 }).howTo("How it looks", "Hides it with big squares, like on the news.")
            if blurs.count == 1 {
                Toggle("It moves", isOn: Binding(get: { blur.moves }, set: { on in
                    let t = edit.head.recorded
                    edit.setMaskMoves(blur.id, on, at: t)
                }))
                .howTo("It moves")
                MaskNote(edit: edit, head: edit.head, blur: blur)
                if blur.moves { MoveNote(edit: edit, head: edit.head, blur: blur) }
                HStack {
                    Button("Start here") { edit.endBlur(blur.id, start: true) }
                    Button("End here") { edit.endBlur(blur.id, start: false) }
                }
                .howTo("When it shows", "Move to the spot first, then click. Or drag its ends on the timeline.")
            }
        }
        .font(.system(size: 13))
        .focusable(false)
        .padding(10)
        .plate(10)
    }

    private func set<T>(_ value: T, _ change: @escaping (inout Blur, T) -> Void) -> Binding<T> {
        Binding(get: { value }, set: { new in edit.changeBlurs(blurs.map(\.id)) { change(&$0, new) } })
    }

    private func row(_ name: String, _ value: Double, _ change: @escaping (inout Blur, Double) -> Void) -> some View {
        HStack {
            Text(name).frame(width: 70, alignment: .leading)
            LetGoSlider(value: value, moving: { new in edit.drag { t in for b in blurs { t.changeBlur(b.id) { change(&$0, new) } } } }) { new in
                edit.drag { t in for b in blurs { t.changeBlur(b.id) { change(&$0, new) } } }
                edit.endDrag("Change Masking")
            }
            .controlSize(.small)
        }
    }
}

/// What a mask that follows does where the playhead is, when that isn't plain to see.
private struct MaskNote: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var head: Playhead
    let blur: Blur

    var body: some View {
        if blur.covers(head.recorded), let parts = edit.maskParts(blur), parts.count != 1 {
            Text(parts.isEmpty ? "What it covers isn't shown here. It is covered again when it shows." : "It covers more than one thing here. Drag one to change only that.")
                .font(.system(size: 12)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MoveNote: View {
    let edit: EditorModel
    @ObservedObject var head: Playhead
    let blur: Blur

    var body: some View {
        HStack {
            Text(blur.keys.count == 1 ? "Go to another moment and drag it into place." : "\(blur.keys.count) places. It glides between them.")
                .font(.system(size: 12)).foregroundStyle(.quiet)
            if blur.keys.count > 1, blur.keys.contains(where: { abs($0.at - head.recorded) < Blur.sameMoment }) {
                Button("Remove this one") { let t = head.recorded; edit.changeBlur(blur.id) { $0.removeKey(at: t) } }.controlSize(.small).help("The blur no longer stops at this place.")
            }
        }
    }
}

/// Saves when let go, so one drag is one undo.
struct LetGoSlider: View {
    let value: Double
    var moving: (Double) -> Void = { _ in }
    let set: (Double) -> Void
    @State private var now: Double?

    var body: some View {
        Slider(value: Binding(get: { now ?? value }, set: { now = $0; moving($0) }), in: 0...1) { editing in
            if !editing, let new = now { set(new); now = nil }
        }
    }
}
