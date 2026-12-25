import AppKit
import Document
import Render
import SwiftUI
import UniformTypeIdentifiers

/// Sound, in the right panel: pick how the voice sounds and that is all. The rest is under Advanced.
struct SoundPanel: View {
    @ObservedObject var edit: EditorModel
    @AppStorage("soundAdvanced") private var advanced = false
    /// What went wrong, or what was done, in plain words. Gone at the next change to the sound.
    @State private var note = SoundNote()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let gone = edit.deletedPreset {
                    HStack(spacing: 6) {
                        Text("Deleted \(gone).").font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1)
                        Button("Undo") {
                            do { try edit.undoDelete(); note = SoundNote() } catch { note = SoundNote(error) }
                        }
                        .buttonStyle(.kitLink).font(.system(size: 12)).focusable(false)
                    }
                }
                if !edit.canSound {
                    Text(edit.timeline.voiceOn ? "This take has no voice to change." : "Voice is off. Turn it on to change its sound.")
                        .font(.callout).foregroundStyle(.quiet)
                } else {
                    ClearVoiceRow(edit: edit)
                    SoundGrid(edit: edit, note: $note)
                    if edit.timeline.sound != nil {
                        SoundSlider(edit: edit, title: "Strength", undo: "Sound Strength", path: \.strength, range: 0...1) { "\(Int(($0 * 100).rounded()))" }
                            .help("How much of the sound to use. Double-click to put it back to full.")
                    }
                    if !note.text.isEmpty {
                        Text(note.text).font(.system(size: 12)).foregroundStyle(note.wrong ? Kit.amber : Kit.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    if edit.timeline.sound != nil {
                        Text("Hold \\ to hear the voice without the sound.").font(.system(size: 11)).foregroundStyle(.quiet)
                    }
                    DisclosureGroup(isExpanded: $advanced) {
                        AdvancedSound(edit: edit, note: $note).padding(.top, 6)
                    } label: {
                        HStack(spacing: 6) {
                            Text("Advanced")
                            Spacer(minLength: 0)
                            if edit.soundUpdating { UpdatingMark() }
                        }
                    }
                }
            }
            .padding(.trailing, 4)
        }
        .onAppear(perform: ready)
        .onChange(of: edit.canSound) { ready() }
        .onChange(of: edit.timeline.sound) { note = SoundNote() }
        .onDisappear {
            edit.forgetDelete()
            edit.peekSound(false, key: nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in edit.peekSound(false, key: nil) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in edit.peekSound(false, key: nil) }
    }

    /// Measures the voice for the curves, and makes Clean's voice ahead so a peek plays at once.
    private func ready() {
        guard edit.canSound else { return }
        edit.prepareClean()
        edit.warmSound()
        Task { await edit.measureTone() }
    }
}

/// Clear voice for this take, above the sounds: they start from the voice it leaves.
private struct ClearVoiceRow: View {
    @ObservedObject var edit: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Toggle("Clear voice", isOn: Binding(get: { edit.timeline.asksClear && edit.canClear }, set: { edit.setClear($0) }))
                    .toggleStyle(.switch).controlSize(.small).disabled(!edit.canClear).howTo("Clear voice")
                Spacer(minLength: 0)
                if edit.clearUpdating { UpdatingMark() }
                SoundSettingsButton.gear
            }
            if !VoiceClear.isHere {
                Text(edit.clearMissing ? "This take asks for Clear voice, which isn't added. Until it is, it plays with plain Remove noise."
                    : edit.canClear ? "Clear voice isn't added. This take still has it, from before." : "An add-on that takes the noise out from under your words.")
                    .font(.system(size: 11)).foregroundStyle(edit.clearMissing ? Kit.amber : Kit.quiet).fixedSize(horizontal: false, vertical: true)
                AddOnOffer(id: .clearVoice)
            }
        }
    }
}

/// The whole voice is being made with the sound. What plays meanwhile is close to it, and exact for the next 10 seconds.
private struct UpdatingMark: View {
    var body: some View {
        HStack(spacing: 4) {
            ProgressView().controlSize(.mini)
            Text("Updating").font(.system(size: 11)).foregroundStyle(.quiet)
        }
        .help("The voice is being made with the new sound. You hear it already; exports wait until it is done.")
        .accessibilityElement(children: .combine)
    }
}

/// A line under the tiles: an error in yellow, or what was just done in plain gray.
private struct SoundNote {
    var text = ""
    var wrong = false

    init() {}
    init(_ error: Error) { text = error.localizedDescription; wrong = true }
    init(done: String) { text = done }
}

