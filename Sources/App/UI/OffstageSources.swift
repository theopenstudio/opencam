import Capture
import Document
import SwiftUI

/// Uses the already filtered capture. Never request a new screenshot of a private desktop.
struct OffstageSources: View {
    let app: AppModel
    @ObservedObject var scene: SceneModel
    let compact: Bool

    var body: some View {
        let items = LiveSourceChoice.available(in: app).filter {
            ($0.source.isScreen || $0.source == .camera2) && !scene.scene.shows($0.source)
        }
        if !items.isEmpty {
            HStack(spacing: 4) {
                ForEach(items.prefix(compact ? 1 : 3)) { item in
                    OffstageTile(app: app, scene: scene, item: item)
                }
                if items.count > (compact ? 1 : 3) {
                    PillMenu {
                        ForEach(items) { item in
                            Button(item.name) { scene.focus(item.source) }
                        }
                    } face: { Text("+\(items.count - (compact ? 1 : 3))") }
                    .accessibilityLabel("More sources outside the frame")
                }
            }.fixedSize()
        }
    }
}

private struct OffstageTile: View {
    let app: AppModel
    let scene: SceneModel
    let item: LiveSourceChoice
    @State private var image: CGImage?
    @State private var status = "Waiting"
    @State private var hovering = false

    var body: some View {
        Button { scene.focus(item.source) } label: {
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else { Image(systemName: item.icon) }
            }
            .frame(width: 46, height: 28)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 5))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .opacity(hovering ? 1 : 0.78)
            .overlay(alignment: .topTrailing) {
                if status == "REC" {
                    Circle().fill(Kit.stop).frame(width: 7, height: 7).padding(2)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(hovering ? 1 : 0.4)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Show \(item.name), \(status)")
        .help("Show \(item.name) · \(status) · Outside the frame")
        .task(id: item.name) {
            image = nil
            while !Task.isCancelled {
                status = app.sourceRecordingStatus(item.source)
                if item.source == .camera2 { image = app.secondPicture }
                else if let capture = scene.capture(of: item.source) {
                    capture.thumbnail { picture in
                        DispatchQueue.main.async {
                            if scene.capture(of: item.source) === capture { image = picture }
                        }
                    }
                }
                try? await Task.sleep(for: .milliseconds(750))
            }
        }
    }
}
