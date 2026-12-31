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
    @State private var peeking = false
    @State private var mine: NSImage?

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
                if !call.screenPreviews.isEmpty {
                    Label("Screens", systemImage: "display.2").font(.kit(.small))
                        .onHover { peeking = $0 }
                        .help("Hover to see the screens being shared")
                }
            }
            if peeking && !call.screenPreviews.isEmpty {
                if call.sharing, let mine { preview(mine, "Your screen") }
                ForEach(call.guests) { guest in
                    if let image = call.screenPreviews[guest.id] { preview(image, call.name(of: guest.id)) }
                }
            }
        }
        .task(id: peeking && call.sharing && !call.screenPreviews.isEmpty) {
            mine = nil
            guard peeking, call.sharing, !call.screenPreviews.isEmpty else { return }
            while !Task.isCancelled {
                let data = await withCheckedContinuation { continuation in
                    call.live.preview { continuation.resume(returning: $0) }
                }
                guard !Task.isCancelled else { return }
                mine = data.flatMap { NSImage(data: $0) }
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
            Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 125)
        }
    }
}
