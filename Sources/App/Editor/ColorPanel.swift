import AppKit
import Document
import Render
import SwiftUI
import UniformTypeIdentifiers

/// Color, in the right panel: pick a palette and that is all. The rest is under Advanced.
struct ColorPanel: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var color: ColorState
    @AppStorage("colorAdvanced") private var advanced = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ColorWatcher(edit: edit, head: edit.head, color: color)
                if let room = edit.room {
                    Label("Expansion: \(room.room.name)", systemImage: "square.dashed.inset.filled").font(.system(size: 12)).foregroundStyle(.quiet)
                        .howTo("Frame expansion", "The color is on the expansion too, so you and it match.")
                }
                if !edit.canColor {
                    Text("There is no picture to change the color of.").font(.callout).foregroundStyle(.quiet)
                } else {
                    let target = edit.colorTarget, shown = color.live ?? edit.grade(target)
                    forWhom(target)
                    if edit.hasSecondCamera, case .take = target {
                        Picker("", selection: $color.camera) {
                            Text(edit.take.ofScreen ? "Screen" : "Camera 1").tag(1)
                            Text(edit.take.ofScreen ? "Me" : "Camera 2").tag(2)
                        }
                        .pickerStyle(.segmented).labelsHidden().accessibilityLabel("Which camera").howTo("Color for a camera")
                    }
                    PaletteGrid(edit: edit, color: color, thumbs: color.thumbs, current: edit.chosen(shown))
                    if shown.look != nil || shown.lut != nil {
                        ColorSlider(edit: edit, color: color, title: "Strength", undo: "Palette Strength", path: \.intensity, range: 0...100, rest: 100)
                            .howTo("Strength")
                    }
                    Flow(spacing: 6, line: 6) {
                        Button { Task { await edit.autoColor() } } label: { Label("Fix light and color", systemImage: "wand.and.stars") }
                            .disabled(color.busy).howTo("Fix light and color")
                        if edit.hasAngles {
                            Button { Task { await edit.matchSecondCamera() } } label: { Text("Match camera 2 to camera 1") }
                                .disabled(color.busy).howTo("Match camera 2")
                        }
                    }
                    if color.busy { ProgressView().controlSize(.small) }
                    if !color.note.isEmpty { Text(color.note).font(.system(size: 12)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true) }
                    Text("Hold \\ to see the picture without color.").font(.system(size: 11)).foregroundStyle(.quiet).howTo("See it without color")
                    DisclosureGroup("Advanced", isExpanded: $advanced) { AdvancedColor(edit: edit, color: color, target: target, shown: shown).padding(.top, 6) }
                        .howTo("Advanced color")
                }
            }
            .padding(.trailing, 4)
        }
    }

    private func forWhom(_ target: ColorTarget) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(text(target), systemImage: "camera.filters").font(.system(size: 13, weight: .semibold)).accessibilityLabel("Color for: \(text(target))")
            if case .part = target, edit.hasOwnColor {
                HStack {
                    Text("Own color").font(.system(size: 12)).padding(.horizontal, 6).padding(.vertical, 1).background(.orange.opacity(0.3), in: Capsule())
                    Button("Use the take's color") { edit.useTakeColor() }.controlSize(.small).howTo("Own color")
                }
            } else if case .take = target, !edit.colorRuns.isEmpty {
                Text("A part is selected. Advanced has This part.").font(.system(size: 11)).foregroundStyle(.quiet)
            }
        }
    }

    private func text(_ target: ColorTarget) -> String {
        switch target {
        case .part: return "This part"
        case let .take(c): return edit.hasSecondCamera ? edit.take.ofScreen ? c == 1 ? "Screen" : "Me" : "Camera \(c)" : "The whole take"
        }
    }
}

