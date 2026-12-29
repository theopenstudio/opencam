import Document
import Editing
import Render
import SwiftUI

/// One of the views a part of the View row can be given.
enum SetView: Hashable {
    /// You, or you and guests, and no screen.
    case recorder
    /// Faces over the screen, in one corner of it.
    case presenter(right: Bool, top: Bool)
    /// The screen everywhere, and no face.
    case screen
    case beside, above

    static let all: [SetView] = [.recorder, .presenter(right: true, top: false), .presenter(right: false, top: false), .presenter(right: true, top: true),
                                 .presenter(right: false, top: true), .screen, .beside, .above]

    var title: String {
        switch self {
        case .recorder: "Recorder view"
        case let .presenter(right, top): "Presenter, \(top ? "top" : "bottom") \(right ? "right" : "left")"
        case .screen: "Presenter, no face"
        case .beside: "Beside"
        case .above: "Above"
        }
    }

    /// What `was` becomes. Its crop and file stay. `has`: what is in the take there. `frame`: the finished picture's size.
    func layout(_ was: SceneLayout, has: [CardSource], _ shape: FrameShape, in frame: CGSize, size: (CardSource) -> CGSize?) -> SceneLayout {
        let people = has.filter { if case .guest = $0 { true } else { $0 == .me } }
        let screen = was.mainScreen.flatMap { has.contains($0) ? $0 : nil } ?? has.first(where: \.isScreen)
        let there = people + (screen.map { [$0] } ?? [])
        func make(_ a: Arrangement, _ main: CardSource?, _ sources: [CardSource]) -> SceneLayout { was.unplaced.arranged(a, has: sources, main: main, shape) }
        switch self {
        case .recorder:
            // Side by side takes two. With more, a row without the screen gives everybody the same size.
            if people.count < 2 { return was.inMode(.camera, shape) }
            return people.count == 2 ? make(.side, people[1], has) : make(.stage, nil, people)
        case .screen: return make(.solo, screen, there)
        case .beside: return make(.beside, screen, there)
        case .above: return make(.stage, screen, there)
        case let .presenter(right, top):
            var new = make(.round, screen, there)
            new.screenSide = right ? nil : .last
            guard top else { return new }
            // The same places, from the top.
            for one in new.places(in: frame, size: { there.contains($0) ? size($0) : nil }) where !one.source.isScreen {
                let box = CardSpot.box(CGRect(x: one.box.minX, y: frame.height - one.box.maxY, width: one.box.width, height: one.box.height), in: frame)
                new = new.with(one.source) { $0.box = box }
            }
            return new
        }
    }

    /// Which of them `scene` is. nil: none.
    static func of(_ scene: SceneLayout) -> SetView? {
        switch scene.viewName {
        case "Recorder view": return .recorder
        case "Only the screen": return .screen
        case "Beside": return .beside
        case "Above": return .above
        case "Presenter view":
            let box = scene.card(.me)?.box
            return .presenter(right: box.map { $0.x > 0.5 } ?? (scene.screenSide != .last), top: box.map { $0.y < 0.5 } ?? false)
        default: return nil
        }
    }
}

/// How much of the take a view is given to.
enum ViewScope: Hashable { case part, presented, whole }

extension EditorModel {
    /// Where presenter mode was on, in the take's time.
    var presented: [Timeline.Range] {
        laid.flatMap { s in s.media.layouts(timeline).presented(in: s.length).map { .init(start: $0.start + s.offset, end: $0.end + s.offset) } }
    }

    /// Where only you show: no part of the View row is there, and it still says its view. A split of the View row divides it.
    var viewGaps: [Timeline.Range] {
        let parts = layoutParts
        return laid.flatMap { s -> [Timeline.Range] in
            var at = s.offset, out: [Timeline.Range] = []
            for part in parts where part.offset == s.offset {
                if part.range.start - at > 0.05 { out.append(.init(start: at, end: part.range.start)) }
                at = max(at, part.range.end)
            }
            if s.offset + s.length - at > 0.05 { out.append(.init(start: at, end: s.offset + s.length)) }
            let splits = s.media.layouts(timeline).changes.filter { $0.starts == true }.map { s.offset + $0.at }
            return out.flatMap { gap -> [Timeline.Range] in
                let edges = [gap.start] + splits.filter { $0 > gap.start + 0.001 && $0 < gap.end - 0.001 } + [gap.end]
                return zip(edges, edges.dropFirst()).map { .init(start: $0, end: $1) }
            }
        }
    }

