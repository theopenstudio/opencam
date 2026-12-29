import AppKit
import SwiftUI

/// A script being edited in the panel.
@MainActor
final class ScriptDraft {
    /// nil for a new script.
    let file: ScriptFile?
    var text: String
    /// What it had when it was opened.
    private let first: String
    /// Where the cursor starts.
    let cursor: Int
    /// Recording was paused for this.
    var paused = false

    /// `text`: for a script with no file of its own, like an idea's.
    init(file: ScriptFile?, text words: String = "", lines: [String] = [], line: Int = 0) {
        self.file = file
        first = file?.text ?? words
        text = first
        cursor = Self.find(line, of: lines, in: text)
    }

    var changed: Bool { text != first }

    /// Where a line on screen starts in the file, which can have formatting in it.
    nonisolated static func find(_ line: Int, of lines: [String], in text: String) -> Int {
        let all = text as NSString
        var from = 0, place = 0
        for (i, one) in lines.enumerated() where i <= line {
            let rest = NSRange(location: from, length: all.length - from), words = one.split(separator: " ")
            for part in [one, words.prefix(3).joined(separator: " "), String(words.first ?? "")] where !part.isEmpty {
                let r = all.range(of: part, range: rest)
                guard r.location != NSNotFound else { continue }
                place = r.location
                from = NSMaxRange(r)
                break
            }
        }
        return place
    }
}

/// The text box in the script panel.
struct ScriptTextBox: NSViewRepresentable {
    let draft: ScriptDraft
    let size: CGFloat
    let done: (_ keep: Bool) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let view = ScriptTextView()
        view.done = done
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textColor = .white
        view.insertionPointColor = .white
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.textContainerInset = NSSize(width: 18, height: 16)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.delegate = context.coordinator
        view.string = draft.text
        view.setAccessibilityLabel("Script")
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = view
        view.frame.size = scroll.contentSize
        style(view)
        let at = min(draft.cursor, (draft.text as NSString).length)
        view.setSelectedRange(NSRange(location: at, length: 0))
        DispatchQueue.main.async {
            view.window?.makeFirstResponder(view)
            view.scrollRangeToVisible(NSRange(location: at, length: 0))
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let view = scroll.documentView as? NSTextView { style(view) }
    }

    private func style(_ view: NSTextView) {
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        if view.font != font { view.font = font }
    }

    func makeCoordinator() -> Coordinator { Coordinator(draft) }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        let draft: ScriptDraft
        init(_ draft: ScriptDraft) { self.draft = draft }
        func textDidChange(_ note: Notification) { if let view = note.object as? NSTextView { draft.text = view.string } }
    }
}

/// Esc goes back to how it was. Command Return, or clicking away, keeps it.
final class ScriptTextView: NSTextView {
    var done: ((Bool) -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, !hasMarkedText() { done?(false) } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.keyCode == 36 || event.keyCode == 76, event.modifierFlags.contains(.command) {
            done?(true)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { DispatchQueue.main.async { [done] in done?(true) } }
        return ok
    }
}

/// Above the script, at the side or over the picture: its name, and Follow Voice.
/// Makes some text smaller or larger.
struct TextSizeButtons: View {
    let help: String
    @Binding var size: Double
    let range: ClosedRange<Double>
    let smaller: () -> Void, larger: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: smaller) { Image(systemName: "textformat.size.smaller") }
                .disabled(size <= range.lowerBound).howTo(help, "Smaller text").accessibilityLabel("Smaller text")
            Button(action: larger) { Image(systemName: "textformat.size.larger") }
                .disabled(size >= range.upperBound).howTo(help, "Larger text").accessibilityLabel("Larger text")
        }
        .focusable(false)
        .fixedSize()
    }
}

struct PrompterHeader: View {
    let model: AppModel
    @ObservedObject var prompter: PrompterModel
    @ObservedObject var voice: VoiceFollower
    @ObservedObject var chat: ScriptChatModel
    @State private var title: String?

    init(model: AppModel, chat: ScriptChatModel? = nil) {
        self.model = model
        self.chat = chat ?? model.scriptChat
        prompter = model.prompter
        voice = model.voice
    }

