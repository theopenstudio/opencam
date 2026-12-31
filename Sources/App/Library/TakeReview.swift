import Agents
import Combine
import SwiftUI
import Transcription

struct ShootGroup<Item>: Identifiable {
    let id: String
    var items: [Item]
    var title: String?

    /// Pinned takes appear once. Named stacks keep the original cards side by side.
    static func organized(_ items: [Item], by progress: (Item) -> TakeProgress?, date: (Item) -> Date?) -> [Self] {
        var special: [Self] = [], rest: [Item] = [], positions: [String: Int] = [:]
        var pins: [Item] = []
        for item in items {
            let review = progress(item)
            if review?.pinned == true { pins.append(item); continue }
            guard let stack = review?.stack else { rest.append(item); continue }
            let key = stack.id.uuidString
            if let position = positions[key] { special[position].items.append(item) }
            else {
                positions[key] = special.count
                special.append(Self(id: key, items: [item], title: stack.title))
            }
        }
        if !pins.isEmpty { special.insert(Self(id: "Pinned", items: pins), at: 0) }
        return special + sections(rest, date: date)
    }

    /// Input is already sorted, so range selection and the keyboard keep their order.
    static func sections(_ items: [Item], now: Date = Date(), calendar: Calendar = .current,
                         date: (Item) -> Date?) -> [Self] {
        let today = calendar.startOfDay(for: now)
        let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        var groups: [Self] = []
        for item in items {
            let stamp = date(item) ?? .distantPast
            let days = stamp < week ? 7 : calendar.dateComponents([.day], from: calendar.startOfDay(for: stamp), to: today).day ?? 8
            let name: String
            switch days {
            case 0: name = "Today"
            case 1: name = "Yesterday"
            case 2...6: name = stamp.formatted(.dateTime.weekday(.wide)) + " · Past 7 days"
            case ..<0: name = "Future dates"
            default: name = "Older"
            }
            if groups.last?.id != name { groups.append(Self(id: name, items: [])) }
            groups[groups.count - 1].items.append(item)
        }
        return groups
    }

    /// Each heading starts a fresh row, even if the previous section ended early.
    static func adjacentRow(from index: Int, by direction: Int, columns: Int, groups: [Self]) -> Int? {
        guard columns > 0 else { return nil }
        var rows: [Range<Int>] = []
        var offset = 0
        for group in groups {
            let end = offset + group.items.count
            while offset < end {
                let next = min(end, offset + columns)
                rows.append(offset..<next)
                offset = next
            }
        }
        guard let current = rows.firstIndex(where: { $0.contains(index) }) else { return nil }
        let target = current + direction.signum()
        guard rows.indices.contains(target) else { return nil }
        let column = index - rows[current].lowerBound
        return min(rows[target].lowerBound + column, rows[target].upperBound - 1)
    }

    var heading: some View {
        HStack {
            if title != nil { Image(systemName: "square.stack") }
            if id == "Pinned" { Image(systemName: "pin.fill") }
            Text(title ?? id).font(.kit(.row)).lineLimit(1)
            CountPill(items.count)
            KitLine()
        }.padding(.top, 6)
    }
}

