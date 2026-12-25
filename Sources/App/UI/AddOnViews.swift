import AppKit
import Document
import Render
import SwiftUI

/// Settings, Add-ons: what OpenCam can do once a part of it is downloaded.
struct AddOnSettings: View {
    @ObservedObject var store = AddOnStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("OpenCam can do more with these. Nothing is downloaded until you click Add, and you can remove one whenever you want.")
                .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            AddOnList(store: store)
            KitLine()
            HStack {
                Text("Removing one never touches a recording, a transcript or what you set on a take.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("How add-ons work") { AppModel.shared.openHowTo("Add-ons") }.help("Opens the How to card in the main window.")
            }
        }
        .buttonStyle(.pill)
        .padding(24).frame(width: 640, alignment: .leading)
    }
}

/// Every add-on, one row each. Settings and the first-open page show the same one.
struct AddOnList: View {
    @ObservedObject var store: AddOnStore
    /// The ways to settings and How to. Not on the first-open page, which would be in front of them.
    var links = true

    var body: some View {
        ForEach(Array(store.list.enumerated()), id: \.element.id) { i, addOn in
            if i > 0 { KitLine() }
            AddOnRow(store: store, addOn: addOn, links: links)
        }
    }
}

/// Once, the first time OpenCam opens on a Mac that never had it: what can be added. Nothing is, until somebody clicks Add.
struct AddOnsFirstPage: View {
    @ObservedObject var store = AddOnStore.shared
    let close: () -> Void

    var body: some View {
        let began = !store.adding.isEmpty || store.list.contains { store.isHere($0.id) }
        VStack(alignment: .leading, spacing: 14) {
            Text("Add what you want").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("OpenCam records and edits without these. Nothing is downloaded until you click Add.")
                .foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            KitLine()
            AddOnList(store: store, links: false)
            KitLine()
            HStack {
                Text(store.adding.isEmpty ? "You can add or remove them later in Settings, Add-ons." : "You can go on. The download finishes by itself.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(began ? "Done" : "Skip", action: close).buttonStyle(.pill).keyboardShortcut(.cancelAction).howTo("Add-ons when OpenCam first opens", "Closes this page. It doesn't come back.")
            }
        }
        .buttonStyle(.pill)
        .padding(20).frame(width: 600, alignment: .leading)
    }
}

struct AddOnsFirstSheet: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.sheet(isPresented: $model.showAddOns, onDismiss: { model.showAround() }) {
            AddOnsFirstPage { model.showAddOns = false }.kitSheet()
        }
    }
}

private struct AddOnRow: View {
    @ObservedObject var store: AddOnStore
    let addOn: AddOn, links: Bool
    @State private var removing = false

