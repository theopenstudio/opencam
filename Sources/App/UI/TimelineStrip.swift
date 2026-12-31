import Document
import SwiftUI
import Transcription

/// What the recording bar shows besides the take itself.
struct RecordingBar {
    struct Picture { let image: CGImage, t: Double }
    struct Level { let t: Double, db: Float }

    /// At most this much is drawn large.
    static let seconds = 90.0

    var words: Transcriber.Ready?
    var said: [Word] = []
    var sentences: [ClosedRange<Double>] = []
    /// Mic levels, when there are no words.
    var sound: [Level] = []
    var pictures: [Picture] = []
    /// What was clicked or dragged over.
    var picked: ClosedRange<Double>?
    /// What Scrap would cut if it was pressed now.
    var next: ClosedRange<Double>?
    /// What Scrap just cut. Pressing it again cuts `next` too.
    var done: ClosedRange<Double>?
    /// Paused only: where playback starts, and where it is while playing. Take time.
    var playhead: Double?
    /// Paused only: false closes the cut parts up, to see what stays. Remembered.
    var showCuts: Bool = UserDefaults.standard.object(forKey: "barShowCuts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showCuts, forKey: "barShowCuts") }
    }

    func text(in span: ClosedRange<Double>) -> String { said.filter { span.contains($0.middle) }.map(\.text).joined(separator: " ") }
}

extension RecordingBar {
    /// `fresh` covers the time from `from` on. What is before that stays as it was.
    static func join(_ old: [ClosedRange<Double>], _ fresh: [ClosedRange<Double>], from: Double) -> [ClosedRange<Double>] {
        guard let first = fresh.first, let last = old.last, from > 0 else { return fresh }
        // The first one may have been looked for only as far back as `from`.
        guard fresh.count > 1 else { return old.dropLast() + [last.lowerBound...max(last.upperBound, first.upperBound)] }
        let edge = first.upperBound
        return old.filter { $0.lowerBound < edge - 0.01 }.map { $0.lowerBound...min($0.upperBound, edge) } + fresh.dropFirst()
    }

    /// The loudest of each bit, so there is never much to draw.
    static func fewer(_ all: [Level], most: Int = 1500) -> [Level] {
        guard all.count > most else { return all }
        let n = (all.count + most - 1) / most
        return stride(from: 0, to: all.count, by: n).map { i in .init(t: all[i].t, db: all[i..<min(i + n, all.count)].map(\.db).max() ?? -100) }
    }

    mutating func add(_ picture: Picture) {
        pictures.append(picture)
        // A long take keeps fewer of the old ones.
        if pictures.count > 600 { pictures = pictures.prefix(400).enumerated().filter { $0.offset % 2 == 0 }.map(\.element) + pictures.dropFirst(400) }
    }
}

/// Which part of the take the recording bar shows large.
struct BarPlace: Equatable {
    static let usual = 40.0, most = 160.0
    var width = 600.0
    /// Points for each second.
    private(set) var scale = usual
    /// All of it, however long it gets.
    private(set) var whole = false
    /// Where it starts. nil: it follows what is being recorded.
    private(set) var left: Double?

    private var room: Double { max(width - 4, 1) }
    private func least(_ length: Double) -> Double { room / max(length, 30) }
    func perSecond(_ length: Double) -> Double { whole ? least(length) : max(scale, min(least(length), Self.usual)) }
    private func last(_ length: Double) -> Double { max(0, length - room / perSecond(length)) }
    func start(_ length: Double) -> Double { whole ? 0 : min(max(0, left ?? .infinity), last(length)) }
    func range(_ length: Double) -> ClosedRange<Double> { let a = start(length); return a...(a + width / perSecond(length)) }
    var following: Bool { whole || left == nil }

    mutating func scroll(to t: Double, _ length: Double) {
        guard !whole else { return }
        left = t >= last(length) - 0.05 ? nil : max(0, t)
    }

    /// `around` stays where it is. With none, the live end or the middle does.
    mutating func zoom(by k: Double, _ length: Double, around: Double? = nil) {
        let was = start(length), old = perSecond(length), free = whole ? around != nil : left != nil
        let anchor = around ?? was + room / old / 2, new = min(old * k, Self.most)
        if new <= least(length) * 1.001, length > 0 { return showAll() }
        whole = false
        scale = new
        if free { scroll(to: anchor - (anchor - was) * old / new, length) } else { left = nil }
    }

