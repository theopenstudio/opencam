import Document
import SwiftUI

/// The buttons the list of monitors can open on. Only one of them has it at a time, or SwiftUI opens two.
enum PresentSpot: Equatable {
    /// The big Presenter mode before a take, the pill on the picture during one, and the button in the Control bar of a room or a take.
    case present, pill, studio

    /// The one it opens on: the one that was pressed while it is there, else the one the window has now.
    static func at(_ pressed: PresentSpot?, studio: Bool, taking: Bool) -> PresentSpot {
        // During a take the button in the bar is there with a room and without one.
        let there: [PresentSpot] = studio ? (taking ? [.studio, .pill] : [.studio]) : taking ? [.pill, .studio] : [.present]
        return pressed.flatMap { there.contains($0) ? $0 : nil } ?? there[0]
    }
}

/// Which button was pressed last.
@MainActor final class PresentPress: ObservableObject {
    static let shared = PresentPress()
    @Published var spot: PresentSpot?
}

/// The list of monitors on a button, or what is missing for a stream. One popover for both, as two on one view don't both open.
struct PresentPopover: ViewModifier {
    @ObservedObject var present: PresentModel
    @ObservedObject private var press = PresentPress.shared
    let spot: PresentSpot
    var edge = Edge.bottom
    var missing: Binding<String?> = .constant(nil)

    private var lists: Bool {
        present.choosing && PresentSpot.at(press.spot, studio: present.app.inPodcast, taking: present.app.isTaking) == spot
    }

    func body(content: Content) -> some View {
        content.popover(isPresented: Binding(get: { missing.wrappedValue != nil || lists }, set: { shown in
            guard !shown else { return }
            missing.wrappedValue = nil
            if lists { present.choosing = false }
        }), arrowEdge: edge) {
            if let why = missing.wrappedValue { StreamNeeds(app: present.app, why: why) { missing.wrappedValue = nil } } else { PresentChoices(present: present) }
        }
    }
}

/// On a right-click, with more than one monitor: start on one or on all without the list.
struct PresentStarts: View {
    @ObservedObject var present: PresentModel
    let streams: Bool
    /// A stream that can't start says why on the button.
    var missing: Binding<String?> = .constant(nil)

    var body: some View {
        if present.phase == .off, present.there().count > 1 {
            ForEach(present.there()) { one in Button("\(verb) \(one.name)") { go([one]) } }
            Button("\(verb) All Monitors") { go(present.there()) }
            Divider()
            ForEach(MonitorWay.allCases) { way in Toggle(way.menuTitle, isOn: Binding(get: { present.way == way }, set: { _ in present.setWay(way) })) }
        }
    }

    private var verb: String { streams ? "Stream" : "Present" }

    private func go(_ monitors: [Monitor]) {
        if streams, let why = present.app.streamMissing { return missing.wrappedValue = why }
        present.streams = streams
        present.start(on: monitors)
    }
}

/// The big Stream button of an idle Record. It opens the invite, and a right-click starts at once.
struct StreamButton: View {
    @ObservedObject var present: PresentModel
    let title: String
    var line: String?
    var stacked = false
    /// Why a right-click's start can't be.
    @State private var missing: String?

    var body: some View {
        StartButton(title: title, line: line, icon: "person.2.wave.2.fill", help: "Open a room", shows: .stream, stacked: stacked) { present.app.invite.open() }
            .disabled(present.phase != .off)
            .popover(isPresented: Binding(get: { missing != nil }, set: { if !$0 { missing = nil } }), arrowEdge: .top) {
                if let missing { StreamNeeds(app: present.app, why: missing) { self.missing = nil } }
            }
            .contextMenu { PresentStarts(present: present, streams: true, missing: $missing) }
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

/// On the picture during a take, beside Add screen. With more than one monitor it asks which.
struct PresentButton: View {
    @ObservedObject var present: PresentModel
    var compact = false
    @State private var missing: String?

    var body: some View {
        Button {
            PresentPress.shared.spot = .pill
            present.press()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.inset.filled.and.person.filled")
                if !compact { Text(present.phase == .starting ? "Starting" : "Present") }
            }
        }
        .buttonStyle(.pill).disabled(present.phase != .off).accessibilityLabel("Present").howTo("Present")
        .modifier(PresentPopover(present: present, spot: .pill, missing: $missing))
        .contextMenu {
            // In the Studio the room's people are there already.
            if present.phase == .off, !present.app.inPodcast {
                Button("Start a Stream") {
                    if let why = present.app.streamMissing { return missing = why }
                    PresentPress.shared.spot = .pill
                    present.press(streams: true)
                }
                if present.there().count > 1 { Divider() }
            }
            PresentStarts(present: present, streams: false)
        }
    }
}

/// Presenter mode in the Studio's bar, before a take and during one, alone or in a room. What a press does is all in here.
struct PresenterModeButton: View {
    @ObservedObject var present: PresentModel
    /// One of the big ways to start. Else a button like the others in the bar.
    var big = false
    var line: String?
    var stacked = false
    /// Off: the icon alone, where the bar has no room for words.
    var words = true

    var body: some View {
        let title = present.phase == .starting && !present.streams ? "Starting" : "Presenter mode"
        let icon = "rectangle.inset.filled.and.person.filled"
        Group {
            if big { StartButton(title: title, line: line, icon: icon, help: "Present", shows: .present, stacked: stacked, action: press) }
            else { ControlButton(words ? title : "", "", icon, help: "Present", action: press).accessibilityLabel(title) }
        }
        .disabled(present.phase != .off)
        .modifier(PresentPopover(present: present, spot: big ? .present : .studio, edge: .top))
        .contextMenu { PresentStarts(present: present, streams: false) }
    }

    private func press() {
        PresentPress.shared.spot = big ? .present : .studio
        present.press()
    }
}

/// A picture and the name of each monitor. Tick one or more, then Present.
struct PresentChoices: View {
    @ObservedObject var present: PresentModel
    private static let width = 190.0

    /// In the Studio nobody joins this way: they are in the room.
    private var stream: Bool { present.streams && !present.app.inPodcast }

    var body: some View {
        let missing = stream ? present.app.streamMissing : nil
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(stream ? "Start a stream" : "Which monitors do you present?").font(.kit(.title))
                if stream {
                    Text("OpenCam copies a link. People open it, you let them in, and they see the monitor you are on.")
                        .font(.kit(.small)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            // In the middle of a take the other way is a click away. Before one it has its own button.
            if present.app.isTaking, !present.app.inPodcast {
                KitTabs(tabs: [(tag: false, name: "Just me", icon: "person.fill"), (tag: true, name: "People can join", icon: "person.2.fill")], picked: $present.streams)
                    .accessibilityElement(children: .contain).accessibilityLabel("Who sees it")
            }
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
            if let missing {
                Text(missing).font(.kit(.small)).foregroundStyle(Kit.amber).fixedSize(horizontal: false, vertical: true)
                StreamSettingsButton(app: present.app) { present.choosing = false }
            }
            HStack(spacing: 8) {
                Button("All monitors") { present.tickAll() }.buttonStyle(.pill(on: present.allTicked)).accessibilityAddTraits(present.allTicked ? .isSelected : [])
                Spacer(minLength: 12)
                Button(stream ? "Start Stream" : "Present") { present.startTicked() }.buttonStyle(.pillMain).keyboardShortcut(.defaultAction)
                    .disabled(present.ticked.isEmpty || missing != nil)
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
