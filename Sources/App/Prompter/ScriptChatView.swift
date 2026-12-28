import AppKit
import Assist
import SwiftUI

/// The chat about a script. It takes what it needs from outside, so it can sit in any room next to a script.
struct ScriptChatView: View {
    @ObservedObject var chat: ScriptChatModel
    /// The Pause button the room already has.
    var pause: () -> Void
    /// Where it is a panel of its own, and closes by itself.
    var close: (() -> Void)?
    @Environment(\.tile) private var tile
    @ObservedObject private var connections = AIConnections.shared
    @FocusState private var typing: Bool
    @State private var clicks: Any?

    static let help = "Chat about your script"

    var body: some View {
        VStack(spacing: 0) {
            head
            lines
            foot
        }
        .controlSize(.small).buttonStyle(.pill)
        .onAppear {
            if chat.wantsTyping { chat.wantsTyping = false; typing = true }
            // A click anywhere else gives the recording keys back.
            clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                let hit = event.window?.contentView.flatMap { $0.hitTest($0.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow) }
                if !(hit is NSText || hit is NSTextField) { typing = false }
                return event
            }
        }
        .onDisappear { if let clicks { NSEvent.removeMonitor(clicks) } }
        .onChange(of: chat.block) { _, now in if now != nil { typing = false } }
    }

    private var inEditor: Bool { chat.place == .editor }
    private var howTo: String { inEditor ? EditorChat.help : Self.help }
    /// A low panel: what was said gets the room.
    private var low: Bool { tile.height < 260 }

    private var head: some View {
        HStack(spacing: 8) {
            Text("Chat").font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
            // The script isn't beside it here, so its name is.
            if inEditor, let title = chat.script?.title, chat.kind != .said, !title.isEmpty { Text(verbatim: title).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).truncationMode(.tail).help(title) }
            // The reason is at the start of the chat, which may be scrolled away.
            if let about { Text("Read only").font(.kit(.small)).foregroundStyle(.quiet).fixedSize().help(about) }
            Spacer(minLength: 0)
            Menu {
                Button("Clear chat") { chat.clear() }.disabled(chat.chat.lines.isEmpty)
                Button("Bring back the cleared chat") { chat.bringBack() }.disabled(!chat.hasCleared || chat.working)
                Button("Older versions of this script") { if let folder = chat.versions { NSWorkspace.shared.open(folder) } }.disabled(!chat.hasVersions)
                Divider()
                Button("How to") { AppModel.shared.explain(howTo) }
                AISettingsButton(page: .scripts) { Text("Settings...") }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.round(24)).menuIndicator(.hidden).fixedSize().focusable(false)
                .howTo(howTo, "Clear the chat, bring it back, or find older versions of the script.").accessibilityLabel("Chat menu")
            if let close { Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.round(24)).focusable(false).help("Closes the chat. It is kept.").accessibilityLabel("Close") }
        }
        .padding(.horizontal, 14).padding(.top, inEditor ? 12 : 8).padding(.bottom, low ? 0 : 4)
    }

    // MARK: What was said

    private var lines: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let about { Text(about).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
                    if chat.chat.lines.isEmpty, chat.block != .noScript { empty }
                    ForEach(chat.chat.lines) { line($0).id($0.id) }
                    if chat.working {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Thinking...").font(.kit(.small)).foregroundStyle(.quiet)
                            Button("Stop") { chat.stop() }.focusable(false)
                        }
                    }
                    if chat.problem != nil || chat.unanswered { trouble }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 6)
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
            .onAppear { reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.chat.lines.last?.id) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.working) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.problem) { _, now in if now != nil { reader.scrollTo("end", anchor: .bottom) } }
        }
        .frame(maxHeight: .infinity)
    }

    /// What it is about, when that isn't a script that can be changed.
    private var about: String? {
        switch chat.kind {
        case .script: return nil
        case .recorded: return "This script's file isn't here, so the chat is about the lines you recorded with. They stay as they are."
        case .said: return "This take has no script, so the chat is about what you say in it."
        }
    }

    private var start: String {
        if chat.kind == .said { return "Ask what is unclear, or how to say something better next time." }
        if chat.kind == .recorded { return "Ask about the script, or for a better line for next time." }
        return inEditor ? "Ask about this take's script, or for a better line. Use this changes the script, never the video." : "Ask about your script, or ask for a better line. Nothing changes until you click Use this."
    }

    @ViewBuilder private var empty: some View {
        Text(start)
            .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
        if chat.hasCleared {
            HStack(spacing: 8) {
                Text("Chat cleared.").font(.kit(.small)).foregroundStyle(.quiet)
                Button("Bring it back") { chat.bringBack() }.focusable(false)
            }
        }
        if chat.libraryMissing {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your content library can't be found, so your own instructions are not used.")
                    .font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                AISettingsButton(page: .scripts) { Text("Settings") }.focusable(false)
            }
        }
    }

    @ViewBuilder private func line(_ l: ScriptChat.Line) -> some View {
        if l.who == .person {
            Text(verbatim: l.text).font(.kit(.body)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 8).plate(Kit.Corner.card)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 28)
                .accessibilityLabel("You: \(l.text)")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if !l.text.isEmpty { Text(verbatim: l.text).font(.kit(.body)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                ForEach(l.suggestions) { ScriptSuggestion(chat: chat, one: $0) }
                if l.missed > 0 {
                    Text(l.missed == 1 ? "One suggestion was left out, because its lines are not in your script." : "\(l.missed) suggestions were left out, because their lines are not in your script.")
                        .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var trouble: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chat.problem ?? "This question has no answer yet.")
                .font(.kit(.small)).foregroundStyle(chat.problem == nil ? Kit.quiet : Kit.amber).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if chat.unanswered, chat.block == nil { Button("Ask again") { chat.askAgain() }.focusable(false) }
        }
    }

    // MARK: The box, or why there is none

    @ViewBuilder private var foot: some View {
        Group {
            switch chat.block {
            case .rolling: blocked("The camera is rolling. Pause to use the chat.") { Button("Pause", action: pause).focusable(false).howTo("Pause, Resume") }
            case .saving: blocked("The take is being saved.") { EmptyView() }
            case .noScript: blocked(inEditor ? "This take has no script and no transcript, so there is nothing to ask about." : "Open or write a script first, then ask about it here.") { EmptyView() }
            case .noAI: blocked("The chat needs Claude or ChatGPT.") { AISettingsButton(page: .connections) { Text("Settings") }.focusable(false) }
            case nil: box
            }
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, low ? 10 : 12)
    }

    private func blocked(_ why: String, @ViewBuilder _ button: () -> some View) -> some View {
        HStack(spacing: 10) {
            Text(why).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            button()
        }
        .frame(minHeight: 28)
    }

    private var box: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("", text: $chat.message, prompt: Text(chat.kind == .said ? "Ask about this take" : "Ask about your script").foregroundStyle(Kit.quiet), axis: .vertical)
                .lineLimit(1...(low ? 2 : 5)).textFieldStyle(.kitBox).font(.kit(.body)).focused($typing).onSubmit(send).accessibilityLabel("Ask about your script")
                .onExitCommand { typing = false }
            Button("Send", action: send).focusable(false).padding(.bottom, 2)
                .disabled(chat.working || chat.message.allSatisfy(\.isWhitespace))
        }
    }

    private func send() {
        chat.send()
        typing = true
    }
}

