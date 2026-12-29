import Document
import Foundation
import Render

/// The keys and passwords of the open take: what the Items panel and the timeline list, and what can be chosen.
extension EditorModel {
    struct KeyRow: Identifiable {
        var id: UUID { key.id }
        let key: FoundKey
        /// The screen file it is in.
        let url: URL
        /// When it shows, in the take's time, each time it does.
        let times: [Timeline.Range]
    }

    /// One bar on the Masking row of the timeline.
    struct KeyBar {
        let id: UUID, asks: Bool
        let range: Timeline.Range
        let row: Int
    }

    var hasScreenToCheck: Bool { !screenFiles.isEmpty }

    /// Everything found, in the order it first shows.
    var keyRows: [KeyRow] {
        guard let keys, let media else { return [] }
        return screenFiles.flatMap { file in
            (keys.files[file.name]?.found ?? []).map { key in
                KeyRow(key: key, url: file.url, times: key.spans.flatMap { takeTimes(file.name, .init(start: $0.start, end: $0.end), media) }.sorted { $0.start < $1.start })
            }
        }
        .sorted { ($0.times.first?.start ?? .infinity) < ($1.times.first?.start ?? .infinity) }
    }

    /// A stretch of a screen file as stretches of the take.
    private func takeTimes(_ file: String, _ r: Timeline.Range, _ media: EditMedia) -> [Timeline.Range] {
        let owner = screenOwners[file] ?? file
        func has(_ m: EditMedia) -> Bool { m.movie.lastPathComponent == owner }
        var offset = 0.0
        for (length, m) in [(media.ownLength, Optional(media))] + media.more.map({ ($0.length, $0.media) }) {
            if let m, has(m) { return [.init(start: offset + r.start, end: offset + min(r.end, length))] }
            offset += length
        }
        guard let fill = media.fills.values.first(where: has) else { return [] }
        let name = fill.movie.lastPathComponent
        // A picture in place of a recording's: its time is off by where it was put.
        var out: [Timeline.Range] = []
        for all in [timeline.pictures, timeline.angles] {
            for (of, pictures) in all ?? [:] {
                for p in pictures where p.file == name {
                    let start = max(r.start - p.offset, p.start ?? 0), end = min(r.end - p.offset, p.end ?? .infinity)
                    if end > start { out += takeTimes(of, .init(start: start, end: end), media) }
                }
            }
        }
        // A part recorded in: its time is inside the part, which is at one place in the take.
        out += timeline.cuts.filter { $0.gone != true && $0.fill?.file == name }.map { .init(start: $0.start, end: max($0.end, $0.start + 0.1)) }
        return out
    }

    /// Rows the Masking row takes: the masks, and the keys in the gaps between them.
    var maskLines: Int { max((maskRows.map(\.row).max() ?? -1) + 1, (keyBars.map(\.row).max() ?? -1) + 1) }

    /// The covered ones and those asked about. Ones that show are not on the timeline.
    var keyBars: [KeyBar] {
        var taken: [Int: [Timeline.Range]] = [:]
        for (blur, row) in maskRows { taken[row, default: []].append(.init(start: blur.start, end: blur.end)) }
        let most = max(3, taken.count)
        var out: [KeyBar] = []
        // Those asked about last, so they are drawn on top.
        for row in keyRows.filter({ $0.key.isCovered || $0.key.asks }).sorted(by: { !$0.key.asks && $1.key.asks }) {
            for range in row.times {
                let free = (0..<most).first { line in !(taken[line] ?? []).contains { $0.start < range.end && range.start < $0.end } } ?? most - 1
                taken[free, default: []].append(range)
                out.append(.init(id: row.id, asks: row.key.asks, range: range, row: free))
            }
        }
        return out
    }

    var keysProgress: Double? { keyFinder.progress[take.movie.path] }
    var keysFailed: Bool { keyFinder.failed(take.movie) }

    /// Looks at what wasn't looked at. `again`: at everything, keeping what was chosen.
    func checkKeys(again: Bool = false) {
        guard hasScreenToCheck, again || keyFinder.needsLook(take.movie) else { return }
        Task {
            await keyFinder.check(take.movie, again: again)
            objectWillChange.send()
        }
    }

    func choose(_ choice: FoundKey.Choice, key id: UUID) { keyFinder.choose(choice, [id], of: take.movie) }

    /// Bigger or smaller than found.
    func sizeKey(_ id: UUID, _ grown: Double) {
        keyFinder.change(take.movie) { keys in
            for (name, file) in keys.files {
                if let i = file.found.firstIndex(where: { $0.id == id }) { keys.files[name]?.found[i].grown = abs(grown - 1) < 0.02 ? nil : min(max(grown, 0.5), 2.5) }
            }
        }
        keyFinder.changed.forEach { $0(take.movie) }
    }

    func keyHint(_ id: UUID) -> String? {
        keyRows.first { $0.id == id }.map { $0.key.asks ? "Is this a password? Click to say." : "\($0.key.name), covered. Click to see it in Items." }
    }

    /// Picks it in the list, and goes to where it first shows.
    func pickKey(_ id: UUID, go: Bool = true) {
        show(.blurs)
        selection = nil
        pickedKey = id
        guard go, let start = keyRows.first(where: { $0.id == id })?.times.first else { return }
        pause()
        seek(source: min(start.start + 0.05, max(start.start, start.end - 0.01)))
    }
}
