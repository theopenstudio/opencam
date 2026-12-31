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
                OverlayPlanLabel()
                LiveOverlays(model: model, edit: edit, jobs: jobs).id(edit.take.movie).id(edit.versions.current)
                KitLine()
                Text("Your notes say what goes where: captions, logos, graphics, b-roll and sound effects. Overlays go on top of your finished cut. Your cuts and timing stay as they are.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                SuggestionReview(model: model, edit: edit, review: edit.overlaySuggestions)
                KitLine()
                Button { model.makeOverlays() } label: { Label("Make Overlays", systemImage: "sparkles").frame(maxWidth: .infinity) }
                    .controlSize(.large).buttonStyle(.pillMain)
                    .disabled(model.exporting || notes.isEmpty)
                    .howTo("Overlays")
                Text("Review the instructions first. Then it works in the background, and each overlay lands on the take, so you can move it, change it or take it back. Its note goes away.")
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
                    Text("Completed overlays").font(.headline)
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
                AISettingsButton(page: .overlays) { Text("Overlay settings...") }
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
            DisclosureGroup("My overlay style", isExpanded: $review.showStyle) {
                OverlayStyleFields(review: review)
            }.font(.callout)
            TextField("Creative direction (optional)", text: $review.direction, axis: .vertical)
                .lineLimit(1...4).kitField().disabled(review.running || review.chatting)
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
                        if review.drafts.isEmpty && review.turns.isEmpty { begin() } else { replacing = true }
                    }
                    .disabled(edit.said.isEmpty || edit.notReady != nil)
                    .howTo("Suggest Notes, step by step")
                    .confirmationDialog("Replace suggestions and clear this chat, including edits and approvals?", isPresented: $replacing) {
                        Button("Replace Suggestions", role: .destructive) { begin() }
                    }
                    AISettingsButton.gear(.scripts)
                    if review.retry {
                        Button("Retry") { review.start() }
                            .help("Continue from the first unfinished section.")
                    }
                }
                .disabled(review.chatting)
                if !review.status.isEmpty { Text(review.status).font(.caption) }
            }
            if !review.saveProblem.isEmpty {
                Text(review.saveProblem).font(.caption).foregroundStyle(Kit.warn)
            }
            if let reason = edit.notReady, !review.running { Text(reason).font(.caption).foregroundStyle(.quiet) }
            if review.drafts.isEmpty && !review.running {
                Text(edit.said.isEmpty ? "Open the words to make a transcript first." : "The AI for Scripts receives kept speech, direction, style and overlay-plan if available. Drafts save with this take.")
                    .font(.caption).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if !review.drafts.isEmpty || !review.turns.isEmpty {
                DisclosureGroup("Edit with AI", isExpanded: $review.showChat) {
                    OverlayChatPanel(review: review)
                }.font(.callout)
            }
            if !review.drafts.isEmpty {
                Text("\(review.approved.count) approved of \(review.drafts.count)").font(.caption).foregroundStyle(.quiet)
                Button("Make Approved Overlays") { model.makeOverlays(approvedOnly: true) }
                    .buttonStyle(.pillMain).disabled(review.approved.isEmpty || model.exporting || review.chatting)
                    .howTo("Suggest Notes, step by step")
                ForEach(review.drafts) { draft in
                    KitLine()
                    HStack {
                        Toggle("#\(draft.number)", isOn: Binding(get: { review.selection.contains(draft.id) }, set: { selected in
                            if selected { review.selection.insert(draft.id) } else { review.selection.remove(draft.id) }
                            review.showChat = true
                        })).toggleStyle(.checkbox).help("Select for Edit with AI").disabled(review.chatting)
                        Button { edit.seek(draft.note.start) } label: {
                            Text(clockText(draft.note.start) + "  " + edit.kits.kit.name(draft.note.tag?.rawValue ?? ""))
                                .font(.callout.monospacedDigit())
                        }.buttonStyle(.link).help("Go to this moment.")
                    }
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

private struct OverlayStyleFields: View {
    @ObservedObject var review: OverlaySuggestions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Used for suggestions and chat across all takes on this Mac.").font(.caption).foregroundStyle(.quiet)
            field("Logos", "Use the official mark once", $review.style.logos)
            field("Type and colors", "White type with a blue accent", $review.style.type)
            field("Motion", "Short fades, no bouncing", $review.style.motion)
            field("Examples", "Show diagrams beside me", $review.style.examples)
        }.disabled(review.running || review.chatting)
    }

    private func field(_ label: String, _ example: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption)
            TextField(example, text: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = String($0.prefix(1500)) }),
                      axis: .vertical).lineLimit(1...4).kitField()
        }
    }
}

private struct OverlayChatPanel: View {
    @ObservedObject var review: OverlaySuggestions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !review.turns.isEmpty {
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(review.turns) { turn in
                                Text(turn.request).bold()
                                Text(turn.answer).textSelection(.enabled).id(turn.id)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 108)
                        .onAppear { if let last = review.turns.last { scroll.scrollTo(last.id, anchor: .bottom) } }
                        .onChange(of: review.turns.count) {
                            if let last = review.turns.last { scroll.scrollTo(last.id, anchor: .bottom) }
                        }
                }
            }
            Text(review.selection.isEmpty ? "All valid notes. Check a number below to limit changes." :
                 "\(review.selection.count) selected for chat.")
                .font(.caption).foregroundStyle(.quiet)
            TextField("Try “Make #2 a diagram beside me”", text: $review.request, axis: .vertical)
                .lineLimit(1...5).kitField().disabled(review.chatting)
            HStack {
                if review.chatting {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { review.cancel() }
                } else {
                    Button("Send") { review.send() }
                        .disabled(review.running || review.drafts.isEmpty || review.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !review.turns.isEmpty { Button("Clear Chat") { review.clearChat() } }
                }
            }.controlSize(.small)
            Text("Sends the chosen notes, recent chat, direction, style and overlay-plan to the AI for Scripts. Changes need approval.")
                .font(.caption).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}
