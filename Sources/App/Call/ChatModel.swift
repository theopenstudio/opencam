import Call
import Foundation

/// The call's chat. Guests write to OpenCam, and it passes on what is for everyone. Nothing of it is recorded or saved.
@MainActor
final class ChatModel: ObservableObject {
    @Published private(set) var lines: [ChatLine] = []
    @Published private(set) var unread = 0
    /// It's on screen, so what comes is read.
    var isShown = false { didSet { if isShown { unread = 0 } } }
    /// To the call's page.
    var send: (FromApp) -> Void = { _ in }

    private static let most = 500

    func clear() {
        lines = []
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
        if lines.count > Self.most { lines.removeFirst(lines.count - Self.most) }
    }
}
