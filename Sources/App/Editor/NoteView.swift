import Document
import Editing
import SwiftUI

/// What None means, for a tooltip.
let noTagTip = "Just a note. It still comes with the export, and whoever edits decides."

/// Words in a note and on its bar. Typing and the finished note use the same, so the typed words don't move.
enum NoteText {
    static func size(_ picture: CGFloat) -> CGFloat { max(10, min(20, picture * 0.045)) }
    static func font(_ picture: CGFloat) -> NSFont { .systemFont(ofSize: size(picture), weight: .semibold) }
    static let padding = CGSize(width: 6, height: 3)

    /// How tall the box has to be for these words, with its padding.
    static func height(_ text: String, width: CGFloat, picture: CGFloat) -> CGFloat {
        let inner = max(width - padding.width * 2, 8)
        let words = text.isEmpty ? "A" : text
        let box = (words as NSString).boundingRect(with: CGSize(width: inner, height: CGFloat.greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font(picture)])
        // The field rounds each line up, so count the lines.
        let one = max(ceil(NSLayoutManager().defaultLineHeight(for: font(picture))), (size(picture) * 1.235).rounded())
        let lines = max(1, (box.height / NSLayoutManager().defaultLineHeight(for: font(picture))).rounded())
        return lines * one + padding.height * 2 + 2
    }

    /// A box grows with its words up to this much of the picture's height. Longer words scroll in it, so the picture stays in view.
    static let most = 0.45

    /// How tall a note's box is on a picture this tall: the size the person gave it, or what its words need, up to `most`.
    static func box(_ note: Note, _ words: String, width: CGFloat, picture: CGFloat) -> CGFloat {
        let one = height("A", width: width, picture: picture)
        if note.sized { return min(max(note.height * picture, one), picture) }
        let need = height(words, width: width, picture: picture), most = max(picture * most, one)
        return need > most ? most : min(max(note.height * picture, need), picture)
    }

    /// One line that fits, with an ellipsis if it doesn't.
    static func line(_ text: String, width: CGFloat, size: CGFloat = 11) -> String {
        let one = text.replacingOccurrences(of: "\n", with: " ")
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        func wide(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
        guard wide(one) > width else { return one }
        var lo = 0, hi = one.count
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if wide(String(one.prefix(mid)) + "\u{2026}") <= width { lo = mid } else { hi = mid - 1 }
        }
        return lo == 0 ? "" : String(one.prefix(lo)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }
}

extension Note.Placement {
    /// A small mark for the note's corner.
    var symbol: String {
        switch self {
        case .full: "arrow.up.left.and.arrow.down.right"
        case .beside: "rectangle.lefthalf.inset.filled"
        case .on: "person.crop.square"
        }
    }
}

extension Note {
    /// A note without an end lasts until the take ends.
    func shows(at t: Double) -> Bool { t >= start && (end.map { t < $0 } ?? true) }

    /// An export shows it longer than it is, because it is shorter than the shortest note the person set. Never one without an end.
    func isShort(_ minimum: Double, length: Double) -> Bool {
        guard minimum > 0, let end, start < length else { return false }
        return end - start < minimum - 0.001
    }

    /// Where an export has it end: as long as the shortest note, but not past the end of the take.
    func exportedEnd(_ minimum: Double, length: Double) -> Double? {
        guard let end, isShort(minimum, length: length) else { return nil }
        return min(start + minimum, length)
    }

    /// A new one around a place in the frame, kept inside it, and not exactly on top of one that shows then.
    static func new(at start: Double, x: Double, y: Double, beside others: [Note]) -> Note {
        var n = Note(start: start, x: 0, y: 0)
        n.x = min(max(x - n.width / 2, 0), 1 - n.width)
        n.y = min(max(y - n.height / 2, 0), 1 - n.height)
        for _ in 0..<12 where others.contains(where: { $0.shows(at: start) && abs($0.x - n.x) < 0.01 && abs($0.y - n.y) < 0.01 }) {
            n.x = n.x + 0.03 > 1 - n.width ? max(0, n.x - 0.06) : n.x + 0.03
            n.y = n.y + 0.03 > 1 - n.height ? max(0, n.y - 0.06) : n.y + 0.03
        }
        return n
    }

    /// With these words, and as tall as they need. nil: there are none, so there is no note.
    func saying(_ words: String, height: Double?) -> Note? {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        var n = self
        n.text = words
        n.fit(height: height)
        return n
    }

    /// Which row each note is on, so none overlap on the timeline.
    static func rows(_ notes: [Note], length: Double) -> [(note: Note, row: Int)] {
        var ends: [Double] = []
        return notes.sorted { $0.start < $1.start }.map { n in
            let row = ends.firstIndex { $0 <= n.start } ?? ends.count
            if row == ends.count { ends.append(0) }
            ends[row] = n.end ?? max(length, n.start)
            return (n, row)
        }
    }

