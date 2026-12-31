import SwiftUI

/// The camera in Home's row. Off, it turns one on. On, it is the camera menu with a way to turn it off.
struct HomeCameraPill: View {
    @ObservedObject var model: AppModel
    var words = true

    var body: some View {
        if model.cameraOn {
            HStack(spacing: 4) {
                CameraMenu(model: model, words: words)
                if SecondCameraMenu.isAvailable(model) { SecondCameraMenu(model: model, compact: !words) }
                Button { model.declinePreview() } label: { Image(systemName: "power") }
                    .buttonStyle(.round(28)).focusable(false).accessibilityLabel("Turn off camera").disabled(model.state != .idle)
            }
        } else {
            PillMenu { choices } face: {
                Image(systemName: model.ownCard ? "sdcard" : "video")
                if words { Text("Turn on camera") }
            }
            .fixedSize().accessibilityLabel("Turn on camera").disabled(model.state != .idle)
        }
    }

    @ViewBuilder private var choices: some View {
        let cameras = model.cameras
        ForEach(cameras) { camera in Button(camera.name) { model.choosePreviewCamera(camera.id) } }
        if let first = cameras.first(where: { $0.id == model.cameraID }) ?? cameras.first, cameras.count > 1 {
            let others = cameras.filter { $0.id != first.id }
            if others.count == 1, let second = others.first {
                Button("Both") { model.choosePreviewCamera(first.id, second: second.id) }
            } else {
                Menu("Two cameras") {
                    ForEach(others) { second in Button("\(first.name) + \(second.name)") { model.choosePreviewCamera(first.id, second: second.id) } }
                }
            }
        }
        // Plugged in, but hidden: one click shows it again and uses it.
        if cameras.isEmpty { ForEach(model.detectedCameras) { camera in Button(camera.name) { model.useHiddenCamera(camera.id) } } }
        Divider()
        Button("Camera records to its own card") { if model.ownCard { model.turnOn() } else { model.selectCamera(AppModel.card) } }
    }
}
