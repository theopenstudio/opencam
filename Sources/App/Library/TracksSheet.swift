import Document
import Interop
import Render
import SwiftUI

struct TracksSheets: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Color.clear.sheet(item: $model.tracksOf) { take in
            // Never taller than the window it hangs from.
            TracksSheet(model: model, take: take, tall: TracksSheet.tall(in: Double(model.window?.frame.height ?? 800)))
                .background { LeftOutQuestion(model: model, inSheet: true) }.kitSheet()
        }
    }
}

/// Everything a take is made of, each with its own Save.
struct TracksSheet: View {
    @ObservedObject var model: AppModel
    let take: TakeItem
    /// The most the list takes before it scrolls.
    var tall = 380.0
    /// Leaves room for the words around it, a line about a save, and the window's edge.
    static func tall(in window: Double) -> Double { max(220, min(560, window - 270)) }
    @State var tracks: TakeTracks?
    @State private var problem: String?
    @State private var coveredKeys = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Separate tracks").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text("\(take.title). Each track is saved whole, as it was recorded, with no cuts, color or cleanup. The originals stay where they are.")
                    .font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if let tracks {
                ViewThatFits(in: .vertical) {
                    list(tracks)
                    ScrollView { list(tracks) }.scrollIndicators(.never)
                }
                .frame(maxHeight: tall)
            } else if let problem {
                Text("Could not read this take: \(problem)").foregroundStyle(Kit.warn).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking at the files") }.frame(maxWidth: .infinity, minHeight: 120)
            }
            if coveredKeys {
                Label("Keys are covered in the finished video only. The screen track is saved as it was recorded, with them showing.", systemImage: "key.fill")
                    .font(.callout).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
            }
            if let wait = model.keyWait {
                VStack(alignment: .leading, spacing: 6) {
                    Text(KeyWaitNotice.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) { KeyWaitNotice(model: model, finder: model.keyFinder, wait: wait) }
                }
            }
            KitLine()
            TrackStatus(model: model)
            HStack {
                HelpLink(entry: "Separate tracks", model: model)
                Spacer()
                Button("Done") { model.tracksOf = nil }.keyboardShortcut(.cancelAction).help("Closes this. What is being saved goes on.")
                Button("Save All...") { if let tracks { model.save(tracks.tracks, all: true, of: take) } }
                    .buttonStyle(.pillMain).disabled(!canSave || tracks?.tracks.contains(where: \.canSave) != true)
                    .help("Saves every track in one new folder. The finished video comes last.")
            }
        }
        .padding(20).frame(width: 600)
        .task(id: take.id) {
            coveredKeys = !model.keyFinder.covered(take.movie).isEmpty
            guard tracks == nil else { return }
            let movie = take.movie
            do { tracks = try await Task.detached(priority: .userInitiated) { try await AppModel.tracks(of: movie) }.value } catch { problem = error.localizedDescription }
        }
    }

    private var canSave: Bool { model.cantSaveTracks == nil && !model.exporting }

    private func list(_ all: TakeTracks) -> some View {
        VStack(spacing: 8) {
            ForEach(all.tracks) { track in
                TrackRow(track: track, wrong: TrackWords.wrong(track, in: all), movie: all.movie, canSave: canSave) { model.save([track], all: false, of: take) }
            }
        }
    }
}

private struct TrackRow: View {
    let track: TakeTracks.Track, wrong: String?, movie: URL, canSave: Bool, save: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            picture.frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(track.name).font(.kit(.title)).lineLimit(1)
                    if let facts = TrackWords.facts(track) { Text(facts).font(.system(size: 12).monospacedDigit()).foregroundStyle(.quiet).lineLimit(1) }
                }
                if let note = TrackWords.note(track) { Text(note).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
                if let wrong {
                    Label(wrong, systemImage: "exclamationmark.triangle.fill").font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if track.canSave {
                Button("Save...", action: save).disabled(!canSave).accessibilityLabel("Save \(track.name)")
                    .help(track.kind == .everyone ? "Makes the finished video in a folder you pick." : "Saves it in a folder you pick.")
            }
        }
        .padding(10).plate()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var picture: some View {
        switch track.kind {
        case .everyone: FinishedThumb(movie: track.state == .ready ? movie : nil)
        case .camera, .screen: Thumb(url: track.ready.first?.url, size: 240, fill: false)
        case .sound: SoundThumb(files: track.ready.map(\.url))
        case .transcript:
            ZStack { Color.black.opacity(0.35); Image(systemName: "text.alignleft").font(.system(size: 20, weight: .light)).foregroundStyle(.quiet) }
        }
    }
}

