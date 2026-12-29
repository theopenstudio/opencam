import SwiftUI

/// Which walk around the window. The words are in `HelpCatalog.tourStops`.
enum TourKind: String, CaseIterable {
    case recording, editor, notes
}

/// A part of the window a stop can light up. A part that is not on screen is skipped.
enum TourArea: String, CaseIterable {
    // Recording.
    case start, pickers, picture, controls, recordingBar, script, screen, addScreen, presenter, room, takes
    // Editing.
    case editorPicture, timeline, view, editTools, masking, note, panel, export
}

private struct TourAnchorKey: PreferenceKey {
    static let defaultValue: [TourArea: [Anchor<CGRect>]] = [:]
    static func reduce(value: inout [TourArea: [Anchor<CGRect>]], nextValue: () -> [TourArea: [Anchor<CGRect>]]) {
        value.merge(nextValue()) { $0 + $1 }
    }
}

extension View {
    /// Marks a real part of the window, so the tour can light it up wherever it is.
    /// `when` is false while something else is in front of it.
    func tourStop(_ area: TourArea, when shows: Bool = true) -> some View {
        // Adds to what is marked inside it. `anchorPreference` would put this one in place of those, and a button in a bar would never get its stop.
        transformAnchorPreference(key: TourAnchorKey.self, value: .bounds) { if shows { $0[area, default: []].append($1) } }
    }

    /// Reads the marked parts and draws the tour over them.
    func tourLayer(_ tour: TourModel, hidden: Bool, learn: @escaping (String) -> Void) -> some View {
        overlayPreferenceValue(TourAnchorKey.self) { anchors in
            TourLayer(tour: tour, anchors: anchors, hidden: hidden, learn: learn)
        }
    }
}

/// The tour: which stop it is at, and what was seen. Its own object, so nothing else measures itself again when a stop changes.
@MainActor
final class TourModel: ObservableObject {
    @Published private(set) var kind: TourKind?
    /// Where in the whole plan it is. Stops whose part is not on screen are passed over.
    @Published private(set) var position = 0
    /// The parts of the window that are on screen. nil until the window has said.
    @Published private(set) var shown: Set<TourArea>?

    private let defaults: UserDefaults
    /// Called when a tour ends, however it ends.
    var ended: ((TourKind) -> Void)?
    /// Called with the tab a stop is about, or nil when there is none and when the tour ends.
    var panelWanted: ((String?) -> Void)?
    /// The stops that have nothing to show now, by id: Sound, for a take with no voice of its own.
    var skipped: () -> Set<String> = { [] }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var isOpen: Bool { kind != nil }

    /// The tour never opens over a recording, a countdown, a question or a sheet.
    static func canOpen(idle: Bool, recordingInto: Bool, asked: Bool, placing: Bool, sheet: Bool) -> Bool {
        idle && !recordingInto && !asked && !placing && !sheet
    }

    private func key(_ kind: TourKind) -> String { "tour.\(kind.rawValue).seen" }
    /// The later stops this person has seen, by id.
    private static let newKey = "tour.new.seen"

    /// Only the stops that came after this person saw the tour.
    @Published private(set) var onlyNew = false

    /// Whether this tour has already been shown on its own. Skipping and finishing both count.
    func seen(_ kind: TourKind) -> Bool { defaults.bool(forKey: key(kind)) }

    private var seenNew: Set<String> { Set(defaults.stringArray(forKey: Self.newKey) ?? []) }

    /// Whether a stop that came later is still unseen. It counts as seen once a tour with it on screen ends.
    func hasNew(_ kind: TourKind) -> Bool {
        let seen = seenNew
        return HelpCatalog.tourStops.contains { $0.tour == kind && $0.since != nil && !seen.contains($0.id) }
    }

    /// Opens the tour by itself, once, for someone who has not seen it.
    /// Someone who has gets only the stops that are new since, each once, where its part is on screen.
    @discardableResult func startIfDue(_ kind: TourKind) -> Bool {
        guard !isOpen else { return false }
        if seen(kind) {
            guard hasNew(kind) else { return false }
            start(kind, onlyNew: true)
        } else {
            defaults.set(true, forKey: key(kind))
            start(kind)
        }
        return true
    }

