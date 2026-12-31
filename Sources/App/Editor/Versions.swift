import AVFoundation
import Document
import Render
import SwiftUI

/// What is asked about a version of the open take.
enum VersionAsk: Equatable {
    case save, rename(FilmVersions.Version), delete(FilmVersions.Version)
}

/// Saving a version of a take, and going from one to another.
extension AppModel {
    /// Why the versions of this take can't be used now.
    fileprivate func versionsWait(_ take: TakeItem) -> String? {
        if state != .idle || placing || over != nil { return "Finish recording first" }
        if let why = busy([take]) { return why }
        guard let edit, edit.take.id == take.id else { return nil }
        if edit.typing != nil { return "Finish your note first" }
        if edit.rooming.busy { return "A frame expansion is being made. Try again when it's done." }
        return edit.isSettled ? nil : "The take is still opening. Try again in a moment."
    }

    func askToSaveVersion() {
        guard let edit else { return }
        if let why = versionsWait(edit.take) { return say(why) }
        versionAsk = .save
    }

    /// The take's edit as it is this moment, with what the editor still had in hand.
    func versionSnapshot(_ take: TakeItem) throws -> Edit {
        if let edit, edit.take.id == take.id {
            guard let now = edit.settled() else { throw TakeLibrary.Problem("The edits of this take can't be saved right now, so nothing was changed.") }
            return now
        }
        var now = try Edit.load(for: take.movie)
        // A take that was never edited has the marks made while recording.
        if now.timeline == nil { now.timeline = Timeline(marks: take.marks, splits: take.splits, removed: take.removed) }
        return now
    }

    private func versionsChanged(_ take: TakeItem) {
        if let edit, edit.take.id == take.id { edit.versions = (try? FilmVersions.load(for: take.movie)) ?? edit.versions }
        library.reload()
    }

    private func logVersion(_ name: String, for take: TakeItem) {
        if let edit, edit.take.id == take.id { edit.recordEditEvent(name, kind: .version) }
        else { _ = try? EditHistory.append([.init(name: name, kind: .version)], for: take.movie) }
    }

    @discardableResult func saveVersion(_ take: TakeItem, name: String? = nil) throws -> FilmVersions.Version {
        if let why = versionsWait(take) { throw TakeLibrary.Problem(why) }
        defer { versionsChanged(take) }
        let version = try FilmVersions.save(versionSnapshot(take), name: name, for: take.movie)
        logVersion("Save " + version.name, for: take)
        return version
    }

    /// Returns the version that was saved first, so nothing is lost.
    @discardableResult func openVersion(_ id: UUID, of take: TakeItem) throws -> FilmVersions.Version? {
        if let why = versionsWait(take) { throw TakeLibrary.Problem(why) }
        defer { versionsChanged(take) }
        let kept = try FilmVersions.open(id, now: versionSnapshot(take), for: take.movie)
        if let open = edit, open.take.id == take.id {
            // Opened again, at the same moment: another version can have other parts, cameras and layers.
            let at = open.head.time
            open.stopSaving()
            closeEditor()
            let new = EditorModel(open.take)
            new.start(at: at)
            use(new)
        }
        if let version = try? FilmVersions.load(for: take.movie).versions.first(where: { $0.id == id }) {
            logVersion("Open " + version.name, for: take)
        }
        return kept
    }

    func renameVersion(_ id: UUID, of take: TakeItem, to name: String) throws {
        defer { versionsChanged(take) }
        try FilmVersions.rename(id, to: name, for: take.movie)
        logVersion("Rename version to " + name, for: take)
    }

    func deleteVersion(_ id: UUID, of take: TakeItem) throws {
        defer { versionsChanged(take) }
        try FilmVersions.delete(id, for: take.movie)
        logVersion("Delete version", for: take)
    }
}

struct SaveVersionButton: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel

    var body: some View {
        Button("Save version") { model.askToSaveVersion() }.buttonStyle(.pill).fixedSize().focusable(false).howTo("Save a version").tourStop(.versions)
    }
}

