import Document
import SwiftUI

/// The list of monitors on the button. There is one button, so it can't open twice.
struct PresentPopover: ViewModifier {
    @ObservedObject var present: PresentModel
    var edge = Edge.bottom

    func body(content: Content) -> some View {
        content.popover(isPresented: Binding(get: { present.choosing }, set: { shown in
            if !shown { present.choosing = false }
        }), arrowEdge: edge) { PresentChoices(present: present) }
    }
}

/// The big button of an idle Record for people joining. It opens the card for that.
struct StreamButton: View {
    @ObservedObject var present: PresentModel
    let title: String
    var line: String?
    var stacked = false

    var body: some View {
        StartButton(title: title, line: line, icon: "person.2.wave.2.fill", help: "Open a room", shows: .stream, stacked: stacked) { present.app.invite.open() }
            .disabled(present.phase != .off)
    }
}

/// What is missing before somebody can join, and the way to the place in Settings.
struct StreamNeeds: View {
    let app: AppModel
    let why: String
    var done: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Before somebody can join").font(.kit(.title))
            Text(why).font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            StreamSettingsButton(app: app, done: done)
        }
        .padding(16).frame(width: 300, alignment: .leading)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// Guest calls that are off are turned on under Add-ons. Everything else is under Calls.
struct StreamSettingsButton: View {
    let app: AppModel
    var done: () -> Void = {}
    @Environment(\.openSettings) private var openSettings

    static func tab(callsAdded: Bool) -> SettingsTab { callsAdded ? .calls : .addOns }

    var body: some View {
        let tab = Self.tab(callsAdded: app.call.isAdded())
        Button(tab == .calls ? "Open Calls Settings" : "Open Add-ons") {
            done()
            tab.pick()
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .buttonStyle(.pillMain).focusable(false)
    }
}

/// The one button for presenter mode, green, and solid while it is on.
/// `big`: before a take, one of the ways to start. Else a button like the others in the bar, during a take and in a room.
struct PresenterModeButton: View {
    @ObservedObject var present: PresentModel
    @ObservedObject private var scene: SceneModel
    var big = false
    /// What the big one says under its name. nil where the ways beside it have no room for theirs.
    var line: String?
    var stacked = false
    /// Off: the icon alone, where the bar has no room for words.
    var words = true

    init(present: PresentModel, big: Bool = false, line: String? = nil, stacked: Bool = false, words: Bool = true) {
        self.present = present
        self.scene = present.app.scene
        self.big = big
        self.line = line
        self.stacked = stacked
        self.words = words
    }

    static let name = "Presenter mode"
    static let icon = "rectangle.inset.filled.and.person.filled"

    /// The words under the mouse, with the keys that do the same while they are on.
    static var tip: String { HelpCatalog.tip(name) + (SnippetMenu.hasKey ? " \(SnippetKey.presenter.shown) does it from any app." : "") }

    private var title: String { present.phase == .starting ? "Starting" : Self.name }
    private var key: String { SnippetMenu.hasKey ? SnippetKey.presenter.shown : "" }

    var body: some View {
        Group {
            if big {
                // Where the line has no room, the keys have none either, or the name shrinks. They are in the tooltip.
                StartButton(title: title, line: line, key: line == nil ? "" : key, icon: Self.icon, filled: present.isOn, green: true, help: Self.name,
                            shows: .present, stacked: stacked, action: present.requestPresenter)
            } else {
                ControlButton(words ? title : "", key, Self.icon, help: Self.name, tip: Self.tip, tint: Kit.present, filled: present.isOn, action: present.requestPresenter)
                    .accessibilityLabel(title)
            }
        }
        .disabled(present.phase == .starting || present.phase == .off && scene.shared.isEmpty)
        .accessibilityAddTraits(present.isOn ? .isSelected : [])
        .modifier(PresentPopover(present: present, edge: .top))
    }
}

/// Choose which already shared sources to keep in Presenter mode.
struct PresentChoices: View {
    @ObservedObject var present: PresentModel
    @State private var selected = Set<CardSource>()

    static func icon(_ way: MonitorWay) -> String {
        switch way {
        case .follow: "cursorarrow"
        case .side: "rectangle.split.2x1"
        case .staggered: "rectangle.on.rectangle"
        }
    }

    var body: some View {
        let scene = present.app.scene
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose what to present").font(.kit(.title))
            ForEach(scene.shared, id: \.self) { source in
                Toggle(scene.screenName(source), isOn: Binding(get: { selected.contains(source) }, set: { on in
                    if on { selected.insert(source) } else { selected.remove(source) }
                }))
            }
            Text("Unchecked sources stop sharing.").font(.kit(.small))
            Button("Use selected") {
                let available = selected.intersection(scene.shared)
                if !available.isEmpty { present.useStudioSources(available) }
            }
                .buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
                .disabled(selected.isDisjoint(with: scene.shared))
        }
        .onAppear { selected = Set(scene.shared) }
        .padding(16).frame(width: 310, alignment: .leading)
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
    }
}

struct MonitorTile: View {
    let monitor: Monitor, picture: CGImage?, width: Double, on: Bool
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                Kit.fill
                if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit() } else { Image(systemName: "display").font(.system(size: 26, weight: .light)).foregroundStyle(.quiet) }
            }
            .frame(width: width, height: width * 0.625)
            .clipShape(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Kit.Corner.small, style: .continuous).strokeBorder(on ? .white : over ? .white.opacity(0.6) : Kit.line, lineWidth: on || over ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.palette).foregroundStyle(on ? .black : .white.opacity(0.85), on ? .white : .white.opacity(0.85))
                    .shadow(color: .black.opacity(0.5), radius: 2).padding(7)
            }
            Text(monitor.name).font(.kit(.small)).lineLimit(1).truncationMode(.middle).frame(width: width, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onHover { over = $0 }
    }
}
