import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Keys for a quick recording and presenter mode that work in any app: the ones the person picked, or ours.
struct SnippetKey: Equatable {
    enum Use: String, CaseIterable { case record, pause, marker, presenter, pen }

    /// The key itself, wherever it is on this keyboard.
    var code: Int
    var flags: NSEvent.ModifierFlags
    /// What is on it: R, F5, Space.
    var name: String

    static let real: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
    static func usual(_ use: Use) -> SnippetKey {
        switch use {
        case .record: .init(code: kVK_ANSI_R, flags: [.control, .option], name: "R")
        case .pause: .init(code: kVK_ANSI_P, flags: [.control, .option], name: "P")
        case .marker: .init(code: kVK_ANSI_M, flags: [.control, .option], name: "M")
        case .presenter: .init(code: kVK_ANSI_F, flags: [.control, .option], name: "F")
        case .pen: .init(code: kVK_ANSI_D, flags: [.control, .option], name: "D")
        }
    }

    static var record: SnippetKey { saved(.record) }
    static var pause: SnippetKey { saved(.pause) }
    static var marker: SnippetKey { saved(.marker) }
    static var presenter: SnippetKey { saved(.presenter) }
    static var pen: SnippetKey { saved(.pen) }

    static func saved(_ use: Use) -> SnippetKey {
        guard let d = UserDefaults.standard.dictionary(forKey: name(use)), let code = d["code"] as? Int, let flags = d["flags"] as? Int, let name = d["name"] as? String else { return usual(use) }
        return .init(code: code, flags: .init(rawValue: UInt(flags)), name: name)
    }

    func save(_ use: Use) {
        guard self != Self.usual(use) else { return UserDefaults.standard.removeObject(forKey: Self.name(use)) }
        UserDefaults.standard.set(["code": code, "flags": Int(flags.rawValue), "name": name], forKey: Self.name(use))
    }

    private static func name(_ use: Use) -> String {
        switch use {
        case .record: "snippetRecordKeys"
        case .pause: "snippetPauseKeys"
        case .marker: "markerKeys"
        case .presenter: "presenterKeys"
        case .pen: "snippetPenKeys"
        }
    }

    /// As macOS writes it.
    var shown: String {
        (flags.contains(.control) ? "\u{2303}" : "") + (flags.contains(.option) ? "\u{2325}" : "") + (flags.contains(.shift) ? "\u{21E7}" : "") + (flags.contains(.command) ? "\u{2318}" : "") + name
    }

    /// The same in words, for VoiceOver and tooltips.
    var spoken: String {
        [(NSEvent.ModifierFlags.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command")].filter { flags.contains($0.0) }.map { $0.1 + " " }.joined() + name
    }

    /// The same, for `RegisterEventHotKey`.
    var modifiers: Int {
        (flags.contains(.control) ? controlKey : 0) | (flags.contains(.option) ? optionKey : 0) | (flags.contains(.shift) ? shiftKey : 0) | (flags.contains(.command) ? cmdKey : 0)
    }

    /// Beside an item in a menu.
    var menuKey: String {
        if let n = Self.functionKeys.firstIndex(of: code) { return String(UnicodeScalar(UInt32(NSF1FunctionKey + n))!) }
        return name == "Space" ? " " : name.count == 1 ? name.lowercased() : ""
    }

    private static let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]

    enum Typed: Equatable { case key(SnippetKey), stop, no(String) }

    /// What was typed in the field. A plain letter would take that letter away from every app.
    static func typed(code: Int, flags all: NSEvent.ModifierFlags, characters: String?) -> Typed {
        let flags = all.intersection(real)
        if code == kVK_Escape, flags.isEmpty { return .stop }
        let name: String
        if let n = functionKeys.firstIndex(of: code) { name = "F\(n + 1)" } else if code == kVK_Space { name = "Space" } else {
            guard let c = characters?.uppercased(), c.count == 1, let u = c.unicodeScalars.first, !CharacterSet.controlCharacters.contains(u), !(0xF700...0xF8FF).contains(u.value), c != " " else { return .no("Use a letter, a number, Space or a function key.") }
            name = c
            // Shift alone is a capital letter.
            guard !flags.isDisjoint(with: [.command, .option, .control]) else { return .no("Add Control, Option or Command, so you can still type \(c) in other apps.") }
        }
        if name == "Space", flags.isDisjoint(with: [.command, .option, .control]) { return .no("Add Control, Option or Command, so you can still type a space in other apps.") }
        if flags == .command, ["C", "V", "X", "Z", "A", "Q", "W", "S", "Space"].contains(name) { return .no("\u{2318}\(name) is needed in every app. Add another key to it.") }
        return .key(.init(code: code, flags: flags, name: name))
    }
}

/// Shows the keys. Click it and type others.
struct SnippetKeyField: View {
    let use: SnippetKey.Use, title: String
    @State private var key: SnippetKey
    @State private var typing = false
    @State private var why: String?
    @State private var monitor: Any?

    init(_ use: SnippetKey.Use, _ title: String) {
        (self.use, self.title) = (use, title)
        _key = State(initialValue: .saved(use))
    }

    var body: some View {
        LabeledContent(title) {
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 8) {
                    if key != .usual(use), !typing { Button("Use \(SnippetKey.usual(use).shown)") { pick(.usual(use)) }.help("Back to the keys it came with.") }
                    Button { typing ? end() : begin() } label: { Text(typing ? "Type the new keys" : key.shown).monospacedDigit().frame(minWidth: 70) }
                        .buttonStyle(.pill(on: typing)).help(typing ? "Press the keys together. Esc keeps the old ones." : "Click, then press the keys you want, together.")
                        .accessibilityLabel(typing ? "Type the new keys" : "\(title): \(key.shown). Click to change.")
                }
                if let why { Text(why).font(.callout).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .onDisappear(perform: end)
        // Off to another app or window: the old keys work again.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in end() }
    }

    private func begin() {
        (typing, why) = (true, nil)
        SnippetModel.shared.windows.menu.rest(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let typed = SnippetKey.typed(code: Int(event.keyCode), flags: event.modifierFlags, characters: event.charactersIgnoringModifiers)
            MainActor.assumeIsolated {
                switch typed {
                case .stop: end()
                case .no(let text): why = text
                case .key(let new):
                    if others.contains(where: { $0.code == new.code && $0.flags == new.flags }) { why = "\(new.shown) is taken by another one here." } else { pick(new) }
                }
            }
            return nil
        }
    }

    private var others: [SnippetKey] { SnippetKey.Use.allCases.filter { $0 != use }.map(SnippetKey.saved) }

    private func pick(_ new: SnippetKey) {
        new.save(use)
        key = new
        why = nil
        end()
        SnippetModel.shared.windows.menu.rest(false)
    }

    private func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard typing else { return }
        typing = false
        SnippetModel.shared.windows.menu.rest(false)
    }
}
