import Document
import SwiftUI

/// The black camera frame and its own controls, on Home and in every recording mode.
struct CameraSurface<Picture: View>: View {
    @ObservedObject var model: AppModel
    @ObservedObject var full: FullPicture
    let home: Bool
    let active: Bool
    /// How high the bars at the bottom of a full picture reach. The Picture panel ends above them.
    var below = 0.0
    @ViewBuilder var picture: Picture
    @State private var hovering = false
    @State private var compactSources = false
    @State private var inspectorOffset: CGSize = .zero
    @GestureState private var inspectorDrag: CGSize = .zero

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            picture
            if active, model.showCamera {
                Color.clear.contentShape(Rectangle()).onTapGesture { model.showCamera = false }
            }
            if home {
                Text("Camera preview").font(.kit(.small)).foregroundStyle(.white.opacity(0.75))
                    .padding(12).allowsHitTesting(false)
                    .opacity(controlsVisible ? 0 : 1)
            }
            if active {
                HStack(spacing: 6) {
                    if !home {
                        LiveSourceControls(model: model, scene: model.scene, compact: compactSources)
                    }
                    CameraControls(model: model, scene: model.scene, home: home)
                        .opacity(controlsVisible ? 1 : 0)
                        .allowsHitTesting(controlsVisible)
                        .accessibilityHidden(!controlsVisible)
                        .animation(.easeOut(duration: 0.12), value: controlsVisible)
                }
                .frame(maxWidth: fills ? StageLayout.Kind.over.widest : .infinity)
                .padding(.horizontal, margin).padding(.top, margin)
                .frame(maxWidth: .infinity)
                .onHover { full.pointer("camera", over: $0) }
            }
            if home, controlsVisible {
                VStack { Spacer(minLength: 0); HomePreviewLevels(model: model) }
                    .allowsHitTesting(false)
            }
            if active, model.showCamera { pictureInspector }
        }
        .clipShape(RoundedRectangle(cornerRadius: fills ? 0 : Kit.Corner.panel, style: .continuous))
        .onHover { hovering = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < 430 } action: { compactSources = $0 }
        .onChange(of: active) { _, visible in if !visible { hovering = false } }
        // A phone that comes while you are here: what it can do, once.
        .onChange(of: model.jobCamera?.id) { _, now in if active, now != nil, !model.invite.isOpen { model.offerNew(.recording) } }
        .accessibilityElement(children: .contain)
    }

    /// The picture is the whole display, and its bar floats as the buttons at the bottom do.
    private var fills: Bool { full.on && !home }
    private var margin: Double { fills ? StageLayout.Kind.over.edge : Kit.Space.s }
    /// Under the bar.
    private var under: Double { fills ? StageLayout.Kind.over.bar : 56 }

    private var controlsVisible: Bool { (full.on ? full.shown : hovering) || model.showCamera || model.tour.isOpen }

    private var pictureInspector: some View {
        GeometryReader { geo in
            let width = min(350, max(0, geo.size.width - 16))
            let height = min(510, max(0, geo.size.height - under - max(8, below)))
            let origin = CGPoint(x: geo.size.width / 2, y: under + height / 2)
            let point = Self.inspectorPosition(origin: origin, offset: inspectorOffset, drag: inspectorDrag,
                                               panel: CGSize(width: width, height: height), area: geo.size)
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "line.3.horizontal").foregroundStyle(.quiet)
                    Text("Picture").font(.kit(.body)).fontWeight(.semibold)
                    Spacer()
                    Button { model.showCamera = false } label: { Image(systemName: "xmark") }
                        .buttonStyle(.pill).accessibilityLabel("Close Picture").focusable(false)
                }
                .padding(8).contentShape(Rectangle())
                .gesture(DragGesture().updating($inspectorDrag) { value, drag, _ in drag = value.translation }
                    .onEnded { value in
                        let final = Self.inspectorPosition(origin: origin, offset: inspectorOffset, drag: value.translation,
                                                           panel: CGSize(width: width, height: height), area: geo.size)
                        inspectorOffset = CGSize(width: final.x - origin.x, height: final.y - origin.y)
                    })
                ScrollView { CameraPanel(model: model, clock: model.clock, scene: model.scene).frame(maxWidth: .infinity, alignment: .leading) }
                    .scrollIndicators(.never)
            }
            .frame(width: width, height: height)
            .floatingGlass()
            .position(point)
        }
    }

    static func inspectorPosition(origin: CGPoint, offset: CGSize, drag: CGSize, panel: CGSize, area: CGSize) -> CGPoint {
        CGPoint(x: min(max(panel.width / 2, origin.x + offset.width + drag.width), max(panel.width / 2, area.width - panel.width / 2)),
                y: min(max(panel.height / 2, origin.y + offset.height + drag.height), max(panel.height / 2, area.height - panel.height / 2)))
    }
}

