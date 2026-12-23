import Document
import SwiftUI

/// The videos that came out of your takes.
struct FinishedRoom: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryModel

    var body: some View {
        let rows = library.visibleFinished
        VStack(alignment: .leading, spacing: Kit.Space.m) {
            LibraryHeader(library: library, place: .finished, caption: "\(rows.count) video\(rows.count == 1 ? "" : "s")") { EmptyView() }
            WorkflowTabs(scope: $library.finishedWorkflow, finishedOnly: true)
            LibraryNotes(library: library)
            if rows.isEmpty { LibraryEmpty(library: library, place: .finished) } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: Kit.gap, alignment: .top)], spacing: 18) {
                        ForEach(rows) { FinishedCard(model: model, library: library, video: $0) }
                    }
                    .padding(.bottom, 20)
                }
                .scrollIndicators(.never)
            }
        }
    }
}

private struct FinishedCard: View {
    @ObservedObject var model: AppModel
    let library: LibraryModel
    let video: FinishedVideo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { library.watch(video) } label: {
                Color.clear.aspectRatio(9 / 14, contentMode: .fit)
                    .overlay { Thumb(url: video.video, size: 700) }
                    .overlay { Image(systemName: "play.fill").font(.system(size: 16)).frame(width: 44, height: 44).background(.black.opacity(0.58), in: Circle()).overlay(Circle().strokeBorder(Kit.line)) }
                    .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous).strokeBorder(.white.opacity(0.2)) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).accessibilityLabel("Play \(video.title)")
            Text(video.title).font(.system(size: 12.5, weight: .medium)).lineLimit(2).padding(.top, 3)
            Text(video.take.stage == .done ? "Take posted" : "Edited").font(.kit(.small)).foregroundStyle(.quiet)
            Text("\(video.export.label.components(separatedBy: " - ")[0]), \(ExportsMenu.when(video.export.date))").font(.system(size: 11.5)).foregroundStyle(.quiet).lineLimit(1)
            Flow(spacing: 6, line: 6) { buttons(short: true) }.padding(.top, 3)
        }
        .contextMenu {
            Button("Play") { library.watch(video) }
            buttons(short: false)
            Button("Open the Take") { model.openEditor(video.take) }
        }
    }

    @ViewBuilder private func buttons(short: Bool) -> some View {
        if let caption = video.export.caption {
            let copy = Button("Copy Caption") { Self.copy(caption, library) }
            if short { copy.buttonStyle(.pill) } else { copy }
        }
        if video.take.stage == .done {
            if !short { Button("Move Take Back to Current") { model.setPosted(false, for: [video.take]) } }
        } else {
            let posted = Button("Mark Take as Posted") { model.setPosted(true, for: [video.take]) }
            if short { posted.buttonStyle(.pill) } else { posted }
        }
        let find = Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([video.video]) }
        if short { find.buttonStyle(.pill) } else { find }
    }

    static func copy(_ caption: URL, _ library: LibraryModel) {
        guard let text = Exports.captionText(caption) else { return library.tell("The caption is empty") }
        AppModel.copy(text)
        library.tell("Copied")
    }
}

/// A finished video, over the room.
struct WatchCard: View {
    @ObservedObject var library: LibraryModel
    let video: FinishedVideo

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(video.title).font(.kit(.title)).lineLimit(1)
                Spacer()
                Button { library.watch(nil) } label: { Image(systemName: "xmark") }.buttonStyle(.round).help("Close. Or press Esc.").accessibilityLabel("Close")
            }
            PlayerView(player: library.player.player).clipShape(RoundedRectangle(cornerRadius: Kit.Corner.card, style: .continuous))
                .onTapGesture { library.player.toggle() }.accessibilityLabel("The video")
            LibraryTransport(player: library.player)
        }
        .padding(16).floatingGlass().padding(24)
    }
}
