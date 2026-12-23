import AppKit
import SwiftUI

/// A registered camera is offered in the preview only while macOS reports it available.
struct CameraRegistrationSettings: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Text("Registered cameras").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Register the cameras you want to use in OpenCam. Available registered cameras appear in the preview.").font(.callout).foregroundStyle(.secondary)
            if model.registeredCameras.isEmpty { Text("No cameras registered").foregroundStyle(.secondary) }
            ForEach(model.registeredCameras) { camera in
                LabeledContent(camera.name) {
                    HStack(spacing: 8) {
                        let available = model.cameras.contains(where: { $0.id == camera.id })
                        Label(available ? "Available" : "Unavailable", systemImage: available ? "checkmark.circle.fill" : "video.slash").foregroundStyle(available ? Kit.green : Kit.quiet)
                        Button("Forget") { model.forgetCamera(camera.id) }.disabled(model.state != .idle).howTo("Registered cameras")
                    }
                }
            }
            let other = model.detectedCameras.filter { camera in !model.registeredCameras.contains(where: { $0.id == camera.id }) }
            if !other.isEmpty {
                Text("Other available cameras").font(.headline).padding(.top, 12)
                ForEach(other) { camera in
                    LabeledContent(camera.name) {
                        Button("Register") { model.registerCamera(camera.id) }.disabled(model.state != .idle).howTo("Registered cameras")
                    }
                }
            }
            if !model.cameraAllowed { SettingsButton(pane: "Privacy_Camera") }
        }
        .padding(24).frame(width: 640)
    }
}

struct OpenCameraSettings: View {
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        Button("Camera settings") {
            SettingsTab.cameras.pick()
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .buttonStyle(.pill).howTo("Registered cameras")
    }
}
