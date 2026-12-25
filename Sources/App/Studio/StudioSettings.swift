import Capture
import Render
import SwiftUI

/// The settings you want at hand in the Studio. Each is the same value as in the camera's settings or in Settings, never a copy.
struct StudioSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var addOns = AddOnStore.shared
    @AppStorage(SoundDefaults.clearKey) private var clear = false
    @AppStorage(StudioSettings.fullKey) private var full = false
    @Environment(\.openSettings) private var openSettings

    /// Which part to show, set by what opened it.
    static let atKey = "studioSettingsAt", sound = "sound"
    @AppStorage(StudioSettings.atKey) private var at: String?
    static let fullKey = "studioFullWhenRecording"
    static var fullWhenRecording: Bool { UserDefaults.standard.bool(forKey: fullKey) }

    private var held: Bool { model.state != .idle }

    var body: some View {
        ScrollViewReader { to in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if held { Text("Stop recording to change these.").font(.kit(.small)).foregroundStyle(Kit.amber) }
                Group {
                    section("Picture") {
                        if model.ownCard { quiet("Your camera records to its own card, at the size set on the camera.") }
                        else if model.cameraID == nil { quiet("Pick a camera above the picture first.") }
                        else { PictureFormat(model: model) }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Video codec")
                            Picker("Video codec", selection: $model.codec) { ForEach(VideoCodecChoice.allCases) { Text($0.label).tag($0) } }.labelsHidden()
                        }
                        .howTo("Video codec")
                    }
                    section("Sound") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Mic")
                            PillMenu { MicrophonePicker(model: model) } face: { Text(model.micName ?? "No mic") }
                        }
                        .howTo("Camera, mic and format", "Which mic records you.")
                        Toggle("Clear voice on new takes", isOn: Binding(get: { clear && VoiceClear.isHere }, set: { clear = $0 }))
                            .disabled(!VoiceClear.isHere).howTo("Clear voice on new takes")
                        quiet("Takes out the noise under your words. The recording itself stays as it is.")
                        if !VoiceClear.isHere { AddOnOffer(id: .clearVoice) }
                    }
                    .id(Self.sound)
                }
                .disabled(held)
                section("Recording") {
                    Toggle("Go full screen when recording starts", isOn: $full).howTo("The Studio in full screen", "Press F or Esc to leave full screen at any time.")
                }
                Button("All settings...") {
                    SettingsTab.general.pick()
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                .buttonStyle(.pill).focusable(false).howTo("Studio settings")
            }
            .font(.kit(.row))
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
        .task(id: at) {
            guard let at else { return }
            to.scrollTo(at, anchor: .top)
            self.at = nil
        }
        }
    }

    private func quiet(_ text: String) -> some View { Text(text).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }

    private func section<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KitLabel(name)
            content()
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).plate(Kit.Corner.card)
    }
}
