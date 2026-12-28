import Call
import Foundation
import SwiftUI

/// The call's chat. Guests write to OpenCam, and it passes on what is for everyone. It is in no picture or sound. The room keeps it (`RoomsModel`), and a take keeps what was written while it ran (`ChatRecorder`).
@MainActor
final class ChatModel: ObservableObject {
    @Published private(set) var lines: [ChatLine] = []
    @Published private(set) var unread = 0
    /// Where the chat can be on screen: the Studio's panel, and the block while you present.
    enum Viewer { case studio, present }
    private var viewers: Set<Viewer> = []
    /// The main window is hidden, so what is in it reads nothing.
    var studioCovered = false { didSet { read() } }
    /// It's on screen, so what comes is read. Setting it is the Studio's.
    var isShown: Bool {
        get { viewers.contains(.present) || viewers.contains(.studio) && !studioCovered }
        set { shows(.studio, newValue) }
    }
    func shows(_ who: Viewer, _ on: Bool) {
        if on { viewers.insert(who) } else { viewers.remove(who) }
        read()
    }
    private func read() { if isShown, unread > 0 { unread = 0 } }
    /// Somebody wrote since this stream opened. What was said in the room before doesn't count.
    private(set) var said = false
    /// Which color each guest has, for the whole stream.
    private(set) var tints: [String: Int] = [:]
    /// Who is in the call now, in the order they came.
    var there: () -> [String] = { [] }
    /// A guest's color. nil: yours.
    func tint(_ guest: String?) -> Color { ChatTint.color(guest.flatMap { tints[$0] }) }
    /// A line was written, by you or a guest. The room keeps it.
    var onLine: (ChatLine) -> Void = { _ in }
    /// The same line, for the take that is running.
    var onTakeLine: (ChatLine) -> Void = { _ in }
    /// To the call's page.
    var send: (FromApp) -> Void = { _ in }

    private static let most = 500

    func clear() {
        lines = []
        unread = 0
        said = false
        tints = [:]
    }

    /// What was said in this room before.
    func show(_ before: [ChatLine]) {
        lines = Array(before.suffix(Self.most))
        for line in lines { if let from = line.from { tints = ChatTint.give([from], to: tints) } }
        unread = 0
        said = false
    }

    /// You wrote something. `to`: one guest, or everyone. false: there was nothing in it.
    func say(_ text: String, to guest: String? = nil, as name: String) -> Bool {
        guard let text = ChatLine.clean(text) else { return false }
        send(.chat(to: guest, but: nil, name: name, text: text))
        add(.init(from: nil, to: guest, name: name, text: text, only: guest != nil))
        return true
    }

    /// A guest wrote something.
    func got(_ text: String, from guest: String, name: String, only: Bool) {
        if !only { send(.chat(to: nil, but: guest, name: name, text: text)) }
        add(.init(from: guest, to: nil, name: name, text: text, only: only))
        if !isShown { unread += 1 }
    }

    private func add(_ line: ChatLine) {
        // Before the line, so it is drawn in its color.
        tints = ChatTint.give(there() + [line.from].compactMap { $0 }, to: tints)
        said = true
        lines.append(line)
        onLine(line)
        onTakeLine(line)
        if lines.count > Self.most { lines.removeFirst(lines.count - Self.most) }
    }
}

/// Each person's color in the chat, and the time beside their name. The Studio's panel and the block while you present use the same.
enum ChatTint {
    /// Clear on dark glass, and far from each other.
    static let guests: [Color] = [Color(hex: 0xff8f84), Color(hex: 0x6fd0ff), Color(hex: 0xffcf5c), Color(hex: 0x66e3a4),
                                  Color(hex: 0xc4a8ff), Color(hex: 0xff94d2), Color(hex: 0xb7e566), Color(hex: 0xffa552)]
    static let you = Color(hex: 0xc9d4ea)

    static func color(_ slot: Int?) -> Color { slot.map { guests[$0 % guests.count] } ?? you }

    /// `there`: who is in now, in the order they came. Who has a color keeps it, also after leaving and coming back.
    /// Somebody new gets one nobody had yet, else one that nobody who is there has.
    static func give(_ there: [String], to had: [String: Int]) -> [String: Int] {
        var now = had
        for id in there where now[id] == nil {
            let all = guests.indices, ever = Set(now.values), here = Set(there.compactMap { now[$0] })
            now[id] = all.first { !ever.contains($0) } ?? all.first { !here.contains($0) } ?? now.count % guests.count
        }
        return now
    }

    /// 16:20.
    static func clock(_ at: Date, in zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute], from: at)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
