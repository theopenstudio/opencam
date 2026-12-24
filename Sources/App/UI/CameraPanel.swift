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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.ownCard ? "Camera records to its own card" : model.cameraName ?? "No camera").font(.system(size: 17, weight: .semibold))
            // Zoom is only a change to the finished picture, so it works during a take, and is noted at that moment.
            if !deviceCheck, !model.ownCard, model.cameraID != nil { zoom }
            if model.state != .idle { Text("Stop recording to change the rest.").font(.system(size: 13)).foregroundStyle(.quiet) }
            Group {
                if model.ownCard { reference } else { arriving }
                if !model.ownCard, model.cameraID != nil {
                    Toggle("Mirror: flip new takes left to right", isOn: Binding(get: { model.isMirrored(model.cameraID) }, set: { model.setMirrored($0) }))
                        .howTo("Mirror")
                }
                if !model.ownCard, model.cameraID != nil { second }
                if !model.ownCard || model.cameraID != nil { settings }
            }
            .disabled(model.state != .idle)
        }
        .focusable(false)
        .padding(18)
        .frame(maxWidth: 350)
        .onAppear { model.refreshLook() }
    }

    /// Only what this camera can do, besides Zoom: Center Stage and Video Effects.
    @ViewBuilder private var looks: some View {
        let look = model.look
        if !look.isEmpty {
            Divider()
            if look.centerStage {
                Toggle("Wider view: Center Stage keeps you in the picture", isOn: Binding(get: { look.centerStageOn }, set: { model.setCenterStage($0) }))
                    .howTo("Camera look", "Uses the wide lens and keeps you in the picture. It is a setting of your Mac, also in Control Center.")
            }
            if look.effects {
                lookRow("Studio Light, portrait and reactions", button: "Video Effects") { model.openVideoEffects() }
            }
        }
    }

    private func lookRow(_ text: String, button: String, _ action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(button, action: action).howTo("Camera look")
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

    /// Another camera, filmed at the same time. Each take gets its file, and nothing is switched for you.
    @ViewBuilder private var second: some View {
        HStack {
            Text("Second camera")
            Spacer()
            Picker("Second camera", selection: Binding(get: { model.secondID ?? "" }, set: { model.selectSecond($0.isEmpty ? nil : $0) })) {
                Text("None").tag("")
                ForEach(model.cameras.filter { $0.id != model.cameraID }) { Text($0.name).tag($0.id) }
            }
            .labelsHidden().frame(width: 190)
        }
        .howTo("Second camera while recording")
        if model.secondID != nil {
            Text("Records a second picture at the same time, with no sound. It is added to the take as camera 2. Press 1 or 2 in the editor to switch.")
                .font(.system(size: 13)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var reference: some View {
        Text("OpenCam records your mic, marks and script. Add the camera's file later.")
            .font(.system(size: 13)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        SettingRow.row("Reference picture", [("", "Off")] + model.cameras.map { ($0.id, $0.name) }, model.cameraID ?? "") { model.selectReference($0) }
        if model.cameraID != nil {
            Text("It's saved small, so it takes little space.").font(.system(size: 13)).foregroundStyle(.quiet)
            arriving
        }
    }

    @ViewBuilder private var settings: some View {
        Group {
            Divider()
            PictureFormat(model: model)
            if isOsmo, !model.ownCard { osmoSizes }
            if let speed = model.cameraSpeed {
                Text(speed > 480 ? "USB: \(speed / 1000) Gb/s" : "USB: \(speed) Mb/s. Fine for 1080p. 4K may need a faster cable (5 Gb/s or more).")
                    .font(.system(size: 13)).foregroundStyle(speed > 480 ? Kit.quiet : Kit.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button("Reconnect camera") { model.reconnectCamera() }
                    .howTo("Camera settings", "Turns the camera's picture off and on again.")
                Button("Copy details") { model.copyCameraReport() }
                    .howTo("No picture", "Copies what the camera was asked for and what it sends.")
            }
        }
    }

    @ViewBuilder private var arriving: some View {
        let ok = clock.width > 0
        if model.cameraOn {
            HStack(spacing: 7) {
                Circle().fill(ok ? Color.green : .red).frame(width: 9, height: 9)
                Text(ok ? "Arriving: \(String(clock.width)) x \(String(clock.height)), \(Int(clock.fps.rounded())) frames a second" : "Nothing is arriving from the camera")
                    .font(.system(size: 13)).monospacedDigit()
            }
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
            Picker(title, selection: Binding(get: { now }, set: pick)) {
                ForEach(all, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden().frame(maxWidth: 190).disabled(all.count < 2)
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
