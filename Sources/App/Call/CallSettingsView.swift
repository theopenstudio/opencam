import AppKit
import Call
import SwiftUI

/// Settings, Calls: where a call with guests happens, for Invite with a link in the Studio.
struct CallSettingsView: View {
    let model: AppModel
    @ObservedObject var addOns = AddOnStore.shared
    /// Whether there is a secret, without reading it. Tests put their own answer here.
    var hasSecret: () -> Bool = { CallSecret.there }
    @AppStorage("call.name") private var name = ""
    @AppStorage("call.server") private var server = ""
    @AppStorage("call.key") private var key = ""
    @AppStorage("call.site") private var site = ""
    @AppStorage("call.replies") private var replies = ""
    @AppStorage(NotRecording.startsKey) private var starts = true
    @State private var secret = ""
    @State private var saved = false
    @State private var problem = ""

    /// Shown to guests on their page: "Ariel invites you". What was typed in Settings, or the first name of this Mac's user.
    static var hostName: String {
        let typed = UserDefaults.standard.string(forKey: "call.name")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return typed.isEmpty ? NSFullUserName().split(separator: " ").first.map(String.init) ?? "" : typed
    }

    var body: some View {
        Form {
            Text("Guests join your room from a link, in their browser. Each of you is recorded on your own computer, so your picture and voice and theirs stay apart. Theirs comes to this Mac while you talk.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            if !addOns.isHere(.calls) {
                HStack(spacing: 10) {
                    Text("Guest calls are off.").font(.callout).foregroundStyle(.quiet)
                    AddOnOffer(store: addOns, id: .calls)
                }
                .padding(.top, 8)
            }
            Section {
                TextField("Your name", text: $name, prompt: Text(NSFullUserName().split(separator: " ").first.map(String.init) ?? ""))
                    .help("What your guest sees on their page.")
                TextField("Your email", text: $replies, prompt: Text("you@example.com"))
                    .help("Needed to invite somebody by email. Their answer goes there. Copying a link doesn't need it.")
                if !replies.trimmingCharacters(in: .whitespaces).isEmpty, GuestEmail.clean(replies) == nil {
                    Text("That isn't an email address yet.").font(.callout).foregroundStyle(Kit.amber)
                }
            } header: { Text("You").font(.headline) }
            .padding(.top, 8)
            TextField("LiveKit address", text: $server, prompt: Text("wss://your-project.livekit.cloud"))
                .help("Your LiveKit Cloud project's address. The call goes through it.")
                .padding(.top, 12)
            TextField("API key", text: $key).help("From your LiveKit project, under Settings, Keys.")
            LabeledContent("API secret") {
                HStack {
                    if saved {
                        SwiftUI.Label("Saved in your keychain", systemImage: "checkmark.circle.fill").foregroundStyle(Kit.green)
                        Button("Remove") { CallSecret.save(""); saved = false }.help("Takes the secret out of your keychain.")
                    } else {
                        SecureField("", text: $secret).labelsHidden().frame(width: 220).onSubmit(store).help("From your LiveKit project, beside the key.").accessibilityLabel("API secret")
                        Button("Save", action: store).disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).help("Keeps the secret in your keychain.")
                    }
                }
            }
            if !problem.isEmpty { Text(problem).font(.callout).foregroundStyle(Kit.amber) }
            TextField("Guest page", text: $site, prompt: Text("OpenCam's own page"))
                .help("Leave it empty to use OpenCam's page. Or the address of your own, for shorter links.")
                .padding(.top, 12)
            if let wrong = filled ? CallSettingsView.place(server, key, site).problem : nil {
                Text(wrong + ".").font(.callout).foregroundStyle(Kit.amber)
            }
            // Only your own site sends invites.
            if !site.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("With Email it, your site mails the invite through Resend, so the addresses you type go to your site and to Resend.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                Button("Email an invite...") { model.openHowTo("Email an invite") }.help("Opens the How to card in the main window.")
            }
            Text("The secret signs every way into your calls, so it stays in your keychain and is never in a link. If you put a guest page of your own online, it needs the same address, key and secret.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            Section {
                Toggle("Start recording when a guest comes in", isOn: $starts)
                    .howTo("Recording with a guest", "When the first guest is in your room and nothing records, a recording starts by itself. Your guest's page says so. Once you stop it, only you start the next one.")
                Text("Off, OpenCam says that you're not recording, with a Record button.").font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            } header: { Text("Recording").font(.headline) }
            .padding(.top, 8)
            LabeledContent("How to") {
                HStack {
                    Button("Set up guest calls...") { model.openHowTo("Set up guest calls") }.help("What you need and where to get it, in the How to card.")
                    Button("Invite a guest with a link...") { model.openHowTo("Invite with a link") }.help("Opens the How to card in the main window.")
                }
            }
            .padding(.top, 12)
        }
        .padding(24)
        .frame(width: 640)
        .onAppear { saved = hasSecret() }
    }

    private var filled: Bool { !server.isEmpty || !key.isEmpty || !site.isEmpty }

    private static func place(_ server: String, _ key: String, _ site: String) -> CallPlace {
        CallPlace(server: server.trimmingCharacters(in: .whitespacesAndNewlines), key: key.trimmingCharacters(in: .whitespacesAndNewlines),
                  site: site.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func store() {
        let clean = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        saved = CallSecret.save(clean)
        problem = saved ? "" : "The secret couldn't be saved in your keychain."
        if saved { secret = "" }
    }
}

/// Opens Settings at Calls.
struct CallSettingsButton<Label: View>: View {
    @Environment(\.openSettings) private var openSettings
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            SettingsTab.calls.pick()
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        } label: { label() }
            .help("Opens Settings, Calls.")
    }
}