/// None, the built-in sounds, the person's own, and one from a recording, two to a row.
private struct SoundGrid: View {
    @ObservedObject var edit: EditorModel
    @Binding var note: SoundNote
    @State private var renaming: String?
    @State private var newName = ""
    @State private var deleting: String?
    private static let flat = [Double](repeating: 0, count: Sound.bands.count)

    var body: some View {
        let chosen = edit.timeline.sound, linked = edit.linkedPreset?.name, newTakes = SoundDefaults.name
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8, alignment: .top), GridItem(.flexible(), spacing: 8, alignment: .top)], spacing: 10) {
            SoundTile(title: "None", curve: Self.flat, selected: chosen == nil, working: false) { pick(nil) }
                .help("Click a sound to use it on your voice. None takes it off.")
            ForEach(edit.presets, id: \.name) { preset in
                let on = linked == preset.name
                let tile = SoundTile(title: preset.name, curve: preset.curve, selected: on, working: on && edit.soundUpdating, mine: preset.mine, forNewTakes: newTakes == preset.name) { pick(preset.sound, named: preset.name) }
                // Only the person's own have a menu: the built-in ones can't be renamed or deleted.
                if preset.mine {
                    tile.contextMenu {
                        Button("Rename...") { newName = preset.name; renaming = preset.name }
                        Button("Delete...") { deleting = preset.name }
                    }
                } else {
                    tile
                }
            }
            RecordingTile(edit: edit, note: $note)
        }
        .alert("Rename the preset", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { rename() }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .alert(deleting.map { "Delete the preset \($0)? Takes that use it keep their sound." } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
    }

    private func pick(_ sound: Sound?, named name: String? = nil) {
        var sound = sound
        if let name { sound?.name = name }
        edit.choose(sound: sound)
        note = SoundNote()
        edit.prepareClean()
    }

    private func rename() {
        guard let name = renaming else { return }
        renaming = nil
        do { try edit.renamePreset(name, to: newName); note = SoundNote() } catch { note = SoundNote(error) }
    }

    private func delete() {
        guard let name = deleting else { return }
        deleting = nil
        do { try edit.deletePreset(name); note = SoundNote() } catch { note = SoundNote(error) }
    }
}

private struct SoundTile: View {
    let title: String
    let curve: [Double]
    let selected: Bool
    let working: Bool
    var mine = false
    /// This is the sound new takes start with.
    var forNewTakes = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                SoundCurve(gains: curve)
                    .frame(height: 30)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                HStack(spacing: 4) {
                    Text(title).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(2).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if working {
                        ProgressView().controlSize(.mini)
                    } else if selected {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.accentColor)
                    }
                }
                if working {
                    Text("Updating").font(.system(size: 10)).foregroundStyle(.quiet)
                } else if forNewTakes {
                    Text("New takes").font(.system(size: 10)).foregroundStyle(.quiet)
                }
            }
            .padding(4)
            .background(selected ? Kit.on : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.white.opacity(0.85) : .white.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .help(mine ? "Your own sound. Right-click to rename or delete it." : "")
        .accessibilityLabel("Sound \(title)").accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// What a sound does to the voice: low notes at the left, high at the right, raised above the middle line and lowered below it.
private struct SoundCurve: View {
    let gains: [Double]
    /// The most the curve shows each way, in dB.
    private let reach = 12.0

    var body: some View {
        Canvas { context, size in
            let mid = size.height / 2
            var line = Path()
            line.move(to: CGPoint(x: 0, y: mid))
            line.addLine(to: CGPoint(x: size.width, y: mid))
            context.stroke(line, with: .color(.white.opacity(0.15)), lineWidth: 1)
            guard gains.count > 1 else { return }
            let step = size.width / Double(gains.count - 1)
            var curve = Path()
            for (i, g) in gains.enumerated() {
                let y = mid - min(max(g.isFinite ? g : 0, -reach), reach) / reach * (mid - 2)
                let p = CGPoint(x: Double(i) * step, y: y)
                if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
            }
            context.stroke(curve, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// Drop a recording of a voice you like here, or click to choose one.
private struct RecordingTile: View {
    @ObservedObject var edit: EditorModel
    @Binding var note: SoundNote
    @State private var over = false
    @State private var busy = false

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 4) {
                if busy { ProgressView().controlSize(.small) } else { Image(systemName: "plus").font(.system(size: 18, weight: .semibold)) }
                Text("From a recording").font(.system(size: 12)).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 46).padding(4)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(over ? Color.white : .white.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).disabled(busy)
        .onDrop(of: [.fileURL], isTargeted: $over) { providers in load(providers) }
        .help("Drop a recording of a voice you like, or click to choose one. Its sound is kept as a preset. The recording is not kept.")
        .accessibilityLabel("Sound from a recording")
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.message = "Pick a recording of a voice you like, at least 30 seconds of talking."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        add(url)
    }

    private func load(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first, p.canLoadObject(ofClass: URL.self) else { return false }
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in add(url) }
        }
        return true
    }

    private func add(_ url: URL) {
        guard !busy else { return }
        busy = true
        note = SoundNote()
        Task {
            defer { busy = false }
            do {
                try await edit.addPreset(from: url)
                edit.prepareClean()
            } catch {
                note = SoundNote(error)
            }
        }
    }
}

/// One slider. Moving it changes the sound when it is let go, as one undo step. Double-click puts it back.
private struct SoundSlider: View {
    @ObservedObject var edit: EditorModel
    let title: String, undo: String
    let path: WritableKeyPath<Sound, Double>
    let range: ClosedRange<Double>
    let text: (Double) -> String

    var body: some View {
        let value = edit.timeline.sound?[keyPath: path] ?? 0
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
                Text(text(value)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.quiet)
            }
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: { new in edit.dragSound { $0[keyPath: path] = new } }), in: range) { moving in
                if !moving { edit.endSound(undo) }
            }
            .controlSize(.small).accessibilityLabel(title).accessibilityValue(text(value))
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded { edit.putBack(path, title) })
    }
}

