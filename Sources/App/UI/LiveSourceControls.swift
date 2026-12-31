import Document
import SwiftUI

/// The preview can switch between individual live pictures without changing what is being captured.
struct LiveSourceControls: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel
    var compact = false

    var body: some View {
        let choices = LiveSourceChoice.available(in: model)
        let selected = choices.first { $0.source == scene.focusedSource }
        if choices.count > 1 || scene.focusedSource != nil {
            HStack(spacing: 5) {
                PillMenu {
                    if scene.focusedSource != nil {
                        Button("Show all sources") { scene.showAllSources() }
                        Divider()
                    }
                    ForEach(choices) { choice in
                        Button { scene.focus(choice.source) } label: {
                            Label(choice.name, systemImage: choice.source == scene.focusedSource ? "checkmark" : choice.icon)
                        }
                    }
                } face: {
                    Image(systemName: selected?.icon ?? "rectangle.on.rectangle")
                    Text(compact ? "Sources" : selected?.name ?? "Sources")
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 110)
                }
                .accessibilityLabel("Sources")
                .accessibilityValue(selected?.name ?? "All sources")
                .howTo("Focus a source")

                if scene.focusedSource != nil {
                    Button { scene.showAllSources() } label: {
                        Label("Show all", systemImage: "rectangle.on.rectangle")
                    }
                    .buttonStyle(.pill)
                    .accessibilityLabel("Show all sources")
                    .howTo("Focus a source")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .glass()
            .fixedSize()
            .tourStop(.sourceFocus)
        }
    }
}

struct LiveSourceChoice: Identifiable {
    let source: CardSource
    let name: String
    let icon: String

    var id: CardSource { source }

    @MainActor
    static func available(in model: AppModel) -> [Self] {
        let scene = model.scene
        let choices: [Self] = scene.sources.compactMap { source in
            switch source {
            case .me:
                guard model.cameraOn, !model.noPicture, model.cameraID != nil else { return nil }
                return Self(source: source, name: "Camera", icon: "video")
            case .camera2:
                return Self(source: source, name: "Second angle", icon: "video")
            case .screen:
                if let filmed = scene.filmed, filmed.source == source {
                    let desk = filmed.kind == .desk
                    return Self(source: source, name: desk ? "Desk from above" : filmed.kind.name,
                                icon: desk ? "deskview" : "rectangle.and.pencil.and.ellipsis")
                }
                let capture = scene.capture(of: source)
                let pick = capture === scene.screen ? scene.pick : capture?.pick
                let icon = capture?.monitorID != nil ? "display" : pick?.title != nil ? "macwindow" : pick?.app != nil ? "app" : "rectangle.on.rectangle"
                return Self(source: source, name: scene.screenName(source), icon: icon)
            case .guest:
                return nil
            }
        }
        return disambiguated(choices)
    }

    static func disambiguated(_ choices: [Self]) -> [Self] {
        let grouped = Dictionary(grouping: choices, by: \.name)
        return choices.map { choice in
            guard let matches = grouped[choice.name], matches.count > 1,
                  let index = matches.firstIndex(where: { $0.source == choice.source }) else { return choice }
            return Self(source: choice.source, name: "\(choice.name) \(index + 1)", icon: choice.icon)
        }
    }
}

struct LiveSourceTile: Equatable {
    let source: CardSource
    let box: CGRect

    static func clicked(_ tiles: [Self], at point: CGPoint, from start: CGPoint) -> CardSource? {
        guard hypot(point.x - start.x, point.y - start.y) < 4 else { return nil }
        guard let tile = tiles.last(where: { $0.box.contains(point) }),
              tile.source == tiles.last(where: { $0.box.contains(start) })?.source else { return nil }
        return tile.source
    }
}

struct StudioSourceLabels: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: SceneModel

    var body: some View {
        let choices = LiveSourceChoice.available(in: model)
        if choices.count > 1 {
            ZStack(alignment: .topLeading) {
                ForEach(scene.previewSourceTiles, id: \.source) { tile in
                    if tile.box.width >= 48, tile.box.height >= 38,
                       let choice = choices.first(where: { $0.source == tile.source }) {
                        label(choice, in: tile.box)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
        }
    }

    private func label(_ choice: LiveSourceChoice, in box: CGRect) -> some View {
        let status = model.sourceRecordingStatus(choice.source)
        let quiet = scene.focusedSource.map { $0 != choice.source } ?? ["Offline", "Waiting"].contains(status)
        return VStack(alignment: .leading, spacing: 2) {
            Label(choice.name, systemImage: choice.icon)
                .font(.kit(.small)).lineLimit(1)
            if !status.isEmpty {
                Text(status).font(.system(size: 10)).lineLimit(1)
            }
        }
        .foregroundStyle(quiet ? .white.opacity(0.7) : .white)
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 7))
        .frame(maxWidth: max(1, box.width - 12), alignment: .leading)
        .offset(x: box.minX + 6, y: box.maxY - (status.isEmpty ? 25 : 38))
        .accessibilityElement(children: .combine)
    }
}
