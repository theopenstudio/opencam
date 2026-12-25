import CoreImage
import Document
import Render
import SwiftUI
import UniformTypeIdentifiers

/// Over the live picture, where it will be in the video. Only on screen: no recording has it.
struct OnScreenOnPicture: View {
    @ObservedObject var model: OnScreenModel
    @ObservedObject var scene: SceneModel
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        if let v = scene.picture, v.width > 1 {
            ZStack(alignment: .topLeading) {
                ForEach(model.showing.filter { $0.kind != .sound }.sorted { $0.kind.order < $1.kind.order }) { item in
                    let b = model.layer(item, in: v.size).box
                    one(item, v.size)
                        .frame(width: b.width * v.width, height: b.height * v.height)
                        .position(x: v.minX + (b.x + b.width / 2) * v.width, y: v.minY + (b.y + b.height / 2) * v.height)
                        .transition(item.kind == .banner && !still ? .offset(y: v.height * 0.06).combined(with: .opacity) : .opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: model.up)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func one(_ item: OnScreenItem, _ size: CGSize) -> some View {
        if item.kind == .banner {
            if let image = Self.words(model.kit.layer(item), size) { Image(decorative: image, scale: 2) }
        } else if let image = model.picture(item) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        }
    }

    /// Written by the same code as in the finished video.
    static func words(_ l: Layer, _ size: CGSize) -> CGImage? {
        let big = CGSize(width: size.width * 2, height: size.height * 2)
        guard let made = LayerDraw.words(l, size: big) else { return nil }
        return context.createCGImage(made, from: CGRect(x: 0, y: 0, width: l.box.width * big.width, height: l.box.height * big.height), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
    private static let context = CIContext()
}

private extension OnScreenItem.Kind {
    /// The overlay is under the rest, and banners are over it.
    var order: Int { [.overlay: 0, .picture: 1, .logo: 2, .banner: 3][self] ?? 0 }
}

/// The Show tab: banners, your watermark and background, and pictures, each with a button to show it.
struct OnScreenPanel: View {
    @ObservedObject var model: OnScreenModel
    let scene: SceneModel
    /// The strips are open from the start.
    var open = false
    @State private var new = ""
    @State private var editing: String?
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                section("Banners", "Banners") {
                    ForEach(model.items(.banner)) { banner($0) }
                    HStack(spacing: 8) {
                        TextField("New banner", text: $new).textFieldStyle(.plain).kitField().focused($typing).onSubmit(add)
                        Button("Add", action: add).buttonStyle(.pill).disabled(clean(new).isEmpty)
                    }
                    look
                }
                section("Brand", "Watermark") {
                    watermark
                    Divider()
                    background
                    Divider()
                    slot(.overlay, "Add an overlay...")
                    quiet("An overlay is a see-through picture as large as the frame.")
                }
                section("Pictures", "Show a picture") {
                    ForEach(model.items(.picture)) { row($0) }
                    Button("Add a picture...") { choose(.picture) }.buttonStyle(.pill)
                }
                section("Music and sounds", "Music and sounds") {
                    ForEach(model.items(.sound)) { row($0) }
                    Button("Add a sound...") { choose(.sound) }.buttonStyle(.pill)
                    quiet("Only you hear it now, not your guests. Wear headphones, or your mic hears it too.")
                }
                quiet("None of this is in anyone's recording. After you stop, each one is on the take, to move, change or delete.")
            }
            .font(.kit(.row)).focusable(false)
            .padding(.horizontal, 14).padding(.vertical, 6)
        }
        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
        .dropDestination(for: URL.self) { urls, _ in
            for url in urls { model.add(ProjectAssets.isSound(url) ? .sound : .picture, file: url) }
            return !urls.isEmpty
        }
    }

    private func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        let text = clean(new)
        guard !text.isEmpty else { return }
        model.change { $0.items.append(.init(.banner, text: String(text.prefix(200)))) }
        new = ""
    }