/// Serial, on demand. Only read local saved words, never start a transcription or a job.
actor TakeExcerpt {
    static let shared = TakeExcerpt()

    static func sentence(_ text: String) -> String? {
        let lines = text.prefix(4000).split(whereSeparator: { ".!?。！？\n".contains($0) })
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }
        // Skip short greetings, slates and repeated sound checks when a fuller sentence exists.
        guard let line = lines.first(where: { $0.count >= 24 && Set($0.lowercased().split(separator: " ")).count >= 5 })
                ?? lines.max(by: { $0.count < $1.count }) else { return nil }
        return line.count > 105 ? String(line.prefix(102)) + "…" : line
    }

    /// Prefer sentences that share topic words with other parts of the recording.
    /// Keep the speaker's words, without adding a network call for every card.
    static func summary(_ text: String) -> String? {
        let body = String(text.prefix(60000)).replacingOccurrences(
            of: #"(?m)^\[\d[\d:]*\]\s*[^:\n]{1,60}:\s*"#, with: "", options: .regularExpression)
        let ignored = Set("about after again also because before could first from going have hello here just know like more nobody okay really should sound tells test testing that them then there these they thing this those today want welcome were what when where which will with would your".split(separator: " "))
        var frequency: [Substring: Int] = [:]
        var choices: [(line: String, words: Set<Substring>)] = []
        for part in body.split(whereSeparator: { ".!?。！？\n".contains($0) }).prefix(500) {
            let line = part.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard line.count >= 20 else { continue }
            let words = Set(line.lowercased().split(whereSeparator: { !$0.isLetter })
                .filter { $0.count >= 4 && !ignored.contains($0) })
            guard words.count >= 2 else { continue }
            for word in words { frequency[word, default: 0] += 1 }
            choices.append((line, words))
        }
        let scores = choices.map { choice in
            choice.words.reduce(0) { $0 + (frequency[$1, default: 1] - 1) }
        }
        guard let best = scores.max(), let first = scores.firstIndex(of: best) else { return sentence(body) }
        let line = choices[first].line
        if let next = choices.indices.first(where: {
            $0 != first && scores[$0] > 0 && choices[$0].line.count + line.count <= 103 &&
                !choices[$0].words.subtracting(choices[first].words).isEmpty
        }) {
            return [first, next].sorted().map { choices[$0].line }.joined(separator: ". ")
        }
        return line.count > 105 ? String(line.prefix(102)) + "…" : line
    }

    func read(_ movie: URL, wav: URL?) -> String? {
        guard !Task.isCancelled else { return nil }
        if let meeting = try? Meeting.read(movie),
           let text = Self.sentence(meeting.summary) ?? Self.summary(meeting.transcript) { return text }
        guard let wav, let words = Transcript.saved(for: wav) else { return nil }
        return Self.summary(words.prefix(12000).map(\.text).joined(separator: " "))
    }
}

extension AppModel {
    func review(_ takes: [TakeItem], _ change: (inout TakeProgress) -> Void) {
        attempt { try library.review(takes, change: change) }
        footageRoom.use(library.takes)
        pickNone()
        footageRoom.pickNone()
    }
}

struct ReviewMenu: View {
    let model: AppModel
    let takes: [TakeItem]

    var body: some View {
        if takes.allSatisfy({ $0.stage != .done }) {
            Button("Editing") { model.review(takes) { $0.plan = .editing } }
            Button("No edit planned") { model.review(takes) { $0.plan = .noEdit } }
            Button("Automatic status") { model.review(takes) { $0.plan = nil } }
        }
        if takes.contains(where: { $0.progress.stack != nil }) {
            Button("Remove from stack") { model.review(takes) { $0.stack = nil } }
        }
        if takes.contains(where: { $0.progress.pinned == true }) {
            Button("Unpin") { model.review(takes) { $0.pinned = nil } }
        }
        if takes.contains(where: { $0.progress.pinned != true }) {
            Button("Pin") { model.review(takes) { $0.pinned = true } }
        }
        Button("Pick") { model.review(takes) { $0.rating = .pick } }
        Button("Pass") { model.review(takes) { $0.rating = .pass } }
        Button("Clear rating") { model.review(takes) { $0.rating = nil } }
        ForEach(Set(takes.flatMap { $0.progress.tags ?? [] }).sorted(), id: \.self) { tag in
            Button("Remove #\(tag)") { model.review(takes) { $0.toggleTag(tag, add: false) } }
        }
    }
}

struct ReviewSelection: View {
    let model: AppModel
    let takes: [TakeItem]
    @EnvironmentObject private var organizer: TakeOrganizer
    @State private var tag = ""