    /// 0 is the whole take, 1 is closest.
    func slider(_ length: Double) -> Double { min(1, max(0, log(perSecond(length) / least(length)) / max(log(Self.most / least(length)), 0.01))) }
    mutating func slide(to v: Double, _ length: Double) { zoom(by: least(length) * exp(v * log(Self.most / least(length))) / perSecond(length), length) }

    /// Zooms out, staying live, until `t` is in view with two seconds to spare.
    mutating func reach(back t: Double, _ length: Double) {
        guard t < start(length) else { return }
        let need = max(length - (t - 2), 1)
        let fit = room / need
        if fit <= least(length) * 1.001 { return showAll() }
        whole = false
        scale = fit
        left = nil
    }

    mutating func showAll() { whole = true; left = nil }
    mutating func live() { if whole { whole = false; scale = Self.usual }; left = nil }
}

/// Take time and bar time. With the cuts closed up, the bar is shorter than the take.
struct BarAxis {
    /// Merged cuts, with where each starts on the bar.
    private let gone: [(cut: ClosedRange<Double>, at: Double)]
    /// The take, or what stays of it.
    let length: Double

    init(cuts: [ClosedRange<Double>], length take: Double, closed: Bool) {
        guard closed else { gone = []; length = take; return }
        var merged: [ClosedRange<Double>] = []
        for c in cuts.map({ max(0, $0.lowerBound)...min(take, $0.upperBound) }).filter({ $0.lowerBound < $0.upperBound }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, c.lowerBound <= last.upperBound { merged[merged.count - 1] = last.lowerBound...max(last.upperBound, c.upperBound) } else { merged.append(c) }
        }
        var before = 0.0
        gone = merged.map { c in defer { before += c.upperBound - c.lowerBound }; return (c, c.lowerBound - before) }
        length = take - before
    }

    /// Inside a closed cut, where it starts.
    func shown(_ t: Double) -> Double {
        var out = t
        for g in gone {
            if t >= g.cut.upperBound { out -= g.cut.upperBound - g.cut.lowerBound } else { if t > g.cut.lowerBound { out = g.at }; break }
        }
        return out
    }

    /// At a closed cut, after it.
    func taken(_ x: Double) -> Double {
        var out = x
        for g in gone where g.at <= x { out += g.cut.upperBound - g.cut.lowerBound }
        return out
    }

    var closed: Bool { !gone.isEmpty }
}

/// One edge moves while the other stays at its original take time.
enum BarSelectionEdge: CaseIterable {
    case left, right

    func time(in span: ClosedRange<Double>) -> Double { self == .left ? span.lowerBound : span.upperBound }
    func anchor(in span: ClosedRange<Double>) -> Double { self == .left ? span.upperBound : span.lowerBound }

    static func hit(_ x: Double, left: Double, right: Double, width: Double) -> Self? {
        let edges: [(Self, Double)] = [(.left, left), (.right, right)]
        return edges.filter { $0.1 >= -2 && $0.1 <= width + 2 && abs(x - $0.1) <= 7 }
            .min { abs(x - $0.1) < abs(x - $1.1) }?.0
    }

    func resized(to t: Double, anchor: Double, duration: Double) -> ClosedRange<Double> {
        let bound = min(max(anchor, 0), duration)
        let time = min(max(t, 0), duration)
        let minimum = min(0.01, duration)
        return self == .left
            ? min(time, max(0, bound - minimum))...bound
            : bound...max(time, min(duration, bound + minimum))
    }

    /// Points per second near the edge of the viewport. A held pointer can keep extending the range.
    static func scrollSpeed(at x: Double, width: Double) -> Double {
        let edge = min(40, width / 4)
        guard edge > 0 else { return 0 }
        let pressure = x < edge ? (x - edge) / edge : x > width - edge ? (x - width + edge) / edge : 0
        return min(max(pressure, -1), 1) * 540
    }
}

/// The take as it is recorded. Large: the last part, a block for each sentence with its words. Thin: all of it.
struct TimelineStrip: View {
    let model: AppModel
    @ObservedObject var clock: ClockModel
    @Environment(\.fit) private var fit
    /// Where the large part started when a drag began. It stays there until the drag ends.
    @State private var held: Double?

    private struct EdgeDrag {
        let edge: BarSelectionEdge, anchor: Double, offset: Double
        var x: Double
    }

