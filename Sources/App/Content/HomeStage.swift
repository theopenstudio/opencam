import SwiftUI

/// The middle of Home. With the camera off it is the takes that wait. With the camera or a screen on it is the
/// picture, and the takes are one low row under it.
struct HomeStage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel
    @ObservedObject var library: TakeLibrary
    let now: Date
    /// One column, which scrolls.
    let narrow: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    /// Whether the picture is in this place now.
    static func showsPicture(_ model: AppModel, takes: Bool) -> Bool {
        // The camera's one view stays with the recording that goes on in the Studio.
        guard model.looking == nil else { return false }
        return HomeTakes.showsPicture(cameraOn: model.cameraOn, screen: model.scene.hasScreen, panel: model.showCamera, call: model.call.isLive, takes: takes)
    }

    var body: some View {
        let picked = HomeTakes.pick(library.everyTake, now: now)
        // While a take runs here it is the picture, whatever the camera is doing.
        let films = model.filmsAtHome
        let picture = films || Self.showsPicture(model, takes: !picked.takes.isEmpty)
        VStack(spacing: Kit.gap) {
            if picture {
                // It comes and goes at once: the camera's own view can only be in one place.
                HomePicture(model: model).frame(minHeight: 220, maxHeight: .infinity).transition(.identity)
                if !films, !picked.row.isEmpty { HomeTakeRow(model: model, library: library, takes: picked.row, now: now).transition(.opacity) }
            } else {
                if model.prepared, !model.cameraAllowed {
                    NoticeRow(message: "OpenCam is not allowed to use the camera", kind: .careful, compact: true, extra: SettingsButton(pane: "Privacy_Camera"))
                }
                HomeTakeCards(model: model, library: library, title: picked.title, takes: picked.takes, now: now, narrow: narrow).transition(.opacity)
            }
        }
        .animation(still ? nil : Kit.move, value: picture)
    }
}

/// The camera and mic check, with the mic's level always in sight.
private struct HomePicture: View {
    @ObservedObject var model: AppModel
    @State private var over = false

    var body: some View {
        let films = model.filmsAtHome
        HomeCameraCheck(model: model)
            // While filming, the time is at the left and camera 2 at the right, so it is in the middle.
            .overlay(alignment: films ? .bottom : .bottomTrailing) {
                // Under the mouse the bigger levels are there, though not while filming.
                if model.cameraOn, !over || films, !films || !model.muted, !model.showCamera, !model.tour.isOpen {
                    HomeMicPill(meter: model.meter, mic: model.micName, muted: model.muted).padding(12)
                }
            }
            .onHover { over = $0 }
    }
}

private struct HomeMicPill: View {
    @ObservedObject var meter: MeterModel
    let mic: String?
    let muted: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: muted || mic == nil ? "mic.slash" : "mic").font(.system(size: 11, weight: .semibold))
            if mic == nil { Text("No mic").font(.kit(.small)) } else if muted { Text("Muted").font(.kit(.small)) } else {
                LevelBar(peak: meter.peak, rms: meter.rms).frame(width: 70, height: 7)
            }
        }
        .foregroundStyle(.white).padding(.horizontal, 11).frame(height: 28)
        .background(.black.opacity(0.62), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore).accessibilityLabel(mic == nil ? "No mic" : muted ? "Mic muted" : "Mic level, \(mic ?? "")")
    }
}

/// The takes as big pictures, filling what is left of the column.
private struct HomeTakeCards: View {
    let model: AppModel
    @ObservedObject var library: TakeLibrary
    let title: String, takes: [TakeItem], now: Date, narrow: Bool
    @State private var width = 0.0

