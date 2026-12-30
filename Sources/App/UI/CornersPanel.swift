import Document
import Render
import SwiftUI

/// A desk or a board as it was filmed, with its four corners to drag. The same one while recording and in the editor.
struct CornersPanel: View {
    let look: FilmedScreen
    let still: () async -> CGImage?
    /// The corners, and whether the drag is over. nil: all of the picture.
    let set: ([CGPoint]?, Bool) -> Void
    let close: () -> Void
    @State private var image: CGImage?
    /// While one is dragged.
    @State private var moving: [CGPoint]?
    @State private var missed = false
    @State private var finding = false

    /// A picture that is there already, for tests.
    init(look: FilmedScreen, image: CGImage? = nil, still: @escaping () async -> CGImage?, set: @escaping ([CGPoint]?, Bool) -> Void, close: @escaping () -> Void) {
        self.look = look
        self.still = still
        self.set = set
        self.close = close
        _image = State(initialValue: image)
    }

    private var corners: [CGPoint] { moving ?? look.usable ?? FilmedScreen.whole }
    /// Only turned, so up is up while the corners are dragged.
    private var turned: CGImage? { image.map { FilmedPicture.image($0, FilmedScreen(screen: look.screen, kind: look.kind, turns: look.turns)) } }

    var body: some View {
        GeometryReader { geo in
            let width = min(620, geo.size.width - 40)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Straighten the \(look.kind.name.lowercased())").font(.kit(.title))
                    Spacer()
                    Button("Done", action: close).buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
                }
                if let turned {
                    CornersView(image: turned, corners: corners.map(look.turned)) { new, done in
                        let raw = new.map(look.unturned)
                        moving = done ? nil : raw
                        missed = false
                        set(raw, done)
                    }
                } else {
                    Color.black.opacity(0.4).aspectRatio(4 / 3, contentMode: .fit).overlay { ProgressView().controlSize(.small) }
                }
                ViewThatFits(in: .horizontal) {
                    HStack { words; Spacer(minLength: 8); buttons }
                    VStack(alignment: .leading, spacing: 8) { words; buttons }
                }
            }
            .padding(14)
            .frame(width: max(200, width))
            .floatingGlass()
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .focusable(false)
        .task { if image == nil { image = await still() } }
    }

    private var words: some View {
        Text(missed ? "No board was clear enough. Drag the corners." : "Drag each corner onto a corner of the \(look.kind == .board ? "board" : "sheet").").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button("Find it") { find() }.disabled(image == nil || finding).howTo("Straighten a whiteboard", "Looks for the corners again by itself.")
            Button("Whole picture") { set(nil, true) }.disabled(look.usable == nil).howTo("Straighten a whiteboard", "Shows all that was filmed.")
        }
        .buttonStyle(.pill).fixedSize()
    }

    private func find() {
        guard let image else { return }
        finding = true
        Task {
            // The newest picture: the phone may have been moved since this one.
            let now = await still() ?? image
            let found = await Task.detached(priority: .userInitiated) { BoardFinder.corners(in: now) }.value
            self.image = now
            finding = false
            missed = found == nil
            if let found { set(found, true) }
        }
    }
}

/// The picture, dark outside the corners, with a round grip on each.
struct CornersView: View {
    let image: CGImage, corners: [CGPoint]
    /// The new corners, in the order they came, and whether the drag is over.
    let change: ([CGPoint], Bool) -> Void
    @State private var held: Int?

    private static let names = ["Top left corner", "Top right corner", "Bottom right corner", "Bottom left corner"]

    var body: some View {
        Image(decorative: image, scale: 1).resizable().aspectRatio(CGFloat(image.width) / CGFloat(max(1, image.height)), contentMode: .fit)
            .frame(maxHeight: 420)
            .overlay {
                GeometryReader { geo in
                    let s = geo.size, at = corners.map { CGPoint(x: $0.x * s.width, y: $0.y * s.height) }
                    let shape = Path { p in p.addLines(at); p.closeSubpath() }
                    Path { p in p.addRect(CGRect(origin: .zero, size: s)); p.addPath(shape) }.fill(.black.opacity(0.5), style: FillStyle(eoFill: true)).allowsHitTesting(false)
                    shape.stroke(.white, lineWidth: 1.5).allowsHitTesting(false)
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(.white.opacity(held == i ? 0.35 : 0.9)).overlay(Circle().stroke(.black.opacity(0.6), lineWidth: 1))
                            .frame(width: 18, height: 18).contentShape(Circle().inset(by: -10))
                            .position(at.indices.contains(i) ? at[i] : .zero)
                            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("corners")).onChanged { drag(i, $0.location, s, false) }.onEnded { drag(i, $0.location, s, true) })
                            .accessibilityLabel(Self.names[i])
                    }
                }
                .coordinateSpace(name: "corners")
            }
            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
            .frame(maxWidth: .infinity)
            .howTo("Straighten a whiteboard", "Drag each corner to where it is on the board.")
    }

    private func drag(_ i: Int, _ to: CGPoint, _ size: CGSize, _ done: Bool) {
        held = done ? nil : i
        guard let new = Self.moved(corners, i, to: CGPoint(x: to.x / max(1, size.width), y: to.y / max(1, size.height))) else { if done { change(corners, true) }; return }
        change(new, done)
    }

    /// A corner somewhere else, inside the picture. nil: the four would not make a shape any more.
    static func moved(_ all: [CGPoint], _ i: Int, to p: CGPoint) -> [CGPoint]? {
        guard all.indices.contains(i) else { return nil }
        var new = all
        new[i] = CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
        return FilmedScreen.works(new) ? new : nil
    }
}

extension FilmedScreen.Kind {
    var icon: String { self == .desk ? "lamp.desk.fill" : "pencil.and.scribble" }
}