    static let smallest = 0.04

    /// The smallest box a person can make, in points on the screen.
    static let least = CGSize(width: 120, height: 60)

    /// A corner (0 or 1 across, 0 or 1 down) or the middle of a side (0.5 for the way it doesn't move) dragged to a place in the frame.
    /// `least` is the smallest it gets, as shares of the frame. One that is smaller already doesn't grow for it.
    mutating func resize(corner gx: Double, _ gy: Double, to p: CGPoint, least: CGSize = CGSize(width: smallest, height: smallest)) {
        let px = min(max(Double(p.x), 0), 1), py = min(max(Double(p.y), 0), 1)
        let x2 = x + width, y2 = y + height, lw = min(Double(least.width), width), lh = min(Double(least.height), height)
        if gx == 0 { x = min(px, x2 - lw); width = x2 - x } else if gx == 1 { width = max(px - x, lw) }
        if gy == 0 { y = min(py, y2 - lh); height = y2 - y } else if gy == 1 { height = max(py - y, lh) }
        sized = true
    }

    /// Moved this far, as shares of the frame, and still inside it.
    mutating func move(_ dx: Double, _ dy: Double) {
        x = min(max(x + dx, 0), max(0, 1 - width))
        y = min(max(y + dy, 0), max(0, 1 - height))
    }
}

/// Where the picture is, in a view this big.
func pictureRect(_ frame: CGSize, in size: CGSize) -> CGRect {
    guard frame.width > 0, frame.height > 0 else { return .zero }
    let k = min(size.width / frame.width, size.height / frame.height)
    let w = frame.width * k, h = frame.height * k
    return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
}

/// Resolve the click in the hosting view when the menu opens, before moving to a menu item.
@MainActor final class MenuLocation {
    weak var surface: NSView?

    var point: CGPoint? {
        guard let surface, let window = surface.window else { return nil }
        let at: CGPoint
        if let event = NSApp.currentEvent, event.window === window,
           event.type == .rightMouseDown || event.type == .leftMouseDown {
            at = event.locationInWindow
        } else {
            at = window.mouseLocationOutsideOfEventStream
        }
        let p = surface.convert(at, from: nil)
        return surface.bounds.contains(p) ? CGPoint(x: p.x, y: surface.bounds.maxY - p.y) : nil
    }

    func position(_ frame: CGSize) -> CGPoint? {
        guard let point, let surface else { return nil }
        let v = pictureRect(frame, in: surface.bounds.size)
        guard v.contains(point) else { return nil }
        return CGPoint(x: (point.x - v.minX) / v.width, y: (point.y - v.minY) / v.height)
    }
}

struct MenuSurface: NSViewRepresentable {
    final class Plane: NSView {}
    let location: MenuLocation
    func makeNSView(context: Context) -> NSView {
        let view = Plane()
        location.surface = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { location.surface = view }
}

extension EnvironmentValues {
    @Entry var pictureNote: (EditorModel, MenuLocation)?
}

/// The editor's picture, camera cards, masks and overlays each own a separate menu.
struct PictureNoteAction: View {
    @Environment(\.pictureNote) private var target

    var body: some View {
        if let (edit, location) = target, !edit.original, edit.blurTool == nil, edit.typing == nil,
           let p = location.position(edit.frameSize) {
            Button("Add Another Note Here") { edit.addNote(x: p.x, y: p.y) }.howTo("Note")
            Divider()
        }
    }
}

/// Under the other layers: a click plays or pauses, a double-click starts a note.
struct NoteClicks: View {
    @ObservedObject var edit: EditorModel
    /// Before the first click of two. That one plays or pauses right away, without waiting for a second.
    @State private var first: (when: Date, playing: Bool, at: Double?) = (.distantPast, false, nil)

    var body: some View {
        GeometryReader { geo in
            Color.clear.contentShape(Rectangle())
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { g in
                    guard edit.blurTool == nil, edit.typing == nil else { return }
                    let v = pictureRect(edit.frameSize, in: geo.size)
                    guard v.width > 1, v.contains(g.location) else { return }
                    edit.pause()
                    if !first.playing, let at = first.at { edit.seek(at) }
                    edit.addNote(x: (g.location.x - v.minX) / v.width, y: (g.location.y - v.minY) / v.height, playing: first.playing)
                })
                .simultaneousGesture(TapGesture().onEnded {
                    guard edit.typing == nil else { return }
                    if Date().timeIntervalSince(first.when) > NSEvent.doubleClickInterval { first = (Date(), edit.playing, edit.head.inside == 0 ? edit.head.time : nil) }
                    if case .note? = edit.selection { edit.clearSelection(); return }
                    guard Date().timeIntervalSince(edit.notedAt) > 0.4 else { return }
                    switch edit.selection {
                    case .blur?, .layer?, .card?: edit.clearSelection()
                    default: edit.togglePlay()
                    }
                })
        }
    }
}

/// Over the picture: the notes that are on now, to move, resize and type into.
struct NoteLayer: View {
    @ObservedObject var edit: EditorModel

