import Capture
import Document
import SwiftUI

/// The camera choices shared by the picture bar and the Picture inspector.
struct SecondCameraMenu: View {
    @ObservedObject var model: AppModel
    var compact = false

    @MainActor static func choices(_ model: AppModel) -> [DeviceInfo] {
        model.cameras.filter { $0.id != model.cameraID }
    }

    @MainActor static func deskCamera(_ model: AppModel) -> JobCamera? {
        guard !model.inPodcast, model.state == .idle else { return nil }
        return model.jobCamera.flatMap { $0.id == model.cameraID && $0.hasDesk ? $0 : nil }
    }

    @MainActor static func isAvailable(_ model: AppModel) -> Bool {
        !model.ownCard && model.cameraID != nil &&
            (model.secondID != nil || choices(model).contains { model.canSelectSecond($0.id) } || deskCamera(model) != nil)
    }

    private var name: String? { model.cameras.first { $0.id == model.secondID }?.name }

    var body: some View {
        let available = Self.choices(model).filter { $0.id == model.secondID || model.canSelectSecond($0.id) }
        PillMenu {
            if model.secondID != nil {
                Button("Remove Camera 2") { model.selectSecond(nil) }.disabled(!model.canSelectSecond(nil))
                Divider()
            }
            ForEach(available) { camera in
                Button {
                    model.selectSecond(camera.id)
                } label: {
                    selectedLabel(camera.name, selected: camera.id == model.secondID)
                }
            }
            if let phone = Self.deskCamera(model) {
                Button {
                    model.pick(.desk)
                } label: {
                    selectedLabel("\(phone.name) Desk View", selected: phone.id == model.secondID)
                }
            }
            if model.state != .idle, available.allSatisfy({ $0.id == model.secondID }) {
                Text("Choose another camera for the next take.")
            }
            if model.secondID != nil, !model.showCamera {
                Divider()
                Button("Camera 2 settings") { model.showCamera = true }
            }
        } face: {
            if compact { Image(systemName: "video"); Text("2") }
            else { Text(name ?? (model.secondID == nil ? "Add camera" : "Camera 2")) }
        }
        .fixedSize()
        .accessibilityLabel(model.secondID == nil ? "Add second camera" : "Camera 2: \(name ?? "Disconnected")")
        .accessibilityIdentifier("camera-2-menu")
        .howTo("Second camera while recording")
    }

    @ViewBuilder private func selectedLabel(_ title: String, selected: Bool) -> some View {
        if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
}

/// Camera 2's own status, framing controls and selection.
struct SecondCameraRows: View {
    static let previewKey = "showSecondCameraPreview"

    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel
    @AppStorage(SecondCameraRows.previewKey) private var showPreview = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.secondID != nil {
                if model.cameraOn {
                    let ready = model.jobNow == .angle ? model.secondPicture != nil : scene.filmSize != nil
                    Label(ready ? "Live picture" : "Waiting for picture", systemImage: ready ? "checkmark.circle" : "video.slash")
                        .font(.kit(.small)).foregroundStyle(ready ? Kit.quiet : Kit.amber)
                }
                if model.state == .idle, let camera = model.jobCamera, !model.inPodcast {
                    let jobs = CameraJob.allCases.filter { $0.works(camera, first: model.cameraID) }
                    SettingRow.row("Use for", jobs.map { ($0, $0.label) }, model.jobNow) { model.pick($0) }
                    if let advice = CameraJob.advice(model.jobNow, camera, first: model.cameraID), camera.id != model.cameraID {
                        Text(advice).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    if model.jobNow.usesDeskView(camera) {
                        Button("Line up the phone…") { model.lineUpDesk() }
                            .buttonStyle(.pill).howTo("Film your desk from above")
                    }
                }
                if let film = scene.filmed { FilmControls(scene: scene, look: film) }
                if model.jobNow == .angle {
                    Toggle("Show preview", isOn: $showPreview).howTo("Second camera while recording")
                }
                if model.canSelectSecond(nil) {
                    Button("Remove camera") { model.selectSecond(nil) }
                        .buttonStyle(.pill).howTo("Second camera while recording")
                    if model.state == .recording || model.state == .paused {
                        Text("Removing keeps the footage already recorded. Camera 2 can be added again on the next take.")
                            .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                let canAdd = SecondCameraMenu.choices(model).contains { model.canSelectSecond($0.id) }
                if canAdd || SecondCameraMenu.deskCamera(model) != nil {
                    SecondCameraMenu(model: model)
                } else if model.state == .recording || model.state == .paused {
                    Text("Choose another camera for the next take.")
                        .font(.kit(.small)).foregroundStyle(.quiet)
                }
            }
        }
    }
}

/// Rotate, Straighten and Easier to read. They change the finished picture, never the file, so they work during a take.
struct FilmControls: View {
    @ObservedObject var scene: SceneModel
    let look: FilmedScreen

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { scene.turnFilm() } label: { Label("Rotate", systemImage: "rotate.right") }.howTo("Straighten a whiteboard", "Turns the picture a quarter to the right.")
                Button { scene.straightening = true } label: { Label("Straighten...", systemImage: "skew") }.disabled(scene.filmSize == nil).howTo("Straighten a whiteboard")
            }
            .buttonStyle(.pill).focusable(false)
            Toggle("Easier to read: whiter paper, darker ink", isOn: Binding(get: { look.clear == true }, set: { scene.clearFilm($0) }))
                .howTo("Straighten a whiteboard", "Lifts the white and darkens what is written. It adds nothing that isn't there.")
            if let words = Self.words(scene.search) { Text(words).font(.system(size: 13)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
        }
    }

    static func words(_ search: BoardSearch) -> String? {
        switch search {
        case .off: nil
        case .looking: "Looking for the corners of the board..."
        case .found: "Straightened by itself. Straighten lets you move the corners."
        case .missed: "No clear corners found. Straighten lets you drag them."
        }
    }
}

/// The same, in the menu of the screens.
struct FilmItems: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        if let one = scene.filmed {
            Section(one.kind.name) {
                Button("Rotate") { scene.turnFilm() }
                Button("Straighten...") { scene.straightening = true }.disabled(scene.filmSize == nil)
                Toggle("Easier to read", isOn: Binding(get: { one.clear == true }, set: { scene.clearFilm($0) }))
            }
        }
    }
}

/// The corners, over the live picture.
struct LiveCorners: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        if scene.straightening, let one = scene.filmed {
            CornersPanel(look: one, still: { await scene.filmStill() }, set: { new, done in
                scene.setCorners(new, dragging: !done)
            }, close: { scene.straightening = false })
        }
    }
}