/// Follows the playhead and the camera at it, and asks for fresh pictures once it rests. Draws nothing.
private struct ColorWatcher: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var head: Playhead
    @ObservedObject var color: ColorState

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear { color.luts = color.source.names(); follow(); edit.refreshThumbs(wait: 0) }
            .onChange(of: head.recorded) { follow(); edit.refreshThumbs() }
            .onChange(of: edit.playing) { edit.refreshThumbs() }
            .onChange(of: edit.selection) { edit.refreshThumbs(wait: 0) }
            .onChange(of: color.camera) { edit.refreshThumbs(wait: 0) }
            .onChange(of: color.scope) { edit.refreshThumbs(wait: 0) }
            .onChange(of: color.luts) { edit.refreshThumbs(wait: 0) }
            .onChange(of: edit.canColor) { edit.refreshThumbs(wait: 0) }
    }

    private func follow() {
        guard edit.hasSecondCamera else { return }
        let c = edit.cameraAtHead
        if c != color.camera { color.camera = c }
    }
}

/// None, the palettes, the person's own, and one from a photo, two to a row.
private struct PaletteGrid: View {
    let edit: EditorModel
    @ObservedObject var color: ColorState
    @ObservedObject var thumbs: ColorThumbs
    let current: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8, alignment: .top), GridItem(.flexible(), spacing: 8, alignment: .top)], spacing: 10) {
            PaletteTile(title: "None", image: thumbs.images["none"], swatches: nil, selected: current == "none") { edit.choose(look: nil) }
                .howTo("Palettes", "Pick a palette to change how the picture looks. None takes it off.")
            ForEach(Grade.Look.allCases, id: \.self) { look in
                PaletteTile(title: look.name, image: thumbs.images[look.rawValue], swatches: look.swatches, selected: current == look.rawValue) { edit.choose(look: look) }
                    .howTo("Palettes")
            }
            ForEach(color.luts, id: \.self) { name in
                PaletteTile(title: name, image: thumbs.images["lut:\(name)"], swatches: color.source.palette(name), selected: current == "lut:\(name)", photo: color.photos[name]) { edit.choose(lut: name) }
                    .howTo("Your palettes")
            }
            PhotoTile(edit: edit, busy: color.busy)
        }
    }
}

private struct PaletteTile: View {
    let title: String
    let image: CGImage?
    let swatches: [[Double]]?
    let selected: Bool
    var photo: CGImage?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Color.black.opacity(0.35).aspectRatio(2, contentMode: .fit)
                    .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
                    .overlay(alignment: .bottomTrailing) {
                        if let photo { Image(decorative: photo, scale: 1).resizable().scaledToFill().frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 3)).overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.8))).padding(3) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                HStack(spacing: 0) {
                    if let swatches, swatches.count > 0 {
                        ForEach(Array(swatches.enumerated()), id: \.offset) { _, c in Rectangle().fill(c.count >= 3 ? Color(.sRGB, red: c[0], green: c[1], blue: c[2]) : .clear) }
                    } else {
                        Rectangle().fill(.white.opacity(0.08))
                    }
                }
                .frame(height: 8).clipShape(RoundedRectangle(cornerRadius: 2))
                Text(title).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(4)
            .background(selected ? Kit.on : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.white.opacity(0.85) : .white.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel("Palette \(title)").accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Drop a photo here, paste one, or click to choose one.
private struct PhotoTile: View {
    let edit: EditorModel
    let busy: Bool
    @State private var over = false

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 4) {
                Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                Text("From a photo").font(.system(size: 12))
            }
            .frame(maxWidth: .infinity).aspectRatio(2, contentMode: .fit).padding(.bottom, 14)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(over ? Color.white : .white.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable().focusEffectDisabled().disabled(busy)
        .onDrop(of: [.fileURL, .image], isTargeted: $over) { providers in load(providers) }
        .onPasteCommand(of: [.fileURL, .image]) { _ = load($0) }
        .contextMenu { Button("Paste a Photo") { if let photo = Self.pasted() { Task { await edit.matchPhoto(photo) } } } }
        .accessibilityLabel("Palette from a photo").howTo("Palette from a photo")
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Pick a photo whose colors you like."
        guard panel.runModal() == .OK, let url = panel.url, let photo = EditorModel.photo(at: url) else { return }
        Task { await edit.matchPhoto(photo) }
    }

    private func load(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first else { return false }
        if p.canLoadObject(ofClass: URL.self) {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let photo = EditorModel.photo(at: url) else { return }
                Task { @MainActor in await edit.matchPhoto(photo) }
            }
            return true
        }
        if p.canLoadObject(ofClass: NSImage.self) {
            _ = p.loadObject(ofClass: NSImage.self) { image, _ in
                guard let photo = (image as? NSImage)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                Task { @MainActor in await edit.matchPhoto(photo) }
            }
            return true
        }
        return false
    }

    private static func pasted() -> CGImage? {
        let board = NSPasteboard.general
        if let url = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first, let photo = EditorModel.photo(at: url) { return photo }
        return (board.readObjects(forClasses: [NSImage.self]) as? [NSImage])?.first?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}