    var body: some View {
        GeometryReader { geo in
            let v = pictureRect(edit.frameSize, in: geo.size)
            if v.width > 1, !edit.original {
                NoteSet(edit: edit, head: edit.head, v: v)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .coordinateSpace(name: "notes")
            }
        }
    }
}

/// Watches only the playhead, so the rest of the editor isn't redrawn as it moves.
private struct NoteSet: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var head: Playhead
    let v: CGRect

    var body: some View {
        let t = head.recorded, typing = edit.typing
        ZStack(alignment: .topLeading) {
            ForEach(edit.timeline.notes ?? []) { n in
                if let typing, typing.id == n.id {
                    NoteBox(edit: edit, note: typing, v: v, typing: true, canEnd: edit.canEndNoteHere(n.id)).zIndex(2)
                } else if n.shows(at: t) {
                    NoteBox(edit: edit, note: n, v: v, typing: false, canEnd: edit.canEndNoteHere(n.id))
                        .zIndex(edit.selection == .note(n.id) ? 1 : 0)
                }
            }
            if let typing, edit.typingNew { NoteBox(edit: edit, note: typing, v: v, typing: true, canEnd: false) }
            if (edit.timeline.notes ?? []).filter({ $0.shows(at: t) }).count >= 2 {
                Button { edit.clearScreen() } label: {
                    Text("Clear screen").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4).background(.black.opacity(0.8), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.6), lineWidth: 1))
                }
                .buttonStyle(.plain).focusable(false)
                .fixedSize()
                .position(x: v.maxX - 54, y: v.minY + 18)
                .howTo("Clear screen")
            }
        }
    }
}

