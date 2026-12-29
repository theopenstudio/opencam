import Call
import SwiftUI

/// The call's chat: what everyone wrote, and a box to write in, to everyone or to one guest.
struct ChatView: View {
    @ObservedObject var call: CallModel
    @ObservedObject var chat: ChatModel
    @State private var text = ""
    @State private var to: String?
    @FocusState private var typing: Bool

    /// Whoever it was for may have left.
    private var one: String? { to.flatMap { id in call.guests.contains { $0.id == id } ? id : nil } }
    private var open: Bool { call.phase == .on && call.state.room == .connected && !call.guests.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if chat.lines.isEmpty {
                            Text("Nothing yet. What you write here isn't in the recording.").font(.kit(.small)).foregroundStyle(.quiet)
                        }
                        ForEach(chat.lines) { line($0).id($0.id) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                }
                .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
                .onAppear { reader.scrollTo(chat.lines.last?.id, anchor: .bottom) }
                .onChange(of: chat.lines.last?.id) { _, last in reader.scrollTo(last, anchor: .bottom) }
            }
            box
        }
        .onAppear { chat.shows(.studio, true) }
        .onDisappear { chat.shows(.studio, false) }
    }

    private func line(_ l: ChatLine) -> some View {
        let own = l.from == nil
        return VStack(alignment: own ? .trailing : .leading, spacing: 3) {
            (Text(verbatim: head(l)).fontWeight(.semibold).foregroundStyle(chat.tint(l.from))
                + Text(verbatim: "  \(ChatTint.clock(l.at))").monospacedDigit().foregroundStyle(Kit.quiet))
                .font(.kit(.small)).lineLimit(1)
            Text(ChatLinks.styled(l.text)).font(.kit(.body)).tint(.white).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 8).plate(Kit.Corner.card)
        }
        .frame(maxWidth: .infinity, alignment: own ? .trailing : .leading)
        .padding(own ? .leading : .trailing, 28)
    }

    private func head(_ l: ChatLine) -> String {
        guard l.from == nil else { return l.only ? "\(l.name), only to you" : l.name }
        return l.to.map { "You, only to \(call.name(of: $0))" } ?? "You"
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: 8) {
            PillMenu {
                Button("Everyone") { to = nil }
                ForEach(call.guests) { g in Button("Only \(call.name(of: g.id))") { to = g.id } }
            } face: { Text(one.map { "Only \(call.name(of: $0))" } ?? "Everyone") }
                .fixedSize().howTo("Chat", "Who sees what you write.")
            HStack(spacing: 8) {
                TextField("", text: $text, prompt: Text(open ? "Write a message" : "Once your guest is here").foregroundStyle(Kit.quiet))
                    .textFieldStyle(.plain).focused($typing).onSubmit(send).kitField().accessibilityLabel("Write a message")
                Button("Send", action: send).disabled(!open || ChatLine.clean(text) == nil)
            }
        }
        .buttonStyle(.pill).focusable(false)
        .padding(.horizontal, 14).padding(.vertical, 12)
        // The recording keys work again.
        .onExitCommand { typing = false }
    }

    private func send() {
        if open, call.say(text, to: one) { text = "" }
        typing = true
    }
}
