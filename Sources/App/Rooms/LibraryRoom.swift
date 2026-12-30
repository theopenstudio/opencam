import AppKit
import Interop
import SwiftUI

/// One room of the Library. The sidebar has a row for each.
struct LibraryRoom: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryModel
    let place: LibraryPlace

    var body: some View {
        Group {
            if let clip = library.clip(library.open) {
                ClipPage(model: model, library: library, player: library.player, clip: clip)
            } else {
                switch place {
                case .all, .broll: ClipsRoom(model: model, library: library, place: place)
                case .finished: FinishedRoom(model: model, library: library)
                case .photos: PhotosRoom(library: library)
                }
            }
        }
        .padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glass()
        .overlay { if let video = library.watching { over { WatchCard(library: library, video: video) } } }
        .overlay { if let photo = library.photos.first(where: { $0.id == library.photo }) { over { PhotoCard(library: library, photo: photo) } } }
        .overlay { if let card = library.card { over { CardTakes(library: library, name: card) } } }
        .overlay { if library.showsDrives { over { DrivesCard(library: library) } } }
        .overlay { if let asked = library.question { over { LibraryConfirm(library: library, asked: asked) } } }
        .foregroundStyle(.white)
    }

    private func over(@ViewBuilder _ card: () -> some View) -> some View {
        ZStack {
            Color.black.opacity(0.45).contentShape(Rectangle()).onTapGesture {}
            card()
        }
        .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.panel, style: .continuous))
    }
}

/// Says which card was plugged in and what is happening to it.
struct ArrivalLine: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: LibraryModel

    var body: some View {
        if let line = library.arrivalLine {
            NoticeRow(message: line, kind: .plain, visible: !model.isRecordingNow,
                      onDismiss: { library.forgetArrival() }, extra: actions)
                .howTo("Plug in a camera's card", "What was plugged in, and what is happening to it.")
        }
    }

    @ViewBuilder private var actions: some View {
        if library.now.importing { ProgressView().controlSize(.small) }
        if model.page.place == nil { Button("Show Library") { model.go(.all) } }
    }
}

extension AppModel {
    /// Nothing on screen may change now.
    var isRecordingNow: Bool { isTaking || warming || over != nil || mustFinish || SnippetModel.shared.isOn }

    /// Footage says a card was plugged in, or opened the Library itself.
    func openLink(_ url: URL) {
        guard let names = LibraryModel.plugged(url) else { return }
        guard footageRoom.arrive(names, recording: isRecordingNow) else { return }
        showArrival()
    }

    /// After a take, what was plugged in during it.
    func showWaitingArrivals() {
        guard !isRecordingNow, !footageRoom.waiting.isEmpty, footageRoom.arrive(footageRoom.waiting, recording: false) else { return }
        showArrival()
    }

    private func showArrival() {
        // A take that is open, a script being written, or a room of the Library stays. The line has a button.
        if edit == nil, prompter.draft == nil, !exporting, !placing, asked == nil, room.place == nil { go(.all) }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
