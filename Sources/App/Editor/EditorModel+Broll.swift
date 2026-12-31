import Document
import Editing
import Foundation

/// Covering what you say with a clip. The talking goes on underneath, and nothing is ever copied.
extension EditorModel {
    /// What the next clip would cover.
    enum CoverPlace: Equatable {
        /// The B-roll that is selected gets another clip.
        case swap(Layer)
        /// In the recording, with the words said there.
        case over(Timeline.Range, String)
        case nowhere(String)
    }

    /// The words you picked, the B-roll you picked, or else the sentence at the playhead.
    var coverPlace: CoverPlace {
        let words = said
        if let pick = wordPick, pick.upperBound <= words.count {
            return timeline.span(of: pick, in: words).map { CoverPlace.over($0, spoken(pick)) } ?? .nowhere("Those words are cut, so there is nothing to cover.")
        }
        if let l = selectedLayer, l.kind == .broll { return .swap(l) }
        if let i = currentWord { return spot(around: i) }
        let start = head.recorded, end = min(length, start + 4)
        return end - start >= Layer.shortest ? .over(.init(start: start, end: end), "") : .nowhere("The take ends here. Click a word to pick another place.")
    }

    private func spot(around i: Int) -> CoverPlace {
        let words = said
        guard let r = timeline.sentence(around: i, in: words), let span = timeline.span(of: r, in: words) else { return .nowhere("A clip can't lie over a part that was cut or added. Click another word.") }
        return .over(span, spoken(r))
    }

    private func spoken(_ r: Range<Int>) -> String { said[r].filter { !timeline.isCut($0) }.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }

    func cover(_ c: Cover) { cover(c, at: coverPlace) }
    /// From a drop on a word.
    func cover(_ c: Cover, word i: Int) { cover(c, at: spot(around: i)) }

    private func cover(_ c: Cover, at place: CoverPlace) {
        var id: String?
        switch place {
        case let .nowhere(why): onSay?(why); return
        case let .swap(l):
            change("Swap B-roll") { $0.swapLayer(l.id, for: c) }
            id = l.id
        case let .over(r, _):
            change(timeline.cover(over: r) == nil ? "Add B-roll" : "Swap B-roll") { id = $0.cover(c, over: r) }
        }
        guard let l = id.flatMap({ timeline.layer($0) }) else { return }
        if playing { pause() }
        seek(l.start)
        var asked = l.length
        if case let .over(r, _) = place { asked = r.length } else if case let .swap(old) = place { asked = old.length }
        onSay?(l.length < asked - 0.1 ? "\(c.name) is \(String(format: "%.1f", l.length)) seconds, so it covers only the first part" : "\(c.name) covers \(Layer.clock(l.start)) to \(Layer.clock(l.end))")
    }

    /// Beside the words: the library, or what was there before.
    func toggleFootage() {
        Self.footageStays = showOverlays || inspector != .footage
        Self.chatStays = false
        showOverlays = false
        inspector = Self.footageStays ? .footage : .layers
    }

    /// Open, also the next time a take is opened.
    func openFootage() {
        Self.footageStays = true
        Self.chatStays = false
        showOverlays = false
        inspector = .footage
    }

    /// The person left it open. It comes back by itself after a layer's settings.
    static var footageStays: Bool {
        get { UserDefaults.standard.bool(forKey: "footageOpen") }
        set { UserDefaults.standard.set(newValue, forKey: "footageOpen") }
    }

    /// The next clip takes the selected one's place, also when words were selected before.
    func swapClip() {
        wordPick = nil
        showOverlays = false
        inspector = .footage
    }

    /// A word was clicked while the library is open: that's where the next clip goes.
    func aim() { if inspector == .footage, case .layer? = selection { selection = nil } }

    /// A clip that lies over this take, and where.
    struct UsedClip: Identifiable, Equatable {
        let id: String, name: String
        var layers: [Layer]
    }

    /// By where each is first used.
    var usedClips: [UsedClip] {
        var out: [UsedClip] = []
        for l in timeline.layers(.broll) {
            guard let id = l.clip ?? l.asset.map({ MadeClips.id($0) }) else { continue }
            if let i = out.firstIndex(where: { $0.id == id }) { out[i].layers.append(l) } else { out.append(.init(id: id, name: l.label, layers: [l])) }
        }
        return out
    }
}