/// What a row says.
enum TrackWords {
    static func facts(_ t: TakeTracks.Track) -> String? {
        var out: [String] = []
        if t.length > 0, t.canSave { out.append(clockText(t.length)) }
        if t.canSave, t.size.width > 0 { out.append("\(Int(t.size.width.rounded()))x\(Int(t.size.height.rounded()))") }
        if t.bytes > 0 { out.append(size(t.bytes)) }
        return out.isEmpty ? nil : out.joined(separator: ", ")
    }

    static func size(_ bytes: Int64) -> String { bytes < 1_000_000 ? "\(max(1, bytes / 1000)) KB" : sizeText(bytes) }

    static func note(_ t: TakeTracks.Track) -> String? {
        guard t.canSave else { return nil }
        var out: [String] = []
        switch t.kind {
        case .everyone: return "The finished video, with your cuts. It's made when you save it."
        case .transcript: return "What is said in the finished video, with times. A text file."
        case .camera:
            if t.origin == .card { out.append("From the camera's own card.") }
            if t.origin == .call { out.append("How they came through the call, in call quality. A spare.") }
            out.append(t.ready.allSatisfy(\.hasSound) ? "Has the sound in it too." : t.ready.contains(where: \.hasSound) ? "Some of it has sound." : "No sound in it.")
        case .screen: break
        case .sound:
            if t.ready.contains(where: \.inside) { out.append("There is no separate sound file. This is the sound inside the video, taken out as it is.") }
            else if t.origin != .recorded { out.append("The sound of the video that was brought in.") }
            else { out.append((t.device.flatMap { $0.isEmpty ? nil : "\($0). " } ?? "") + (t.person == nil ? "The mic's own file." : "Their voice, in its own file.")) }
        }
        if t.pieces.count > 1 { out.append("\(t.pieces.count) pieces, saved as numbered files in a folder.") }
        return out.isEmpty ? nil : out.joined(separator: " ")
    }

    static func wrong(_ t: TakeTracks.Track, in all: TakeTracks? = nil) -> String? {
        if t.kind == .everyone {
            switch t.state {
            case .ready:
                let gone = all?.tracks.filter { $0.kind != .everyone && $0.state != .ready }.map(\.name) ?? []
                return gone.isEmpty ? nil : "Files are missing or damaged, so it won't have all of: \(gone.joined(separator: ", "))."
            case .recording: return "Still being recorded. Stop the take first."
            case .missing: return "Can't be made, because the camera's file is missing."
            case .damaged: return "Can't be made, because the camera's file is damaged or was cut off."
            }
        }
        let bad = t.pieces.filter { $0.state != .ready }
        guard let first = bad.first else { return nil }
        if first.state == .recording { return "Still being recorded. You can save it when the take is done." }
        if t.pieces.count == 1 { return first.state == .missing ? "The file \(first.url.lastPathComponent) is missing." : "The file is damaged or was cut off, so it can't be saved." }
        let rest = t.ready.isEmpty ? "" : " Save gives you the rest."
        return "\(bad.count) of \(t.pieces.count) pieces \(bad.count == 1 ? "is" : "are") missing or damaged.\(rest)"
    }
}

