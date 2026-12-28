import Foundation
import SwiftUI
import Transcription

/// "This was a rough take": one call from anywhere. It asks for what is missing first, then goes on by itself.
extension AppModel {
    /// `lens`: read it this way. nil: the lens is guessed.
    func roughTake(_ take: TakeItem, lens: String? = nil) {
        if let on = rough.run(on: take.name) { return tell(.init(text: "OpenCam is still looking for takes in \(take.title).", job: on.id)) }
        guard content.store?.folders[.idea] != nil else {
            openStudio()
            // The question is up, or a few words said why not.
            if showStudio { afterStudio = { [weak self] in self?.roughTake(take, lens: lens) } }
            return
        }
        // Only what the person clicked is downloaded, and they see how much first.
        if RoughMaker.Source.needsAddOn, AddOnStore.shared.adding[.transcripts] == nil, RoughMaker.Source.sounds(take).contains(where: { Transcript.saved(for: $0) == nil }) {
            return askForTranscripts { [weak self] in self?.startRough(take, lens) }
        }
        startRough(take, lens)
    }

    private func startRough(_ take: TakeItem, _ lens: String?) {
        guard let id = rough.start(take, lens: lens) else { return }
        tell(.init(text: "Looking for takes to record in \(take.title). You can go on meanwhile.", job: id))
    }

    func roughEnded(_ run: RoughMaker.Run, _ end: RoughMaker.End) {
        // Nothing comes over a take. Jobs has it.
        guard state == .idle else { return }
        switch end {
        case let .made(long, shorts): tell(.init(text: "\(run.take.title): \(RoughMaker.words(long: long, shorts: shorts))", cards: run.id), stays: true)
        case let .nothing(why): tell(.init(text: why, job: run.id))
        case let .failed(why): tell(.init(text: "No takes were made from \(run.take.title). \(why)", job: run.id), stays: true)
        case .stopped: tell(nil)
        }
    }

    /// The cards one run made.
    func openCards(_ run: String) {
        Task {
            await content.showCards(of: run)
            go(.ideas)
        }
    }
}

/// First in the bar over a new take.
struct RoughButton: View {
    @ObservedObject var rough: RoughMaker
    let take: String, go: () -> Void

    var body: some View {
        Button("Rough take", action: go).disabled(rough.run(on: take) != nil)
            .focusable(false).howTo("Rough take", "You talked an idea through. OpenCam finds the takes to record in it and writes their scripts.")
    }
}

/// On a take in the list: that it is a rough one, or what is done with it now.
struct RoughMark: View {
    @ObservedObject var rough: RoughMaker
    let take: String

    var body: some View {
        Text(rough.run(on: take)?.step.rawValue ?? "Rough take").font(.system(size: 11)).foregroundStyle(.quiet).howTo("Rough take", "Takes to record were looked for in this one. It was not changed.")
    }
}