private struct NoteBox: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var kits: NoteKitStore
    let note: Note
    let v: CGRect
    let typing: Bool
    /// The playhead is past its start, so it can end there.
    let canEnd: Bool
    @State private var over = false
    /// What is typed so far. The box is as tall as it needs to be for it.
    @State private var draft: String
    /// Where the box is in the window. A click on its edge while typing leaves it open.
    @State private var place = CGRect.zero

    init(edit: EditorModel, note: Note, v: CGRect, typing: Bool, canEnd: Bool) {
        self.edit = edit
        kits = edit.kits
        self.note = note
        self.v = v
        self.typing = typing
        self.canEnd = canEnd
        _draft = State(initialValue: note.text)
    }

    private var on: Bool { edit.selection == .note(note.id) }
    private var twoLines: Bool { v.width < 580 }
    /// The room the tags and the placements take, with a little space. A link in the small field takes less.
    private var chips: CGSize {
        if edit.linkNote == note.id { return CGSize(width: LinkField.width, height: 32) }
        return NoteChips.size(tags: kits.kit.tags.count, twoLines: twoLines)
    }
    /// No room under it for the tags.
    private var above: Bool { rect.maxY + chips.height > v.maxY }

    private var rect: CGRect { box(note) }

    /// As tall as it was made, or as its words need, and inside the picture.
    private func box(_ n: Note) -> CGRect {
        let w = n.width * v.width, h = NoteText.box(n, typing ? draft : n.text, width: w, picture: v.height)
        return CGRect(x: v.minX + n.x * v.width, y: max(v.minY, min(v.minY + n.y * v.height, v.maxY - h)), width: w, height: h)
    }

    /// A drag starts from the box as it is seen. One that was saved taller than that could not move.
    private func drag(_ change: (inout Note) -> Void) {
        edit.dragNote(note.id) {
            let r = box($0)
            $0.y = (r.minY - v.minY) / v.height
            $0.height = r.height / v.height
            change(&$0)
        }
    }

    private var moving: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("notes"))
            .onChanged { g in
                if !typing { edit.selection = .note(note.id) }
                drag { $0.move(g.translation.width / v.width, g.translation.height / v.height) }
            }
            .onEnded { _ in edit.endNoteDrag("Move Note") }
    }
    private var color: Color { kits.kit.color(note.tag) }
    /// The corners and the middles of the sides. A box too small for them all has only its corners.
    static func grips(_ size: CGSize) -> [(Double, Double)] {
        [(0, 0), (1, 0), (0, 1), (1, 1)] + (size.height >= 56 ? [(0, 0.5), (1, 0.5)] : []) + (size.width >= 100 ? [(0.5, 1)] : [])
    }

    private func share(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - v.minX) / v.width, y: (p.y - v.minY) / v.height) }

    var body: some View {
        let r = rect
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.8))
            RoundedRectangle(cornerRadius: 6).stroke(on || typing ? .white : color, style: StrokeStyle(lineWidth: on ? 2 : 1.5, dash: on ? [] : [5, 3]))
            if typing {
                NoteField(text: $draft, picture: v.height, stays: { place.insetBy(dx: -NoteFrame.outside, dy: -NoteFrame.outside).contains($0) }) { edit.finishNote(draft, height: r.height / v.height) } drop: { edit.cancelNote() }
            } else {
                NoteWords(text: note.text, size: r.size, picture: v.height)
            }
            HStack(spacing: 3) {
                if let tag = note.tag {
                    Text(kits.kit.label(tag)).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 1).background(color, in: Capsule())
                }
                // Small marks, so the badges never run into the X: where it goes, and a link.
                if note.placement != nil || note.link != nil {
                    HStack(spacing: 3) {
                        if let place = note.placement { Image(systemName: place.symbol) }
                        if note.link != nil { Image(systemName: "link") }
                    }
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2).background(.gray.opacity(0.85), in: Capsule())
                }
            }
            .offset(x: 4, y: -7).allowsHitTesting(false)
        }
        .frame(width: r.width, height: r.height)
        .contentShape(Rectangle())
        .background { GeometryReader { geo in Color.clear.onAppear { place = geo.frame(in: .global) }.onChange(of: geo.frame(in: .global)) { _, now in place = now } } }
        .overlay { if typing { NoteFrame(inside: r.minY - v.minY < NoteFrame.outside).gesture(moving) } }
        .overlay { if on || typing { handles(r) } }
        .overlay(alignment: .topTrailing) {
            if (on || over) && !typing {
                Button { edit.endNote(note.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 18, height: 18).background(.red, in: Circle())
                }
                .buttonStyle(.plain).focusable(false)
                .offset(x: 6, y: -6)
                .howTo("End a note")
            }
        }
        .overlay(alignment: above ? .top : .bottom) {
            if on || typing {
                Group {
                    if edit.linkNote == note.id {
                        LinkField(edit: edit, id: note.id, link: note.link)
                    } else {
                        NoteChips(kit: kits.kit, note: note, twoLines: twoLines, pick: { edit.tagNote(note.id, $0) }, place: { edit.placeNote(note.id, $0) }, style: { edit.styleNote(note.id, $0) }, use: {
                            if typing { edit.finishNote(draft, height: r.height / v.height) }
                            edit.useTransitions([note.id])
                        }, link: {
                            // The words are kept, and the small field takes the typing.
                            if typing { edit.finishNote(draft, height: r.height / v.height) }
                            edit.editLink(note.id)
                        }, end: .init(name: "End here", on: canEnd, tip: canEnd ? "The note stops where the playhead is, and is kept." : "Play or move to where the note should stop, then click End here.") {
                            if typing { edit.finishNote(draft, height: r.height / v.height) }
                            edit.endNoteHere(note.id)
                        })
                    }
                }
                .offset(x: min(max(r.midX, v.minX + chips.width / 2), max(v.maxX - chips.width / 2, v.midX)) - r.midX, y: above ? -chips.height : chips.height)
            }
        }
        .onHover { over = $0 }
        .gesture(typing ? nil : moving)
        .onTapGesture(count: 2) { if !typing { edit.editNote(note.id) } }
        .onTapGesture { if !typing { edit.selection = .note(note.id) } }
        .pointer(typing ? nil : .move)
        .contextMenu {
            if !typing {
                PictureNoteAction()
                NoteMenu(edit: edit, id: note.id)
            }
        }
        .howTo("Note")
        // Position expands to the whole preview. Only the box owns these gestures and menu.
        .position(x: r.midX, y: r.midY)
    }

    private func handles(_ r: CGRect) -> some View {
        let grips = Self.grips(r.size)
        return ZStack {
            ForEach(grips.indices, id: \.self) { i in
                let (gx, gy) = grips[i]
                Circle().fill(.white).frame(width: 10, height: 10).shadow(radius: 2)
                    .frame(width: 18, height: 18).contentShape(Rectangle())
                    .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("notes"))
                        .onChanged { g in
                            let p = share(g.location), least = CGSize(width: Note.least.width / v.width, height: Note.least.height / v.height)
                            drag { $0.resize(corner: gx, gy, to: p, least: least) }
                        }
                        .onEnded { _ in edit.endNoteDrag("Resize Note") })
                    .pointer(.resize(gx, gy))
                    .position(x: gx * r.width, y: gy * r.height)
            }
        }
    }
}