    private func section<Content: View>(_ name: String, _ help: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KitLabel(name).howTo(help)
            content()
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).plate(Kit.Corner.card)
    }

    private func quiet(_ text: String) -> some View { Text(text).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private func banner(_ item: OnScreenItem) -> some View {
        if editing == item.id {
            HStack(spacing: 8) {
                TextField("Banner", text: $words).textFieldStyle(.plain).kitField().onSubmit { save(item) }
                Button("Save") { save(item) }.buttonStyle(.pill).disabled(clean(words).isEmpty)
            }
        } else { row(item) }
    }

    private func save(_ item: OnScreenItem) {
        let text = clean(words)
        guard !text.isEmpty else { return }
        model.change { kit in if let i = kit.items.firstIndex(where: { $0.id == item.id }) { kit.items[i].text = String(text.prefix(200)) } }
        editing = nil
    }

    private func set(_ item: OnScreenItem, _ body: (inout OnScreenItem) -> Void) {
        model.change { kit in if let i = kit.items.firstIndex(where: { $0.id == item.id }) { body(&kit.items[i]) } }
    }

    private func row(_ item: OnScreenItem) -> some View {
        let on = model.up.contains(item.id), sound = item.kind == .sound, act = sound ? on ? "Stop" : "Play" : on ? "Hide" : "Show"
        return HStack(spacing: 8) {
            if let image = model.picture(item) { Image(nsImage: image).resizable().scaledToFit().frame(width: 34, height: 24) }
            Text(item.label).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Button(act) { model.toggle(item.id) }.buttonStyle(.pill(on: on)).accessibilityLabel("\(act) \(item.label)")
            PillMenu(arrow: false) {
                if item.kind == .banner {
                    Button("Edit") { words = item.text; editing = item.id }
                }
                if sound {
                    Picker("Volume", selection: Binding(get: { item.volume ?? 1 }, set: { v in set(item) { $0.volume = v } })) {
                        ForEach([1.0, 0.7, 0.4, 0.2, 0.1], id: \.self) { Text("\(Int(($0 * 100).rounded()))%").tag($0) }
                    }
                    .pickerStyle(.menu)
                    Toggle("Repeat", isOn: Binding(get: { item.repeats == true }, set: { r in set(item) { $0.repeats = r } }))
                } else {
                    hides(item)
                }
                Divider()
                Button("Remove", role: .destructive) { model.remove(item.id) }
            } face: { Image(systemName: "ellipsis") }.fixedSize().accessibilityLabel("More for \(item.label)")
        }
    }

    private func hides(_ item: OnScreenItem) -> some View {
        Picker("Hides By Itself", selection: Binding(get: { item.seconds ?? 0 }, set: { s in set(item) { $0.seconds = s > 0 ? s : nil } })) {
            Text("Never").tag(0.0)
            ForEach([5.0, 10, 20, 60], id: \.self) { Text("After \(Int($0)) seconds").tag($0) }
        }
        .pickerStyle(.menu)
    }

    private var watermark: some View {
        let all = model.items(.logo), on = model.showing.first { $0.kind == .logo }
        return PictureStrip(name: "Watermark", items: all.reversed(), on: on?.id, picture: model.thumb, open: open) { id in
            if let id = id ?? on?.id { model.toggle(id) }
        } add: { urls in
            // The last one added is on.
            if let id = urls.compactMap({ model.add(.logo, file: $0) }).last { model.show(id) }
        } menu: { item in
            hides(item)
            Divider()
            Button("Remove", role: .destructive) { model.remove(item.id) }
        } more: {
            if !all.isEmpty { SpotPicker(spot: Binding(get: { model.kit.spot }, set: { s in model.change { $0.spot = s } })) }
        }
    }

    private var background: some View {
        PictureStrip(name: "Background", items: model.kit.backgrounds.reversed(), on: model.background?.id, fills: true, picture: model.thumb, open: open) { id in
            model.useBackground(id == model.background?.id ? nil : id)
        } add: { urls in
            if let id = urls.compactMap({ model.addBackground($0) }).last { model.useBackground(id) }
        } menu: { item in
            Button("Remove", role: .destructive) { model.removeBackground(item.id) }
        } more: { BackgroundNote(scene: scene) }
    }

    @ViewBuilder private func slot(_ kind: OnScreenItem.Kind, _ add: String) -> some View {
        if let item = model.items(kind).first { row(item) } else { Button(add) { choose(kind) }.buttonStyle(.pill) }
    }

    private var look: some View {
        HStack(spacing: 10) {
            Picker("Style", selection: Binding(get: { model.kit.style }, set: { s in model.change { $0.style = s } })) {
                // The styles that show a whole line at once.
                ForEach([CaptionStyle.clean, .big, .glowSerif], id: \.self) { Text($0.rawValue).tag($0.rawValue) }
            }
            .fixedSize()
            well("Words", CaptionStyle(model.kit.style).color(model.kit.textColor)) { c in model.change { $0.textColor = c } }
            well("*Stars*", CaptionStyle(model.kit.style).accentColor(model.kit.accentColor)) { c in model.change { $0.accentColor = c } }
        }
        .howTo("Banners", "Put a word in *stars* to give it the second color.")
    }

    private func well(_ name: String, _ color: CGColor, _ set: @escaping (String) -> Void) -> some View {
        ColorPicker(name, selection: Binding(get: { color }, set: { new in if let hex = CaptionColors.hex(new) { set(hex) } }), supportsOpacity: false).labelsHidden().help(name).accessibilityLabel(name == "Words" ? "Color of the words" : "Color of words in stars")
    }

    private func choose(_ kind: OnScreenItem.Kind) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = kind == .sound ? [.mp3, .mpeg4Audio, .wav, .aiff] : [.png, .jpeg, .heic, .gif]
        panel.allowsMultipleSelection = kind == .picture || kind == .sound
        panel.prompt = "Add"
        if panel.runModal() == .OK { for url in panel.urls { model.add(kind, file: url) } }
    }
}
