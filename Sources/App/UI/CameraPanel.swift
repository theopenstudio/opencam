import Document
import Capture
import SwiftUI

/// Opens the camera settings, and says which picture is set.
struct CameraButton: View {
    @ObservedObject var model: AppModel
    var compact = false

    var body: some View {
        Button { model.showCamera.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "slider.horizontal.3")
                if !compact { Text("Picture") }
            }
        }
        .buttonStyle(.pill).focusable(false)
        // Open during a take too: Zoom can be changed while recording. The rest of the panel waits.
        .howTo("Camera settings", "Choose the size and speed of the picture, zoom in, or reconnect the camera.")
        .accessibilityLabel("Picture settings")
    }
}

struct CameraPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var clock: ClockModel
    @ObservedObject var scene: SceneModel
    var deviceCheck = false

    @State private var cameraExpanded = true
    @State private var secondExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DisclosureGroup(isExpanded: $cameraExpanded) {
                primary.padding(.top, 10)
            } label: {
                cameraHeading(model.ownCard ? "Own card" : "Camera 1", name: model.cameraName ?? "No camera")
            }
            if SecondCameraMenu.isAvailable(model) {
                Divider()
                DisclosureGroup(isExpanded: $secondExpanded) {
                    SecondCameraRows(model: model, scene: scene).padding(.top, 10)
                } label: {
                    cameraHeading("Camera 2", name: secondName)
                }
            }
        }
        .focusable(false)
        .padding(14)
        .frame(maxWidth: 350)
        .onAppear { model.refreshLook() }
    }

    private var secondName: String? {
        guard let id = model.secondID else { return nil }
        return model.cameras.first { $0.id == id }?.name ?? "Disconnected"
    }

    private func cameraHeading(_ title: String, name: String?) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.kit(.body)).fontWeight(.semibold)
            if let name { Text(name).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1) }
        }
    }

    private var primary: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.ownCard {
                if model.state == .idle { reference }
            } else if model.cameraID != nil {
                if !deviceCheck { zoom }
                if model.state == .idle {
                    Toggle("Mirror new takes", isOn: Binding(get: { model.isMirrored(model.cameraID) }, set: { model.setMirrored($0) }))
                        .howTo("Mirror")
                }
            }
            if model.cameraID != nil {
                if model.state == .idle {
                    settings
                } else {
                    Text("Format is held until you stop.")
                        .font(.kit(.small)).foregroundStyle(.quiet)
                }
            }
        }
    }

    /// The slider sticks to 1x and to the steps on the buttons, so it is easy to land on them.
    static func snapped(_ z: Double) -> Double {
        for k in [1.0, 1.5, 2.0, 3.0] where abs(z - k) < (k == 1 ? 0.08 : 0.05) { return k }
        return z
    }

    /// Looking at the middle is easy to land on too.
    static func centered(_ v: Double) -> Double { abs(v) < 0.06 ? 0 : v }

    /// The one in use is filled in. Changing lens waits for the take to end.
    @ViewBuilder private func zoomButton(_ k: Double, _ z: Double) -> some View {
        let pick = CameraLook.pick(k)
        let on = pick.ultraWide == model.look.ultraWideOn && abs(z - pick.zoom) < 0.01
        let button = Button(String(format: "%g", k) + "x") { model.pickZoom(k) }
            .controlSize(.small)
            .disabled(model.state != .idle && pick.ultraWide != model.look.ultraWideOn)
            .howTo("Zoom the picture", k < 1 ? "The iPhone\'s wider lens." : nil)
        if on { button.buttonStyle(.pillMain) } else { button.buttonStyle(.pill) }
    }

    /// Zoom in on the picture. The camera still records all of it: only the finished picture is cropped, so it can be changed later.
    @ViewBuilder private var zoom: some View {
        let z = scene.zoom
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Zoom")
                Slider(value: Binding(get: { z }, set: { model.setZoom(Self.snapped($0)) }), in: 1...SceneLayout.mostZoom)
                Text(String(format: "%.1fx", model.look.shown(z))).monospacedDigit().frame(width: 38, alignment: .trailing)
            }
            .howTo("Zoom the picture", "Zooms in on the middle of the picture. The camera still records all of it.")
            HStack(spacing: 6) {
                ForEach(model.look.zoomButtons, id: \.self) { k in zoomButton(k, z) }
            }
            if z > 1.0001 {
                HStack {
                    Text("Left and right")
                    Slider(value: Binding(get: { scene.panX }, set: { model.setZoom(z, panX: Self.centered($0)) }), in: -1...1)
                }
                .howTo("Zoom the picture", "Moves the zoomed picture left or right.")
                HStack {
                    Text("Up and down")
                    Slider(value: Binding(get: { scene.panY }, set: { model.setZoom(z, panY: Self.centered($0)) }), in: -1...1)
                }
                .howTo("Zoom the picture", "Moves the zoomed picture up or down.")
                if clock.width > 0 {
                    Text("Shows the middle \(Int(Double(clock.width) / z)) x \(Int(Double(clock.height) / z)) of the camera. The recording keeps all of it.")
                        .font(.system(size: 13)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var reference: some View {
        Text("OpenCam records your mic, marks and script. Add the camera's file later.")
            .font(.system(size: 13)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        SettingRow.row("Reference picture", [("", "Off")] + model.cameras.map { ($0.id, $0.name) }, model.cameraID ?? "") { model.selectReference($0) }
        if model.cameraID != nil {
            Text("It's saved small, so it takes little space.").font(.system(size: 13)).foregroundStyle(.quiet)
        }
    }

    @ViewBuilder private var settings: some View {
        Group {
            Divider()
            arriving
            DisclosureGroup("Format") {
                VStack(alignment: .leading, spacing: 8) {
                    PictureFormat(model: model)
                    if isOsmo, !model.ownCard { osmoSizes }
                    if let speed = model.cameraSpeed {
                        Text(speed > 480 ? "USB: \(speed / 1000) Gb/s" : "USB: \(speed) Mb/s. Fine for 1080p. 4K may need a faster cable (5 Gb/s or more).")
                            .font(.kit(.small)).foregroundStyle(speed > 480 ? Kit.quiet : Kit.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 8)
            }
            PillMenu {
                if !model.ownCard, model.look.centerStage {
                    Toggle("Wider view (Center Stage)", isOn: Binding(get: { model.look.centerStageOn }, set: { model.setCenterStage($0) }))
                        .howTo("Camera look")
                }
                if !model.ownCard, model.look.effects {
                    Button("Video Effects") { model.openVideoEffects() }.howTo("Camera look")
                }
                if !model.ownCard, !model.look.isEmpty { Divider() }
                Button("Reconnect camera") { model.reconnectCamera() }
                    .howTo("Camera settings", "Turns the camera's picture off and on again.")
                Button("Copy details") { model.copyCameraReport() }
                    .howTo("No picture", "Copies what the camera was asked for and what it sends.")
            } face: {
                Text("Camera actions")
            }
        }
    }

    @ViewBuilder private var arriving: some View {
        let ok = clock.width > 0
        if model.cameraOn {
            Label(ok ? "\(clock.width) × \(clock.height) · \(Int(clock.fps.rounded())) fps" : "Waiting for picture",
                  systemImage: ok ? "checkmark.circle" : "video.slash")
                .font(.kit(.small)).monospacedDigit().foregroundStyle(ok ? Kit.quiet : Kit.amber)
        } else {
            Button("Turn the camera on") { model.turnOn() }.howTo("Camera on and off")
        }
    }

    private var isOsmo: Bool { model.cameraIsOsmo }

    /// The Osmo's 2.7K, 3K and other sizes are only on its card: over USB it sends 720p, 1080p and 4K.
    @ViewBuilder private var osmoSizes: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Over USB the Osmo sends 720p, 1080p or 4K, wide or tall. For 2.7K or 3K, it records to its own card.")
                .font(.system(size: 13)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Use its card") { model.selectCamera(AppModel.card) }
                .howTo("Camera records to its own card")
        }
    }
}

/// A name, and the choice made for it.
enum SettingRow {
    @MainActor static func row<ID: Hashable>(_ title: String, _ all: [(ID, String)], _ now: ID, _ pick: @escaping (ID) -> Void) -> some View {
        HStack {
            Text(title).fixedSize()
            Spacer(minLength: 8)
            if all.count > 1 {
                Picker(title, selection: Binding(get: { now }, set: pick)) {
                    ForEach(all, id: \.0) { Text($0.1).tag($0.0) }
                }
                .labelsHidden().frame(maxWidth: 170)
            } else if let value = all.first?.1 {
                Text(value).foregroundStyle(.quiet).lineLimit(1)
            }
        }
        .howTo("Camera settings", "Only what your camera offers is listed.")
    }
}

/// Size, frames a second and type, or Auto. In the camera's settings and in the Studio's.
struct PictureFormat: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Toggle("Auto: the best picture that works", isOn: Binding(
            get: { model.formatChoice == nil }, set: { model.selectFormat($0 ? nil : model.format?.id) }))
            .howTo("Camera settings", "Uses the biggest picture. If nothing arrives, it tries a smaller one.")
        if let now = model.format {
            SettingRow.row("Size", sizes.map { ($0, $0.replacingOccurrences(of: "x", with: " x ") + (Self.names[$0].map { "  (\($0))" } ?? "")) }, now.size) { pick(size: $0) }
            SettingRow.row("Frames a second", rates(now).map { ($0, "\($0)") }, now.rate) { pick(size: now.size, rate: $0) }
            SettingRow.row("Type", kinds(now).map { ($0, name(kind: $0)) }, now.kind) { pick(size: now.size, rate: now.rate, kind: $0) }
        }
    }

    private static let names = ["3840x2160": "4K", "1920x1080": "1080p", "1280x720": "720p", "2160x3840": "4K tall", "1080x1920": "1080p tall", "720x1280": "720p tall"]

    private var sizes: [String] { unique(model.formats.map(\.size)) }
    private func rates(_ f: FormatInfo) -> [Int] { unique(model.formats.filter { $0.size == f.size }.map(\.rate)).sorted(by: >) }
    private func kinds(_ f: FormatInfo) -> [String] { unique(model.formats.filter { $0.size == f.size && $0.rate == f.rate }.map(\.kind)) }

    private func unique<T: Hashable>(_ all: [T]) -> [T] {
        var seen = Set<T>()
        return all.filter { seen.insert($0).inserted }
    }

    private var isOsmo: Bool { model.cameraIsOsmo }

    /// What each type really is depends on the camera, and only the Osmo's are known.
    private func name(kind: String) -> String {
        if isOsmo { return kind == "420v" ? "MJPEG (best)" : kind == "2vuy" ? "H.264 (may stay black)" : kind }
        return kind
    }

    private func pick(size: String, rate: Int? = nil, kind: String? = nil) {
        if let id = FormatInfo.closest(model.formats, size: size, rate: rate ?? model.format?.rate, kind: kind ?? model.format?.kind)?.id { model.selectFormat(id) }
    }
}

extension AppModel {
    var cameraIsOsmo: Bool { cameraName?.lowercased().contains("osmo") == true }
}
