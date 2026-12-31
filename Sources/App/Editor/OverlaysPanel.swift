import AppKit
import Assist
import Document
import Jobs
import Editing
import SwiftUI

/// Review drafts, work with manual notes, or open the separate live Claude workflow.
struct OverlaysPanel: View {
    private enum Section: Hashable { case review, manual, live }

    let model: AppModel
    @ObservedObject var edit: EditorModel
    @ObservedObject var jobs: JobCenter
    @ObservedObject private var tour: TourModel
    @AppStorage(AIRoute.defaultKey) private var selectedPlan = ""
    @Environment(\.stubbed) private var stubbed
    @State private var section = Section.review

    init(model: AppModel, edit: EditorModel, jobs: JobCenter) {
        self.model = model
        self.edit = edit
        self.jobs = jobs
        self.tour = model.tour
    }

    var body: some View {
        let plan = OverlayRoute(stubbed ?? .standard).plan
        let live = plan == .plan
        let _ = selectedPlan
        VStack(alignment: .leading, spacing: 8) {
            KitTabs(tabs: [
                (.review, "AI Review", "bubble.left.and.bubble.right"),
                (.manual, "Manual", "slider.horizontal.3")
            ] + (live ? [(.live, "Live with Claude", "bolt")] : []), picked: $section)
            if section == .review {
                SuggestionReview(model: model, edit: edit, review: edit.overlaySuggestions)
                    .id(edit.take.movie).id(edit.versions.current)
            } else {
                ScrollView {
                    if section == .live && live {
                        VStack(alignment: .leading, spacing: 8) {
                            OverlayPlanLabel()
                            LiveOverlays(model: model, edit: edit, jobs: jobs)
                                .id(edit.take.movie).id(edit.versions.current)
                        }
                    } else {
                        manualTools
                    }
                }
            }
        }
        .onChange(of: tour.current?.id, initial: true) { _, id in
            if id == "live-overlays", live { section = .live }
            if id == "overlay-review-154" { section = .review }
        }
        .onChange(of: edit.reviewOverlayRequest) { section = .review }
        .onChange(of: live) {
            if !live && section == .live { section = .review }
            if live && tour.current?.id == "live-overlays" { section = .live }
        }
    }

    private var manualTools: some View {
        let notes = (edit.timeline.notes ?? []).sorted { $0.start < $1.start }
        let done = Set((edit.timeline.layers ?? []).compactMap { $0.answered?.id }).count
        let made = Exports.of(edit.take.movie).filter { $0.kind == "overlays" }
        return VStack(alignment: .leading, spacing: 10) {
            OverlayPlanLabel()
            Button { model.makeOverlays() } label: { Label("Make Overlays", systemImage: "sparkles").frame(maxWidth: .infinity) }
                .controlSize(.large).buttonStyle(.pillMain)
                .disabled(model.exporting || (notes.isEmpty && edit.kits.kit.exportedGeneral(edit.timeline).isEmpty))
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
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    noteTiming("At Playhead", icon: "timeline.selection", action: { edit.addNote() })
                    noteTiming("Whole Video", icon: "film", action: { edit.openGeneral() })
                }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 6) {
                    noteTiming("At Playhead", icon: "timeline.selection", action: { edit.addNote() })
                    noteTiming("Whole Video", icon: "film", action: { edit.openGeneral() })
                }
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

    private func noteTiming(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon) }
            .help("Write a note for " + (title == "At Playhead" ? "this moment." : "the whole video."))
    }
}
