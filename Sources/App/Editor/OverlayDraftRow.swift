import Document
import SwiftUI

struct OverlayDraftRow: View {
    @ObservedObject var edit: EditorModel
    @ObservedObject var review: OverlaySuggestions
    let draft: OverlaySuggestions.Draft
    let revising: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if revising {
                        Toggle("#\(draft.number)", isOn: Binding(get: { review.selection.contains(draft.id) }, set: { selected in
                            if selected { review.selection.insert(draft.id) } else { review.selection.remove(draft.id) }
                        }))
                        .toggleStyle(.checkbox).fixedSize()
                        .accessibilityLabel("Select note \(draft.number) for revision")
                        .help("Select for revision. With nothing selected, all valid notes are included.")
                        .disabled(review.chatting || !draft.valid)
                    } else {
                        Text("#\(draft.number)").foregroundStyle(.quiet)
                    }
                    Button { edit.seek(draft.note.start) } label: {
                        Text(clockText(draft.note.start)).monospacedDigit()
                    }.buttonStyle(.link).help("Go to this moment.")
                    Text(edit.kits.kit.name(draft.note.tag?.rawValue ?? ""))
                        .lineLimit(1).foregroundStyle(.quiet)
                }.font(.caption)
                TextField("What to show", text: Binding(get: {
                    review.drafts.first { $0.id == draft.id }?.note.text ?? ""
                }, set: { review.change(draft.id, to: $0) }), axis: .vertical)
                    .lineLimit(1...12)
                    .textFieldStyle(.kitBox)
                    .accessibilityLabel("Instruction for note \(draft.number)")
                if !draft.timingKept {
                    Text("Part of this moment was cut. Restore it or suggest notes again.")
                        .font(.caption).foregroundStyle(.quiet)
                } else if !draft.hasInstruction {
                    Text("Add an instruction to approve this note.").font(.caption).foregroundStyle(.quiet)
                } else if draft.note.text.count > Timeline.longestNote {
                    Text("Use up to \(Timeline.longestNote) characters.").font(.caption).foregroundStyle(.quiet)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 4) {
                Button {
                    review.approve(draft.id)
                } label: {
                    Label(draft.approved ? "Approved" : "Approve",
                          systemImage: draft.approved ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .buttonStyle(.pill(on: draft.approved))
                .controlSize(.small)
                .help(draft.approved ? "Remove approval." : "Include this note in Make Approved Overlays.")
                .accessibilityLabel(draft.approved ? "Remove approval for note \(draft.number)" : "Approve note \(draft.number)")
                .disabled(!draft.valid || review.chatting)
                Button { review.remove([draft.id]) } label: {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Reject")
                .accessibilityLabel("Reject note \(draft.number)")
                .disabled(review.chatting)
            }.fixedSize(horizontal: true, vertical: false)
        }
    }
}
