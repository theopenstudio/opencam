import Agents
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

    func read(_ movie: URL, wav: URL?) -> String? {
        guard !Task.isCancelled else { return nil }
        if let meeting = try? Meeting.read(movie),
           let text = Self.sentence(meeting.summary) ?? Self.sentence(meeting.transcript) { return text }
        guard let wav, let words = Transcript.saved(for: wav) else { return nil }
        return Self.sentence(words.prefix(500).map(\.text).joined(separator: " "))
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
        .task(id: take.id) {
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