/// The nudges, evenness and loudness, and saving. Closed until someone opens it, and it stays as they left it.
private struct AdvancedSound: View {
    @ObservedObject var edit: EditorModel
    @Binding var note: SoundNote
    @State private var naming = false
    @State private var name = ""

    private static func db(_ v: Double) -> String { v.rounded(toPlaces: 1) == 0 ? "0 dB" : String(format: "%+.1f dB", v) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if edit.timeline.sound == nil {
                Text("Pick a sound to change it here.").font(.system(size: 11)).foregroundStyle(.quiet)
            } else {
                Group {
                    slider("Rumble", \.adjust.rumble, "Below 100 Hz.")
                    slider("Body", \.adjust.body, "The chest of the voice, 125 to 250 Hz.")
                    slider("Box", \.adjust.box, "The boxy, hollow part, 315 to 500 Hz. Lower it if the voice sounds like it is in a box.")
                    slider("Clarity", \.adjust.clarity, "630 Hz to 1.6 kHz, where words are clear.")
                    slider("Presence", \.adjust.presence, "2 to 4 kHz. Raise it to bring the voice forward.")
                    slider("Air", \.adjust.air, "5 to 10 kHz, the breath and shine.")
                }
                SoundSlider(edit: edit, title: "Evenness", undo: "Evenness", path: \.evenness, range: 0...1) { "\(Int(($0 * 100).rounded()))" }
                    .help("How evenly loud the voice is held. Double-click to put it back.")
                SoundSlider(edit: edit, title: "Loudness", undo: "Loudness", path: \.loudness, range: -20 ... -10) { String(format: "%.0f LUFS", $0) }
                    .help("How loud the voice ends up. -14 is what most sites play at. Double-click to put it back.")
            }
            Flow(spacing: 6, line: 6) {
                Button("Save as preset...") { naming.toggle() }.disabled(edit.timeline.sound == nil)
                    .help("Keeps this sound as a preset of your own, for every take.")
                Button("Reset") { edit.resetSound() }.disabled(edit.timeline.sound == nil)
                    .help("Back to the sound as it was picked.")
            }
            .controlSize(.small)
            Toggle(edit.useForNewTakes ? "Stop using for new takes" : "Use for new takes", isOn: Binding(get: { edit.useForNewTakes }, set: { edit.useForNewTakes = $0 }))
                .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                .disabled(edit.linkedPreset == nil && !edit.useForNewTakes)
                .help("Every new or imported take starts with this sound. Takes you already have are not changed.")
            if naming {
                HStack {
                    TextField("Name", text: $name).textFieldStyle(.kitBox).onSubmit(save).accessibilityLabel("Preset name")
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .controlSize(.small)
            }
        }
    }

    private func slider(_ title: String, _ path: WritableKeyPath<Sound, Double>, _ tip: String) -> some View {
        SoundSlider(edit: edit, title: title, undo: title, path: path, range: -6...6, text: Self.db).help(tip + " Double-click to put it back.")
    }

    private func save() {
        do {
            let saved = try edit.savePreset(named: name)
            note = SoundNote(done: "Saved as \(saved).")
            naming = false
            name = ""
        } catch {
            note = SoundNote(error)
        }
    }
}

private extension Double {
    func rounded(toPlaces n: Int) -> Double {
        let p = pow(10, Double(n))
        return (self * p).rounded() / p
    }
}
