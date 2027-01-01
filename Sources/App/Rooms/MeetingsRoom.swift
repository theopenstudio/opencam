import Agents
import Assist
import SwiftUI

struct MeetingsRoom: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: TakeLibrary
    @ObservedObject var book: MeetingBook
    @State private var selected: URL?
    @State private var query = ""

    private var takes: [TakeItem] { library.everyTake }

    var body: some View {
        VStack(alignment: .leading, spacing: Kit.gap) {
            HStack {
                RoomTitle("Meetings")
                Spacer()
                MeetingEntry(model: model)
                Menu("Add take") {
                    ForEach(takes.filter { book[$0.movie] == nil }) { take in
                        Button(take.title + " · " + take.date.formatted()) {
                            book.start(take.movie)
                            selected = take.movie
                            query = ""
                        }
                    }
                }.fixedSize().disabled(!takes.contains { book[$0.movie] == nil })
                AISettingsButton.gear(.cleanUp)
            }.tourStop(.meetingList).howTo("Meetings, step by step")
            let rows = takes.filter { take in
                guard let record = book[take.movie] else { return false }
                return query.isEmpty || ([take.title, record.notes, record.summary, record.transcript] + record.participants).contains { $0.localizedCaseInsensitiveContains(query) }
            }
            GeometryReader { geo in
                let narrow = geo.size.width < 680
                HStack(alignment: .top, spacing: Kit.gap) {
                    let chosen = rows.first { $0.movie == selected } ?? (narrow ? nil : rows.first)
                    if !narrow || chosen == nil {
                        VStack(alignment: .leading) {
                            TextField("Search meetings", text: $query).kitField("magnifyingglass")
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 6) {
                                    if rows.isEmpty {
                                        Text(query.isEmpty ? "New recordings appear here. Choose Add take for an older recording." : "No matching meetings")
                                            .foregroundStyle(.secondary).padding(10)
                                    }
                                    ForEach(rows) { take in
                                        Button { selected = take.movie } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                Text(take.title).font(.headline).lineLimit(2)
                                                Text(take.date.formatted()).foregroundStyle(.secondary)
                                                Text(book[take.movie]?.status ?? "").font(.caption).lineLimit(2)
                                            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                                .background(.primary.opacity(chosen?.movie == take.movie ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 10))
                                                .contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }.padding(12).glass().frame(width: narrow ? geo.size.width : min(300, geo.size.width * 0.32))
                    }
                    if let chosen, let record = book[chosen.movie] {
                        VStack(alignment: .leading) {
                            if narrow { Button("All meetings") { selected = nil }.buttonStyle(.pill) }
                            MeetingPage(book: book, take: chosen, record: record) { model.openEditor(chosen) }.id(chosen.movie)
                        }
                    }
                }

            }
        }
        .onAppear { model.offerTour(.meetings) }
        .onChange(of: takes.map(\.movie), initial: true) { book.load(takes.filter(\.hasMeeting).map(\.movie)) }
        .alert("Meeting unavailable", isPresented: Binding(get: { book.problem != nil }, set: { if !$0 { book.problem = nil } })) {
            Button("OK") { book.problem = nil }
        } message: { Text(book.problem ?? "") }
    }
}

struct MeetingPage: View {
    @ObservedObject var book: MeetingBook
    let take: TakeItem
    let record: Meeting
    var open: () -> Void
    @State var tab = "Summary"
    @State private var draft: String?
    @State private var consent: MeetingRoute?
    @AppStorage(MeetingRoute.key) private var allowed = ""
    @ObservedObject private var connections = AIConnections.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(take.title).font(.title2.bold()).lineLimit(2)
                Spacer()
                Button("Open take", action: open).buttonStyle(.pill)
            }
            Text(([take.date.formatted(), Home.time(take.length)] + record.participants).joined(separator: "  ·  ")).foregroundStyle(.secondary)
            KitTabs(tabs: [("Summary", "Summary", "text.alignleft"), ("Notes", "Notes", "note.text"),
                           ("Transcript", "Transcript", "captions.bubble"), ("Files", "Files", "folder")], picked: $tab)
            Divider()
            if tab == "Notes" {
                TextEditor(text: Binding(get: { draft ?? record.notes }, set: { draft = $0 }))
                    .font(.kit(.body)).scrollContentBackground(.hidden).padding(10).glass()
                    .accessibilityLabel("Meeting notes")
                Button("Save notes", action: save).buttonStyle(.pill).disabled(draft == nil)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch tab {
                        case "Transcript":
                            Text(record.transcript.isEmpty ? record.status : record.transcript).textSelection(.enabled)
                        case "Files":
                            ForEach(Meeting.assets(take.movie), id: \.self) { file in
                                Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                                    Label(file.lastPathComponent, systemImage: "folder")
                                }.buttonStyle(.plain).help("Reveal in Finder")
                            }
                        default:
                            KitLabel(record.provider.isEmpty ? "Meeting summary" : "Summary by " + record.provider)
                            Text(record.summary.isEmpty ? record.status : record.summary).textSelection(.enabled)
                            if !record.summary.isEmpty && record.status != "Ready" { Text(record.status).foregroundStyle(.secondary) }
                            privacy
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }.padding(20).glass()
        .task(id: draft) {
            guard draft != nil else { return }
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
            save()
        }
        .onDisappear(perform: save)
        .onChange(of: tab) { save() }
        .alert("Allow automatic summaries?", isPresented: Binding(get: { consent != nil }, set: { if !$0 { consent = nil } }), presenting: consent) { route in
            Button("Allow and summarize") {
                allowed = route.destination
                book.start(take.movie)
            }
            Button("Cancel", role: .cancel) {}
        } message: { route in
            Text("Send speaker names and spoken text from this and future meetings to \(route.destination)? Get permission from everyone first. Notes, chat, video and audio are excluded. You can turn this off here.")
        }
    }

    private func save() {
        guard let draft else { return }
        book.update(take.movie) { $0.notes = draft }
        if book[take.movie]?.notes == draft { self.draft = nil }
    }

    @ViewBuilder private var privacy: some View {
        Divider()
        if !allowed.isEmpty {
            Text("Automatic summaries allowed for " + allowed).font(.callout)
            Button("Turn off sharing") { allowed = "" }.buttonStyle(.pill)
        }
        if let route = book.route, route.engine.sendsText, allowed != route.destination {
            Button("Allow summaries with " + route.engine.name + "…") { consent = route }.buttonStyle(.pill)
        }
        HStack {
            Button("Refresh") { book.start(take.movie) }.buttonStyle(.pill).disabled(record.pending)
            AISettingsButton(page: .transcripts) { Text("Transcript settings") }.buttonStyle(.pill)
        }
    }
}

struct MeetingEntry: View {
    @ObservedObject var model: AppModel
    var compact = false

    var body: some View {
        let title = model.inPodcast ? "Invite people" : "Start meeting"
        Button { model.invite.open() } label: {
            HStack {
                Image(systemName: "person.2.badge.plus")
                if !compact { Text(title) }
            }
        }.buttonStyle(.pillMain).fixedSize().accessibilityLabel(title)
            .disabled(model.present.phase != .off)
            .howTo("Meetings, step by step", model.present.phase == .off ? "Copy a link or invite people by email." : "Exit Presenter mode to open invitations.")
    }
}