/// A note's words. More than its box has room for scroll with the wheel, with a bar that shows there is more.
/// Not a ScrollView: that keeps the mouse to itself, and the note could not be dragged by its words.
private struct NoteWords: View {
    let text: String
    let size: CGSize
    let picture: CGFloat
    @StateObject private var wheel = NoteWheel()

    var body: some View {
        let tall = NoteText.height(text, width: size.width, picture: picture), most = tall > size.height + 1 ? tall - size.height : 0, at = min(wheel.at, most)
        Text(text).font(.system(size: NoteText.size(picture), weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, NoteText.padding.width).padding(.vertical, NoteText.padding.height)
            .frame(width: size.width, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: -at)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .topTrailing) {
                if most > 0 {
                    let room = size.height - 16, bar = max(12, room * size.height / tall)
                    Capsule().fill(.white.opacity(0.55)).frame(width: 3, height: bar)
                        .offset(x: -2, y: 8 + (room - bar) * at / most).allowsHitTesting(false)
                }
            }
            .background { GeometryReader { geo in Color.clear.onAppear { wheel.place = geo.frame(in: .global) }.onChange(of: geo.frame(in: .global)) { _, now in wheel.place = now } } }
            .onAppear { wheel.most = most; wheel.listen() }
            .onChange(of: most) { _, now in wheel.most = now }
            .onDisappear { wheel.stop() }
    }
}

/// Takes the wheel while the mouse is over a note with more words than fit.
@MainActor
final class NoteWheel: ObservableObject {
    @Published private(set) var at: CGFloat = 0
    var most: CGFloat = 0 { didSet { if at > most { at = most } } }
    /// In the window, from its top left.
    var place = CGRect.zero
    private var events: Any?

    func listen() {
        guard events == nil else { return }
        events = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let tall = event.window?.contentView?.bounds.height else { return event }
            let p = event.locationInWindow, lines = event.hasPreciseScrollingDeltas ? 1.0 : 12.0
            return self.scroll(event.scrollingDeltaY * lines, at: CGPoint(x: p.x, y: tall - p.y)) ? nil : event
        }
    }

    func stop() {
        if let events { NSEvent.removeMonitor(events) }
        events = nil
    }

    /// Whether it was this note's to take.
    func scroll(_ by: CGFloat, at p: CGPoint) -> Bool {
        guard most > 0, place.contains(p) else { return false }
        at = min(max(at - by, 0), most)
        return true
    }
}

/// Around a note while it is typed, where the words take the mouse: a band to drag it by, with a small grip at the top that shows it.
struct NoteFrame: View {
    /// How far the band reaches outside the box. It takes a little of the inside too.
    static let outside: CGFloat = 9
    /// At the top of the picture there is no room over the box, so the grip is in its edge.
    var inside = false

    var body: some View {
        GeometryReader { geo in
            let out = CGRect(origin: .zero, size: geo.size).insetBy(dx: -Self.outside, dy: -Self.outside)
            ZStack {
                Capsule().fill(.white).frame(width: 36, height: 6).shadow(radius: 2).position(x: geo.size.width / 2, y: inside ? 3 : -3)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Band(out: out), eoFill: true)
        }
        .pointer(.move)
        .help("Drag to move the note")
    }

    private struct Band: Shape {
        let out: CGRect
        func path(in rect: CGRect) -> Path {
            var p = Path(out)
            p.addRect(rect.insetBy(dx: 3, dy: 3))
            return p
        }
    }
}

/// Return or clicking away keeps the words, Esc does not. Option or Shift Return starts a new line.
struct NoteField: View {
    @Binding var text: String
    let picture: CGFloat
    var help = "Note"
    /// Clicks there, from the top left of the window, leave it open.
    var stays: (CGPoint) -> Bool = { _ in false }
    let keep: () -> Void
    let drop: () -> Void
    @FocusState private var focused: Bool
    @State private var clicks: Any?

