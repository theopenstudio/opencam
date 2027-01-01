import AppKit
import Capture
import Document
import SwiftUI

/// What a click in the menu does.
enum HideAction: Equatable {
    case hide(HiddenApp), show(HiddenApp), hideWindow(OpenWindow), showWindow(CGWindowID), chooseApp, settings
}

/// The menu, the same wherever a screen is shown. Made here once, and drawn by SwiftUI and by AppKit.
indirect enum HideItem: Equatable {
    case action(String, on: Bool, HideAction)
    case menu(String, [HideItem])
    /// Only words.
    case note(String)
    case line
}

/// What is shared, as far as hiding goes.
struct HideScreen: Equatable {
    /// A whole monitor, or several.
    var whole = true
    /// The list is applied to it.
    var hidesNow = true
    /// The app of the one window or app that was picked.
    var picked: String?
}

extension HiddenFromScreen {
    /// More than this many, and the rest are under More.
    static let most = 12
    static let longest = 40

    static func cut(_ title: String) -> String { title.count > longest ? title.prefix(longest - 3).trimmingCharacters(in: .whitespaces) + "..." : title }

    private static func capped(_ items: [HideItem]) -> [HideItem] {
        items.count > most ? Array(items.prefix(most)) + [.menu("More", capped(Array(items.dropFirst(most))))] : items
    }

    func items(_ screen: HideScreen) -> [HideItem] {
        var items: [HideItem] = []
        if !screen.whole {
            if let note = note(picked: screen.picked) { items.append(.note(note)) }
            items.append(.note("Hiding works when you share a whole monitor."))
        } else {
            let hidden = hiddenApps.map { HideItem.action($0.name, on: true, .show($0)) }
            let open = openApps.map { HideItem.action($0.name, on: false, .hide($0)) }
            items.append(.menu("Hide an App", hidden + Self.capped(open) + (hidden.isEmpty && open.isEmpty ? [] : [.line]) + [.action("Choose Another App...", on: false, .chooseApp)]))
            func title(_ one: OpenWindow) -> String { "\(Self.cut(one.title)) · \(one.app)" }
            let away = (windows + overWindows).map { HideItem.action(title($0), on: true, .showWindow($0.id)) }
            let here = openWindows.map { HideItem.action(title($0), on: false, .hideWindow($0)) }
            let all = away + Self.capped(here)
            items.append(.menu("Hide a Window", all.isEmpty ? [.note(allowed ? "No windows to hide" : "Needs macOS's Screen Recording switch")] : all))
        }
        return items + [.line, .action("Hidden Apps Settings...", on: false, .settings)]
    }

    /// What the line and the pill say beside the screen. Never a count when the list isn't applied.
    func said(_ screen: HideScreen) -> String? {
        guard screen.whole else { return nil }
        if !screen.hidesNow, listed { return "Nothing is hidden" }
        return count > 0 ? "\(count) hidden" : nil
    }

    func run(_ action: HideAction) {
        switch action {
        case let .hide(app): hide(app: app)
        case let .show(app): show(app: app)
        case let .hideWindow(window): hide(window: window)
        case let .showWindow(id): show(window: id)
        case .chooseApp: add()
        case .settings: Self.openSettings()
        }
    }

    /// From a menu that AppKit draws: the app menu's own Settings, at General.
    static func openSettings() {
        SettingsTab.general.pick()
        NSApp.activate(ignoringOtherApps: true)
        guard let menu = NSApp.mainMenu?.items.first?.submenu, let at = menu.items.firstIndex(where: { $0.keyEquivalent == "," }) else { return }
        menu.performActionForItem(at: at)
    }

    /// Onto a menu of AppKit's.
    func add(_ screen: HideScreen, to menu: NSMenu) {
        look()
        add(items(screen), to: menu)
    }

    private func add(_ items: [HideItem], to menu: NSMenu) {
        for item in items {
            switch item {
            case let .action(title, on, action):
                let new = HideMenuItem(title) { [weak self] in self?.run(action) }
                new.state = on ? .on : .off
                menu.addItem(new)
            case let .menu(title, inside):
                let new = NSMenuItem(title: title, action: nil, keyEquivalent: ""), list = NSMenu()
                list.autoenablesItems = false
                add(inside, to: list)
                new.submenu = list
                menu.addItem(new)
            case let .note(words):
                let new = NSMenuItem(title: words, action: nil, keyEquivalent: "")
                new.isEnabled = false
                menu.addItem(new)
            case .line: menu.addItem(.separator())
            }
        }
    }

    /// The one submenu for Present: on your face, in the menu bar and on the Dock.
    func addSubmenu(_ screen: HideScreen = HideScreen(), to menu: NSMenu) {
        let item = NSMenuItem(title: "Hide from Screen", action: nil, keyEquivalent: ""), list = NSMenu()
        list.autoenablesItems = false
        add(screen, to: list)
        item.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
        item.submenu = list
        menu.addItem(item)
    }
}

private final class HideMenuItem: NSMenuItem {
    private let body: @MainActor () -> Void

