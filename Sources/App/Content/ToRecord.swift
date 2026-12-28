import Ideas
import SwiftUI

/// Which takes to record are on the page. `run`: only what one Rough take run made.
struct CardsPage: Equatable {
    var run: String?
}

/// The takes to record: ideas that were found in a rough take.
enum ToRecord {
    /// What one run made of a rough take, in the order to record it.
    struct Batch: Identifiable, Equatable {
        let id: String, rough: String, lens: String?, added: Date, cards: [Idea]
    }

    /// Newest first. In each the long one, then the short ones as they were said.
    static func batches(_ ideas: [Idea], run: String? = nil, search: String = "") -> [Batch] {
        let words = search.split(separator: " ")
        let shown = ideas.filter { i in
            guard let p = i.plan, run == nil || p.set == run else { return false }
            return words.allSatisfy { w in [i.title, i.script, i.thought, p.hook ?? "", p.lens ?? ""].contains { $0.localizedCaseInsensitiveContains(w) } }
        }
        return Dictionary(grouping: shown) { $0.plan!.set ?? $0.plan!.rough }.map { id, cards in
            let cards = cards.sorted { a, b in
                let (x, y) = (a.plan!, b.plan!)
                if x.isLong != y.isLong { return x.isLong }
                let (p, q) = (x.moments.map(\.start).min() ?? .infinity, y.moments.map(\.start).min() ?? .infinity)
                return p != q ? p < q : a.title < b.title
            }
            return Batch(id: id, rough: cards[0].plan!.rough, lens: cards[0].plan!.lens, added: cards.map(\.added).min()!, cards: cards)
        }
        .sorted { $0.added != $1.added ? $0.added > $1.added : $0.id < $1.id }
    }

    /// "Long, 3 min" or "Short, 45 s".
    static func length(_ plan: Idea.Plan) -> String {
        let kind = plan.isLong ? "Long" : "Short"
        guard let s = plan.seconds else { return kind }
        return s < 90 ? "\(kind), \(s) s" : "\(kind), \(Int((Double(s) / 60).rounded())) min"
    }

    static func isRecorded(_ idea: Idea) -> Bool { !(idea.linked[.takes] ?? []).isEmpty }
}

/// How the rough take was read. Picking one looks again, and what was made before stays.
private struct LensMenu: View {
    @ObservedObject var rough: RoughMaker
    let take: TakeItem, lens: String?
    let again: (String) -> Void

    var body: some View {
        if let run = rough.run(on: take.name) {
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(run.step.rawValue).font(.kit(.small)) }.foregroundStyle(.quiet)
        } else {
            PillMenu {
                Section("Make a new set, read as") { ForEach(rough.lenses, id: \.self) { l in Button(l) { again(l) } } }
            } face: { Text(lens ?? "Lens") }
                .fixedSize().howTo("Lens", "How the rough take was read. Pick one to look again. You get a new set, and these cards stay.")
        }
    }
}

/// The takes to record, as cards. One opens with a click.
struct ToRecordView: View {
    @ObservedObject var content: ContentModel
    @ObservedObject var library: TakeLibrary
    let actions: ContentActions, search: String, now: Date
    let open: (Idea) -> Void

    var body: some View {
        let batches = ToRecord.batches(content.ideas, run: content.cards?.run, search: search)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if content.cards?.run != nil {
                    Button { content.cards = .init() } label: { Label("All takes to record", systemImage: "chevron.left") }.buttonStyle(.pill).help("Shows the cards of every rough take.")
                }
                ForEach(batches) { batch in
                    VStack(alignment: .leading, spacing: 10) {
                        head(batch)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 340), spacing: Kit.gap, alignment: .top)], alignment: .leading, spacing: Kit.gap) {
                            ForEach(batch.cards) { idea in card(idea) }
                        }
                    }
                }
                if batches.isEmpty, content.isRead { empty }
            }
            .padding(.bottom, 12)
        }
        .scrollIndicators(.never)
    }

    private func head(_ batch: ToRecord.Batch) -> some View {
        let take = library.takes.first { $0.name == batch.rough }
        return Flow(spacing: 8, line: 6) {
            Text(take.map { "From \($0.title)" } ?? "From a rough take").font(.kit(.title)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Text("Made \(Home.day(batch.added, now: now))").font(.kit(.small)).foregroundStyle(.quiet)
            if let take, let rough = actions.rough { LensMenu(rough: rough, take: take, lens: batch.lens) { actions.again(take, $0) } }
            if let take { Button("Open the rough take") { actions.openTake(take) }.buttonStyle(.pill).help("Opens the recording these were found in. It was not changed.") }
        }
        .padding(.horizontal, 4)
    }

    private func card(_ idea: Idea) -> some View {
        let plan = idea.plan!, edit = { content.editing = true; content.open = idea.id }
        return Button { open(idea) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(ToRecord.length(plan)).font(.kit(.small)).fontWeight(.semibold).lineLimit(1)
                    if let lens = plan.lens { Text(lens).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1) }
                }
                .padding(.trailing, 28)
                Text(idea.title).font(.system(size: 17, weight: .medium)).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if let hook = plan.hook { Text(hook).font(.kit(.body)).foregroundStyle(.quiet).lineLimit(3).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
                if ToRecord.isRecorded(idea) { Label("Recorded", systemImage: "checkmark.circle.fill").font(.kit(.small)).foregroundStyle(Kit.green) } else { Text("Not recorded yet").font(.kit(.small)).foregroundStyle(.quiet) }
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
            .readingGlass(18).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) { IdeaDots(content: content, idea: idea, actions: actions, edit: edit).padding(10) }
        .contextMenu { IdeaMenu(content: content, idea: idea, actions: actions, edit: edit) }
        .howTo("Takes to record")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(search.isEmpty ? "Nothing to record yet" : "No card has those words").font(.system(size: 22, weight: .light))
            if search.isEmpty {
                Text("Talk an idea through in one take, without a script. Then click Rough take, or choose it in the take's menu. You get back one long take and a few short ones, each with a script.")
                    .font(.kit(.body)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 520, alignment: .leading)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading).readingGlass()
    }
}