/// Every version of the open take, newest first. A click opens one.
struct VersionsMenu: View {
    let model: AppModel
    @ObservedObject var edit: EditorModel

    @State private var comparison: Edit?

    var body: some View {
        let all = Array(edit.versions.versions.reversed())
        PillMenu {
            if !all.isEmpty {
                Button("Version history…") {
                    if let why = model.versionsWait(edit.take) { return model.say(why) }
                    edit.pause()
                    model.attempt { comparison = try model.versionSnapshot(edit.take) }
                }
                Section("Open a version") {
                    ForEach(all) { v in Toggle(Self.line(v), isOn: Binding(get: { v.id == edit.versions.current }, set: { _ in open(v) })) }
                }
                Divider()
            }
            Button("Save Version...") { model.askToSaveVersion() }
            if !all.isEmpty {
                Menu("Rename") { ForEach(all) { v in Button(Self.line(v)) { model.versionAsk = .rename(v) } } }
                Menu("Delete") { ForEach(all) { v in Button(Self.line(v)) { model.versionAsk = .delete(v) } } }
            }
        } face: {
            if let current = all.first(where: { $0.id == edit.versions.current }) {
                Text(SavedTake.short(current.name) + (edit.versionChanged ? " · Changed" : ""))
            } else { Text(all.isEmpty ? "Versions" : FilmVersions.label(all.count)) }
        }
        .fixedSize().focusable(false).howTo("Go to another version").tourStop(.versions)
        .sheet(isPresented: Binding(get: { comparison != nil }, set: { if !$0 { comparison = nil } })) {
            if let comparison { VersionHistory(edit: edit, live: comparison) { v in
                self.comparison = nil
                guard model.edit === edit else { return }
                open(v)
            } }
        }
    }

    static func line(_ v: FilmVersions.Version) -> String { "\(v.name)  \u{00B7}  \(v.createdAt.formatted(date: .abbreviated, time: .shortened))" }

    private func open(_ v: FilmVersions.Version) {
        model.attempt {
            let kept = try model.openVersion(v.id, of: edit.take)
            model.say(kept == nil ? "Opened \(v.name)" : "Opened \(v.name). What you had is saved as \u{201C}\(FilmVersions.beforeSwitching)\u{201D}.")
        }
    }
}

/// A version's name, and whether to delete one.
struct VersionQuestions: ViewModifier {
    @ObservedObject var model: AppModel
    @State private var name = ""

    private var asksName: Binding<Bool> {
        Binding(get: { switch model.versionAsk { case .save, .rename: true; default: false } }, set: { if !$0 { model.versionAsk = nil } })
    }
    private var leaving: FilmVersions.Version? { if case let .delete(v) = model.versionAsk { v } else { nil } }

    func body(content: Content) -> some View {
        content
            .onChange(of: model.versionAsk) { _, ask in if case let .rename(v) = ask { name = v.name } else { name = "" } }
            .alert(model.versionAsk == .save ? "Save version" : "Rename version", isPresented: asksName, presenting: model.versionAsk) { ask in
                TextField(ask == .save ? model.edit?.versions.nextName ?? "Name" : "Name", text: $name)
                Button("Save") { answer(ask) }
                Button("Cancel", role: .cancel) {}
            } message: { ask in
                if ask == .save { Text("Keeps the whole edit as it is now. Leave the name empty for \(model.edit?.versions.nextName ?? "the next number").") }
            }
            .confirmationDialog("Delete \u{201C}\(leaving?.name ?? "")\u{201D}?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { model.versionAsk = nil } }), presenting: leaving) { v in
                Button("Delete Version", role: .destructive) { if let take = model.edit?.take { model.attempt { try model.deleteVersion(v.id, of: take) } } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("It goes to the Trash. The film you have open and your other versions stay.") }
    }

    private func answer(_ ask: VersionAsk) {
        guard let take = model.edit?.take else { return }
        model.attempt {
            if case let .rename(v) = ask { return try model.renameVersion(v.id, of: take, to: name) }
            model.say("Saved \(try model.saveVersion(take, name: name).name)")
        }
    }
}

/// Render each document independently. Never put a preview in the working edit.
struct VersionFrame {
    let image: CGImage
    let length: Double