/// Old lines, new lines, and what to do with them.
private struct ScriptSuggestion: View {
    @ObservedObject var chat: ScriptChatModel
    let one: ScriptChat.Suggestion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            part("Old", one.old, strong: false)
            part("New", one.new.isEmpty ? ["These lines are taken out."] : one.new, strong: true)
            if chat.kind != .script {
                if one.state == .used { Label("In your script", systemImage: "checkmark").font(.kit(.small)).foregroundStyle(Kit.green) }
            } else { choices }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Kit.Corner.card)
        .accessibilityElement(children: .contain).accessibilityLabel("Suggestion")
    }

    @ViewBuilder private var choices: some View {
        if let why = chat.why[one.id] ?? cant {
            Text(why).font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
        }
        // The note is beside the buttons where it fits: a low panel has few lines.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons; note }
            VStack(alignment: .leading, spacing: 8) { buttons; note }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            switch one.state {
            case .open:
                Button("Use this") { chat.use(one.id) }.buttonStyle(.pillMain).disabled(!chat.canChange || cant != nil).howTo(ScriptChatView.help, "Puts the new lines in your script. Undo takes them out again.")
                Button("Leave it") { chat.leave(one.id) }.disabled(!chat.canChange).howTo(ScriptChatView.help, "Keeps your script as it is.")
            case .used:
                Label("In your script", systemImage: "checkmark").font(.kit(.small)).foregroundStyle(Kit.green)
                Button("Undo") { chat.undo(one.id) }.disabled(!chat.canChange).howTo(ScriptChatView.help, "Puts the old lines back.")
            case .left:
                Text("Left as it was").font(.kit(.small)).foregroundStyle(.quiet)
                Button("Use this") { chat.use(one.id) }.disabled(!chat.canChange || cant != nil).howTo(ScriptChatView.help, "Puts the new lines in your script. Undo takes them out again.")
            }
        }
        .focusable(false).fixedSize()
    }

    /// In the editor it could be about the video.
    @ViewBuilder private var note: some View {
        if chat.place == .editor { Text(one.state == .used ? "The video stays as it is." : "Changes the script, not the video.").font(.kit(.small)).foregroundStyle(.quiet) }
    }

    /// Why it doesn't fit the script as it is now.
    private var cant: String? {
        guard one.state != .used else { return nil }
        switch chat.places(one) {
        case 0: return "The old lines are not in your script any more."
        case 1: return nil
        default: return "The old lines are in your script more than once. Ask again, and say which."
        }
    }

    private func part(_ name: String, _ lines: [String], strong: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            KitLabel(name)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text).font(.kit(.body)).fontWeight(strong ? .semibold : .regular).foregroundStyle(strong ? Color.white : .quiet)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A script with its chat: beside it when there is room, else under it.
struct ScriptWithChat<Script: View>: View {
    @ObservedObject var chat: ScriptChatModel
    let pause: () -> Void
    @ViewBuilder let script: Script

    static var beside: Double { 620 }

    var body: some View {
        if chat.isOpen {
            GeometryReader { geo in
                let wide = geo.size.width >= Self.beside
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    script.frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(.white.opacity(0.14)).frame(width: wide ? 1 : nil, height: wide ? nil : 1)
                    ScriptChatView(chat: chat, pause: pause)
                        .frame(width: wide ? min(400, geo.size.width * 0.42) : nil, height: wide ? nil : geo.size.height * 0.55)
                }
            }
        } else {
            script
        }
    }
}