    /// A view is about a screen, so there must be one there. A quick recording of the screen has its own ways.
    func hasViews(at t: Double) -> Bool { !take.ofScreen && cards(at: t).contains(where: \.isScreen) }

    var viewFrame: CGSize { frameSize.width > 0 && frameSize.height > 0 ? frameSize : CGSize(width: 1920, height: 1080) }

    /// The shape of what is in each card at `t`, near enough for where they go.
    func viewShape(at t: Double) -> (CardSource) -> CGSize? {
        let screens = screenShapes(at: t)
        return { $0.isScreen ? screens[$0] ?? CGSize(width: 16, height: 9) : CGSize(width: 16, height: 9) }
    }

    /// The part at `t`, every stretch where presenter mode was on, or the whole take becomes `view`. One undo step.
    func showView(_ view: SetView, at t: Double, scope: ViewScope) {
        guard let media, let s = laid.first(where: { t >= $0.offset && t < $0.offset + $0.length }) else { return }
        let before = timeline, file = s.media.movie.lastPathComponent
        let start = layoutPart(at: t)?.range.start ?? s.media.layouts(timeline).stretch(at: t - s.offset, in: s.length).range.start + s.offset
        Task {
            // Looked for first, so a circle doesn't cut a face off.
            let faces = await media.faces(before, file: file, at: max(0, start - s.offset) + 0.1)
            guard !closed, timeline == before else { return }
            let part = layoutPart(at: t), shape = viewShape(at: t), size = viewFrame
            change("View") { new in
                for one in scope == .part ? [s] : laid {
                    let has = cards(one.media, new)
                    relayout(&new, one.media.movie.lastPathComponent) { f in
                        let frame = f.frame
                        func placed(_ was: SceneLayout) -> SceneLayout {
                            faces.reduce(view.layout(was, has: has, frame, in: size, size: shape)) { $0.knowing($1.value, in: $1.key) }
                        }
                        switch scope {
                        case .part:
                            if let part { f.change(part.shown, placed) } else { f.change(in: f.stretch(at: t - s.offset, in: s.length).range, placed) }
                        case .presented:
                            for r in f.presented(in: one.length) {
                                f.cut(at: r.start, in: one.length)
                                f.cut(at: r.end, in: one.length)
                                f.change(in: r, placed)
                            }
                        case .whole:
                            if f.changes.isEmpty { f.changes = [.init(at: 0, scene: SceneLayout())] }
                            for i in f.changes.indices { f.changes[i].scene = placed(f.changes[i].scene) }
                        }
                    }
                }
            }
            if hasSecondCamera { await loadPictures() }
        }
    }
}

/// The set views as small pictures, and how much of the take they are for.
struct ViewChoices: View {
    @ObservedObject var edit: EditorModel
    let time: Double
    @State private var scope = ViewScope.part

    private var scopes: [(tag: ViewScope, name: String, icon: String)] {
        [(.part, "This part", "rectangle")] + (edit.presented.isEmpty ? [] : [(.presented, "Presenter parts", "person.crop.rectangle")]) + [(.whole, "Whole take", "film")]
    }

    var body: some View {
        let now = edit.layout(at: time)?.scene ?? SceneLayout(), has = edit.cards(at: time)
        let frame = edit.viewFrame, shape = edit.viewShape(at: time), on = SetView.of(now)
        VStack(alignment: .leading, spacing: 12) {
            KitTabs(tabs: scopes, picked: $scope).howTo("Layout for a part or the whole take")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 10), count: 4), alignment: .leading, spacing: 10) {
                ForEach(SetView.all, id: \.self) { view in
                    Button { edit.showView(view, at: time, scope: scope) } label: {
                        VStack(spacing: 5) {
                            LayoutSketch(scene: view.layout(now, has: has, edit.frame, in: frame, size: shape), has: has, frame: edit.frameSize)
                                .frame(width: 96, height: 60)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(view == on ? Color.accentColor : .clear, lineWidth: 2).padding(-3))
                            Text(view.title).font(.system(size: 11)).multilineTextAlignment(.center).lineLimit(2).frame(height: 28, alignment: .top)
                        }
                        .frame(width: 104)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(view == on ? .isSelected : [])
                }
            }
        }
    }
}
