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

/// On a right-click, with more than one monitor: others than the last time, one of them, or all.
struct PresentStarts: View {
    @ObservedObject var present: PresentModel

    var body: some View {
        if present.phase == .off, present.there().count > 1 {
            Button("Choose Monitors...") { present.choose() }
            ForEach(present.there()) { one in Button("On \(one.name)") { present.start(on: one) } }
            Button("On All Monitors") { present.start(on: present.there()) }
            Divider()
            ForEach(MonitorWay.allCases) { way in Toggle(way.menuTitle, isOn: Binding(get: { present.way == way }, set: { _ in present.setWay(way) })) }
        }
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
    var big = false
    /// What the big one says under its name. nil where the ways beside it have no room for theirs.
    var line: String?
    var stacked = false
    /// Off: the icon alone, where the bar has no room for words.
    var words = true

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
                            shows: .present, stacked: stacked, action: present.toggle)
            } else {
                ControlButton(words ? title : "", key, Self.icon, help: Self.name, tip: Self.tip, tint: Kit.present, filled: present.isOn, action: present.toggle)
                    .accessibilityLabel(title)
            }
        }
        .disabled(present.phase == .starting)
        .accessibilityAddTraits(present.isOn ? .isSelected : [])
        .modifier(PresentPopover(present: present, edge: .top))
        .contextMenu { PresentStarts(present: present) }
    }
}

/// A picture and the name of each monitor. Tick one or more, then turn it on.
struct PresentChoices: View {
    @ObservedObject var present: PresentModel
    private static let width = 190.0
    @State private var existing: String?
    @State private var selected = Set<CardSource>()

    private func enter(keeping sources: Set<CardSource> = [], _ action: () -> Void) {
        let app = present.app
        if let existing, app.rooms.here != existing {
            guard !app.isTaking, !app.inRoom else { return }
            // An existing room can already have people waiting. Stop unwanted shares before joining.
            for source in app.scene.shared where !sources.contains(source) { app.scene.remove(source) }
            guard app.openRoom(existing) else { return }
        }
        action()
    }

    private var addScreen: some View {
        Button("Add screen…") {
            enter(keeping: selected) { present.useStudioSources(selected, addScreen: true) }
        }.buttonStyle(.pill)
    }

    @ViewBuilder private var session: some View {
        let app = present.app
        if app.inRoom || app.isTaking {
            Text(app.rooms.now?.name ?? "Current session").font(.kit(.title))
            Text(app.state == .paused ? "This recording stays paused." : app.isTaking ? "Keep recording in this session." : "Keep this room open.").foregroundStyle(.quiet)
        } else {
            Picker("Session", selection: $existing) {
                Text("New session").tag(String?.none)
                ForEach(app.rooms.active) { room in Text(app.rooms.isLive(room) ? room.name : "\(room.name) (saved)").tag(Optional(room.id)) }
            }
            if app.rooms.active.isEmpty { Text("New session here. Open a room to invite people.").foregroundStyle(.quiet) }
        }
        HStack {
            Button("Just me") { enter { present.useStudioSources([]) } }.buttonStyle(.pill)
            Text(app.scene.shared.isEmpty ? "No screen shared" : "Stops sharing all current screens").font(.kit(.small))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            session
            Divider()
            if !present.app.scene.shared.isEmpty {
                Text("Current screens").font(.kit(.title))
                ForEach(present.app.scene.shared, id: \.self) { source in
                    Toggle(present.app.scene.screenName(source), isOn: Binding(get: { selected.contains(source) }, set: { _ in selected.formSymmetricDifference([source]) }))
                }
                Text("Unchecked screens stop sharing.").font(.kit(.small))
                HStack {
                    Button("Use selected") { enter(keeping: selected) { present.useStudioSources(selected) } }.buttonStyle(.pillMain).disabled(selected.isEmpty)
                    addScreen
                }
            } else {
                Text("Which monitors?").font(.kit(.title))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.width), spacing: 12, alignment: .top), count: min(3, max(1, present.choices.count))), alignment: .leading, spacing: 12) {
                    ForEach(present.choices) { one in
                        let on = present.ticked.contains(one.id)
                        Button { present.tick(one) } label: { MonitorTile(monitor: one, picture: present.pictures[one.id], width: Self.width, on: on) }
                            .buttonStyle(.plain).accessibilityLabel(one.name).accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityHint(on ? "Takes it out" : "Adds it")
                    }
                }
                if present.ticked.count > 1 {
                    HStack(spacing: 8) {
                        KitLabel("Show")
                        KitTabs(tabs: MonitorWay.allCases.map { (tag: $0, name: $0.label, icon: Self.icon($0)) }, picked: Binding(get: { present.way }, set: { present.setWay($0) }))
                            .accessibilityElement(children: .contain).accessibilityLabel("How the monitors show")
                    }
                }
                HStack(spacing: 8) {
                    Button("All monitors") { present.tickAll() }.buttonStyle(.pill(on: present.allTicked)).accessibilityAddTraits(present.allTicked ? .isSelected : [])
                    addScreen
                    Spacer(minLength: 12)
                    Button("Turn On") { enter { present.startTicked() } }.buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
                        .disabled(present.ticked.isEmpty)
                }
            }
        }
        .onAppear { selected = Set(present.app.scene.shared) }
        .padding(16).fixedSize(horizontal: false, vertical: true)
        .frame(width: CGFloat(min(3, max(2, present.choices.count))) * (Self.width + 12) + 20)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    static func icon(_ way: MonitorWay) -> String {
        switch way {
        case .follow: "cursorarrow"
        case .side: "rectangle.split.2x1"
        case .staggered: "rectangle.on.rectangle"
        }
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
