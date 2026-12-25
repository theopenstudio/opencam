import AppKit
import Capture
import Document
import Render
import SwiftUI

/// How the voice of every new take starts. A take's own sound is in the Sound tab.
struct SoundSettings: View {
    @ObservedObject private var addOns = AddOnStore.shared
    @State private var clear = SoundDefaults.clear
    @State private var name = SoundDefaults.name
    @State private var names: [String] = Self.names()
    @State private var making = false
    @State private var note = ""
    @State private var wrong = false

    private static func names() -> [String] { Sound.builtIn.compactMap(\.name) + Sounds.names }

    var body: some View {
        Form {
            Toggle("Clear voice on new takes", isOn: Binding(get: { clear }, set: { SoundDefaults.clear = $0; clear = SoundDefaults.clear }))
                .disabled(!VoiceClear.isHere).howTo("Clear voice on new takes")
            quiet("Takes the noise out from under your words, not only between them. The recording itself never changes, and nothing leaves this Mac.")
            if !VoiceClear.isHere { AddOnOffer(id: .clearVoice) }
            Picker("New takes sound like", selection: Binding(get: { name }, set: { SoundDefaults.name = $0; name = SoundDefaults.name })) {
                Text("As recorded").tag(String?.none)
                ForEach(names, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .howTo("Use for new takes").padding(.top, 12)
            quiet("Every new take and import gets its own copy. Takes you already have don't change.")
            LabeledContent("Your own sound") {
                HStack(spacing: 8) {
                    if making { ProgressView().controlSize(.small) }
                    Button("Make a sound from my takes") { make() }.disabled(making).howTo("Make a sound from my takes")
                }
            }
            .padding(.top, 12)
            quiet("Uses up to three of your newest takes with the mic you chose. They are only read.")
            if !note.isEmpty { Text(note).font(.callout).foregroundStyle(wrong ? Kit.amber : Kit.quiet).fixedSize(horizontal: false, vertical: true) }
            LabeledContent("Add-ons") {
                Button("Open Add-ons") { SettingsTab.addOns.pick() }.howTo("Add-ons", "Add or remove Clear voice.")
            }
            .padding(.top, 12)
            LabeledContent("How to") {
                Button("How sound works") { AppModel.shared.openHowTo("Clear voice") }.help("Opens the How to card in the main window.")
            }
            .padding(.top, 12)
        }
        .padding(24).frame(width: 640)
        .onAppear(perform: read)
        .onReceive(NotificationCenter.default.publisher(for: AddOnStore.changed)) { _ in read() }
        // Changed in the Sound tab meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in read() }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }

    private func read() {
        (clear, name, names) = (SoundDefaults.clear, SoundDefaults.name, Self.names())
    }

    private func make() {
        making = true
        note = ""
        let root = AppModel.shared.library.root, mic = CaptureEngine.chosenMicName
        Task {
            do {
                let made = try await TakeSound.make(mic: mic, in: root)
                note = "Saved \(made). Pick it above, or in the Sound tab."
                wrong = false
            } catch {
                note = error.localizedDescription
                wrong = true
            }
            making = false
            read()
        }
    }
}

/// Opens Settings at Sound.
struct SoundSettingsButton<Label: View>: View {
    @Environment(\.openSettings) private var openSettings
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            SettingsTab.sound.pick()
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        } label: { label() }
    }
}

extension SoundSettingsButton where Label == Image {
    static var gear: some View {
        SoundSettingsButton { Image(systemName: "gearshape") }
            .buttonStyle(.plain).focusable(false).foregroundStyle(.quiet)
            .howTo("Clear voice on new takes", "Settings for the sound of new takes.").accessibilityLabel("Sound settings")
    }
}

/// A sound made from takes the person has: how their voice sounds in the mic they chose.
enum TakeSound {
    static let most = 3

    /// Reads up to three of the newest takes recorded with `mic` that have 30 seconds of talking, and saves the middle of their tones
    /// under the mic's name. Returns the name. The takes are only read, and nothing is picked.
    static func make(mic: String?, in root: URL) async throws -> String {
        guard let mic else { throw RecorderError("Choose a mic in Record first.") }
        let takes = await TakeLibrary.scan(root).0
        return try await Task.detached(priority: .userInitiated) {
            var found: [Sound] = []
            for take in takes where found.count < most {
                guard let wav = take.wav, Take.load(for: take.movie)?.audio.device == mic, let sound = try? Sounds.fromRecording(wav) else { continue }
                found.append(sound)
            }
            guard let sound = average(found) else { throw RecorderError("No take recorded with \(mic) has 30 seconds of clear talking yet.") }
            return try Sounds.save(sound, named: mic)
        }.value
    }

    static func average(_ sounds: [Sound]) -> Sound? {
        guard let first = sounds.first else { return nil }
        var sound = first
        sound.name = nil
        // To a tenth of a dB, so the same takes give the same sound again.
        func mean(_ x: [Double]) -> Double { x.reduce(0, +) / Double(x.count) }
        sound.target = first.target.indices.map { i in (mean(sounds.map { $0.target[i] }) * 10).rounded() / 10 }
        sound.evenness = (mean(sounds.map(\.evenness)) * 100).rounded() / 100
        return sound
    }
}
