import Ideas
import SwiftUI

/// The words of one idea while the person writes. Saved a moment after they stop, and never over words that someone else changed meanwhile.
@MainActor final class IdeaDraft: ObservableObject {
    @Published var title: String
    @Published var thought: String
    @Published var script: String
    /// The idea as it was last read or saved.
    @Published private(set) var idea: Idea
    /// The file has other words now, and so does this. Nothing is saved until the person picks.
    @Published private(set) var isConflict = false
    @Published private(set) var problem: String?
    private let store: IdeaStore
    private var saving: Task<Bool, Never>?
    /// Since the script that was there was last kept as an older version: when that was, and how many letters of it are gone since.
    private var kept: (at: Date, lost: Int)?

    init(_ idea: Idea, store: IdeaStore) {
        self.idea = idea
        self.store = store
        title = idea.title
        thought = idea.thought
        script = idea.script
    }

    /// Only what is different. nil: nothing is.
    var change: Idea.Change? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var c = Idea.Change(seen: idea.version)
        // An empty title isn't one. It stays as it was until there are letters.
        if !t.isEmpty, t != idea.title { c.title = t }
        if Idea.clean(thought) != idea.thought { c.thought = thought }
        if Idea.clean(script) != idea.script { c.script = script }
        return c.title == nil && c.thought == nil && c.script == nil ? nil : c
    }

    /// false: something is left that isn't saved. One save at a time: who asks meanwhile waits for it.
    @discardableResult func save() async -> Bool {
        if let saving { return await saving.value }
        let task = Task { [self] in
            defer { saving = nil }
            return await write()
        }
        saving = task
        return await task.value
    }

    private func write() async -> Bool {
        guard !isConflict else { return false }
        while let change {
            let id = idea.id, store = store, sent = keeping(change)
            switch await Task.detached(priority: .userInitiated, operation: { Result { try store.update(id, sent) } }).value {
            case .success(let new):
                saved(sent)
                // The title as a heading isn't kept in the thought too. If nothing was typed meanwhile, the page shows what was kept.
                if let sent = change.thought, thought == sent, Idea.clean(sent) != new.thought { thought = new.thought }
                idea = new
                problem = nil
            case .failure(Idea.Trouble.changed):
                isConflict = true
                return false
            case .failure(let error):
                problem = error.localizedDescription
                return false
            }
        }
        return true
    }

    /// The app quits: there is no moment after. What something else changed meanwhile stays as it is.
    func saveNow() {
        if !isConflict, let change, let new = try? store.update(idea.id, keeping(change)) { saved(keeping(change)); idea = new }
    }

    // MARK: Older versions

    /// Every pause while writing saves. The script that was there becomes an older version at the first save, then again when ten minutes went by or more than a few words of it are gone.
    private func keeping(_ change: Idea.Change, now: Date = Date()) -> Idea.Change {
        var change = change
        if let new = change.script, let kept { change.keepsScript = now.timeIntervalSince(kept.at) > 600 || kept.lost + Self.lost(idea.script, Idea.clean(new)) > 40 }
        return change
    }

    private func saved(_ change: Idea.Change) {
        guard let new = change.script else { return }
        kept = change.keepsScript ? (Date(), 0) : kept.map { ($0.at, $0.lost + Self.lost(idea.script, Idea.clean(new))) }
    }

    /// How many letters of the old one the new one doesn't have, when one stretch was changed.
    nonisolated static func lost(_ old: String, _ new: String) -> Int {
        let start = zip(old, new).prefix { $0 == $1 }.count
        let end = zip(old.dropFirst(start).reversed(), new.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        return old.count - start - end
    }

    /// An older script takes the place of this one, which is kept too. false: it wasn't saved, and the page says why.
    @discardableResult func bringBack(_ old: Idea.OldScript) async -> Bool {
        guard await save() else { return false }
        kept = nil
        script = old.text
        return await save()
    }

    /// The file was read again. Words the person hasn't touched follow it.
    func follow(_ new: Idea) {
        guard saving == nil, !isConflict, new != idea else { return }
        guard change != nil else { return take(new) }
        // Other words in the file: the next save finds out, and asks.
        if new.version == idea.version { idea = new }
    }

    /// Goes back to the words that were last saved.
    func drop() {
        isConflict = false
        problem = nil
        take(idea)
    }

    private func take(_ new: Idea) {
        if new.script != idea.script { kept = nil }
        if title != new.title { title = new.title }
        if Idea.clean(thought) != new.thought { thought = new.thought }
        if Idea.clean(script) != new.script { script = new.script }
        idea = new
    }

    /// After a conflict: the person's words, or the file's.
    func settle(keepMine: Bool) async {
        let id = idea.id, store = store
        guard case .success(let now) = await Task.detached(operation: { Result { try store.get(id) } }).value else { problem = "The idea's file can't be opened."; return }
        isConflict = false
        kept = nil
        if keepMine { idea = now; await save() } else { take(now) }
    }
}
