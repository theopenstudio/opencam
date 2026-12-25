import AppKit
import Document
import SwiftUI

/// The reactions on screen now.
@MainActor
final class ReactionModel: ObservableObject {
    struct Shown: Identifiable {
        let id = UUID()
        let emoji: String, box: Layer.Box
    }
    @Published private(set) var shown: [Shown] = []
    private var count = 0

    func show(_ emoji: String) {
        guard shown.count < 30 else { return }
        let one = Shown(emoji: emoji, box: Reaction.box(count))
        count += 1
        shown.append(one)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Reaction.seconds))
            self?.shown.removeAll { $0.id == one.id }
        }
    }

    /// After Stop: each one as a picture on the take, in its project's assets.
    static func attach(to movie: URL, _ take: Take) throws {
        guard !take.reactions.isEmpty else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("reactions-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var files: [String: Layer.Asset] = [:]
        for (n, emoji) in Reaction.all.enumerated() where take.reactions.contains(where: { $0.emoji == emoji }) {
            let url = folder.appendingPathComponent("Reaction \(n + 1).png")
            guard let data = picture(emoji) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url)
            files[emoji] = try ProjectAssets.add(url, for: movie).asset
        }
        var edit = try Edit.load(for: movie)
        var t = edit.timeline ?? Timeline(marks: take.marks, splits: take.splits, removed: take.removed)
        t.addReactions(take.reactions, length: take.duration) { files[$0] }
        edit.timeline = t
        try edit.save(for: movie)
    }

    /// The emoji alone, see-through around it.
    static func picture(_ emoji: String, side: Int = 512) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let words = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: Double(side) * 0.76)]), size = words.size()
        words.draw(at: NSPoint(x: (Double(side) - size.width) / 2, y: (Double(side) - size.height) / 2))
        context.flushGraphics()
        return rep.representation(using: .png, properties: [:])
    }
}

/// Over the live picture for a moment. Only on screen: no recording has it.
struct ReactionsOnPicture: View {
    @ObservedObject var reactions: ReactionModel
    @ObservedObject var scene: SceneModel
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            let v = scene.picture ?? .zero
            ForEach(reactions.shown) { one in
                Text(one.emoji).font(.system(size: min(one.box.width * v.width, one.box.height * v.height) * 0.8))
                    .position(x: v.minX + (one.box.x + one.box.width / 2) * v.width, y: v.minY + (one.box.y + one.box.height / 2) * v.height)
                    .transition(still ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            }
            .animation(.easeOut(duration: 0.25), value: reactions.shown.map(\.id))
        }
        .allowsHitTesting(false)
    }
}

/// In the Studio's bottom row, with a call.
struct ReactButton: View {
    @ObservedObject var model: AppModel
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: { ControlFace(title: "React", key: "", icon: "face.smiling") }
            .buttonStyle(.plain).focusable(false).howTo("React")
            .popover(isPresented: $shown, arrowEdge: .top) {
                HStack(spacing: 4) {
                    ForEach(Reaction.all, id: \.self) { emoji in
                        Button { model.react(emoji) } label: { Text(emoji).font(.system(size: 26)).padding(6).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("React with \(emoji)")
                    }
                }
                .padding(10).kitSheet()
            }
    }
}