    nonisolated static func read(_ movie: URL, _ snapshot: Edit, at seconds: Double) async throws -> Self {
        let (media, timeline) = try await EditorModel.laidOut(movie, snapshot: snapshot)
        try Task.checkCancellation()
        let pieces = media.pieces(timeline)
        let length = pieces.reduce(0.0) { $0 + $1.length }
        guard length > 0 else { throw TakeLibrary.Problem("No picture left in this edit.") }
        let built = try media.build(timeline, pieces: pieces, picture: true, voice: false)
        let maker = AVAssetImageGenerator(asset: built.asset)
        maker.videoComposition = built.video
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 800, height: 800)
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        let time = CMTime(seconds: min(seconds, max(0, length - 0.05)), preferredTimescale: 600)
        let image = try await maker.image(at: time).image
        return Self(image: image, length: length)
    }
}

struct VersionHistory: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var edit: EditorModel
    let live: Edit
    let open: (FilmVersions.Version) -> Void
    @State private var choice: UUID?
    @State private var seconds = 0.0
    @State private var extent = 0.0
    @State private var left: VersionFrame?
    @State private var right: VersionFrame?
    @State private var issue: String?

    var body: some View {
        let all = Array(edit.versions.versions.reversed())
        let selected = all.first { $0.id == choice } ?? all.first { $0.id != edit.versions.current } ?? all.first
        VStack(alignment: .leading, spacing: 14) {
            Text("Version history").font(.title2)
            if let selected {
                Picker("Compare with", selection: Binding(get: { selected.id }, set: { choice = $0 })) {
                    ForEach(all) { v in
                        Text(VersionsMenu.line(v) + (v.id == edit.versions.current ? " · Current" : "")).tag(v.id)
                    }
                }
                HStack(spacing: 14) {
                    picture("Working edit", left)
                    picture(selected.name, right)
                }
                .task(id: Request(id: selected.id, seconds: seconds)) {
                    left = nil
                    right = nil
                    issue = nil
                    do {
                        try await Task.sleep(for: .milliseconds(140))
                        let movie = edit.take.movie
                        let saved = try FilmVersions.edit(selected.id, for: movie)
                        let a = try await VersionFrame.read(movie, live, at: seconds)
                        let b = try await VersionFrame.read(movie, saved, at: seconds)
                        try Task.checkCancellation()
                        extent = max(a.length, b.length)
                        (left, right) = (a, b)
                    } catch { if !Task.isCancelled { issue = error.localizedDescription } }
                }
                if let issue { Text(issue).foregroundStyle(.secondary) }
                HStack {
                    Text(Home.time(seconds)).monospacedDigit()
                    Slider(value: $seconds, in: 0...max(1, extent, seconds)).accessibilityLabel("Compare at")
                }
                Text("Both pictures show the same playback time. Shorter edits hold their last frame.").font(.callout)
            }
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let selected { Button("Open version") { open(selected) }.buttonStyle(.mainPill) }
            }
        }.padding(22).frame(width: 730)
    }

    private struct Request: Equatable { let id: UUID, seconds: Double }

    private func picture(_ title: String, _ frame: VersionFrame?) -> some View {
        VStack(alignment: .leading) {
            Text(title + (frame.map { " · " + Home.time($0.length) } ?? "")).lineLimit(1)
            ZStack {
                Color.black
                if let frame { Image(decorative: frame.image, scale: 1).resizable().scaledToFit() }
                else if issue == nil { ProgressView() }
            }.frame(height: 184).clipShape(RoundedRectangle(cornerRadius: 8))
        }.frame(maxWidth: .infinity)
    }
}