    var body: some View {
        let here = store.isHere(addOn.id), adding = store.adding[addOn.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(addOn.name).font(.headline).accessibilityAddTraits(.isHeader)
                if here { Label(addOn.isInApp ? "On" : "Added", systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(Kit.green) }
                Spacer(minLength: 8)
                if here {
                    Button(addOn.isInApp ? "Turn off..." : "Remove...") { removing = true }.howTo(addOn.isInApp ? "Turn guest calls on or off" : "Remove an add-on")
                } else if adding == nil {
                    Button("Add") { store.add(addOn.id) }.buttonStyle(.pillMain).disabled(addOn.cantWork != nil).modifier(AddOnTip(addOn: addOn))
                        .accessibilityLabel("Add \(addOn.name), \(addOn.isInApp ? "no download" : addOn.size)")
                }
            }
            Text(addOn.does).font(.callout).fixedSize(horizontal: false, vertical: true)
            if let adding { AddOnProgress(store: store, addOn: addOn, done: adding) }
            if let problem = store.problems[addOn.id] {
                Text(problem).font(.callout).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
            }
            if let why = addOn.cantWork { Text(why).font(.callout).foregroundStyle(Kit.amber) }
            HStack(spacing: 6) {
                Text(addOn.isInApp ? "No download" : here ? "Uses \(AddOn.size(AddOns.space(addOn)))" : "\(addOn.size) to download")
                if let license = addOn.license, let link = addOn.licenseLink {
                    Text("\u{B7}")
                    Link(license, destination: link).buttonStyle(.kitLink).help("Opens the license in your browser.")
                }
                Spacer(minLength: 8)
                if links {
                    switch addOn.id {
                    case .transcripts: AISettingsButton(page: .transcripts) { Text("Transcript settings") }.buttonStyle(.kitLink)
                    case .clearVoice: SoundSettingsButton { Text("Sound settings") }.buttonStyle(.kitLink)
                    case .calls:
                        Button("Setup guide") { AppModel.shared.openHowTo("Set up guest calls") }.buttonStyle(.kitLink).help("What you need and where to get it, in the How to card.")
                        Text("\u{B7}")
                        CallSettingsButton { Text("Call settings") }.buttonStyle(.kitLink)
                    }
                }
            }
            .font(.callout).foregroundStyle(.quiet)
            Text(addOn.maker).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog(addOn.isInApp ? "Turn off \(addOn.name.lowercased())?" : "Remove \(addOn.name)?", isPresented: $removing) {
            Button(addOn.isInApp ? "Turn Off" : "Remove", role: .destructive) { store.remove(addOn.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(addOn.isInApp ? "Your call settings and keys, your rooms and everything you recorded stay. Guests can't come in until you turn it on again. Their links don't end: close a room first to end its links."
                 : "Your recordings, transcripts and what you set on your takes stay. To use it again, add it again: \(addOn.size) to download.")
        }
    }
}

/// What Add does.
private struct AddOnTip: ViewModifier {
    let addOn: AddOn

    func body(content: Content) -> some View {
        if addOn.isInApp { content.howTo("Turn guest calls on or off", "Turns on \(addOn.name.lowercased()). Nothing is downloaded.") } else { content.howTo("Add-ons", "Downloads \(addOn.size) and adds \(addOn.name).") }
    }
}

private struct AddOnProgress: View {
    @ObservedObject var store: AddOnStore
    let addOn: AddOn, done: Double

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: min(max(done, 0), 1)).accessibilityLabel("Adding \(addOn.name)")
            Text(done >= 1 ? "Checking" : "\(Int(done * 100))% of \(addOn.size)").font(.callout).monospacedDigit().foregroundStyle(.quiet).fixedSize()
            Button("Cancel") { store.cancel(addOn.id) }.buttonStyle(.pill).focusable(false).help("Stops the download. Nothing is kept.")
        }
    }
}

/// Offers an add-on where it is needed: Add with its size, or Turn on for one that is in the app, then how far it is with Cancel, or what went wrong.
struct AddOnOffer: View {
    @ObservedObject var store = AddOnStore.shared
    let id: AddOn.ID

    var body: some View {
        let addOn = AddOn.with(id)
        VStack(alignment: .leading, spacing: 4) {
            if let done = store.adding[id] {
                AddOnProgress(store: store, addOn: addOn, done: done).controlSize(.small)
            } else {
                Button(addOn.isInApp ? "Turn on \(addOn.name.lowercased())" : "Add \(addOn.name) (\(addOn.size))") { store.add(id) }.buttonStyle(.pill).focusable(false)
                    .modifier(AddOnTip(addOn: addOn))
            }
            if let problem = store.problems[id] {
                Text(problem).font(.system(size: 11)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Once, after an update that could not bring Clear voice along.
struct LostClearVoiceNotice: View {
    @ObservedObject var store = AddOnStore.shared

    var body: some View {
        if store.lostClearVoice {
            NoticeRow(message: "Clear voice is an add-on now, and this Mac doesn't have it yet. Add it to keep using it on your takes.", kind: .careful,
                      onDismiss: { store.forgetLost() }, extra: AddOnOffer(store: store, id: .clearVoice).frame(minWidth: 230))
        }
    }
}