    private enum Pull { case mark, pick, pan(Double), view, edge(EdgeDrag) }
    @State private var pull: Pull?
    @State private var hoverPoint: CGPoint?

    private var edgeDrag: EdgeDrag? {
        if case let .edge(drag)? = pull { return drag }
        return nil
    }
    private var duration: Double { clock.take?.duration ?? 0 }
    /// Only while paused, cuts can be closed up. While recording they always show.
    private var axis: BarAxis {
        let closed = !clock.bar.showCuts && model.pausedHere
        let cuts = (clock.take?.marks ?? []).compactMap { mark -> ClosedRange<Double>? in
            if case let .cut(a, b, _, _) = mark { return a...max(a, b) } else { return nil }
        }
        return BarAxis(cuts: cuts, length: duration, closed: closed)
    }
    /// How long the bar is, in the time it draws.
    private var length: Double { axis.length }
    private var perSecond: Double { clock.place.perSecond(length) }
    private let ruler = 15.0, whole = 10.0
    private var pictures: Double { fit < 0.8 ? 0 : 34 }
    private var text: Double { fit < 0.8 ? 34 : 50 }
    private var large: Double { ruler + pictures + text }

    private var start: Double { held ?? clock.place.start(length) }

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                Canvas { draw($0, $1) }
                    .contentShape(Rectangle())
                    .pointer(edgeDrag != nil || hoverPoint.flatMap { hit($0, width: geo.size.width) } != nil ? .sideways : nil)
                    .onContinuousHover { phase in
                        if case let .active(point) = phase { hoverPoint = point } else { hoverPoint = nil }
                    }
                    .gesture(drag(geo.size.width))
                    .overlay { Wheel { x, y, pinch, at in wheel(x, y, pinch, at) } }
                    .task(id: edgeDrag != nil) {
                        guard edgeDrag != nil else { return }
                        let tick = 1.0 / 60
                        while !Task.isCancelled {
                            try? await Task.sleep(for: .seconds(tick))
                            guard !Task.isCancelled, model.pausedHere, let edgeDrag else { return }
                            let speed = BarSelectionEdge.scrollSpeed(at: edgeDrag.x, width: clock.place.width)
                            if speed != 0 { scrollEdge(by: speed * tick, edgeDrag) }
                        }
                    }
                    .onAppear { clock.place.width = geo.size.width }
                    .onChange(of: geo.size.width) { clock.place.width = $1 }
            }
            .frame(height: large + 4 + whole)
            caption.frame(height: 17)
        }
        .padding(.bottom, 3)
        .apart()
        .frame(height: large + 4 + whole + 3 + 17 + 3)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .modifier(BarTakeMenu(model: model, library: model.library))
        .howTo("The recording bar")
    }

    private func wheel(_ x: Double, _ y: Double, _ pinch: Double, _ at: Double) {
        guard length > 0 else { return }
        if let edgeDrag {
            if pinch == 0 { scrollEdge(by: -x, edgeDrag) }
        } else if pinch != 0 {
            clock.place.zoom(by: max(0.2, 1 + pinch), length, around: start + at / perSecond)
        } else {
            clock.place.scroll(to: start - (abs(x) > abs(y) ? x : y) / perSecond, length)
        }
    }

    private func hit(_ point: CGPoint, width: Double) -> BarSelectionEdge? {
        guard model.pausedHere, point.y >= ruler, point.y < large, let pick = clock.bar.picked else { return nil }
        return BarSelectionEdge.hit(point.x, left: x(pick.lowerBound), right: x(pick.upperBound), width: width)
    }

    private func x(_ time: Double) -> Double { (axis.shown(time) - start) * perSecond }

    private func moveEdge(_ drag: EdgeDrag) {
        guard model.pausedHere else { return }
        let timeline = axis
        let pixel = min(max(drag.x + drag.offset, 0), clock.place.width)
        let barTime = min(timeline.length, start + pixel / perSecond)
        let new = drag.edge.resized(to: timeline.taken(barTime), anchor: drag.anchor, duration: duration)
        if new != clock.bar.picked { clock.bar.picked = new }
    }

    private func scrollEdge(by pixels: Double, _ drag: EdgeDrag) {
        guard !clock.place.whole, pixels != 0 else { return }
        clock.place.scroll(to: start + pixels / perSecond, length)
        moveEdge(drag)
    }

    /// Marks move. Anywhere else on the large part picks what can be cut. The times and the thin bar move the view.
    private func drag(_ width: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                guard length > 0, width > 0 else { return }
                let axis = axis
                let x = Double(drag.startLocation.x), moved = abs(drag.translation.width) < 2 ? 0 : Double(drag.translation.width)
                if pull == nil {
                    if let edge = hit(drag.startLocation, width: width), let picked = clock.bar.picked {
                        pull = .edge(EdgeDrag(edge: edge, anchor: edge.anchor(in: picked),
                                              offset: self.x(edge.time(in: picked)) - x, x: x))
                    } else if drag.startLocation.y >= large { pull = .view }
                    else if drag.startLocation.y < ruler { pull = .pan(start) }
                    else { held = start }
                }
                switch pull {
                case var .edge(edge)?:
                    edge.x = x + moved
                    pull = .edge(edge)
                    if moved != 0 { moveEdge(edge) }
                case .view?:
                    if !clock.place.whole { clock.place.scroll(to: (x + moved) * max(length, 30) / width - width / perSecond / 2, length) }
                case let .pan(from)?: if moved != 0 { clock.place.scroll(to: from - moved / perSecond, length) }
                case .mark?, .pick?, nil:
                    let grab = start + x / perSecond, now = grab + moved / perSecond
                    // With cuts closed up, marks stay put: only picking works, in take time.
                    if pull == nil { pull = !axis.closed && model.dragMark(from: grab, to: grab, tolerance: 6 / perSecond) ? .mark : .pick }
                    if case .mark? = pull { model.dragMark(from: grab, to: now, tolerance: 6 / perSecond) } else { model.pickOnBar(from: axis.taken(grab), to: axis.taken(now)) }
                }
            }
            .onEnded { _ in
                held = nil
                pull = nil
                model.endDrag()
            }
    }

    // MARK: Words below

    private var caption: some View {
        HStack(spacing: 10) {
            BarTakeLine(model: model, library: model.library) { message.lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 0)
            if fit >= 0.8 {
                HStack(spacing: 8) {
                    key(.blue, "Kept")
                    key(.red, "Cut")
                    key(Color(white: 0.5), "Muted")
                }
                .fixedSize()
            }
            if length > 0 { controls.fixedSize() }
        }
        .font(.system(size: 12))
        .foregroundStyle(.quiet)
        .padding(.horizontal, 6)
    }

    private var controls: some View {
        HStack(spacing: 6) {
            if !clock.place.following {
                Button("Back to live") { clock.place.live() }.foregroundStyle(Kit.warn).bold().howTo("See the whole take", "Goes back to what you're recording now.")
            }
            if model.pausedHere {
                if model.selectedIsCut {
                    Button("Don't cut") { model.dontCut() }.foregroundStyle(Kit.warn).bold().howTo("Bring a cut back")
                }
                Button(model.onSplit ? "Remove split" : "Split") { model.splitHere() }.howTo("Split while paused")
                Toggle("Show cuts", isOn: Binding(get: { clock.bar.showCuts }, set: { model.setShowCuts($0) }))
                    .toggleStyle(.checkbox).controlSize(.mini)
                    .howTo("Show cuts")
            }
            Button { clock.place.zoom(by: 1 / 1.6, length) } label: { Image(systemName: "minus.magnifyingglass") }.howTo("See the whole take", "Zoom out, to see more. Cmd -")
            if fit >= 0.8 {
                Slider(value: Binding(get: { clock.place.slider(length) }, set: { clock.place.slide(to: $0, length) }))
                    .controlSize(.mini).frame(width: 80).howTo("See the whole take", "Zoom")
            }
            Button { clock.place.zoom(by: 1.6, length) } label: { Image(systemName: "plus.magnifyingglass") }.howTo("See the whole take", "Zoom in. Cmd +")
            if clock.place.whole {
                Button("Close up") { clock.place.live() }.howTo("See the whole take", "Shows the last few seconds again.")
            } else {
                Button("Whole take") { clock.place.showAll() }.howTo("See the whole take", "Everything so far, and it keeps fitting as you record. Cmd 0")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .focusable(false)
    }

    private func key(_ color: Color, _ name: String) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.8)).frame(width: 9, height: 9)
            Text(name)
        }
    }

    @ViewBuilder private var message: some View {
        let bar = clock.bar
        if let picked = bar.picked {
            HStack(spacing: 8) {
                if model.isTaking { Button("Cut this") { model.cutPicked() }.controlSize(.mini).focusable(false).fixedSize().howTo("Cut an older part") }
                Text(amount(picked)).foregroundStyle(.white)
            }
        } else if let done = bar.done {
            Text("Cut \(amount(done))").foregroundStyle(Kit.warn).bold() + Text(bar.next == nil ? "  Cmd Z puts it back." : "  X again cuts more. Cmd Z puts it back.")
        } else if let next = bar.next {
            Text("X cuts \(amount(next))").foregroundStyle(Color(red: 1, green: 0.6, blue: 0.55))
        } else if bar.words == .no {
            Text("Your sound shows here as you record. Seeing your words needs macOS 26.")
        } else if bar.words == .needsDownload {
            Text("Your sound shows here as you record. To see your words, get the transcript of any take once.")
        } else {
            Text("Your words show here as you record.")
        }
    }

    private func amount(_ span: ClosedRange<Double>) -> String {
        let said = clock.bar.text(in: span)
        return String(format: "%.1f s", span.upperBound - span.lowerBound) + (said.isEmpty ? "" : ": \u{201C}\(said)\u{201D}")
    }

    // MARK: Drawing

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        guard let take = clock.take, take.duration > 0 else { return }
        let axis = axis, from = start, to = from + size.width / perSecond
        drawLarge(context, size, take, axis, from, to)
        drawWhole(context, size, take, axis, from, to)
    }

    private func drawLarge(_ context: GraphicsContext, _ size: CGSize, _ take: Take, _ axis: BarAxis, _ from: Double, _ to: Double) {
        let k = perSecond
        func x(_ t: Double) -> Double { (axis.shown(t) - from) * k }
        let body = CGRect(x: 0, y: ruler, width: size.width, height: pictures + text)
        func box(_ a: Double, _ b: Double, inset: Double = 0) -> CGRect {
            CGRect(x: x(a), y: body.minY + inset, width: max(1, (axis.shown(b) - axis.shown(a)) * k - min(2, (axis.shown(b) - axis.shown(a)) * k * 0.2)), height: body.height - inset * 2)
        }

        let step = [5.0, 10, 15, 30, 60, 120, 300, 600, 1800].first { $0 * k >= 50 } ?? 3600
        for second in stride(from: (from / step).rounded(.up) * step, through: to, by: step) {
            // Ticks are on the bar. Closed up, the labels count what stays.
            let at = (second - from) * k
            context.fill(Path(CGRect(x: at, y: ruler - 4, width: 1, height: 4)), with: .color(.gray))
            context.draw(Text(Self.time(second)).font(.system(size: 10).monospacedDigit()).foregroundColor(.gray),
                         at: CGPoint(x: at + 4, y: 6), anchor: .leading)
        }

        let cuts = take.marks.compactMap { mark -> ClosedRange<Double>? in
            if case let .cut(a, b, _, _) = mark { return a...max(a, b) } else { return nil }
        }
        let sentences = (clock.bar.sentences.isEmpty ? [0...take.duration] : clock.bar.sentences)
            .filter { axis.shown($0.upperBound) > from && axis.shown($0.lowerBound) < to && axis.shown($0.upperBound) > axis.shown($0.lowerBound) }
        for s in sentences {
            context.fill(Path(roundedRect: box(s.lowerBound, s.upperBound), cornerRadius: 5), with: .color(.blue.opacity(0.45)))
        }
        if pictures > 0 {
            var all: [RecordingBar.Picture] = []
            for p in clock.bar.pictures where axis.shown(p.t) > from - max(6, 120 / k) && axis.shown(p.t) < min(to, axis.length) && (!axis.closed || axis.taken(axis.shown(p.t)) <= p.t) {
                if let last = all.last, (p.t - last.t) * k < 50 { continue }
                all.append(p)
            }
            for (i, p) in all.enumerated() {
                let width = pictures * Double(p.image.width) / Double(max(1, p.image.height))
                var clipped = context
                clipped.clip(to: Path(box(p.t, i + 1 < all.count ? all[i + 1].t : min(p.t + max(1.5, width / k), take.duration))))
                clipped.draw(Image(decorative: p.image, scale: 1), in: CGRect(x: x(p.t), y: body.minY, width: width, height: pictures))
            }
        }
        for m in take.mutes where axis.shown(m.end) > from && axis.shown(m.end) > axis.shown(m.start) {
            context.fill(Path(box(m.start, m.end)), with: .color(Color(white: 0.45)))
            context.draw(Text("Muted").font(.system(size: 11)), at: CGPoint(x: box(m.start, m.end).midX, y: body.midY))
        }
        for c in Self.joined(cuts) where !axis.closed && c.upperBound > from {
            context.fill(Path(roundedRect: box(c.lowerBound, c.upperBound), cornerRadius: 5), with: .color(.red.opacity(0.55)))
        }
        if let next = clock.bar.next {
            let path = Path(roundedRect: box(next.lowerBound, next.upperBound, inset: 1), cornerRadius: 5)
            if clock.aiming { context.fill(path, with: .color(.red.opacity(0.4))) }
            context.stroke(path, with: .color(.red), style: .init(lineWidth: 2, dash: [5, 3]))
        }

        let words = Rows(y: body.maxY - text, height: text)
        for level in clock.bar.sound where axis.shown(level.t) >= from && axis.shown(level.t) <= to && (!axis.closed || axis.taken(axis.shown(level.t)) <= level.t) {
            let height = words.height * Double(min(1, max(0.03, (level.db + 60) / 50)))
            context.fill(Path(CGRect(x: x(level.t), y: words.y + (words.height - height) / 2, width: 1.2, height: height)), with: .color(.white.opacity(0.7)))
        }
        let heard = clock.bar.said.filter { $0.middle >= from - 60 && $0.middle <= to + 60 }
        for s in sentences where (s.upperBound - s.lowerBound) * k > 30 {
            let said = heard.filter { word in
                s.contains(word.middle) && !take.mutes.contains { word.middle > $0.start && word.middle < $0.end }
            }
            guard !said.isEmpty else { continue }
            let line = said.reduce(Text("")) { text, word in
                let gone = cuts.contains { $0.contains(word.middle) }
                let aimed = clock.aiming && clock.bar.next?.contains(word.middle) == true
                return text + Text(word.text).strikethrough(gone || aimed).foregroundColor(gone || aimed ? Color(red: 1, green: 0.75, blue: 0.7) : .white) + Text(" ")
            }
            let frame = box(s.lowerBound, s.upperBound)
            var clipped = context
            clipped.clip(to: Path(frame))
            // The start of a long sentence has scrolled away: its words stay where they were said.
            clipped.draw(line.font(.system(size: 12, weight: .medium)),
                         in: CGRect(x: frame.minX + 5, y: words.y + 2, width: max(8, frame.width - 8), height: words.height - 2))
        }

        for segment in take.segments.dropFirst() where axis.shown(segment.start) > from {
            context.fill(Path(CGRect(x: x(segment.start) - 2, y: body.minY, width: 2, height: body.height)), with: .color(.yellow))
        }
        for case let .keeper(at) in take.marks where axis.shown(at) > from {
            context.draw(Text(Image(systemName: "star.fill")).font(.system(size: 14)).foregroundColor(.yellow), at: CGPoint(x: max(9, x(at)), y: body.minY + 9))
        }
        for at in take.markers where axis.shown(at) > from {
            context.draw(Text(Image(systemName: "bookmark.fill")).font(.system(size: 13)).foregroundColor(.teal), at: CGPoint(x: max(9, x(at)), y: body.minY + 9))
        }
        if let picked = clock.bar.picked {
            let path = Path(roundedRect: box(picked.lowerBound, picked.upperBound, inset: 1), cornerRadius: 5)
            context.fill(path, with: .color(.white.opacity(0.15)))
            context.stroke(path, with: .color(.white), style: .init(lineWidth: 2, dash: [2, 2]))
            if model.pausedHere {
                let hovered = hoverPoint.flatMap { hit($0, width: size.width) }
                for edge in BarSelectionEdge.allCases {
                    let px = x(edge.time(in: picked))
                    if px >= -2, px <= size.width + 2 {
                        let on = hovered == edge || edgeDrag?.edge == edge
                        let middle = min(max(px, 3), size.width - 3)
                        let grip = CGRect(x: middle - 3, y: body.midY - 9, width: 6, height: 18)
                        context.fill(Path(roundedRect: grip, cornerRadius: 3), with: .color(.white.opacity(on ? 1 : 0.7)))
                    }
                }
            }
        }
        if let span = clock.selected, axis.shown(span.upperBound) >= from {
            let frame = span.lowerBound == span.upperBound
                ? CGRect(x: x(span.lowerBound) - 11, y: body.minY, width: 22, height: 19) : box(span.lowerBound, span.upperBound, inset: 1)
            context.stroke(Path(roundedRect: frame, cornerRadius: 4), with: .color(.white), lineWidth: 2)
        }
        context.fill(Path(CGRect(x: x(take.duration) - 1, y: 0, width: 2, height: large)), with: .color(.white))
        for split in take.splits where axis.shown(split) > from && axis.shown(split) < to {
            context.fill(Path(CGRect(x: x(split) - 0.5, y: body.minY - 3, width: 1, height: body.height + 6)), with: .color(.white.opacity(0.85)))
        }
        if let at = clock.bar.playhead, model.state == .paused, axis.shown(at) >= from, axis.shown(at) <= to {
            let px = x(at)
            context.fill(Path(CGRect(x: px - 1, y: ruler - 4, width: 2, height: large - ruler + 4)), with: .color(.white))
            var head = Path()
            head.move(to: CGPoint(x: px - 5, y: ruler - 9))
            head.addLine(to: CGPoint(x: px + 5, y: ruler - 9))
            head.addLine(to: CGPoint(x: px, y: ruler - 2))
            head.closeSubpath()
            context.fill(head, with: .color(.white))
        }
    }

    /// Cuts that overlap are one, so a part cut twice is not a darker red.
    static func joined(_ cuts: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        cuts.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { out, c in
            if let last = out.last, c.lowerBound <= last.upperBound { out[out.count - 1] = last.lowerBound...max(last.upperBound, c.upperBound) } else { out.append(c) }
        }
    }

    private struct Rows { let y: Double, height: Double }

    private func drawWhole(_ context: GraphicsContext, _ size: CGSize, _ take: Take, _ axis: BarAxis, _ from: Double, _ to: Double) {
        let scale = size.width / max(axis.length, 30), y = large + 4
        func block(_ a: Double, _ b: Double, _ color: Color) {
            let a = axis.shown(a), b = axis.shown(b)
            if axis.closed, a == b, color != .yellow, color != .white { return }
            context.fill(Path(CGRect(x: a * scale, y: y + 2, width: max(1.5, (b - a) * scale), height: whole - 4)), with: .color(color))
        }
        for s in take.segments { block(s.start, s.end, .blue.opacity(0.7)) }
        for m in take.mutes { block(m.start, m.end, Color(white: 0.5)) }
        if !axis.closed { for mark in take.marks { if case let .cut(a, b, _, _) = mark { block(a, b, .red) } } }
        for case let .keeper(at) in take.marks { block(at, at, .yellow) }
        for at in take.markers { block(at, at + 0.001, .teal) }
        if let at = clock.bar.playhead, model.state == .paused { block(at, at, .white) }
        // The part shown large.
        if from > 0 || to < axis.length {
            let frame = CGRect(x: from * scale, y: y, width: (min(to, axis.length) - from) * scale, height: whole)
            context.stroke(Path(roundedRect: frame, cornerRadius: 2), with: .color(.white), lineWidth: 1.5)
        }
    }

    private static func time(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
}

/// Under the bar of a room after Stop: it is plain that this take is finished. Else, `recording`.
private struct BarTakeLine<Words: View>: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    @ViewBuilder let recording: Words

    var body: some View {
        if let take = model.barItem {
            HStack(spacing: 6) {
                Text("\(take.title), saved").lineLimit(1).truncationMode(.middle).foregroundStyle(.white)
                Group {
                    Button("Open") { model.openEditor(take) }.howTo("After you stop", "Opens this take in the editor.")
                    Button { model.deleteNow(take) } label: { Label("Delete", systemImage: "trash") }
                        .howTo("Delete what you just recorded", "Moves this take to the Mac's Trash. You can put it back.")
                }
                .controlSize(.mini).focusable(false).fixedSize()
            }
        } else {
            recording
        }
    }
}

/// A right-click on the bar of a finished take.
private struct BarTakeMenu: ViewModifier {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary

    func body(content: Content) -> some View {
        content.contextMenu {
            if let take = model.barItem {
                Button("Open") { model.openEditor(take) }
                Button("Separate Tracks...") { model.showTracks(take) }
                TranscriptMenuItems(model: model, take: take)
                Divider()
                Button("Delete") { model.deleteNow(take) }
            }
        }
    }
}
