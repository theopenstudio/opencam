import Assist
import Interop
import SwiftUI

/// The person's own AI gateway, at the end of Connections. One switch, off at first. The rest shows when it is on.
struct GatewaySettings: View {
    @ObservedObject var connections: AIConnections
    @AppStorage(Gateway.onKey) private var on = false
    @AppStorage(Gateway.addressKey) private var address = ""
    @Environment(\.stubbed) private var stubbed
    @State private var typed = ""
    @State private var footage = FootageSays.nothing
    @State private var telling: Task<Void, Never>?

    var body: some View {
        Toggle("Use my own AI gateway", isOn: $on)
            .onChange(of: on) { changed() }
            .howTo("Use your own AI gateway")
        if on {
            LabeledContent("Address") {
                TextField("", text: $typed, prompt: Text("http://localhost:4000")).labelsHidden().frame(width: 260).onSubmit(keep)
                    .accessibilityLabel("Address of your AI gateway").help("Where your gateway is. https, or http on this Mac.")
                if typed != address { Button("Save", action: keep).disabled(Gateway.address(typed) == nil) }
            }
            .onAppear { typed = address }
            if !typed.isEmpty, Gateway.address(typed) == nil { warn("Use an https address, or http on this Mac.") }
            KeyRow(title: "Gateway key", tip: "Paste the key your gateway made for OpenCam here.", there: { GatewayKey.there }, save: { key in
                defer { changed() }
                return GatewayKey.save(key)
            }, connections: connections)
            if let why = connections.gatewayTrouble { warn(why) }
            switch footage {
            case .nothing: EmptyView()
            case .old: warn("Update Footage, so its descriptions go through your gateway too. Until then they use Claude Code.")
            case let .trouble(why): warn("Footage couldn't be told: " + why)
            }
        }
        note(on ? "Clean up, fillers and repeats, scripts and footage descriptions go through it instead of Claude Code and Codex. If it doesn't answer they stop and say so. Overlays, jobs and answers on Home still use Claude Code, because they need OpenCam's own tools."
             : "Off. For people who run one address for all their AI. Most people don't need it.")
    }

    private func keep() {
        guard Gateway.address(typed) != nil else { return }
        address = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        typed = address
        changed()
    }

    /// Checks it, and tells Footage, which also works with this app closed. One after the other, so the last change wins.
    private func changed() {
        guard stubbed == nil else { return }
        let before = telling
        telling = Task {
            await before?.value
            await connections.check()
            footage = await FootageSays.tell(.standard, FootageTool())
        }
    }

    private func note(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 430, alignment: .leading) }
    private func warn(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 430, alignment: .leading) }
}

/// What Footage said when it was told about the gateway.
enum FootageSays: Equatable {
    /// It did it, or there is no Footage.
    case nothing
    case old
    case trouble(String)

    static func tell(_ d: UserDefaults, _ tool: FootageAsking?, key: () -> String? = GatewayKey.read) async -> FootageSays {
        guard let tool else { return .nothing }
        var to: (address: String, key: String)?
        if Gateway.isOn(d), let at = Gateway.address(d.string(forKey: Gateway.addressKey) ?? ""), let key = key(), !key.isEmpty { to = (at.absoluteString, key) }
        do {
            try await FootageRoom(tool).gateway(to)
            return .nothing
        } catch FootageTrouble.old { return to == nil ? .nothing : .old } catch { return .trouble(error.localizedDescription) }
    }
}
