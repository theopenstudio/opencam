import Call
import SwiftUI

/// Recent addresses come only from email invitations in saved room history.
enum RecentInviteEmails {
    struct Entry: Equatable, Identifiable {
        var id: String { email }
        var email: String
        var name: String
        var invited: Date
    }

    @MainActor
    static func history(_ rooms: [RoomsModel.Listed]) -> [Entry] {
        var newest: [String: Entry] = [:]
        for listed in rooms {
            let room = listed.room
            for person in room.people ?? [] {
                guard person.off == nil, let invited = person.invited, let email = GuestEmail.clean(person.email) else { continue }
                keep(Entry(email: email, name: person.name, invited: invited), in: &newest)
            }
            for invite in room.invites {
                guard invite.ended == nil, let email = GuestEmail.clean(invite.email) else { continue }
                keep(Entry(email: email, name: invite.name, invited: invite.sent), in: &newest)
            }
        }
        return newest.values.sorted {
            $0.invited == $1.invited ? $0.email.localizedCaseInsensitiveCompare($1.email) == .orderedAscending : $0.invited > $1.invited
        }
    }

    private static func keep(_ entry: Entry, in newest: inout [String: Entry]) {
        if (newest[entry.email]?.invited ?? .distantPast) < entry.invited { newest[entry.email] = entry }
    }

    static func query(in text: String) -> String {
        String(text.reversed().prefix { !$0.isWhitespace && $0 != "," && $0 != ";" }.reversed())
    }

    static func matches(_ entries: [Entry], text: String, limit: Int = 5) -> [Entry] {
        let query = query(in: text).lowercased()
        let alreadyTyped = Set(text.split { $0.isWhitespace || $0 == "," || $0 == ";" }.compactMap { GuestEmail.clean(String($0)) })
        return entries.filter { entry in
            !alreadyTyped.contains(entry.email) &&
            (query.isEmpty || entry.email.localizedCaseInsensitiveContains(query) || entry.name.localizedCaseInsensitiveContains(query))
        }.prefix(limit).map { $0 }
    }

    /// Replaces the final typed token and leaves the field ready for another recipient.
    static func choosing(_ email: String, in text: String) -> String {
        let prefix: String
        if let separator = text.lastIndex(where: { $0.isWhitespace || $0 == "," || $0 == ";" }) {
            prefix = String(text[...separator])
        } else {
            prefix = ""
        }
        return prefix + email + ", "
    }
}

/// Keep the list inside the form so its buttons stay clickable in scrolling panels.
struct RecentInviteEmailField<Field: Hashable>: View {
    @Binding var text: String
    let rooms: RoomsModel
    let placeholder: String
    let accessibilityLabel: String
    let focusValue: Field
    var onSubmit: (() -> Void)?
    @FocusState.Binding private var focus: Field?

    @State private var showing = false
    @State private var suppressNextChange = false

    init(text: Binding<String>, rooms: RoomsModel, placeholder: String, accessibilityLabel: String,
         focus: FocusState<Field?>.Binding, focusValue: Field, onSubmit: (() -> Void)? = nil) {
        self._text = text
        self.rooms = rooms
        self.placeholder = placeholder
        self.accessibilityLabel = accessibilityLabel
        self._focus = focus
        self.focusValue = focusValue
        self.onSubmit = onSubmit
    }

    private var focused: Bool { focus == focusValue }

    private var suggestions: [RecentInviteEmails.Entry] {
        RecentInviteEmails.matches(RecentInviteEmails.history(rooms.all), text: text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                TextField(placeholder, text: $text)
                    .kitField("envelope")
                    .accessibilityLabel(accessibilityLabel)
                    .focused($focus, equals: focusValue)
                    .onSubmit { onSubmit?(); showing = false }
                    .onChange(of: text) { _, _ in
                        if suppressNextChange { suppressNextChange = false; return }
                        showing = focused && !suggestions.isEmpty
                    }
                    .onChange(of: focus) { _, value in showing = value == focusValue && !suggestions.isEmpty }
                    .simultaneousGesture(TapGesture().onEnded { showing = !suggestions.isEmpty })
                if !suggestions.isEmpty {
                    Button { showing.toggle() } label: { Image(systemName: "person.crop.circle.badge.clock") }
                        .buttonStyle(.pill).focusable(false).help("Recent invitees").accessibilityLabel("Recent invitees")
                }
            }
            if showing && !suggestions.isEmpty {
                ForEach(suggestions) { entry in
                    Button {
                        suppressNextChange = true
                        text = RecentInviteEmails.choosing(entry.email, in: text)
                        showing = false
                    } label: {
                        HStack {
                            Text(entry.name.isEmpty ? entry.email : entry.name + " · " + entry.email)
                                .font(.kit(.small)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Image(systemName: "plus")
                        }.contentShape(Rectangle())
                    }.buttonStyle(.pill).focusable(false).help(entry.email)
                }
            }
        }
    }
}
