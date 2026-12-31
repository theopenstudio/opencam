import AppKit
import Document
import Jobs
import Editing
import SwiftUI

/// The last stage: Claude adds overlays on top of the finished cut, as the notes ask. The notes, the button that starts it, and what Claude made.
struct OverlaysPanel: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel
    @ObservedObject var jobs: JobCenter

    var body: some View {
        let notes = (edit.timeline.notes ?? []).sorted { $0.start < $1.start }
        let done = Set((edit.timeline.layers ?? []).compactMap { $0.answered?.id }).count
        let made = Exports.of(edit.take.movie).filter { $0.kind == "overlays" }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your notes say what goes where: captions, logos, graphics, b-roll and sound effects. Claude makes those, on top of your finished cut. Your cuts and timing stay as they are.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                SuggestionReview(model: model, edit: edit, review: edit.overlaySuggestions)
                KitLine()
                Button { model.makeOverlays() } label: { Label("Make Overlays", systemImage: "sparkles").frame(maxWidth: .infinity) }
                    .controlSize(.large).buttonStyle(.pillMain)
                    .disabled(model.exporting || notes.isEmpty)
                    .howTo("Overlays")
                Text("You see what Claude will get first. Then it works in the background, and each overlay lands on the take, so you can move it, change it or take it back. Its note goes away.")
                    .font(.caption).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                TakeJobs(model: model, jobs: jobs, take: edit.take)
                KitLine()
                CaptionMaker(edit: edit)
                KitLine()
                HStack {
                    Text(notes.isEmpty ? "No notes yet" : notes.count == 1 ? "1 note" : "\(notes.count) notes").font(.headline)
                    Spacer()
                    Button("Whole Video...") { edit.openGeneral() }.help(HelpCatalog.tip("Notes for the whole video"))
                }
                if notes.isEmpty {
                    Text("For a manual note, press W on the picture and say what should go there.")
                        .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
                if done > 0 {
                    Text(done == 1 ? "1 note is now an overlay." : "\(done) notes are now overlays.").font(.callout).foregroundStyle(.quiet)
                }
                ForEach(notes) { note in
                    Button { edit.seek(note.start) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(clockText(note.start)).font(.system(size: 12).monospacedDigit()).foregroundStyle(.quiet)
                            Text(note.text.isEmpty ? "No words" : note.text).font(.system(size: 13)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Goes there.")
                }
                if !made.isEmpty {
                    KitLine()
                    Text("Made by Claude").font(.headline)
                    ForEach(made, id: \.url) { export in
                        HStack {
                            Button(export.label) { if let video = export.videos.first { NSWorkspace.shared.open(video) } else { NSWorkspace.shared.activateFileViewerSelecting([export.url]) } }
                                .help("Plays it.")
                            Spacer()
                            if let caption = export.caption {
                                Button("Copy Caption") {
                                    guard let text = Exports.captionText(caption) else { return model.say("The caption is empty") }
                                    AppModel.copy(text)
                                    model.say("Copied")
                                }
                            }
                        }
                    }
                }
                KitLine()
                AISettingsButton(page: .overlays) { Text("How Claude makes them...") }
            }
        }
    }
}

private struct SuggestionReview: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel
    @ObservedObject var review: OverlaySuggestions
    @State private var replacing = false

    private func begin() {
        review.remove(Set(review.drafts.map(\.id)))
        review.start(OverlayPass(edit.said, in: edit.timeline, length: edit.length))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Creative direction (optional)", text: $review.direction, axis: .vertical)
                .lineLimit(1...4).kitField().disabled(review.running)
            if review.running {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(review.status).font(.caption)
                    Spacer(minLength: 0)
                    Button("Cancel") { review.cancel() }
                }
            } else {
                HStack {
                    Button("Suggest Notes") {
                        if review.drafts.isEmpty { begin() } else { replacing = true }
                    }
                    .disabled(edit.said.isEmpty || edit.notReady != nil)
                    .howTo("Suggest Notes, step by step")
                    .confirmationDialog("Replace these suggestions, including edits and approvals?", isPresented: $replacing) {
                        Button("Replace Suggestions", role: .destructive) { begin() }
                    }
                    AISettingsButton.gear(.scripts)
                    if review.retry {
                        Button("Retry") { review.start() }
                            .help("Continue from the first unfinished section.")
                    }
                }
                if !review.status.isEmpty { Text(review.status).font(.caption) }
            }
            if let reason = edit.notReady, !review.running { Text(reason).font(.caption).foregroundStyle(.quiet) }
            if review.drafts.isEmpty && !review.running {
                Text(edit.said.isEmpty ? "Open the words to make a transcript first." : "Sends kept speech, your direction and overlay-plan if available to the AI selected for Scripts. Drafts last until you close this take.")
                    .font(.caption).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if !review.drafts.isEmpty {
                Text("\(review.approved.count) approved of \(review.drafts.count)").font(.caption).foregroundStyle(.quiet)
                Button("Make Approved Overlays") { model.makeOverlays(approvedOnly: true) }
                    .buttonStyle(.pillMain).disabled(review.approved.isEmpty || model.exporting)
                    .howTo("Suggest Notes, step by step")
                ForEach(review.drafts) { draft in
                    KitLine()
                    Button { edit.seek(draft.note.start) } label: {
                        Text(clockText(draft.note.start) + "  " + edit.kits.kit.name(draft.note.tag?.rawValue ?? ""))
                            .font(.callout.monospacedDigit())
                    }.buttonStyle(.link).help("Go to this moment.")
                    TextField("What to show", text: Binding(get: {
                        review.drafts.first { $0.id == draft.id }?.note.text ?? ""
                    }, set: { review.change(draft.id, to: $0) }), axis: .vertical)
                        .lineLimit(1...8).kitField()
                    if !draft.timingKept {
                        Text("Part of this moment was cut. Restore it or suggest notes again.").font(.caption)
                    }
                    if draft.note.text.count > Timeline.longestNote {
                        Text("Use up to \(Timeline.longestNote) characters.").font(.caption)
                    }
                    HStack {
                        Button(draft.approved ? "Approved" : "Approve") { review.approve(draft.id) }
                            .disabled(!draft.valid)
                            .help(draft.approved ? "Remove approval." : "Include this note in the next brief.")
                        Button("Reject") { review.remove([draft.id]) }
                    }.controlSize(.small)
                }
            }
        }
    }
}
