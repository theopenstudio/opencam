import AppKit
import Call
import SwiftUI

/// The floating chat, on its own glass: open, or a small ball that shows the last lines while the mouse is on it.
struct FloatingChatView: View {
    @ObservedObject var chat: FloatingChat
    @ObservedObject var lines: ChatModel
    @ObservedObject var call: CallModel
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            if chat.form == .open { open } else if chat.peeking { peek } else { ball }
        }
        .foregroundStyle(.white)
        .padding(Icy.shadow)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
        .animation(still ? nil : .easeOut(duration: 0.12), value: chat.peeking)
    }

    private var open: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Chat").font(.system(size: 12.5, weight: .semibold)).accessibilityAddTraits(.isHeader).allowsHitTesting(false)
                Spacer(minLength: 0)
                Button { chat.minimize() } label: { Image(systemName: "minus").font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.round(22)).focusable(false).help("Minimize Chat").accessibilityLabel("Minimize Chat")
            }
            .frame(height: 24)
            .background { ChatGrip.Host(chat: chat).padding(EdgeInsets(top: -12, leading: -12, bottom: -6, trailing: -12)).help("Drag to move the chat. Right-click for a corner, or to hide it.").accessibilityHidden(true) }
            ChatLines(chat: lines, name: { [weak call] in call?.name(of: $0) ?? "" }).frame(maxHeight: .infinity)
            // With one guest everyone is them.
            if call.guests.count > 1 {
                PillMenu {
                    Button("Everyone") { chat.to = nil }
                    ForEach(call.guests) { g in Button("Only \(call.name(of: g.id))") { chat.to = g.id } }
                } face: { Text(chat.one.map { "Only \(call.name(of: $0))" } ?? "Everyone").lineLimit(1) }
                    .buttonStyle(.pill).controlSize(.small).focusable(false).help("Who sees what you write.").accessibilityLabel("Who sees what you write")
            }
            ChatSay(chat: chat, words: call.guests.isEmpty ? "Once your guest is here" : "Message").frame(height: 18).padding(.horizontal, 11).frame(height: 32)
                .background(.white.opacity(0.13), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .icy(Kit.Corner.card + 4)
    }

    /// The last lines, and new ones as they come. A click opens it.
    private var peek: some View {
        ChatLines(chat: lines, name: { [weak call] in call?.name(of: $0) ?? "" }, last: 4)
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .icy(Kit.Corner.card + 4)
            .overlay { ChatGrip.Host(chat: chat).accessibilityHidden(true) }
            .accessibilityElement(children: .contain).accessibilityAction { chat.open() }
    }

    private var ball: some View {
        let new = lines.unread
        return Button { chat.open() } label: {
            Image(systemName: new > 0 ? "bubble.left.fill" : "bubble.left").font(.system(size: 18, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Circle())
        }
        .buttonStyle(.plain).focusable(false)
        .icy(ChatPlaces.ball.height / 2)
        .overlay(alignment: .topTrailing) { ChatCount(new: new).scaleEffect(1.25).offset(x: 1, y: -1) }
        .overlay { ChatGrip.Host(chat: chat).accessibilityHidden(true) }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel("Open Chat").accessibilityValue(ChatCount.says(new)).accessibilityAction { chat.open() }
    }
}

/// How many are new, in red on a corner. Nothing with none.
struct ChatCount: View {
    let new: Int
    static func says(_ new: Int) -> String { new == 0 ? "" : new == 1 ? "1 new message" : "\(new) new messages" }

