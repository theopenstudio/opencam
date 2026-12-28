import AppKit
import SwiftUI

/// Every camera the Mac reports is there to use. This is only to keep one out of the way.
struct CameraSettings: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Text("Cameras").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Any camera you plug in shows up by itself. Hide one you never want to use here.").font(.callout).foregroundStyle(.secondary)
            if model.cameraAllowed, model.detectedCameras.isEmpty { Text("No camera connected").foregroundStyle(.secondary) }
            ForEach(model.detectedCameras) { camera in
                let hidden = model.hiddenCameras.contains(camera.id)
                LabeledContent(camera.name) {
                    HStack(spacing: 8) {
                        Label(hidden ? "Hidden" : "Available", systemImage: hidden ? "eye.slash" : "checkmark.circle.fill").foregroundStyle(hidden ? Kit.quiet : Kit.green)
                        Button(hidden ? "Show" : "Hide") { hidden ? model.showCamera(camera.id) : model.hideCamera(camera.id) }
                            .disabled(model.state != .idle).howTo("Your cameras")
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
        .buttonStyle(.pill).howTo("Your cameras")
    }
}
