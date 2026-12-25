import Call
import Foundation
import SwiftUI

/// What happened in a room, in words. The list itself is in the room's file (`CallRoom.Event`).
enum SessionLog {
    struct Day: Identifiable, Equatable {
        let id: Date
        var lines: [Line]
    }

    struct Line: Identifiable, Equatable {
        let id: Int
        let at: Date
        let text: String
        /// Something to look at.
        let care: Bool
    }

    /// By day, the newest day first. In a day it reads from the top.
    static func days(_ room: CallRoom, take: (String) -> String, calendar: Calendar = .current) -> [Day] {
        var out: [Day] = []
        for (n, one) in (room.events ?? []).enumerated() {
            let day = calendar.startOfDay(for: one.at), line = Line(id: n, at: one.at, text: words(one, in: room, take: take), care: ["weak", "missing"].contains(one.kind))
            if let i = out.firstIndex(where: { $0.id == day }) { out[i].lines.append(line) } else { out.append(Day(id: day, lines: [line])) }
        }
        return out.sorted { $0.id > $1.id }
    }

    /// `take` gives a take's title from its name.
    static func words(_ one: CallRoom.Event, in room: CallRoom, take title: (String) -> String) -> String {
        let who = one.name ?? one.who.flatMap { room.invite($0)?.label ?? room.guest($0)?.label } ?? "Your guest"
        let take = one.take.map(title) ?? "a take"
        // A newer OpenCam wrote something this one doesn't know.
        guard let kind = CallRoom.Event.Kind(rawValue: one.kind) else { return one.kind.replacingOccurrences(of: "_", with: " ").capitalized }
        switch kind {
        case .entered: return "You entered the room"
        case .exited: return "You left the room"
        case .closed: return "You closed the room"
        case .asked: return "\(who) asked to come in"
        case .letIn: return "You let \(who) in"
        case .turnedAway:
            switch one.why.flatMap(CallRoom.Event.Why.init) {
            case .email: return "\(who) was turned away: not the email you invited"
            case .link: return "\(who) was turned away: their link has ended"
            default: return "You turned \(who) away"
            }
        case .joined: return "\(who) joined"
        case .left: return "\(who) left"
        case .removed: return "You took \(who) out"
        case .reconnected: return one.who == nil ? "Your connection dropped and came back" : "\(who) came back"
        case .weak: return "\(who)'s connection was weak"
        case .record: return "Recording started: \(take)"
        case .pause: return "Recording paused"
        case .resume: return "Recording resumed"
        case .stop: return one.why == CallRoom.Event.Why.thrown.rawValue ? "Recording thrown away" : "Recording stopped: \(take)"
        case .screenOn: return "You shared your screen"
        case .screenOff: return "You stopped sharing your screen"
        case .arrived: return "All of \(who)'s own recording is here, for \(take)"
        case .missing: return "Some of \(who)'s own recording had not arrived, for \(take)"
        }
    }
}

struct SessionLogSheets: View {
    @ObservedObject var model: AppModel
    @ObservedObject var rooms: RoomsModel

    var body: some View {
        Color.clear.sheet(isPresented: Binding(get: { rooms.logOf.flatMap(rooms.find) != nil }, set: { if !$0 { rooms.logOf = nil } })) {
            if let one = rooms.logOf.flatMap(rooms.find) { SessionLogSheet(model: model, one: one).kitSheet() }
        }
    }
}

struct SessionLogSheet: View {
    @ObservedObject var model: AppModel
    let one: RoomsModel.Listed

    var body: some View {
        let days = SessionLog.days(one.room) { name in model.library.takes.first { $0.name == name }?.title ?? name }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Session log").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text("What happened in \(one.name).").font(.callout).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            if days.isEmpty {
                Text("Nothing yet. It starts when you enter the room.").foregroundStyle(.quiet).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ViewThatFits(in: .vertical) {
                    list(days)
                    ScrollView { list(days) }.scrollIndicators(.never)
                }
                .frame(maxHeight: TracksSheet.tall(in: Double(model.window?.frame.height ?? 800)))
            }
            KitLine()
            HStack {
                HelpLink(entry: "Session log", model: model)
                Spacer()
                Button("Done") { model.rooms.logOf = nil }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20).frame(width: 520)
    }

    private func list(_ days: [SessionLog.Day]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(days) { day in
                VStack(alignment: .leading, spacing: 6) {
                    KitLabel(day.id.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    ForEach(day.lines) { line($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ one: SessionLog.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(one.at.formatted(date: .omitted, time: .standard)).monospacedDigit().foregroundStyle(.quiet).frame(width: 92, alignment: .trailing)
            Text(one.text).foregroundStyle(one.care ? Kit.amber : .white).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .font(.kit(.body)).accessibilityElement(children: .combine)
    }
}
