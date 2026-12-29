import SwiftUI

/// The hidden apps, in Settings, General.
struct HiddenAppsSettings: View {
    @ObservedObject var hidden = HiddenFromScreen.shared
    let howTo: () -> Void

    var body: some View {
        LabeledContent("Hidden from your screen") {
            VStack(alignment: .leading, spacing: 8) {
                Flow(spacing: 6, line: 6) {
                    ForEach(hidden.hiddenApps) { app in
                        Button { hidden.show(app: app) } label: {
                            HStack(spacing: 6) {
                                Text(app.name)
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).opacity(0.8)
                            }
                        }
                        .buttonStyle(.pill).controlSize(.small).help("Show \(app.name) again").accessibilityLabel("Show \(app.name) again")
                    }
                    if hidden.hiddenApps.isEmpty { Text("No apps").font(.callout).foregroundStyle(.quiet) }
                }
                HStack(spacing: 8) {
                    Button("Add App...") { hidden.add() }.help("Picks an app to keep off your shared screen.")
                    Button("How to...", action: howTo).help("How hiding works, and its limits.")
                    let away = hidden.awayApps
                    if !away.isEmpty {
                        Menu("\(away.count) not on this Mac") {
                            ForEach(away) { app in Button("Take \(app.name) Off the List") { hidden.show(app: app) } }
                        }
                        .fixedSize().help("Password managers that are hidden as soon as you install them.")
                    }
                }
                Text("These apps are never in a shared or recorded screen. Hide a single window from the screen's own menu.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 380, alignment: .leading)
        }
    }
}

/// From the How to card.
struct HideSettingsButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Open Hidden Apps Settings") {
            SettingsTab.general.pick()
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .focusable(false)
    }
}
