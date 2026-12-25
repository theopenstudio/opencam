import AppKit
import Assist
import SwiftUI
import Transcription

enum SettingsTab: String {
    case general, cameras, sound, storage, look, ai, notes, content, calls, addOns

    static let key = "settingsTab"
    func pick() { UserDefaults.standard.set(rawValue, forKey: Self.key) }
}

/// Opens Settings at AI, on the page for what it sits next to. Every place that uses AI has one.
struct AISettingsButton<Label: View>: View {
    @Environment(\.openSettings) private var open
    /// nil: the page last shown.
    var page: AIPage? = nil
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            SettingsTab.ai.pick()
            page?.pick()
            NSApp.activate(ignoringOtherApps: true)
            open()
        } label: { label() }
    }
}

extension AISettingsButton where Label == Image {
    /// Only a gear, opening this page.
    static func gear(_ page: AIPage) -> some View {
        AISettingsButton(page: page) { Image(systemName: "gearshape") }
            .howTo("AI settings", "Opens the AI settings.").accessibilityLabel("AI settings")
    }
}