    var body: some View {
        if new > 0 {
            Text(new > 99 ? "99+" : "\(new)").font(.system(size: 9, weight: .bold)).monospacedDigit().foregroundStyle(.white).fixedSize()
                .padding(.horizontal, 3).frame(minWidth: 13, minHeight: 13).background(Kit.stop, in: Capsule())
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The button for the chat in the Studio: opens it, and makes it small again. It counts only while the chat is hidden, as the small one does it itself.
struct ChatButton: View {
    @ObservedObject var floating: FloatingChat
    @ObservedObject var chat: ChatModel

    init(_ floating: FloatingChat) { (self.floating, chat) = (floating, floating.chat) }

    var body: some View {
        let open = floating.form == .open, new = floating.form == .away ? chat.unread : 0
        Button { floating.toggle() } label: { Image(systemName: open ? "bubble.left.fill" : "bubble.left") }
            .buttonStyle(.round).focusable(false)
            .overlay(alignment: .topTrailing) { ChatCount(new: new).offset(x: 2, y: -2) }
            .howTo("Chat", open ? "Minimize the chat." : "Open the chat. It floats over everything.")
            .accessibilityLabel(open ? "Minimize Chat" : "Open Chat").accessibilityValue(ChatCount.says(new))
    }
}

/// The one quiet line to write in. A click in it is what gives its window the keys.
final class ChatField: NSTextField {
    var onClick: () -> Void = {}

    /// The command keys that are writing's own.
    static func edit(_ field: NSTextField?, _ event: NSEvent) {
        guard let editor = field?.currentEditor() as? NSTextView else { return }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "x": editor.cut(nil)
        case "c": editor.copy(nil)
        case "v": editor.pasteAsPlainText(nil)
        case "a": editor.selectAll(nil)
        case "z": if event.modifierFlags.contains(.shift) { editor.undoManager?.redo() } else { editor.undoManager?.undo() }
        default: break
        }
    }

    init(_ words: String = "Message") {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 13)
        textColor = .white
        usesSingleLineMode = true
        lineBreakMode = .byTruncatingHead
        cell?.isScrollable = true
        hint(words)
    }

    func hint(_ words: String) {
        guard accessibilityLabel() != words else { return }
        placeholderAttributedString = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white.withAlphaComponent(0.85)])
        setAccessibilityLabel(words)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        onClick()
        super.mouseDown(with: event)
    }
    /// VoiceOver goes into it as a click does.
    override func accessibilityPerformPress() -> Bool { onClick(); return true }
}

/// The line to write in. AppKit's, so it takes keys only while it is typed in.
struct ChatSay: NSViewRepresentable {
    let chat: FloatingChat
    let words: String

    func makeCoordinator() -> Typing { Typing(chat) }

    func makeNSView(context: Context) -> ChatField {
        let field = ChatField(words)
        field.delegate = context.coordinator
        field.onClick = { [weak field] in
            if let field { (field.window?.contentView as? KeyContent)?.takeKeys(field) }
        }
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: ChatField, context: Context) {
        field.hint(words)
        if field.currentEditor() == nil, field.stringValue != chat.draft { field.stringValue = chat.draft }
    }

    @MainActor final class Typing: NSObject, NSTextFieldDelegate {
        private weak var chat: FloatingChat?
        init(_ chat: FloatingChat?) { self.chat = chat }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { chat?.draft = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.cancelOperation(_:)): (control.window?.contentView as? KeyContent)?.release()
            case #selector(NSResponder.insertNewline(_:)):
                // Not sent, it stays to be sent once somebody is there.
                if chat?.send(textView.string) == true {
                    textView.string = ""
                    (control as? NSTextField)?.stringValue = ""
                }
            default: return false
            }
            return true
        }
    }
}

/// What was said, the newest at the bottom. Words from outside are shown as they are, with only the addresses of web pages to click.
struct ChatLines: View {
    @ObservedObject var chat: ChatModel
    /// Whom a line of yours was only for.
    var name: (String) -> String = { _ in "" }
    /// At most this many, and nothing to scroll.
    var last: Int?

    var body: some View {
        if let last {
            // Whole messages only: the most that fit, and always the newest.
            ViewThatFits(in: .vertical) {
                ForEach((1...max(last, 1)).reversed(), id: \.self) { few in
                    VStack(alignment: .leading, spacing: 10) {
                        if chat.lines.isEmpty { empty }
                        ForEach(chat.lines.suffix(few)) { line($0, short: true) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .clipped()
        } else {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if chat.lines.isEmpty { empty }
                        ForEach(chat.lines) { line($0).id($0.id) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.bottom)
                .onChange(of: chat.lines.last?.id) { _, last in reader.scrollTo(last, anchor: .bottom) }
            }
        }
    }

    private var empty: some View { Text("Nothing yet. What you write here isn't in the recording.").font(.system(size: 12)).foregroundStyle(.white) }

    private func line(_ l: ChatLine, short: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // The color is in the dot: colored words can't be read on light glass.
                Circle().fill(chat.tint(l.from)).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(verbatim: l.from == nil ? "You" : l.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Text(verbatim: ChatTint.clock(l.at)).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(.white.opacity(0.95)).fixedSize()
                if l.only {
                    Text(verbatim: l.to.map { "only \(name($0))" } ?? "only you").font(.system(size: 10.5)).italic().foregroundStyle(.white.opacity(0.95)).lineLimit(1)
                }
            }
            Text(ChatLinks.styled(l.text)).font(.system(size: 13)).foregroundStyle(.white).tint(.white).lineLimit(short ? 2 : nil).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