    var body: some View {
        PillMenu { GridProjectMenu(model: model, takes: takes) } face: { Text("Add to project") }
            .howTo("Organize takes, step by step")
        if takes.count > 1 {
            Button("Group") { organizer.ask(.project, takes) }.buttonStyle(.pill).help("Group in a new project")
            Button("Stack") { organizer.ask(.stack, takes) }.buttonStyle(.pill).help("Keep alternate recordings under one title")
        }
        PillMenu { ReviewMenu(model: model, takes: takes) } face: { Text("Mark") }
        TextField("Tag takes", text: $tag)
            .textFieldStyle(.roundedBorder).frame(width: 112)
            .onSubmit {
                let value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { return }
                model.review(takes) { $0.toggleTag(value, add: true) }
                tag = ""
            }.help("Press Return to tag selected takes")
    }
}

struct TakeReview: View {
    let model: AppModel
    let take: TakeItem
    var fallback: String? = nil
    @State private var excerpt: String?
    @State private var revision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 3) {
                Menu { ReviewMenu(model: model, takes: [take]) } label: {
                    HStack(spacing: 4) {
                        Circle().fill(color).frame(width: 7, height: 7)
                        Text(take.stage.rawValue).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                        Image(systemName: "chevron.down").font(.system(size: 8))
                    }
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    .accessibilityLabel("Status: \(take.stage.rawValue)").howTo("Review takes, step by step")
                Spacer(minLength: 0)
                rating(.pick, "Pick", "hand.thumbsup")
                rating(.pass, "Pass", "hand.thumbsdown")
            }
            Text(take.date.formatted(date: .abbreviated, time: .standard)).foregroundStyle(.quiet)
            let count = "\(take.cuts) \(take.cuts == 1 ? "cut" : "cuts")"
            Text(take.removedSeconds > 0 ? "\(count) · \(clockText(take.removedSeconds)) cut out" : count)
                .monospacedDigit()
            let line = excerpt ?? fallback ?? "No saved transcript yet"
            Text(line).foregroundStyle(excerpt == nil && fallback == nil ? Kit.quiet : .white)
                .lineLimit(2, reservesSpace: true).help(line)
            if let stack = take.progress.stack {
                Label(stack.title, systemImage: "square.stack").lineLimit(1).help(stack.title)
            }
            if let tags = take.progress.tags, !tags.isEmpty {
                Text(tags.map { "#" + $0 }.joined(separator: "  ")).foregroundStyle(Kit.amber).lineLimit(1)
            }
            if take.editedAt != nil || take.stage == .editing {
                Button("Resume edit") { model.pickNone(); model.openEditor(take) }.buttonStyle(.pill)
            }
        }.font(.kit(.small)).frame(maxWidth: .infinity, alignment: .leading)
        .onReceive(NotificationCenter.default.publisher(for: Meeting.excerptChanged).receive(on: RunLoop.main)) { note in
            if note.object as? URL == take.movie { revision &+= 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: Transcript.didSave).receive(on: RunLoop.main)) { note in
            if let wav = take.wav, note.object as? URL == wav { revision &+= 1 }
        }
        .task(id: "\(take.movie.path)|\(take.wav?.path ?? "")|\(revision)") {
            excerpt = nil
            let saved = await TakeExcerpt.shared.read(take.movie, wav: take.wav)
            if !Task.isCancelled { excerpt = saved }
        }
    }

    private var color: Color {
        switch take.stage {
        case .editing: Kit.amber
        case .edited, .done: Kit.green
        case .recorded: .cyan
        case .noEdit: Kit.quiet
        }
    }

    private func rating(_ value: TakeProgress.Rating, _ name: String, _ symbol: String) -> some View {
        let on = take.progress.rating == value
        return Button { model.review([take]) { $0.rating = on ? nil : value } } label: {
            Image(systemName: symbol + (on ? ".fill" : "")).font(.system(size: 13))
                .foregroundStyle(on ? (value == .pick ? Kit.green : Kit.amber) : Kit.quiet)
                .frame(width: 24, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityLabel(on ? "Clear \(name)" : name).help(on ? "Clear \(name)" : name)
    }
}
