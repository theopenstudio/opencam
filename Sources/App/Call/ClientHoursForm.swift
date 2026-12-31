import Call
import SwiftUI

struct ClientHoursForm: View {
    @ObservedObject var rooms: RoomsModel
    let invite: StreamInvite
    let editing: RoomsModel.Listed?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var weekday = 2
    @State private var start = 540
    @State private var end = 600
    @State private var zone = TimeZone.current.identifier
    @State private var expiry = Date().addingTimeInterval(90 * 86400)
    @State private var issue = ""

    private func time(_ title: String, _ value: Binding<Int>, last: Int) -> some View {
        Picker(title, selection: value) {
            ForEach(Array(stride(from: 0, through: last, by: 15)), id: \.self) { m in
                Text(String(format: "%02d:%02d", m / 60, m % 60)).tag(m)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            KitLabel("Client hours")
            if let editing { Text(editing.name) }
            else { TextField("Client room name", text: $name).kitField("calendar") }
            Picker("Every", selection: $weekday) {
                ForEach(1...7, id: \.self) { day in Text(Calendar(identifier: .gregorian).weekdaySymbols[day - 1]).tag(day) }
            }
            HStack { time("From", $start, last: 1425); time("Until", $end, last: 1440) }
            Picker("Time zone", selection: $zone) {
                ForEach(Array(Set(TimeZone.knownTimeZoneIdentifiers + ["UTC"])).sorted(), id: \.self) { Text($0).tag($0) }
            }
            DatePicker("Link expires", selection: $expiry, in: Date()...)
                .environment(\.timeZone, TimeZone(identifier: zone) ?? .current)
            Text("You must be in the room. Hours limit entry only. The link lasts at most one year. Saving replaces any previous link.")
                .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            if !issue.isEmpty { Text(issue).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(.pill)
                Spacer()
                Button(editing == nil ? "Create client room" : "Replace link") {
                    do {
                        let hours = ClientHours(weekday: weekday, start: start, end: end, zone: zone, expires: Int(expiry.timeIntervalSince1970))
                        let id = try rooms.saveHours(hours, name: name, editing: editing?.id)
                        dismiss()
                        invite.open(room: id)
                    } catch { issue = error.localizedDescription }
                }.buttonStyle(.pillMain).disabled(start >= end || (editing == nil && name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .padding(22).frame(width: 400).howTo("Client hours, step by step")
        .onAppear {
            guard let h = editing?.room.hours else { return }
            (weekday, start, end, zone) = (h.weekday, h.start, h.end, h.zone)
            if Double(h.expires) > Date().timeIntervalSince1970 { expiry = Date(timeIntervalSince1970: Double(h.expires)) }
        }
    }
}