    var body: some View {
        // Longer words than the box has room for scroll in it.
        ScrollView(.vertical) {
            TextField("Write a note", text: $text, axis: .vertical)
                .lineLimit(1...)
                .textFieldStyle(.plain).font(.system(size: NoteText.size(picture), weight: .semibold)).foregroundStyle(.white)
                .focused($focused)
                .padding(.horizontal, NoteText.padding.width).padding(.vertical, NoteText.padding.height)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
        // A bar would take room from the words, and they would wrap another way than in the finished note.
        .scrollIndicators(.never)
        .onSubmit(keep)
        .onExitCommand(perform: drop)
        .onChange(of: focused) { _, now in if !now { keep() } }
        .onAppear {
            focused = true
            clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { event in
                if event.type == .keyDown { return Self.newLine(event) ? nil : event }
                let hit = event.window?.contentView.flatMap { $0.hitTest($0.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow) }
                let at = event.locationInWindow, tall = event.window?.contentView?.bounds.height ?? 0
                if !(hit is NSText || hit is NSTextField), !stays(CGPoint(x: at.x, y: tall - at.y)) { DispatchQueue.main.async(execute: keep) }
                return event
            }
        }
        .onDisappear { if let clicks { NSEvent.removeMonitor(clicks) } }
        .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { note in
            guard let words = note.object as? NSTextView else { return }
            // Once the field is as tall as its words.
            DispatchQueue.main.async { if focused, words.window?.firstResponder === words { Self.showCaret(words) } }
        }
        .howTo(help)
    }

    /// Scrolls the box so the caret is in it. The field grows with its words, so it never scrolls by itself.
    static func showCaret(_ words: NSTextView) {
        guard let scroll = words.enclosingScrollView, let layout = words.layoutManager, let box = words.textContainer else { return }
        let range = words.selectedRange(), length = (words.string as NSString).length
        guard range.length == 0 else { return }
        layout.ensureLayout(for: box)
        var line = range.location >= length && layout.extraLineFragmentTextContainer != nil ? layout.extraLineFragmentRect
            : layout.numberOfGlyphs == 0 ? .zero : layout.lineFragmentRect(forGlyphAt: min(layout.glyphIndexForCharacter(at: range.location), layout.numberOfGlyphs - 1), effectiveRange: nil)
        guard line.height > 0, let page = scroll.documentView else { return }
        line = page.convert(line.offsetBy(dx: words.textContainerOrigin.x, dy: words.textContainerOrigin.y), from: words).insetBy(dx: 0, dy: -NoteText.padding.height)
        let seen = scroll.contentView.bounds
        let top = line.minY < seen.minY ? line.minY : line.maxY > seen.maxY ? line.maxY - seen.height : seen.minY
        guard top != seen.minY else { return }
        scroll.contentView.scroll(to: NSPoint(x: seen.minX, y: max(0, min(top, page.frame.height - seen.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// Shift Enter makes a new line. macOS only does it with Option, and would keep the note.
    static func newLine(_ event: NSEvent) -> Bool {
        guard event.keyCode == 36, event.modifierFlags.intersection([.shift, .option, .command, .control]) == .shift, let words = event.window?.firstResponder as? NSTextView else { return false }
        words.insertNewlineIgnoringFieldEditor(nil)
        return true
    }
}

/// What a note asks for, one click each, with a tooltip on every one. A tag is set the moment the mouse goes down, so typing a note goes on.
struct TagChips: View {
    let kit: NoteKit
    let tag: Note.Tag?
    var twoLines = false
    let pick: (Note.Tag?) -> Void

    /// How many chips are in a line.
    static func perLine(twoLines: Bool) -> Int { twoLines ? 6 : 11 }

    var body: some View {
        let all: [Note.Tag?] = kit.tags.map { Note.Tag($0.id) } + [nil], size = Self.perLine(twoLines: twoLines)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(stride(from: 0, to: all.count, by: size)), id: \.self) { from in
                HStack(spacing: 3) { ForEach(Array(from..<min(from + size, all.count)), id: \.self) { chip(all[$0]) } }
            }
        }
        .fixedSize()
    }

    private func chip(_ t: Note.Tag?) -> some View {
        let on = tag == t, color = kit.color(t) == .yellow ? Color.gray : kit.color(t), name = t.map { kit.label($0) } ?? "None"
        return Text(name).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(on ? color : color.opacity(0.35), in: Capsule())
            .overlay(Capsule().stroke(.white, lineWidth: on ? 1.5 : 0))
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !on { pick(t) } })
            .help(kit.tip(t))
            .accessibilityLabel(name)
    }
}

/// The tags, and under them where the picture goes and the link, in one dark strip. Each is set the moment the mouse goes down.
struct NoteChips: View {
    let kit: NoteKit
    let note: Note
    var twoLines = false
    let pick: (Note.Tag?) -> Void
    let place: (Note.Placement?) -> Void
    /// On a Transition note, which is always the whole film, the styles are where the places are on the others.
    let style: (FilmTransition) -> Void
    /// Puts the transition on the film now. nil: not here.
    var use: (() -> Void)?
    /// nil: not here.
    var link: (() -> Void)?
    var end: End?

    /// The button that ends the note at this moment.
    struct End {
        let name: String, on: Bool, tip: String
        let act: () -> Void
    }

    /// The room the strip takes, with a little space.
    static func size(tags: Int, twoLines: Bool) -> CGSize {
        let lines = Int((Double(tags + 1) / Double(TagChips.perLine(twoLines: twoLines))).rounded(.up))
        return CGSize(width: twoLines ? 320 : 570, height: (lines <= 1 ? 26.0 : Double(lines) * 22) + (twoLines ? 45 : 25))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            TagChips(kit: kit, tag: note.tag, twoLines: twoLines, pick: pick)
            HStack(spacing: 3) {
                if note.isTransition {
                    ForEach(FilmTransition.allCases, id: \.self) { s in chip(s.name, s.meaning, note.look == s) { style(s) } }
                } else {
                    ForEach(Note.Placement.allCases, id: \.self) { p in chip(p.name, p.meaning, note.placement == p) { place(p) } }
                    chip(Note.Placement.youDecide, Note.Placement.youDecideMeaning, note.placement == nil) { place(nil) }
                }
                if !twoLines { line; more }
            }
            // A small picture has no room for it all in one row.
            if twoLines { HStack(spacing: 3) { more } }
        }
        .fixedSize()
        .padding(3).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 11))
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 12).padding(.horizontal, 2) }

    @ViewBuilder private var more: some View {
        if note.isTransition {
            if let use { chip("Use now", "Puts it on the film, from where this note starts to where it ends. The note goes away. Undo brings it back.", false, symbol: "checkmark", use) }
        } else if let link { chip("Link", note.link ?? "Add the web address of an article or photo to show here.", note.link != nil, symbol: "link", link) }
        if let end {
            if link != nil { line }
            NoteEndButton(end: end)
        }
    }

    private func chip(_ name: String, _ tip: String, _ on: Bool, symbol: String? = nil, _ act: @escaping () -> Void) -> some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(name).font(.system(size: 10, weight: .bold)).lineLimit(1)
        }
        .foregroundStyle(on ? Color.black : Color.white)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(on ? Color.white : Color.white.opacity(0.18), in: Capsule())
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !on || symbol != nil { act() } })
        .help(tip)
        .accessibilityLabel(name)
    }
}

