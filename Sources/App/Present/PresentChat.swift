import AppKit
import Call
import SwiftUI

// The chat you can see and write in while you present. It opens from the pill, in the pill's own window.

extension PresentModel {
    var chatUp: Bool { isOn && inStream() && pillOpen == .chat }

    /// What waits for you while the chat is closed.
    var chatNew: Int { inStream() && !chatUp ? app.call.chat.unread : 0 }

    func showChat(_ on: Bool) {
        if on { setOpen(.chat) } else if pillOpen == .chat { setOpen(.none) }
    }

    /// A line was written. With the chat closed, what a guest wrote is said by the pill for a moment.
    func chatChanged() {
        if let last = app.call.chat.lines.last, last.id != seenLine {
            seenLine = last.id
            if let from = last.from, app.call.chat.said, inStream(), !chatUp { say(.message(from: from, name: last.name, text: last.text)) }
        }
        windows.sync()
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
        placeholderAttributedString = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white.withAlphaComponent(0.85)])
        setAccessibilityLabel(words)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        onClick()
        super.mouseDown(with: event)
    }
}

/// The line to write in, in the chat. AppKit's, so it takes keys only while it is typed in.
struct PresentSay: NSViewRepresentable {
    var model: PresentModel?

    func makeCoordinator() -> Typing { Typing(model) }

    func makeNSView(context: Context) -> ChatField {
        let field = ChatField()
        field.delegate = context.coordinator
        field.onClick = { [weak field] in
            if let field { (field.window?.contentView as? DropContent)?.takeKeys(field) }
        }
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: ChatField, context: Context) {
        if field.currentEditor() == nil, let text = model?.chatText, field.stringValue != text { field.stringValue = text }
    }

    @MainActor final class Typing: NSObject, NSTextFieldDelegate {
        private weak var model: PresentModel?
        init(_ model: PresentModel?) { self.model = model }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { model?.chatText = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.cancelOperation(_:)): model?.windows.releaseKeys()
            case #selector(NSResponder.insertNewline(_:)):
                // Not sent, it stays to be sent once somebody is there.
                if model?.say(textView.string) == true {
                    model?.chatText = ""
                    textView.string = ""
                    (control as? NSTextField)?.stringValue = ""
                }
            default: return false
            }
            return true
        }
    }
}

/// The chat in its block: its name and a way to close it, what was said, and the line to write in.
struct PresentChatBox: View {
    let chat: ChatModel
    var model: PresentModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chat").font(.system(size: 12.5, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { model?.showChat(false) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.round(22)).focusable(false).help("Hide Chat").accessibilityLabel("Hide Chat")
            }
            PresentChatLines(chat: chat, name: { [weak model] in model?.app.call.name(of: $0) ?? "" })
                .frame(maxHeight: .infinity)
            PresentSay(model: model).frame(height: 18).padding(.horizontal, 11).frame(height: 32)
                .background(.white.opacity(0.13), in: Capsule()).overlay(Capsule().strokeBorder(Kit.line).allowsHitTesting(false))
        }
        .padding(12)
    }
}

/// What was said, the newest at the bottom. Words from outside are shown as they are, with only the addresses of web pages to click.
struct PresentChatLines: View {
    @ObservedObject var chat: ChatModel
    /// Whom a line of yours was only for.
    var name: (String) -> String = { _ in "" }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if chat.lines.isEmpty { Text("Nothing yet. What you write here isn't in the recording.").font(.system(size: 12)).foregroundStyle(.white) }
                    ForEach(chat.lines) { line($0).id($0.id) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.bottom)
            .onChange(of: chat.lines.last?.id) { _, last in reader.scrollTo(last, anchor: .bottom) }
        }
    }

    private func line(_ l: ChatLine) -> some View {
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
            Text(ChatLinks.styled(l.text)).font(.system(size: 13)).foregroundStyle(.white).tint(.white).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