    /// Opens a tour at the first stop. Whoever asked is the one who knows it is a good moment.
    func start(_ kind: TourKind, onlyNew: Bool = false) {
        let before = self.kind
        self.onlyNew = onlyNew
        known = onlyNew ? seenNew : []
        self.kind = kind
        position = 0
        shown = nil
        if before != nil, before != kind { panelWanted?(nil) }
    }

    /// What was seen before this tour opened, so its stops stay put while it is open.
    private var known: Set<String> = []

    private var plan: [HelpCatalog.TourStop] {
        guard let kind else { return [] }
        return HelpCatalog.tourStops.filter { $0.tour == kind && (!onlyNew || $0.since != nil && !known.contains($0.id)) }
    }

    /// The stops that can be shown now.
    var steps: [HelpCatalog.TourStop] {
        guard let shown else { return [] }
        let skipped = skipped()
        return plan.filter { !shown.isDisjoint(with: $0.areas) && !skipped.contains($0.id) }
    }

    private func planIndex(_ stop: HelpCatalog.TourStop) -> Int { plan.firstIndex { $0.id == stop.id } ?? 0 }

    var current: HelpCatalog.TourStop? { steps.first { planIndex($0) >= position } ?? steps.last }

    /// 1 for the first stop.
    var number: Int { current.flatMap { stop in steps.firstIndex { $0.id == stop.id } }.map { $0 + 1 } ?? 0 }
    var count: Int { steps.count }
    var isLast: Bool { number == count }

    /// What the window says is on screen. Ends the tour if nothing is.
    func update(shown now: Set<TourArea>) {
        guard isOpen, shown != now else { return }
        let before = current?.id
        shown = now
        if steps.isEmpty { return end() }
        if current?.id != before { panelWanted?(current?.panel) }
    }

    func next() {
        guard let current else { return end() }
        if isLast { return end() }
        if let later = steps.first(where: { planIndex($0) > planIndex(current) }) { go(to: later) }
    }

    func back() {
        guard let current, let earlier = steps.last(where: { planIndex($0) < planIndex(current) }) else { return }
        go(to: earlier)
    }

    private func go(to stop: HelpCatalog.TourStop) {
        position = planIndex(stop)
        panelWanted?(stop.panel)
    }

    /// Leaves. Skip and Esc do this too.
    func end() { close(tell: true) }

    /// Something else needs the window, like a recording. Nothing follows the tour.
    func cancel() { close(tell: false) }

    private func close(tell: Bool) {
        guard let was = kind else { return }
        // Skip counts too. A stop whose part was not on screen is kept for when it is.
        let new = steps.filter { $0.since != nil }.map(\.id)
        if tell, !new.isEmpty { defaults.set(seenNew.union(new).sorted(), forKey: Self.newKey) }
        kind = nil
        shown = nil
        position = 0
        panelWanted?(nil)
        if tell { ended?(was) }
    }

    /// A key while the tour is open. True when the tour used it.
    func press(_ keyCode: UInt16) -> Bool {
        guard isOpen else { return false }
        switch keyCode {
        case 53: end()  // Esc
        case 36, 76, 124: next()  // Return, Enter, Right
        case 123: back()  // Left
        default: return false
        }
        return true
    }
}

/// Where the card goes: beside the lit part, inside the window, off the part itself when there is room.
enum TourPlace {
    static func card(_ size: CGSize, lit: CGRect, in bounds: CGRect, gap: Double = 14) -> CGPoint {
        let room = bounds.insetBy(dx: 10, dy: 10)
        func clamp(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, room.minX), max(room.minX, room.maxX - size.width)),
                    y: min(max(p.y, room.minY), max(room.minY, room.maxY - size.height)))
        }
        let across = lit.midX - size.width / 2, down = lit.midY - size.height / 2
        let tries = [CGPoint(x: across, y: lit.maxY + gap), CGPoint(x: across, y: lit.minY - gap - size.height),
                     CGPoint(x: lit.maxX + gap, y: down), CGPoint(x: lit.minX - gap - size.width, y: down)]
        for t in tries {
            let at = clamp(t)
            if !CGRect(origin: at, size: size).intersects(lit) { return at }
        }
        // No room beside it: inside the lit part, at its bottom or its top.
        let inside = [CGPoint(x: across, y: lit.maxY - size.height - gap), CGPoint(x: across, y: lit.minY + gap)].map(clamp)
        return inside.first { room.contains(CGRect(origin: $0, size: size)) } ?? inside[0]
    }

    /// Only parts that are really on screen count.
    static func valid(_ rect: CGRect, in bounds: CGRect) -> Bool {
        guard rect.width >= 8, rect.height >= 8 else { return false }
        let seen = rect.intersection(bounds)
        return !seen.isNull && seen.width * seen.height >= rect.width * rect.height * 0.5
    }
}

