import SwiftUI

/// A live device check using the same capture session and device choices as Record.
struct HomeCameraCheck: View {
    @ObservedObject var model: AppModel
    var body: some View {
        PreviewArea(model: model, prompter: model.prompter, home: true)
    }
}

/// Live status belongs to the preview too; it disappears with the hover controls.
struct HomePreviewLevels: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            HomeVideoStatus(clock: model.clock, cameraOn: model.cameraOn)
            Spacer(minLength: 0)
            AudioPanel(meter: model.meter, mic: model.micName, muted: model.muted)
                .frame(maxWidth: 220).frame(height: 53)
        }
        .padding(.horizontal, 10)
        .glass(0).allowsHitTesting(false)
    }
}

/// The actual incoming picture's dimensions and frame rate, independent of window layout.
private struct HomeVideoStatus: View {
    @ObservedObject var clock: ClockModel
    let cameraOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            KitLabel("Video")
            Text(cameraOn && clock.width > 0 ? "\(clock.width) x \(clock.height)" : "No live picture")
            if cameraOn && clock.width > 0 {
                Text(String(format: "%.1f fps", clock.fps))
                if clock.dropped > 0 { Text("\(clock.dropped) dropped").foregroundStyle(Kit.amber) }
            }
        }
        .font(.kit(.small)).monospacedDigit().foregroundStyle(.quiet)
        .howTo("Levels", "The size and frame rate of the live camera picture.")
    }
}