    private static let gap = 12.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                PartTitle(text: title).shadow(color: .black.opacity(0.35), radius: 4)
                Spacer(minLength: 0)
                Button("All takes") { model.go(.cutting) }.buttonStyle(.pill)
                    .background(Color(hex: 0x0c2238, opacity: 0.34), in: Capsule())
                    .help("Opens the Cutting room.")
            }
            cards
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder private var cards: some View {
        let shown = Array(takes.prefix(HomeTakes.count(width: width)))
        if narrow {
            HStack(spacing: Self.gap) {
                ForEach(shown) { take in card(take).aspectRatio(16 / 9, contentMode: .fit) }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            GeometryReader { geo in
                // The newest is a step wider.
                let shares = shown.indices.map { $0 == 0 && shown.count > 1 ? 1.55 : 1 }
                let one = max(0, geo.size.width - Self.gap * Double(shown.count - 1)) / max(1, shares.reduce(0, +))
                HStack(spacing: Self.gap) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, take in card(take).frame(width: one * shares[i]) }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            }
            .frame(minHeight: 170, maxHeight: .infinity)
        }
    }

    private func card(_ take: TakeItem) -> some View {
        HomeTakeCard(take: take, small: library.pictures[take.id], now: now) { model.openEditor(take) }
    }
}

private struct HomeTakeCard: View {
    let take: TakeItem, small: NSImage?, now: Date
    let open: () -> Void
    @State private var still: NSImage?
    @State private var over = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous)
        Button(action: open) {
            Color(hex: 0x14202e)
                .overlay {
                    if let picture = still ?? HomeStills.kept(take) ?? small {
                        Image(nsImage: picture).resizable().interpolation(.high).scaledToFill()
                    } else {
                        Image(systemName: "film").font(.system(size: 30, weight: .light)).foregroundStyle(.white.opacity(0.55))
                    }
                }
                .clipped()
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                        .frame(maxHeight: 130)
                }
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(take.title).font(.system(size: 15, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                            Text(HomeTakes.about(take, now: now)).font(.kit(.small)).monospacedDigit().foregroundStyle(.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        CutFace(word: HomeTakes.verb(take))
                    }
                    .padding(14)
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(over ? 0.6 : 0.25)).allowsHitTesting(false) }
                .contentShape(shape)
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { over = $0 }
        .howTo("Open a take", "Click to cut \(take.title).")
        .accessibilityLabel("\(HomeTakes.verb(take)) \(take.title), \(HomeTakes.about(take, now: now))")
        .task(id: take.movie) { still = await HomeStills.load(take) }
    }
}

/// The white button, drawn inside a card or a row that is one button itself.
private struct CutFace: View {
    let word: String

    var body: some View {
        Text(word).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0x112233)).fixedSize()
            .padding(.horizontal, 16).frame(height: 28).background(.white.opacity(0.92), in: Capsule())
    }
}

/// The same takes, low, under the picture.
private struct HomeTakeRow: View {
    let model: AppModel
    @ObservedObject var library: TakeLibrary
    let takes: [TakeItem], now: Date
    @State private var width = 0.0

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(takes.prefix(HomeTakes.count(width: width)))) { take in
                Button { model.openEditor(take) } label: {
                    HStack(spacing: 10) {
                        Tile(picture: library.pictures[take.id], width: 72, height: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(take.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(HomeTakes.about(take, now: now)).font(.kit(.small)).monospacedDigit().foregroundStyle(.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        CutFace(word: HomeTakes.verb(take))
                    }
                    .padding(6).padding(.trailing, 4)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .readingGlass(Kit.Corner.card)
                }
                .buttonStyle(.plain).focusable(false)
                .howTo("Open a take", "Click to cut \(take.title).")
                .accessibilityLabel("\(HomeTakes.verb(take)) \(take.title), \(HomeTakes.about(take, now: now))")
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }
}

/// Tells the app which window Home is in. The camera's picture did it, and it isn't always on Home.
struct HomeWindow: NSViewRepresentable {
    let model: AppModel

    func makeNSView(context: Context) -> Probe { Probe(model) }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        private let model: AppModel
        init(_ model: AppModel) {
            self.model = model
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, model.window !== window { model.window = window }
        }
    }
}