    init(_ title: String, _ body: @escaping @MainActor () -> Void) {
        self.body = body
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    /// After the menu has closed, or it would be in the picture.
    @objc private func run() { DispatchQueue.main.async { MainActor.assumeIsolated { self.body() } } }
}

/// The items in a SwiftUI menu.
struct HideItems: View {
    let items: [HideItem]
    var hidden = HiddenFromScreen.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            switch item {
            case let .action(title, on, action):
                if on { Toggle(title, isOn: Binding(get: { true }, set: { _ in run(action) })) } else { Button(title) { run(action) } }
            case let .menu(title, inside): AnyView(Menu(title) { HideItems(items: inside, hidden: hidden) })
            case let .note(words): Text(words)
            case .line: Divider()
            }
        }
    }

    private func run(_ action: HideAction) {
        guard action == .settings else { return hidden.run(action) }
        SettingsTab.general.pick()
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
    }
}

/// A screen, with a red dot while a take records it.
struct HideIcon: View {
    var recording = false

    var body: some View {
        Image(systemName: "display")
            .overlay(alignment: .topTrailing) { if recording { Circle().fill(Kit.red).frame(width: 6, height: 6).offset(x: 3, y: -2.5) } }
            .accessibilityLabel(recording ? "Screen, recording" : "Screen")
    }
}

/// One shared screen in the Side panel. A click and a right-click open the same menu.
struct HideLine: View {
    let name: String
    let recording: Bool
    let said: String?
    var note: String?
    let items: [HideItem]
    var hidden = HiddenFromScreen.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Menu { HideItems(items: items, hidden: hidden) } label: {
                HStack(spacing: 8) {
                    HideIcon(recording: recording).frame(width: 18)
                    // Beside each other where both fit whole, else what is hidden goes under the name.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { title.fixedSize(); Spacer(minLength: 4); beside }
                        VStack(alignment: .leading, spacing: 1) { title; beside }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 5).frame(maxWidth: .infinity, minHeight: 32)
                .plate()
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).focusable(false)
            .contextMenu { HideItems(items: items, hidden: hidden) }
            .accessibilityLabel([name, recording ? "recording" : nil, said].compactMap { $0 }.joined(separator: ", "))
            .howTo("Hide from a shared screen")
            if let note { Text(note).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
        }
        .onAppear { hidden.look() }
        .onHover { if $0 { hidden.look() } }
    }

    private var title: some View { Text(name).font(.kit(.row)).lineLimit(1).truncationMode(.middle) }
    @ViewBuilder private var beside: some View { if let said { Text(said).font(.kit(.small)).foregroundStyle(.quiet).lineLimit(1).fixedSize() } }
}

/// A line for each shared screen, in the Studio.
struct HiddenScreens: View {
    @ObservedObject var scene: SceneModel
    let recording: Bool
    @ObservedObject var hidden = HiddenFromScreen.shared

    var body: some View {
        ForEach(scene.shared, id: \.self) { source in
            let screen = scene.hideScreen(source)
            HideLine(name: scene.screenName(source), recording: recording, said: hidden.said(screen), note: screen.whole ? nil : hidden.note(picked: screen.picked),
                     items: hidden.items(screen), hidden: hidden)
        }
    }
}

extension SceneModel {
    func hideScreen(_ source: CardSource) -> HideScreen {
        guard let capture = capture(of: source) else { return HideScreen(whole: false) }
        return HideScreen(whole: capture.monitorID != nil, hidesNow: capture.hidesNow, picked: capture === screen ? pick.app : nil)
    }

    /// All that is shared, as one, for Record's pill and the menu on the picture. A monitor that shows everything decides.
    var hideScreen: HideScreen {
        let all = shared.map(hideScreen)
        let whole = all.filter(\.whole)
        return whole.isEmpty ? all.first ?? HideScreen(whole: false) : HideScreen(hidesNow: whole.allSatisfy(\.hidesNow))
    }

    /// What a screen in the take is called: the monitor's name, the window's title or the app's name.
    func screenName(_ source: CardSource) -> String {
        if let name = names[source] { return name }
        let capture = capture(of: source)
        if let id = capture?.monitorID {
            let name = NSScreen.screens.first { $0.displayID == id }?.localizedName ?? "Monitor"
            return capture?.region == nil ? name : "\(name) area"
        }
        let pick = capture === screen ? pick : capture?.pick ?? ScreenPick()
        if let title = pick.title, !title.isEmpty { return title.count > 40 ? title.prefix(39) + "…" : title }
        return pick.app.flatMap { id in HiddenFromScreen.shared.running.first { $0.id == id }?.name }
            ?? (source == .screen(0) ? "Shared screen" : "Screen \((source.screenNumber ?? 0) + 1)")
    }

    /// A capture asks before it shares a monitor it can't hide anything on, and says when that changes.
    func hides(_ capture: ScreenCapture) {
        capture.onAsk = { done in MainActor.assumeIsolated { HiddenFromScreen.shared.ask(done) } }
        capture.onFine = { [weak self] why in MainActor.assumeIsolated { self?.onFine?(why) } }
        capture.onHides = { [weak self] in MainActor.assumeIsolated { self?.objectWillChange.send() } }
    }
}
