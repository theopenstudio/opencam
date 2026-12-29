import Document
import SwiftUI

/// The buttons the list of monitors can open on. Only one of them has it at a time, or SwiftUI opens two.
enum PresentSpot: Equatable {
    /// Record's big button before a take, the pill on the picture during one, and Presenter mode in a bar.
    case present, pill, studio

    /// The one it opens on: the one that was pressed while it is there, else the one the window has now.
    static func at(_ pressed: PresentSpot?, studio: Bool, taking: Bool) -> PresentSpot {
        let there: [PresentSpot] = studio ? (taking ? [.studio, .pill] : [.studio]) : taking ? [.pill, .studio] : [.present, .studio]
        return pressed.flatMap { there.contains($0) ? $0 : nil } ?? there[0]
    }
}

/// Which button was pressed last.
@MainActor final class PresentPress: ObservableObject {
    static let shared = PresentPress()
    @Published var spot: PresentSpot?
}

/// The list of monitors on a button.
struct PresentPopover: ViewModifier {
    @ObservedObject var present: PresentModel
    @ObservedObject private var press = PresentPress.shared
    let spot: PresentSpot
    var edge = Edge.bottom

    private var lists: Bool {
        present.choosing && PresentSpot.at(press.spot, studio: present.app.inPodcast, taking: present.app.isTaking) == spot
    }

    func body(content: Content) -> some View {
        content.popover(isPresented: Binding(get: { lists }, set: { shown in
            if !shown, lists { present.choosing = false }
        }), arrowEdge: edge) { PresentChoices(present: present) }
    }
}

/// On a right-click, with more than one monitor: others than the last time, one of them, or all.
struct PresentStarts: View {
    @ObservedObject var present: PresentModel
    /// Still given by the Record bar. A room is opened from its own button now.
    var streams = false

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

    var body: some View {
        StartButton(title: title, line: line, icon: "person.2.wave.2.fill", help: "Stream", shows: .stream) { present.app.invite.open() }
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

/// The one button for presenter mode, filled while it is on.
/// `big`: before a take, as tall as Record beside it, with what it does under its name. Else as the buttons of the bar during a take and in a room.
struct PresenterModeButton: View {
    @ObservedObject var present: PresentModel
    var big = false
    /// The big one's line. Off where the buttons beside it have no room for theirs.
    var lines = true

    static let name = "Presenter mode"
    static let icon = "rectangle.inset.filled.and.person.filled"
    /// With no take it starts one, so it says what gets recorded.
    static let line = "Records your screen, with your face on it"

    /// The words under the mouse, with the keys that do the same while they are on.
    static var tip: String { HelpCatalog.tip(name) + (SnippetMenu.hasKey ? " \(SnippetKey.presenter.shown) does it from any app." : "") }

    private var title: String { present.phase == .starting ? "Starting" : Self.name }
    private var key: String { SnippetMenu.hasKey ? SnippetKey.presenter.shown : "" }

    var body: some View {
        Group {
            if big {
                // Where the line has no room, the keys have none either, or the name shrinks. They are in the tooltip.
                StartButton(title: title, line: lines && !present.app.isTaking ? Self.line : nil, key: lines ? key : "", icon: Self.icon,
                            filled: present.isOn, help: Self.name, shows: .present, action: press)
            } else {
                ControlButton(title, key, Self.icon, help: Self.name, tip: Self.tip, filled: present.isOn, action: press)
            }
        }
        .disabled(present.phase == .starting)
        .accessibilityAddTraits(present.isOn ? .isSelected : [])
        .modifier(PresentPopover(present: present, spot: .studio, edge: .top))
        .contextMenu { PresentStarts(present: present) }
    }

    private func press() {
        PresentPress.shared.spot = .studio
        present.toggle()
    }
}

/// The same, small, on the picture during a take.
struct PresentButton: View {
    @ObservedObject var present: PresentModel
    var compact = false

    var body: some View {
        Button {
            PresentPress.shared.spot = .pill
            present.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: PresenterModeButton.icon)
                if !compact { Text(present.phase == .starting ? "Starting" : PresenterModeButton.name) }
            }
        }
        .buttonStyle(.pill(on: present.isOn)).disabled(present.phase == .starting)
        .accessibilityLabel(PresenterModeButton.name).accessibilityAddTraits(present.isOn ? .isSelected : [])
        .howTo(PresenterModeButton.name, PresenterModeButton.tip)
        .modifier(PresentPopover(present: present, spot: .pill))
        .contextMenu { PresentStarts(present: present) }
    }
}

/// The bar of a room.
struct StudioPresent: View {
    @ObservedObject var present: PresentModel

    var body: some View { PresenterModeButton(present: present) }
}

/// A picture and the name of each monitor. Tick one or more, then turn it on.
struct PresentChoices: View {
    @ObservedObject var present: PresentModel
    private static let width = 190.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                Spacer(minLength: 12)
                Button("Turn On") { present.startTicked() }.buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
                    .disabled(present.ticked.isEmpty)
            }
        }
        .padding(16).fixedSize(horizontal: false, vertical: true)
        .frame(width: CGFloat(min(3, max(1, present.choices.count))) * (Self.width + 12) + 20)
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
