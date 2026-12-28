import Agents
import Combine
import Document
import Editing
import Ideas
import SwiftUI

/// Plays the part of a rough take that a part of a script was written from.
@MainActor final class HearOriginal: ObservableObject {
    /// Where each part of the script was said, in seconds. A part that isn't here was not said, or there is no transcript.
    @Published private(set) var places: [String: ClosedRange<Double>] = [:]
    /// The part that plays.
    @Published private(set) var part: String?
    let player = LibraryPlayer()
    private var take: TakeItem?, loaded = false
    private var words: (of: String, all: [Word])?
    private var watch: AnyCancellable?
    /// What was said in a take. Tests bring their own.
    var said: (TakeItem) async -> [Word]? = { try? await AgentLibrary.words(of: $0.movie, more: $0.more, script: Take.load(for: $0.movie)?.script?.lines) }

    init() {
        watch = player.$time.sink { [weak self] t in MainActor.assumeIsolated { self?.passed(t) } }
    }

    /// Finds every part of a script in what was said.
    func use(_ take: TakeItem?, plan: Idea.Plan, script: String) async {
        if self.take?.id != take?.id { stop(); loaded = false; player.close(); self.take = take }
        guard let take else { return places = [:] }
        if words?.of != take.id {
            guard let all = await said(take), !Task.isCancelled else { return places = [:] }
            words = (take.id, all)
        }
        let all = words!.all, moments = plan.moments.map { $0.start...$0.end }, parts = SaidIn.parts(script)
        let found = await Task.detached(priority: .userInitiated) {
            parts.reduce(into: [String: ClosedRange<Double>]()) { $0[$1] = SaidIn.place(of: $1, in: all, moments: moments) }
        }.value
        if !Task.isCancelled { places = found }
    }

    /// The same part again stops it.
    func toggle(_ part: String) {
        guard self.part != part else { return stop() }
        guard let take, let place = places[part] else { return }
        self.part = part
        if loaded, player.file != nil {
            player.seek(place.lowerBound)
            if !player.playing { player.toggle() }
        } else {
            loaded = true
            player.load(take, at: place.lowerBound, play: true)
        }
    }

    func stop() {
        player.pause()
        part = nil
    }

    private func passed(_ time: Double) {
        if let part, let place = places[part], time >= place.upperBound { stop() }
    }
}

/// A script to read, part by part. A click on one plays where it was said.
struct HeardScript: View {
    let script: String
    @ObservedObject var hear: HearOriginal

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(SaidIn.parts(script).enumerated()), id: \.offset) { _, part in
                if hear.places[part] != nil { Heard(part: part, on: hear.part == part) { hear.toggle(part) } } else { Self.words(part).padding(.leading, 30).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .frame(maxWidth: 650, alignment: .leading)
    }

    static func words(_ part: String) -> some View {
        let isHeading = part.hasPrefix("#"), isNote = part.hasPrefix("[") && part.hasSuffix("]")
        return Text(isHeading ? part.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) : part).font(.system(size: 15.5, weight: isHeading ? .semibold : .regular)).lineSpacing(5)
            .foregroundStyle(isNote ? Kit.amber : .white).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }

    private struct Heard: View {
        let part: String, on: Bool, play: () -> Void
        @State private var over = false

        var body: some View {
            Button(action: play) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: on ? "stop.fill" : "play.fill").font(.system(size: 10)).frame(width: 14).opacity(on || over ? 1 : 0.5)
                    HeardScript.words(part)
                }
                .padding(.horizontal, 6).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(on ? 0.2 : over ? 0.1 : 0), in: RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { over = $0 }
            .howTo("Hear the original", on ? "Stops it." : "Plays where you said this in the rough take.")
            .accessibilityLabel((on ? "Stop: " : "Hear the original: ") + part)
        }
    }
}
