import AVFoundation
import Document
import Editing
import Render
import SwiftUI

/// A desk or a whiteboard that a camera filmed: how it is looked at, changed after the take. The file stays as it was filmed.
extension EditorModel {
    /// What each desk or board in the take is called. Everything else keeps its own name.
    var names: [CardSource: String] { laid.reduce(into: [:]) { $0.merge($1.media.layouts(timeline).names) { $1 } } }
    var filmedKinds: [CardSource: FilmedScreen.Kind] { laid.reduce(into: [:]) { out, s in for one in s.media.layouts(timeline).filmed ?? [] { out[one.source] = one.kind } } }

    /// The desk or board in the recording at `t`, if its picture is there. nil: there is none.
    func filmed(at t: Double) -> FilmedScreen? {
        guard let s = layout(at: t) else { return nil }
        let all = (s.media.layouts(timeline).filmed ?? []).filter { !s.media.files(of: $0.screen).compactMap { $0 }.isEmpty }
        return all.first { s.scene.shows($0.source) } ?? all.first
    }

    /// For the whole recording at `t`, in one undo step.
    func setFilmed(_ new: FilmedScreen, _ name: String, at t: Double) {
        guard let s = layout(at: t), let old = filmed(at: t), old.screen == new.screen, old != new else { return }
        let file = s.media.movie.lastPathComponent
        var plan = s.media.layouts(timeline)
        plan.set(new)
        change(name) { $0.filmed = ($0.filmed ?? [:]).merging([file: plan.filmed ?? []]) { $1 } }
    }

    /// Its picture as filmed, for whoever drags the corners.
    func filmStill(at t: Double) async -> CGImage? {
        guard let media, let s = layout(at: t), let one = filmed(at: t), let screen = s.media.file(of: one.screen, in: s.scene) else { return nil }
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: screen.url)), at = max(0, min(t - s.offset, screen.range.end.seconds - 0.1))
        maker.maximumSize = CGSize(width: 1000, height: 1000)
        (maker.requestedTimeToleranceBefore, maker.requestedTimeToleranceAfter) = (EditMedia.time(0.5), EditMedia.time(0.5))
        guard let read = try? await maker.image(at: EditMedia.time(at)) else { return nil }
        return media.covered(read.image, file: screen.url, at: [at, read.actualTime.seconds])
    }
}

/// In the editor's View menus, where a desk or a board was filmed.
struct FilmedItems: View {
    @ObservedObject var edit: EditorModel
    let time: Double

    var body: some View {
        if let one = edit.filmed(at: time) {
            let name = one.kind.name
            Section("\(name), Whole Recording") {
                Button("Straighten...") { edit.straightening = time }
                Menu("Rotate") {
                    ForEach([(0, "As Filmed"), (1, "90° Right"), (2, "180°"), (3, "90° Left")], id: \.0) { turns, title in
                        Toggle(title, isOn: Binding(get: { one.quarter == turns }, set: { _ in
                            var new = one
                            new.turns = turns == 0 ? nil : turns
                            edit.setFilmed(new, "Rotate \(name)", at: time)
                        }))
                    }
                }
                Toggle("Easier to Read", isOn: Binding(get: { one.clear == true }, set: { on in
                    var new = one
                    new.clear = on ? true : nil
                    edit.setFilmed(new, "Easier to Read", at: time)
                }))
            }
        }
    }
}

/// The corners, over the editor's picture.
struct EditorCorners: View {
    @ObservedObject var edit: EditorModel

    var body: some View {
        if let t = edit.straightening, let one = edit.filmed(at: t) {
            CornersPanel(look: one, still: { await edit.filmStill(at: t) }, set: { new, done in
                guard done else { return }
                var one = one
                one.corners = new
                edit.setFilmed(one, "Straighten \(one.kind.name)", at: t)
            }, close: { edit.straightening = nil })
        }
    }
}