/// How far a save is, and how it went.
private struct TrackStatus: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let save = model.trackSave, save.running || save.problem != nil || model.saving == nil { TrackSaveLine(save: save) }
        else if let saving = model.saving {
            HStack(spacing: 10) {
                if saving.running {
                    Text("Making the finished video")
                    if let job = model.export { TrackExportBar(job: job) }
                    Spacer()
                    Button("Cancel") { model.cancelSaving() }.help("Stops. What is saved already stays.")
                } else {
                    TrackResult(good: saving.problems.isEmpty ? "Saved in \(saving.folder.lastPathComponent)" : nil,
                                bad: saving.problems.isEmpty ? nil : (model.trackSave?.done == nil ? "" : "The separate tracks are saved, but not the finished video. ") + saving.problems.joined(separator: " "),
                                show: saving.done.isEmpty ? model.trackSave?.done.map { [$0] } ?? [] : saving.done)
                }
            }
        } else if let why = model.cantSaveTracks { Text(why).foregroundStyle(Kit.amber) }
    }
}

private struct TrackExportBar: View {
    @ObservedObject var job: ExportJob
    var body: some View { ProgressView(value: job.part ?? 0).frame(width: 140) }
}

struct TrackSaveLine: View {
    @ObservedObject var save: TrackSave

    var body: some View {
        HStack(spacing: 10) {
            if save.running {
                Text("Copying \(save.what)").lineLimit(1)
                ProgressView(value: save.progress).frame(width: 140)
                Text("\(Int(save.progress * 100))%").monospacedDigit().foregroundStyle(.quiet)
                Spacer()
                Button("Cancel") { save.cancel() }.help("Stops, and leaves nothing half saved.")
            } else {
                TrackResult(good: save.done.map { "Saved \($0.lastPathComponent)" }, bad: save.problem, show: save.done.map { [$0] } ?? [])
            }
        }
    }
}

private struct TrackResult: View {
    let good: String?, bad: String?, show: [URL]

    var body: some View {
        if let bad { Label(bad, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Kit.warn).fixedSize(horizontal: false, vertical: true) }
        else if let good { Label(good, systemImage: "checkmark.circle.fill").foregroundStyle(Kit.green).lineLimit(2).truncationMode(.middle) }
        Spacer()
        if !show.isEmpty { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(show) } }
    }
}

/// Opens the how-to over the window, so the sheet closes first.
struct HelpLink: View {
    let entry: String
    let model: AppModel

    var body: some View {
        Button("How to") {
            model.tracksOf = nil
            model.openHowTo(entry)
        }
        .buttonStyle(.kitLink).help("Shows how saving separate tracks works.")
    }
}

// MARK: Small pictures

private struct FinishedThumb: View {
    let movie: URL?
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            if let image { Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit) }
            else if movie == nil { Image(systemName: "film").font(.system(size: 20, weight: .light)).foregroundStyle(.quiet) }
        }
        .task(id: movie) { if let movie { image = await AppModel.finishedPicture(movie) } }
    }
}

private struct SoundThumb: View {
    let files: [URL]
    @State private var bars: [Float] = []

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            if files.isEmpty { Image(systemName: "waveform").font(.system(size: 20, weight: .light)).foregroundStyle(.quiet) }
            Canvas { c, size in
                let step = size.width / Double(max(1, bars.count))
                for (i, v) in bars.enumerated() {
                    let h = max(1.5, Double(v) * (size.height - 12))
                    c.fill(Path(roundedRect: CGRect(x: Double(i) * step + step * 0.2, y: (size.height - h) / 2, width: step * 0.6, height: h), cornerRadius: step * 0.3), with: .color(.white.opacity(0.85)))
                }
            }
            .padding(.horizontal, 6)
        }
        .task(id: files) {
            let files = files
            bars = await Task.detached(priority: .utility) {
                let peaks = try? await BlockingRead.run { _ in files.flatMap { (try? EditMedia.peaks(of: $0)) ?? [] } }
                return Self.bars(peaks ?? [])
            }.value
        }
    }

    /// The loudest in each of a few equal stretches, the loudest of all filling the height.
    nonisolated static func bars(_ peaks: [Float], count: Int = 28) -> [Float] {
        guard !peaks.isEmpty else { return [] }
        let top = max(0.02, peaks.max() ?? 0), n = min(count, peaks.count)
        return (0..<n).map { i in (peaks[(i * peaks.count / n)..<((i + 1) * peaks.count / n)].max() ?? 0) / top }
    }
}
