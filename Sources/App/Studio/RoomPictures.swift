import Document
import SwiftUI

extension SceneModel {
    var roomFaces: [CardSource] { [.me] + linked.map(CardSource.guest) }

    /// Keep an explicit box for each face. Hiding one must not distribute its space to the rest.
    func stackFaces() {
        guard !linked.isEmpty else { return }
        let faces = roomFaces, size = frameNow
        let width = min(0.32, 0.145 * size.height / size.width)
        let screens = scene.shownCards.filter { $0.isScreen && sources.contains($0) }
        let style: Arrangement = screens.isEmpty ? .stage : screens.count == 1 ? .round : .monitors
        var next = scene.arranged(style, has: faces + screens, main: screens.first, frame)
        for (i, who) in faces.enumerated() {
            next = next.with(who) {
                if screens.isEmpty { $0.ball = true }
                $0.box = .init(x: 0.98 - width / 2, y: 0.1 + Double(i) * 0.16, width: width)
            }
        }
        step(next)
    }

    func showFaces(only: CardSource?) {
        guard only.map(roomFaces.contains) ?? true else { return }
        for who in roomFaces where only == nil || who == only { bringBack(who) }
        if let only { for who in roomFaces where who != only { hide(who) } }
    }
}

/// The same choices beside the guest cards and under the Presenter pill.
struct RoomPictures: View {
    @ObservedObject var call: CallModel
    @ObservedObject var scene: SceneModel
    var presenter: PresentModel?
    @State private var ownPreview: NSImage?

    var body: some View {
        let people = presenter.map { p in (p.faceless ? [] : [CardSource.me]) + p.guestIDs.map(CardSource.guest) } ?? scene.roomFaces
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Menu("Faces") {
                    Button("Stack vertically") {
                        if let presenter { presenter.stackFaces() } else { scene.stackFaces() }
                    }
                    Button(people.count == 2 ? "Show both" : "Show all") { show(nil) }
                    ForEach(people, id: \.self) { who in
                        let name = who == .me ? "Me" : call.personName(who)
                        Button("Only \(name)") { show(who) }
                    }
                }.fixedSize().howTo("Arrange faces and screens, step by step")
            }
            incomingScreens
        }
    }

    @ViewBuilder private var incomingScreens: some View {
        let own = CallModel.ownScreen
        let sharing = call.screenPreviewOrder.filter { call.screenPreviews[$0] != nil } + (call.sharing ? [own] : [])
        let selected = call.focusedScreen
        if !sharing.isEmpty {
            Menu("Shared screens") {
                Button("Follow newest share") { call.focusScreen(nil) }
                ForEach(sharing, id: \.self) { source in
                    let name = source == own ? "Your screen" : call.name(of: source)
                    Button(call.hiddenScreens.contains(source) ? "Show \(name)" : "View \(name)") {
                        call.focusScreen(source)
                    }
                }
                if let selected, selected != own {
                    Button("Hide from stage") { call.hideGuestScreen(selected) }
                }
            }
            if let selected, let image = selected == own ? ownPreview : call.screenPreviews[selected] {
                preview(image, selected == own ? "Your screen" : "\(call.name(of: selected))’s screen")
            }
        }
        Color.clear.frame(height: 0)
            .task(id: selected == own) {
                ownPreview = nil
                guard selected == own else { return }
                while !Task.isCancelled {
                    let data = await withCheckedContinuation { continuation in
                        call.live.preview { continuation.resume(returning: $0) }
                    }
                    guard !Task.isCancelled else { return }
                    ownPreview = data.flatMap { NSImage(data: $0) }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
    }

    private func show(_ only: CardSource?) {
        if let presenter { presenter.showFaces(only: only) } else { scene.showFaces(only: only) }
    }

    private func preview(_ image: NSImage, _ name: String) -> some View {
        VStack(alignment: .leading) {
            Text(name).font(.kit(.small)).lineLimit(1)
            Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 160)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.purple, lineWidth: 2))
        }
    }
}
