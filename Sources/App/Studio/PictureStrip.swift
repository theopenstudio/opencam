import Document
import SwiftUI
import UniformTypeIdentifiers

/// A row with the picture that is on. Click it, and all of them are in a strip under it: click one to use it, click it again to take it off.
struct PictureStrip<Options: View, More: View>: View {
    let name: String, items: [OnScreenItem], on: String?
    /// They fill their tile, and None is a tile too: for backgrounds. Otherwise each is there whole.
    var fills = false
    let picture: (OnScreenItem) -> NSImage?
    @State private var open: Bool
    /// nil: None.
    let pick: (String?) -> Void, add: ([URL]) -> Void
    let menu: (OnScreenItem) -> Options, more: () -> More

    init(name: String, items: [OnScreenItem], on: String?, fills: Bool = false, picture: @escaping (OnScreenItem) -> NSImage?, open: Bool = false,
         pick: @escaping (String?) -> Void, add: @escaping ([URL]) -> Void, @ViewBuilder menu: @escaping (OnScreenItem) -> Options, @ViewBuilder more: @escaping () -> More) {
        (self.name, self.items, self.on, self.fills, self.picture, self.pick, self.add, self.menu, self.more) = (name, items, on, fills, picture, pick, add, menu, more)
        _open = State(initialValue: open)
    }

    private static var tile: CGSize { CGSize(width: 62, height: 40) }

    var body: some View {
        let now = items.first { $0.id == on }
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(Kit.move) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    face(now).frame(width: 36, height: 24).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text(name)
                    Text(now?.label ?? "None").foregroundStyle(.quiet).fontWeight(.regular).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .trailing)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.quiet).rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).howTo(name).accessibilityLabel("\(name): \(now?.label ?? "None")").accessibilityValue(open ? "Open" : "Closed")
            if open {
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            if fills { button("None", on == nil) { pick(nil) } }
                            Button(action: choose) { Image(systemName: "plus").font(.system(size: 15, weight: .medium)).frame(width: Self.tile.width, height: Self.tile.height).plate(Kit.Corner.small).contentShape(Rectangle()) }
                                .buttonStyle(.plain).help("Add a picture").accessibilityLabel("Add to \(name)")
                            ForEach(items) { item in
                                button(item.label, on == item.id, item) { pick(item.id) }.contextMenu { menu(item) }.id(item.id)
                            }
                        }
                        // Room for the line around the one that is on.
                        .padding(3)
                    }
                    .scrollIndicators(.never).padding(-3)
                    .onAppear { if let on { scroll.scrollTo(on) } }
                }
                more()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            add(urls)
            return !urls.isEmpty
        }
    }

    private func button(_ label: String, _ chosen: Bool, _ item: OnScreenItem? = nil, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            face(item).frame(width: Self.tile.width, height: Self.tile.height)
                .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Kit.Corner.small + 2, style: .continuous).strokeBorder(chosen ? Color.accentColor : .clear, lineWidth: 2).padding(-3) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label).accessibilityAddTraits(chosen ? .isSelected : [])
    }

    @ViewBuilder private func face(_ item: OnScreenItem?) -> some View {
        if let image = item.flatMap(picture) {
            if fills {
                Color.clear.overlay { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() }
            } else {
                Kit.fill.overlay { Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(4) }
            }
        } else {
            let b = SceneLayout.backdrop
            (fills ? Color(red: b.0, green: b.1, blue: b.2) : Kit.fill).overlay { Image(systemName: item == nil ? "circle.slash" : "questionmark").font(.system(size: 11)).foregroundStyle(.quiet) }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .gif]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { add(panel.urls) }
    }
}

/// A small picture of the frame, with the places a watermark can be.
struct SpotPicker: View {
    @Binding var spot: OnScreenKit.Spot

    var body: some View {
        HStack(spacing: 12) {
            VStack {
                row([.topLeft, .top, .topRight])
                Spacer(minLength: 0)
                row([.bottomLeft, .bottom, .bottomRight])
            }
            .padding(5).frame(width: 128, height: 72)
            .overlay { RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).strokeBorder(Kit.line, lineWidth: 1) }
            .plate(Kit.Corner.small)
            Text(spot.name).font(.kit(.small)).foregroundStyle(.quiet)
        }
    }

    private func row(_ all: [OnScreenKit.Spot]) -> some View {
        HStack(spacing: 0) {
            ForEach(all, id: \.self) { one in
                if one != all[0] { Spacer(minLength: 0) }
                Button { spot = one } label: {
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(one == spot ? Color.white : Kit.on).frame(width: 28, height: 16)
                        .padding(3).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(one.name).accessibilityLabel(one.name).accessibilityAddTraits(one == spot ? .isSelected : [])
            }
        }
    }
}

/// Says so when the layout leaves nothing of a background to see.
struct BackgroundNote: View {
    @ObservedObject var scene: SceneModel

    var body: some View {
        if scene.ground != nil, !scene.showsBehind {
            Text("One picture fills the frame now, so there is nothing behind it.").font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}