private struct CardSize: PreferenceKey {
    static let defaultValue = CGSize.zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

/// Dims the window, lights the real part and shows the card. Drawn over the window, like the How to card, so the hotkeys keep working.
struct TourLayer: View {
    @ObservedObject var tour: TourModel
    let anchors: [TourArea: [Anchor<CGRect>]]
    let hidden: Bool
    let learn: (String) -> Void
    @Environment(\.fit) private var fit
    @State private var cardSize = CGSize(width: 300, height: 190)

    var body: some View {
        if tour.isOpen {
            GeometryReader { geo in
                let bounds = CGRect(origin: .zero, size: geo.size)
                // A part made of several views is the box around them.
                let rects = anchors.mapValues { $0.map { geo[$0] }.reduce(CGRect.null) { $0.union($1) } }.filter { TourPlace.valid($0.value, in: bounds) }
                ZStack(alignment: .topLeading) {
                    if !hidden, let stop = tour.current {
                        let parts = stop.areas.compactMap { rects[$0] }
                        let lit = parts.dropFirst().reduce(parts.first) { (all: CGRect?, next: CGRect) -> CGRect? in all?.union(next) }
                        if let lit {
                            let hole = lit.insetBy(dx: -6, dy: -6)
                            dim(bounds, hole)
                            card(stop).position(at: TourPlace.card(cardSize, lit: hole, in: bounds), size: cardSize)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .onAppear { tour.update(shown: Set(rects.keys)) }
                .onChange(of: Set(rects.keys)) { _, now in tour.update(shown: now) }
            }
        }
    }

    private func dim(_ bounds: CGRect, _ hole: CGRect) -> some View {
        // A corner rounder than a low part is high leaves spikes at its ends.
        let corner = min(20, hole.width / 2, hole.height / 2)
        return ZStack {
            Path { p in
                p.addRect(bounds)
                p.addRoundedRect(in: hole, cornerSize: CGSize(width: corner, height: corner), style: .continuous)
            }
            .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
            RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 2)
                .frame(width: hole.width, height: hole.height)
                .position(x: hole.midX, y: hole.midY)
        }
        // Catches every click, so nothing under it can be pressed or changed.
        .contentShape(Rectangle())
        .onTapGesture {}
        .animation(.easeInOut(duration: 0.2), value: hole)
    }

    private func card(_ stop: HelpCatalog.TourStop) -> some View {
        let width = max(250, min(320, 320 * max(fit, 0.8)))
        return VStack(alignment: .leading, spacing: 8) {
            Text(tour.onlyNew ? "New, \(tour.number) of \(tour.count)" : "\(tour.number) of \(tour.count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.quiet).monospacedDigit()
            Text(stop.title).font(.system(size: 17, weight: .bold))
            Text(stop.text).font(.system(size: 14)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            Button("Learn more") { learn(stop.learn) }.buttonStyle(.plain).underline().focusable(false)
                .help("Opens the How to card where this is explained.")
            HStack(spacing: 8) {
                Button("Skip") { tour.end() }.buttonStyle(.pill).focusable(false).help("Closes the tour. Show Tour in the Help menu brings it back.")
                Spacer(minLength: 4)
                Button { tour.back() } label: { Text("Back") }.buttonStyle(.pill).focusable(false).disabled(tour.number <= 1)
                Button(tour.isLast ? "Done" : "Next") { tour.next() }
                    .buttonStyle(.pill(on: true)).focusable(false).help("Or press Return. The arrow keys go back and forth, and Esc skips.")
            }
            .controlSize(.small)
        }
        .padding(16)
        .frame(width: width, alignment: .leading)
        .floatingGlass(18)
        .background(GeometryReader { Color.clear.preference(key: CardSize.self, value: $0.size) })
        .onPreferenceChange(CardSize.self) { size in if size != .zero, size != cardSize { cardSize = size } }
    }
}

private extension View {
    /// Puts the top left corner at `at`.
    func position(at: CGPoint, size: CGSize) -> some View {
        position(x: at.x + size.width / 2, y: at.y + size.height / 2)
    }
}