/// Ends a note at this moment. Not the keyboard's, so typing and the recording keys are left alone.
struct NoteEndButton: View {
    let end: NoteChips.End

    var body: some View {
        Button(action: end.act) {
            HStack(spacing: 3) {
                Image(systemName: "stop.fill").font(.system(size: 8, weight: .bold))
                Text(end.name).font(.system(size: 10, weight: .bold)).lineLimit(1)
            }
            .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 2)
            .background(Kit.stop, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).fixedSize()
        .disabled(!end.on).opacity(end.on ? 1 : 0.45)
        .help(end.tip)
    }
}

/// One small line for a note's link, in place of the chips. Enter keeps it, Esc leaves it as it was, and empty takes it off.
struct LinkField: View {
    let edit: EditorModel
    let id: UUID
    let link: String?
    @State private var text: String
    @State private var bad = false
    @State private var over = false
    @FocusState private var focused: Bool

    static let width: CGFloat = 330

    init(edit: EditorModel, id: UUID, link: String?) {
        self.edit = edit
        self.id = id
        self.link = link
        _text = State(initialValue: link ?? "")
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "link").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            TextField("Web address of the article or photo", text: $text)
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.white)
                .focused($focused)
                .onSubmit { keep() }
                .onExitCommand { over = true; edit.closeLink() }
                .onChange(of: text) { _, _ in bad = false }
                .onChange(of: focused) { _, now in if !now, !over { keep(quiet: true) } }
                .help("Paste the web address of the article or photo to show here. Empty takes the link off.")
            if bad { Text("Not a web address").font(.system(size: 10, weight: .bold)).foregroundStyle(.red.opacity(0.9)).fixedSize() }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(width: Self.width)
        .background(.black.opacity(0.85), in: Capsule())
        .overlay(Capsule().stroke(bad ? Color.red : Color.white.opacity(0.6), lineWidth: 1).allowsHitTesting(false))
        .onAppear { focused = true }
    }

    private func keep(quiet: Bool = false) {
        if edit.setLink(id, text) { over = true; return }
        if quiet { over = true; edit.closeLink() } else { bad = true }
    }
}

/// The same menu on the picture and on the Notes row.
struct NoteMenu: View {
    let edit: EditorModel
    let id: UUID
    /// Where the mouse is on its bar, in the timeline's time.
    var at: Double?