/// One slider, -100 to 100. Moving it changes the picture at once, and letting go is one undo step.
private struct ColorSlider: View {
    let edit: EditorModel
    @ObservedObject var color: ColorState
    let title: String, undo: String
    let path: WritableKeyPath<Grade, Double>
    var range: ClosedRange<Double> = -100...100
    var rest = 0.0

    var body: some View {
        let value = (color.live ?? edit.grade(edit.colorTarget))[keyPath: path] * 100
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
                Text("\(Int(value.rounded()))").font(.system(size: 12)).monospacedDigit().foregroundStyle(.quiet)
            }
            Slider(value: Binding(get: { value }, set: { new in edit.dragColor { $0[keyPath: path] = new / 100 } }), in: range) { moving in
                if !moving { edit.endColor(undo) }
            }
            .controlSize(.small).accessibilityLabel(title).accessibilityValue("\(Int(value.rounded()))")
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded { edit.setColor("Reset \(title)") { $0[keyPath: path] = rest / 100 } })
        .help("Double-click to put \(title) back.")
    }
}

/// Everything else. Closed until someone opens it, and it stays as they left it.
private struct AdvancedColor: View {
    let edit: EditorModel
    @ObservedObject var color: ColorState
    let target: ColorTarget
    let shown: Grade
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if edit.colorRuns.isEmpty {
                Text("Select a part of the timeline to color only that part.").font(.system(size: 11)).foregroundStyle(.quiet)
            } else {
                Picker("", selection: $color.scope) {
                    Text("Whole take").tag(ColorState.Scope.take)
                    Text("This part").tag(ColorState.Scope.part)
                }
                .pickerStyle(.segmented).labelsHidden().accessibilityLabel("What the color is for").howTo("Whole take or this part")
            }
            Group {
                ColorSlider(edit: edit, color: color, title: "Exposure", undo: "Exposure", path: \.exposure)
                ColorSlider(edit: edit, color: color, title: "Contrast", undo: "Contrast", path: \.contrast)
                ColorSlider(edit: edit, color: color, title: "Highlights", undo: "Highlights", path: \.highlights)
                ColorSlider(edit: edit, color: color, title: "Shadows", undo: "Shadows", path: \.shadows)
                ColorSlider(edit: edit, color: color, title: "Warmth", undo: "Warmth", path: \.warmth)
                ColorSlider(edit: edit, color: color, title: "Tint", undo: "Tint", path: \.tint)
                ColorSlider(edit: edit, color: color, title: "Saturation", undo: "Saturation", path: \.saturation)
            }
            .howTo("Color sliders")
            Flow(spacing: 6, line: 6) {
                Button("Import LUT...") { importLUT() }.howTo("Import LUT")
                Button("Export as LUT...") { exportLUT() }.howTo("Export LUT")
                Button("Save as palette...") { naming.toggle() }.howTo("Save palette")
            }
            .controlSize(.small)
            if naming {
                HStack {
                    TextField("Name", text: $name).textFieldStyle(.kitBox).onSubmit(save).accessibilityLabel("Palette name")
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .controlSize(.small)
            }
            Button("Reset color") { edit.resetColor() }.disabled(shown.isNone && !edit.hasOwnColor).howTo("Reset color")
        }
    }

    private func save() {
        edit.savePalette(named: name)
        naming = false
        name = ""
    }

    private func importLUT() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .data]
        panel.message = "Pick a .cube file."
        if panel.runModal() == .OK, let url = panel.url { edit.importLUT(url) }
    }

    private func exportLUT() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .data]
        panel.nameFieldStringValue = "Color.cube"
        if panel.runModal() == .OK, let url = panel.url { edit.exportLUT(to: url) }
    }
}