    var body: some View {
        HStack(spacing: 8) {
            if prompter.draft != nil {
                Button("Done") { model.endScriptEdit(keep: true) }.focusable(false).howTo("Edit Script", "Saves the script. Cmd Return. Esc goes back to how it was.")
                Text(voice.isOn ? "Editing script, Follow Voice paused" : "Editing script")
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Kit.on, in: Capsule())
                Spacer(minLength: 0)
                textSize
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { nameAndPencil; textSize; keyV; follow }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) { nameAndPencil }
                        HStack(spacing: 8) { textSize; Spacer(minLength: 0); keyV; follow }
                    }
                    // In the smallest window there is no room for the key.
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) { nameAndPencil }
                        HStack(spacing: 4) { textSize; Spacer(minLength: 0); follow }
                    }
                }
            }
        }
        .buttonStyle(.pill).controlSize(.small)
        .padding(.horizontal, 14).padding(.vertical, 7)
        .frame(minHeight: 42)
    }

    @ViewBuilder private var nameAndPencil: some View {
        scriptMenu
        if let shown = prompter.script?.title { name(shown) }
        Spacer(minLength: 0)
        if prompter.script != nil {
            Button { model.editScript() } label: { Image(systemName: "pencil") }.focusable(false).howTo("Edit Script")
        }
        Button("Chat") { model.toggleScriptChat() }
            .buttonStyle(.pill(on: chat.isOpen && prompter.layout == .side)).fixedSize().focusable(false)
            .howTo(ScriptChatView.help, "Ask an AI about this script, or for a better line.")
            .accessibilityAddTraits(chat.isOpen && prompter.layout == .side ? .isSelected : [])
    }

    /// Every script action belongs to the script's own header, whether beside or over the picture.
    private var scriptMenu: some View {
        PillMenu {
            Button("New Script") { model.newScript() }.disabled(model.state != .idle)
            Button("Generate Script...") { model.generateScript() }.disabled(model.state != .idle)
            Button("Edit Script") { model.editScript() }
            Group {
                Button("Open Script...") { model.openScript() }
                RecentScriptsMenu(model: model, scripts: model.scripts)
                Button("Close Script") { model.closeScript() }.disabled(prompter.script == nil)
            }.disabled(model.state != .idle)
            Divider()
            Button("Back line") { model.back() }.disabled(prompter.script == nil)
            Menu("Lines per press") {
                Picker("Lines per press", selection: Binding(get: { model.markSettings.backLines }, set: { model.markSettings.backLines = $0 })) {
                    ForEach(1...10, id: \.self) { Text("\($0)").tag($0) }
                }.pickerStyle(.inline).labelsHidden()
            }
            Picker("Script position", selection: Binding(get: { prompter.layout }, set: { model.setScriptLayout($0) })) {
                Text("Beside the picture").tag(PrompterLayout.side)
                Text("Over the picture").tag(PrompterLayout.overlay)
                Text("Hide script").tag(PrompterLayout.hidden)
            }.pickerStyle(.inline).labelsHidden()
        } face: {
            Image(systemName: "text.alignleft")
            if prompter.script == nil { Text("Script") }
        }
        .fixedSize().focusable(false).accessibilityLabel("Script menu")
        .howTo("New Script", "Write, open or close a script to read from.")
        .tourStop(.script)
    }

    private var textSize: some View {
        TextSizeButtons(help: "Text size", size: $prompter.fontSize, range: PrompterModel.fontRange, smaller: prompter.smaller, larger: prompter.bigger)
    }

    private var keyV: some View { KeyCap("V") }

    private var follow: some View {
        Toggle("Follow Voice", isOn: Binding(get: { voice.isOn }, set: { if $0 != voice.isOn { voice.toggle() } }))
            .toggleStyle(.switch)
            .font(.system(size: 12.5, weight: .medium))
            .fixedSize()
            .focusable(false)
            .disabled(!voice.isAvailable)
            .howTo("Follow Voice", voice.isAvailable ? HelpCatalog.voiceTip
                  : "To use Follow Voice, allow OpenCam under Speech Recognition in System Settings.")
    }

    @ViewBuilder private func name(_ shown: String) -> some View {
        if title != nil {
            NameField(text: $title) { finish() }
        } else {
            Text(shown.isEmpty ? "Untitled script" : shown)
                .font(.system(size: 14, weight: .semibold)).lineLimit(1).foregroundStyle(.quiet)
                .contentShape(Rectangle())
                .onTapGesture { if model.canRenameScript { title = shown } }
                .howTo("Name a script")
        }
    }

    private func finish() {
        guard let new = title else { return }
        title = nil
        model.renameScript(new)
    }
}
