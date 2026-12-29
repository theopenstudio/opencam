import Document
import Foundation
import SwiftUI

/// Before a finished video is made: the screens in it are looked at for keys, and what is not sure is asked about.
extension AppModel {
    /// The export that waits for a look.
    struct KeyWait {
        let id = UUID()
        let movies: [URL]
        /// Goes on with the export as things are.
        let without: () -> Void
    }

    func askKeys(_ takes: [(movie: URL, title: String)], _ go: @escaping () -> Void) {
        let unlooked = takes.filter { keyFinder.needsLook($0.movie) }
        guard !unlooked.isEmpty else { return askAboutFailedKeys(takes, go) }
        guard keyWait == nil else { return say("Wait for the export that's running") }
        let wait = KeyWait(movies: unlooked.map(\.movie), without: { [weak self] in
            self?.keyWait = nil
            self?.askUnsureKeys(takes, go)
        })
        keyWait = wait
        Task { [weak self] in
            for take in unlooked {
                await self?.keyFinder.check(take.movie, first: true)
                // Gone on without it, or given up.
                guard self?.keyWait?.id == wait.id else { return }
            }
            self?.keyWait = nil
            self?.askAboutFailedKeys(takes, go)
        }
    }

    /// The export is given up. The look goes on.
    func cancelKeyWait() { keyWait = nil }

    private func askAboutFailedKeys(_ takes: [(movie: URL, title: String)], _ go: @escaping () -> Void) {
        let bad = takes.filter { keyFinder.failed($0.movie) }
        guard !bad.isEmpty else { return askUnsureKeys(takes, go) }
        edit?.pause()
        leavingOut = .init(title: "Your screen could not be checked for keys",
                           details: (takes.count > 1 ? bad.map(\.title).joined(separator: ", ") + ". " : "") + "Keys or passwords in the picture may not be covered. Look before you post it.",
                           go: { [weak self] in DispatchQueue.main.async { self?.askUnsureKeys(takes, go) } })
    }

    /// Both answers are kept with the take, so it is asked once.
    private func askUnsureKeys(_ takes: [(movie: URL, title: String)], _ go: @escaping () -> Void) {
        let asked = takes.map { (take: $0, keys: keyFinder.asked($0.movie)) }.filter { !$0.keys.isEmpty }
        guard !asked.isEmpty else { return go() }
        edit?.pause()
        let lines = asked.flatMap { take, keys in
            keys.map { key in
                let row = edit?.take.movie == take.movie ? edit?.keyRows.first { $0.id == key.id } : nil
                let at = row?.times.first?.start ?? key.spans.first?.start ?? 0
                return "\(clockText(at))   Looks like \(Self.looksLike(key.kind)). It is not covered." + (takes.count > 1 ? " (\(take.title))" : "")
            }
        }
        let count = lines.count
        let choose = { [weak self] (choice: FoundKey.Choice) in
            for (take, keys) in asked { self?.keyFinder.choose(choice, Set(keys.map(\.id)), of: take.movie) }
        }
        leavingOut = .init(title: "\(count) \(count == 1 ? "thing may be a password" : "things may be passwords")",
                           details: (lines.prefix(6) + (count > 6 ? ["and \(count - 6) more"] : [])).joined(separator: "\n"),
                           yes: "Leave It and Export",
                           more: ("Cover and Export", { choose(.cover); DispatchQueue.main.async(execute: go) }),
                           go: { choose(.show); DispatchQueue.main.async(execute: go) })
    }

    private static func looksLike(_ kind: FoundKey.Kind) -> String {
        switch kind {
        case .key, .privateKey: "a key"
        case .token: "a token"
        case .code: "a code"
        case .card: "a card number"
        case .password: "a password"
        case .link: "a secret link"
        case .other: "a secret"
        }
    }
}

/// "Checking your screen for keys", while an export waits.
struct KeyWaitNotice: View {
    static let text = "Checking your screen for keys. The export starts when it's done."
    @ObservedObject var model: AppModel
    @ObservedObject var finder: KeyFinder
    let wait: AppModel.KeyWait

    var body: some View {
        let parts = wait.movies.map { finder.progress[$0.path] ?? 1 }
        ProgressView(value: parts.reduce(0, +) / Double(max(parts.count, 1))).frame(width: 90)
        Button("Export without checking") { wait.without() }.focusable(false).howTo("Keys and passwords", "Makes the video now. What is found later is not covered in it.")
        Button("Cancel") { model.cancelKeyWait() }.focusable(false).help("Makes no video.")
    }
}