    var body: some View {
        let tag = edit.note(id)?.tag, place = edit.note(id)?.placement, link = edit.note(id)?.link, kit = edit.kits.kit
        if edit.canEndNoteHere(id) { Button("End Here") { edit.endNoteHere(id) }.howTo("End a note") }
        Button("Edit Text") { edit.editNote(id) }.howTo("Note")
        SplitItem(edit: edit, view: at, can: { edit.canSplitNote(id, at: $0) }, split: { edit.splitNote(id, at: $0) })
        Button("Duplicate") { edit.duplicateNote(id) }.howTo("Duplicate a note")
        Divider()
        // A menu may not show a tooltip, so each item says it in the item too.
        ForEach(kit.tags) { t in
            let words = t.name + ": " + t.meaning
            Button { edit.tagNote(id, Note.Tag(t.id)) } label: { if tag?.rawValue == t.id { Label(words, systemImage: "checkmark") } else { Text(words) } }.help(t.meaning).howTo("Tag a note")
        }
        Button { edit.tagNote(id, nil) } label: { if tag == nil { Label("None: " + noTagTip, systemImage: "checkmark") } else { Text("None: " + noTagTip) } }.help(noTagTip).howTo("Tag a note")
        Divider()
        if let n = edit.note(id), n.isTransition {
            Button("Use Transition Now") { edit.useTransitions([id]) }.howTo("Transition")
            Menu("Transition Style") {
                ForEach(FilmTransition.allCases, id: \.self) { s in
                    Button { edit.styleNote(id, s) } label: { if n.look == s { Label(s.name + ": " + s.meaning, systemImage: "checkmark") } else { Text(s.name + ": " + s.meaning) } }.help(s.meaning)
                }
            }.howTo("Transition")
        }
        // A menu may not show a tooltip, so each item says it in the item too.
        Menu("Where It Goes") {
            ForEach(Note.Placement.allCases, id: \.self) { p in
                Button { edit.placeNote(id, p) } label: { if place == p { Label(p.name + ": " + p.meaning, systemImage: "checkmark") } else { Text(p.name + ": " + p.meaning) } }.help(p.meaning)
            }
            Button { edit.placeNote(id, nil) } label: { if place == nil { Label(Note.Placement.youDecide + ": " + Note.Placement.youDecideMeaning, systemImage: "checkmark") } else { Text(Note.Placement.youDecide + ": " + Note.Placement.youDecideMeaning) } }
        }.howTo("Where a note goes")
        Button(link == nil ? "Add Link..." : "Change Link...") { edit.editLink(id) }.howTo("Link a note")
        if link != nil { Button("Remove Link") { edit.setLink(id, "") }.howTo("Link a note") }
        Divider()
        Button("Delete Note") { edit.deleteNote(id) }.howTo("Delete a note")
    }
}

/// All the words of a note, on white, over its bar. It shows after a moment and never takes a click.
struct NoteTip: View {
    let note: Note
    let kit: NoteKit
    /// How long the take is, to tell if the note is shorter than the shortest.
    var length: Double = .infinity
    /// Where the mouse came onto the row, and how wide the row is.
    let at: Double, width: Double
    @State private var shown = false

    private static let font = NSFont.systemFont(ofSize: 13)

    /// As wide as its words need, up to 320 and what fits in the row.
    static func cardWidth(_ text: String, row: Double) -> Double {
        let box = (text as NSString).boundingRect(with: CGSize(width: 304, height: CGFloat.greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], attributes: [.font: font])
        return min(max(ceil(box.width) + 20, 220), 320, max(row - 8, 80))
    }

    var body: some View {
        let w = Self.cardWidth(note.text, row: width)
        VStack(alignment: .leading, spacing: 4) {
            if let tag = note.tag {
                Text(kit.label(tag)).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(kit.color(tag), in: Capsule())
            }
            Text(note.text).font(.system(size: 13)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
            if note.isTransition { Label(note.look.name, systemImage: "rectangle.split.1x2").font(.system(size: 11)).foregroundStyle(.black.opacity(0.7)) }
            else if let place = note.placement { Label(place.name, systemImage: "rectangle.on.rectangle").font(.system(size: 11)).foregroundStyle(.black.opacity(0.7)) }
            if let link = note.link { Label(link, systemImage: "link").font(.system(size: 11)).foregroundStyle(.black.opacity(0.7)).lineLimit(1).truncationMode(.middle) }
            if note.isShort(kit.minimumNoteLength, length: length) {
                Text("Short note: it will last \(kit.minimumText) in exports. This note itself is not changed.").font(.system(size: 11, weight: .medium)).foregroundStyle(.black.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
            }
            Text("Double-click to edit. Cmd or Shift and drag to move it. Right-click for more.").fixedSize(horizontal: false, vertical: true).font(.system(size: 10)).foregroundStyle(.gray)
        }
        .padding(8)
        .frame(width: w, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white).shadow(color: .black.opacity(0.35), radius: 4, y: 2))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.black.opacity(0.25), lineWidth: 1))
        .padding(.leading, min(max(at - w / 2, 4), max(width - w - 4, 4)))
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(false)
        .task(id: note.id) {
            shown = false
            try? await Task.sleep(for: .milliseconds(200))
            shown = true
        }
    }
}
