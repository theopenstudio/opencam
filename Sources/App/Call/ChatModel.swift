import Call
import Foundation

/// The call's chat. Guests write to OpenCam, and it passes on what is for everyone. It is in no picture or sound. The room keeps it (`RoomsModel`), and a take keeps what was written while it ran (`ChatRecorder`).
@MainActor
final class ChatModel: ObservableObject {
    @Published private(set) var lines: [ChatLine] = []
    @Published private(set) var unread = 0
    /// It's on screen, so what comes is read.
    var isShown = false { didSet { if isShown { unread = 0 } } }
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
    }

    /// What was said in this room before.
    func show(_ before: [ChatLine]) {
        lines = Array(before.suffix(Self.most))
        unread = 0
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
        lines.append(line)
        onLine(line)
        onTakeLine(line)
        if lines.count > Self.most { lines.removeFirst(lines.count - Self.most) }
    }
}