/// All device choices are in a single line that floats at the top of the picture. Smaller windows use compact labels.
struct CameraControls: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel
    var home = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(compact: false)
            row(compact: true)
            if !home { row(compact: true, devices: false) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass()
        .focusable(false)
    }

    private func row(compact: Bool, devices: Bool = true) -> some View {
        HStack(spacing: compact ? 4 : 7) {
            // On Home the camera and the mic are in the row above the picture.
            HStack(spacing: compact ? 4 : 7) {
                if !home, devices {
                    CameraMenu(model: model, words: !compact).howTo("Camera, mic and format", model.held ?? model.cameraName ?? "No camera")
                    if SecondCameraMenu.isAvailable(model) { SecondCameraMenu(model: model, compact: compact) }
                    MicMenu(model: model, name: compact ? String((model.micName ?? "No mic").prefix(11)) : model.micName ?? "No mic")
                        .howTo("Camera, mic and format", model.held ?? model.micName ?? "No mic")
                }
                CameraButton(model: model, compact: compact).tourStop(.jobs, when: model.jobCamera != nil && !model.inPodcast)
            }
            .tourStop(.pickers, when: !home)
            Spacer(minLength: 1)
            if home {
                if model.cameraOn {
                    Button { model.declinePreview() } label: { Image(systemName: "power") }
                        .buttonStyle(.pill).accessibilityLabel("Turn off camera and mic").howTo("Camera on and off")
                }
            }
            SceneBar(model: model, scene: scene, compact: compact, screens: !home)
        }
    }
}

/// The camera that films, in the bar over the picture and in Home's row.
struct CameraMenu: View {
    @ObservedObject var model: AppModel
    var words = true

    var body: some View {
        PillMenu {
            Picker("Camera", selection: Binding(get: { model.ownCard ? AppModel.card : model.cameraID ?? "" }, set: { model.selectCamera($0) })) {
                if model.cameraID == nil, !model.ownCard { Text("No camera").tag("") }
                ForEach(model.cameras) { Text($0.name).tag($0.id) }
                Divider()
                Text("Camera records to its own card").tag(AppModel.card)
            }.pickerStyle(.inline).labelsHidden()
        } face: {
            Image(systemName: model.ownCard ? "sdcard" : "video")
            if words { Text(model.ownCard ? "On its own card" : model.cameraName ?? "No camera").lineLimit(1) }
        }
        .fixedSize().accessibilityLabel("Camera: \(model.cameraName ?? "No camera")")
        .disabled(model.state != .idle)
    }
}

/// The mic that hears. `name` is what it says beside the icon. nil: only the icon.
struct MicMenu: View {
    @ObservedObject var model: AppModel
    var name: String?

    var body: some View {
        PillMenu {
            MicrophonePicker(model: model)
        } face: {
            Image(systemName: "mic")
            if let name { Text(name).lineLimit(1) }
        }
        .fixedSize().accessibilityLabel("Mic: \(model.micName ?? "No mic")")
        .disabled(model.state != .idle)
    }
}

/// Both the device bar and the window status use the same live microphone choices.
struct MicrophonePicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Picker("Mic", selection: Binding(get: { model.micID ?? "" }, set: { model.selectMic($0) })) {
            if model.micID == nil { Text("No mic").tag("") }
            ForEach(model.mics) { Text($0.name).tag($0.id) }
        }
        .pickerStyle(.inline).labelsHidden().disabled(model.state != .idle)
    }
}
