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
            ForEach(Array(store.list.enumerated()), id: \.element.id) { i, addOn in
                if i > 0 { KitLine() }
                AddOnRow(store: store, addOn: addOn)
            }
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

private struct AddOnRow: View {
    @ObservedObject var store: AddOnStore
    let addOn: AddOn
    @State private var removing = false

    var body: some View {
        let here = store.isHere(addOn.id), adding = store.adding[addOn.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(addOn.name).font(.headline).accessibilityAddTraits(.isHeader)
                if here { Label("Added", systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(Kit.green) }
                Spacer(minLength: 8)
                if here {
                    Button("Remove...") { removing = true }.howTo("Remove an add-on")
                } else if adding == nil {
                    Button("Add") { store.add(addOn.id) }.buttonStyle(.pillMain).disabled(addOn.cantWork != nil).howTo("Add-ons", "Downloads \(addOn.size) and adds \(addOn.name).")
                        .accessibilityLabel("Add \(addOn.name), \(addOn.size)")
                }
            }
            Text(addOn.does).font(.callout).fixedSize(horizontal: false, vertical: true)
            if let adding { AddOnProgress(store: store, addOn: addOn, done: adding) }
            if let problem = store.problems[addOn.id] {
                Text(problem).font(.callout).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
            }
            if let why = addOn.cantWork { Text(why).font(.callout).foregroundStyle(Kit.amber) }
            HStack(spacing: 6) {
                Text(here ? "Uses \(AddOn.size(AddOns.space(addOn)))" : "\(addOn.size) to download")
                Text("\u{B7}")
                Link(addOn.license, destination: addOn.licenseLink).buttonStyle(.kitLink).help("Opens the license in your browser.")
                Spacer(minLength: 8)
                if addOn.id == .transcripts {
                    AISettingsButton(page: .transcripts) { Text("Transcript settings") }.buttonStyle(.kitLink)
                } else if addOn.id == .clearVoice {
                    SoundSettingsButton { Text("Sound settings") }.buttonStyle(.kitLink)
                }
            }
            .font(.callout).foregroundStyle(.quiet)
            Text(addOn.maker).font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog("Remove \(addOn.name)?", isPresented: $removing) {
            Button("Remove", role: .destructive) { store.remove(addOn.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your recordings, transcripts and what you set on your takes stay. To use it again, add it again: \(addOn.size) to download.")
        }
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

/// Offers an add-on where it is needed: Add with its size, then how far it is with Cancel, or what went wrong.
struct AddOnOffer: View {
    @ObservedObject var store = AddOnStore.shared
    let id: AddOn.ID

    var body: some View {
        let addOn = AddOn.with(id)
        VStack(alignment: .leading, spacing: 4) {
            if let done = store.adding[id] {
                AddOnProgress(store: store, addOn: addOn, done: done).controlSize(.small)
            } else {
                Button("Add \(addOn.name) (\(addOn.size))") { store.add(id) }.buttonStyle(.pill).focusable(false)
                    .howTo("Add-ons", "Downloads \(addOn.size) and adds \(addOn.name).")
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
